//! Teljes adatrendszer-katalógus és naplózás (ország / verseny / szezon +
//! hibás/hiányos meccsek). A test_pool() miatt --test-threads=1 kötelező.

use chrono::{TimeZone, Utc};
use football_storage::repositories::data_catalog::{DataCatalogFilter, issues, snapshot};
use football_storage::test_support::{seed_min_match, test_pool};
use uuid::Uuid;

#[tokio::test]
async fn catalog_aggregates_countries_competitions_seasons_and_logs_idempotently() {
    let pool = test_pool().await;
    let (first_match, _source) = seed_min_match(&pool).await;
    let hu_comp: Uuid = sqlx::query_scalar("SELECT competition_id FROM core.match WHERE id=$1")
        .bind(first_match)
        .fetch_one(&pool)
        .await
        .unwrap();
    // A seedelt meccs már tartalmaz egy alap sort; adjunk hozzá egy lejárt
    // date_only scheduled sort ugyanahhoz a versenyhez, és egy másik országút.
    let home = sqlx::query_scalar::<_, Uuid>("SELECT home_team_id FROM core.match WHERE id=$1")
        .bind(first_match)
        .fetch_one(&pool)
        .await
        .unwrap();
    let away = sqlx::query_scalar::<_, Uuid>("SELECT away_team_id FROM core.match WHERE id=$1")
        .bind(first_match)
        .fetch_one(&pool)
        .await
        .unwrap();
    let hu_season = sqlx::query_scalar::<_, Uuid>("SELECT season_id FROM core.match WHERE id=$1")
        .bind(first_match)
        .fetch_one(&pool)
        .await
        .unwrap();
    let stale_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match (id, competition_id, season_id, home_team_id, away_team_id,
                                 kickoff_at, competition_timezone, status, kickoff_precision)
         VALUES ($1,$2,$3,$4,$5,$6,'UTC','scheduled','date_only')",
    )
    .bind(stale_id)
    .bind(hu_comp)
    .bind(hu_season)
    .bind(home)
    .bind(away)
    .bind(Utc.with_ymd_and_hms(2026, 11, 1, 12, 0, 0).unwrap())
    .execute(&pool)
    .await
    .unwrap();

    let de_country = Uuid::now_v7();
    let de_ent = Uuid::now_v7();
    let de_comp = Uuid::now_v7();
    let de_season = Uuid::now_v7();
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,'DE','Germany')")
        .bind(de_country)
        .execute(&pool)
        .await
        .unwrap();
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition','Bundesliga')",
    )
    .bind(de_ent)
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO core.competition (id, entity_id, country_id, name) VALUES ($1,$2,$3,'Bundesliga')",
    )
    .bind(de_comp)
    .bind(de_ent)
    .bind(de_country)
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'2026/27')")
        .bind(de_season)
        .bind(de_comp)
        .execute(&pool)
        .await
        .unwrap();

    let filter = DataCatalogFilter::default();
    let snap = snapshot(&pool, &filter, true).await.unwrap();
    assert_eq!(snap.totals.matches, 2);
    // A meccs nélküli DE ország nem jelenik meg a meccs-alapú katalógusban.
    assert_eq!(snap.countries.len(), 1);
    assert_eq!(snap.competitions.len(), 1); // csak a HU versenynek van meccse
    assert_eq!(snap.seasons.len(), 1);
    assert_eq!(snap.totals.date_only, 1);
    assert_eq!(snap.totals.missing_kickoff, 1);
    // A seedelt 2026-11-14-i scheduled sor és a 2026-11-01-i date_only sor is 48h-nél régebbi.
    assert_eq!(snap.totals.stale_scheduled, 2);
    assert_eq!(snap.logged_rows, 2); // 1 ország + 1 verseny sor naplózva

    let hu = snap
        .countries
        .iter()
        .find(|c| c.code == "HU")
        .expect("HU ország");
    assert_eq!(hu.counts.matches, 2);
    assert_eq!(hu.competitions, 1);

    let stale = issues(&pool, &filter, Some("stale_scheduled"))
        .await
        .unwrap();
    assert_eq!(stale.len(), 2);
    let row = stale
        .iter()
        .find(|row| row.match_id == stale_id)
        .expect("a date_only sor a listában");
    assert!(row.issues.contains(&"stale_scheduled".to_string()));
    assert!(row.issues.contains(&"missing_kickoff".to_string()));

    let before: i64 = sqlx::query_scalar("SELECT count(*) FROM ops.data_catalog_log")
        .fetch_one(&pool)
        .await
        .unwrap();
    let again = snapshot(&pool, &filter, true).await.unwrap();
    let after: i64 = sqlx::query_scalar("SELECT count(*) FROM ops.data_catalog_log")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(before, after);
    assert_eq!(again.totals.matches, 2);
}
