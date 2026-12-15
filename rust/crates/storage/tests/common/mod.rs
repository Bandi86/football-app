//! Közös teszt-segédek a worker sorokat író tesztekhez.
//!
//! A `test_pool()` csak a futás **elején** `TRUNCATE`-ol, ezért a teszt-bináris
//! utolsó tesztje után worker sorok maradnának a teszt-DB-ben, és a
//! `db-check.sh` nem találná üresnek. A guard a teszt végén (panic esetén is)
//! törli a worker táblák sorait.

use sqlx::Connection;

const WORKER_TABLES: &str = "ops.robots_cache, ops.coverage_slot, ops.job, \
     ops.breaker_state, ops.fetch_ledger, ops.source_policy";

/// A guard megtartásával a teszt végén a worker táblák kiürülnek.
///
/// A `Drop` saját szálon, saját tokio runtime-mal töröl: a teszt runtime-ján
/// belül nem lehet `block_on`-t hívni, és a törlésnek a panic után is le kell
/// futnia.
pub struct WorkerRowsCleanup {
    url: String,
}

impl Drop for WorkerRowsCleanup {
    fn drop(&mut self) {
        let url = self.url.clone();
        let _ = std::thread::spawn(move || {
            let runtime = match tokio::runtime::Builder::new_current_thread()
                .enable_all()
                .build()
            {
                Ok(runtime) => runtime,
                Err(_) => return,
            };
            runtime.block_on(async move {
                let mut conn = match sqlx::PgConnection::connect(&url).await {
                    Ok(conn) => conn,
                    Err(_) => return,
                };
                let _ = sqlx::raw_sql(&format!(
                    "TRUNCATE {WORKER_TABLES} RESTART IDENTITY CASCADE"
                ))
                .execute(&mut conn)
                .await;
            });
        })
        .join();
    }
}

/// Létrehozza a guardot a `TEST_DATABASE_URL` alapján (környezet vagy `.env`).
pub fn worker_rows_cleanup() -> WorkerRowsCleanup {
    WorkerRowsCleanup {
        url: test_database_url(),
    }
}

fn test_database_url() -> String {
    if let Ok(value) = std::env::var("TEST_DATABASE_URL") {
        return value;
    }
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../.env");
    let text = std::fs::read_to_string(path).expect("repo .env olvasása");
    text.lines()
        .find_map(|line| {
            let line = line.trim();
            let (name, value) = line.split_once('=')?;
            (name.trim() == "TEST_DATABASE_URL").then(|| {
                value
                    .trim()
                    .trim_matches(|c| c == '"' || c == '\'')
                    .to_string()
            })
        })
        .expect("TEST_DATABASE_URL kötelező az integrációs tesztekhez")
}
