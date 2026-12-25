//! GET /v1/ops/data-catalog és /v1/ops/data-catalog/issues — jogosítás és szűrők.
//! A test_pool() miatt --test-threads=1 kötelező.

use axum::{
    Router,
    body::Body,
    http::{Request, StatusCode, header},
};
use football_api::{AppState, router};
use football_storage::test_support::{seed_min_match, test_pool};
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
async fn data_catalog_requires_ops_token_and_returns_hierarchy_and_issues() {
    let pool = test_pool().await;
    let (match_id, _) = seed_min_match(&pool).await;
    let competition: String = sqlx::query_scalar::<_, sqlx::types::Uuid>(
        "SELECT competition_id FROM core.match WHERE id=$1",
    )
    .bind(match_id)
    .fetch_one(&pool)
    .await
    .unwrap()
    .to_string();
    let app = app(pool);

    let (status, _) = get(&app, "/v1/ops/data-catalog", None).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    let (status, _) = get(&app, "/v1/ops/data-catalog", Some("read-test")).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    let (status, _) = get(&app, "/v1/ops/data-catalog/issues", None).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);

    let (status, body) = get(
        &app,
        &format!("/v1/ops/data-catalog?country=HU&competition={competition}"),
        Some("ops-test"),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["totals"]["matches"], 1);
    assert_eq!(body["countries"].as_array().unwrap().len(), 1);
    assert_eq!(body["countries"][0]["code"], "HU");
    assert_eq!(body["competitions"][0]["name"], "NB I");

    let (status, body) = get(
        &app,
        "/v1/ops/data-catalog/issues?kind=all&limit=10",
        Some("ops-test"),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert!(!body.as_array().unwrap().is_empty());
}
