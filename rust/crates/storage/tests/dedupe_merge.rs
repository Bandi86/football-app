use chrono::{TimeZone, Utc};
use football_storage::object_store::StoredArtifact;
use football_storage::repositories::dedupe::{duplicate_groups, is_same_match, merge_duplicate};
use football_storage::repositories::worker::{RawCapture, persist_raw};
use football_storage::test_support::test_pool;
use sqlx::PgPool;
use uuid::Uuid;

async fn seed_pair(pool: &PgPool) -> (Uuid, Uuid) {
    let country_id = Uuid::now_v7();
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,'HU','Hungary')")
        .bind(country_id)
        .execute(pool)
        .await
        .unwrap();
    let season_id = Uuid::now_v7();
    let mut comp_ids = Vec::new();
    for name in ["Liga A", "Liga A - régi"] {
        let entity = Uuid::now_v7();
        let comp = Uuid::now_v7();
        sqlx::query(
            "INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition',$2)",
        )
        .bind(entity)
        .bind(name)
        .execute(pool)
        .await
        .unwrap();
        sqlx::query(
            "INSERT INTO core.competition (id, entity_id, country_id, name) VALUES ($1,$2,$3,$4)",
        )
        .bind(comp)
        .bind(entity)
        .bind(country_id)
        .bind(name)
        .execute(pool)
        .await
        .unwrap();
        comp_ids.push(comp);
    }
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'2026/27')")
        .bind(season_id)
        .bind(comp_ids[0])
        .execute(pool)
        .await
        .unwrap();
    let mut teams = Vec::new();
    for name in ["Újpest", "Győr"] {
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
        .bind(country_id)
        .bind(name)
        .execute(pool)
        .await
        .unwrap();
        teams.push(entity);
    }
    // Provenance-hez valódi observation-lánc (FK): source → artifact/capture → observation.
    let artifact = StoredArtifact {
        sha256: "a".repeat(64),
        storage_key: "00/00/dedupe-test.json.zst".into(),
        byte_size: 2,
        compression: "zstd",
    };
    let now = Utc::now();
    let capture = RawCapture {
        endpoint_key: "e",
        request_url: "http://example.test/",
        request_key: "dedupe-test",
        requested_at: now,
        received_at: now,
        http_status: 200,
        adapter_version: "1.0",
        parser_version: "1.0",
    };
    let (source_id, capture_id) = persist_raw(
        pool,
        "dedupe-test",
        "Dedupe Test",
        &artifact,
        &capture,
        "application/json",
    )
    .await
    .unwrap();
    let observation = |hash: &str| {
        let id = Uuid::now_v7();
        let (pool, hash) = (pool.clone(), hash.to_string());
        async move {
            sqlx::query(
                "INSERT INTO stage.observation
                 (id, source_id, capture_id, entity_kind, aspect, natural_key,
                  source_record_key, observed_at, normalized_payload, schema_version,
                  quality_flags, content_hash)
                 VALUES ($1,$2,$3,'match','match_core','k','k',now(),'{}'::jsonb,'1.0','{}',$4)",
            )
            .bind(id)
            .bind(source_id)
            .bind(capture_id)
            .bind(hash)
            .execute(&pool)
            .await
            .unwrap();
            id
        }
    };
    let obs_a = observation("hash-a").await;
    let obs_b = observation("hash-b").await;
    let obs_c = observation("hash-c").await;

    let kickoff = Utc.with_ymd_and_hms(2026, 11, 17, 15, 0, 0).unwrap();
    let mut match_ids = Vec::new();
    for (idx, comp) in comp_ids.iter().enumerate() {
        let id = Uuid::now_v7();
        sqlx::query(
            "INSERT INTO core.match
             (id, competition_id, season_id, round_label, home_team_id, away_team_id,
              kickoff_at, competition_timezone, status)
             VALUES ($1,$2,$3,$4,$5,$6,$7,'UTC','finished')",
        )
        .bind(id)
        .bind(comp)
        .bind(season_id)
        .bind(if idx == 0 { "Round 6" } else { "League A" })
        .bind(teams[0])
        .bind(teams[1])
        .bind(kickoff)
        .execute(pool)
        .await
        .unwrap();
        sqlx::query(
            "INSERT INTO ops.publish_gate
             (id, match_id, publish_date, state, rule_set_version, blockers, evaluated_at)
             VALUES ($1,$2,'2026-11-17','verified_publish','verification-1.1','[]',now())",
        )
        .bind(Uuid::now_v7())
        .bind(id)
        .execute(pool)
        .await
        .unwrap();
        sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,2,1)")
            .bind(id)
            .execute(pool)
            .await
            .unwrap();
        // provenance: közös 'score' mező + áldozatnál egyedi 'venue'
        for (field, obs) in if idx == 0 {
            vec![("score".to_string(), obs_a), ("venue".to_string(), obs_c)]
        } else {
            vec![("score".to_string(), obs_b)]
        } {
            sqlx::query(
                "INSERT INTO fact.provenance
                 (subject_kind, subject_id, field_key, observation_id, is_selected,
                  policy_version, valid_from)
                 VALUES ('match',$1,$2,$3,true,'1.0',now())",
            )
            .bind(id)
            .bind(field)
            .bind(obs)
            .execute(pool)
            .await
            .unwrap();
        }
        match_ids.push(id);
    }
    (match_ids[0], match_ids[1])
}

#[tokio::test]
async fn merge_moves_provenance_and_archives_duplicate() {
    let pool = test_pool().await;
    let (survivor, duplicate) = seed_pair(&pool).await;
    let date = chrono::NaiveDate::from_ymd_opt(2026, 11, 17).unwrap();

    let groups = duplicate_groups(&pool, date).await.unwrap();
    assert_eq!(groups.len(), 1);
    assert_eq!(groups[0].matches.len(), 2);
    assert!(is_same_match(&pool, survivor, duplicate).await.unwrap());

    let audit_id = merge_duplicate(&pool, survivor, duplicate, "teszt merge")
        .await
        .unwrap();

    let count: i64 = sqlx::query_scalar("SELECT count(*) FROM core.match")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(count, 1, "az áldozat törölve");
    let survivor_round: String =
        sqlx::query_scalar("SELECT round_label FROM core.match WHERE id=$1")
            .bind(survivor)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(survivor_round, "Round 6", "a túlélő sora marad");

    let fields: Vec<String> = sqlx::query_scalar(
        "SELECT field_key FROM fact.provenance
          WHERE subject_kind='match' AND subject_id=$1 ORDER BY field_key",
    )
    .bind(survivor)
    .fetch_all(&pool)
    .await
    .unwrap();
    assert_eq!(
        fields,
        vec![
            "score".to_string(),
            "score".to_string(),
            "venue".to_string()
        ],
        "mindkét forrás score-provenance-a megmarad, a venue átkerül"
    );
    let selected: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM fact.provenance
          WHERE subject_kind='match' AND subject_id=$1 AND is_selected",
    )
    .bind(survivor)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(selected, 2, "mezőnként egy selected (nincs ütközés)");

    let archived: String = sqlx::query_scalar(
        "SELECT payload->'match'->>'id' FROM ops.dedupe_archive WHERE duplicate_id=$1",
    )
    .bind(duplicate)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(archived, duplicate.to_string());
    let audit: i64 = sqlx::query_scalar("SELECT count(*) FROM ops.audit_event WHERE id=$1")
        .bind(audit_id)
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(audit, 1);
}

/// S2: az áldozat meccs törlésekor a hozzá tartozó nyitott fact.conflict
/// sorok automatikusan lezárulnak; a túlélő konfliktusai érintetlenek.
#[tokio::test]
async fn merge_resolves_duplicate_conflicts() {
    let pool = test_pool().await;
    let (survivor, duplicate) = seed_pair(&pool).await;
    for (subject, field) in [(survivor, "status"), (duplicate, "kickoff_at")] {
        sqlx::query(
            "INSERT INTO fact.conflict
                 (id, subject_kind, subject_id, field_key, severity, status, opened_at)
             VALUES ($1,'match',$2,$3,'material','unresolved',now())",
        )
        .bind(Uuid::now_v7())
        .bind(subject)
        .bind(field)
        .execute(&pool)
        .await
        .unwrap();
    }
    merge_duplicate(&pool, survivor, duplicate, "konfliktus lezárás teszt")
        .await
        .unwrap();
    let (status, reason): (String, Option<String>) = sqlx::query_as(
        "SELECT status, resolution_reason FROM fact.conflict
          WHERE subject_kind='match' AND subject_id=$1",
    )
    .bind(duplicate)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(status, "resolved_auto");
    assert!(reason.unwrap().contains("duplikátum"));
    let survivor_status: String = sqlx::query_scalar(
        "SELECT status FROM fact.conflict WHERE subject_kind='match' AND subject_id=$1",
    )
    .bind(survivor)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(survivor_status, "unresolved");
}

/// A merge után a túlélő nem eshet ki a napi feedből: a hiányzó napi
/// publish_gate-et át kell venni az áldozattól.
#[tokio::test]
async fn merge_carries_missing_publish_gate_to_survivor() {
    let pool = test_pool().await;
    let (survivor, duplicate) = seed_pair(&pool).await;
    sqlx::query("DELETE FROM ops.publish_gate WHERE match_id=$1")
        .bind(survivor)
        .execute(&pool)
        .await
        .unwrap();
    merge_duplicate(&pool, survivor, duplicate, "gate átvétel teszt")
        .await
        .unwrap();
    let state: String = sqlx::query_scalar(
        "SELECT state FROM ops.publish_gate
          WHERE match_id=$1 AND publish_date='2026-11-17'",
    )
    .bind(survivor)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(state, "verified_publish", "a hiányzó gate átkerül");
}

/// A meglévő withheld gate fail-closed marad: a merge nem engedheti át a
/// meccset a feedbe egy másik sor engedélyező gate-je miatt.
#[tokio::test]
async fn merge_does_not_override_existing_withheld_gate() {
    let pool = test_pool().await;
    let (survivor, duplicate) = seed_pair(&pool).await;
    sqlx::query("UPDATE ops.publish_gate SET state='withheld' WHERE match_id=$1")
        .bind(survivor)
        .execute(&pool)
        .await
        .unwrap();
    merge_duplicate(&pool, survivor, duplicate, "withheld gate teszt")
        .await
        .unwrap();
    let state: String = sqlx::query_scalar(
        "SELECT state FROM ops.publish_gate
          WHERE match_id=$1 AND publish_date='2026-11-17'",
    )
    .bind(survivor)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(
        state, "withheld",
        "a meglévő withheld gate nem íródik felül"
    );
}

/// Fordított oldalú (home/away csere) pár: azonos meccs, azonos kickoff.
async fn seed_mirrored(pool: &PgPool, with_result: bool) -> (Uuid, Uuid) {
    let country = Uuid::now_v7();
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,'KY','Cayman Islands')")
        .bind(country)
        .execute(pool)
        .await
        .unwrap();
    let comp_entity = Uuid::now_v7();
    let comp = Uuid::now_v7();
    sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition','CONCACAF Nations League - League B')")
        .bind(comp_entity)
        .execute(pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO core.competition (id, entity_id, name) VALUES ($1,$2,'CONCACAF Nations League - League B')")
        .bind(comp)
        .bind(comp_entity)
        .execute(pool)
        .await
        .unwrap();
    let season = Uuid::now_v7();
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'2026/27')")
        .bind(season)
        .bind(comp)
        .execute(pool)
        .await
        .unwrap();
    let mut teams = Vec::new();
    for name in ["Cayman Islands", "Dominica"] {
        let entity = Uuid::now_v7();
        let team = Uuid::now_v7();
        sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'team',$2)")
            .bind(entity)
            .bind(name)
            .execute(pool)
            .await
            .unwrap();
        sqlx::query("INSERT INTO core.team (id, entity_id, country_id, name, gender) VALUES ($1,$2,$3,$4,'male')")
            .bind(team)
            .bind(entity)
            .bind(country)
            .bind(name)
            .execute(pool)
            .await
            .unwrap();
        teams.push(team);
    }
    let kickoff = Utc.with_ymd_and_hms(2026, 11, 17, 19, 0, 0).unwrap();
    let mut ids = Vec::new();
    for (home, away) in [(teams[0], teams[1]), (teams[1], teams[0])] {
        let id = Uuid::now_v7();
        sqlx::query(
            "INSERT INTO core.match
             (id, competition_id, season_id, home_team_id, away_team_id, kickoff_at,
              competition_timezone, status)
             VALUES ($1,$2,$3,$4,$5,$6,'UTC','scheduled')",
        )
        .bind(id)
        .bind(comp)
        .bind(season)
        .bind(home)
        .bind(away)
        .bind(kickoff)
        .execute(pool)
        .await
        .unwrap();
        if with_result {
            sqlx::query(
                "INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,1,0)",
            )
            .bind(id)
            .execute(pool)
            .await
            .unwrap();
        }
        ids.push(id);
    }
    (ids[0], ids[1])
}

#[tokio::test]
async fn mirrored_pair_is_grouped_and_merged_without_result_copy() {
    let pool = test_pool().await;
    let (survivor, duplicate) = seed_mirrored(&pool, false).await;
    let date = chrono::NaiveDate::from_ymd_opt(2026, 11, 17).unwrap();

    let groups = duplicate_groups(&pool, date).await.unwrap();
    assert_eq!(
        groups.len(),
        1,
        "a tükrözött sor ugyanabba a csoportba tartozik"
    );
    assert_eq!(groups[0].matches.len(), 2);
    assert!(is_same_match(&pool, survivor, duplicate).await.unwrap());

    merge_duplicate(&pool, survivor, duplicate, "tükrözött teszt")
        .await
        .unwrap();
    let count: i64 = sqlx::query_scalar("SELECT count(*) FROM core.match")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(count, 1);
    let results: i64 = sqlx::query_scalar("SELECT count(*) FROM core.match_result")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(results, 0, "tükrözött párnál nincs eredmény-másolás");
}

#[tokio::test]
async fn mirrored_pair_with_survivor_result_merges() {
    // Mindkét oldalon van eredmény; a túlélőé marad (lock-first), az áldozaté
    // az archívumba kerül — nincs elutasítás.
    let pool = test_pool().await;
    let (survivor, duplicate) = seed_mirrored(&pool, true).await;
    assert!(is_same_match(&pool, survivor, duplicate).await.unwrap());
    merge_duplicate(&pool, survivor, duplicate, "tükör eredménnyel")
        .await
        .unwrap();
    let count: i64 = sqlx::query_scalar("SELECT count(*) FROM core.match")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(count, 1);
    let survivor_has: bool =
        sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM core.match_result WHERE match_id=$1)")
            .bind(survivor)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert!(survivor_has, "a túlélő eredménye megmarad");
}

#[tokio::test]
async fn mirrored_pair_with_only_victim_result_is_refused() {
    let pool = test_pool().await;
    // Áldozatnál van eredmény, túlélőnél nincs → az eredmény elveszne.
    let (survivor, duplicate) = seed_mirrored(&pool, false).await;
    sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,1,0)")
        .bind(duplicate)
        .execute(&pool)
        .await
        .unwrap();
    assert!(!is_same_match(&pool, survivor, duplicate).await.unwrap());
    let err = merge_duplicate(&pool, survivor, duplicate, "tiltott tükör")
        .await
        .unwrap_err();
    assert!(format!("{err:#}").contains("elveszne"), "{err:#}");
    let count: i64 = sqlx::query_scalar("SELECT count(*) FROM core.match")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(count, 2, "elutasításnál nincs törlés");
}

/// Egy korábban S229-cel leállított placeholder túlélő a merge után nem
/// maradhat `canceled` + placeholder: a merge már a kanonikus sort építi.
/// Mért eset: a 12-03-i cancel után ugyanaznap merge-elték bele a győztest,
/// a sor canceled maradt, de eredményt kapott → RESULT_STATUS_INVARIANT.
#[tokio::test]
async fn merge_restores_a_canceled_placeholder_survivor() {
    let pool = test_pool().await;
    let (survivor, duplicate) = seed_pair(&pool).await;
    sqlx::query("UPDATE core.match SET status='canceled', duplicate_placeholder=true WHERE id=$1")
        .bind(survivor)
        .execute(&pool)
        .await
        .unwrap();

    merge_duplicate(&pool, survivor, duplicate, "canceled placeholder túlélő")
        .await
        .unwrap();

    let (status, placeholder): (String, bool) =
        sqlx::query_as("SELECT status, duplicate_placeholder FROM core.match WHERE id=$1")
            .bind(survivor)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(
        status, "finished",
        "a merge után a túlélő a valódi státuszt hordozza"
    );
    assert!(
        !placeholder,
        "a tilalom-jelölés nem maradhat a kanonikus soron"
    );
}

/// A `fact.match_insight` FK-ja CASCADE: a merge előtt át kell mozgatni az
/// áldozat insightját a túlélőre, és az archívumba is be kell kerülnie.
/// Ha a túlélőnél már van insight ugyanabból a forrásból, az marad.
#[tokio::test]
async fn merge_moves_and_archives_match_insight() {
    let pool = test_pool().await;
    let (survivor, duplicate) = seed_pair(&pool).await;
    let source_id: Uuid = sqlx::query_scalar("SELECT id FROM ops.source WHERE code='dedupe-test'")
        .fetch_one(&pool)
        .await
        .unwrap();

    sqlx::query(
        "INSERT INTO fact.match_insight (match_id, source_id, captured_at, preview_hu)
         VALUES ($1,$2,now(),'{\"hu\":\"survivor\"}'::jsonb), ($3,$2,now(),'{\"hu\":\"victim\"}'::jsonb)",
    )
    .bind(survivor)
    .bind(source_id)
    .bind(duplicate)
    .execute(&pool)
    .await
    .unwrap();

    merge_duplicate(&pool, survivor, duplicate, "insight teszt")
        .await
        .unwrap();

    let survivor_insight: i64 =
        sqlx::query_scalar("SELECT count(*) FROM fact.match_insight WHERE match_id=$1")
            .bind(survivor)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(survivor_insight, 1, "egy sor forrásonként");
    let kept: serde_json::Value = sqlx::query_scalar(
        "SELECT preview_hu FROM fact.match_insight WHERE match_id=$1 AND source_id=$2",
    )
    .bind(survivor)
    .bind(source_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(
        kept,
        serde_json::json!({"hu": "survivor"}),
        "a túlélő saját insightje marad (az áldozat példánya az archívumban)"
    );

    let archived: serde_json::Value = sqlx::query_scalar(
        "SELECT payload->'match_insight' FROM ops.dedupe_archive WHERE duplicate_id=$1",
    )
    .bind(duplicate)
    .fetch_one(&pool)
    .await
    .unwrap();
    let archived = archived.as_array().expect("match_insight tömb");
    assert_eq!(archived.len(), 1, "az áldozat insightja archiválva");
    assert_eq!(archived[0]["match_id"], duplicate.to_string());
    assert_eq!(
        archived[0]["preview_hu"],
        serde_json::json!({"hu": "victim"})
    );
}

/// Ha a túlélő insight sora már létezik, de a `forebet` blokk csak az
/// áldozatnál van, a merge kiegészíti a túlélő sorát; a többi mező marad.
#[tokio::test]
async fn merge_fills_missing_forebet_from_victim_insight() {
    let pool = test_pool().await;
    let (survivor, duplicate) = seed_pair(&pool).await;
    let source_id: Uuid = sqlx::query_scalar("SELECT id FROM ops.source WHERE code='dedupe-test'")
        .fetch_one(&pool)
        .await
        .unwrap();

    sqlx::query(
        "INSERT INTO fact.match_insight (match_id, source_id, captured_at, preview_hu, forebet)
         VALUES ($1,$2,now(),'{\"hu\":\"survivor\"}'::jsonb, NULL),
                ($3,$2,now(),NULL,'{\"source\":\"forebet\"}'::jsonb)",
    )
    .bind(survivor)
    .bind(source_id)
    .bind(duplicate)
    .execute(&pool)
    .await
    .unwrap();

    merge_duplicate(&pool, survivor, duplicate, "forebet kiegészítés")
        .await
        .unwrap();

    let (preview, forebet): (serde_json::Value, Option<serde_json::Value>) = sqlx::query_as(
        "SELECT preview_hu, forebet FROM fact.match_insight WHERE match_id=$1 AND source_id=$2",
    )
    .bind(survivor)
    .bind(source_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(preview, serde_json::json!({"hu": "survivor"}));
    assert_eq!(
        forebet,
        Some(serde_json::json!({"source": "forebet"})),
        "a túlélő forebet blokkja pótlódik az áldozatéból"
    );
}

/// Ha a túlélőnél nincs insight, az áldozaté átkerül (nem vész el).
#[tokio::test]
async fn merge_carries_over_the_only_match_insight() {
    let pool = test_pool().await;
    let (survivor, duplicate) = seed_pair(&pool).await;
    let source_id: Uuid = sqlx::query_scalar("SELECT id FROM ops.source WHERE code='dedupe-test'")
        .fetch_one(&pool)
        .await
        .unwrap();

    sqlx::query(
        "INSERT INTO fact.match_insight (match_id, source_id, captured_at, preview_hu)
         VALUES ($1,$2,now(),'{\"hu\":\"victim\"}'::jsonb)",
    )
    .bind(duplicate)
    .bind(source_id)
    .execute(&pool)
    .await
    .unwrap();

    merge_duplicate(&pool, survivor, duplicate, "insight átvétel")
        .await
        .unwrap();

    let rows: Vec<(uuid::Uuid, serde_json::Value)> =
        sqlx::query_as("SELECT match_id, preview_hu FROM fact.match_insight")
            .fetch_all(&pool)
            .await
            .unwrap();
    assert_eq!(rows.len(), 1, "egy insight sor maradt");
    assert_eq!(rows[0].0, survivor, "a túlélőnél");
    assert_eq!(rows[0].1, serde_json::json!({"hu": "victim"}));
}

/// Őr: a túlélő nem lehet az áldozat. Azonos id esetén hiba, a sorok érintetlenek.
#[tokio::test]
async fn merge_duplicate_rejects_identical_survivor_and_duplicate() {
    let pool = test_pool().await;
    let (survivor, _duplicate) = seed_pair(&pool).await;

    let err = merge_duplicate(&pool, survivor, survivor, "önmagára merge")
        .await
        .unwrap_err();
    assert!(
        format!("{err:#}").contains("survivor = duplicate"),
        "ehelyett: {err:#}"
    );

    let count: i64 = sqlx::query_scalar("SELECT count(*) FROM core.match")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(count, 2, "hibánál nincs törlés");
}

/// A törléshez tartozó ref-lezárás: csak az aktív refek zárulnak le, és
/// mindegyik kap `match_ref_close` audit-eseményt.
#[tokio::test]
async fn close_match_refs_rejects_active_refs_and_writes_audit() {
    let pool = test_pool().await;
    let (_survivor, duplicate) = seed_pair(&pool).await;
    let source_id: Uuid = sqlx::query_scalar("SELECT id FROM ops.source WHERE code='dedupe-test'")
        .fetch_one(&pool)
        .await
        .unwrap();

    let active_ref = Uuid::now_v7();
    let already_closed = Uuid::now_v7();
    for (id, ext, status) in [
        (active_ref, "m-active", "active"),
        (already_closed, "m-closed", "rejected"),
    ] {
        sqlx::query(
            "INSERT INTO identity.source_entity_ref
               (id, source_id, entity_kind, source_entity_id, entity_id, method, status)
             VALUES ($1,$2,'match',$3,$4,'exact_external_id',$5)",
        )
        .bind(id)
        .bind(source_id)
        .bind(ext)
        .bind(duplicate)
        .bind(status)
        .execute(&pool)
        .await
        .unwrap();
    }

    let mut tx = pool.begin().await.unwrap();
    let closed = football_storage::repositories::dedupe::close_match_refs(
        &mut tx,
        duplicate,
        "teszt: törölt meccs",
    )
    .await
    .unwrap();
    tx.commit().await.unwrap();
    assert_eq!(closed, 1, "csak az aktív ref zárul le");

    let statuses: Vec<(String, String)> = sqlx::query_as(
        "SELECT source_entity_id, status FROM identity.source_entity_ref WHERE entity_id=$1
          ORDER BY source_entity_id",
    )
    .bind(duplicate)
    .fetch_all(&pool)
    .await
    .unwrap();
    assert_eq!(
        statuses,
        vec![
            ("m-active".to_string(), "rejected".to_string()),
            ("m-closed".to_string(), "rejected".to_string()),
        ]
    );

    let audits: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM ops.audit_event
          WHERE action='match_ref_close' AND subject_id=$1",
    )
    .bind(active_ref)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(audits, 1, "a lezárás auditált");
}
