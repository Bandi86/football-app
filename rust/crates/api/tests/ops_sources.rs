//! GET /v1/ops/sources — gazdag forrás-egészség integrációs tesztje.
//! A test_pool() miatt --test-threads=1 kötelező.

use axum::{
    Router,
    body::Body,
    http::{Request, StatusCode, header},
};
use chrono::{Duration, Utc};
use football_api::{AppState, router};
use football_storage::test_support::test_pool;
use http_body_util::BodyExt;
use serde_json::Value;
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
async fn ops_sources_report_rich_health_and_distinguish_missing_budget() {
    let pool = test_pool().await;
    let now = Utc::now();
    let quarantined_at = now - Duration::minutes(45);

    for (slug, budget) in [("src_budget", 5), ("src_nobudget", 0)] {
        sqlx::query(
            "INSERT INTO ops.source_policy
               (source_slug, transport, mode, daily_budget, min_delay_ms, jitter_ms,
                breaker_threshold, breaker_cooldown_secs, adapter_version, parser_version,
                enabled)
             VALUES ($1,'rust_http','live',$2,1000,10,3,60,'a1','p1',true)",
        )
        .bind(slug)
        .bind(budget)
        .execute(&pool)
        .await
        .unwrap();
    }

    sqlx::query(
        "INSERT INTO ops.breaker_state
           (source_slug, state, failure_count, opened_at, next_probe_at)
         VALUES ('src_budget','open',3,$1,$2)",
    )
    .bind(now - Duration::minutes(30))
    .bind(now + Duration::minutes(10))
    .execute(&pool)
    .await
    .unwrap();

    let ledger = [
        (
            "success",
            now - Duration::hours(2),
            Some(200i16),
            Some(5000i64),
            Some(120i64),
        ),
        ("timeout", now - Duration::hours(1), None, None, None),
        (
            "quota_blocked",
            now - Duration::minutes(30),
            None,
            None,
            None,
        ),
        (
            "breaker_open",
            now - Duration::minutes(20),
            None,
            None,
            None,
        ),
    ];
    for (index, (outcome, at, http_status, bytes, latency)) in ledger.into_iter().enumerate() {
        sqlx::query(
            "INSERT INTO ops.fetch_ledger
               (id, source_slug, request_key, attempted_at, outcome, http_status,
                byte_size, latency_ms)
             VALUES ($1,'src_budget',$2,$3,$4,$5,$6,$7)",
        )
        .bind(Uuid::now_v7())
        .bind(format!("key-{index}"))
        .bind(at)
        .bind(outcome)
        .bind(http_status)
        .bind(bytes)
        .bind(latency)
        .execute(&pool)
        .await
        .unwrap();
    }

    for (state, updated_at, count) in [
        ("done", now - Duration::hours(3), 2),
        ("failed", now - Duration::hours(2), 1),
        ("quarantined", quarantined_at, 1),
    ] {
        for index in 0..count {
            sqlx::query(
                "INSERT INTO ops.coverage_slot
                   (source_slug, entity_type, data_kind, time_window, state, updated_at)
                 VALUES ('src_budget','match','odds',$1,$2,$3)",
            )
            .bind(format!("w-{state}-{index}"))
            .bind(state)
            .bind(updated_at)
            .execute(&pool)
            .await
            .unwrap();
        }
    }

    let next_job = now + Duration::minutes(25);
    for (status, due_at, window) in [
        ("pending", next_job, "j1"),
        ("pending", next_job + Duration::hours(1), "j2"),
        ("done", now - Duration::hours(1), "j3"),
    ] {
        sqlx::query(
            "INSERT INTO ops.job
               (id, source_slug, domain, entity_key, event_type, time_window, due_at, status)
             VALUES ($1,'src_budget','day','hu','discovery',$2,$3,$4)",
        )
        .bind(Uuid::now_v7())
        .bind(window)
        .bind(due_at)
        .bind(status)
        .execute(&pool)
        .await
        .unwrap();
    }

    let app = app(pool);

    let (status, _) = get(&app, "/v1/ops/sources", None).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    let (status, _) = get(&app, "/v1/ops/sources", Some("read-test")).await;
    assert_eq!(
        status,
        StatusCode::UNAUTHORIZED,
        "read token nem láthat ops forrás-egészséget"
    );

    let (status, body) = get(&app, "/v1/ops/sources", Some("ops-test")).await;
    assert_eq!(status, StatusCode::OK);
    assert!(body["as_of"].is_string());
    let sources = body["sources"].as_array().unwrap();
    assert_eq!(sources.len(), 2);

    let budget = &sources[0];
    assert_eq!(budget["source_slug"], "src_budget");
    assert_eq!(budget["transport"], "rust_http");
    assert_eq!(budget["daily_budget"], 5);
    assert_eq!(budget["attempts_today"], 2);
    assert_eq!(budget["remaining_quota"], 3);
    assert_eq!(budget["breaker"]["state"], "open");
    assert_eq!(budget["breaker"]["failure_count"], 3);
    assert!(budget["breaker"]["opened_at"].is_string());
    assert!(budget["breaker"]["next_probe_at"].is_string());
    assert_eq!(budget["last_success"]["latency_ms"], 120);
    assert_eq!(budget["last_success"]["byte_size"], 5000);
    assert_eq!(budget["last_error"]["outcome"], "timeout");
    assert!(budget["last_error"]["http_status"].is_null());
    assert_eq!(budget["quota_blocked_24h"], 1);
    assert_eq!(budget["breaker_open_24h"], 1);
    assert_eq!(budget["coverage"]["total"], 4);
    assert_eq!(budget["coverage"]["done"], 2);
    assert_eq!(budget["coverage"]["failed"], 1);
    assert_eq!(budget["coverage"]["quarantined"], 1);
    assert_eq!(budget["coverage"]["stale"], 0);
    assert!(budget["latest_quarantined_at"].is_string());
    assert_eq!(budget["pending_jobs"], 2);
    assert!(budget["next_job_at"].is_string());
    assert!(budget["last_attempt"]["at"].is_string());

    let no_budget = &sources[1];
    assert_eq!(no_budget["source_slug"], "src_nobudget");
    assert!(
        no_budget["daily_budget"].is_null(),
        "a 0 keret = nincs keret, nem 0"
    );
    assert!(no_budget["remaining_quota"].is_null());
    assert!(
        no_budget["last_success"].is_null(),
        "nincs találat = null, nem hamis siker"
    );
    assert!(no_budget["last_error"].is_null());
    assert_eq!(no_budget["coverage"]["total"], 0);
    assert_eq!(no_budget["coverage"]["done"], 0);
    assert!(no_budget["latest_quarantined_at"].is_null());
    assert_eq!(no_budget["pending_jobs"], 0);
    assert!(no_budget["next_job_at"].is_null());
}
