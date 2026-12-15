//! S273 — a napi feed szabályának integrációs tesztje.
//!
//! A `fetch_day` a következő szűrőkön engedi át a sort (lásd
//! `docs/operations/2026-12-08-napi-feed-szabaly.md`):
//!   1. a meccs a kért **helyi** napra esik (`kickoff_at AT TIME ZONE tz`) —
//!      Europe/Budapest, tehát a nap 23:00 UTC-kor vált;
//!   2. `status <> 'canceled'`;
//!   3. van `ops.publish_gate` sora **arra a helyi napra**;
//!   4. a gate állapota `verified_publish` vagy `provisional_publish`
//!      (`include_all=false` esetén);
//!   5. nincs `ops.editorial_hold`;
//!   6. `date_only` helyőrző nem jelenik meg, ha ugyanarra a csapatpárra van
//!      lejátszott (finished, exact) sor ±36 órán belül;
//!   7. helyettesítő csapatnév (TBD, 4th ranked, winner of …) nem valós meccs.
//!
//! A teszt a DB-ből számol (független SQL) és egyezik a feed számával.

use chrono::{TimeZone, Utc};
use football_storage::repositories::day::{DayFilter, fetch_day};
use football_storage::test_support::test_pool;
use sqlx::PgPool;
use uuid::Uuid;

struct Seed {
    competition_id: Uuid,
    season_id: Uuid,
    home_id: Uuid,
    away_id: Uuid,
    home2_id: Uuid,
    away2_id: Uuid,
    tbd_home_id: Uuid,
}

async fn seed(pool: &PgPool) -> Seed {
    let country = Uuid::now_v7();
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,'HU','Hungary')")
        .bind(country)
        .execute(pool)
        .await
        .expect("ország");

    let comp_entity = Uuid::now_v7();
    let competition_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition','NB I')",
    )
    .bind(comp_entity)
    .execute(pool)
    .await
    .expect("verseny-entitás");
    sqlx::query(
        "INSERT INTO core.competition (id, entity_id, country_id, name) VALUES ($1,$2,$3,'NB I')",
    )
    .bind(competition_id)
    .bind(comp_entity)
    .bind(country)
    .execute(pool)
    .await
    .expect("verseny");

    let season_id = Uuid::now_v7();
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'2026/27')")
        .bind(season_id)
        .bind(competition_id)
        .execute(pool)
        .await
        .expect("szezon");

    let mut teams = Vec::new();
    for name in ["Ferencváros", "Újpest", "Vasas", "Honvéd", "TBD"] {
        let entity = Uuid::now_v7();
        let id = Uuid::now_v7();
        sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'team',$2)")
            .bind(entity)
            .bind(name)
            .execute(pool)
            .await
            .expect("csapat-entitás");
        sqlx::query(
            "INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch)
             VALUES ($1,$2,$3,$4,'male','senior','senior')",
        )
        .bind(id)
        .bind(entity)
        .bind(country)
        .bind(name)
        .execute(pool)
        .await
        .expect("csapat");
        teams.push(id);
    }

    Seed {
        competition_id,
        season_id,
        home_id: teams[0],
        away_id: teams[1],
        home2_id: teams[2],
        away2_id: teams[3],
        tbd_home_id: teams[4],
    }
}

#[allow(clippy::too_many_arguments)]
async fn insert_match(
    pool: &PgPool,
    seed: &Seed,
    kickoff: chrono::DateTime<Utc>,
    precision: &str,
    status: &str,
    home: Uuid,
    away: Uuid,
) -> Uuid {
    let id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
           (id, competition_id, season_id, home_team_id, away_team_id, kickoff_at,
            kickoff_precision, status, competition_timezone)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,'Europe/Budapest')",
    )
    .bind(id)
    .bind(seed.competition_id)
    .bind(seed.season_id)
    .bind(home)
    .bind(away)
    .bind(kickoff)
    .bind(precision)
    .bind(status)
    .execute(pool)
    .await
    .expect("meccs");
    id
}

async fn insert_gate(pool: &PgPool, match_id: Uuid, kickoff: chrono::DateTime<Utc>, state: &str) {
    sqlx::query(
        "INSERT INTO ops.publish_gate
           (id, match_id, publish_date, state, rule_set_version, blockers, evaluated_at)
         VALUES ($1,$2,($3 AT TIME ZONE 'Europe/Budapest')::date,$4,'verification-1.3','[]',now())",
    )
    .bind(Uuid::now_v7())
    .bind(match_id)
    .bind(kickoff)
    .bind(state)
    .execute(pool)
    .await
    .expect("gate");
}

fn bp(y: i32, m: u32, d: u32, h: u32, min: u32) -> chrono::DateTime<Utc> {
    Utc.with_ymd_and_hms(y, m, d, h, min, 0)
        .single()
        .expect("érvényes időpont")
}

#[tokio::test]
async fn day_feed_matches_documented_rules() {
    let pool = test_pool().await;
    let seed = seed(&pool).await;
    let day = chrono::NaiveDate::from_ymd_opt(2026, 12, 8).expect("dátum");

    // 1. normál, publikált meccs → bent
    let normal = insert_match(
        &pool,
        &seed,
        bp(2026, 12, 8, 18, 0),
        "exact",
        "scheduled",
        seed.home_id,
        seed.away_id,
    )
    .await;
    insert_gate(&pool, normal, bp(2026, 12, 8, 18, 0), "verified_publish").await;

    // 2. canceled → kizárva (S216)
    let canceled = insert_match(
        &pool,
        &seed,
        bp(2026, 12, 8, 19, 0),
        "exact",
        "canceled",
        seed.home_id,
        seed.away_id,
    )
    .await;
    insert_gate(&pool, canceled, bp(2026, 12, 8, 19, 0), "verified_publish").await;

    // 3. editorial_hold → kizárva
    let held = insert_match(
        &pool,
        &seed,
        bp(2026, 12, 8, 20, 0),
        "exact",
        "scheduled",
        seed.home_id,
        seed.away_id,
    )
    .await;
    insert_gate(&pool, held, bp(2026, 12, 8, 20, 0), "verified_publish").await;
    sqlx::query("INSERT INTO ops.editorial_hold (match_id, reason) VALUES ($1,'teszt')")
        .bind(held)
        .execute(&pool)
        .await
        .expect("hold");

    // 4. withheld gate → kizárva (include_all=false)
    let withheld = insert_match(
        &pool,
        &seed,
        bp(2026, 12, 8, 20, 30),
        "exact",
        "scheduled",
        seed.home_id,
        seed.away_id,
    )
    .await;
    insert_gate(&pool, withheld, bp(2026, 12, 8, 20, 30), "withheld").await;

    // 5. nincs gate sora → kizárva
    insert_match(
        &pool,
        &seed,
        bp(2026, 12, 8, 21, 0),
        "exact",
        "scheduled",
        seed.home_id,
        seed.away_id,
    )
    .await;

    // 6. dátum-helyőrző + lejátszott pontos testvér → a helyőrző kimarad
    let played = insert_match(
        &pool,
        &seed,
        bp(2026, 12, 7, 12, 0),
        "exact",
        "finished",
        seed.home_id,
        seed.away_id,
    )
    .await;
    sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,2,1)")
        .bind(played)
        .execute(&pool)
        .await
        .expect("eredmény");
    let placeholder = insert_match(
        &pool,
        &seed,
        bp(2026, 12, 8, 0, 0),
        "date_only",
        "scheduled",
        seed.home_id,
        seed.away_id,
    )
    .await;
    insert_gate(
        &pool,
        placeholder,
        bp(2026, 12, 8, 0, 0),
        "verified_publish",
    )
    .await;

    // 7. időzóna-határ: 12-07 23:30 UTC = 12-08 00:30 Budapest → bent
    let boundary_in = insert_match(
        &pool,
        &seed,
        bp(2026, 12, 7, 23, 30),
        "exact",
        "scheduled",
        seed.home2_id,
        seed.away2_id,
    )
    .await;
    insert_gate(
        &pool,
        boundary_in,
        bp(2026, 12, 7, 23, 30),
        "provisional_publish",
    )
    .await;

    // 8. 12-08 23:30 UTC = 12-09 00:30 Budapest → nem a 12-08-i feedben
    let boundary_out = insert_match(
        &pool,
        &seed,
        bp(2026, 12, 8, 23, 30),
        "exact",
        "scheduled",
        seed.home2_id,
        seed.away2_id,
    )
    .await;
    insert_gate(
        &pool,
        boundary_out,
        bp(2026, 12, 8, 23, 30),
        "verified_publish",
    )
    .await;

    // 9. helyettesítő csapatnév → kizárva
    let tbd = insert_match(
        &pool,
        &seed,
        bp(2026, 12, 8, 17, 0),
        "exact",
        "scheduled",
        seed.tbd_home_id,
        seed.away_id,
    )
    .await;
    insert_gate(&pool, tbd, bp(2026, 12, 8, 17, 0), "verified_publish").await;

    let filter = DayFilter {
        date: day,
        timezone: "Europe/Budapest".into(),
        include_all: false,
        competition_id: None,
        window_days: 0,
        team_id: None,
    };
    let rows = fetch_day(&pool, &filter).await.expect("napi lista");
    let ids: Vec<Uuid> = rows.iter().map(|r| r.match_id).collect();

    assert_eq!(
        ids.len(),
        2,
        "csak a normál és a határon belüli meccs marad: {ids:?}"
    );
    assert!(ids.contains(&normal), "a normál meccs bent van");
    assert!(
        ids.contains(&boundary_in),
        "a 12-08 00:30 BP meccs bent van"
    );
    assert!(!ids.contains(&canceled), "a canceled kimarad");
    assert!(!ids.contains(&held), "az editorial_hold kimarad");
    assert!(!ids.contains(&withheld), "a withheld gate kimarad");
    assert!(!ids.contains(&placeholder), "a date_only helyőrző kimarad");
    assert!(
        !ids.contains(&boundary_out),
        "a 12-09 00:30 BP meccs kimarad"
    );
    assert!(!ids.contains(&tbd), "a TBD csapatnév kimarad");

    // Független számolás a DB-ből, ugyanazokkal a szabályokkal.
    let counted: i64 = sqlx::query_scalar(
        "SELECT count(*)
           FROM core.match m
           JOIN core.team h ON h.id = m.home_team_id
           JOIN core.team a ON a.id = m.away_team_id
           JOIN ops.publish_gate g ON g.match_id = m.id
             AND g.publish_date = (m.kickoff_at AT TIME ZONE $2)::date
          WHERE m.status <> 'canceled'
            AND (m.kickoff_at AT TIME ZONE $2)::date = $1
            AND g.state IN ('verified_publish','provisional_publish')
            AND NOT EXISTS (SELECT 1 FROM ops.editorial_hold eh WHERE eh.match_id = m.id)
            AND NOT (m.kickoff_precision = 'date_only'
                     AND NOT EXISTS (SELECT 1 FROM core.match_result pr WHERE pr.match_id = m.id)
                     AND EXISTS (SELECT 1 FROM core.match pm
                                  WHERE pm.competition_id = m.competition_id
                                    AND pm.kickoff_precision = 'exact'
                                    AND pm.status = 'finished'
                                    AND least(pm.home_team_id, pm.away_team_id) = least(m.home_team_id, m.away_team_id)
                                    AND greatest(pm.home_team_id, pm.away_team_id) = greatest(m.home_team_id, m.away_team_id)
                                    AND pm.kickoff_at BETWEEN m.kickoff_at - interval '36 hours'
                                                          AND m.kickoff_at + interval '36 hours'))
            AND lower(btrim(h.name)) NOT IN ('4th ranked','5th ranked','tbd home','tbd away','tbd','to be determined')
            AND lower(btrim(a.name)) NOT IN ('4th ranked','5th ranked','tbd home','tbd away','tbd','to be determined')",
    )
    .bind(day)
    .bind("Europe/Budapest")
    .fetch_one(&pool)
    .await
    .expect("számolás");

    assert_eq!(
        counted as usize,
        rows.len(),
        "a DB-ből számolt és a feed száma egyezik"
    );
}

/// 2026-12-12: a v1-import dátuma és verseny-besorolása hibás lehet. Ha a
/// `date_only` helyőrzőnek ugyanarra a csapatpárra van egyetlen `exact`
/// testvére ±3 napon belül — akár másik versenyben, akár másik napon —, a
/// helyőrző nem jelenhet meg a saját (rossz) napján. A pontos sor a hiteles.
#[tokio::test]
async fn orphan_date_only_placeholder_is_hidden_across_competition_and_day() {
    let pool = test_pool().await;
    let seed = seed(&pool).await;
    let country: Uuid = sqlx::query_scalar("SELECT country_id FROM core.competition WHERE id=$1")
        .bind(seed.competition_id)
        .fetch_one(&pool)
        .await
        .expect("ország");

    // Második verseny (a valódi meccs otthona).
    let comp_entity = Uuid::now_v7();
    let comp2 = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition','Serie C')",
    )
    .bind(comp_entity)
    .execute(&pool)
    .await
    .expect("verseny-entitás");
    sqlx::query("INSERT INTO core.competition (id, entity_id, country_id, name) VALUES ($1,$2,$3,'Serie C')")
        .bind(comp2)
        .bind(comp_entity)
        .bind(country)
        .execute(&pool)
        .await
        .expect("verseny");
    let season2 = Uuid::now_v7();
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'2026/27')")
        .bind(season2)
        .bind(comp2)
        .execute(&pool)
        .await
        .expect("szezon");

    // A valódi, pontos meccs az előző napon, a MÁSIK versenyben.
    let exact = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
           (id, competition_id, season_id, home_team_id, away_team_id, kickoff_at,
            kickoff_precision, status, competition_timezone)
         VALUES ($1,$2,$3,$4,$5,$6,'exact','scheduled','Europe/Budapest')",
    )
    .bind(exact)
    .bind(comp2)
    .bind(season2)
    .bind(seed.home_id)
    .bind(seed.away_id)
    .bind(bp(2026, 12, 7, 16, 30))
    .execute(&pool)
    .await
    .expect("pontos meccs");
    insert_gate(&pool, exact, bp(2026, 12, 7, 16, 30), "verified_publish").await;

    // A rossz napos/szervezésű helyőrző a v1 versenyben, másnap 13:00-kor.
    let placeholder = insert_match(
        &pool,
        &seed,
        bp(2026, 12, 8, 12, 0),
        "date_only",
        "scheduled",
        seed.home_id,
        seed.away_id,
    )
    .await;
    insert_gate(
        &pool,
        placeholder,
        bp(2026, 12, 8, 12, 0),
        "verified_publish",
    )
    .await;

    // Kontroll: ugyanaznap egy MÁSIK csapatpár helyőrzője pár nélkül → marad.
    let mut control = Vec::new();
    for name in ["Alpha", "Beta"] {
        let entity = Uuid::now_v7();
        let id = Uuid::now_v7();
        sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'team',$2)")
            .bind(entity)
            .bind(name)
            .execute(&pool)
            .await
            .expect("csapat-entitás");
        sqlx::query(
            "INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch)
             VALUES ($1,$2,$3,$4,'male','senior','senior')",
        )
        .bind(id)
        .bind(entity)
        .bind(country)
        .bind(name)
        .execute(&pool)
        .await
        .expect("csapat");
        control.push(id);
    }
    let orphan_without_pair = insert_match(
        &pool,
        &seed,
        bp(2026, 12, 8, 13, 0),
        "date_only",
        "scheduled",
        control[0],
        control[1],
    )
    .await;
    insert_gate(
        &pool,
        orphan_without_pair,
        bp(2026, 12, 8, 13, 0),
        "verified_publish",
    )
    .await;

    let filter = |date| DayFilter {
        date,
        timezone: "Europe/Budapest".into(),
        include_all: false,
        competition_id: None,
        window_days: 0,
        team_id: None,
    };
    let day8 = back_to_local(2026, 12, 8);
    let rows8 = fetch_day(&pool, &filter(day8)).await.expect("12-08 feed");
    let ids8: Vec<Uuid> = rows8.iter().map(|r| r.match_id).collect();
    assert!(
        !ids8.contains(&placeholder),
        "a rossz napos helyőrző kimarad a 12-08-i listából"
    );
    assert!(
        !ids8.contains(&orphan_without_pair),
        "S317: a pár nélküli date_only helyőrző sem kerül a napi feedbe"
    );

    let rows7 = fetch_day(&pool, &filter(back_to_local(2026, 12, 7)))
        .await
        .expect("12-07 feed");
    let ids7: Vec<Uuid> = rows7.iter().map(|r| r.match_id).collect();
    assert!(ids7.contains(&exact), "a pontos sor a saját napján látszik");
}

fn back_to_local(y: i32, m: u32, d: u32) -> chrono::NaiveDate {
    chrono::NaiveDate::from_ymd_opt(y, m, d).expect("dátum")
}
