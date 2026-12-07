//! Kickoff-kiválasztás: a `date_only` helyőrző helyett a pontos forrásidő
//! kiválasztása a meccs során és a provenance-láncon, auditáltan.

use chrono::{TimeZone, Utc};
use football_storage::object_store::StoredArtifact;
use football_storage::repositories::kickoff::select_kickoff;
use football_storage::repositories::worker::{RawCapture, persist_raw};
use football_storage::test_support::test_pool;
use sqlx::PgPool;
use uuid::Uuid;

struct Seeded {
    match_id: Uuid,
    v1_observation: Uuid,
    research_observation: Uuid,
}

async fn seed(pool: &PgPool) -> Seeded {
    let country = Uuid::now_v7();
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,'HU','Hungary')")
        .bind(country)
        .execute(pool)
        .await
        .unwrap();
    let comp_entity = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition','NB I')",
    )
    .bind(comp_entity)
    .execute(pool)
    .await
    .unwrap();
    let competition = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.competition (id, entity_id, country_id, name) VALUES ($1,$2,$3,'NB I')",
    )
    .bind(competition)
    .bind(comp_entity)
    .bind(country)
    .execute(pool)
    .await
    .unwrap();
    let season = Uuid::now_v7();
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'2026/27')")
        .bind(season)
        .bind(competition)
        .execute(pool)
        .await
        .unwrap();
    let mut teams = Vec::new();
    for name in ["Győri ETO", "Nyíregyháza Spartacus"] {
        let entity = Uuid::now_v7();
        sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'team',$2)")
            .bind(entity)
            .bind(name)
            .execute(pool)
            .await
            .unwrap();
        sqlx::query(
            "INSERT INTO core.team (id, entity_id, country_id, name, gender)
             VALUES ($1,$1,$2,$3,'male')",
        )
        .bind(entity)
        .bind(country)
        .bind(name)
        .execute(pool)
        .await
        .unwrap();
        teams.push(entity);
    }
    let match_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
           (id, competition_id, season_id, home_team_id, away_team_id,
            kickoff_at, kickoff_precision, competition_timezone, status)
         VALUES ($1,$2,$3,$4,$5,'2026-08-02T12:00:00Z','date_only','UTC','finished')",
    )
    .bind(match_id)
    .bind(competition)
    .bind(season)
    .bind(teams[0])
    .bind(teams[1])
    .execute(pool)
    .await
    .unwrap();

    let mut observations = Vec::new();
    for (index, (code, kickoff, precision)) in [
        ("v1-import", "2026-08-02T12:00:00Z", Some("date_only")),
        ("research", "2026-08-02T15:30:00Z", None),
    ]
    .into_iter()
    .enumerate()
    {
        let artifact = StoredArtifact {
            sha256: format!("{index}").repeat(64),
            storage_key: format!("00/00/kickoff-{index}.json.zst"),
            byte_size: 2,
            compression: "zstd",
        };
        let now = Utc.with_ymd_and_hms(2026, 11, 20, 10, 0, 0).unwrap();
        let capture = RawCapture {
            endpoint_key: code,
            request_url: "http://example.test/",
            request_key: code,
            requested_at: now,
            received_at: now,
            http_status: 200,
            adapter_version: "1.0",
            parser_version: "1.0",
        };
        let (source_id, capture_id) =
            persist_raw(pool, code, code, &artifact, &capture, "application/json")
                .await
                .unwrap();
        let payload = match precision {
            Some(precision) => serde_json::json!({
                "kickoff_at": kickoff,
                "kickoff_precision": precision,
            }),
            None => serde_json::json!({ "kickoff_at": kickoff }),
        };
        let observation = Uuid::now_v7();
        sqlx::query(
            "INSERT INTO stage.observation
               (id, source_id, capture_id, entity_kind, aspect, natural_key,
                source_record_key, observed_at, normalized_payload, schema_version,
                quality_flags, content_hash)
             VALUES ($1,$2,$3,'match','match_core','k','k',$4,$5,'1.0','{}',$6)",
        )
        .bind(observation)
        .bind(source_id)
        .bind(capture_id)
        .bind(now)
        .bind(payload)
        .bind(format!("hash-{index}"))
        .execute(pool)
        .await
        .unwrap();
        observations.push(observation);
    }

    // A v1 `date_only` sor a kiválasztott; a research pontos ideje nem.
    sqlx::query(
        "INSERT INTO fact.provenance
           (subject_kind, subject_id, field_key, observation_id, is_selected,
            policy_version, valid_from)
         VALUES ('match',$1,'kickoff_at',$2,true,'fixture-1.0',now()),
                ('match',$1,'kickoff_at',$3,false,'fixture-1.0',now())",
    )
    .bind(match_id)
    .bind(observations[0])
    .bind(observations[1])
    .execute(pool)
    .await
    .unwrap();

    for field in ["kickoff_at", "match"] {
        sqlx::query(
            "INSERT INTO fact.conflict
               (id, subject_kind, subject_id, field_key, severity, status)
             VALUES ($1,'match',$2,$3,'material','unresolved')",
        )
        .bind(Uuid::now_v7())
        .bind(match_id)
        .bind(field)
        .execute(pool)
        .await
        .unwrap();
    }

    Seeded {
        match_id,
        v1_observation: observations[0],
        research_observation: observations[1],
    }
}

#[tokio::test]
async fn selecting_the_exact_observation_moves_the_kickoff_and_resolves_the_conflict() {
    let pool = test_pool().await;
    let seeded = seed(&pool).await;

    let selection = select_kickoff(
        &pool,
        seeded.match_id,
        seeded.research_observation,
        "v1 date_only helyőrző helyett a research pontos ideje",
    )
    .await
    .unwrap();

    assert_eq!(
        selection.new_kickoff_at,
        Utc.with_ymd_and_hms(2026, 8, 2, 15, 30, 0).unwrap()
    );
    assert_eq!(selection.old_precision, "date_only");
    assert_eq!(selection.new_precision, "exact");

    let (kickoff_at, precision): (chrono::DateTime<Utc>, String) =
        sqlx::query_as("SELECT kickoff_at, kickoff_precision FROM core.match WHERE id=$1")
            .bind(seeded.match_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(
        kickoff_at,
        Utc.with_ymd_and_hms(2026, 8, 2, 15, 30, 0).unwrap()
    );
    assert_eq!(precision, "exact");

    let selected: Uuid = sqlx::query_scalar(
        "SELECT observation_id FROM fact.provenance
          WHERE subject_kind='match' AND subject_id=$1
            AND field_key='kickoff_at' AND is_selected",
    )
    .bind(seeded.match_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(selected, seeded.research_observation);

    for field in ["kickoff_at", "match"] {
        let (status, winner): (String, Option<Uuid>) = sqlx::query_as(
            "SELECT status, winner_observation_id FROM fact.conflict
              WHERE subject_kind='match' AND subject_id=$1 AND field_key=$2",
        )
        .bind(seeded.match_id)
        .bind(field)
        .fetch_one(&pool)
        .await
        .unwrap();
        assert_eq!(status, "resolved_manual", "{field}");
        assert_eq!(winner, Some(seeded.research_observation), "{field}");
    }

    let audits: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM ops.audit_event
          WHERE action='kickoff_selection' AND subject_id=$1",
    )
    .bind(seeded.match_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(audits, 1, "a döntés auditált");

    // Idempotencia: ugyanaz a megfigyelés újra kiválasztva nem hoz létre
    // második kiválasztott provenance-sort (a séma unique indexe is védi).
    select_kickoff(
        &pool,
        seeded.match_id,
        seeded.research_observation,
        "ismételt megerősítés",
    )
    .await
    .unwrap();
    let selected_count: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM fact.provenance
          WHERE subject_kind='match' AND subject_id=$1
            AND field_key='kickoff_at' AND is_selected",
    )
    .bind(seeded.match_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(selected_count, 1);
}

#[tokio::test]
async fn a_foreign_observation_is_refused() {
    let pool = test_pool().await;
    let seeded = seed(&pool).await;

    let err = select_kickoff(&pool, seeded.match_id, seeded.v1_observation, "  ")
        .await
        .unwrap_err();
    assert!(err.to_string().contains("indoklás"));

    let stranger = Uuid::now_v7();
    let err = select_kickoff(&pool, seeded.match_id, stranger, "idegen megfigyelés")
        .await
        .unwrap_err();
    assert!(err.to_string().contains("nem tartozik"));
}
