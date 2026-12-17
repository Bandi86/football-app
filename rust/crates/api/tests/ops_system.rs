//! U4: GET /v1/ops/system — read-only rendszer-egészség aggregátum.
//! A test_pool() miatt --test-threads=1 kötelező.

use axum::{
    Router,
    body::Body,
    http::{Request, StatusCode, header},
};
use chrono::{TimeZone, Utc};
use football_api::{AppState, router};
use football_storage::test_support::{seed_min_match, test_pool};
use http_body_util::BodyExt;
use serde_json::{Value, json};
use tower::ServiceExt;
use uuid::Uuid;

fn app(pool: sqlx::PgPool) -> Router {
    router(AppState {
        pool,
        read_token: "read-test".into(),
        ops_token: "ops-test".into(),
        data_dir: std::env::temp_dir(),
    })
}

async fn get(app: &Router, uri: &str, token: Option<&str>) -> (StatusCode, Value) {
    let mut builder = Request::builder().method("GET").uri(uri);
    if let Some(token) = token {
        builder = builder.header(header::AUTHORIZATION, format!("Bearer {token}"));
    }
    let response = app
        .clone()
        .oneshot(builder.body(Body::empty()).unwrap())
        .await
        .unwrap();
    let status = response.status();
    let bytes = response.into_body().collect().await.unwrap().to_bytes();
    (
        status,
        serde_json::from_slice(&bytes).unwrap_or(Value::Null),
    )
}

#[tokio::test]
async fn system_snapshot_distinguishes_zero_from_unknown_and_aggregates_gates() {
    let pool = test_pool().await;
    let (match_id, _) = seed_min_match(&pool).await;

    // Publish gate-ek: 3 withheld (két külön ok + egy blocker nélküli),
    // 1 provisional és 1 verified. Ugyanahhoz a meccshez eltérő publikációs
    // napokkal, a (match_id, publish_date) egyediség miatt.
    let gates = [
        (
            "2026-11-14",
            "withheld",
            json!([{"rule_key":"MATCH_RESULT_REQUIRED"}]),
        ),
        (
            "2026-11-15",
            "withheld",
            json!([{"rule_key":"RESULT_STATUS_INVARIANT"}]),
        ),
        ("2026-11-16", "withheld", json!([])),
        ("2026-11-17", "provisional_publish", json!([])),
        ("2026-11-18", "verified_publish", json!([])),
    ];
    for (date, state, blockers) in gates {
        sqlx::query(
            "INSERT INTO ops.publish_gate
               (id, match_id, publish_date, state, rule_set_version, blockers, evaluated_at)
             VALUES ($1,$2,$3::date,$4,'test',$5,now())",
        )
        .bind(Uuid::now_v7())
        .bind(match_id)
        .bind(date)
        .bind(state)
        .bind(blockers)
        .execute(&pool)
        .await
        .unwrap();
    }

    let app = app(pool.clone());

    let (status, _) = get(&app, "/v1/ops/system", None).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    let (status, _) = get(&app, "/v1/ops/system", Some("read-test")).await;
    assert_eq!(
        status,
        StatusCode::UNAUTHORIZED,
        "read token nem láthat rendszer-egészséget"
    );

    // Még nincs függő job és még nem volt worker tick: a nulla és az ismeretlen külön látszik.
    let (status, body) = get(&app, "/v1/ops/system", Some("ops-test")).await;
    assert_eq!(status, StatusCode::OK);
    assert!(body["as_of"].is_string());
    assert_eq!(body["database"]["matches"], 1);
    assert_eq!(body["database"]["teams"], 2);
    assert_eq!(body["database"]["issues"], 0);
    assert_eq!(body["database"]["audit_events"], 0);
    assert!(body["database"]["size_bytes"].as_i64().unwrap() > 0);
    assert_eq!(body["publish_gates"]["withheld"], 3);
    assert_eq!(body["publish_gates"]["provisional_publish"], 1);
    assert_eq!(body["publish_gates"]["verified_publish"], 1);
    assert_eq!(body["publish_gates"]["quarantined"], 0);
    assert_eq!(body["withheld_without_blocker"], 1);
    let reasons = body["withheld_reasons"].as_array().unwrap();
    assert_eq!(reasons.len(), 2);
    let reason_sum: i64 = reasons
        .iter()
        .map(|reason| reason["count"].as_i64().unwrap())
        .sum();
    assert_eq!(reason_sum, 2);
    assert!(
        reasons
            .iter()
            .any(|r| r["rule_key"] == "MATCH_RESULT_REQUIRED")
    );
    assert!(
        reasons
            .iter()
            .any(|r| r["rule_key"] == "RESULT_STATUS_INVARIANT")
    );
    assert_eq!(body["worker"]["pending_jobs"], 0);
    assert_eq!(body["worker"]["leased_jobs"], 0);
    assert_eq!(body["worker"]["failed_jobs"], 0);
    assert!(
        body["worker"]["next_run_at"].is_null(),
        "nincs függő job: next_run_at null, nem nulla"
    );
    assert_eq!(body["worker"]["next_runs"].as_array().unwrap().len(), 0);
    assert!(body["worker"]["last_tick_at"].is_null());
    assert!(body["daemon"]["started_at"].is_string());
    assert!(body["daemon"]["uptime_seconds"].as_i64().unwrap() >= 0);
    assert!(body["daemon"]["pid"].as_i64().unwrap() > 0);

    // Forrás-policy és jobok: a legkorábbi függő due_at lesz a következő futás.
    sqlx::query(
        "INSERT INTO ops.source_policy
           (source_slug, transport, mode, daily_budget, min_delay_ms, jitter_ms,
            breaker_threshold, breaker_cooldown_secs, adapter_version, parser_version,
            enabled)
         VALUES ('sys_test','rust_http','live',10,1000,10,3,60,'a1','p1',true)",
    )
    .execute(&pool)
    .await
    .unwrap();
    let early = Utc.with_ymd_and_hms(2026, 12, 1, 9, 0, 0).unwrap();
    let late = Utc.with_ymd_and_hms(2026, 12, 1, 10, 0, 0).unwrap();
    for (status, due, window) in [
        ("pending", late, "p2"),
        ("pending", early, "p1"),
        ("leased", early, "l1"),
        ("failed", early, "f1"),
    ] {
        sqlx::query(
            "INSERT INTO ops.job
               (id, source_slug, domain, entity_key, event_type, time_window, due_at, status)
             VALUES ($1,'sys_test','day','hu','discovery',$2,$3,$4)",
        )
        .bind(Uuid::now_v7())
        .bind(window)
        .bind(due)
        .bind(status)
        .execute(&pool)
        .await
        .unwrap();
    }
    football_api::telemetry::record_worker_tick_now();

    let (status, body) = get(&app, "/v1/ops/system", Some("ops-test")).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["worker"]["pending_jobs"], 2);
    assert_eq!(body["worker"]["leased_jobs"], 1);
    assert_eq!(body["worker"]["failed_jobs"], 1);
    assert_eq!(body["worker"]["next_run_at"], "2026-12-01T09:00:00Z");
    let next_runs = body["worker"]["next_runs"].as_array().unwrap();
    assert_eq!(next_runs.len(), 1);
    assert_eq!(next_runs[0]["source_slug"], "sys_test");
    assert_eq!(next_runs[0]["due_at"], "2026-12-01T09:00:00Z");
    assert!(body["worker"]["last_tick_at"].is_string());
}
