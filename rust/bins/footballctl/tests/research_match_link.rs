//! Integrációs teszt a research-match-link szelethez: exact kickoff + csapatnév
//! kötés, date_only azonos napú kötés, dry-run/apply/idempotencia, audit, majd
//! a team-stats-import ezzel a ref-fel már megtalálja a kanonikus meccset.

use std::process::Command;

use football_storage::test_support::{seed_min_match, test_pool};
use uuid::Uuid;

fn run_cli(api_dir: &std::path::Path, args: &[&str]) -> (String, bool) {
    let database_url = std::env::var("TEST_DATABASE_URL")
        .expect("TEST_DATABASE_URL kötelező az integrációs teszthez");
    let output = Command::new(env!("CARGO_BIN_EXE_footballctl"))
        .args(args)
        .env("DATABASE_URL", &database_url)
        .env("FOOTBALL_RESEARCH_API_DIR", api_dir)
        .env(
            "DATA_DIR",
            std::env::temp_dir().join(format!("footballctl-link-{}", Uuid::now_v7())),
        )
        .output()
        .expect("a footballctl futtatása");
    (
        String::from_utf8_lossy(&output.stdout).into_owned(),
        output.status.success(),
    )
}

fn write_doc(api_dir: &std::path::Path, kickoff_utc: &str) -> std::path::PathBuf {
    let day_dir = api_dir.join("matches/2026/11/14");
    std::fs::create_dir_all(&day_dir).expect("day dir");
    let doc = serde_json::json!({
        "id": "espn:777",
        "meta": {"generated_at": "2026-11-15T08:00:00Z"},
        "match": {
            "kickoff": {"utc": kickoff_utc},
            "teams": {
                "home": {"name": "Újpest"},
                "away": {"name": "Győr"}
            }
        },
        "team_statistics": {
            "home": [{"name": "possessionPct", "value": "55.0"}],
            "away": [{"name": "possessionPct", "value": "45.0"}]
        }
    });
    let path = day_dir.join("2026-11-14_ujpest-vs-gyor_espn777.json");
    std::fs::write(&path, serde_json::to_vec(&doc).unwrap()).expect("doc write");
    path
}

#[tokio::test]
async fn exact_kickoff_link_then_team_stats_import() {
    let pool = test_pool().await;
    let (match_id, _seed_source) = seed_min_match(&pool).await;
    let research_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO ops.source (id, code, display_name) VALUES ($1,'research','Research')",
    )
    .bind(research_id)
    .execute(&pool)
    .await
    .expect("research source");

    let api_dir = std::env::temp_dir().join(format!("research-link-api-{}", Uuid::now_v7()));
    write_doc(&api_dir, "2026-11-14T18:00:00Z");

    let (dry_out, dry_ok) = run_cli(
        &api_dir,
        &[
            "research-match-link",
            "--from",
            "2026-11-14",
            "--to",
            "2026-11-14",
        ],
    );
    assert!(dry_ok, "{dry_out}");
    assert!(dry_out.contains("dry-run"), "{dry_out}");
    assert!(dry_out.contains("1 exact kickoff"), "{dry_out}");
    let count_dry: i64 =
        sqlx::query_scalar("SELECT count(*) FROM identity.source_entity_ref WHERE source_id=$1")
            .bind(research_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(count_dry, 0, "dry-run nem írhat");

    let (apply_out, apply_ok) = run_cli(
        &api_dir,
        &[
            "research-match-link",
            "--from",
            "2026-11-14",
            "--to",
            "2026-11-14",
            "--apply",
        ],
    );
    assert!(apply_ok, "{apply_out}");
    assert!(apply_out.contains("1 exact kickoff"), "{apply_out}");
    assert!(apply_out.contains("1 írt"), "{apply_out}");

    let linked: (Uuid, String) = sqlx::query_as(
        "SELECT entity_id, method FROM identity.source_entity_ref
          WHERE source_id=$1 AND entity_kind='match' AND source_entity_id='espn:777'",
    )
    .bind(research_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(linked.0, match_id);
    assert_eq!(linked.1, "exact_external_id");
    let audit: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM ops.audit_event WHERE action='research_match_link' AND subject_id=$1",
    )
    .bind(match_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(audit, 1);

    let (again_out, again_ok) = run_cli(
        &api_dir,
        &[
            "research-match-link",
            "--from",
            "2026-11-14",
            "--to",
            "2026-11-14",
            "--apply",
        ],
    );
    assert!(again_ok, "{again_out}");
    assert!(again_out.contains("1 már linkelt"), "{again_out}");

    // A team-stats-import a frissen létrejött research refen keresztül már
    // megtalálja a kanonikus meccset.
    let (ts_out, ts_ok) = run_cli(
        &api_dir,
        &[
            "team-stats-import",
            "--from",
            "2026-11-14",
            "--to",
            "2026-11-14",
            "--apply",
        ],
    );
    assert!(ts_ok, "{ts_out}");
    assert!(ts_out.contains("2 stat sor / 1 írt meccs"), "{ts_out}");
    let stored: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM fact.match_team_stats WHERE match_id=$1 AND source_id=$2",
    )
    .bind(match_id)
    .bind(research_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(stored, 2);

    let _ = std::fs::remove_dir_all(&api_dir);
}

#[tokio::test]
async fn date_only_canonical_links_on_same_local_date() {
    let pool = test_pool().await;
    let (match_id, _seed_source) = seed_min_match(&pool).await;
    sqlx::query(
        "UPDATE core.match SET kickoff_precision='date_only', kickoff_at='2026-11-14T12:00:00Z'
          WHERE id=$1",
    )
    .bind(match_id)
    .execute(&pool)
    .await
    .unwrap();
    let research_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO ops.source (id, code, display_name) VALUES ($1,'research','Research')",
    )
    .bind(research_id)
    .execute(&pool)
    .await
    .expect("research source");

    let api_dir = std::env::temp_dir().join(format!("research-link-date-{}", Uuid::now_v7()));
    write_doc(&api_dir, "2026-11-14T18:00:00Z");
    let (out, ok) = run_cli(
        &api_dir,
        &[
            "research-match-link",
            "--from",
            "2026-11-14",
            "--to",
            "2026-11-14",
            "--apply",
        ],
    );
    assert!(ok, "{out}");
    assert!(out.contains("1 azonos napú date_only"), "{out}");
    let audit_rule: String = sqlx::query_scalar(
        "SELECT detail->>'rule' FROM ops.audit_event
          WHERE action='research_match_link' AND subject_id=$1",
    )
    .bind(match_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(audit_rule, "same_local_date_date_only_team_names");
    let linked: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM identity.source_entity_ref
          WHERE source_id=$1 AND entity_id=$2 AND source_entity_id='espn:777'",
    )
    .bind(research_id)
    .bind(match_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(linked, 1);

    let _ = std::fs::remove_dir_all(&api_dir);
}
