//! `GET /v1/signals` — meccs előtti Top jelzések szűrési tesztje.
//! A `test_pool()` miatt `--test-threads=1` kötelező.

use axum::Router;
use axum::body::Body;
use axum::http::{Request, StatusCode, header};
use chrono::{DateTime, NaiveDate, Utc};
use chrono_tz::Europe::Budapest;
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

async fn seed(pool: &PgPool, now: DateTime<Utc>) -> (NaiveDate, Uuid, Uuid, Uuid) {
    let date = now.with_timezone(&Budapest).date_naive();
    let country = Uuid::now_v7();
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,'HU','Hungary')")
        .bind(country)
        .execute(pool)
        .await
        .unwrap();
    let comp = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition','NB I')",
    )
    .bind(comp)
    .execute(pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO core.competition (id, entity_id, country_id, name, tier, priority)
         VALUES ($1,$1,$2,'NB I',1,1)",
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
    let mut teams = Vec::new();
    for name in ["A", "B", "C", "D"] {
        let id = Uuid::now_v7();
        sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'team',$2)")
            .bind(id)
            .bind(name)
            .execute(pool)
            .await
            .unwrap();
        sqlx::query(
            "INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch)
             VALUES ($1,$1,$2,$3,'male','senior','senior')",
        )
        .bind(id)
        .bind(country)
        .bind(name)
        .execute(pool)
        .await
        .unwrap();
        teams.push(id);
    }
    let source = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO ops.source (id, code, display_name) VALUES ($1,'research','Research')",
    )
    .bind(source)
    .execute(pool)
    .await
    .unwrap();

    let m_future = Uuid::now_v7();
    let m_past = Uuid::now_v7();
    for (id, home, away, kickoff) in [
        (
            m_future,
            teams[0],
            teams[1],
            now + chrono::Duration::hours(2),
        ),
        (m_past, teams[2], teams[3], now - chrono::Duration::hours(1)),
    ] {
        sqlx::query(
            "INSERT INTO core.match
             (id, competition_id, season_id, home_team_id, away_team_id, kickoff_at,
              competition_timezone, status)
             VALUES ($1,$2,$3,$4,$5,$6,'Europe/Budapest','scheduled')",
        )
        .bind(id)
        .bind(comp)
        .bind(season)
        .bind(home)
        .bind(away)
        .bind(kickoff)
        .execute(pool)
        .await
        .unwrap();
    }

    // Jövőbeli meccs: kártyák Over 4.5 (modell 70 + Forebet 80 = 75),
    // szögletek Over 9.5 (csak modell 60).
    let version = "dixon-coles-eb-v2-temp-opp-rho";
    for (market, outcome, line, p) in [("cards", "over", 4.5, 0.70), ("corners", "over", 9.5, 0.60)]
    {
        sqlx::query(
            "INSERT INTO analytics.prediction
             (id, match_id, model_version, market, outcome, line, probability,
              quality, inputs_hash, as_of)
             VALUES ($1,$2,$3,$4,$5,$6,$7,'ok','test',$8)",
        )
        .bind(Uuid::now_v7())
        .bind(m_future)
        .bind(version)
        .bind(market)
        .bind(outcome)
        .bind(line)
        .bind(p)
        .bind(now - chrono::Duration::hours(1))
        .execute(pool)
        .await
        .unwrap();
    }
    sqlx::query(
        "INSERT INTO fact.match_insight (match_id, source_id, captured_at, forebet)
         VALUES ($1,$2,now(),$3)",
    )
    .bind(m_future)
    .bind(source)
    .bind(json!({"markets": [
        {"market": "cards", "line": 4.5, "prob_split": [20, 80]}
    ]}))
    .execute(pool)
    .await
    .unwrap();

    // Múltbeli meccs: magasabb kártya-Átlag (90%) → csak upcoming_only=false-nál jelenik meg.
    sqlx::query(
        "INSERT INTO fact.match_insight (match_id, source_id, captured_at, forebet)
         VALUES ($1,$2,now(),$3)",
    )
    .bind(m_past)
    .bind(source)
    .bind(json!({"markets": [
        {"market": "cards", "line": 4.5, "prob_split": [10, 90]}
    ]}))
    .execute(pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO analytics.prediction
         (id, match_id, model_version, market, outcome, line, probability,
          quality, inputs_hash, as_of)
         VALUES ($1,$2,$3,'cards','over',4.5,0.90,'ok','test',$4)",
    )
    .bind(Uuid::now_v7())
    .bind(m_past)
    .bind(version)
    .bind(now - chrono::Duration::hours(2))
    .execute(pool)
    .await
    .unwrap();

    (date, comp, m_future, m_past)
}

#[tokio::test]
async fn signals_filter_and_sort_by_avg_pct() {
    let pool = test_pool().await;
    let now = Utc::now();
    let (date, comp, m_future, m_past) = seed(&pool, now).await;
    let app = app(pool);
    let d = date.to_string();

    let (status, _) = get(&app, "/v1/signals", None).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    let (status, _) = get(&app, "/v1/signals?min_avg_pct=120", Some("read-test")).await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    let (status, _) = get(&app, "/v1/signals?require=rossz", Some("read-test")).await;
    assert_eq!(status, StatusCode::BAD_REQUEST);

    // Alap: csak el nem kezdődött meccsek, Top 5, Átlag % szerint.
    let (status, body) = get(
        &app,
        &format!("/v1/signals?date={d}&limit=5"),
        Some("read-test"),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["date"], d);
    assert_eq!(body["upcoming_only"], true);
    assert_eq!(body["facets"]["upcoming_matches"], 1);
    let signals = body["signals"].as_array().unwrap();
    assert_eq!(signals.len(), 3, "kártya over/under + szöglet over");
    assert!(
        signals
            .iter()
            .all(|s| s["match_id"] == m_future.to_string())
    );
    assert_eq!(signals[0]["board_key"], "cards:4.5:over");
    assert_eq!(signals[0]["avg_pct"], 75.0);
    assert_eq!(signals[0]["model_pct"], 70.0);
    assert_eq!(signals[0]["forebet_pct"], 80.0);
    assert_eq!(signals[0]["rank"], 1);
    assert_eq!(signals[1]["board_key"], "corners:9.5:over");
    assert_eq!(signals[1]["avg_pct"], 60.0);
    assert_eq!(signals[1]["forebet_pct"], Value::Null);
    assert!(
        body["facets"]["markets"]
            .as_array()
            .unwrap()
            .iter()
            .any(|m| m["key"] == "cards")
    );
    assert!(
        body["facets"]["outcomes"]
            .as_array()
            .unwrap()
            .iter()
            .any(|o| o["key"] == "cards:4.5:over")
    );

    // Piac + vonal + kimenet + min. % + verseny + require=both.
    let (status, filtered) = get(
        &app,
        &format!(
            "/v1/signals?date={d}&market=cards&line=4.5&outcome=over\
             &min_avg_pct=70&competition_id={comp}&require=both&limit=5"
        ),
        Some("read-test"),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    let rows = filtered["signals"].as_array().unwrap();
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0]["match_id"], m_future.to_string());
    assert_eq!(rows[0]["title"], "Kártyák Over 4.5");

    // limit=1: csak a legerősebb.
    let (_, top1) = get(
        &app,
        &format!("/v1/signals?date={d}&limit=1"),
        Some("read-test"),
    )
    .await;
    assert_eq!(top1["signals"].as_array().unwrap().len(), 1);
    assert_eq!(top1["signals"][0]["rank"], 1);

    // Előretekintés kikapcsolva: a múltbeli 90% kerül az élre.
    let (_, all_day) = get(
        &app,
        &format!("/v1/signals?date={d}&upcoming_only=false&limit=5"),
        Some("read-test"),
    )
    .await;
    assert_eq!(all_day["facets"]["upcoming_matches"], 1);
    assert_eq!(all_day["signals"][0]["match_id"], m_past.to_string());
    assert_eq!(all_day["signals"][0]["avg_pct"], 90.0);
}
