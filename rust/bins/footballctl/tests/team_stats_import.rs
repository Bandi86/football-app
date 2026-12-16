//! Regressziós teszt a team-stats-import szelethez: valódi CLI-folyamat a
//! teszt-DB-n, helyi research JSON-ból, dry-run + apply + idempotencia.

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
            std::env::temp_dir().join(format!("footballctl-team-stats-{}", Uuid::now_v7())),
        )
        .output()
        .expect("a footballctl futtatása");
    (
        String::from_utf8_lossy(&output.stdout).into_owned(),
        output.status.success(),
    )
}

#[tokio::test]
async fn team_stats_import_dry_run_apply_and_idempotent() {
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
    sqlx::query(
        "INSERT INTO identity.source_entity_ref
         (id, source_id, entity_kind, source_entity_id, entity_id, method)
         VALUES ($1,$2,'match','espn:999',$3,'fixture_seed')",
    )
    .bind(Uuid::now_v7())
    .bind(research_id)
    .bind(match_id)
    .execute(&pool)
    .await
    .expect("match ref");

    let api_dir = std::env::temp_dir().join(format!("research-api-{}", Uuid::now_v7()));
    let day_dir = api_dir.join("matches/2026/12/10");
    std::fs::create_dir_all(&day_dir).expect("day dir");
    let doc = serde_json::json!({
        "id": "espn:999",
        "meta": {"generated_at": "2026-12-11T06:37:52Z"},
        "team_statistics": {
            "home": [
                {"name": "possessionPct", "label": "Possession", "value": "67.8"},
                {"name": "totalPasses", "label": "Passes", "value": "458"},
                {"name": "passPct", "label": "Pass Completion %", "value": "0.9"},
                {"name": "weird", "label": "Weird", "value": "11/20"}
            ],
            "away": [
                {"name": "possessionPct", "label": "Possession", "value": "32.2"},
                {"name": "saves", "label": "Saves", "value": "4"}
            ]
        }
    });
    std::fs::write(
        day_dir.join("2026-12-10_test-vs-test_espn999.json"),
        serde_json::to_vec(&doc).unwrap(),
    )
    .expect("doc write");

    let (dry_out, dry_ok) = run_cli(
        &api_dir,
        &[
            "team-stats-import",
            "--from",
            "2026-12-10",
            "--to",
            "2026-12-10",
        ],
    );
    assert!(dry_ok, "{dry_out}");
    assert!(dry_out.contains("dry-run"), "{dry_out}");
    assert!(dry_out.contains("5 stat sor"), "{dry_out}");
    let count_dry: i64 = sqlx::query_scalar("SELECT count(*) FROM fact.match_team_stats")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(count_dry, 0, "dry-run nem írhat");

    let (apply_out, apply_ok) = run_cli(
        &api_dir,
        &[
            "team-stats-import",
            "--from",
            "2026-12-10",
            "--to",
            "2026-12-10",
            "--apply",
        ],
    );
    assert!(apply_ok, "{apply_out}");
    assert!(
        apply_out.contains("5 stat sor / 1 írt meccs"),
        "{apply_out}"
    );

    let rows: Vec<(String, String, String)> = sqlx::query_as(
        "SELECT side, stat_key, value::text FROM fact.match_team_stats
          WHERE match_id=$1 AND source_id=$2 ORDER BY side, stat_key",
    )
    .bind(match_id)
    .bind(research_id)
    .fetch_all(&pool)
    .await
    .unwrap();
    assert_eq!(rows.len(), 5);
    assert!(rows.contains(&("home".into(), "possessionPct".into(), "67.8".into())));
    assert!(rows.contains(&("away".into(), "saves".into(), "4".into())));
    assert!(
        !rows.iter().any(|r| r.1 == "weird"),
        "nem numerikus kimarad"
    );

    let audit: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM ops.audit_event WHERE action='team_stats_import' AND subject_id=$1",
    )
    .bind(match_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(audit, 1);

    let (again_out, again_ok) = run_cli(
        &api_dir,
        &[
            "team-stats-import",
            "--from",
            "2026-12-10",
            "--to",
            "2026-12-10",
            "--apply",
        ],
    );
    assert!(again_ok, "{again_out}");
    let count_again: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM fact.match_team_stats WHERE match_id=$1 AND source_id=$2",
    )
    .bind(match_id)
    .bind(research_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(count_again, 5, "idempotens: nincs duplikált sor");

    let _ = std::fs::remove_dir_all(&api_dir);
}
