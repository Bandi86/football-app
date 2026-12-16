//! S216/S228/S229: a cross-source duplikátum-rendezés csak valódi
//! duplikátumokat érint, determinisztikus győztest választ, idempotens
//! és auditálható.

use chrono::{DateTime, TimeZone, Utc};
use football_storage::repositories::duplicate_fix;
use football_storage::test_support::{seed_min_match, test_pool};
use sqlx::PgPool;
use uuid::Uuid;

async fn seed_placeholders(pool: &PgPool, match_id: Uuid) -> (Uuid, Vec<Uuid>) {
    let (competition_id, season_id, home, away, _kickoff): (Uuid, Uuid, Uuid, Uuid, DateTime<Utc>) =
        sqlx::query_as(
            "SELECT competition_id, season_id, home_team_id, away_team_id, kickoff_at
           FROM core.match WHERE id=$1",
        )
        .bind(match_id)
        .fetch_one(pool)
        .await
        .unwrap();

    sqlx::query(
        "UPDATE core.match SET kickoff_precision='exact',
            kickoff_at=$2 WHERE id=$1",
    )
    .bind(match_id)
    .bind(Utc.with_ymd_and_hms(2026, 11, 25, 20, 0, 0).unwrap())
    .execute(pool)
    .await
    .unwrap();

    let entity_id = Uuid::now_v7();
    sqlx::query("INSERT INTO core.entity (id,kind,canonical_name) VALUES ($1,'competition','Paraguayan Primera')")
        .bind(entity_id)
        .execute(pool)
        .await
        .unwrap();
    let other_competition = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.competition (id,entity_id,name) VALUES ($1,$2,'Division Profesional')",
    )
    .bind(other_competition)
    .bind(entity_id)
    .execute(pool)
    .await
    .unwrap();

    let mut losers = Vec::new();
    for _ in 0..2 {
        let id = Uuid::now_v7();
        sqlx::query(
            "INSERT INTO core.match
             (id,competition_id,season_id,home_team_id,away_team_id,kickoff_at,
              kickoff_precision,status,competition_timezone)
             VALUES ($1,$2,$3,$4,$5,$6,'date_only','scheduled','UTC')",
        )
        .bind(id)
        .bind(other_competition)
        .bind(season_id)
        .bind(home)
        .bind(away)
        .bind(Utc.with_ymd_and_hms(2026, 11, 25, 0, 0, 0).unwrap())
        .execute(pool)
        .await
        .unwrap();
        losers.push(id);
    }
    assert!(competition_id != Uuid::nil());
    (other_competition, losers)
}

/// Egy új, `exact` sor ugyanahhoz a csapatpárhoz/naphoz, más versennyel.
#[allow(clippy::too_many_arguments)]
async fn seed_exact_duplicate(
    pool: &PgPool,
    winner: Uuid,
    with_result: bool,
    with_country: bool,
) -> Uuid {
    let (season_id, home, away, kickoff): (Uuid, Uuid, Uuid, DateTime<Utc>) = sqlx::query_as(
        "SELECT season_id, home_team_id, away_team_id, kickoff_at FROM core.match WHERE id=$1",
    )
    .bind(winner)
    .fetch_one(pool)
    .await
    .unwrap();

    let entity = Uuid::now_v7();
    sqlx::query("INSERT INTO core.entity (id,kind,canonical_name) VALUES ($1,'competition','Duplicate Cup')")
        .bind(entity)
        .execute(pool)
        .await
        .unwrap();

    let country_id = if with_country {
        let c = Uuid::now_v7();
        sqlx::query("INSERT INTO core.country (id,code,name) VALUES ($1,'FR','France')")
            .bind(c)
            .execute(pool)
            .await
            .unwrap();
        Some(c)
    } else {
        None
    };
    let competition = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.competition (id,entity_id,country_id,name) VALUES ($1,$2,$3,'Duplicate Cup')",
    )
    .bind(competition)
    .bind(entity)
    .bind(country_id)
    .execute(pool)
    .await
    .unwrap();

    let id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
         (id,competition_id,season_id,home_team_id,away_team_id,kickoff_at,
          kickoff_precision,status,competition_timezone)
         VALUES ($1,$2,$3,$4,$5,$6,'exact','scheduled','UTC')",
    )
    .bind(id)
    .bind(competition)
    .bind(season_id)
    .bind(home)
    .bind(away)
    .bind(kickoff)
    .execute(pool)
    .await
    .unwrap();

    if with_result {
        sqlx::query("INSERT INTO core.match_result (match_id,home_ft,away_ft) VALUES ($1,2,1)")
            .bind(id)
            .execute(pool)
            .await
            .unwrap();
    }
    id
}

async fn status_of(pool: &PgPool, id: Uuid) -> String {
    sqlx::query_scalar("SELECT status FROM core.match WHERE id=$1")
        .bind(id)
        .fetch_one(pool)
        .await
        .unwrap()
}

#[tokio::test]
async fn duplicate_fix_only_cancels_placeholders_and_is_idempotent() {
    let pool = test_pool().await;
    let (winner_id, _) = seed_min_match(&pool).await;
    let (_, losers) = seed_placeholders(&pool, winner_id).await;

    let candidates = duplicate_fix::candidates(&pool, None, None).await.unwrap();
    assert_eq!(candidates.len(), 2);
    assert!(candidates.iter().all(|c| c.winner_id == winner_id));

    let (groups, rows) = duplicate_fix::apply(&pool, None, None).await.unwrap();
    assert_eq!(groups, 1);
    assert_eq!(rows, 2);

    for loser in &losers {
        let (status, protected): (String, bool) =
            sqlx::query_as("SELECT status, duplicate_placeholder FROM core.match WHERE id=$1")
                .bind(loser)
                .fetch_one(&pool)
                .await
                .unwrap();
        assert_eq!(status, "canceled");
        assert!(protected, "a leállított placeholder tartósan védett (S228)");
    }
    let (winner_status, winner_protected): (String, bool) =
        sqlx::query_as("SELECT status, duplicate_placeholder FROM core.match WHERE id=$1")
            .bind(winner_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(winner_status, "scheduled");
    assert!(!winner_protected, "a pontos győztes sor nem érintett");

    let audits: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM ops.audit_event WHERE action='duplicate_fixture_cancel'",
    )
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(audits, 2);
    assert_eq!(
        duplicate_fix::apply(&pool, None, None).await.unwrap(),
        (0, 0)
    );
}

/// S318: a leállított placeholder eredménnyel sem lehet győztes. Korábban
/// a placeholder nyert az élő sorral szemben, és a `apply` az élő sort is
/// leállította — a fixture mindkét sorból eltűnt (mért: KNVB Beker-párok).
#[tokio::test]
async fn canceled_placeholder_with_result_never_wins_over_live_row() {
    let pool = test_pool().await;
    let (live_id, _) = seed_min_match(&pool).await;
    let (season_id, _home, _away): (Uuid, Uuid, Uuid) =
        sqlx::query_as("SELECT season_id, home_team_id, away_team_id FROM core.match WHERE id=$1")
            .bind(live_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert!(season_id != Uuid::nil());

    let placeholder = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
         (id,competition_id,season_id,home_team_id,away_team_id,kickoff_at,
          kickoff_precision,status,competition_timezone,duplicate_placeholder)
         SELECT $1, competition_id, season_id, home_team_id, away_team_id, kickoff_at,
                'date_only','canceled','UTC',true
           FROM core.match WHERE id=$2",
    )
    .bind(placeholder)
    .bind(live_id)
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,2,1)")
        .bind(placeholder)
        .execute(&pool)
        .await
        .unwrap();

    let candidates = duplicate_fix::candidates(&pool, None, None).await.unwrap();
    assert!(candidates.is_empty(), "nincs élő duplikátum-pár");
    assert_eq!(
        duplicate_fix::apply(&pool, None, None).await.unwrap(),
        (0, 0)
    );
    assert_eq!(status_of(&pool, live_id).await, "scheduled");
    assert_eq!(status_of(&pool, placeholder).await, "canceled");
}

#[tokio::test]
async fn legacy_canceled_placeholder_gets_protection_flag() {
    let pool = test_pool().await;
    let (winner_id, _) = seed_min_match(&pool).await;
    let (other_competition, _losers) = seed_placeholders(&pool, winner_id).await;

    let (season_id, home, away): (Uuid, Uuid, Uuid) =
        sqlx::query_as("SELECT season_id, home_team_id, away_team_id FROM core.match WHERE id=$1")
            .bind(winner_id)
            .fetch_one(&pool)
            .await
            .unwrap();

    let legacy = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
         (id,competition_id,season_id,home_team_id,away_team_id,kickoff_at,
          kickoff_precision,status,competition_timezone)
         VALUES ($1,$2,$3,$4,$5,$6,'date_only','canceled','UTC')",
    )
    .bind(legacy)
    .bind(other_competition)
    .bind(season_id)
    .bind(home)
    .bind(away)
    .bind(Utc.with_ymd_and_hms(2026, 11, 25, 0, 0, 0).unwrap())
    .execute(&pool)
    .await
    .unwrap();

    let candidates = duplicate_fix::candidates(&pool, None, None).await.unwrap();
    assert_eq!(candidates.len(), 3);

    let (groups, rows) = duplicate_fix::apply(&pool, None, None).await.unwrap();
    assert_eq!(groups, 1);
    assert_eq!(rows, 3);

    let (status, protected): (String, bool) =
        sqlx::query_as("SELECT status, duplicate_placeholder FROM core.match WHERE id=$1")
            .bind(legacy)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(status, "canceled", "a régi sor státusza nem változott");
    assert!(protected, "a régi sor mostantól védett");
    assert_eq!(
        duplicate_fix::apply(&pool, None, None).await.unwrap(),
        (0, 0)
    );
}

#[tokio::test]
async fn same_competition_duplicate_is_resolved() {
    // S229b: entitás-merge után két sor ugyanabban a versenyben is
    // duplikátum lehet (pl. az osztrák 2. Liga a Wels/St. Pölten merge után).
    let pool = test_pool().await;
    let (original, _) = seed_min_match(&pool).await;
    let (season_id, home, away, kickoff, competition_id): (Uuid, Uuid, Uuid, DateTime<Utc>, Uuid) =
        sqlx::query_as(
            "SELECT season_id, home_team_id, away_team_id, kickoff_at, competition_id
           FROM core.match WHERE id=$1",
        )
        .bind(original)
        .fetch_one(&pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO core.match_result (match_id,home_ft,away_ft) VALUES ($1,2,0)")
        .bind(original)
        .execute(&pool)
        .await
        .unwrap();

    let dup = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
         (id,competition_id,season_id,home_team_id,away_team_id,kickoff_at,
          kickoff_precision,status,competition_timezone)
         VALUES ($1,$2,$3,$4,$5,$6,'exact','scheduled','UTC')",
    )
    .bind(dup)
    .bind(competition_id)
    .bind(season_id)
    .bind(home)
    .bind(away)
    .bind(kickoff)
    .execute(&pool)
    .await
    .unwrap();

    let candidates = duplicate_fix::candidates(&pool, None, None).await.unwrap();
    assert_eq!(candidates.len(), 1);
    assert_eq!(candidates[0].winner_id, original);
    assert_eq!(candidates[0].loser_id, dup);

    let (_, rows) = duplicate_fix::apply(&pool, None, None).await.unwrap();
    assert_eq!(rows, 1);
    assert_eq!(status_of(&pool, dup).await, "canceled");
}

#[tokio::test]
async fn exact_duplicate_prefers_result_over_country() {
    // S229: az eredményt hordozó exact sor nyer, még ha nincs is országa.
    let pool = test_pool().await;
    let (original, _) = seed_min_match(&pool).await; // HU ország, nincs eredmény
    let with_result = seed_exact_duplicate(&pool, original, true, false).await;

    let candidates = duplicate_fix::candidates(&pool, None, None).await.unwrap();
    assert_eq!(candidates.len(), 1);
    assert_eq!(candidates[0].winner_id, with_result);
    assert_eq!(candidates[0].loser_id, original);

    let (_, rows) = duplicate_fix::apply(&pool, None, None).await.unwrap();
    assert_eq!(rows, 1);
    assert_eq!(status_of(&pool, original).await, "canceled");
    assert_eq!(status_of(&pool, with_result).await, "scheduled");
}

#[tokio::test]
async fn exact_duplicate_prefers_country_when_both_have_results() {
    // S229: két lezárt, azonos eredményű exact sor közül az országkódos nyer.
    let pool = test_pool().await;
    let (original, _) = seed_min_match(&pool).await;
    // Az eredeti verseny országa nélkül = XX/árva; a másik FR lesz.
    sqlx::query(
        "UPDATE core.competition SET country_id=NULL
          WHERE id=(SELECT competition_id FROM core.match WHERE id=$1)",
    )
    .bind(original)
    .execute(&pool)
    .await
    .unwrap();
    let other = seed_exact_duplicate(&pool, original, false, true).await; // ország, még nincs eredmény
    sqlx::query("INSERT INTO core.match_result (match_id,home_ft,away_ft) VALUES ($1,1,0)")
        .bind(original)
        .execute(&pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO core.match_result (match_id,home_ft,away_ft) VALUES ($1,1,0)")
        .bind(other)
        .execute(&pool)
        .await
        .unwrap();

    let candidates = duplicate_fix::candidates(&pool, None, None).await.unwrap();
    assert_eq!(candidates.len(), 1);
    assert_eq!(candidates[0].winner_id, other);
    assert_eq!(candidates[0].loser_id, original);
}
