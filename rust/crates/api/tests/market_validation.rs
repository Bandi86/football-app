//! `GET /v1/report/validation/{date}` — piac-validáció integrációs teszt.
//! A `test_pool()` miatt `--test-threads=1` kötelező.

use axum::Router;
use axum::body::Body;
use axum::http::{Request, StatusCode, header};
use chrono::{DateTime, NaiveDate, Utc};
use football_api::{AppState, router};
use football_storage::test_support::test_pool;
use http_body_util::BodyExt;
use serde_json::{Value, json};
use sqlx::PgPool;
use tower::ServiceExt;
use uuid::Uuid;

fn app(pool: PgPool) -> Router {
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
async fn market_validation_flags_bad_sums_and_forebet_placeholders() {
    let pool = test_pool().await;
    let now = Utc::now();
    let date: NaiveDate = now.date_naive();
    let country = Uuid::now_v7();
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,'HU','Hungary')")
        .bind(country)
        .execute(&pool)
        .await
        .unwrap();
    let comp = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition','NB I')",
    )
    .bind(comp)
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO core.competition (id, entity_id, country_id, name, tier, priority)
         VALUES ($1,$1,$2,'NB I',1,1)",
    )
    .bind(comp)
    .bind(country)
    .execute(&pool)
    .await
    .unwrap();
    let season = Uuid::now_v7();
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'26/27')")
        .bind(season)
        .bind(comp)
        .execute(&pool)
        .await
        .unwrap();
    let mut teams = Vec::new();
    for name in ["A", "B"] {
        let id = Uuid::now_v7();
        sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'team',$2)")
            .bind(id)
            .bind(name)
            .execute(&pool)
            .await
            .unwrap();
        sqlx::query(
            "INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch)
             VALUES ($1,$1,$2,$3,'male','senior','senior')",
        )
        .bind(id)
        .bind(country)
        .bind(name)
        .execute(&pool)
        .await
        .unwrap();
        teams.push(id);
    }
    let source = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO ops.source (id, code, display_name) VALUES ($1,'research','Research')",
    )
    .bind(source)
    .execute(&pool)
    .await
    .unwrap();
    let m = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
         (id, competition_id, season_id, home_team_id, away_team_id, kickoff_at,
          competition_timezone, status)
         VALUES ($1,$2,$3,$4,$5,$6,'Europe/Budapest','scheduled')",
    )
    .bind(m)
    .bind(comp)
    .bind(season)
    .bind(teams[0])
    .bind(teams[1])
    .bind(now + chrono::Duration::hours(2))
    .execute(&pool)
    .await
    .unwrap();

    // Helyes 1x2 összeg (1.0) és helyes dc (2.0).
    for (market, outcome, p) in [
        ("1x2", "home", 0.5),
        ("1x2", "draw", 0.3),
        ("1x2", "away", 0.2),
        ("dc", "home_draw", 0.8),
        ("dc", "home_away", 0.7),
        ("dc", "draw_away", 0.5),
        ("corners", "over", 0.6),
        ("corners", "under", 0.3), // hibás: 0.9
    ] {
        sqlx::query(
            "INSERT INTO analytics.prediction
             (id, match_id, model_version, market, outcome, line, probability,
              quality, inputs_hash, as_of)
             VALUES ($1,$2,'v2-test',$3,$4,0,$5,'ok','test',$6)",
        )
        .bind(Uuid::now_v7())
        .bind(m)
        .bind(market)
        .bind(outcome)
        .bind(p)
        .bind(now)
        .execute(&pool)
        .await
        .unwrap();
    }
    // Egy érvényes + egy hibás Forebet szöglet-sor.
    sqlx::query(
        "INSERT INTO fact.match_insight (match_id, source_id, captured_at, forebet)
         VALUES ($1,$2,now(),$3)",
    )
    .bind(m)
    .bind(source)
    .bind(json!({"markets": [
        {"market": "corners", "line": 9.5, "prob_split": [62, 38]},
        {"market": "corners", "pick": "Over", "prob_split": [0, 0]}
    ]}))
    .execute(&pool)
    .await
    .unwrap();

    let app = app(pool);
    let (status, _) = get(&app, "/v1/report/validation/2026-12-23", None).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    let (status, _) = get(&app, "/v1/report/validation/nem-datum", Some("read-test")).await;
    assert_eq!(status, StatusCode::BAD_REQUEST);

    let (status, body) = get(
        &app,
        &format!("/v1/report/validation/{date}"),
        Some("read-test"),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["date"], date.to_string());
    assert_eq!(body["total_matches"], 1);
    assert_eq!(body["error_count"], 1, "a hibás corners összeg 1 hiba");
    let issues = body["issues"].as_array().unwrap();
    assert!(
        issues
            .iter()
            .any(|i| i["code"] == "MODEL_SUM_MISMATCH" && i["affected"] == 1)
    );
    assert!(
        issues
            .iter()
            .any(|i| i["code"] == "FOREBET_MISSING_LINE" && i["affected"] == 1)
    );
    assert!(
        !issues.iter().any(|i| i["code"] == "FOREBET_INVALID_SPLIT"),
        "a [0,0] sor hiányzó vonalként szerepel, nem kétszer"
    );
    let corners = body["coverage"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["market"] == "corners")
        .unwrap();
    assert_eq!(corners["model_matches"], 1);
    assert_eq!(corners["forebet_valid_matches"], 1);
    assert_eq!(corners["forebet_rejected_matches"], 1);
    let _: DateTime<Utc> = now;
}
