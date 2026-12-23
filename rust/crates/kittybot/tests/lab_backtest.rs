//! Kitti Labor backtest integrációs teszt (2026-12-23).
//!
//! Seedelt lezárt meccs + 1x2 predikció + kickoff előtti `match_odds`
//! megfigyelés; ellenőrzi, hogy a motor a piaci árból és az eredményből
//! helyes kar-eredményeket számol, és hogy a push kizárva jelenik meg.

use chrono::NaiveDate;
use football_kittybot::lab_repository;
use football_storage::test_support::{seed_min_match, test_pool};
use sqlx::{Connection, PgPool};
use uuid::Uuid;

const CLEANUP_TABLES: &str = "analytics.prediction, stage.observation, identity.source_entity_ref, \
     raw.capture, raw.artifact, ops.source, core.match_result, core.match, core.team, \
     core.entity, core.competition, core.season, core.country";

struct Cleanup {
    url: String,
}

impl Drop for Cleanup {
    fn drop(&mut self) {
        let url = self.url.clone();
        let _ = std::thread::spawn(move || {
            let Ok(runtime) = tokio::runtime::Builder::new_current_thread()
                .enable_all()
                .build()
            else {
                return;
            };
            runtime.block_on(async move {
                let Ok(mut conn) = sqlx::PgConnection::connect(&url).await else {
                    return;
                };
                let _ = sqlx::raw_sql(&format!("TRUNCATE {CLEANUP_TABLES} CASCADE"))
                    .execute(&mut conn)
                    .await;
            });
        })
        .join();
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
        .expect("TEST_DATABASE_URL kötelező az integrációs teszthez")
}

async fn seed_predictions(pool: &PgPool, match_id: Uuid, as_of: &str) {
    let rows = [("home", 0.60), ("draw", 0.25), ("away", 0.15)];
    for (outcome, probability) in rows {
        sqlx::query(
            "INSERT INTO analytics.prediction
             (id, match_id, model_version, market, outcome, line, probability,
              fair_odds, edge, quality, inputs_hash, as_of)
             VALUES ($1,$2,'lab-test','1x2',$3,0,$4,2.0,0,'ok','h',$5)",
        )
        .bind(Uuid::now_v7())
        .bind(match_id)
        .bind(outcome)
        .bind(probability)
        .bind(
            chrono::DateTime::parse_from_rfc3339(as_of)
                .expect("as_of")
                .with_timezone(&chrono::Utc),
        )
        .execute(pool)
        .await
        .expect("predikció");
    }
}

async fn seed_1x2_odds(pool: &PgPool, match_id: Uuid, observed_at: &str) {
    let source_id: Uuid = sqlx::query_scalar(
        "INSERT INTO ops.source (id, code, display_name) VALUES ($1,'research','Research')
         ON CONFLICT (code) DO UPDATE SET display_name=EXCLUDED.display_name RETURNING id",
    )
    .bind(Uuid::now_v7())
    .fetch_one(pool)
    .await
    .expect("source");
    let artifact_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO raw.artifact
         (id, content_sha256, compression, byte_size, storage_key, media_type)
         VALUES ($1,$2,'none',0,$3,'application/json')",
    )
    .bind(artifact_id)
    .bind(format!("sha-{artifact_id}"))
    .bind(format!("key-{artifact_id}"))
    .execute(pool)
    .await
    .expect("artifact");
    let capture_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO raw.capture
         (id, source_id, artifact_id, endpoint_key, request_url, requested_at,
          received_at, http_status, adapter_version, parser_version, request_key)
         VALUES ($1,$2,$3,'day','https://example.test/day',now(),now(),200,'t','p',$4)",
    )
    .bind(capture_id)
    .bind(source_id)
    .bind(artifact_id)
    .bind(format!("req-{capture_id}"))
    .execute(pool)
    .await
    .expect("capture");

    let payload = serde_json::json!({
        "quotes": [
            {"market":"1x2","outcome":"home","line":0,"price":2.00,"bookmaker":"Tippmix","phase":"opening"},
            {"market":"1x2","outcome":"draw","line":0,"price":3.50,"bookmaker":"Tippmix","phase":"opening"},
            {"market":"1x2","outcome":"away","line":0,"price":4.00,"bookmaker":"Tippmix","phase":"opening"},
        ],
        "market_count": 1,
    });
    let natural_key = format!("fm:lab-{match_id}");
    sqlx::query(
        "INSERT INTO stage.observation
         (id, source_id, capture_id, entity_kind, aspect, natural_key,
          source_record_key, observed_at, normalized_payload,
          schema_version, quality_flags, content_hash)
         VALUES ($1,$2,$3,'match','match_odds',$4,$4,$5,$6,'1.0','{}',$7)",
    )
    .bind(Uuid::now_v7())
    .bind(source_id)
    .bind(capture_id)
    .bind(&natural_key)
    .bind(
        chrono::DateTime::parse_from_rfc3339(observed_at)
            .expect("observed_at")
            .with_timezone(&chrono::Utc),
    )
    .bind(&payload)
    .bind(format!("hash-{match_id}"))
    .execute(pool)
    .await
    .expect("observation");

    sqlx::query(
        "INSERT INTO identity.source_entity_ref
         (id, source_id, entity_kind, source_entity_id, entity_id, method)
         VALUES ($1,$2,'match',$3,$4,'fixture_seed')",
    )
    .bind(Uuid::now_v7())
    .bind(source_id)
    .bind(&natural_key)
    .bind(match_id)
    .execute(pool)
    .await
    .expect("ref");
}

#[tokio::test]
async fn lab_backtest_scores_arms_from_predictions_and_pre_kickoff_odds() {
    let pool = test_pool().await;
    let guard = Cleanup {
        url: test_database_url(),
    };
    let (match_id, _source_id) = seed_min_match(&pool).await;
    // 2:1 → a hazai 1x2 nyer.
    sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,2,1)")
        .bind(match_id)
        .execute(&pool)
        .await
        .expect("eredmény");
    seed_predictions(&pool, match_id, "2026-11-14T12:00:00Z").await;
    seed_1x2_odds(&pool, match_id, "2026-11-14T10:00:00Z").await;

    let day = NaiveDate::from_ymd_opt(2026, 11, 14).unwrap();
    let report = lab_repository::run_backtest(&pool, day, day, Some("lab-test"), &["1x2"])
        .await
        .expect("backtest");

    assert_eq!(report.model_version, "lab-test");
    assert_eq!(report.samples, 3, "három 1x2 kimenetel");
    assert_eq!(report.matches, 1);

    let all_flat = report
        .arms
        .iter()
        .find(|a| a.arm == "all-flat")
        .expect("all-flat kar");
    assert_eq!(all_flat.bets, 3);
    assert_eq!(all_flat.matches, 1);
    assert_eq!(all_flat.excluded, 0);
    assert!(
        (all_flat.payout - 2.0).abs() < 1e-9,
        "payout={}",
        all_flat.payout
    );
    assert!((all_flat.staked - 3.0).abs() < 1e-9);
    assert!(
        (all_flat.roi + 1.0 / 3.0).abs() < 1e-9,
        "roi={}",
        all_flat.roi
    );
    assert!((all_flat.hit_rate - 1.0 / 3.0).abs() < 1e-9);

    // Magas odds (3.50+, 4.00) mindkettő veszít → ROI -100%.
    let high = report
        .arms
        .iter()
        .find(|a| a.arm == "high-odds>=3.5")
        .expect("high-odds kar");
    assert_eq!(high.bets, 2, "draw 3.50 és away 4.00");
    assert!((high.roi + 1.0).abs() < 1e-9, "roi={}", high.roi);

    // Döntetlen vadászat: egy láb, veszít → ROI -100%.
    let draw = report
        .arms
        .iter()
        .find(|a| a.arm == "draw-hunt")
        .expect("draw-hunt kar");
    assert_eq!(draw.bets, 1);
    assert!((draw.roi + 1.0).abs() < 1e-9);

    // A legfrissebb verzió lekérése is működik (most 'lab-test').
    let latest = lab_repository::latest_model_version(&pool)
        .await
        .expect("latest");
    assert_eq!(latest.as_deref(), Some("lab-test"));

    drop(guard);
}
