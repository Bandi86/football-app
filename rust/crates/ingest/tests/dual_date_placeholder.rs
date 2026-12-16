//! S-S261 kutatás: két dátumú, ugyanazon (home, away, competition, season)
//! triplettel rendelkező fixture — a `date_only` placeholder és a korábbi
//! `exact` pár ne olvadjon két sorba a natural-key keresésnél.
//!
//! S289: a keresés ±2 napra és a meglévő `exact` sorra is kiterjed, ezért
//! a helyőrző már nem hoz létre második sort. Ez a teszt a javítás
//! regressziós kapuja: a linkelésnek megtörténnie kell, a valódi kickoff és
//! a pontosság pedig nem változhat.

use chrono::{DateTime, TimeZone, Utc};
use football_ingest::canonicalize::Canonicalizer;
use football_ingest::normalized::{
    NormalizedCompetition, NormalizedDay, NormalizedMatch, NormalizedSeason, NormalizedTeam,
};
use football_storage::test_support::test_pool;
use sqlx::PgPool;
use uuid::Uuid;

async fn count(pool: &PgPool, sql: &str) -> i64 {
    sqlx::query_scalar(sql).fetch_one(pool).await.unwrap()
}

async fn seed_source(pool: &PgPool, code: &str) -> Uuid {
    let id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO ops.source (id, code, display_name, identity_mode)
         VALUES ($1,$2,$3,'create_on_miss')",
    )
    .bind(id)
    .bind(code)
    .bind(format!("{code} forrás"))
    .execute(pool)
    .await
    .unwrap();
    id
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

async fn seed_team_source_ref(pool: &PgPool, source: Uuid, ext: &str, team: Uuid) {
    sqlx::query(
        "INSERT INTO identity.source_entity_ref
         (id, source_id, entity_kind, source_entity_id, entity_id, method)
         VALUES ($1,$2,'team',$3,$4,'manual_review')",
    )
    .bind(Uuid::now_v7())
    .bind(source)
    .bind(ext)
    .bind(team)
    .execute(pool)
    .await
    .unwrap();
}

async fn seed_competition(pool: &PgPool, country: Uuid, name: &str) -> (Uuid, Uuid) {
    let competition_id = Uuid::now_v7();
    sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition',$2)")
        .bind(competition_id)
        .bind(name)
        .execute(pool)
        .await
        .unwrap();
    sqlx::query(
        "INSERT INTO core.competition (id, entity_id, country_id, name) VALUES ($1,$2,$3,$4)",
    )
    .bind(competition_id)
    .bind(competition_id)
    .bind(country)
    .bind(name)
    .execute(pool)
    .await
    .unwrap();
    let season_id = Uuid::now_v7();
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'2026/27')")
        .bind(season_id)
        .bind(competition_id)
        .execute(pool)
        .await
        .unwrap();
    (competition_id, season_id)
}

async fn seed_exact_match(
    pool: &PgPool,
    competition: Uuid,
    season: Uuid,
    home: Uuid,
    away: Uuid,
    kickoff: DateTime<Utc>,
) -> Uuid {
    let id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
         (id, competition_id, season_id, home_team_id, away_team_id,
          kickoff_at, kickoff_precision, competition_timezone, status)
         VALUES ($1,$2,$3,$4,$5,$6,'exact','Europe/Rome','finished')",
    )
    .bind(id)
    .bind(competition)
    .bind(season)
    .bind(home)
    .bind(away)
    .bind(kickoff)
    .execute(pool)
    .await
    .unwrap();
    id
}

fn dual_date_day(
    source_code: &str,
    home: Uuid,
    away: Uuid,
    kickoff: DateTime<Utc>,
) -> NormalizedDay {
    NormalizedDay {
        source_code: source_code.into(),
        captured_at: kickoff,
        competition: NormalizedCompetition {
            id: None,
            source_entity_id: None,
            name: "Serie A".into(),
            country_code: "IT".into(),
            country_name: "Italy".into(),
            tier: 1,
            priority: 50,
        },
        season: NormalizedSeason {
            id: None,
            label: "2026/27".into(),
        },
        teams: vec![
            NormalizedTeam {
                id: None,
                source_entity_id: home.to_string(),
                name: "Bologna".into(),
                country_code: "IT".into(),
                gender: "male".into(),
                age_group: "senior".into(),
                branch: "senior".into(),
            },
            NormalizedTeam {
                id: None,
                source_entity_id: away.to_string(),
                name: "Roma".into(),
                country_code: "IT".into(),
                gender: "male".into(),
                age_group: "senior".into(),
                branch: "senior".into(),
            },
        ],
        matches: vec![NormalizedMatch {
            id: None,
            source_match_id: format!("{source_code}-m-dualdate"),
            home_source_entity_id: home.to_string(),
            away_source_entity_id: away.to_string(),
            round_label: None,
            kickoff_at: kickoff,
            // A research a déli 12:00Z/13:00Z placeholdert `date_only`-nak adja át.
            kickoff_precision: "date_only".into(),
            competition_timezone: "Europe/Rome".into(),
            status: "postponed".into(),
            result: None,
            odds: None,
            stats: None,
            referee: None,
            referee_country: None,
            environment: None,
            incidents: Vec::new(),
            insight: None,
            links: None,
            team_stats: Vec::new(),
        }],
        standings: None,
    }
}

/// Külön dátumú exact pár → a `date_only` placeholder NEM hoz létre új sort.
///
/// S289: a ±2 napos keresés óta a helyőrző a meglévő exact sorra linkel;
/// a valódi kickoff és a pontosság nem változhat.
#[tokio::test]
async fn dual_date_placeholder_links_to_existing_exact() {
    let pool = test_pool().await;
    let source = seed_source(&pool, "s261").await;
    let country = Uuid::now_v7();
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,'IT','Italy')")
        .bind(country)
        .execute(&pool)
        .await
        .unwrap();
    let home = seed_team(&pool, country, "Bologna").await;
    let away = seed_team(&pool, country, "Roma").await;
    seed_team_source_ref(&pool, source, "h261", home).await;
    seed_team_source_ref(&pool, source, "a261", away).await;
    let (competition, season) = seed_competition(&pool, country, "Serie A").await;

    let exact_kickoff = Utc.with_ymd_and_hms(2026, 12, 4, 19, 45, 0).unwrap();
    let placeholder_kickoff = Utc.with_ymd_and_hms(2026, 12, 6, 12, 0, 0).unwrap();
    let existing = seed_exact_match(&pool, competition, season, home, away, exact_kickoff).await;

    let day = dual_date_day("s261", home, away, placeholder_kickoff);
    let materialized = Canonicalizer::materialize(&pool, &day).await.unwrap();

    assert_eq!(
        materialized.matches[0].match_id, existing,
        "a date_only helyőrző a meglévő exact sorra linkel"
    );
    let rows_after = count(&pool, "SELECT count(*) FROM core.match").await;
    assert_eq!(
        rows_after, 1,
        "nem keletkezhet második sor ugyanarra a fixture-re"
    );
    let (precision, kickoff): (String, DateTime<Utc>) =
        sqlx::query_as("SELECT kickoff_precision, kickoff_at FROM core.match WHERE id=$1")
            .bind(existing)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(
        precision, "exact",
        "a meglévő exact sor pontossága nem romolhat"
    );
    assert_eq!(
        kickoff, exact_kickoff,
        "a meglévő exact kickoff nem mozdulhat"
    );
}
