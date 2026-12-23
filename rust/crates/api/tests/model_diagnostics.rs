//! A `/v1/model/coverage` és `/v1/model/value-bets` számítási szabályai.
//!
//! Két hiba regressziós tesztje (2026-12-21):
//! - a lefedettség három predikció-JOIN mellett `count(*)`-t használt, ezért
//!   a lezárt meccsek számát megsokszorozta (2026-12-19: 29 778 a valós 514
//!   helyett);
//! - a value bet edge a nyers `1/odds`-hoz mért, nem a margin nélküli fair
//!   valószínűséghez, és a már elkezdődött meccseket is listázta.

use axum::body::Body;
use axum::http::{Request, StatusCode};
use chrono::{Duration, Utc};
use football_api::{AppState, router};
use football_storage::test_support::test_pool;
use http_body_util::BodyExt;
use sqlx::PgPool;
use tower::ServiceExt;
use uuid::Uuid;

fn assert_approx(actual: f64, expected: f64, what: &str) {
    assert!(
        (actual - expected).abs() < 1e-4,
        "{what}: {actual} != {expected}"
    );
}

const MODEL: &str = "model-diagnostics-test";

async fn get(app: &axum::Router, uri: &str) -> (StatusCode, String) {
    let response = app
        .clone()
        .oneshot(
            Request::builder()
                .uri(uri)
                .header("authorization", "Bearer read-test")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    let status = response.status();
    let body = response.into_body().collect().await.unwrap().to_bytes();
    (status, String::from_utf8_lossy(&body).into_owned())
}

fn app(pool: PgPool) -> axum::Router {
    router(AppState {
        pool,
        read_token: "read-test".into(),
        ops_token: "ops-test".into(),
        data_dir: std::env::temp_dir(),
    })
}

struct Fixture {
    competition: Uuid,
    season: Uuid,
    home: Uuid,
    away: Uuid,
    source: Uuid,
}

async fn seed_fixture(pool: &PgPool) -> Fixture {
    let country: Uuid = sqlx::query_scalar(
        "INSERT INTO core.country (id, code, name) VALUES ($1,'DIAG','Diagnosztika')
         ON CONFLICT (code) DO UPDATE SET name=EXCLUDED.name RETURNING id",
    )
    .bind(Uuid::now_v7())
    .fetch_one(pool)
    .await
    .unwrap();
    let mut teams = Vec::new();
    for name in ["Diag Home", "Diag Away"] {
        let entity = Uuid::now_v7();
        sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'team',$2)")
            .bind(entity)
            .bind(name)
            .execute(pool)
            .await
            .unwrap();
        let team = Uuid::now_v7();
        sqlx::query(
            "INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch)
             VALUES ($1,$2,$3,$4,'male','senior','senior')",
        )
        .bind(team)
        .bind(entity)
        .bind(country)
        .bind(name)
        .execute(pool)
        .await
        .unwrap();
        teams.push(team);
    }
    let competition = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition','Diag Liga')",
    )
    .bind(competition)
    .execute(pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO core.competition (id, entity_id, country_id, name, tier, priority)
         VALUES ($1,$1,$2,'Diag Liga',1,1)",
    )
    .bind(competition)
    .bind(country)
    .execute(pool)
    .await
    .unwrap();
    let season = Uuid::now_v7();
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'26/27')")
        .bind(season)
        .bind(competition)
        .execute(pool)
        .await
        .unwrap();
    let source: Uuid = sqlx::query_scalar(
        "INSERT INTO ops.source (id, code, display_name) VALUES ($1,'fotmob','FotMob')
         ON CONFLICT (code) DO UPDATE SET display_name=EXCLUDED.display_name RETURNING id",
    )
    .bind(Uuid::now_v7())
    .fetch_one(pool)
    .await
    .unwrap();
    Fixture {
        competition,
        season,
        home: teams[0],
        away: teams[1],
        source,
    }
}

async fn seed_match(
    pool: &PgPool,
    f: &Fixture,
    kickoff: chrono::DateTime<Utc>,
    status: &str,
) -> Uuid {
    let id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
         (id, competition_id, season_id, home_team_id, away_team_id,
          kickoff_at, competition_timezone, status)
         VALUES ($1,$2,$3,$4,$5,$6,'UTC',$7)",
    )
    .bind(id)
    .bind(f.competition)
    .bind(f.season)
    .bind(f.home)
    .bind(f.away)
    .bind(kickoff)
    .bind(status)
    .execute(pool)
    .await
    .unwrap();
    id
}

async fn seed_prediction(pool: &PgPool, match_id: Uuid, outcome: &str, probability: f64) {
    sqlx::query(
        "INSERT INTO analytics.prediction
         (id, match_id, model_version, market, outcome, line, probability,
          quality, inputs_hash, as_of)
         VALUES ($1,$2,$3,'1x2',$4,0,$5,'ok','diag',$6)",
    )
    .bind(Uuid::now_v7())
    .bind(match_id)
    .bind(MODEL)
    .bind(outcome)
    .bind(probability)
    .bind(Utc::now() + Duration::hours(2))
    .execute(pool)
    .await
    .unwrap();
}

async fn seed_quotes(pool: &PgPool, f: &Fixture, match_id: Uuid) {
    sqlx::query(
        "INSERT INTO fact.odds_snapshot (match_id, source_id, captured_at, market_count)
         VALUES ($1,$2,now(),3)
         ON CONFLICT (match_id, source_id) DO NOTHING",
    )
    .bind(match_id)
    .bind(f.source)
    .execute(pool)
    .await
    .unwrap();
    // 1.50 / 4.00 / 5.00 → implied összeg 1.1167, fair: 0.597 / 0.224 / 0.179.
    for (outcome, price) in [("home", 1.5), ("draw", 4.0), ("away", 5.0)] {
        sqlx::query(
            "INSERT INTO fact.odds_quote
             (match_id, source_id, bookmaker, market, outcome, line, phase, price)
             VALUES ($1,$2,'DiagBook','1x2',$3,0,'closing',$4)",
        )
        .bind(match_id)
        .bind(f.source)
        .bind(outcome)
        .bind(price)
        .execute(pool)
        .await
        .unwrap();
    }
}

async fn seed_market_prediction(
    pool: &PgPool,
    match_id: Uuid,
    market: &str,
    outcome: &str,
    line: f64,
    probability: f64,
    as_of: chrono::DateTime<Utc>,
) {
    sqlx::query(
        "INSERT INTO analytics.prediction
         (id, match_id, model_version, market, outcome, line, probability,
          quality, inputs_hash, as_of)
         VALUES ($1,$2,$3,$4,$5,$6,$7,'ok','diag',$8)",
    )
    .bind(Uuid::now_v7())
    .bind(match_id)
    .bind(MODEL)
    .bind(market)
    .bind(outcome)
    .bind(line)
    .bind(probability)
    .bind(as_of)
    .execute(pool)
    .await
    .unwrap();
}

async fn seed_measurement(pool: &PgPool, market: &str) {
    sqlx::query(
        "INSERT INTO analytics.measurement
         (id, model_version, date_from, date_to, market, sample_size, brier,
          brier_baseline, brier_market, difference, ci_low, ci_high, log_loss,
          wilson_low, wilson_high, inputs_hash)
         VALUES ($1,$2,current_date,current_date,$3,10,0.20,0.25,NULL,-0.05,
                 -0.08,-0.02,0.60,0.40,0.60,'diag')",
    )
    .bind(Uuid::now_v7())
    .bind(MODEL)
    .bind(market)
    .execute(pool)
    .await
    .unwrap();
}

/// A találatszám a dc, dnb, odd_even és a clean sheet piacokon is számol, és
/// az ou csak a 2,5 vonalat veszi (2026-12-21).
#[tokio::test]
async fn top1_hits_cover_new_markets_and_ou_uses_the_25_line() {
    let pool = test_pool().await;
    let f = seed_fixture(&pool).await;
    let kickoff = Utc::now() - Duration::days(1);
    let match_id = seed_match(&pool, &f, kickoff, "finished").await;
    sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,2,1)")
        .bind(match_id)
        .execute(&pool)
        .await
        .unwrap();
    // 2:1 — hazai győzelem, 3 gól (páratlan), a vendég szerez gólt.
    let as_of = kickoff - Duration::hours(3);
    let preds: [(&str, &str, f64, f64); 15] = [
        ("dc", "home_draw", 0.0, 0.60),
        ("dc", "home_away", 0.0, 0.70),
        ("dc", "draw_away", 0.0, 0.50),
        ("dnb", "home", 0.0, 0.60),
        ("dnb", "away", 0.0, 0.40),
        ("home_clean_sheet", "yes", 0.0, 0.60),
        ("home_clean_sheet", "no", 0.0, 0.40),
        ("away_clean_sheet", "yes", 0.0, 0.30),
        ("away_clean_sheet", "no", 0.0, 0.70),
        ("odd_even", "odd", 0.0, 0.40),
        ("odd_even", "even", 0.0, 0.60),
        // 2,5: az under a legvalószínűbb, de 3 gól jön → nincs találat.
        ("ou", "over", 2.5, 0.45),
        ("ou", "under", 2.5, 0.55),
        // 3,5: az under lenne a legvalószínűbb és nyerne is, de más vonal —
        // ha a végpont a vonalat nem szűrné, ez adna egy hamis találatot.
        ("ou", "over", 3.5, 0.10),
        ("ou", "under", 3.5, 0.90),
    ];
    for (market, outcome, line, probability) in preds {
        seed_market_prediction(&pool, match_id, market, outcome, line, probability, as_of).await;
    }

    let markets = [
        "dc",
        "dnb",
        "home_clean_sheet",
        "away_clean_sheet",
        "odd_even",
        "ou",
    ];
    for market in markets {
        seed_measurement(&pool, market).await;
    }

    let app = app(pool);
    let (status, body) = get(&app, "/v1/model/markets").await;
    assert_eq!(status, StatusCode::OK);
    let rows: serde_json::Value = serde_json::from_str(&body).unwrap();
    let hit = |market: &str| -> i64 {
        rows.as_array()
            .unwrap()
            .iter()
            .find(|r| r["market"] == market)
            .unwrap_or_else(|| panic!("hiányzó piac: {market}"))["top1_hits"]
            .as_i64()
            .unwrap()
    };
    // dc: a legvalószínűbb kiválasztás a 12 (0.70), hazai győzelemnél nyer.
    assert_eq!(hit("dc"), 1, "dc: a 12 a legvalószínűbb és nyer");
    // dnb: a hazai a legvalószínűbb és nyer.
    assert_eq!(hit("dnb"), 1);
    // home clean sheet: az „igen” a legvalószínűbb, de a vendég gólt szerez.
    assert_eq!(hit("home_clean_sheet"), 0);
    // away clean sheet: a „nem” a legvalószínűbb és nyer.
    assert_eq!(hit("away_clean_sheet"), 1);
    // odd_even: a páros a legvalószínűbb, de 3 gól jött.
    assert_eq!(hit("odd_even"), 0);
    // ou: csak a 2,5 vonal számít, ott az under veszít.
    assert_eq!(hit("ou"), 0, "az ou csak a 2,5 vonalat veszi");
}

/// A kalibrációs sávok összege: (minta, találat).
async fn calibration_hits(app: &axum::Router, market: &str) -> (f64, f64) {
    let uri = format!("/v1/model/calibration?market={market}");
    let (status, body) = get(app, &uri).await;
    assert_eq!(status, StatusCode::OK, "{market}");
    let rows: serde_json::Value = serde_json::from_str(&body).unwrap();
    let mut n = 0.0;
    let mut hits = 0.0;
    for row in rows.as_array().unwrap() {
        let count = row["n"].as_f64().unwrap();
        n += count;
        hits += count * row["actual"].as_f64().unwrap();
    }
    (n, hits)
}

/// A lefedettség és a kalibráció a dc, dnb, odd_even és a clean sheet
/// piacokra is számol (2026-12-21, E4).
#[tokio::test]
async fn coverage_and_calibration_count_the_new_markets() {
    let pool = test_pool().await;
    let f = seed_fixture(&pool).await;
    let kickoff = Utc::now() - Duration::days(1);
    let match_id = seed_match(&pool, &f, kickoff, "finished").await;
    sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,2,1)")
        .bind(match_id)
        .execute(&pool)
        .await
        .unwrap();
    // 2:1 — hazai győzelem, 3 gól (páratlan), a vendég szerez gólt.
    let as_of = kickoff - Duration::hours(3);
    let preds: [(&str, &str); 11] = [
        ("dc", "home_draw"),
        ("dc", "home_away"),
        ("dc", "draw_away"),
        ("dnb", "home"),
        ("dnb", "away"),
        ("odd_even", "odd"),
        ("odd_even", "even"),
        ("home_clean_sheet", "yes"),
        ("home_clean_sheet", "no"),
        ("away_clean_sheet", "yes"),
        ("away_clean_sheet", "no"),
    ];
    for (market, outcome) in preds {
        seed_market_prediction(&pool, match_id, market, outcome, 0.0, 0.5, as_of).await;
    }

    let day = kickoff.date_naive();
    let app = app(pool);
    let (status, body) = get(&app, &format!("/v1/model/coverage?from={day}&to={day}")).await;
    assert_eq!(status, StatusCode::OK);
    let rows: serde_json::Value = serde_json::from_str(&body).unwrap();
    let row = rows
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["date"] == day.to_string())
        .expect("van sor a napra");
    assert_eq!(row["finished"], 1);
    assert_eq!(row["pred_1x2"], 0, "nincs 1x2 predikció");
    for key in [
        "pred_dc",
        "pred_dnb",
        "pred_odd_even",
        "pred_home_clean_sheet",
        "pred_away_clean_sheet",
    ] {
        assert_eq!(row[key], 1, "{key}: egy meccs lefedve");
    }

    // dc: a 1X és a 12 is nyer hazai győzelemnél.
    let (n, hits) = calibration_hits(&app, "dc").await;
    assert_eq!(n, 3.0);
    assert_approx(hits / n, 2.0 / 3.0, "dc kalibráció");
    // dnb: a hazai nyer, a vendég nem.
    let (n, hits) = calibration_hits(&app, "dnb").await;
    assert_eq!(n, 2.0);
    assert_approx(hits / n, 0.5, "dnb kalibráció");
    // home clean sheet: a vendég gólt szerez → az „igen” nem, a „nem” igen.
    let (n, hits) = calibration_hits(&app, "home_clean_sheet").await;
    assert_eq!(n, 2.0);
    assert_approx(hits / n, 0.5, "home clean sheet kalibráció");
    // odd_even: 3 gól → a páratlan nyer.
    let (n, hits) = calibration_hits(&app, "odd_even").await;
    assert_eq!(n, 2.0);
    assert_approx(hits / n, 0.5, "odd_even kalibráció");
    // away clean sheet: a hazai gólt szerez → az „igen” nem, a „nem” igen.
    let (n, hits) = calibration_hits(&app, "away_clean_sheet").await;
    assert_eq!(n, 2.0);
    assert_approx(hits / n, 0.5, "away clean sheet kalibráció");

    // Ismeretlen piac: 400 marad.
    let (status, _) = get(&app, "/v1/model/calibration?market=ismeretlen").await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
}

/// 2026-12-23: a DNB döntetlen void (a tét visszajár), ezért a dnb
/// kalibrációból kimarad, nem számít mindkét oldal veszteségének.
#[tokio::test]
async fn dnb_calibration_excludes_draws() {
    let pool = test_pool().await;
    let f = seed_fixture(&pool).await;
    let kickoff = Utc::now() - Duration::days(1);
    let as_of = kickoff - Duration::hours(3);
    // Meccs 1: 2:1 — a hazai nyer.
    let win = seed_match(&pool, &f, kickoff, "finished").await;
    sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,2,1)")
        .bind(win)
        .execute(&pool)
        .await
        .unwrap();
    seed_market_prediction(&pool, win, "dnb", "home", 0.0, 0.60, as_of).await;
    seed_market_prediction(&pool, win, "dnb", "away", 0.0, 0.40, as_of).await;
    // Meccs 2: 1:1 — döntetlen, void, nem szerepel a kalibrációban.
    let draw = seed_match(&pool, &f, kickoff - Duration::hours(1), "finished").await;
    sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,1,1)")
        .bind(draw)
        .execute(&pool)
        .await
        .unwrap();
    seed_market_prediction(&pool, draw, "dnb", "home", 0.0, 0.60, as_of).await;
    seed_market_prediction(&pool, draw, "dnb", "away", 0.0, 0.40, as_of).await;

    let app = app(pool);
    let (n, hits) = calibration_hits(&app, "dnb").await;
    assert_eq!(
        n, 2.0,
        "a döntetlen kimarad: csak a 2:1 meccs két kimenetele"
    );
    assert_approx(hits / n, 0.5, "dnb kalibráció");
}

#[tokio::test]
async fn coverage_counts_finished_matches_once_with_three_prediction_joins() {
    let pool = test_pool().await;
    let f = seed_fixture(&pool).await;
    let day = (Utc::now() - Duration::days(1)).date_naive();

    // Meccs predikciókkal: 3 sor a prediction táblában.
    let with_pred = seed_match(&pool, &f, Utc::now() - Duration::days(1), "finished").await;
    for (outcome, probability) in [("home", 0.5), ("draw", 0.25), ("away", 0.25)] {
        seed_prediction(&pool, with_pred, outcome, probability).await;
    }
    // Meccs predikció nélkül: a LEFT JOIN miatt a régi lekérdezés ezt is
    // megsokszorozta.
    let without_pred = seed_match(&pool, &f, Utc::now() - Duration::days(1), "finished").await;
    assert!(without_pred != with_pred);

    let app = app(pool);
    let (status, body) = get(&app, &format!("/v1/model/coverage?from={day}&to={day}")).await;
    assert_eq!(status, StatusCode::OK);
    let value: serde_json::Value = serde_json::from_str(&body).unwrap();
    let row = value
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["date"] == day.to_string())
        .expect("van sor a napra");
    assert_eq!(row["finished"], 2, "két lezárt meccs, nem hatszor kettő");
    assert_eq!(row["pred_1x2"], 1, "csak az egyik meccshez van predikció");
}

#[tokio::test]
async fn value_bets_use_fair_edge_and_skip_started_matches() {
    let pool = test_pool().await;
    let f = seed_fixture(&pool).await;
    let tomorrow = (Utc::now() + Duration::days(1)).date_naive();
    let yesterday = (Utc::now() - Duration::days(1)).date_naive();

    // Jövőbeli meccs: a modell 0.70-et ad a hazaira, a fair piac 0.597 →
    // 10,3% edge. A nyers implied 0.667, ehhez mérve csak 3,3% lenne.
    let future = seed_match(&pool, &f, Utc::now() + Duration::days(1), "scheduled").await;
    seed_quotes(&pool, &f, future).await;
    for (outcome, probability) in [("home", 0.70), ("draw", 0.20), ("away", 0.10)] {
        seed_prediction(&pool, future, outcome, probability).await;
    }

    // Már lejátszott meccs ugyanilyen edge-dzsel: nem lehet a listában.
    let past = seed_match(&pool, &f, Utc::now() - Duration::days(1), "finished").await;
    seed_quotes(&pool, &f, past).await;
    for (outcome, probability) in [("home", 0.70), ("draw", 0.20), ("away", 0.10)] {
        seed_prediction(&pool, past, outcome, probability).await;
    }

    let app = app(pool);
    let (status, body) = get(
        &app,
        &format!("/v1/model/value-bets?date={tomorrow}&min_edge=0.05"),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    let bets: serde_json::Value = serde_json::from_str(&body).unwrap();
    let bets = bets.as_array().unwrap();
    assert_eq!(bets.len(), 1, "csak a jövőbeli meccs hazai kimenete");
    let bet = &bets[0];
    assert_eq!(bet["market"], "1x2");
    assert_eq!(bet["outcome"], "home");
    assert_eq!(bet["odds"], 1.5);
    assert_approx(
        bet["raw_implied"].as_f64().unwrap(),
        2.0 / 3.0,
        "nyers implied",
    );
    assert_approx(
        bet["market_probability"].as_f64().unwrap(),
        0.666_667 / 1.116_667,
        "fair, margin nélküli piac",
    );
    assert_approx(
        bet["edge"].as_f64().unwrap(),
        0.70 - 0.666_667 / 1.116_667,
        "0.70 modell mínusz fair piac",
    );
    assert_eq!(bet["source_url"], "", "nincs forrás-rekord → nincs link");

    let (status, body) = get(
        &app,
        &format!("/v1/model/value-bets?date={yesterday}&min_edge=0.05"),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    let past_bets: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert!(
        past_bets.as_array().unwrap().is_empty(),
        "lejátszott meccs nem value bet"
    );
}
