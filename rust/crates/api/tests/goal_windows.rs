//! `GET /v1/goal-windows` — gólablak becslés szerződés- és viselkedésteszt.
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
    research: Uuid,
    statsinfo: Uuid,
    comp: Uuid,
    season: Uuid,
    teams: HashMap<&'static str, Uuid>,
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

async fn seed_match(
    pool: &PgPool,
    comp: Uuid,
    season: Uuid,
    home: Uuid,
    away: Uuid,
    kickoff: DateTime<Utc>,
    state: &str,
) -> Uuid {
    let id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
         (id, competition_id, season_id, home_team_id, away_team_id, kickoff_at,
          competition_timezone, status)
         VALUES ($1,$2,$3,$4,$5,$6,'Europe/Budapest',$7)",
    )
    .bind(id)
    .bind(comp)
    .bind(season)
    .bind(home)
    .bind(away)
    .bind(kickoff)
    .bind(state)
    .execute(pool)
    .await
    .unwrap();
    id
}

async fn seed_result(
    pool: &PgPool,
    match_id: Uuid,
    ft: (i16, i16),
    validity: &str,
    extra_time: bool,
) {
    let (home_et, away_et) = if extra_time {
        (Some(1), Some(0))
    } else {
        (None, None)
    };
    sqlx::query(
        "INSERT INTO core.match_result
         (match_id, home_ft, away_ft, home_et, away_et, validity)
         VALUES ($1,$2,$3,$4,$5,$6)",
    )
    .bind(match_id)
    .bind(ft.0)
    .bind(ft.1)
    .bind(home_et)
    .bind(away_et)
    .bind(validity)
    .execute(pool)
    .await
    .unwrap();
}

async fn seed_incident(
    pool: &PgPool,
    match_id: Uuid,
    source: Uuid,
    incident_no: i32,
    side: &str,
    kind: &str,
    minute: i32,
) {
    sqlx::query(
        "INSERT INTO fact.match_incidents
         (match_id, source_id, captured_at, incident_no, side, incident_type, minute)
         VALUES ($1,$2,now(),$3,$4,$5,$6)",
    )
    .bind(match_id)
    .bind(source)
    .bind(incident_no)
    .bind(side)
    .bind(kind)
    .bind(minute)
    .execute(pool)
    .await
    .unwrap();
}

async fn seed(pool: &PgPool) -> Seed {
    let country = Uuid::now_v7();
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,'GW','Goalwindow')")
        .bind(country)
        .execute(pool)
        .await
        .unwrap();
    let comp = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition','GW Liga')",
    )
    .bind(comp)
    .execute(pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO core.competition (id, entity_id, country_id, name, tier, priority)
         VALUES ($1,$1,$2,'GW Liga',1,1)",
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
    let research = Uuid::now_v7();
    let statsinfo = Uuid::now_v7();
    for (id, code, name) in [
        (research, "research", "Research"),
        (statsinfo, "statsinfo", "StatsInfo"),
    ] {
        sqlx::query("INSERT INTO ops.source (id, code, display_name) VALUES ($1,$2,$3)")
            .bind(id)
            .bind(code)
            .bind(name)
            .execute(pool)
            .await
            .unwrap();
    }
    let mut teams: HashMap<&'static str, Uuid> = HashMap::new();
    for name in ["Team A", "Team B", "Team C", "Team D", "Opp 1"] {
        teams.insert(name, seed_team(pool, country, name).await);
    }
    let a = teams["Team A"];
    let b = teams["Team B"];
    let c = teams["Team C"];
    let d = teams["Team D"];
    let o1 = teams["Opp 1"];

    let at = Utc.with_ymd_and_hms(2026, 12, 27, 12, 0, 0).unwrap();
    let day = |d: u32| Utc.with_ymd_and_hms(2026, 12, d, 15, 0, 0).unwrap();

    // Team A: 5 lezárt, esemény-adattal rendelkező meccs.
    // A1: két forrásból ugyanaz a 40'-es gól → csak egyszer számol.
    let m = seed_match(pool, comp, season, a, o1, day(20), "finished").await;
    seed_result(pool, m, (2, 0), "valid", false).await;
    seed_incident(pool, m, research, 1, "home", "Goal", 40).await;
    seed_incident(pool, m, statsinfo, 1, "home", "Goal", 40).await;
    // A2: 20' (window 1)
    let m = seed_match(pool, comp, season, a, d, day(18), "finished").await;
    seed_result(pool, m, (1, 0), "valid", false).await;
    seed_incident(pool, m, research, 1, "home", "Goal", 20).await;
    // A3: 80' (window 5)
    let m = seed_match(pool, comp, season, a, c, day(16), "finished").await;
    seed_result(pool, m, (1, 0), "valid", false).await;
    seed_incident(pool, m, research, 1, "home", "Goal", 80).await;
    // A4: 40' (window 2)
    let m = seed_match(pool, comp, season, a, o1, day(14), "finished").await;
    seed_result(pool, m, (1, 0), "valid", false).await;
    seed_incident(pool, m, research, 1, "home", "Goal", 40).await;
    // A5: 10' (window 0)
    let m = seed_match(pool, comp, season, a, d, day(12), "finished").await;
    seed_result(pool, m, (1, 0), "valid", false).await;
    seed_incident(pool, m, research, 1, "home", "Goal", 10).await;

    // Kizárandó A-meccsek: érvénytelen eredmény, hosszabbításos, at utáni.
    let m = seed_match(pool, comp, season, a, o1, day(11), "finished").await;
    seed_result(pool, m, (5, 0), "void", false).await;
    seed_incident(pool, m, research, 1, "home", "Goal", 40).await;
    let m = seed_match(pool, comp, season, a, o1, day(10), "finished").await;
    seed_result(pool, m, (2, 1), "valid", true).await;
    seed_incident(pool, m, research, 1, "home", "Goal", 40).await;
    let m = seed_match(pool, comp, season, a, o1, day(29), "finished").await;
    seed_result(pool, m, (4, 0), "valid", false).await;
    seed_incident(pool, m, research, 1, "home", "Goal", 40).await;

    // Team B: 5 meccs, ebből 3 gól a 31–45 sávban, 2 meccs esemény-adattal gól nélkül.
    for (d_day, goal) in [(20, true), (18, true), (16, true), (14, false), (12, false)] {
        let m = seed_match(pool, comp, season, b, o1, day(d_day), "finished").await;
        seed_result(pool, m, (1, 0), "valid", false).await;
        if goal {
            seed_incident(pool, m, research, 1, "home", "Goal", 42).await;
        } else {
            seed_incident(pool, m, research, 1, "home", "Half", 45).await;
        }
    }

    // Team C: csak 2 meccs → a C–D meccs kimarad elégtelen minta miatt.
    for d_day in [20, 18] {
        let m = seed_match(pool, comp, season, c, o1, day(d_day), "finished").await;
        seed_result(pool, m, (1, 0), "valid", false).await;
        seed_incident(pool, m, research, 1, "home", "Goal", 30).await;
    }
    for d_day in [20, 18, 16, 14, 12] {
        let m = seed_match(pool, comp, season, d, o1, day(d_day), "finished").await;
        seed_result(pool, m, (1, 0), "valid", false).await;
        seed_incident(pool, m, research, 1, "home", "Goal", 30).await;
    }

    // Következő meccsek: A–B 2 óra múlva (számít), C–D 4 óra múlva (kevés minta),
    // A–D 30 óra múlva (a 24 órás ablakon kívül).
    seed_match(
        pool,
        comp,
        season,
        a,
        b,
        at + chrono::Duration::hours(2),
        "scheduled",
    )
    .await;
    seed_match(
        pool,
        comp,
        season,
        c,
        d,
        at + chrono::Duration::hours(4),
        "scheduled",
    )
    .await;
    seed_match(
        pool,
        comp,
        season,
        a,
        d,
        at + chrono::Duration::hours(30),
        "scheduled",
    )
    .await;

    Seed {
        research,
        statsinfo,
        comp,
        season,
        teams,
    }
}

#[tokio::test]
async fn goal_windows_rankings_and_sample_rules() {
    let pool = test_pool().await;
    let seed = seed(&pool).await;
    let app = app(pool);
    let at = "2026-12-27T12:00:00Z";

    let (status, _) = get(&app, &format!("/v1/goal-windows?at={at}"), None).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    for uri in [
        format!("/v1/goal-windows?at={at}&hours=0"),
        format!("/v1/goal-windows?at={at}&hours=49"),
        format!("/v1/goal-windows?at={at}&limit=0"),
        format!("/v1/goal-windows?at={at}&limit=51"),
        "/v1/goal-windows?at=nem-datum".to_string(),
    ] {
        let (status, _) = get(&app, &uri, Some("read-test")).await;
        assert_eq!(status, StatusCode::BAD_REQUEST, "{uri}");
    }

    let (status, body) = get(
        &app,
        &format!("/v1/goal-windows?at={at}&hours=24&limit=14"),
        Some("read-test"),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["as_of"], "2026-12-27T12:00:00Z");
    assert_eq!(body["hours"], 24);
    assert_eq!(body["sample_matches"], 20);
    assert_eq!(body["min_matches"], 5);
    assert_eq!(body["eligible_matches"], 1);
    assert_eq!(body["skipped_matches"], 1);
    let windows = body["windows"].as_array().unwrap();
    assert_eq!(windows.len(), 1);
    let row = &windows[0];
    assert_eq!(row["home"], "Team A");
    assert_eq!(row["away"], "Team B");
    assert_eq!(row["competition_name"], "GW Liga");
    assert_eq!(row["home_sample"], 5);
    assert_eq!(row["away_sample"], 5);
    assert_eq!(row["window_index"], 2);
    assert_eq!(row["window_label"], "31–45'");
    // A: w0=1, w1=1, w2=2 (a dupla forrású gól egyszer), w5=1; B: w2=3.
    // Össz: [0.2, 0.2, 1.0, 0.0, 0.0, 0.2], total 1.6, baseline 0.2667,
    // lift = (1.0 - 0.2667) / 0.2667 * 100 = 275%.
    assert_eq!(
        row["window_expected_goals"],
        serde_json::json!([0.2, 0.2, 1.0, 0.0, 0.0, 0.2])
    );
    assert!(
        (row["expected_goals"].as_f64().unwrap() - 1.6).abs() < 1e-9,
        "row={row}"
    );
    assert!((row["baseline_expected_goals"].as_f64().unwrap() - 0.267).abs() < 1e-9);
    assert!((row["peak_expected_goals"].as_f64().unwrap() - 1.0).abs() < 1e-9);
    assert!((row["lift_pct"].as_f64().unwrap() - 275.0).abs() < 1e-3);
    assert!(
        row["kickoff_at"]
            .as_str()
            .unwrap()
            .starts_with("2026-12-27T14:00:00"),
        "{}",
        row["kickoff_at"]
    );

    // 1 órás ablak: a 2 óra múlva kezdődő meccs sem számít.
    let (status, short) = get(
        &app,
        &format!("/v1/goal-windows?at={at}&hours=1"),
        Some("read-test"),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(short["eligible_matches"], 0);
    assert_eq!(short["skipped_matches"], 0);
    assert!(short["windows"].as_array().unwrap().is_empty());

    let _ = (
        seed.research,
        seed.statsinfo,
        seed.comp,
        seed.season,
        seed.teams.len(),
    );
}
