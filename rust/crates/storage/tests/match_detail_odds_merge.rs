//! Képesség-alapú odds-összeállítás: a meccs-részletezőnek minden forrás
//! piacait össze kell fognia, nem csak egyetlen kiválasztott snapshotét.

use chrono::{TimeZone, Utc};
use football_storage::repositories::match_detail::fetch_match_detail;
use football_storage::test_support::test_pool;
use sqlx::PgPool;
use uuid::Uuid;

async fn source(pool: &PgPool, code: &str) -> Uuid {
    let id = Uuid::now_v7();
    sqlx::query("INSERT INTO ops.source (id, code, display_name) VALUES ($1,$2,$2)")
        .bind(id)
        .bind(code)
        .execute(pool)
        .await
        .unwrap();
    id
}

#[tokio::test]
async fn match_detail_merges_odds_markets_across_sources() {
    let pool = test_pool().await;
    let country = Uuid::now_v7();
    let comp_entity = Uuid::now_v7();
    let comp = Uuid::now_v7();
    let season = Uuid::now_v7();
    let home_entity = Uuid::now_v7();
    let away_entity = Uuid::now_v7();
    let home = Uuid::now_v7();
    let away = Uuid::now_v7();
    let match_id = Uuid::now_v7();
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,'HU','Magyarország')")
        .bind(country)
        .execute(&pool)
        .await
        .unwrap();
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition','NB I')",
    )
    .bind(comp_entity)
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO core.competition (id, entity_id, country_id, name) VALUES ($1,$2,$3,'NB I')",
    )
    .bind(comp)
    .bind(comp_entity)
    .bind(country)
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'2026/27')")
        .bind(season)
        .bind(comp)
        .execute(&pool)
        .await
        .unwrap();
    for (entity, team, name) in [(home_entity, home, "Alfa"), (away_entity, away, "Beta")] {
        sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'team',$2)")
            .bind(entity)
            .bind(name)
            .execute(&pool)
            .await
            .unwrap();
        sqlx::query(
            "INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch)
             VALUES ($1,$2,$3,$4,'male','senior','senior')",
        )
        .bind(team)
        .bind(entity)
        .bind(country)
        .bind(name)
        .execute(&pool)
        .await
        .unwrap();
    }
    sqlx::query(
        "INSERT INTO core.match (id, competition_id, season_id, home_team_id, away_team_id,
                                 kickoff_at, competition_timezone, status)
         VALUES ($1,$2,$3,$4,$5,$6,'UTC','finished')",
    )
    .bind(match_id)
    .bind(comp)
    .bind(season)
    .bind(home)
    .bind(away)
    .bind(Utc.with_ymd_and_hms(2026, 12, 20, 18, 0, 0).unwrap())
    .execute(&pool)
    .await
    .unwrap();

    // A research ad 1x2 + BTTS-t, a footballdata 1x2 + OU2.5-öt.
    let research = source(&pool, "research").await;
    let fbd = source(&pool, "footballdata").await;
    let captured = Utc.with_ymd_and_hms(2026, 12, 20, 17, 0, 0).unwrap();
    for (src, count) in [(research, 2), (fbd, 2)] {
        sqlx::query(
            "INSERT INTO fact.odds_snapshot (match_id, source_id, captured_at, market_count, trust_state)
             VALUES ($1,$2,$3,$4,'provisional')",
        )
        .bind(match_id)
        .bind(src)
        .bind(captured)
        .bind(count)
        .execute(&pool)
        .await
        .unwrap();
    }
    for (src, market, outcome, line, price) in [
        (research, "1x2", "home", 0.0, 2.0),
        (research, "1x2", "draw", 0.0, 3.4),
        (research, "1x2", "away", 0.0, 3.8),
        (research, "btts", "yes", 0.0, 1.9),
        (research, "btts", "no", 0.0, 1.85),
        (fbd, "1x2", "home", 0.0, 2.05),
        (fbd, "1x2", "draw", 0.0, 3.5),
        (fbd, "1x2", "away", 0.0, 3.6),
        (fbd, "ou", "over", 2.5, 1.8),
        (fbd, "ou", "under", 2.5, 2.0),
    ] {
        sqlx::query(
            "INSERT INTO fact.odds_quote
             (match_id, source_id, bookmaker, market, outcome, line, phase, price)
             VALUES ($1,$2,'B365',$3,$4,$5,'closing',$6)",
        )
        .bind(match_id)
        .bind(src)
        .bind(market)
        .bind(outcome)
        .bind(line)
        .bind(price)
        .execute(&pool)
        .await
        .unwrap();
    }

    let row = fetch_match_detail(&pool, match_id)
        .await
        .unwrap()
        .expect("meccs");
    let odds = row.odds.expect("összeállított odds");
    assert_eq!(odds["home"].as_f64(), Some(2.05));
    assert_eq!(odds["btts_yes"].as_f64(), Some(1.9));
    assert_eq!(odds["btts_no"].as_f64(), Some(1.85));
    assert_eq!(odds["over25"].as_f64(), Some(1.8));
    assert_eq!(odds["under25"].as_f64(), Some(2.0));
}
