//! S170 — globális audit, magyar összefoglaló és jel-lezárás API-tesztei.

use axum::{
    Router,
    body::Body,
    http::{Request, StatusCode, header},
};
use football_api::{AppState, router};
use football_domain::ops::{IssueCode, IssueSeverity, IssueSource, IssueSubjectKind};
use football_storage::repositories::issue::NewIssue;
use football_storage::test_support::{seed_min_match, test_pool};
use http_body_util::BodyExt;
use serde_json::{Value, json};
use tower::ServiceExt;
use uuid::Uuid;

fn app_state(pool: sqlx::PgPool) -> AppState {
    AppState {
        pool,
        read_token: "read-test".into(),
        ops_token: "ops-test".into(),
        data_dir: std::env::temp_dir(),
    }
}

async fn call(app: &Router, method: &str, uri: &str, token: Option<&str>) -> (StatusCode, Value) {
    let mut builder = Request::builder().method(method).uri(uri);
    if let Some(token) = token {
        builder = builder.header(header::AUTHORIZATION, format!("Bearer {token}"));
    }
    let response = app
        .clone()
        .oneshot(
            builder
                .header(header::CONTENT_TYPE, "application/json")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    let status = response.status();
    let bytes = response.into_body().collect().await.unwrap().to_bytes();
    let value = serde_json::from_slice(&bytes).unwrap_or(Value::Null);
    (status, value)
}

#[tokio::test]
async fn summary_reports_hungarian_headline_and_actions() {
    let pool = test_pool().await;
    let (match_id, _) = seed_min_match(&pool).await;
    football_storage::repositories::issue::upsert_seen(
        &pool,
        &NewIssue {
            subject_kind: IssueSubjectKind::Match,
            subject_id: match_id,
            code: IssueCode::MissingOdds,
            severity: IssueSeverity::Hard,
            source: IssueSource::Integrity,
            detail: json!({}),
        },
    )
    .await
    .unwrap();
    let app = router(app_state(pool));

    let (status, body) = call(
        &app,
        "GET",
        "/v1/ops/summary?date=2026-11-14",
        Some("read-test"),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["open_total"], 1);
    assert_eq!(body["by_code"][0]["label_hu"], "Hiányzó odds");
    assert_eq!(body["by_code"][0]["hard"], 1);
    assert_eq!(body["top_actions"][0]["subject_id"], match_id.to_string());
    let headline = body["headline_hu"].as_str().unwrap();
    assert!(headline.contains("nyitott hiányjel"), "{headline}");
    assert!(headline.contains("súlyos"), "{headline}");
}

#[tokio::test]
async fn audit_feed_needs_ops_token_and_filters_by_subject() {
    let pool = test_pool().await;
    let (match_id, _) = seed_min_match(&pool).await;
    sqlx::query(
        "INSERT INTO ops.audit_event
          (id, actor, action, subject_kind, subject_id, detail)
         VALUES ($1, 'ui', 'manual_match_edit', 'match', $2, '{}'::jsonb)",
    )
    .bind(Uuid::now_v7())
    .bind(match_id)
    .execute(&pool)
    .await
    .unwrap();
    let app = router(app_state(pool));

    let (status, _) = call(&app, "GET", "/v1/ops/audit", Some("read-test")).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);

    let (status, body) = call(
        &app,
        "GET",
        &format!("/v1/ops/audit?subject_kind=match&subject_id={match_id}"),
        Some("ops-test"),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["count"], 1);
    assert_eq!(body["entries"][0]["action"], "manual_match_edit");

    let (status, _) = call(&app, "GET", "/v1/ops/audit?limit=0", Some("ops-test")).await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
}

async fn post_resolve(
    app: &Router,
    issue_id: Uuid,
    token: &str,
    key: Option<&str>,
    body: Value,
) -> (StatusCode, Value) {
    let mut builder = Request::builder()
        .method("POST")
        .uri(format!("/v1/issue/{issue_id}/resolve"))
        .header(header::AUTHORIZATION, format!("Bearer {token}"))
        .header(header::CONTENT_TYPE, "application/json");
    if let Some(key) = key {
        builder = builder.header("idempotency-key", key);
    }
    let response = app
        .clone()
        .oneshot(builder.body(Body::from(body.to_string())).unwrap())
        .await
        .unwrap();
    let status = response.status();
    let bytes = response.into_body().collect().await.unwrap().to_bytes();
    let value = serde_json::from_slice(&bytes).unwrap_or(Value::Null);
    (status, value)
}

#[tokio::test]
async fn resolving_an_issue_is_ops_only_idempotent_and_audited() {
    let pool = test_pool().await;
    let (match_id, _) = seed_min_match(&pool).await;
    let issue_id = football_storage::repositories::issue::upsert_seen(
        &pool,
        &NewIssue {
            subject_kind: IssueSubjectKind::Match,
            subject_id: match_id,
            code: IssueCode::OpenPast,
            severity: IssueSeverity::Warning,
            source: IssueSource::Integrity,
            detail: json!({}),
        },
    )
    .await
    .unwrap();
    let issue2_id = football_storage::repositories::issue::upsert_seen(
        &pool,
        &NewIssue {
            subject_kind: IssueSubjectKind::Match,
            subject_id: match_id,
            code: IssueCode::MissingOdds,
            severity: IssueSeverity::Warning,
            source: IssueSource::Integrity,
            detail: json!({}),
        },
    )
    .await
    .unwrap();
    let app = router(app_state(pool.clone()));

    let (status, _) = post_resolve(
        &app,
        issue_id,
        "read-test",
        Some("key-read"),
        json!({ "reason": "olvasó token nem írhat" }),
    )
    .await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);

    let (status, _) = post_resolve(
        &app,
        issue_id,
        "ops-test",
        None,
        json!({ "reason": "hiányzó kulcs" }),
    )
    .await;
    assert_eq!(
        status,
        StatusCode::BAD_REQUEST,
        "az Idempotency-Key kötelező"
    );

    let (status, _) = post_resolve(
        &app,
        issue_id,
        "ops-test",
        Some("key-empty-reason"),
        json!({ "reason": "   " }),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST, "az indoklás kötelező");

    let (status, body) = post_resolve(
        &app,
        issue_id,
        "ops-test",
        Some("key-resolve-1"),
        json!({ "reason": "  az idővonalról ellenőrizve  " }),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["resolved"], true);
    assert_eq!(body["changed"], true);
    assert_eq!(body["reused"], false);
    let audit_id = body["audit_id"]
        .as_str()
        .expect("audit_id kötelező")
        .to_owned();
    assert_eq!(body["subject_kind"], "match");
    assert_eq!(body["subject_id"], match_id.to_string());
    assert!(body["resolved_at"].is_string());

    let resolved_at: Option<chrono::DateTime<chrono::Utc>> =
        sqlx::query_scalar("SELECT resolved_at FROM ops.issue WHERE id = $1")
            .bind(issue_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert!(resolved_at.is_some(), "a jel megoldott lett");

    let (audit_count, actor, detail): (i64, String, Value) = sqlx::query_as(
        "SELECT count(*) OVER (), actor, detail FROM ops.audit_event
          WHERE action = 'issue_resolved' AND detail->>'issue_id' = $1",
    )
    .bind(issue_id.to_string())
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(audit_count, 1);
    assert_eq!(actor, "ops", "az actor a hitelesített tokenből származik");
    assert_eq!(detail["reason"], "az idővonalról ellenőrizve");
    assert_eq!(detail["code"], "open_past");
    assert_eq!(detail["idempotency_key"], "key-resolve-1");
    assert!(
        detail["payload_hash"]
            .as_str()
            .is_some_and(|h| h.len() == 64)
    );
    let stored_audit_id: Uuid =
        sqlx::query_scalar("SELECT id FROM ops.audit_event WHERE action = 'issue_resolved'")
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(audit_id, stored_audit_id.to_string());

    // Ugyanaz a kulcs és payload: reused, nem történik újabb írás.
    let (status, replay) = post_resolve(
        &app,
        issue_id,
        "ops-test",
        Some("key-resolve-1"),
        json!({ "reason": "az idővonalról ellenőrizve" }),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(replay["resolved"], true);
    assert_eq!(replay["reused"], true);
    assert_eq!(replay["changed"], false);
    assert_eq!(replay["audit_id"], audit_id);
    let audit_rows: i64 =
        sqlx::query_scalar("SELECT count(*) FROM ops.audit_event WHERE action = 'issue_resolved'")
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(audit_rows, 1, "ismétlés nem ír új auditot");

    // Ugyanaz a kulcs más indoklással: elutasítva, nem reused.
    let (status, conflict) = post_resolve(
        &app,
        issue_id,
        "ops-test",
        Some("key-resolve-1"),
        json!({ "reason": "más indoklás" }),
    )
    .await;
    assert_eq!(status, StatusCode::CONFLICT);
    assert_eq!(conflict["code"], "IDEMPOTENCY_CONFLICT");

    // Ugyanaz a kulcs másik jelre: szintén ütközés.
    let (status, conflict) = post_resolve(
        &app,
        issue2_id,
        "ops-test",
        Some("key-resolve-1"),
        json!({ "reason": "az idővonalról ellenőrizve" }),
    )
    .await;
    assert_eq!(status, StatusCode::CONFLICT);
    assert_eq!(conflict["code"], "IDEMPOTENCY_CONFLICT");

    // Más kulcs a már megoldott jelre: idempotens, nem ír új auditot.
    let (status, already) = post_resolve(
        &app,
        issue_id,
        "ops-test",
        Some("key-resolve-2"),
        json!({ "reason": "még egyszer" }),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(already["resolved"], true);
    assert_eq!(already["reused"], true);
    assert_eq!(already["changed"], false);
    assert_eq!(already["audit_id"], audit_id);
    let audit_rows: i64 =
        sqlx::query_scalar("SELECT count(*) FROM ops.audit_event WHERE action = 'issue_resolved'")
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(audit_rows, 1);

    let (status, _) = post_resolve(
        &app,
        Uuid::parse_str("00000000-0000-0000-0000-000000000009").unwrap(),
        "ops-test",
        Some("key-missing-issue"),
        json!({ "reason": "nincs ilyen jel" }),
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}

/// Ha az audit írása meghiúsul, a hiányjel lezárása sem commitolódhat.
#[tokio::test]
async fn resolve_rolls_back_issue_update_when_audit_insert_fails() {
    let pool = test_pool().await;
    let (match_id, _) = seed_min_match(&pool).await;
    let issue_id = football_storage::repositories::issue::upsert_seen(
        &pool,
        &NewIssue {
            subject_kind: IssueSubjectKind::Match,
            subject_id: match_id,
            code: IssueCode::OpenPast,
            severity: IssueSeverity::Warning,
            source: IssueSource::Integrity,
            detail: json!({}),
        },
    )
    .await
    .unwrap();
    sqlx::query(
        "CREATE OR REPLACE FUNCTION public.test_fail_issue_audit() RETURNS trigger AS $$
         BEGIN RAISE EXCEPTION 'forced audit failure'; END; $$ LANGUAGE plpgsql",
    )
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query(
        "CREATE TRIGGER test_fail_issue_audit_trigger
           BEFORE INSERT ON ops.audit_event
           FOR EACH ROW EXECUTE FUNCTION public.test_fail_issue_audit()",
    )
    .execute(&pool)
    .await
    .unwrap();

    let app = router(app_state(pool.clone()));
    let (status, _) = post_resolve(
        &app,
        issue_id,
        "ops-test",
        Some("key-forced-rollback"),
        json!({ "reason": "kényszerített audit-hiba" }),
    )
    .await;

    sqlx::query("DROP TRIGGER IF EXISTS test_fail_issue_audit_trigger ON ops.audit_event")
        .execute(&pool)
        .await
        .unwrap();
    sqlx::query("DROP FUNCTION IF EXISTS public.test_fail_issue_audit()")
        .execute(&pool)
        .await
        .unwrap();

    assert_eq!(status, StatusCode::INTERNAL_SERVER_ERROR);
    let resolved_at: Option<chrono::DateTime<chrono::Utc>> =
        sqlx::query_scalar("SELECT resolved_at FROM ops.issue WHERE id = $1")
            .bind(issue_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert!(
        resolved_at.is_none(),
        "audit-hiba esetén a resolved_at sem frissülhetett"
    );
    let audit_rows: i64 = sqlx::query_scalar("SELECT count(*) FROM ops.audit_event")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(audit_rows, 0);
}
