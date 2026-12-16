//! A /v1/match/{id}/analysis végpont auth-, 404- és tartalom-tesztjei.

use axum::body::Body;
use axum::http::{Request, StatusCode};
use chrono::Utc;
use football_api::{AppState, router};
use football_storage::test_support::test_pool;
use http_body_util::BodyExt;
use tower::ServiceExt;
use uuid::Uuid;

async fn seed_match(pool: &sqlx::PgPool) -> Uuid {
    let country: Uuid = sqlx::query_scalar(
        "INSERT INTO core.country (id, code, name) VALUES ($1,'HU','Magyarorszag')
         ON CONFLICT (code) DO UPDATE SET name=EXCLUDED.name RETURNING id",
    )
    .bind(Uuid::now_v7())
    .fetch_one(pool)
    .await
    .unwrap();
    let home = Uuid::now_v7();
    let away = Uuid::now_v7();
    for (entity_id, team_id, name) in [
        (Uuid::now_v7(), home, "Home"),
        (Uuid::now_v7(), away, "Away"),
    ] {
        sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'team',$2)")
            .bind(entity_id)
            .bind(name)
            .execute(pool)
            .await
            .unwrap();
        sqlx::query(
            "INSERT INTO core.team
             (id, entity_id, country_id, name, gender, age_group, branch)
             VALUES ($1,$2,$3,$4,'male','senior','senior')",
        )
        .bind(team_id)
        .bind(entity_id)
        .bind(country)
        .bind(name)
        .execute(pool)
        .await
        .unwrap();
    }
    let comp = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition','Liga')",
    )
    .bind(comp)
    .execute(pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO core.competition (id, entity_id, country_id, name, tier, priority)
         VALUES ($1,$1,$2,'Liga',1,1)",
    )
    .bind(comp)
    .bind(country)
    .execute(pool)
    .await
    .unwrap();
    let season = Uuid::now_v7();
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'26/27')")
        .bind(season)
        .bind(comp)
        .execute(pool)
        .await
        .unwrap();
    let match_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match (id, competition_id, season_id, home_team_id, away_team_id,
                                 kickoff_at, competition_timezone, status)
         VALUES ($1,$2,$3,$4,$5,now(),'UTC','scheduled')",
    )
    .bind(match_id)
    .bind(comp)
    .bind(season)
    .bind(home)
    .bind(away)
    .execute(pool)
    .await
    .unwrap();
    match_id
}

async fn get(app: &axum::Router, uri: &str, token: Option<&str>) -> (StatusCode, String) {
    let mut builder = Request::builder().uri(uri);
    if let Some(token) = token {
        builder = builder.header("authorization", format!("Bearer {token}"));
    }
    let response = app
        .clone()
        .oneshot(builder.body(Body::empty()).unwrap())
        .await
        .unwrap();
    let status = response.status();
    let body = response.into_body().collect().await.unwrap().to_bytes();
    (status, String::from_utf8_lossy(&body).into_owned())
}

fn app(pool: sqlx::PgPool) -> axum::Router {
    router(AppState {
        pool,
        read_token: "read-test".into(),
        ops_token: "ops-test".into(),
        data_dir: std::env::temp_dir(),
    })
}

#[tokio::test]
async fn analysis_endpoint_auth_and_404() {
    let pool = test_pool().await;
    let match_id = seed_match(&pool).await;
    let app = app(pool);
    let uri = format!("/v1/match/{match_id}/analysis");

    let (status, _) = get(&app, &uri, None).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    let (status, _) = get(&app, &uri, Some("read-test")).await;
    assert_eq!(status, StatusCode::OK);
    let (status, _) = get(
        &app,
        &format!("/v1/match/{}/analysis", Uuid::now_v7()),
        Some("read-test"),
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
    let (status, _) = get(&app, "/v1/match/nem-uuid/analysis", Some("read-test")).await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn analysis_endpoint_combines_model_and_market() {
    let pool = test_pool().await;
    let match_id = seed_match(&pool).await;
    let source_id: Uuid = sqlx::query_scalar(
        "INSERT INTO ops.source (id, code, display_name) VALUES ($1,'tipplap','Tipplap')
         RETURNING id",
    )
    .bind(Uuid::now_v7())
    .fetch_one(&pool)
    .await
    .unwrap();
    let captured = Utc::now();
    sqlx::query(
        "INSERT INTO fact.odds_snapshot (match_id, source_id, captured_at, market_count)
         VALUES ($1,$2,$3,4)",
    )
    .bind(match_id)
    .bind(source_id)
    .bind(captured)
    .execute(&pool)
    .await
    .unwrap();
    for (bookmaker, outcome, price) in [
        ("book-a", "home", 2.10),
        ("book-b", "home", 2.20),
        ("book-a", "draw", 3.40),
        ("book-a", "away", 3.50),
    ] {
        sqlx::query(
            "INSERT INTO fact.odds_quote
             (match_id, source_id, bookmaker, market, outcome, line, phase, price)
             VALUES ($1,$2,$3,'1x2',$4,0,'closing',$5)",
        )
        .bind(match_id)
        .bind(source_id)
        .bind(bookmaker)
        .bind(outcome)
        .bind(price)
        .execute(&pool)
        .await
        .unwrap();
    }
    for (outcome, probability) in [("home", 0.50), ("draw", 0.25), ("away", 0.25)] {
        sqlx::query(
            "INSERT INTO analytics.prediction
             (id, match_id, model_version, market, outcome, line, probability, fair_odds,
              edge, quality, inputs_hash, as_of)
             VALUES ($1,$2,'test-model','1x2',$3,0,$4,1.0/$4,0,'ok','hash',$5)",
        )
        .bind(Uuid::now_v7())
        .bind(match_id)
        .bind(outcome)
        .bind(probability)
        .bind(captured)
        .execute(&pool)
        .await
        .unwrap();
    }
    let app = app(pool);
    let (status, body) = get(
        &app,
        &format!("/v1/match/{match_id}/analysis"),
        Some("read-test"),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    let json: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(json["match_id"], match_id.to_string());
    assert_eq!(json["model"]["model_version"], "test-model");
    assert_eq!(json["model"]["outcomes"], 3);
    let outcomes = json["market_outcomes"].as_array().unwrap();
    assert_eq!(outcomes.len(), 3);
    let home = outcomes
        .iter()
        .find(|o| o["market"] == "1x2" && o["outcome"] == "home")
        .expect("home outcome");
    assert!((home["best_price"].as_f64().unwrap() - 2.20).abs() < 1e-9);
    assert_eq!(home["bookmaker"], "book-b");
    assert!((home["raw_implied"].as_f64().unwrap() - 1.0 / 2.2).abs() < 1e-9);
    let sum = 1.0 / 2.2 + 1.0 / 3.4 + 1.0 / 3.5;
    assert!((home["group_overround"].as_f64().unwrap() - (sum - 1.0)).abs() < 1e-9);
    assert!((home["market_probability"].as_f64().unwrap() - (1.0 / 2.2) / sum).abs() < 1e-9);
    assert!((home["model_probability"].as_f64().unwrap() - 0.50).abs() < 1e-9);
    assert!((home["edge"].as_f64().unwrap() - (0.50 - (1.0 / 2.2) / sum)).abs() < 1e-9);
    assert!((home["expected_value"].as_f64().unwrap() - 0.10).abs() < 1e-9);
    let missing = json["missing"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_str().unwrap())
        .collect::<Vec<_>>();
    assert!(!missing.contains(&"prediction"));
    assert!(!missing.contains(&"odds"));
    assert!(missing.contains(&"insight"));
}
