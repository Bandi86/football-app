//! `GET /v1/report/daily/{date}` — napi részletes áttekintő integrációs teszt.
//! A `test_pool()` miatt `--test-threads=1` kötelező.

use axum::Router;
use axum::body::Body;
use axum::http::{Request, StatusCode, header};
use chrono::{DateTime, TimeZone, Utc};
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

struct Seed {
    m1: Uuid,
    m2: Uuid,
    m3: Uuid,
    src_a: Uuid,
    src_b: Uuid,
    research: Uuid,
}

async fn seed_team(pool: &PgPool, country: Uuid, name: &str) -> Uuid {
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
    id
}

async fn seed_match(
    pool: &PgPool,
    comp: Uuid,
    season: Uuid,
    home: Uuid,
    away: Uuid,
    kickoff: DateTime<Utc>,
) -> Uuid {
    let id = Uuid::now_v7();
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
    id
}

async fn seed_prediction(
    pool: &PgPool,
    match_id: Uuid,
    version: &str,
    market: &str,
    outcome: &str,
    line: f64,
    p: f64,
) {
    sqlx::query(
        "INSERT INTO analytics.prediction
         (id, match_id, model_version, market, outcome, line, probability,
          quality, inputs_hash, as_of)
         VALUES ($1,$2,$3,$4,$5,$6,$7,'ok','test',$8)",
    )
    .bind(Uuid::now_v7())
    .bind(match_id)
    .bind(version)
    .bind(market)
    .bind(outcome)
    .bind(line)
    .bind(p)
    .bind(Utc.with_ymd_and_hms(2026, 12, 23, 6, 0, 0).unwrap())
    .execute(pool)
    .await
    .unwrap();
}

async fn seed_forebet(pool: &PgPool, match_id: Uuid, source: Uuid, markets: Value) {
    let payload = json!({"markets": markets, "captured_at": "2026-12-23T08:00:00Z"});
    sqlx::query(
        "INSERT INTO fact.match_insight
         (match_id, source_id, captured_at, forebet)
         VALUES ($1,$2,now(),$3)",
    )
    .bind(match_id)
    .bind(source)
    .bind(payload)
    .execute(pool)
    .await
    .unwrap();
}

async fn seed_source(pool: &PgPool, code: &str) -> Uuid {
    let id = Uuid::now_v7();
    sqlx::query("INSERT INTO ops.source (id, code, display_name) VALUES ($1,$2,$3)")
        .bind(id)
        .bind(code)
        .bind(code)
        .execute(pool)
        .await
        .unwrap();
    id
}

async fn seed_odds(
    pool: &PgPool,
    match_id: Uuid,
    source: Uuid,
    at: DateTime<Utc>,
    rows: &[(&str, &str, f64, f64, &str)],
) {
    sqlx::query(
        "INSERT INTO fact.odds_snapshot (match_id, source_id, captured_at, market_count)
         VALUES ($1,$2,$3,$4)",
    )
    .bind(match_id)
    .bind(source)
    .bind(at)
    .bind(rows.len() as i32)
    .execute(pool)
    .await
    .unwrap();
    for (market, outcome, line, price, phase) in rows {
        sqlx::query(
            "INSERT INTO fact.odds_quote
             (match_id, source_id, bookmaker, market, outcome, line, phase, price)
             VALUES ($1,$2,'Book',$3,$4,$5,$6,$7)",
        )
        .bind(match_id)
        .bind(source)
        .bind(market)
        .bind(outcome)
        .bind(line)
        .bind(phase)
        .bind(price)
        .execute(pool)
        .await
        .unwrap();
    }
}

async fn seed(pool: &PgPool) -> Seed {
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
    let a = seed_team(pool, country, "Team A").await;
    let b = seed_team(pool, country, "Team B").await;
    let c = seed_team(pool, country, "Team C").await;
    let d = seed_team(pool, country, "Team D").await;

    let at = |h: u32, m: u32| Utc.with_ymd_and_hms(2026, 12, 23, h, m, 0).unwrap();
    let m1 = seed_match(pool, comp, season, a, b, at(15, 0)).await; // 16:00 Budapest
    let m2 = seed_match(pool, comp, season, c, d, at(17, 0)).await; // 18:00 Budapest
    let m3 = seed_match(pool, comp, season, b, c, at(19, 0)).await; // Adat nélküli meccs

    let v2 = "dixon-coles-eb-v2-temp-opp-rho";
    // M1 modell: 1x2, ou 2.5, cards 4.5.
    for (outcome, p) in [("home", 0.70), ("draw", 0.20), ("away", 0.10)] {
        seed_prediction(pool, m1, v2, "1x2", outcome, 0.0, p).await;
    }
    seed_prediction(pool, m1, v2, "ou", "over", 2.5, 0.60).await;
    seed_prediction(pool, m1, v2, "ou", "under", 2.5, 0.40).await;
    seed_prediction(pool, m1, v2, "cards", "over", 4.5, 0.65).await;
    seed_prediction(pool, m1, v2, "cards", "under", 4.5, 0.35).await;
    // M2 modell + egy kizárandó -bt- backtest verzió.
    seed_prediction(pool, m2, v2, "1x2", "home", 0.0, 0.55).await;
    seed_prediction(
        pool,
        m2,
        "dixon-coles-eb-v1-bt-2026-12-23",
        "1x2",
        "home",
        0.0,
        0.99,
    )
    .await;

    let research = seed_source(pool, "research").await;
    seed_forebet(
        pool,
        m1,
        research,
        json!([
            {"market": "1x2", "prob_split": [70, 20, 10]},
            {"market": "btts", "prob_split": [35, 65]},
            {"market": "cards", "line": 4.5, "prob_split": [40, 60]},
            {"market": "double_chance", "pick": "1X", "prob_pct": 85},
            {"market": "htft", "pick": "X/1", "prob_pct": 22}
        ]),
    )
    .await;
    seed_forebet(
        pool,
        m2,
        research,
        json!([
            {"market": "ou25", "line": 2.5, "prob_split": [50, 50]}
        ]),
    )
    .await;

    let src_a = seed_source(pool, "srcA").await;
    let src_b = seed_source(pool, "srcB").await;
    // M1 koherens 1x2 pillanatkép srcA-tól: fair 52.5 / 30 / 17.5.
    seed_odds(
        pool,
        m1,
        src_a,
        at(10, 0),
        &[
            ("1x2", "home", 0.0, 2.00, "closing"),
            ("1x2", "draw", 0.0, 3.50, "closing"),
            ("1x2", "away", 0.0, 6.00, "closing"),
            ("ou", "over", 2.5, 1.80, "closing"),
            ("ou", "under", 2.5, 2.00, "closing"),
        ],
    )
    .await;
    // M1 legjobb hazai odds külön forrásból.
    seed_odds(
        pool,
        m1,
        src_b,
        at(11, 0),
        &[("1x2", "home", 0.0, 2.20, "opening")],
    )
    .await;
    // M2 csonka 1x2: csak legjobb odds, nincs koherens fair %.
    seed_odds(
        pool,
        m2,
        src_a,
        at(10, 0),
        &[("1x2", "home", 0.0, 1.90, "closing")],
    )
    .await;

    Seed {
        m1,
        m2,
        m3,
        src_a,
        src_b,
        research,
    }
}

fn board<'a>(body: &'a Value, key: &str) -> &'a Value {
    body["boards"]
        .as_array()
        .unwrap()
        .iter()
        .find(|b| b["key"] == key)
        .unwrap_or_else(|| panic!("hiányzó tábla: {key}"))
}

fn row(board: &Value, match_id: Uuid) -> Option<&Value> {
    board["rows"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["match_id"] == match_id.to_string())
}

#[tokio::test]
async fn daily_report_contains_all_matches_markets_and_probabilities() {
    let pool = test_pool().await;
    let seed = seed(&pool).await;
    let app = app(pool);

    let (status, _) = get(&app, "/v1/report/daily/2026-12-23", None).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    let (status, _) = get(&app, "/v1/report/daily/nem-datum", Some("read-test")).await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    let (status, empty) = get(&app, "/v1/report/daily/2020-01-01", Some("read-test")).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(empty["matches"].as_array().unwrap().len(), 0);
    assert_eq!(empty["boards"].as_array().unwrap().len(), 41);

    let (status, body) = get(&app, "/v1/report/daily/2026-12-23", Some("read-test")).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["date"], "2026-12-23");
    assert_eq!(body["timezone"], "Europe/Budapest");
    assert_eq!(body["model_version"], "dixon-coles-eb-v2-temp-opp-rho");
    assert_eq!(body["coverage"]["matches"], 3);
    assert_eq!(body["coverage"]["with_odds"], 2);
    assert_eq!(body["coverage"]["with_model"], 2);
    assert_eq!(body["coverage"]["with_forebet"], 2);

    // Minden napi meccs szerepel, helyi idővel.
    let matches = body["matches"].as_array().unwrap();
    assert_eq!(matches.len(), 3);
    assert_eq!(matches[0]["kickoff_local"], "16:00");
    assert_eq!(matches[0]["home"], "Team A");
    assert_eq!(matches[0]["away"], "Team B");
    assert_eq!(matches[0]["competition_name"], "NB I");

    // 41 fő tábla, mindegyik 3 sorral (minden meccs minden fő táblában).
    let boards = body["boards"].as_array().unwrap();
    let main: Vec<&Value> = boards.iter().filter(|b| b["section"] == "main").collect();
    assert_eq!(main.len(), 41);
    assert!(
        main.iter()
            .all(|b| b["rows"].as_array().unwrap().len() == 3)
    );

    // 1X2 · Hazai győzelem: M1 Átlag = (70+70)/2 = 70, M2 = 55, M3 = null.
    let home_board = board(&body, "1x2:home");
    assert_eq!(home_board["title"], "1X2 · Hazai győzelem");
    let r1 = row(home_board, seed.m1).expect("M1 sor");
    assert_eq!(r1["rank"], 1);
    assert_eq!(r1["model_pct"], 70.0);
    assert_eq!(r1["forebet_pct"], 70.0);
    assert_eq!(r1["avg_pct"], 70.0);
    // Koherens srcA 1x2: 2.00 / 3.50 / 6.00 → fair home 52.5%.
    assert!((r1["fair_market_pct"].as_f64().unwrap() - 52.5).abs() < 0.02);
    assert_eq!(r1["fair_snapshot_source"], "srcA");
    // Legjobb hazai odds srcB-től, fair % ettől függetlenül srcA.
    assert_eq!(r1["best_odds"], 2.20);
    assert_eq!(r1["best_odds_source"], "srcB");
    assert_eq!(r1["sources"], json!(["model", "forebet", "odds"]));

    let r2 = row(home_board, seed.m2).expect("M2 sor");
    assert_eq!(r2["rank"], 2);
    assert_eq!(
        r2["model_pct"], 55.0,
        "a -bt- backtest verzió nem írta felül"
    );
    assert_eq!(r2["avg_pct"], 55.0);
    assert_eq!(r2["best_odds"], 1.90);
    assert_eq!(
        r2["fair_market_pct"],
        Value::Null,
        "csonka piacból nincs fair %"
    );

    let r3 = row(home_board, seed.m3).expect("M3 sor");
    assert_eq!(r3["rank"], 3);
    assert_eq!(r3["avg_pct"], Value::Null);
    assert_eq!(r3["best_odds"], Value::Null);
    assert_eq!(r3["sources"], json!([]));

    // BTTS · Igen: csak Forebet (65%), nincs modell.
    let btts_yes = board(&body, "btts:yes");
    let r1 = row(btts_yes, seed.m1).expect("M1 BTTS sor");
    assert_eq!(r1["avg_pct"], 65.0);
    assert_eq!(r1["model_pct"], Value::Null);
    assert_eq!(r1["forebet_pct"], 65.0);

    // Cards 4.5 Under: modell 35 + Forebet 40 → 37.5.
    let cards_under = board(&body, "cards:4.5:under");
    assert_eq!(row(cards_under, seed.m1).unwrap()["avg_pct"], 37.5);

    // Dupla esély 1X: Forebet double_chance 85 → dc:home_draw.
    assert_eq!(
        row(board(&body, "dc:home_draw"), seed.m1).unwrap()["forebet_pct"],
        85.0
    );

    // Extra szekció: HTFT X/1 és az M2 OU25 sorok.
    let extra: Vec<&Value> = boards.iter().filter(|b| b["section"] == "extra").collect();
    assert!(extra.iter().any(|b| b["key"] == "htft:x/1"));
    assert_eq!(
        row(board(&body, "htft:x/1"), seed.m1).unwrap()["forebet_pct"],
        22.0
    );
    assert_eq!(
        row(board(&body, "ou:2.5:under"), seed.m2).unwrap()["forebet_pct"],
        50.0
    );

    let _ = (seed.src_a, seed.src_b, seed.research);
}
