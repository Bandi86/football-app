//! Játékvezető-entitás merge tesztek: archívum, audit, gyermekek átmozgatása,
//! idempotencia és őrök (kind, ország, név/bizonyíték, már merge-ölt).

use chrono::{TimeZone, Utc};
use football_storage::repositories::referee_merge::{
    RefereeMergeOutcome, merge_referee, referee_merge_preview,
};
use football_storage::test_support::test_pool;
use sqlx::PgPool;
use uuid::Uuid;

async fn seed_entity(pool: &PgPool, name: &str, country_id: Option<Uuid>) -> Uuid {
    let entity = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name, country_id)
         VALUES ($1,'referee',$2,$3)",
    )
    .bind(entity)
    .bind(name)
    .bind(country_id)
    .execute(pool)
    .await
    .unwrap();
    entity
}

async fn seed_alias(pool: &PgPool, entity: Uuid, alias: &str, country_code: Option<&str>) -> Uuid {
    let id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO identity.alias
         (id, entity_id, alias, lang, country_code, status, method, reviewed_by, reviewed_at)
         VALUES ($1,$2,$3,'und',$4,'reviewed','manual_review','cli',now())",
    )
    .bind(id)
    .bind(entity)
    .bind(alias)
    .bind(country_code)
    .execute(pool)
    .await
    .unwrap();
    id
}

/// Egy meccs a megadott játékvezetővel (két csapat + verseny + szezon).
async fn seed_match_with_referee(pool: &PgPool, referee: Uuid) -> Uuid {
    let country = Uuid::now_v7();
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,'AR','Argentina')")
        .bind(country)
        .execute(pool)
        .await
        .unwrap();
    let comp_entity = Uuid::now_v7();
    let competition = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition','Liga Profesional')",
    )
    .bind(comp_entity)
    .execute(pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO core.competition (id, entity_id, name) VALUES ($1,$2,'Liga Profesional')",
    )
    .bind(competition)
    .bind(comp_entity)
    .execute(pool)
    .await
    .unwrap();
    let season = Uuid::now_v7();
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'2026')")
        .bind(season)
        .bind(competition)
        .execute(pool)
        .await
        .unwrap();
    let mut teams = Vec::new();
    for name in ["Home FC", "Away FC"] {
        let e = Uuid::now_v7();
        sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'team',$2)")
            .bind(e)
            .bind(name)
            .execute(pool)
            .await
            .unwrap();
        let t = Uuid::now_v7();
        sqlx::query(
            "INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch)
             VALUES ($1,$2,$3,$4,'male','senior','senior')",
        )
        .bind(t)
        .bind(e)
        .bind(country)
        .bind(name)
        .execute(pool)
        .await
        .unwrap();
        teams.push(t);
    }
    let match_id = Uuid::now_v7();
    let kickoff = Utc.with_ymd_and_hms(2026, 11, 17, 13, 0, 0).unwrap();
    sqlx::query(
        "INSERT INTO core.match
         (id, competition_id, season_id, home_team_id, away_team_id, kickoff_at,
          competition_timezone, status, referee_entity_id)
         VALUES ($1,$2,$3,$4,$5,$6,'UTC','scheduled',$7)",
    )
    .bind(match_id)
    .bind(competition)
    .bind(season)
    .bind(teams[0])
    .bind(teams[1])
    .bind(kickoff)
    .bind(referee)
    .execute(pool)
    .await
    .unwrap();
    match_id
}

#[tokio::test]
async fn merge_referee_moves_children_and_archives_duplicate() {
    let pool = test_pool().await;
    let survivor = seed_entity(&pool, "Carlos Andrés Gariano", None).await;
    let duplicate = seed_entity(&pool, "Andrés Carlos Gariano", None).await;
    // TúléLő aliasa + áldozat aliasa (a nevére) + közös, ütköző alias.
    seed_alias(&pool, survivor, "Carlos Andrés Gariano", None).await;
    seed_alias(&pool, duplicate, "Andrés Carlos Gariano", None).await;
    seed_alias(&pool, survivor, "Gariano", None).await;
    seed_alias(&pool, duplicate, "Gariano", None).await;
    let match_id = seed_match_with_referee(&pool, duplicate).await;

    let source = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO ops.source (id, code, display_name) VALUES ($1,'research','Research')",
    )
    .bind(source)
    .execute(&pool)
    .await
    .unwrap();
    let ref_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO identity.source_entity_ref
         (id, source_id, entity_kind, source_entity_id, entity_id, method)
         VALUES ($1,$2,'referee','andrescarlosgariano',$3,'manual_review')",
    )
    .bind(ref_id)
    .bind(source)
    .bind(duplicate)
    .execute(&pool)
    .await
    .unwrap();

    let preview = referee_merge_preview(&pool, survivor, duplicate, Some("web: G05"))
        .await
        .unwrap();
    assert!(!preview.already_merged);
    assert_eq!(preview.matches_moved, 1);
    assert_eq!(preview.aliases, 2);
    assert_eq!(preview.aliases_conflict, 1, "a közös Gariano alias ütközik");
    assert_eq!(preview.refs, 1);
    assert!(preview.alias_covered, "az ámozgatott alias lefedi a nevet");
    assert!(!preview.alias_to_create);
    assert!(preview.alias_evidence_required);

    let outcome = merge_referee(&pool, survivor, duplicate, "G05 teszt", Some("web: G05"))
        .await
        .unwrap();
    let report = match outcome {
        RefereeMergeOutcome::Merged(r) => r,
        other => panic!("Merged helyett: {other:?}"),
    };
    assert_eq!(report.matches_moved, 1);
    assert_eq!(report.aliases_moved, 1);
    assert_eq!(report.aliases_dropped, 1);
    assert_eq!(report.refs_moved, 1);
    assert!(!report.alias_created, "az ámozgatott alias már lefedi");

    // Meccs, ref, alias a túlélőn; az áldozat lenyomat-megjelölése.
    let referee_on_match: Option<Uuid> =
        sqlx::query_scalar("SELECT referee_entity_id FROM core.match WHERE id = $1")
            .bind(match_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(referee_on_match, Some(survivor));
    let ref_entity: Uuid =
        sqlx::query_scalar("SELECT entity_id FROM identity.source_entity_ref WHERE id = $1")
            .bind(ref_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(ref_entity, survivor);
    let aliases: i64 =
        sqlx::query_scalar("SELECT count(*) FROM identity.alias WHERE entity_id = $1")
            .bind(survivor)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(
        aliases, 3,
        "Carlos Andrés Gariano + Gariano + átmozgatott Andrés Carlos Gariano"
    );
    let dup_aliases: i64 =
        sqlx::query_scalar("SELECT count(*) FROM identity.alias WHERE entity_id = $1")
            .bind(duplicate)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(dup_aliases, 0);
    let merged_into: Option<Uuid> =
        sqlx::query_scalar("SELECT merged_into_id FROM core.entity WHERE id = $1")
            .bind(duplicate)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(merged_into, Some(survivor));

    // Archívum: teljes előtte-állapot.
    let (archived_note, aliases_n, refs_n, matches_n): (Option<String>, i64, i64, i64) =
        sqlx::query_as(
            "SELECT note,
                    jsonb_array_length(payload->'aliases')::int8,
                    jsonb_array_length(payload->'refs')::int8,
                    jsonb_array_length(payload->'match_ids')::int8
             FROM ops.entity_merge_archive WHERE duplicate_entity_id = $1",
        )
        .bind(duplicate)
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(
        archived_note.as_deref(),
        Some("G05 teszt — bizonyíték: web: G05")
    );
    assert_eq!(aliases_n, 2);
    assert_eq!(refs_n, 1);
    assert_eq!(matches_n, 1);
    let archive_id: Uuid = sqlx::query_scalar(
        "SELECT id FROM ops.entity_merge_archive WHERE duplicate_entity_id = $1",
    )
    .bind(duplicate)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(archive_id, report.archive_id);

    // Audit: referee_merge, a túlélőn, az áldozat adataival.
    let (actor, detail): (String, serde_json::Value) = sqlx::query_as(
        "SELECT actor, detail FROM ops.audit_event
          WHERE action = 'referee_merge' AND subject_id = $1",
    )
    .bind(survivor)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(actor, "cli");
    assert_eq!(detail["duplicate_entity_id"], serde_json::json!(duplicate));
    assert_eq!(
        detail["duplicate_name"],
        serde_json::json!("Andrés Carlos Gariano")
    );
    assert_eq!(
        detail["survivor_name"],
        serde_json::json!("Carlos Andrés Gariano")
    );
    assert_eq!(detail["alias_evidence"], serde_json::json!("web: G05"));
    assert_eq!(detail["note"], serde_json::json!("G05 teszt"));
    assert_eq!(detail["archive_id"], serde_json::json!(archive_id));
    assert_eq!(detail["matches_moved"], serde_json::json!(1));
    assert_eq!(detail["alias_created_id"], serde_json::Value::Null);

    // Idempotencia: második hívás → AlreadyMerged, nulla írás.
    let again = merge_referee(&pool, survivor, duplicate, "ismételt", Some("web: G05"))
        .await
        .unwrap();
    assert!(matches!(again, RefereeMergeOutcome::AlreadyMerged));
    let archive_count: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM ops.entity_merge_archive WHERE duplicate_entity_id = $1",
    )
    .bind(duplicate)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(archive_count, 1);
    let audit_count: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM ops.audit_event WHERE action = 'referee_merge' AND subject_id = $1",
    )
    .bind(survivor)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(audit_count, 1);
}

#[tokio::test]
async fn merge_referee_guards_name_country_and_kind() {
    let pool = test_pool().await;
    let survivor = seed_entity(&pool, "Andrei Moroiţă", None).await;
    let duplicate = seed_entity(&pool, "Andrés Carlos Gariano", None).await;

    // Eltérő név bizonyíték nélkül: hiba, írás nincs.
    let err = merge_referee(&pool, survivor, duplicate, "teszt", None)
        .await
        .expect_err("eltérő névhez bizonyíték kell");
    assert!(format!("{err:#}").contains("eltérő név"), "{err:#}");
    let merged: Option<Uuid> =
        sqlx::query_scalar("SELECT merged_into_id FROM core.entity WHERE id = $1")
            .bind(duplicate)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(merged, None);
    let archive_count: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM ops.entity_merge_archive WHERE duplicate_entity_id = $1",
    )
    .bind(duplicate)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(archive_count, 0);

    // Üres bizonyíték: hiba.
    let err = merge_referee(&pool, survivor, duplicate, "teszt", Some("   "))
        .await
        .expect_err("üres bizonyíték nem elég");
    assert!(format!("{err:#}").contains("bizonyíték"), "{err:#}");

    // Eltérő ország: hiba.
    let ar = Uuid::now_v7();
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,'AR','Argentina')")
        .bind(ar)
        .execute(&pool)
        .await
        .unwrap();
    let survivor_ar = seed_entity(&pool, "Same Name", Some(ar)).await;
    let duplicate_none = seed_entity(&pool, "Same Name", None).await;
    let err = merge_referee(&pool, survivor_ar, duplicate_none, "teszt", None)
        .await
        .expect_err("eltérő ország nem merge-elhető");
    assert!(format!("{err:#}").contains("eltérő kontextus"), "{err:#}");

    // Nem referee kind: hiba.
    let team = Uuid::now_v7();
    sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'team','Team FC')")
        .bind(team)
        .execute(&pool)
        .await
        .unwrap();
    let referee = seed_entity(&pool, "Ref One", None).await;
    let err = merge_referee(&pool, referee, team, "teszt", None)
        .await
        .expect_err("team entitás nem referee-merge-elhető");
    assert!(format!("{err:#}").contains("referee kind"), "{err:#}");
}

/// Fold-olva azonos név (pl. ékezet-variáns) bizonyíték és új alias nélkül
/// merge-elhető: a név-egyezés a DB `identity.fold_name` szerint megy.
#[tokio::test]
async fn merge_referee_same_folded_name_needs_no_alias() {
    let pool = test_pool().await;
    let survivor = seed_entity(&pool, "Fenerbahce", None).await;
    let duplicate = seed_entity(&pool, "Fenerbahçe", None).await;

    let preview = referee_merge_preview(&pool, survivor, duplicate, None)
        .await
        .unwrap();
    assert!(!preview.alias_evidence_required);
    assert!(!preview.alias_to_create);

    let outcome = merge_referee(&pool, survivor, duplicate, "ékezet-variáns", None)
        .await
        .unwrap();
    let report = match outcome {
        RefereeMergeOutcome::Merged(r) => r,
        other => panic!("Merged helyett: {other:?}"),
    };
    assert!(!report.alias_created);
    assert!(report.alias_created_id.is_none());
    let aliases: i64 =
        sqlx::query_scalar("SELECT count(*) FROM identity.alias WHERE entity_id = $1")
            .bind(survivor)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(aliases, 0);
}
