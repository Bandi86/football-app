use axum::body::Body;
use axum::http::{Request, StatusCode};
use chrono::{TimeZone, Utc};
use football_api::{AppState, router};
use football_storage::test_support::test_pool;
use http_body_util::BodyExt;
use tower::ServiceExt;
use uuid::Uuid;

#[tokio::test]
async fn day_summary_returns_latest_model_probabilities() {
    let pool = test_pool().await;
    let country = Uuid::now_v7();
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,'HU','Magyarorszag')")
        .bind(country)
        .execute(&pool)
        .await
        .unwrap();
    let mut teams = Vec::new();
    for name in ["Home", "Away"] {
        let id = Uuid::now_v7();
        sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'team',$2)")
            .bind(id)
            .bind(name)
            .execute(&pool)
            .await
            .unwrap();
        sqlx::query("INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch) VALUES ($1,$1,$2,$3,'male','senior','senior')")
            .bind(id).bind(country).bind(name).execute(&pool).await.unwrap();
        teams.push(id);
    }
    let comp = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition','Liga')",
    )
    .bind(comp)
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query("INSERT INTO core.competition (id, entity_id, country_id, name, tier, priority) VALUES ($1,$1,$2,'Liga',1,1)")
        .bind(comp).bind(country).execute(&pool).await.unwrap();
    let season = Uuid::now_v7();
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'26/27')")
        .bind(season)
        .bind(comp)
        .execute(&pool)
        .await
        .unwrap();
    let match_id = Uuid::now_v7();
    sqlx::query("INSERT INTO core.match (id, competition_id, season_id, home_team_id, away_team_id, kickoff_at, competition_timezone, status) VALUES ($1,$2,$3,$4,$5,$6,'Europe/Budapest','scheduled')")
        .bind(match_id).bind(comp).bind(season).bind(teams[0]).bind(teams[1])
        .bind(Utc.with_ymd_and_hms(2026, 12, 16, 18, 0, 0).unwrap())
        .execute(&pool).await.unwrap();
    let as_of = Utc.with_ymd_and_hms(2026, 12, 16, 10, 0, 0).unwrap();
    for (market, outcome, line, probability) in [
        ("1x2", "home", 0.0, 0.50),
        ("1x2", "draw", 0.0, 0.25),
        ("1x2", "away", 0.0, 0.25),
        ("ou", "over", 2.5, 0.55),
        ("btts", "yes", 0.0, 0.60),
    ] {
        sqlx::query("INSERT INTO analytics.prediction (id, match_id, model_version, market, outcome, line, probability, fair_odds, edge, quality, inputs_hash, as_of) VALUES ($1,$2,'v2',$3,$4,$5,$6,1.0/$6,0,'ok','h',$7)")
            .bind(Uuid::now_v7()).bind(match_id).bind(market).bind(outcome).bind(line).bind(probability).bind(as_of)
            .execute(&pool).await.unwrap();
    }
    let app = router(AppState {
        pool,
        read_token: "r".into(),
        ops_token: "o".into(),
        data_dir: std::env::temp_dir(),
    });
    let response = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/v1/day/2026-12-16/summary")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(response.status(), StatusCode::UNAUTHORIZED);
    let response = app
        .oneshot(
            Request::builder()
                .uri("/v1/day/2026-12-16/summary")
                .header("authorization", "Bearer r")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(response.status(), StatusCode::OK);
    let body = response.into_body().collect().await.unwrap().to_bytes();
    let json: serde_json::Value = serde_json::from_slice(&body).unwrap();
    assert_eq!(json["model_version"], "v2");
    let items = json["matches"].as_array().unwrap();
    assert_eq!(items.len(), 1);
    assert_eq!(items[0]["match_id"], match_id.to_string());
    assert!((items[0]["home"].as_f64().unwrap() - 0.50).abs() < 1e-9);
    assert_eq!(items[0]["top_outcome"], "home");
    assert!((items[0]["over25"].as_f64().unwrap() - 0.55).abs() < 1e-9);
}
