//! A `settle_day` piaconkénti, 30 napos tanulság-összesítésének integrációs
//! tesztje (2026-12-21, K1).
//!
//! Ellenőrzi a mért számokat (láb, találat, arány), a fedezeti pont
//! döntését, az ablakon kívüli láb kihagyását és azt, hogy a nap
//! `scope='döntés'` tanulság-sora érintetlen marad.

use chrono::NaiveDate;
use football_kittybot::repository;
use football_storage::test_support::test_pool;
use sqlx::{Connection, PgPool};
use uuid::Uuid;

const KITTI_TABLES: &str = "kitti_bot.pick_day, kitti_bot.pick_slip, \
     kitti_bot.pick_leg, kitti_bot.settlement_leg, kitti_bot.ledger, \
     kitti_bot.lesson";

/// A teszt saját seed-lánca (ország → verseny → szezon → csapatok → meccs).
/// A `test_pool` ezeket a futás elején törli, a futás végén nekünk kell,
/// különben a teszt-DB nem marad üres (a `check-foundation.sh` ezt kéri).
const SEED_TABLES: &str = "core.match, core.team, core.entity, core.competition, \
     core.season, core.country";

/// A teszt végén (panic esetén is) kiüríti a Kitti Bot táblákat, hogy a
/// teszt-DB a futás után üres maradjon — a `test_pool` ezeket nem törli.
struct KittiCleanup {
    url: String,
}

impl Drop for KittiCleanup {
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
                let _ = sqlx::raw_sql(&format!(
                    "TRUNCATE {KITTI_TABLES} CASCADE; TRUNCATE {SEED_TABLES} CASCADE"
                ))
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

async fn truncate_kitti(pool: &PgPool) {
    sqlx::raw_sql(&format!("TRUNCATE {KITTI_TABLES} CASCADE"))
        .execute(pool)
        .await
        .expect("kitti_bot törlése");
}

/// Lefutott meccs végeredménnyel. Saját seed: a közös `seed_min_match`
/// fix országkódot használ, több meccsnél ütközne.
async fn seed_finished_match(
    pool: &PgPool,
    tag: &str,
    kickoff: &str,
    home_ft: i16,
    away_ft: i16,
) -> Uuid {
    let country_id = Uuid::now_v7();
    let competition_entity_id = Uuid::now_v7();
    let competition_id = Uuid::now_v7();
    let season_id = Uuid::now_v7();
    let match_id = Uuid::now_v7();
    let mut team_ids = Vec::new();
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,$2,$2)")
        .bind(country_id)
        .bind(format!("T{tag}"))
        .execute(pool)
        .await
        .expect("country");
    sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition',$2)")
        .bind(competition_entity_id)
        .bind(format!("Test liga {tag}"))
        .execute(pool)
        .await
        .expect("competition entity");
    sqlx::query(
        "INSERT INTO core.competition (id, entity_id, country_id, name)
         VALUES ($1,$2,$3,$4)",
    )
    .bind(competition_id)
    .bind(competition_entity_id)
    .bind(country_id)
    .bind(format!("Test liga {tag}"))
    .execute(pool)
    .await
    .expect("competition");
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'2026/27')")
        .bind(season_id)
        .bind(competition_id)
        .execute(pool)
        .await
        .expect("season");
    for side in ["Hazai", "Vendég"] {
        let entity_id = Uuid::now_v7();
        let team_id = Uuid::now_v7();
        let name = format!("{side} {tag}");
        sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'team',$2)")
            .bind(entity_id)
            .bind(&name)
            .execute(pool)
            .await
            .expect("team entity");
        sqlx::query(
            "INSERT INTO core.team
             (id, entity_id, country_id, name, gender, age_group, branch)
             VALUES ($1,$2,$3,$4,'male','senior','senior')",
        )
        .bind(team_id)
        .bind(entity_id)
        .bind(country_id)
        .bind(&name)
        .execute(pool)
        .await
        .expect("team");
        team_ids.push(team_id);
    }
    sqlx::query(
        "INSERT INTO core.match
         (id, competition_id, season_id, home_team_id, away_team_id, kickoff_at,
          competition_timezone, status)
         VALUES ($1,$2,$3,$4,$5,$6::timestamptz,'Europe/Budapest','finished')",
    )
    .bind(match_id)
    .bind(competition_id)
    .bind(season_id)
    .bind(team_ids[0])
    .bind(team_ids[1])
    .bind(kickoff)
    .execute(pool)
    .await
    .expect("match");
    sqlx::query(
        "INSERT INTO core.match_result (match_id, home_ft, away_ft, decided_by)
         VALUES ($1,$2,$3,'ft')",
    )
    .bind(match_id)
    .bind(home_ft)
    .bind(away_ft)
    .execute(pool)
    .await
    .expect("eredmény");
    match_id
}

#[allow(clippy::too_many_arguments)]
async fn insert_slip(
    pool: &PgPool,
    day: NaiveDate,
    match_id: Uuid,
    market: &str,
    outcome: &str,
    line: f64,
    odds: f64,
    edge: f64,
    status: &str,
) -> Uuid {
    let slip_id = Uuid::now_v7();
    let leg_id = Uuid::now_v7();
    sqlx::query(
        r#"INSERT INTO kitti_bot.pick_day (date, status, portfolio_before, notes)
           VALUES ($1,'ready',5000.00,'test')
           ON CONFLICT (date) DO NOTHING"#,
    )
    .bind(day)
    .execute(pool)
    .await
    .expect("pick_day");
    sqlx::query(
        r#"INSERT INTO kitti_bot.pick_slip
             (id, day_date, combined_odds, combined_probability, kelly_raw,
              kelly_fraction, stake, rule_version, status)
           VALUES ($1,$2,$3,0.5,0.1,0.02,200.00,'test-rule',$4)"#,
    )
    .bind(slip_id)
    .bind(day)
    .bind(odds)
    .bind(status)
    .execute(pool)
    .await
    .expect("pick_slip");
    sqlx::query(
        r#"INSERT INTO kitti_bot.pick_leg
             (id, slip_id, match_id, home, away, market, outcome, line, odds,
              model_probability, edge, source_url, observed_at, reason)
           VALUES ($1,$2,$3,'Hazai','Vendég',$4,$5,$6,$7,0.55,$8,
                   'source://test/1', now() - interval '1 day', 'test')"#,
    )
    .bind(leg_id)
    .bind(slip_id)
    .bind(match_id)
    .bind(market)
    .bind(outcome)
    .bind(line)
    .bind(odds)
    .bind(edge)
    .execute(pool)
    .await
    .expect("pick_leg");
    leg_id
}

#[tokio::test]
async fn settle_day_writes_per_market_lessons_and_keeps_decision_row() {
    let pool = test_pool().await;
    truncate_kitti(&pool).await;
    let guard = KittiCleanup {
        url: test_database_url(),
    };

    let day = NaiveDate::from_ymd_opt(2026, 12, 21).unwrap();
    let old_day = day - chrono::Duration::days(10);
    let out_of_window = day - chrono::Duration::days(40);

    // Mai nap: 2-1 lett, a hazai 1X2 talál, a 2,5 gól alatt nem.
    let match_a = seed_finished_match(&pool, "a", "2026-12-21T18:00:00Z", 2, 1).await;
    insert_slip(&pool, day, match_a, "1x2", "home", 0.0, 2.0, 0.10, "open").await;
    insert_slip(&pool, day, match_a, "ou", "under", 2.5, 2.0, 0.05, "open").await;

    // 30 napon belüli, már lezárt 1X2 láb: talált, szintén 2.00 odds.
    let match_b = seed_finished_match(&pool, "b", "2026-12-11T18:00:00Z", 0, 2).await;
    let old_leg = insert_slip(
        &pool, old_day, match_b, "1x2", "away", 0.0, 2.0, 0.05, "settled",
    )
    .await;
    sqlx::query(
        r#"INSERT INTO kitti_bot.settlement_leg (leg_id, correct, result_kind, explanation)
           VALUES ($1,true,'graded','1x2/away line=0 0-2 (90''): talált')"#,
    )
    .bind(old_leg)
    .execute(&pool)
    .await
    .expect("historical settlement");
    // Ugyanehhez a naphoz ledger-sor, hogy a nyitó egyenleg ismert legyen.
    sqlx::query(
        r#"INSERT INTO kitti_bot.ledger
             (id, date, opening, stake_total, payout_total, closing, drawdown, rule_version)
           VALUES ($1,$2,5000.00,200.00,400.00,5200.00,0.00000,'test-rule')"#,
    )
    .bind(Uuid::now_v7())
    .bind(old_day)
    .execute(&pool)
    .await
    .expect("ledger");

    // 30 napon KÍVÜLI láb: nem számíthat bele az összesítésbe.
    let match_c = seed_finished_match(&pool, "c", "2026-11-11T18:00:00Z", 3, 0).await;
    let far_leg = insert_slip(
        &pool,
        out_of_window,
        match_c,
        "1x2",
        "home",
        0.0,
        2.0,
        0.30,
        "settled",
    )
    .await;
    sqlx::query(
        r#"INSERT INTO kitti_bot.settlement_leg (leg_id, correct, result_kind, explanation)
           VALUES ($1,false,'graded','1x2/home line=0 3-0 (90''): nem talált')"#,
    )
    .bind(far_leg)
    .execute(&pool)
    .await
    .expect("out of window settlement");

    // A nap döntés-sora: a lezárás nem törölheti.
    sqlx::query(
        r#"INSERT INTO kitti_bot.lesson (id, date, scope, finding, evidence_url, next_action)
           VALUES ($1,$2,'döntés','fogadás: 2 szelvény','/v1/kittibot/day/2026-12-21','teszt')"#,
    )
    .bind(Uuid::now_v7())
    .bind(day)
    .execute(&pool)
    .await
    .expect("decision lesson");

    let settled = repository::settle_day(&pool, day)
        .await
        .expect("settle_day");
    assert_eq!(settled, 2, "két nyitott szelvény zárult le");

    // 1X2: 2 láb (mai hazai + 10 nappal korábbi vendég), mindkettő talált.
    let (scope, finding, next_action): (String, String, String) = sqlx::query_as(
        "SELECT scope, finding, next_action FROM kitti_bot.lesson
          WHERE date=$1 AND scope='1x2'",
    )
    .bind(day)
    .fetch_one(&pool)
    .await
    .expect("1x2 tanulság");
    assert_eq!(scope, "1x2");
    assert!(finding.contains("2 láb"), "finding={finding}");
    assert!(finding.contains("2 talált"), "finding={finding}");
    assert!(finding.contains("100%"), "finding={finding}");
    // Fedezeti pont 2.00 átlag-oddsnál 50%, a 100% felette van.
    assert!(
        next_action.contains("fedezeti pont felett"),
        "next_action={next_action}"
    );
    assert!(next_action.contains("50%"), "next_action={next_action}");

    // OU: 1 láb, 0 talált → a fedezeti pont alatt.
    let (finding, next_action): (String, String) = sqlx::query_as(
        "SELECT finding, next_action FROM kitti_bot.lesson
          WHERE date=$1 AND scope='ou'",
    )
    .bind(day)
    .fetch_one(&pool)
    .await
    .expect("ou tanulság");
    assert!(finding.contains("1 láb"), "finding={finding}");
    assert!(finding.contains("0 talált"), "finding={finding}");
    assert!(next_action.contains("alatt"), "next_action={next_action}");

    // A 30 napon kívüli láb nem került bele (különben az 1x2-nél 3 láb lenne
    // és a találati arány 67%).
    let windows: Vec<(String, String)> = sqlx::query_as(
        "SELECT scope, finding FROM kitti_bot.lesson WHERE date=$1 AND scope<>'döntés'",
    )
    .bind(day)
    .fetch_all(&pool)
    .await
    .expect("tanulságok");
    assert_eq!(windows.len(), 2, "piaconként egy sor: {windows:?}");
    assert!(
        !windows.iter().any(|(_, f)| f.contains("3 láb")),
        "{windows:?}"
    );

    // A döntés-sor megmaradt, változatlan tartalommal.
    let decision: (String, String) = sqlx::query_as(
        "SELECT finding, next_action FROM kitti_bot.lesson WHERE date=$1 AND scope='döntés'",
    )
    .bind(day)
    .fetch_one(&pool)
    .await
    .expect("döntés-sor");
    assert_eq!(decision.0, "fogadás: 2 szelvény");
    assert_eq!(decision.1, "teszt");

    // A ledger a tényleges téttel és kifizetéssel zár.
    let (opening, stake, payout, closing): (f64, f64, f64, f64) = sqlx::query_as(
        "SELECT opening::double precision, stake_total::double precision,
                payout_total::double precision, closing::double precision
           FROM kitti_bot.ledger WHERE date=$1",
    )
    .bind(day)
    .fetch_one(&pool)
    .await
    .expect("ledger sor");
    assert!((opening - 5200.0).abs() < 1e-6, "opening={opening}");
    assert!((stake - 400.0).abs() < 1e-6, "stake={stake}");
    assert!((payout - 400.0).abs() < 1e-6, "payout={payout}");
    assert!((closing - 5200.0).abs() < 1e-6, "closing={closing}");

    drop(guard);
}
