//! GET /v1/ops/forebet-audit — jogosítás és válaszforma.
//! A test_pool() miatt --test-threads=1 kötelező.

use axum::{
    Router,
    body::Body,
    http::{Request, StatusCode, header},
};
use football_api::{AppState, router};
use football_storage::test_support::test_pool;
use http_body_util::BodyExt;
use serde_json::Value;
use tower::ServiceExt;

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
async fn forebet_audit_requires_ops_token_and_returns_empty_log_shape() {
    let pool = test_pool().await;
    let app = app(pool);
    let (status, _) = get(&app, "/v1/ops/forebet-audit", None).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    let (status, _) = get(&app, "/v1/ops/forebet-audit", Some("read-test")).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    let (status, body) = get(
        &app,
        "/v1/ops/forebet-audit?date=2026-12-20",
        Some("ops-test"),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["date"], "2026-12-20");
    assert_eq!(body["logged"], false);
    assert_eq!(body["total"], 0);
    assert_eq!(body["problem_rows"], 0);
    assert!(body["problems"].as_array().unwrap().is_empty());
    assert!(body["pending_reviews"].as_array().unwrap().is_empty());
}
