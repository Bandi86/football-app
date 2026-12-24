//! Kitti Labor „5 Best of” integrációs teszt (2026-12-24).
//!
//! Három nap: vesztes szelvény, nyertes szelvény void lábbal, majd kevés
//! jelölt (`no_ticket`). Ellenőrzi a backtestet, a tárolást, az idempotenciát
//! és hogy a core Kitti Bot portfólió érintetlen marad.

use chrono::{DateTime, Duration, NaiveDate, Utc};
use football_kittybot::{best_of, best_of_repository, best_of_store};
use football_storage::test_support::{seed_min_match, test_pool};
use sqlx::{Connection, PgPool};
use uuid::Uuid;

const CLEANUP_TABLES: &str = "analytics.prediction, stage.observation, identity.source_entity_ref, \
     raw.capture, raw.artifact, ops.source, core.match_result, core.match, core.team, \
     core.entity, core.competition, core.season, core.country, kitti_lab.run, \
     kitti_lab.best_of_run, kitti_lab.best_of_ticket, kitti_lab.best_of_leg";

struct Cleanup {
    url: String,
}

impl Drop for Cleanup {
    fn drop(&mut self) {
        let url = self.url.clone();
        let _ = std::thread::spawn(move || {
            let Ok(runtime) = tokio::runtime::Builder::new_current_thread()
                .enable_all()
                .build()
            else {
                return;
            };
            runtime.block_on(async move {
                let Ok(mut conn) = sqlx::PgConnection::connect(&url).await else {
                    return;
                };
                let _ = sqlx::raw_sql(&format!("TRUNCATE {CLEANUP_TABLES} CASCADE"))
                    .execute(&mut conn)
                    .await;
            });
        })
        .join();
    }
}

fn test_database_url() -> String {
    if let Ok(value) = std::env::var("TEST_DATABASE_URL") {
        return value;
    }
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../.env");
    let text = std::fs::read_to_string(path).expect("repo .env olvasása");
    text.lines()
        .find_map(|line| {
            let line = line.trim();
            let (name, value) = line.split_once('=')?;
            (name.trim() == "TEST_DATABASE_URL").then(|| {
                value
                    .trim()
                    .trim_matches(|c| c == '"' || c == '\'')
                    .to_string()
            })
        })
        .expect("TEST_DATABASE_URL kötelező az integrációs teszthez")
}

fn utc(s: &str) -> DateTime<Utc> {
    DateTime::parse_from_rfc3339(s)
        .expect("időpont")
        .with_timezone(&Utc)
}

struct Fixture {
    competition_id: Uuid,
    season_id: Uuid,
    home_team_id: Uuid,
    away_team_id: Uuid,
    source_id: Uuid,
    capture_id: Uuid,
}

async fn seed_fixture(pool: &PgPool) -> Fixture {
    let (first_match, source_id) = seed_min_match(pool).await;
    let (competition_id, season_id, home_team_id, away_team_id): (Uuid, Uuid, Uuid, Uuid) =
        sqlx::query_as(
            "SELECT competition_id, season_id, home_team_id, away_team_id
               FROM core.match WHERE id = $1",
        )
        .bind(first_match)
        .fetch_one(pool)
        .await
        .expect("seed meccs");

    // Egy capture/artifact elég a teszt összes megfigyeléséhez.
    let artifact_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO raw.artifact
         (id, content_sha256, compression, byte_size, storage_key, media_type)
         VALUES ($1,$2,'none',0,$3,'application/json')",
    )
    .bind(artifact_id)
    .bind(format!("sha-{artifact_id}"))
    .bind(format!("key-{artifact_id}"))
    .execute(pool)
    .await
    .expect("artifact");
    let capture_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO raw.capture
         (id, source_id, artifact_id, endpoint_key, request_url, requested_at,
          received_at, http_status, adapter_version, parser_version, request_key)
         VALUES ($1,$2,$3,'day','https://example.test/best-of',now(),now(),200,'t','p',$4)",
    )
    .bind(capture_id)
    .bind(source_id)
    .bind(artifact_id)
    .bind(format!("req-{capture_id}"))
    .execute(pool)
    .await
    .expect("capture");

    Fixture {
        competition_id,
        season_id,
        home_team_id,
        away_team_id,
        source_id,
        capture_id,
    }
}

/// Meccs létrehozása; `result`: `None` = nincs eredmény, `Some((h, a))` =
/// lezárt eredmény, `Some((-1, -1))` = törölt (canceled) meccs.
async fn seed_match(
    pool: &PgPool,
    fx: &Fixture,
    kickoff: DateTime<Utc>,
    status: &str,
    result: Option<(i16, i16)>,
) -> Uuid {
    let match_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
         (id, competition_id, season_id, home_team_id, away_team_id, kickoff_at,
          competition_timezone, status)
         VALUES ($1,$2,$3,$4,$5,$6,'Europe/Budapest',$7)",
    )
    .bind(match_id)
    .bind(fx.competition_id)
    .bind(fx.season_id)
    .bind(fx.home_team_id)
    .bind(fx.away_team_id)
    .bind(kickoff)
    .bind(status)
    .execute(pool)
    .await
    .expect("meccs");

    if let Some((home_ft, away_ft)) = result
        && home_ft >= 0
        && away_ft >= 0
    {
        sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,$2,$3)")
            .bind(match_id)
            .bind(home_ft)
            .bind(away_ft)
            .execute(pool)
            .await
            .expect("eredmény");
    }
    match_id
}

/// 1x2 predikciók + kickoff előtti odds ugyanarra a meccsre.
async fn seed_prediction_and_odds(
    pool: &PgPool,
    fx: &Fixture,
    match_id: Uuid,
    kickoff: DateTime<Utc>,
    home_p: f64,
) {
    let as_of = kickoff - Duration::hours(1);
    let outcomes = [
        ("home", home_p),
        ("draw", (1.0 - home_p) * 0.6),
        ("away", (1.0 - home_p) * 0.4),
    ];
    for (outcome, probability) in outcomes {
        sqlx::query(
            "INSERT INTO analytics.prediction
             (id, match_id, model_version, market, outcome, line, probability,
              fair_odds, edge, quality, inputs_hash, as_of)
             VALUES ($1,$2,'best-of-test','1x2',$3,0,$4,2.0,0,'ok','h',$5)",
        )
        .bind(Uuid::now_v7())
        .bind(match_id)
        .bind(outcome)
        .bind(probability)
        .bind(as_of)
        .execute(pool)
        .await
        .expect("predikció");
    }

    let natural_key = format!("fm:best-of-{match_id}");
    let payload = serde_json::json!({
        "quotes": [
            {"market":"1x2","outcome":"home","line":0,"price":1.80,"bookmaker":"Tippmix","phase":"opening"},
            {"market":"1x2","outcome":"draw","line":0,"price":3.50,"bookmaker":"Tippmix","phase":"opening"},
            {"market":"1x2","outcome":"away","line":0,"price":4.20,"bookmaker":"Tippmix","phase":"opening"},
        ],
        "market_count": 1,
    });
    sqlx::query(
        "INSERT INTO stage.observation
         (id, source_id, capture_id, entity_kind, aspect, natural_key,
          source_record_key, observed_at, normalized_payload,
          schema_version, quality_flags, content_hash)
         VALUES ($1,$2,$3,'match','match_odds',$4,$4,$5,$6,'1.0','{}',$7)",
    )
    .bind(Uuid::now_v7())
    .bind(fx.source_id)
    .bind(fx.capture_id)
    .bind(&natural_key)
    .bind(kickoff - Duration::hours(2))
    .bind(&payload)
    .bind(format!("hash-{match_id}"))
    .execute(pool)
    .await
    .expect("megfigyelés");
    sqlx::query(
        "INSERT INTO identity.source_entity_ref
         (id, source_id, entity_kind, source_entity_id, entity_id, method)
         VALUES ($1,$2,'match',$3,$4,'fixture_seed')",
    )
    .bind(Uuid::now_v7())
    .bind(fx.source_id)
    .bind(&natural_key)
    .bind(match_id)
    .execute(pool)
    .await
    .expect("ref");
}

#[tokio::test]
async fn best_of_backtest_and_store_daily_tickets() {
    let pool = test_pool().await;
    let guard = Cleanup {
        url: test_database_url(),
    };
    let fx = seed_fixture(&pool).await;

    // 1. nap (12-20): 6 meccs, az 5 legjobb közül az ötödik veszít.
    let mut day1 = Vec::new();
    for i in 0..6 {
        let kickoff = utc("2026-12-20T12:00:00Z") + Duration::minutes(i * 30);
        let id = seed_match(&pool, &fx, kickoff, "finished", Some((2, 1))).await;
        let p = 0.70 - i as f64 * 0.01;
        seed_prediction_and_odds(&pool, &fx, id, kickoff, p).await;
        day1.push(id);
    }
    // Az ötödik (legkisebb p a top 5-ben) veszít: 0:1.
    sqlx::query("UPDATE core.match_result SET home_ft = 0, away_ft = 1 WHERE match_id = $1")
        .bind(day1[4])
        .execute(&pool)
        .await
        .expect("vesztes eredmény");

    // 2. nap (12-21): 5 meccs; az ötödik törölt (void), a többi nyer.
    for i in 0..5 {
        let kickoff = utc("2026-12-21T12:00:00Z") + Duration::minutes(i * 30);
        let status = if i == 4 { "canceled" } else { "finished" };
        let result = if i == 4 { None } else { Some((2, 1)) };
        let id = seed_match(&pool, &fx, kickoff, status, result).await;
        seed_prediction_and_odds(&pool, &fx, id, kickoff, 0.70 - i as f64 * 0.01).await;
    }

    // 3. nap (12-22): csak 4 meccs → nincs szelvény.
    for i in 0..4 {
        let kickoff = utc("2026-12-22T12:00:00Z") + Duration::minutes(i * 30);
        let id = seed_match(&pool, &fx, kickoff, "finished", Some((2, 1))).await;
        seed_prediction_and_odds(&pool, &fx, id, kickoff, 0.70 - i as f64 * 0.01).await;
    }

    let from = NaiveDate::from_ymd_opt(2026, 12, 20).unwrap();
    let to = NaiveDate::from_ymd_opt(2026, 12, 22).unwrap();
    let report = best_of_repository::run_backtest(&pool, from, to, "best-of-test")
        .await
        .expect("best of backtest");

    assert_eq!(report.model_version, "best-of-test");
    assert_eq!(report.days.len(), 3);
    assert_eq!(report.summary.days, 3);
    assert_eq!(report.summary.no_ticket_days, 1);
    assert_eq!(report.summary.tickets, 2);
    assert_eq!(report.summary.won_tickets, 1);
    assert_eq!(report.summary.lost_tickets, 1);
    assert_eq!(report.summary.tips, 10);
    assert_eq!(report.summary.tips_won, 8);
    assert_eq!(report.summary.tips_lost, 1);
    assert_eq!(report.summary.tips_void, 1);

    let day1_report = &report.days[0];
    let day1_ticket = day1_report.ticket.as_ref().expect("day1 ticket");
    assert_eq!(day1_ticket.status, best_of::TicketStatus::Lost);
    assert_eq!(day1_ticket.lost_legs, 1);
    assert_eq!(day1_ticket.won_legs, 4);
    assert_eq!(day1_ticket.legs[4].match_id, day1[4]);

    let day2_report = &report.days[1];
    let day2_ticket = day2_report.ticket.as_ref().expect("day2 ticket");
    assert_eq!(day2_ticket.status, best_of::TicketStatus::Won);
    assert_eq!(day2_ticket.void_legs, 1);
    let expected_payout = 1.80_f64.powi(4);
    assert!((day2_ticket.payout.unwrap() - expected_payout).abs() < 1e-9);
    assert!(report.days[2].ticket.is_none());

    // Tárolás + visszaolvasás.
    let run_date = NaiveDate::from_ymd_opt(2026, 12, 24).unwrap();
    best_of_store::store_run(&pool, run_date, &report)
        .await
        .expect("store run");
    // Ismételt tárolás nem duplikál.
    best_of_store::store_run(&pool, run_date, &report)
        .await
        .expect("store run again");

    let runs = best_of_store::latest_runs(&pool)
        .await
        .expect("latest runs");
    assert_eq!(runs.len(), 1);
    assert_eq!(runs[0].model_version, "best-of-test");
    assert_eq!(runs[0].days, 3);
    assert_eq!(runs[0].no_ticket_days, 1);
    assert_eq!(runs[0].tickets, 2);
    assert_eq!(runs[0].won_tickets, 1);
    assert_eq!(runs[0].lost_tickets, 1);

    let tickets = best_of_store::recent_tickets(&pool, "best-of-test", from, to)
        .await
        .expect("tickets");
    assert_eq!(tickets.len(), 3, "3 nap, 1 no_ticket sorral");
    let by_date: std::collections::HashMap<NaiveDate, _> =
        tickets.iter().map(|t| (t.match_date, t)).collect();
    assert_eq!(by_date[&from].status, "lost");
    assert_eq!(by_date[&from].legs, 5);
    assert_eq!(
        by_date[&NaiveDate::from_ymd_opt(2026, 12, 21).unwrap()].status,
        "won"
    );
    assert_eq!(by_date[&to].status, "no_ticket");
    assert_eq!(by_date[&to].legs, 0);
    assert!(by_date[&to].combined_odds.is_none());

    let day1_id = by_date[&from].id;
    let legs = best_of_store::ticket_legs(&pool, day1_id)
        .await
        .expect("legs");
    assert_eq!(legs.len(), 5);
    assert_eq!(legs[0].rank, 1);
    assert_eq!(legs[4].result, "lost");
    let run_exists = best_of_store::run_exists(&pool, run_date, "best-of-test")
        .await
        .expect("run exists");
    assert!(run_exists);

    // A core Kitti Bot portfólió érintetlen.
    let core_slips: i64 = sqlx::query_scalar("SELECT count(*) FROM kitti_bot.pick_slip")
        .fetch_one(&pool)
        .await
        .expect("core slips");
    assert_eq!(core_slips, 0, "a labor nem ír a core kitti_bot.* táblákba");

    drop(guard);
}

#[tokio::test]
async fn degraded_predictions_are_not_candidates() {
    let pool = test_pool().await;
    let guard = Cleanup {
        url: test_database_url(),
    };
    let fx = seed_fixture(&pool).await;
    let mut ids = Vec::new();
    for i in 0..6 {
        let kickoff = utc("2026-12-23T12:00:00Z") + Duration::minutes(i * 30);
        let id = seed_match(&pool, &fx, kickoff, "finished", Some((2, 1))).await;
        seed_prediction_and_odds(&pool, &fx, id, kickoff, 0.60 + i as f64 * 0.01).await;
        ids.push(id);
    }
    // A legjobb valószínűségű, de degraded minőségű jelölt nem kerülhet be.
    sqlx::query("UPDATE analytics.prediction SET quality = 'degraded' WHERE match_id = $1")
        .bind(ids[5])
        .execute(&pool)
        .await
        .expect("degraded");

    let day = NaiveDate::from_ymd_opt(2026, 12, 23).unwrap();
    let report = best_of_repository::run_backtest(&pool, day, day, "best-of-test")
        .await
        .expect("backtest");
    let day_report = &report.days[0];
    assert_eq!(
        day_report.candidates, 15,
        "a degraded meccs 3 jelöltje kimarad"
    );
    assert_eq!(day_report.eligible_matches, 5);
    let ticket = day_report.ticket.as_ref().expect("ticket");
    assert!(ticket.legs.iter().all(|leg| leg.match_id != ids[5]));
    assert_eq!(report.summary.tickets, 1);

    drop(guard);
}

#[tokio::test]
async fn best_of_only_uses_1x2_ou_btts() {
    let pool = test_pool().await;
    let guard = Cleanup {
        url: test_database_url(),
    };
    let fx = seed_fixture(&pool).await;
    for i in 0..5 {
        let kickoff = utc("2026-12-23T12:00:00Z") + Duration::minutes(i * 30);
        let id = seed_match(&pool, &fx, kickoff, "finished", Some((2, 1))).await;
        seed_prediction_and_odds(&pool, &fx, id, kickoff, 0.60).await;
    }
    // Egy magas valószínűségű dc jelölt: a stratégiában nem szerepelhet.
    let kickoff = utc("2026-12-23T15:00:00Z");
    let dc_match = seed_match(&pool, &fx, kickoff, "finished", Some((2, 1))).await;
    sqlx::query(
        "INSERT INTO analytics.prediction
         (id, match_id, model_version, market, outcome, line, probability,
          fair_odds, edge, quality, inputs_hash, as_of)
         VALUES ($1,$2,'best-of-test','dc','home_draw',0,0.99,2.0,0,'ok','h',$3)",
    )
    .bind(Uuid::now_v7())
    .bind(dc_match)
    .bind(kickoff - Duration::hours(1))
    .execute(&pool)
    .await
    .expect("dc predikció");
    let natural_key = format!("fm:dc-{dc_match}");
    let payload = serde_json::json!({
        "quotes": [
            {"market":"dc","outcome":"home_draw","line":0,"price":1.60,"bookmaker":"Tippmix","phase":"opening"},
            {"market":"dc","outcome":"home_away","line":0,"price":1.90,"bookmaker":"Tippmix","phase":"opening"},
            {"market":"dc","outcome":"draw_away","line":0,"price":1.80,"bookmaker":"Tippmix","phase":"opening"},
        ],
        "market_count": 1,
    });
    sqlx::query(
        "INSERT INTO stage.observation
         (id, source_id, capture_id, entity_kind, aspect, natural_key,
          source_record_key, observed_at, normalized_payload,
          schema_version, quality_flags, content_hash)
         VALUES ($1,$2,$3,'match','match_odds',$4,$4,$5,$6,'1.0','{}',$7)",
    )
    .bind(Uuid::now_v7())
    .bind(fx.source_id)
    .bind(fx.capture_id)
    .bind(&natural_key)
    .bind(kickoff - Duration::hours(2))
    .bind(&payload)
    .bind(format!("hash-dc-{dc_match}"))
    .execute(&pool)
    .await
    .expect("dc megfigyelés");
    sqlx::query(
        "INSERT INTO identity.source_entity_ref
         (id, source_id, entity_kind, source_entity_id, entity_id, method)
         VALUES ($1,$2,'match',$3,$4,'fixture_seed')",
    )
    .bind(Uuid::now_v7())
    .bind(fx.source_id)
    .bind(&natural_key)
    .bind(dc_match)
    .execute(&pool)
    .await
    .expect("dc ref");

    let day = NaiveDate::from_ymd_opt(2026, 12, 23).unwrap();
    let report = best_of_repository::run_backtest(&pool, day, day, "best-of-test")
        .await
        .expect("backtest");
    let day_report = &report.days[0];
    assert_eq!(day_report.candidates, 15, "csak az öt meccs 1x2 jelöltjei");
    assert_eq!(day_report.eligible_matches, 5);
    let ticket = day_report.ticket.as_ref().expect("ticket");
    assert!(
        ticket
            .legs
            .iter()
            .all(|leg| ["1x2", "ou", "btts"].contains(&leg.market.as_str())),
        "csak 1x2/ou/btts láb"
    );
    assert_eq!(report.markets, vec!["1x2", "ou", "btts"]);

    drop(guard);
}
