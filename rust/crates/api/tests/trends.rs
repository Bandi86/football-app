//! `GET /v1/trends` — streak board szerződés- és viselkedésteszt.
//! A `test_pool()` miatt `--test-threads=1` kötelező.

use std::collections::HashMap;

use axum::Router;
use axum::body::Body;
use axum::http::{Request, StatusCode, header};
use chrono::{DateTime, TimeZone, Utc};
use football_api::{AppState, router};
use football_storage::test_support::test_pool;
use http_body_util::BodyExt;
use serde_json::Value;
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
    comp1: Uuid,
}

async fn seed_team(pool: &PgPool, country: Uuid, name: &'static str) -> Uuid {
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

async fn seed_competition(pool: &PgPool, country: Uuid, name: &str) -> (Uuid, Uuid) {
    let id = Uuid::now_v7();
    sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition',$2)")
        .bind(id)
        .bind(name)
        .execute(pool)
        .await
        .unwrap();
    sqlx::query(
        "INSERT INTO core.competition (id, entity_id, country_id, name, tier, priority)
         VALUES ($1,$1,$2,$3,1,1)",
    )
    .bind(id)
    .bind(country)
    .bind(name)
    .execute(pool)
    .await
    .unwrap();
    let season = Uuid::now_v7();
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'26/27')")
        .bind(season)
        .bind(id)
        .execute(pool)
        .await
        .unwrap();
    (id, season)
}

async fn seed_scheduled(
    pool: &PgPool,
    comp: Uuid,
    season: Uuid,
    home: Uuid,
    away: Uuid,
    kickoff: DateTime<Utc>,
) {
    sqlx::query(
        "INSERT INTO core.match
         (id, competition_id, season_id, home_team_id, away_team_id, kickoff_at,
          competition_timezone, status)
         VALUES ($1,$2,$3,$4,$5,$6,'Europe/Budapest','scheduled')",
    )
    .bind(Uuid::now_v7())
    .bind(comp)
    .bind(season)
    .bind(home)
    .bind(away)
    .bind(kickoff)
    .execute(pool)
    .await
    .unwrap();
}

#[allow(clippy::too_many_arguments)]
async fn seed_finished(
    pool: &PgPool,
    comp: Uuid,
    season: Uuid,
    home: Uuid,
    away: Uuid,
    kickoff: DateTime<Utc>,
    ft: (i16, i16),
    ht: Option<(i16, i16)>,
    validity: &str,
) {
    let id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
         (id, competition_id, season_id, home_team_id, away_team_id, kickoff_at,
          competition_timezone, status)
         VALUES ($1,$2,$3,$4,$5,$6,'Europe/Budapest','finished')",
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
    sqlx::query(
        "INSERT INTO core.match_result
         (match_id, home_ft, away_ft, home_ht, away_ht, validity)
         VALUES ($1,$2,$3,$4,$5,$6)",
    )
    .bind(id)
    .bind(ft.0)
    .bind(ft.1)
    .bind(ht.map(|h| h.0))
    .bind(ht.map(|h| h.1))
    .bind(validity)
    .execute(pool)
    .await
    .unwrap();
}

async fn seed(pool: &PgPool) -> Seed {
    let country = Uuid::now_v7();
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,'TR','Trendland')")
        .bind(country)
        .execute(pool)
        .await
        .unwrap();
    let (comp1, season1) = seed_competition(pool, country, "Comp One").await;
    let (comp2, season2) = seed_competition(pool, country, "Comp Two").await;
    let mut teams: HashMap<&'static str, Uuid> = HashMap::new();
    for name in ["Team A", "Team B", "Opp 1", "Opp 2", "Opp 3", "Opp 4"] {
        teams.insert(name, seed_team(pool, country, name).await);
    }

    let at = |d: u32, h: u32| Utc.with_ymd_and_hms(2026, 12, d, h, 0, 0).unwrap();
    let a = teams["Team A"];
    let b = teams["Team B"];
    let o1 = teams["Opp 1"];
    let o2 = teams["Opp 2"];
    let o3 = teams["Opp 3"];
    let o4 = teams["Opp 4"];

    // Team A: W W W L D (a legfrissebb elöl), az utolsó W-nél hiányzó HT.
    // 12-20 A 3-0 O1: W, over, nem BTTS, clean sheet, HT 1-0
    seed_finished(
        pool,
        comp1,
        season1,
        a,
        o1,
        at(20, 15),
        (3, 0),
        Some((1, 0)),
        "valid",
    )
    .await;
    // 12-17 O2 1-2 A: W, over, BTTS, HT 0-1
    seed_finished(
        pool,
        comp1,
        season1,
        o2,
        a,
        at(17, 15),
        (1, 2),
        Some((0, 1)),
        "valid",
    )
    .await;
    // 12-13 A 3-1 O3: W, over, BTTS, HT hiányzik
    seed_finished(
        pool,
        comp1,
        season1,
        a,
        o3,
        at(13, 15),
        (3, 1),
        None,
        "valid",
    )
    .await;
    // 12-10 A 0-1 O4: L, under, HT 0-0
    seed_finished(
        pool,
        comp1,
        season1,
        a,
        o4,
        at(10, 15),
        (0, 1),
        Some((0, 0)),
        "valid",
    )
    .await;
    // 12-06 A 1-1 O1: D, under, BTTS, HT 1-1
    seed_finished(
        pool,
        comp1,
        season1,
        a,
        o1,
        at(6, 15),
        (1, 1),
        Some((1, 1)),
        "valid",
    )
    .await;

    // Team B: W W D.
    seed_finished(
        pool,
        comp2,
        season2,
        b,
        o2,
        at(19, 15),
        (2, 1),
        Some((1, 1)),
        "valid",
    )
    .await;
    seed_finished(
        pool,
        comp2,
        season2,
        b,
        o3,
        at(16, 15),
        (1, 0),
        Some((0, 0)),
        "valid",
    )
    .await;
    seed_finished(
        pool,
        comp2,
        season2,
        b,
        o4,
        at(12, 15),
        (0, 0),
        Some((0, 0)),
        "valid",
    )
    .await;

    // As-of utáni (12-24) lezárt meccs és érvénytelen eredmény (12-21):
    // egyik sem számíthat bele a sorozatba.
    seed_finished(
        pool,
        comp1,
        season1,
        a,
        o2,
        at(24, 15),
        (5, 0),
        Some((2, 0)),
        "valid",
    )
    .await;
    seed_finished(
        pool,
        comp1,
        season1,
        a,
        o3,
        at(21, 15),
        (5, 0),
        Some((2, 0)),
        "void",
    )
    .await;

    // Következő meccsek: A a Comp One-ban 12-27, B a Comp Two-ban 12-26.
    // Az ablakon kívüli (01-02) meccs nem számít.
    seed_scheduled(pool, comp1, season1, a, o1, at(27, 17)).await;
    seed_scheduled(pool, comp2, season2, b, o2, at(26, 18)).await;
    seed_scheduled_outside_window(pool, comp1, season1, a, o1).await;

    Seed { comp1 }
}

/// 2027-01-02-i scheduled meccs az ablakon kívül (a `days=7` nem éri el).
async fn seed_scheduled_outside_window(
    pool: &PgPool,
    comp: Uuid,
    season: Uuid,
    home: Uuid,
    away: Uuid,
) {
    let kickoff = Utc.with_ymd_and_hms(2027, 1, 2, 15, 0, 0).unwrap();
    seed_scheduled(pool, comp, season, home, away, kickoff).await;
}

fn board<'a>(body: &'a Value, key: &str) -> &'a Value {
    body["boards"]
        .as_array()
        .unwrap()
        .iter()
        .find(|b| b["key"] == key)
        .unwrap_or_else(|| panic!("hiányzó tábla: {key}"))
}

fn row<'a>(body: &'a Value, key: &str, team: &str) -> Option<&'a Value> {
    board(body, key)["rows"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["team_name"] == team)
}

#[tokio::test]
async fn trends_board_contract_and_streak_rules() {
    let pool = test_pool().await;
    let _seed = seed(&pool).await;
    let app = app(pool);

    // Token nélkül 401, hibás paraméterek 400.
    let (status, _) = get(&app, "/v1/trends?date=2026-12-23", None).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    for uri in [
        "/v1/trends?date=2026-12-23&window=2",
        "/v1/trends?date=2026-12-23&days=0",
        "/v1/trends?date=2026-12-23&limit=101",
        "/v1/trends?date=nem-datum",
    ] {
        let (status, _) = get(&app, uri, Some("read-test")).await;
        assert_eq!(status, StatusCode::BAD_REQUEST, "{uri}");
    }

    let (status, body) = get(
        &app,
        "/v1/trends?date=2026-12-23&window=5&days=7",
        Some("read-test"),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["as_of"], "2026-12-23");
    assert_eq!(body["window"], 5);
    assert_eq!(body["days"], 7);
    let keys: Vec<&str> = body["boards"]
        .as_array()
        .unwrap()
        .iter()
        .map(|b| b["key"].as_str().unwrap())
        .collect();
    assert_eq!(
        keys,
        vec![
            "result",
            "over25",
            "under25",
            "btts",
            "clean_sheet",
            "first_half_goal",
            "ht_lead",
            "ht_ft"
        ]
    );

    // Eredmény: A 3 győzelem, B 2 győzelem; a 12-24-i és a void meccs kimarad.
    let a = row(&body, "result", "Team A").expect("Team A sor");
    assert_eq!(a["value"], "W");
    assert_eq!(a["label"], "Győzelem");
    assert_eq!(a["length"], 3);
    assert_eq!(a["known"], 5);
    assert_eq!(a["sample"], 5);
    assert_eq!(a["hits"], 3);
    assert_eq!(a["sequence"], serde_json::json!(["W", "W", "W", "L", "D"]));
    assert_eq!(a["next_opponent"], "Opp 1");
    assert_eq!(a["next_is_home"], true);
    assert_eq!(a["competition_name"], "Comp One");
    assert!(
        a["next_kickoff_at"]
            .as_str()
            .unwrap()
            .starts_with("2026-12-27T17:00:00"),
        "UTC kickoff: {}",
        a["next_kickoff_at"]
    );
    assert_eq!(board(&body, "result")["rows"][0]["team_name"], "Team A");
    let b = row(&body, "result", "Team B").expect("Team B sor");
    assert_eq!(b["length"], 2);
    assert_eq!(b["sequence"], serde_json::json!(["W", "W", "D"]));

    // Gólpiacok.
    let over = row(&body, "over25", "Team A").expect("over sor");
    assert_eq!(over["length"], 3);
    assert_eq!(over["label"], "3+ gól");
    assert_eq!(
        over["sequence"],
        serde_json::json!(["Y", "Y", "Y", "N", "N"])
    );
    assert!(row(&body, "under25", "Team A").is_none());
    assert!(row(&body, "btts", "Team A").is_none());
    let clean = row(&body, "clean_sheet", "Team A").expect("clean sheet sor");
    assert_eq!(clean["length"], 1);
    assert_eq!(clean["hits"], 1);

    // Hiányzó HT: known < sample, a sorozat nem törik meg.
    let fh = row(&body, "first_half_goal", "Team A").expect("1. félidő sor");
    assert_eq!(fh["known"], 4);
    assert_eq!(fh["sample"], 5);
    assert_eq!(fh["length"], 2);
    assert_eq!(fh["sequence"], serde_json::json!(["Y", "Y", "N", "Y"]));
    let lead = row(&body, "ht_lead", "Team A").expect("ht lead sor");
    assert_eq!(lead["known"], 4);
    assert_eq!(lead["length"], 2);
    let ht_ft = row(&body, "ht_ft", "Team A").expect("ht ft sor");
    assert_eq!(ht_ft["value"], "W-W");
    assert_eq!(ht_ft["label"], "Vezetett félidőben és nyert");
    assert_eq!(ht_ft["length"], 2);
    assert_eq!(ht_ft["known"], 4);
    assert_eq!(
        ht_ft["sequence"],
        serde_json::json!(["W-W", "W-W", "D-L", "D-D"])
    );

    // Limit: táblánként legfeljebb 1 sor, és a legjobb kerül előre.
    let (status, limited) = get(
        &app,
        "/v1/trends?date=2026-12-23&window=5&days=7&limit=1",
        Some("read-test"),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    for b in limited["boards"].as_array().unwrap() {
        assert!(b["rows"].as_array().unwrap().len() <= 1, "{b}");
    }
    assert_eq!(board(&limited, "result")["rows"][0]["team_name"], "Team A");

    // Verseny-szűrő: csak a Comp One-ban következő csapatok (A és Opp 1).
    let (status, filtered) = get(
        &app,
        &format!(
            "/v1/trends?date=2026-12-23&window=5&days=7&competition_id={}",
            _seed.comp1
        ),
        Some("read-test"),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    let names: Vec<&str> = board(&filtered, "result")["rows"]
        .as_array()
        .unwrap()
        .iter()
        .map(|r| r["team_name"].as_str().unwrap())
        .collect();
    assert!(names.contains(&"Team A"), "{names:?}");
    assert!(!names.contains(&"Team B"), "{names:?}");

    // Jövőbeli nap, amikor nincs következő meccs: 8 üres tábla, nem hiba.
    let (status, empty) = get(
        &app,
        "/v1/trends?date=2030-01-01&window=5&days=7",
        Some("read-test"),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(empty["boards"].as_array().unwrap().len(), 8);
    assert!(
        empty["boards"]
            .as_array()
            .unwrap()
            .iter()
            .all(|b| b["rows"].as_array().unwrap().is_empty())
    );
}
