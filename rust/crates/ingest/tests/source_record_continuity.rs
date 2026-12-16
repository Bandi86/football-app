//! S289: forrás-rekord folytonosság. A forrás ugyanazt a rekordot
//! napokon át frissítheti (kickoff-eltolás); ilyenkor nem keletkezhet
//! második kanonikus meccs, és a valódi kickoff nem mozdulhat.

use chrono::{DateTime, TimeZone, Utc};
use football_ingest::canonicalize::Canonicalizer;
use football_ingest::normalized::{
    NormalizedCompetition, NormalizedDay, NormalizedMatch, NormalizedSeason, NormalizedTeam,
};
use football_storage::test_support::test_pool;
use serde_json::json;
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
            team_stats: Vec::new(),
            insight: None,
            links: None,
        }],
        standings: None,
    }
}

/// Külön dátumú exact pár → a `date_only` placeholder NEM hoz létre új sort.
///
async fn seed_capture(pool: &PgPool, source_id: Uuid) -> Uuid {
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
    .unwrap();
    let capture_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO raw.capture
         (id, source_id, artifact_id, endpoint_key, request_url, requested_at,
          received_at, http_status, adapter_version, parser_version, request_key)
         VALUES ($1,$2,$3,'matches','https://example.test/capture',$4,$4,200,
                 'test-adapter','test-parser',$5)",
    )
    .bind(capture_id)
    .bind(source_id)
    .bind(artifact_id)
    .bind(Utc::now())
    .bind(format!("req-{capture_id}"))
    .execute(pool)
    .await
    .unwrap();
    capture_id
}

async fn seed_match_obs(
    pool: &PgPool,
    source_id: Uuid,
    capture_id: Uuid,
    record_key: &str,
    kickoff_at: DateTime<Utc>,
) -> Uuid {
    let id = Uuid::now_v7();
    let payload = json!({
        "kickoff_at": kickoff_at.to_rfc3339(),
        "status": "scheduled",
        "competition_timezone": "Europe/Rome",
    });
    sqlx::query(
        "INSERT INTO stage.observation
         (id, source_id, capture_id, entity_kind, aspect, natural_key, source_record_key,
          observed_at, normalized_payload, schema_version, quality_flags, content_hash)
         VALUES ($1,$2,$3,'match','match_core',$4,$4,$5,$6,'1.0','{}',$7)",
    )
    .bind(id)
    .bind(source_id)
    .bind(capture_id)
    .bind(record_key)
    .bind(kickoff_at)
    .bind(&payload)
    .bind(format!("hash-{id}"))
    .execute(pool)
    .await
    .unwrap();
    id
}

/// S289: ugyanaz a forrás-rekord, eltolt kezdéssel → nincs második meccs.
#[tokio::test]
async fn source_record_continuity_links_shifted_kickoff() {
    let pool = test_pool().await;
    let source = seed_source(&pool, "s289").await;
    let country = Uuid::now_v7();
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,'IT','Italy')")
        .bind(country)
        .execute(&pool)
        .await
        .unwrap();
    let home = seed_team(&pool, country, "Bologna").await;
    let away = seed_team(&pool, country, "Roma").await;
    seed_team_source_ref(&pool, source, "h289", home).await;
    seed_team_source_ref(&pool, source, "a289", away).await;
    let (competition, season) = seed_competition(&pool, country, "Serie A").await;

    let original = Utc.with_ymd_and_hms(2026, 12, 7, 11, 30, 0).unwrap();
    let existing = seed_exact_match(&pool, competition, season, home, away, original).await;
    let capture = seed_capture(&pool, source).await;
    let obs = seed_match_obs(&pool, source, capture, "s289-m-1", original).await;
    sqlx::query(
        "INSERT INTO fact.provenance
         (subject_kind, subject_id, field_key, observation_id, is_selected, policy_version, valid_from)
         VALUES ('match',$1,'kickoff_at',$2,true,'test',now())",
    )
    .bind(existing)
    .bind(obs)
    .execute(&pool)
    .await
    .unwrap();

    // A forrás másnap ugyanazt a rekordot egy nappal későbbre tolja.
    let shifted = Utc.with_ymd_and_hms(2026, 12, 8, 11, 30, 0).unwrap();
    let mut day = dual_date_day("s289", home, away, shifted);
    day.matches[0].source_match_id = "s289-m-1".into();
    let materialized = Canonicalizer::materialize(&pool, &day).await.unwrap();

    assert_eq!(
        materialized.matches[0].match_id, existing,
        "ugyanahhoz a forrás-rekordhoz nem jöhet második meccs"
    );
    let rows = count(&pool, "SELECT count(*) FROM core.match").await;
    assert_eq!(rows, 1);
    let (kickoff, precision): (DateTime<Utc>, String) =
        sqlx::query_as("SELECT kickoff_at, kickoff_precision FROM core.match WHERE id=$1")
            .bind(existing)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(kickoff, original, "a valódi kickoff nem mozdulhat");
    assert_eq!(precision, "exact");
}
