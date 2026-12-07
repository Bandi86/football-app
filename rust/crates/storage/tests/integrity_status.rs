//! S230: a terminális, de eredmény nélküli meccsek hiány-mutatója.
//!
//! A `missing_finished_result` a domain definícióját követi
//! (`MatchStatus::requires_result()` = `finished`/`awarded`): ezeknél a hiányzó
//! eredmény adathiány. Az `abandoned`/`canceled`/`postponed` terminális, de
//! eredmény nélkül is teljes állapot, ezért nem számít hiánynak.
//!
//! Külön teszt-bináris, mert a `test_pool()` advisory lockja egy folyamaton
//! belül nem tud két párhuzamos DB-tesztet kiszolgálni.

use chrono::{TimeZone, Utc};
use football_storage::repositories::integrity::report;
use football_storage::test_support::test_pool;
use sqlx::PgPool;
use uuid::Uuid;

async fn seed_world(pool: &PgPool) -> (Uuid, Uuid, Uuid) {
    let country = Uuid::now_v7();
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,'SK','Szlovakia')")
        .bind(country)
        .execute(pool)
        .await
        .unwrap();
    let entity = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition','Nike Liga')",
    )
    .bind(entity)
    .execute(pool)
    .await
    .unwrap();
    let comp = Uuid::now_v7();
    sqlx::query("INSERT INTO core.competition (id, entity_id, country_id, name) VALUES ($1,$2,$3,'Nike Liga')")
        .bind(comp)
        .bind(entity)
        .bind(country)
        .execute(pool)
        .await
        .unwrap();
    let season = Uuid::now_v7();
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'2026')")
        .bind(season)
        .bind(comp)
        .execute(pool)
        .await
        .unwrap();
    (country, comp, season)
}

async fn seed_team(pool: &PgPool, country: Uuid, name: &str) -> Uuid {
    let team = Uuid::now_v7();
    sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'team',$2)")
        .bind(team)
        .bind(name)
        .execute(pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO core.team (id, entity_id, country_id, name, gender) VALUES ($1,$1,$2,$3,'male')")
        .bind(team)
        .bind(country)
        .bind(name)
        .execute(pool)
        .await
        .unwrap();
    team
}

async fn seed_match(
    pool: &PgPool,
    comp: Uuid,
    season: Uuid,
    home: Uuid,
    away: Uuid,
    kickoff: chrono::DateTime<Utc>,
    status: &str,
) -> Uuid {
    let id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
         (id, competition_id, season_id, home_team_id, away_team_id,
          kickoff_at, competition_timezone, status, kickoff_precision)
         VALUES ($1,$2,$3,$4,$5,$6,'UTC',$7,'exact')",
    )
    .bind(id)
    .bind(comp)
    .bind(season)
    .bind(home)
    .bind(away)
    .bind(kickoff)
    .bind(status)
    .execute(pool)
    .await
    .unwrap();
    id
}

#[tokio::test]
async fn missing_finished_result_only_counts_statuses_that_require_a_result() {
    let pool = test_pool().await;
    let (country, comp, season) = seed_world(&pool).await;
    let home = seed_team(&pool, country, "Pohronie").await;
    let away = seed_team(&pool, country, "Slovan Bratislava").await;

    let k = Utc.with_ymd_and_hms(2026, 12, 1, 13, 0, 0).unwrap();
    for (offset, status) in ["finished", "awarded", "abandoned", "canceled"]
        .into_iter()
        .enumerate()
    {
        seed_match(
            &pool,
            comp,
            season,
            home,
            away,
            k + chrono::Duration::hours(offset as i64),
            status,
        )
        .await;
    }

    let report = report(&pool, None, None).await.unwrap();
    assert_eq!(
        report.missing_finished_result, 2,
        "csak a finished és az awarded számít hiánynak (S230)"
    );
    assert_eq!(
        report.stale_scheduled_without_result, 0,
        "a terminális státuszok nem lejárt scheduled meccsek"
    );
}
