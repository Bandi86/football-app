//! S9: a helyi AI végpont jogosítása és bemenet-ellenőrzése.
//! A tényleges modellhívás nem része ennek a tesztnek (nincs hálózat).

use axum::body::Body;
use axum::http::{Request, StatusCode};
use football_api::{AppState, router};
use football_storage::test_support::test_pool;
use tower::ServiceExt;

fn app(pool: sqlx::PgPool) -> axum::Router {
    router(AppState {
        pool,
        read_token: "read-test".into(),
        ops_token: "ops-test".into(),
        data_dir: std::env::temp_dir(),
    })
}

async fn post(app: &axum::Router, token: Option<&str>, body: &str) -> StatusCode {
    let mut builder = Request::builder()
        .method("POST")
        .uri("/v1/ai/ask")
        .header("content-type", "application/json");
    if let Some(token) = token {
        builder = builder.header("authorization", format!("Bearer {token}"));
    }
    let response = app
        .clone()
        .oneshot(builder.body(Body::from(body.to_owned())).unwrap())
        .await
        .unwrap();
    response.status()
}

#[tokio::test]
async fn ai_ask_requires_ops_token() {
    let app = app(test_pool().await);
    let body = r#"{"question":"mi a helyzet?"}"#;
    assert_eq!(post(&app, None, body).await, StatusCode::UNAUTHORIZED);
    assert_eq!(
        post(&app, Some("read-test"), body).await,
        StatusCode::UNAUTHORIZED
    );
}

#[tokio::test]
async fn ai_ask_rejects_empty_question() {
    let app = app(test_pool().await);
    assert_eq!(
        post(&app, Some("ops-test"), r#"{"question":"   "}"#).await,
        StatusCode::BAD_REQUEST
    );
}
