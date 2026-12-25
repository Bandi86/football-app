//! Forebet-illeszkedés napi auditja: unlinked / hiányzó insight / függő review
//! észlelése, naplózása (`ops.forebet_alignment_log`, `ops.issue`, audit) és
//! idempotens lezárása. A test_pool() miatt --test-threads=1 kötelező.

use chrono::{TimeZone, Utc};
use football_storage::repositories::forebet_audit::{audit_day, run_day, stored_day};
use football_storage::test_support::{seed_min_match, test_pool};
use sqlx::PgPool;
use uuid::Uuid;

async fn insert_obs(pool: &PgPool, source: Uuid, capture: Uuid, uid: &str, home: &str, away: &str) {
    let payload = serde_json::json!({
        "source_code": "research",
        "source_record_key": uid,
        "source_home_id": home,
        "source_away_id": away,
        "kickoff_at": "2026-12-20T18:00:00Z",
        "status": "scheduled",
    });
    sqlx::query(
        "INSERT INTO stage.observation
           (id, source_id, capture_id, entity_kind, aspect, natural_key, source_record_key,
            observed_at, normalized_payload, schema_version, content_hash)
         VALUES ($1,$2,$3,'match','match_core',$4,$4,'2026-12-20T12:00:00Z',$5,'1.0',$6)",
    )
    .bind(Uuid::now_v7())
    .bind(source)
    .bind(capture)
    .bind(uid)
    .bind(payload)
    .bind(format!("hash-{uid}"))
    .execute(pool)
    .await
    .unwrap();
}

async fn insert_match(
    pool: &PgPool,
    competition: Uuid,
    season: Uuid,
    home: Uuid,
    away: Uuid,
) -> Uuid {
    let id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
           (id, competition_id, season_id, home_team_id, away_team_id, kickoff_at,
            competition_timezone, status, kickoff_precision)
         VALUES ($1,$2,$3,$4,$5,$6,'UTC','scheduled','exact')",
    )
    .bind(id)
    .bind(competition)
    .bind(season)
    .bind(home)
    .bind(away)
    .bind(Utc.with_ymd_and_hms(2026, 12, 20, 18, 0, 0).unwrap())
    .execute(pool)
    .await
    .unwrap();
    id
}

async fn insert_ref(
    pool: &PgPool,
    source: Uuid,
    entity_kind: &str,
    source_entity_id: &str,
    entity_id: Uuid,
    method: &str,
) {
    sqlx::query(
        "INSERT INTO identity.source_entity_ref
           (id, source_id, entity_kind, source_entity_id, entity_id, method, confidence, status)
         VALUES ($1,$2,$3,$4,$5,$6,1.000,'active')",
    )
    .bind(Uuid::now_v7())
    .bind(source)
    .bind(entity_kind)
    .bind(source_entity_id)
    .bind(entity_id)
    .bind(method)
    .execute(pool)
    .await
    .unwrap();
}

#[tokio::test]
async fn audit_detects_logs_and_resolves_forebet_misalignment() {
    let pool = test_pool().await;
    let (match_id, _seed_source) = seed_min_match(&pool).await;
    let competition: Uuid = sqlx::query_scalar("SELECT competition_id FROM core.match WHERE id=$1")
        .bind(match_id)
        .fetch_one(&pool)
        .await
        .unwrap();
    let season: Uuid = sqlx::query_scalar("SELECT season_id FROM core.match WHERE id=$1")
        .bind(match_id)
        .fetch_one(&pool)
        .await
        .unwrap();
    let home: Uuid = sqlx::query_scalar("SELECT home_team_id FROM core.match WHERE id=$1")
        .bind(match_id)
        .fetch_one(&pool)
        .await
        .unwrap();
    let away: Uuid = sqlx::query_scalar("SELECT away_team_id FROM core.match WHERE id=$1")
        .bind(match_id)
        .fetch_one(&pool)
        .await
        .unwrap();
    let home_entity: Uuid = sqlx::query_scalar("SELECT entity_id FROM core.team WHERE id=$1")
        .bind(home)
        .fetch_one(&pool)
        .await
        .unwrap();

    let research = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO ops.source (id, code, display_name) VALUES ($1,'research','research')",
    )
    .bind(research)
    .execute(&pool)
    .await
    .unwrap();
    let artifact = Uuid::now_v7();
    let capture = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO raw.artifact (id, content_sha256, compression, byte_size, storage_key, media_type)
         VALUES ($1,'abc','none',1,'k','application/json')",
    )
    .bind(artifact)
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO raw.capture
           (id, source_id, artifact_id, endpoint_key, request_url, requested_at, received_at,
            http_status, adapter_version, parser_version, request_key)
         VALUES ($1,$2,$3,'day','file://x',now(),now(),200,'1.0','1.0','day:2026-12-20')",
    )
    .bind(capture)
    .bind(research)
    .bind(artifact)
    .execute(&pool)
    .await
    .unwrap();

    // 5001: linkelt, insighttal rendben lévő sor.
    let ok_match = insert_match(&pool, competition, season, home, away).await;
    insert_ref(
        &pool,
        research,
        "match",
        "forebet:5001",
        ok_match,
        "exact_external_id",
    )
    .await;
    sqlx::query(
        "INSERT INTO fact.match_insight (match_id, source_id, captured_at, forebet)
         VALUES ($1,$2,now(),'{\"markets\":[]}'::jsonb)",
    )
    .bind(ok_match)
    .bind(research)
    .execute(&pool)
    .await
    .unwrap();
    insert_obs(
        &pool,
        research,
        capture,
        "forebet:5001",
        "forebet:61",
        "forebet:62",
    )
    .await;

    // 5002: nincs match-ref → unlinked.
    insert_obs(
        &pool,
        research,
        capture,
        "forebet:5002",
        "forebet:81",
        "forebet:82",
    )
    .await;

    // 5003: linkelt, de nincs forebet insight és függő csapat-review van.
    let bad_match = insert_match(&pool, competition, season, home, away).await;
    insert_ref(
        &pool,
        research,
        "match",
        "forebet:5003",
        bad_match,
        "exact_external_id",
    )
    .await;
    insert_obs(
        &pool,
        research,
        capture,
        "forebet:5003",
        "forebet:71",
        "forebet:82",
    )
    .await;
    let review_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO identity.review_queue
           (id, source_id, entity_kind, source_entity_id, candidate_entity_ids, reason,
            proposed_name, context, status)
         VALUES ($1,$2,'team','forebet:71',$3::jsonb,'fuzzy_candidate','Forebet FC','{}'::jsonb,'pending')",
    )
    .bind(review_id)
    .bind(research)
    .bind(serde_json::json!([home_entity]).to_string())
    .execute(&pool)
    .await
    .unwrap();

    let date = chrono::NaiveDate::from_ymd_opt(2026, 12, 20).unwrap();
    let dry = audit_day(&pool, date).await.unwrap();
    assert_eq!(dry.total, 3);
    assert_eq!(dry.linked, 2);
    assert_eq!(dry.unlinked, 1);
    assert_eq!(dry.missing_insight, 1);
    assert_eq!(dry.problem_rows, 2);
    assert_eq!(dry.pending_reviews.len(), 1);
    assert_eq!(dry.problems.len(), 2);
    assert!(dry.problems.iter().any(
        |p| p.source_entity_id == "forebet:5002" && p.problems == vec!["unlinked".to_string()]
    ));
    assert!(
        dry.problems
            .iter()
            .any(|p| p.source_entity_id == "forebet:5003"
                && p.problems.contains(&"missing_forebet_insight".to_string())
                && p.problems.contains(&"pending_team_review".to_string()))
    );
    // dry-run nem ír.
    let logged: i64 = sqlx::query_scalar("SELECT count(*) FROM ops.forebet_alignment_log")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(logged, 0);

    let applied = run_day(&pool, date, true).await.unwrap();
    assert!(applied.applied);
    assert_eq!(applied.logged_rows, 3);
    let logged: i64 = sqlx::query_scalar("SELECT count(*) FROM ops.forebet_alignment_log")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(logged, 3);
    let issues: Vec<(String, Uuid)> = sqlx::query_as(
        "SELECT code, subject_id FROM ops.issue WHERE resolved_at IS NULL ORDER BY code",
    )
    .fetch_all(&pool)
    .await
    .unwrap();
    assert!(
        issues
            .iter()
            .any(|(c, id)| c == "forebet_alignment" && *id == bad_match)
    );
    assert!(
        issues
            .iter()
            .any(|(c, id)| c == "identity_review" && *id == home_entity)
    );
    assert!(
        !issues
            .iter()
            .any(|(c, id)| c == "forebet_alignment" && *id == ok_match)
    );

    // Ismételt futás idempotens (nincs új sor).
    run_day(&pool, date, true).await.unwrap();
    let logged: i64 = sqlx::query_scalar("SELECT count(*) FROM ops.forebet_alignment_log")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(logged, 3);

    // A hibák elhárítása után a jelek lezárulnak.
    sqlx::query(
        "INSERT INTO fact.match_insight (match_id, source_id, captured_at, forebet)
         VALUES ($1,$2,now(),'{\"markets\":[]}'::jsonb)",
    )
    .bind(bad_match)
    .bind(research)
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query("UPDATE identity.review_queue SET status='approved' WHERE id=$1")
        .bind(review_id)
        .execute(&pool)
        .await
        .unwrap();
    let after = run_day(&pool, date, true).await.unwrap();
    assert_eq!(after.problem_rows, 1); // csak az unlinked 5002 marad
    let open: i64 = sqlx::query_scalar("SELECT count(*) FROM ops.issue WHERE resolved_at IS NULL")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(open, 0);

    let (rows, pending) = stored_day(&pool, date).await.unwrap();
    assert_eq!(rows.len(), 3);
    assert!(pending.is_empty());
    let stored_bad = rows
        .iter()
        .find(|r| r.source_entity_id == "forebet:5003")
        .unwrap();
    assert!(stored_bad.problems.is_empty());
}
