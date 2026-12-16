//! Worker CLI-parancsok (status, tick), a main.rs-ből kiemelve.

use crate::*;

/// Worker állapot: policy-k (slug/mód/engedélyezve), mai ledger-szám a napi
/// kerethez, breaker-állapotok, függő jobok és karanténos coverage-slotok.
pub(crate) async fn worker_status(pool: &sqlx::PgPool) -> Result<()> {
    let policies: Vec<(String, String, bool, i32)> = sqlx::query_as(
        "SELECT source_slug, mode, enabled, daily_budget
         FROM ops.source_policy ORDER BY source_slug",
    )
    .fetch_all(pool)
    .await?;
    let today = Utc::now().date_naive();
    println!("forráspolicy-k:");
    if policies.is_empty() {
        println!("  (nincs policy)");
    }
    for (slug, mode, enabled, budget) in &policies {
        let attempts = worker_repo::count_fetch_attempts_today(pool, slug, today).await?;
        let breaker = worker_repo::get_breaker(pool, slug)
            .await?
            .map(|row| row.state.as_db_str())
            .unwrap_or("closed");
        let enabled_text = if *enabled { "igen" } else { "nem" };
        println!(
            "  {slug} mód={mode} engedélyezve={enabled_text} ma={attempts}/{budget} breaker={breaker}"
        );
    }
    let counts = worker_repo::worker_status_counts(pool).await?;
    println!(
        "függő jobok: {} (leased: {})",
        counts.jobs_pending, counts.jobs_leased
    );
    println!("karanténban: {}", counts.quarantined);
    println!("függő identitás-review: {}", counts.reviews_pending);
    Ok(())
}

/// Egyszeri worker kör kézi indítása: job-generálás + tick a DATA_DIR/worker-fixtures
/// fixture-eivel és a DemoAdapter registry-vel. Shadow policy esetén csak
/// observationök íródnak, kanonikus adat nem.
pub(crate) async fn worker_tick(
    pool: &sqlx::PgPool,
    store: &ObjectStore,
    data_dir: &str,
) -> Result<()> {
    let fixture_dir = std::path::Path::new(data_dir).join("worker-fixtures");
    let fixture = FixtureFetcher::from_dir(&fixture_dir)?;
    let fetchers = Fetchers::new(RustHttpFetcher::new("football-app-v2")?, fixture)
        .with_local_file(&football_ingest::research::default_api_root());
    // Canary/élő Soccerway-körhöz a CLI is indíthat Obscura-szervert
    // (csak engedélyezett obscura policy esetén; a feature mögött).
    #[cfg(feature = "obscura")]
    let fetchers = {
        let mut fetchers = fetchers;
        if worker_repo::has_enabled_transport(pool, Transport::Obscura.as_db_str()).await? {
            let cfg = football_ingest::obscura::ObscuraConfig::from_env();
            let fetcher = football_ingest::obscura::ObscuraFetcher::connect_managed(&cfg).await?;
            fetchers = fetchers.with_obscura(fetcher);
            println!("obscura fetcher aktív (CLI mód, önjavító)");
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
    match runner::run_cycle(pool, store, &fetchers, &adapters, uuid::Uuid::now_v7()).await? {
        Some(outcome) => println!(
            "generált={} feldolgozott={} blokkolt={} sikertelen={} halasztott={}",
            outcome.generated, outcome.processed, outcome.blocked, outcome.failed, outcome.deferred
        ),
        None => println!("worker tick kihagyva: egy másik kör már fut"),
    }
    Ok(())
}
