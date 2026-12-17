//! U3/A4 — a globális audit feed cursor-lapozása, szűrői és allowlistelt
//! `detail`-je. A tesztek a közös teszt-DB-t használják, ezért a workspace
//! tesztjeit `--test-threads=1`-gyel kell futtatni.

use axum::{
    Router,
    body::Body,
    http::{Request, StatusCode, header},
};
use chrono::{DateTime, TimeZone, Utc};
use football_api::{AppState, router};
use football_storage::test_support::test_pool;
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

async fn get_json(app: &Router, uri: &str, token: &str) -> (StatusCode, Value) {
    let response = app
        .clone()
        .oneshot(
            Request::builder()
                .method("GET")
                .uri(uri)
                .header(header::AUTHORIZATION, format!("Bearer {token}"))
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

#[allow(clippy::too_many_arguments)]
async fn insert_event(
    pool: &sqlx::PgPool,
    id: Uuid,
    actor: &str,
    action: &str,
    subject_kind: &str,
    subject_id: Option<Uuid>,
    detail: Value,
    created_at: DateTime<Utc>,
) {
    sqlx::query(
        "INSERT INTO ops.audit_event
          (id, actor, action, subject_kind, subject_id, detail, created_at)
         VALUES ($1, $2, $3, $4, $5, $6, $7)",
    )
    .bind(id)
    .bind(actor)
    .bind(action)
    .bind(subject_kind)
    .bind(subject_id)
    .bind(detail)
    .bind(created_at)
    .execute(pool)
    .await
    .unwrap();
}

fn at(hour: u32) -> DateTime<Utc> {
    Utc.with_ymd_and_hms(2026, 11, 20, hour, 0, 0)
        .single()
        .unwrap()
}

fn fixed_id(n: u128) -> Uuid {
    Uuid::from_u128(0xaaaa_bbbb_0000_0000_0000_0000_0000_0000 + n)
}

#[tokio::test]
async fn audit_cursor_paginates_without_duplicates_and_reports_total() {
    let pool = test_pool().await;
    for i in 0..5u128 {
        insert_event(
            &pool,
            fixed_id(i + 1),
            "ops",
            "manual_match_edit",
            "match",
            Some(fixed_id(100)),
            json!({ "reason": format!("esemény {i}") }),
            at(10 + i as u32),
        )
        .await;
    }
    let app = router(app_state(pool));

    let (status, body) = get_json(&app, "/v1/ops/audit?limit=2", "ops-test").await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["count"], 2);
    assert_eq!(body["total"], 5);
    assert_eq!(body["has_more"], true);
    assert!(body["as_of"].is_string());
    let cursor1 = body["next_cursor"].as_str().unwrap().to_owned();
    let ids1: Vec<String> = body["entries"]
        .as_array()
        .unwrap()
        .iter()
        .map(|entry| entry["id"].as_str().unwrap().to_owned())
        .collect();
    assert_eq!(ids1[0], fixed_id(5).to_string());
    assert_eq!(ids1[1], fixed_id(4).to_string());

    let (status, body) = get_json(
        &app,
        &format!("/v1/ops/audit?limit=2&cursor={cursor1}"),
        "ops-test",
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["total"], 5);
    assert_eq!(body["has_more"], true);
    let cursor2 = body["next_cursor"].as_str().unwrap().to_owned();
    let ids2: Vec<String> = body["entries"]
        .as_array()
        .unwrap()
        .iter()
        .map(|entry| entry["id"].as_str().unwrap().to_owned())
        .collect();
    assert_eq!(ids2[0], fixed_id(3).to_string());
    assert_eq!(ids2[1], fixed_id(2).to_string());

    let (status, body) = get_json(
        &app,
        &format!("/v1/ops/audit?limit=2&cursor={cursor2}"),
        "ops-test",
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["entries"].as_array().unwrap().len(), 1);
    assert_eq!(body["has_more"], false);
    assert!(body["next_cursor"].is_null());
    assert_eq!(body["entries"][0]["id"], fixed_id(1).to_string());

    let mut all = ids1;
    all.extend(ids2);
    all.push(body["entries"][0]["id"].as_str().unwrap().to_owned());
    let unique: std::collections::HashSet<_> = all.iter().collect();
    assert_eq!(all.len(), 5);
    assert_eq!(unique.len(), 5, "a cursor-oldalak nem ismételnek sort");

    let (status, _) = get_json(&app, "/v1/ops/audit?cursor=nem-cursor", "ops-test").await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    let (status, _) = get_json(&app, "/v1/ops/audit?cursor=v1:abc:def", "ops-test").await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    let (status, _) = get_json(&app, "/v1/ops/audit?limit=0", "ops-test").await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    let (status, _) = get_json(&app, "/v1/ops/audit?limit=201", "ops-test").await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn audit_filters_by_actor_action_time_and_subject() {
    let pool = test_pool().await;
    let subject = fixed_id(500);
    insert_event(
        &pool,
        fixed_id(11),
        "ui",
        "manual_match_edit",
        "match",
        Some(subject),
        json!({ "reason": "első" }),
        at(11),
    )
    .await;
    insert_event(
        &pool,
        fixed_id(12),
        "ops",
        "issue_resolved",
        "match",
        Some(subject),
        json!({ "reason": "második" }),
        at(12),
    )
    .await;
    insert_event(
        &pool,
        fixed_id(13),
        "detect",
        "issues_detected",
        "day",
        None,
        json!({ "rows": 4 }),
        at(13),
    )
    .await;
    let app = router(app_state(pool));

    let (status, body) = get_json(&app, "/v1/ops/audit?actor=ops", "ops-test").await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["count"], 1);
    assert_eq!(body["total"], 1);
    assert_eq!(body["entries"][0]["action"], "issue_resolved");

    let (status, body) = get_json(&app, "/v1/ops/audit?action=manual_match_edit", "ops-test").await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["total"], 1);
    assert_eq!(body["entries"][0]["actor"], "ui");

    let (status, body) = get_json(
        &app,
        "/v1/ops/audit?from=2026-11-20T11:30:00Z&to=2026-11-20T12:30:00Z",
        "ops-test",
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["total"], 1);
    assert_eq!(body["entries"][0]["id"], fixed_id(12).to_string());

    let (status, body) = get_json(
        &app,
        &format!("/v1/ops/audit?subject_kind=match&subject_id={subject}"),
        "ops-test",
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["total"], 2);

    let (status, body) = get_json(
        &app,
        &format!("/v1/ops/audit?subject_kind=match&subject_id={subject}&actor=ui&action=manual_match_edit"),
        "ops-test",
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["total"], 1);
    assert_eq!(body["entries"][0]["id"], fixed_id(11).to_string());

    let (status, _) = get_json(&app, "/v1/ops/audit?from=not-a-time", "ops-test").await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    let (status, _) = get_json(
        &app,
        "/v1/ops/audit?from=2026-11-20T13:00:00Z&to=2026-11-20T12:00:00Z",
        "ops-test",
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn audit_detail_is_allowlisted() {
    let pool = test_pool().await;
    let long_reason = "á".repeat(260);
    insert_event(
        &pool,
        fixed_id(21),
        "ops",
        "issue_resolved",
        "match",
        Some(fixed_id(600)),
        json!({
            "reason": long_reason,
            "note": "ellenőrizve",
            "rows": 12,
            "ok": true,
            "old_row": { "internal": "raw sor" },
            "evidence": ["belső bizonyíték"],
            "secret": "nem kerülhet ki",
            "idempotency_key": "nem publikus kulcs",
            "payload_hash": "hash"
        }),
        at(14),
    )
    .await;
    let app = router(app_state(pool));

    let (status, body) = get_json(&app, "/v1/ops/audit?action=issue_resolved", "ops-test").await;
    assert_eq!(status, StatusCode::OK, "{body}");
    let detail = body["entries"][0]["detail"].as_object().unwrap();
    assert_eq!(detail["reason"].as_str().unwrap().chars().count(), 200);
    assert_eq!(detail["note"], "ellenőrizve");
    assert_eq!(detail["rows"], 12);
    assert_eq!(detail["ok"], true);
    for hidden in [
        "old_row",
        "evidence",
        "secret",
        "idempotency_key",
        "payload_hash",
    ] {
        assert!(
            !detail.contains_key(hidden),
            "a(z) {hidden} kulcs nem kerülhet az allowlistelt detail-be"
        );
    }
}

#[tokio::test]
async fn audit_feed_requires_ops_token() {
    let pool = test_pool().await;
    let app = router(app_state(pool));
    let (status, _) = get_json(&app, "/v1/ops/audit", "read-test").await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
}
