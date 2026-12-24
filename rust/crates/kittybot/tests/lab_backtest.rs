//! Kitti Labor backtest integrációs teszt (2026-12-23).
//!
//! Seedelt lezárt meccs + 1x2 predikció + kickoff előtti `match_odds`
//! megfigyelés; ellenőrzi, hogy a motor a piaci árból és az eredményből
//! helyes kar-eredményeket számol, és hogy a push kizárva jelenik meg.

use chrono::NaiveDate;
use football_kittybot::lab_repository;
use football_storage::test_support::{seed_min_match, test_pool};
use sqlx::{Connection, PgPool};
use uuid::Uuid;

const CLEANUP_TABLES: &str = "analytics.prediction, stage.observation, identity.source_entity_ref, \
     raw.capture, raw.artifact, ops.source, core.match_result, core.match, core.team, \
     core.entity, core.competition, core.season, core.country, kitti_lab.run";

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

async fn seed_predictions(pool: &PgPool, match_id: Uuid, as_of: &str) {
    let rows = [("home", 0.60), ("draw", 0.25), ("away", 0.15)];
    for (outcome, probability) in rows {
        sqlx::query(
            "INSERT INTO analytics.prediction
             (id, match_id, model_version, market, outcome, line, probability,
              fair_odds, edge, quality, inputs_hash, as_of)
             VALUES ($1,$2,'lab-test','1x2',$3,0,$4,2.0,0,'ok','h',$5)",
        )
        .bind(Uuid::now_v7())
        .bind(match_id)
        .bind(outcome)
        .bind(probability)
        .bind(
            chrono::DateTime::parse_from_rfc3339(as_of)
                .expect("as_of")
                .with_timezone(&chrono::Utc),
        )
        .execute(pool)
        .await
        .expect("predikció");
    }
}

async fn seed_1x2_odds(pool: &PgPool, match_id: Uuid, observed_at: &str) {
    let source_id: Uuid = sqlx::query_scalar(
        "INSERT INTO ops.source (id, code, display_name) VALUES ($1,'research','Research')
         ON CONFLICT (code) DO UPDATE SET display_name=EXCLUDED.display_name RETURNING id",
    )
    .bind(Uuid::now_v7())
    .fetch_one(pool)
    .await
    .expect("source");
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
         VALUES ($1,$2,$3,'day','https://example.test/day',now(),now(),200,'t','p',$4)",
    )
    .bind(capture_id)
    .bind(source_id)
    .bind(artifact_id)
    .bind(format!("req-{capture_id}"))
    .execute(pool)
    .await
    .expect("capture");

    let payload = serde_json::json!({
        "quotes": [
            {"market":"1x2","outcome":"home","line":0,"price":2.00,"bookmaker":"Tippmix","phase":"opening"},
            {"market":"1x2","outcome":"draw","line":0,"price":3.50,"bookmaker":"Tippmix","phase":"opening"},
            {"market":"1x2","outcome":"away","line":0,"price":4.00,"bookmaker":"Tippmix","phase":"opening"},
        ],
        "market_count": 1,
    });
    let natural_key = format!("fm:lab-{match_id}");
    sqlx::query(
        "INSERT INTO stage.observation
         (id, source_id, capture_id, entity_kind, aspect, natural_key,
          source_record_key, observed_at, normalized_payload,
          schema_version, quality_flags, content_hash)
         VALUES ($1,$2,$3,'match','match_odds',$4,$4,$5,$6,'1.0','{}',$7)",
    )
    .bind(Uuid::now_v7())
    .bind(source_id)
    .bind(capture_id)
    .bind(&natural_key)
    .bind(
        chrono::DateTime::parse_from_rfc3339(observed_at)
            .expect("observed_at")
            .with_timezone(&chrono::Utc),
    )
    .bind(&payload)
    .bind(format!("hash-{match_id}"))
    .execute(pool)
    .await
    .expect("observation");

    sqlx::query(
        "INSERT INTO identity.source_entity_ref
         (id, source_id, entity_kind, source_entity_id, entity_id, method)
         VALUES ($1,$2,'match',$3,$4,'fixture_seed')",
    )
    .bind(Uuid::now_v7())
    .bind(source_id)
    .bind(&natural_key)
    .bind(match_id)
    .execute(pool)
    .await
    .expect("ref");
}

async fn seed_dc_dnb_predictions(pool: &PgPool, match_id: Uuid, as_of: &str) {
    let rows = [
        ("dc", "home_draw", 0.80),
        ("dc", "home_away", 0.80),
        ("dc", "draw_away", 0.50),
        ("dnb", "home", 0.65),
        ("dnb", "away", 0.35),
    ];
    for (market, outcome, probability) in rows {
        sqlx::query(
            "INSERT INTO analytics.prediction
             (id, match_id, model_version, market, outcome, line, probability,
              fair_odds, edge, quality, inputs_hash, as_of)
             VALUES ($1,$2,'lab-test-new',$3,$4,0,$5,2.0,0,'ok','h',$6)",
        )
        .bind(Uuid::now_v7())
        .bind(match_id)
        .bind(market)
        .bind(outcome)
        .bind(probability)
        .bind(
            chrono::DateTime::parse_from_rfc3339(as_of)
                .expect("as_of")
                .with_timezone(&chrono::Utc),
        )
        .execute(pool)
        .await
        .expect("predikció");
    }
}

async fn seed_dc_dnb_odds(pool: &PgPool, match_id: Uuid, observed_at: &str) {
    let source_id: Uuid = sqlx::query_scalar(
        "INSERT INTO ops.source (id, code, display_name) VALUES ($1,'research','Research')
         ON CONFLICT (code) DO UPDATE SET display_name=EXCLUDED.display_name RETURNING id",
    )
    .bind(Uuid::now_v7())
    .fetch_one(pool)
    .await
    .expect("source");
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
         VALUES ($1,$2,$3,'day','https://example.test/day',now(),now(),200,'t','p',$4)",
    )
    .bind(capture_id)
    .bind(source_id)
    .bind(artifact_id)
    .bind(format!("req-{capture_id}"))
    .execute(pool)
    .await
    .expect("capture");

    // A dc a Tippmix régi kétesély-neveivel jön (`1x`/`12`/`2x`).
    let payload = serde_json::json!({
        "quotes": [
            {"market":"double_chance","outcome":"1x","line":0,"price":1.40,"bookmaker":"Tippmix","phase":"opening"},
            {"market":"double_chance","outcome":"12","line":0,"price":1.30,"bookmaker":"Tippmix","phase":"opening"},
            {"market":"double_chance","outcome":"2x","line":0,"price":1.60,"bookmaker":"Tippmix","phase":"opening"},
            {"market":"dnb","outcome":"home","line":0,"price":1.80,"bookmaker":"Tippmix","phase":"opening"},
            {"market":"dnb","outcome":"away","line":0,"price":2.10,"bookmaker":"Tippmix","phase":"opening"},
        ],
        "market_count": 2,
    });
    let natural_key = format!("fm:lab-new-{match_id}");
    sqlx::query(
        "INSERT INTO stage.observation
         (id, source_id, capture_id, entity_kind, aspect, natural_key,
          source_record_key, observed_at, normalized_payload,
          schema_version, quality_flags, content_hash)
         VALUES ($1,$2,$3,'match','match_odds',$4,$4,$5,$6,'1.0','{}',$7)",
    )
    .bind(Uuid::now_v7())
    .bind(source_id)
    .bind(capture_id)
    .bind(&natural_key)
    .bind(
        chrono::DateTime::parse_from_rfc3339(observed_at)
            .expect("observed_at")
            .with_timezone(&chrono::Utc),
    )
    .bind(&payload)
    .bind(format!("hash-new-{match_id}"))
    .execute(pool)
    .await
    .expect("observation");

    sqlx::query(
        "INSERT INTO identity.source_entity_ref
         (id, source_id, entity_kind, source_entity_id, entity_id, method)
         VALUES ($1,$2,'match',$3,$4,'fixture_seed')",
    )
    .bind(Uuid::now_v7())
    .bind(source_id)
    .bind(&natural_key)
    .bind(match_id)
    .execute(pool)
    .await
    .expect("ref");
}

#[tokio::test]
async fn lab_backtest_binds_dc_and_dnb_markets() {
    let pool = test_pool().await;
    let guard = Cleanup {
        url: test_database_url(),
    };
    let (match_id, _source_id) = seed_min_match(&pool).await;
    // 2:1 → dc: home_draw és home_away nyer; dnb: home nyer.
    sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,2,1)")
        .bind(match_id)
        .execute(&pool)
        .await
        .expect("eredmény");
    seed_dc_dnb_predictions(&pool, match_id, "2026-11-14T12:00:00Z").await;
    seed_dc_dnb_odds(&pool, match_id, "2026-11-14T10:00:00Z").await;

    let day = NaiveDate::from_ymd_opt(2026, 11, 14).unwrap();
    let report =
        lab_repository::run_backtest(&pool, day, day, Some("lab-test-new"), &["dc", "dnb"])
            .await
            .expect("backtest");
    assert_eq!(report.samples, 5, "3 dc + 2 dnb kimenetel");
    assert_eq!(report.matches, 1);

    let dc = report
        .arms
        .iter()
        .find(|a| a.arm == "market-dc")
        .expect("market-dc kar");
    assert_eq!(dc.bets, 3, "dc három kimenetele");
    assert!((dc.payout - 2.70).abs() < 1e-9, "payout={}", dc.payout);
    assert!((dc.roi + 0.10).abs() < 1e-9, "roi={}", dc.roi);

    let dnb = report
        .arms
        .iter()
        .find(|a| a.arm == "market-dnb")
        .expect("market-dnb kar");
    assert_eq!(dnb.bets, 2, "dnb két kimenetele");
    assert!((dnb.payout - 1.80).abs() < 1e-9, "payout={}", dnb.payout);
    assert!((dnb.roi + 0.10).abs() < 1e-9, "roi={}", dnb.roi);

    // Az odd_even piac egyelőre nincs a laborban (nincs ára).
    assert!(
        report.arms.iter().all(|a| a.arm != "market-odd-even"),
        "az odd_even kar egyelőre kimarad"
    );

    drop(guard);
}

#[tokio::test]
async fn lab_backtest_scores_arms_from_predictions_and_pre_kickoff_odds() {
    let pool = test_pool().await;
    let guard = Cleanup {
        url: test_database_url(),
    };
    let (match_id, _source_id) = seed_min_match(&pool).await;
    // 2:1 → a hazai 1x2 nyer.
    sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,2,1)")
        .bind(match_id)
        .execute(&pool)
        .await
        .expect("eredmény");
    seed_predictions(&pool, match_id, "2026-11-14T12:00:00Z").await;
    seed_1x2_odds(&pool, match_id, "2026-11-14T10:00:00Z").await;

    let day = NaiveDate::from_ymd_opt(2026, 11, 14).unwrap();
    let report = lab_repository::run_backtest(&pool, day, day, Some("lab-test"), &["1x2"])
        .await
        .expect("backtest");

    assert_eq!(report.model_version, "lab-test");
    assert_eq!(report.samples, 3, "három 1x2 kimenetel");
    assert_eq!(report.matches, 1);

    let all_flat = report
        .arms
        .iter()
        .find(|a| a.arm == "all-flat")
        .expect("all-flat kar");
    assert_eq!(all_flat.bets, 3);
    assert_eq!(all_flat.matches, 1);
    assert_eq!(all_flat.excluded, 0);
    assert!(
        (all_flat.payout - 2.0).abs() < 1e-9,
        "payout={}",
        all_flat.payout
    );
    assert!((all_flat.staked - 3.0).abs() < 1e-9);
    assert!(
        (all_flat.roi + 1.0 / 3.0).abs() < 1e-9,
        "roi={}",
        all_flat.roi
    );
    assert!((all_flat.hit_rate - 1.0 / 3.0).abs() < 1e-9);

    // Magas odds (3.50+, 4.00) mindkettő veszít → ROI -100%.
    let high = report
        .arms
        .iter()
        .find(|a| a.arm == "high-odds>=3.5")
        .expect("high-odds kar");
    assert_eq!(high.bets, 2, "draw 3.50 és away 4.00");
    assert!((high.roi + 1.0).abs() < 1e-9, "roi={}", high.roi);

    // Döntetlen vadászat: egy láb, veszít → ROI -100%.
    let draw = report
        .arms
        .iter()
        .find(|a| a.arm == "draw-hunt")
        .expect("draw-hunt kar");
    assert_eq!(draw.bets, 1);
    assert!((draw.roi + 1.0).abs() < 1e-9);

    // 2026-12-24: a régi verzió későbbi sorai nem nyomhatják el az újat.
    // A `lab-old` korábban jelent meg (11-13), de van 12-24-i as_of-ú sora is.
    for (market, outcome, probability, as_of) in [
        ("1x2", "home", 0.60, "2026-11-13T12:00:00Z"),
        ("1x2", "draw", 0.25, "2026-11-13T12:00:00Z"),
        ("1x2", "away", 0.15, "2026-11-13T12:00:00Z"),
        // 12-24: a régi verzió új sora, másik piacon (nincs kulcsütközés).
        ("btts", "yes", 0.55, "2026-12-24T08:00:00Z"),
    ] {
        sqlx::query(
            "INSERT INTO analytics.prediction
             (id, match_id, model_version, market, outcome, line, probability,
              fair_odds, edge, quality, inputs_hash, as_of)
             VALUES ($1,$2,'lab-old',$3,$4,0,$5,2.0,0,'ok','h',$6)",
        )
        .bind(Uuid::now_v7())
        .bind(match_id)
        .bind(market)
        .bind(outcome)
        .bind(probability)
        .bind(
            chrono::DateTime::parse_from_rfc3339(as_of)
                .expect("as_of")
                .with_timezone(&chrono::Utc),
        )
        .execute(&pool)
        .await
        .expect("régi verzió predikció");
    }

    // A legfrissebb verzió a legutóbb megjelent (`min(as_of)`), marad a
    // 'lab-test' (11-14), nem a 'lab-old' (11-13, de 12-24-i sora van).
    let latest = lab_repository::latest_model_version(&pool)
        .await
        .expect("latest");
    assert_eq!(latest.as_deref(), Some("lab-test"));

    drop(guard);
}

#[tokio::test]
async fn daily_lab_run_stores_arms_in_kitti_lab_and_leaves_core_portfolio_alone() {
    let pool = test_pool().await;
    let guard = Cleanup {
        url: test_database_url(),
    };
    let (match_id, _source_id) = seed_min_match(&pool).await;
    sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,2,1)")
        .bind(match_id)
        .execute(&pool)
        .await
        .expect("eredmény");
    seed_predictions(&pool, match_id, "2026-11-14T12:00:00Z").await;
    seed_1x2_odds(&pool, match_id, "2026-11-14T10:00:00Z").await;

    let day = NaiveDate::from_ymd_opt(2026, 11, 14).unwrap();
    let scoped = football_kittybot::lab_store::run_daily_scopes(
        &pool,
        day,
        day,
        day,
        Some("lab-test"),
        &["1x2"],
    )
    .await
    .expect("napi labor");
    let all_run = scoped.iter().find(|r| r.scope == "all").expect("all futás");
    let run_id = all_run.run_id;
    let report = &all_run.report;

    // A tárolt futás és a karok száma a backtest alap készlete (lapos tét).
    let stored: (String, i32, i32, f64) = sqlx::query_as(
        "SELECT model_version, samples, matches, stake_unit::float8
           FROM kitti_lab.run WHERE id = $1 AND run_date = $2",
    )
    .bind(run_id)
    .bind(day)
    .fetch_one(&pool)
    .await
    .expect("tárolt futás");
    assert_eq!(stored.0, "lab-test");
    assert_eq!(stored.1, 3);
    assert_eq!(stored.2, 1);
    assert!((stored.3 - 1.0).abs() < 1e-12, "lapos tét: 1 egység");

    let arm_count: i64 =
        sqlx::query_scalar("SELECT count(*) FROM kitti_lab.arm_result WHERE run_id = $1")
            .bind(run_id)
            .fetch_one(&pool)
            .await
            .expect("karok száma");
    assert_eq!(arm_count as usize, report.arms.len());
    assert_eq!(
        report.arms.len(),
        football_kittybot::lab::default_arms().len()
    );

    // all-flat: 3 láb, 3.0 egység tét (lapos tét, nem Kelly).
    let (bets, staked): (i32, f64) = sqlx::query_as(
        "SELECT bets, staked FROM kitti_lab.arm_result
          WHERE run_id = $1 AND arm = 'all-flat'",
    )
    .bind(run_id)
    .fetch_one(&pool)
    .await
    .expect("all-flat sor");
    assert_eq!(bets, 3);
    assert!((staked - 3.0).abs() < 1e-9, "staked={staked}");

    // Egy lábas kar CI-je NULL (nem hamis nulla).
    let ci: (Option<f64>, Option<f64>) = sqlx::query_as(
        "SELECT roi_ci_low, roi_ci_high FROM kitti_lab.arm_result
          WHERE run_id = $1 AND arm = 'draw-hunt'",
    )
    .bind(run_id)
    .fetch_one(&pool)
    .await
    .expect("draw-hunt sor");
    assert!(ci.0.is_none() && ci.1.is_none(), "1 láb alatt nincs CI");

    // A core Kitti Bot portfóliója érintetlen.
    let core_rows: i64 = sqlx::query_scalar(
        "SELECT (SELECT count(*) FROM kitti_bot.pick_day)
              + (SELECT count(*) FROM kitti_bot.pick_slip)
              + (SELECT count(*) FROM kitti_bot.pick_leg)
              + (SELECT count(*) FROM kitti_bot.settlement_leg)
              + (SELECT count(*) FROM kitti_bot.ledger)
              + (SELECT count(*) FROM kitti_bot.lesson)",
    )
    .fetch_one(&pool)
    .await
    .expect("core portfólió");
    assert_eq!(core_rows, 0, "a labor nem ír a core portfólióba");

    // Ugyanaz a nap újra: a korábbi futás felülíródik, nem duplikálódik
    // (naponta verzióra és scope-ra egy sor: all + market:1x2).
    let again = football_kittybot::lab_store::run_daily_scopes(
        &pool,
        day,
        day,
        day,
        Some("lab-test"),
        &["1x2"],
    )
    .await
    .expect("ismételt napi labor");
    let again_all = again.iter().find(|r| r.scope == "all").expect("all futás");
    let again_id = again_all.run_id;
    assert_ne!(again_id, run_id);
    let runs: i64 = sqlx::query_scalar("SELECT count(*) FROM kitti_lab.run WHERE run_date = $1")
        .bind(day)
        .fetch_one(&pool)
        .await
        .expect("futások száma");
    assert_eq!(runs, 2, "napi kulcs: all + market:1x2, felülírva");
    let arm_count: i64 =
        sqlx::query_scalar("SELECT count(*) FROM kitti_lab.arm_result WHERE run_id = $1")
            .bind(again_id)
            .fetch_one(&pool)
            .await
            .expect("új karok száma");
    assert_eq!(arm_count as usize, report.arms.len());

    drop(guard);
}

#[tokio::test]
async fn scoped_runs_cover_all_and_each_market_and_versions_are_listed() {
    let pool = test_pool().await;
    let guard = Cleanup {
        url: test_database_url(),
    };
    let (match_id, _source_id) = seed_min_match(&pool).await;
    sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,2,1)")
        .bind(match_id)
        .execute(&pool)
        .await
        .expect("eredmény");
    seed_predictions(&pool, match_id, "2026-11-14T12:00:00Z").await;
    seed_1x2_odds(&pool, match_id, "2026-11-14T10:00:00Z").await;
    seed_dc_dnb_predictions(&pool, match_id, "2026-11-14T12:00:00Z").await;
    seed_dc_dnb_odds(&pool, match_id, "2026-11-14T10:00:00Z").await;
    // Egy hangoló (`-bt-`) változat: a labor verziólistája kihagyja.
    sqlx::query(
        "INSERT INTO analytics.prediction
         (id, match_id, model_version, market, outcome, line, probability,
          fair_odds, edge, quality, inputs_hash, as_of)
         VALUES ($1,$2,'lab-bt-2026-12-01','1x2','home',0,0.5,2.0,0,'ok','h',$3)",
    )
    .bind(Uuid::now_v7())
    .bind(match_id)
    .bind(
        chrono::DateTime::parse_from_rfc3339("2026-11-14T12:00:00Z")
            .expect("as_of")
            .with_timezone(&chrono::Utc),
    )
    .execute(&pool)
    .await
    .expect("bt predikció");

    let window_day = NaiveDate::from_ymd_opt(2026, 11, 14).unwrap();
    let versions = football_kittybot::lab_repository::production_model_versions_in_window(
        &pool, window_day, window_day,
    )
    .await
    .expect("verziók");
    assert_eq!(
        versions,
        vec!["lab-test".to_string(), "lab-test-new".to_string()]
    );
    assert!(
        versions.iter().all(|v| !v.contains("-bt-")),
        "a hangoló változat kimarad"
    );

    // A nap (`run_date`) a mai nap, hogy a `recent_runs` időablaka ne függjön
    // attól, mikor fut a teszt; az ablak (`from`–`to`) a seedelt meccs napja.
    let run_date = chrono::Utc::now().date_naive();
    // Egy napi futás a v2 verzióra: 1 all + 2 piac-szűrt futás.
    let reports = football_kittybot::lab_store::run_daily_scopes(
        &pool,
        run_date,
        window_day,
        window_day,
        Some("lab-test-new"),
        &["dc", "dnb"],
    )
    .await
    .expect("scoped futás");
    let scopes: Vec<&str> = reports.iter().map(|r| r.scope.as_str()).collect();
    assert_eq!(scopes, vec!["all", "market:dc", "market:dnb"]);

    // A piac-szűrt futás csak az adott piac mintáját tartalmazza.
    let arms_len = football_kittybot::lab::default_arms().len() as i64;
    let runs: Vec<(String, i32, i32, i64)> = sqlx::query_as(
        "SELECT r.scope, r.samples, r.matches,
                (SELECT count(*) FROM kitti_lab.arm_result a WHERE a.run_id = r.id)
           FROM kitti_lab.run r WHERE r.run_date = $1 ORDER BY r.scope",
    )
    .bind(run_date)
    .fetch_all(&pool)
    .await
    .expect("futások");
    assert_eq!(runs.len(), 3);
    let dc = runs.iter().find(|r| r.0 == "market:dc").expect("dc futás");
    assert_eq!(dc.1, 3, "csak a 3 dc kimenetel");
    assert_eq!(dc.2, 1);
    assert!(
        dc.3 < arms_len,
        "piac-szűrten csak a nem üres karok tárolódnak (dc={}, mind={arms_len})",
        dc.3
    );
    let dc_arms: Vec<String> = sqlx::query_scalar(
        "SELECT a.arm FROM kitti_lab.arm_result a
           JOIN kitti_lab.run r ON r.id = a.run_id
          WHERE r.run_date = $1 AND r.scope = 'market:dc' ORDER BY a.arm",
    )
    .bind(run_date)
    .fetch_all(&pool)
    .await
    .expect("dc karok");
    assert!(dc_arms.iter().any(|a| a == "all-flat"));
    assert!(
        !dc_arms.iter().any(|a| a == "high-odds>=5.0"),
        "a 0 lábú kar piac-szűrten nem tárolódik"
    );
    let all = runs.iter().find(|r| r.0 == "all").expect("all futás");
    assert_eq!(all.1, 5, "3 dc + 2 dnb");
    assert_eq!(all.3, arms_len, "az all futás mind a 19 kart tárolja");

    // A riport olvasó: recent_runs, latest_all_runs, run_arms.
    // 3 nap: a futás a mai napra készült, így a teszt dátum-független.
    let recent = football_kittybot::lab_store::recent_runs(&pool, 3, run_date)
        .await
        .expect("recent");
    assert_eq!(recent.len(), 3);
    let latest = football_kittybot::lab_store::latest_all_runs(&pool)
        .await
        .expect("latest");
    assert_eq!(latest.len(), 1);
    assert_eq!(latest[0].model_version, "lab-test-new");
    let arms = football_kittybot::lab_store::run_arms(&pool, latest[0].id)
        .await
        .expect("arms");
    assert_eq!(arms.len() as i64, arms_len);
    assert!(arms.iter().any(|a| a.arm == "high-odds-3.5-5.0"));
    // Több futás karjai egy lekérdezéssel.
    let ids: Vec<Uuid> = recent.iter().map(|r| r.id).collect();
    let many = football_kittybot::lab_store::run_arms_many(&pool, &ids)
        .await
        .expect("many arms");
    assert!(many.len() >= arms_len as usize);
    assert!(
        many.iter()
            .any(|(id, a)| *id == latest[0].id && a.arm == "all-flat")
    );

    drop(guard);
}
