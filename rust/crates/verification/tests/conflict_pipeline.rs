use football_ingest::canonicalize::Canonicalizer;
use football_ingest::fixture::{FixtureAdapter, FixtureSource};
use football_storage::object_store::ObjectStore;
use football_storage::test_support::test_pool;
use football_verification::conflict::load_material_values;
use football_verification::engine::{VerificationContext, VerificationEngine};
use football_verification::rules::default_rules;

#[tokio::test]
async fn conflicting_sources_produce_blocker_and_withheld_gate() {
    let pool = test_pool().await;
    let temp = tempfile::tempdir().unwrap();
    let store = ObjectStore::new(temp.path()).unwrap();
    let fixture_path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../../tests/fixtures/fixture_a_day.json");
    let conflict_path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../../tests/fixtures/fixture_c_conflict.json");

    FixtureAdapter::ingest(&pool, &store, &fixture_path)
        .await
        .unwrap();
    FixtureAdapter::ingest(&pool, &store, &conflict_path)
        .await
        .unwrap();

    let fixture_a: FixtureSource =
        serde_json::from_slice(&std::fs::read(&fixture_path).unwrap()).unwrap();
    let fixture_c: FixtureSource =
        serde_json::from_slice(&std::fs::read(&conflict_path).unwrap()).unwrap();
    let day_a = Canonicalizer::materialize(
        &pool,
        &football_ingest::normalized::NormalizedDay::from(&fixture_a),
    )
    .await
    .unwrap();
    let day_c = Canonicalizer::materialize(
        &pool,
        &football_ingest::normalized::NormalizedDay::from(&fixture_c),
    )
    .await
    .unwrap();
    assert_eq!(day_a.matches[0].match_id, day_c.matches[0].match_id);

    let values = load_material_values(&pool, day_a.matches[0].match_id)
        .await
        .unwrap();
    let context = VerificationContext {
        snapshot: &day_a.matches[0].snapshot,
        home_identity_exact: true,
        away_identity_exact: true,
        duplicate_match_count: 0,
        home_team_name: None,
        away_team_name: None,
        home_team_country: None,
        away_team_country: None,
        competition_country: None,
        competition_member_countries: None,
        source_values: &values,
        source_trust: &[],
        odds_values: &[],
        odds_tolerance: 0.0,
        resolved_fields: &[],
    };
    let report = VerificationEngine::run(&default_rules(), &context);

    assert!(
        report
            .findings
            .iter()
            .any(|f| f.rule_key == "MATERIAL_SOURCE_CONFLICT")
    );
    let state = football_verification::gate::evaluate_and_persist_gate(
        &pool,
        day_a.matches[0].match_id,
        chrono::NaiveDate::from_ymd_opt(2026, 11, 9).unwrap(),
        &report,
        "verification-1.0",
    )
    .await
    .unwrap();
    assert_eq!(state, football_domain::PublishState::Withheld);
}

/// S2: a persist_report a megszűnt blokkerek fact.conflict sorait
/// automatikusan lezárja, a még aktív blokkerét nyitva hagyja.
#[tokio::test]
async fn persist_report_resolves_conflicts_that_are_no_longer_blockers() {
    use football_domain::{Finding, VerificationReport};
    use football_verification::persist::persist_report;

    let pool = test_pool().await;
    let match_id = uuid::Uuid::now_v7();
    let blocked = VerificationReport {
        findings: vec![
            Finding::blocker("MATERIAL_SOURCE_CONFLICT", "kickoff_at", "kickoff ütközés"),
            Finding::blocker("MATERIAL_SOURCE_CONFLICT", "result", "eredmény ütközés"),
        ],
    };
    persist_report(&pool, match_id, &blocked, "verification-test-1.0")
        .await
        .unwrap();
    let unresolved: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM fact.conflict
          WHERE subject_kind='match' AND subject_id=$1 AND status='unresolved'",
    )
    .bind(match_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(unresolved, 2);

    // Második futás: a kickoff blokker megszűnt, az eredmény blokker marad.
    let partial = VerificationReport {
        findings: vec![Finding::blocker(
            "MATERIAL_SOURCE_CONFLICT",
            "result",
            "eredmény ütközés",
        )],
    };
    persist_report(&pool, match_id, &partial, "verification-test-1.1")
        .await
        .unwrap();
    let kickoff: (
        String,
        Option<chrono::DateTime<chrono::Utc>>,
        Option<String>,
    ) = sqlx::query_as(
        "SELECT status, resolved_at, resolution_reason FROM fact.conflict
              WHERE subject_kind='match' AND subject_id=$1 AND field_key='kickoff_at'",
    )
    .bind(match_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(kickoff.0, "resolved_auto");
    assert!(kickoff.1.is_some());
    assert!(kickoff.2.unwrap().contains("verification-test-1.1"));
    let result_status: String = sqlx::query_scalar(
        "SELECT status FROM fact.conflict
          WHERE subject_kind='match' AND subject_id=$1 AND field_key='result'",
    )
    .bind(match_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(result_status, "unresolved");

    // Harmadik futás: nincs blokker, minden nyitott konfliktus lezárul.
    persist_report(
        &pool,
        match_id,
        &VerificationReport { findings: vec![] },
        "verification-test-1.2",
    )
    .await
    .unwrap();
    let unresolved: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM fact.conflict
          WHERE subject_kind='match' AND subject_id=$1 AND status='unresolved'",
    )
    .bind(match_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(unresolved, 0);
}

#[tokio::test]
async fn resolved_material_conflict_no_longer_blocks_the_rule() {
    let pool = test_pool().await;
    let temp = tempfile::tempdir().unwrap();
    let store = ObjectStore::new(temp.path()).unwrap();
    let fixture_path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../../tests/fixtures/fixture_a_day.json");
    let conflict_path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../../tests/fixtures/fixture_c_conflict.json");
    FixtureAdapter::ingest(&pool, &store, &fixture_path)
        .await
        .unwrap();
    FixtureAdapter::ingest(&pool, &store, &conflict_path)
        .await
        .unwrap();
    let fixture_a: FixtureSource =
        serde_json::from_slice(&std::fs::read(&fixture_path).unwrap()).unwrap();
    let day_a = Canonicalizer::materialize(
        &pool,
        &football_ingest::normalized::NormalizedDay::from(&fixture_a),
    )
    .await
    .unwrap();
    let match_id = day_a.matches[0].match_id;
    let winner: uuid::Uuid = sqlx::query_scalar(
        "SELECT observation_id FROM fact.provenance
          WHERE subject_kind='match' AND subject_id=$1 LIMIT 1",
    )
    .bind(match_id)
    .fetch_one(&pool)
    .await
    .unwrap();

    // Üres indoklás és idegen megfigyelés: fail-closed.
    assert!(
        football_verification::conflict::resolve_conflict(&pool, match_id, "match", winner, "  ",)
            .await
            .is_err()
    );
    assert!(
        football_verification::conflict::resolve_conflict(
            &pool,
            match_id,
            "match",
            uuid::Uuid::now_v7(),
            "idegen megfigyelés",
        )
        .await
        .is_err()
    );

    football_verification::conflict::resolve_conflict(
        &pool,
        match_id,
        "match",
        winner,
        "S26: forrásprioritás alapján a megfigyelés nyert (teszt)",
    )
    .await
    .unwrap();
    let fields = football_verification::conflict::load_resolved_fields(&pool, match_id)
        .await
        .unwrap();
    assert!(fields.iter().any(|f| f == "match"));

    let values = load_material_values(&pool, match_id).await.unwrap();
    let context = VerificationContext {
        snapshot: &day_a.matches[0].snapshot,
        home_identity_exact: true,
        away_identity_exact: true,
        duplicate_match_count: 0,
        home_team_name: None,
        away_team_name: None,
        home_team_country: None,
        away_team_country: None,
        competition_country: None,
        competition_member_countries: None,
        source_values: &values,
        source_trust: &[],
        odds_values: &[],
        odds_tolerance: 0.0,
        resolved_fields: &fields,
    };
    let report = VerificationEngine::run(&default_rules(), &context);
    assert!(
        !report
            .findings
            .iter()
            .any(|f| f.rule_key == "MATERIAL_SOURCE_CONFLICT")
    );
}
