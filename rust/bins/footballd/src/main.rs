mod runtime_file;

use std::collections::HashMap;

use anyhow::{Context, Result};
use football_api::{AppState, router};
#[cfg(feature = "obscura")]
use football_domain::policy::Transport;
use football_ingest::adapter::SourceAdapter;
use football_ingest::demo::DemoAdapter;
use football_ingest::fetch::{Fetchers, FixtureFetcher};
use football_ingest::footballdata::FootballdataAdapter;
use football_ingest::fotmob::FotMobAdapter;
use football_ingest::http::RustHttpFetcher;
use football_ingest::openfoot::OpenFootAdapter;
use football_ingest::soccerway::SoccerwayAdapter;
use football_storage::object_store::ObjectStore;
#[cfg(feature = "obscura")]
use football_storage::repositories::worker as worker_repo;
use sqlx::postgres::PgPoolOptions;
use tokio::net::TcpListener;
use tracing_subscriber::EnvFilter;

#[tokio::main]
async fn main() -> Result<()> {
    tracing_subscriber::fmt()
        .with_env_filter(EnvFilter::from_default_env())
        .init();

    let database_url = std::env::var("DATABASE_URL")?;
    let pool = PgPoolOptions::new()
        .max_connections(16)
        .after_connect(|conn, _meta| {
            Box::pin(async move {
                // Lokalis OLAP-szeru lekerdezesek: a JIT forditas percek alatt
                // 5-19 s elsodleges varakozast okozott az elso hivasoknal, a
                // generikus prepared plan pedig lassabb indexvalaszt adhat.
                sqlx::query("SET jit = off").execute(&mut *conn).await?;
                sqlx::query("SET plan_cache_mode = force_custom_plan")
                    .execute(&mut *conn)
                    .await?;
                sqlx::query("SET work_mem = '32MB'")
                    .execute(&mut *conn)
                    .await?;
                Ok(())
            })
        })
        .connect(&database_url)
        .await?;

    sqlx::migrate!("../../../db/migrations").run(&pool).await?;

    // Worker spawn a serve előtt: WORKER_ENABLED=true esetén a daemon saját
    // tokio taskban futtatja a worker loopot, graceful shutdown watch-csatornával.
    let worker_enabled = std::env::var("WORKER_ENABLED")
        .map(|v| v == "true")
        .unwrap_or(false);
    let (shutdown_tx, shutdown_rx) = tokio::sync::watch::channel(false);
    let data_dir = std::env::var("DATA_DIR").unwrap_or_else(|_| "./data".into());
    let worker_handle = if worker_enabled {
        let store = ObjectStore::new(&data_dir)?;
        let fixture_dir = std::path::Path::new(&data_dir).join("worker-fixtures");
        let rust_http = RustHttpFetcher::new("football-app-v2")?;
        let fixture = FixtureFetcher::from_dir(&fixture_dir)?;
        let fetchers = Fetchers::new(rust_http, fixture)
            .with_local_file(&football_ingest::research::default_api_root());
        // Lazy Obscura-szerver: csak engedélyezett obscura policy esetén,
        // és csak ha az obscura feature be van kapcsolva ebben a buildben.
        #[cfg(feature = "obscura")]
        let fetchers = {
            let mut fetchers = fetchers;
            if worker_repo::has_enabled_transport(&pool, Transport::Obscura.as_db_str()).await? {
                // Önjavító fetcher: a motor-gyermek halála esetén újraindít
                // + CDP-reconnect (launchd alatti hosszú futáshoz).
                let cfg = football_ingest::obscura::ObscuraConfig::from_env();
                let fetcher =
                    football_ingest::obscura::ObscuraFetcher::connect_managed(&cfg).await?;
                fetchers = fetchers.with_obscura(fetcher);
                tracing::info!("obscura fetcher aktiv (önjavító, lazy szerverinditas)");
            }
            fetchers
        };
        let mut adapters: HashMap<String, Box<dyn SourceAdapter>> = HashMap::new();
        adapters.insert("demo-synthetic".into(), Box::new(DemoAdapter));
        adapters.insert("footballdata".into(), Box::new(FootballdataAdapter));
        adapters.insert(
            football_ingest::research::SOURCE_SLUG.into(),
            Box::new(football_ingest::research::ResearchAdapter::default()),
        );
        adapters.insert("fotmob".into(), Box::new(FotMobAdapter::default()));
        adapters.insert("soccerway".into(), Box::new(SoccerwayAdapter::default()));
        adapters.insert("openfoot".into(), Box::new(OpenFootAdapter::from_env()));
        adapters.insert(
            "tipplap".into(),
            Box::new(football_ingest::tipplap::TipplapAdapter),
        );
        let tick_secs = worker_tick_secs(std::env::var("WORKER_TICK_SECS").ok().as_deref());
        let worker_id = uuid::Uuid::now_v7();
        tracing::info!(worker_id = %worker_id, tick_secs, "worker elindult");
        Some(tokio::spawn(
            football_worker::runner::run_loop_with_tick_hook(
                pool.clone(),
                store,
                fetchers,
                adapters,
                worker_id,
                football_worker::runner::LoopControl {
                    tick_interval: std::time::Duration::from_secs(tick_secs),
                    shutdown: shutdown_rx,
                },
                football_api::telemetry::record_worker_tick_now,
            ),
        ))
    } else {
        None
    };

    // A bind/serve belső blokkban fut, hogy hiba esetén is lefusson a worker
    // graceful shutdownja (különben a lease-ek a lejáratukig ragadnának).
    let serve_result: Result<()> = async {
        let bind_addr = std::env::var("BIND_ADDR").unwrap_or_else(|_| "127.0.0.1:0".into());
        let listener = TcpListener::bind(bind_addr).await?;
        let port = listener.local_addr()?.port();
        let runtime = runtime_file::write_runtime_file(port)?;

        let app = router(AppState {
            pool,
            read_token: runtime.read_token,
            ops_token: runtime.ops_token,
            data_dir: data_dir.clone().into(),
        });
        // Az integritas-riport draga (16 M provenance sor), ezert nem
        // inditunk hatterben teljes-tabla szkennelest a daemon indulásakor:
        // az app elso oldalai nem versenyeznek erte. A report_fast_cached
        // a tartos ops.integrity_cache tablabol azonnal valaszol; ha nincs
        // meg sor, egyszer kiszamolja (majd lejarat utan hatterben frissit).

        tracing::info!(port, "footballd elindult");
        axum::serve(listener, app)
            .with_graceful_shutdown(shutdown_signal())
            .await?;
        Ok(())
    }
    .await;

    // Graceful shutdown: a serve sikerétől függetlenül jelzünk a workernek, és
    // megvárjuk, hogy a lease-ek elengedése után lépjen ki.
    let _ = shutdown_tx.send(true);
    let worker_result: Result<()> = match worker_handle {
        Some(handle) => handle
            .await
            .context("worker task csatlakoztatása")
            .and_then(|r| r),
        None => Ok(()),
    };
    tracing::info!("footballd leállt");
    serve_result?;
    worker_result
}

/// A WORKER_TICK_SECS feldolgozása: hiányzó vagy érvénytelen érték esetén 60
/// másodperces alapérték, 0 esetén minimum 1 másodperc (a tokio interval
/// Duration::ZERO-ra pánikolna), mindkét esetről figyelmeztető naplóval.
fn worker_tick_secs(raw: Option<&str>) -> u64 {
    match raw {
        None => 60,
        Some(value) => match value.parse::<u64>() {
            Ok(secs) => {
                if secs == 0 {
                    tracing::warn!("WORKER_TICK_SECS=0, minimum 1 másodperc");
                }
                secs.max(1)
            }
            Err(_) => {
                tracing::warn!(
                    value,
                    "érvénytelen WORKER_TICK_SECS, 60 másodperces alapérték"
                );
                60
            }
        },
    }
}

/// SIGINT és SIGTERM (launchd leállítás) esetén is graceful shutdown.
async fn shutdown_signal() {
    let ctrl_c = async {
        let _ = tokio::signal::ctrl_c().await;
    };
    #[cfg(unix)]
    let terminate = async {
        if let Ok(mut sig) =
            tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())
        {
            sig.recv().await;
        }
    };
    #[cfg(not(unix))]
    let terminate = std::future::pending::<()>();
    tokio::select! {
        _ = ctrl_c => {},
        _ = terminate => {},
    }
}

#[cfg(test)]
mod tests {
    use super::worker_tick_secs;

    #[test]
    fn tick_secs_missing_defaults_to_60() {
        assert_eq!(worker_tick_secs(None), 60);
    }

    #[test]
    fn tick_secs_invalid_defaults_to_60() {
        assert_eq!(worker_tick_secs(Some("abc")), 60);
        assert_eq!(worker_tick_secs(Some("-5")), 60);
        assert_eq!(worker_tick_secs(Some("")), 60);
    }

    #[test]
    fn tick_secs_zero_clamped_to_1() {
        assert_eq!(worker_tick_secs(Some("0")), 1);
    }

    #[test]
    fn tick_secs_valid_value_kept() {
        assert_eq!(worker_tick_secs(Some("5")), 5);
        assert_eq!(worker_tick_secs(Some("60")), 60);
    }
}
