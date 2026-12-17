//! S168 — az új hiány-/jegyzet-/történet-végpontok jogosultsági és
//! szerződés-tesztei. A `test_pool()` miatt `--test-threads=1` kötelező.

use axum::{
    Router,
    body::Body,
    http::{Request, StatusCode, header},
};
use football_api::{AppState, router};
use football_storage::repositories::issue::NewIssue;
use football_storage::test_support::{seed_min_match, test_pool};
use http_body_util::BodyExt;
use serde_json::{Value, json};
use tower::ServiceExt;
use uuid::Uuid;

use football_domain::ops::{IssueCode, IssueSeverity, IssueSource, IssueSubjectKind};

fn app_state(pool: sqlx::PgPool) -> AppState {
    AppState {
        pool,
        read_token: "read-test".into(),
        ops_token: "ops-test".into(),
        data_dir: std::env::temp_dir(),
    }
}

async fn call(
    app: &Router,
    method: &str,
    uri: &str,
    token: Option<&str>,
    body: Value,
) -> (StatusCode, Value) {
    let mut builder = Request::builder().method(method).uri(uri);
    if let Some(token) = token {
        builder = builder.header(header::AUTHORIZATION, format!("Bearer {token}"));
    }
    let response = app
        .clone()
        .oneshot(
            builder
                .header(header::CONTENT_TYPE, "application/json")
                .body(Body::from(body.to_string()))
                .unwrap(),
        )
        .await
        .unwrap();
    let status = response.status();
    let bytes = response.into_body().collect().await.unwrap().to_bytes();
    let value = if bytes.is_empty() {
        Value::Null
    } else {
        serde_json::from_slice(&bytes).unwrap_or(Value::Null)
    };
    (status, value)
}

#[tokio::test]
async fn issues_are_readable_with_read_token_and_validated() {
    let pool = test_pool().await;
    let (match_id, _) = seed_min_match(&pool).await;
    football_storage::repositories::issue::upsert_seen(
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
    let app = router(app_state(pool));

    let (status, _) = call(&app, "GET", "/v1/issues", None, Value::Null).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);

    let (status, body) = call(&app, "GET", "/v1/issues", Some("read-test"), Value::Null).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["count"], 1);
    assert_eq!(body["total"], 1);
    assert_eq!(body["issues"][0]["code"], "missing_odds");
    assert_eq!(body["issues"][0]["source"], "integrity");

    let (status, body) = call(
        &app,
        "GET",
        "/v1/issues?limit=1&offset=0",
        Some("read-test"),
        Value::Null,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["count"], 1);
    assert_eq!(body["total"], 1);

    let (status, body) = call(
        &app,
        "GET",
        "/v1/issues?scope=day&date=2026-11-14",
        Some("read-test"),
        Value::Null,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["count"], 1);

    for uri in [
        "/v1/issues?scope=day",
        "/v1/issues?scope=day&date=2026-11-14T18:00",
        "/v1/issues?scope=evil",
        "/v1/issues?code=not_a_gap",
        "/v1/issues?severity=blocker",
    ] {
        let (status, body) = call(&app, "GET", uri, Some("read-test"), Value::Null).await;
        assert_eq!(status, StatusCode::BAD_REQUEST, "hibás kérés: {uri}");
        assert_eq!(body["code"], "BAD_REQUEST");
    }

    // S188: a missing_result mostantól érvényes kód; a szűrő elfogadja.
    let (status, _) = call(
        &app,
        "GET",
        "/v1/issues?code=missing_result",
        Some("read-test"),
        Value::Null,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
}

#[tokio::test]
async fn notes_require_ops_token_and_every_write_is_audited() {
    let pool = test_pool().await;
    let (match_id, _) = seed_min_match(&pool).await;
    let app = router(app_state(pool.clone()));
    let uri = format!("/v1/match/{match_id}/notes");

    let (status, _) = call(
        &app,
        "POST",
        &uri,
        Some("read-test"),
        json!({ "author": "ui", "body": "ok", "kind": "info" }),
    )
    .await;
    assert_eq!(status, StatusCode::UNAUTHORIZED, "read token nem írhat");

    for payload in [
        json!({ "author": "valaki", "body": "ok", "kind": "info" }),
        json!({ "author": "ui", "body": "  ", "kind": "info" }),
        json!({ "author": "ui", "body": "ok", "kind": "done" }),
    ] {
        let (status, _) = call(&app, "POST", &uri, Some("ops-test"), payload).await;
        assert_eq!(status, StatusCode::BAD_REQUEST);
    }

    let (status, created) = call(
        &app,
        "POST",
        &uri,
        Some("ops-test"),
        json!({ "author": "agent:lead", "body": "Nincs odds a forrásban.", "kind": "problem" }),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED);
    assert_eq!(created["author"], "agent:lead");
    let note_id = created["id"].as_str().unwrap();

    let (status, listed) = call(&app, "GET", &uri, Some("read-test"), Value::Null).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(listed["notes"].as_array().unwrap().len(), 1);

    let (status, edited) = call(
        &app,
        "PATCH",
        &format!("/v1/note/{note_id}"),
        Some("ops-test"),
        json!({ "body": "Az odds megjött.", "kind": "fix", "resolved": true }),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(edited["body"], "Az odds megjött.");
    assert_eq!(edited["kind"], "fix");
    assert!(!edited["resolved_at"].is_null());

    let (status, _) = call(
        &app,
        "PATCH",
        "/v1/note/00000000-0000-0000-0000-000000000009",
        Some("ops-test"),
        json!({ "body": "nem létezik" }),
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND);

    let actions: Vec<String> = sqlx::query_scalar(
        "SELECT action FROM ops.audit_event
          WHERE subject_kind = 'match' AND subject_id = $1 ORDER BY created_at",
    )
    .bind(match_id)
    .fetch_all(&pool)
    .await
    .unwrap();
    assert_eq!(actions, vec!["note_added", "note_edited"]);
}

#[tokio::test]
async fn history_is_read_only_and_rejects_bad_input() {
    let pool = test_pool().await;
    let (match_id, _) = seed_min_match(&pool).await;
    sqlx::query(
        "INSERT INTO ops.audit_event
           (id, actor, action, subject_kind, subject_id, detail)
         VALUES ($1, 'ui', 'manual_match_edit', 'match', $2, $3)",
    )
    .bind(Uuid::now_v7())
    .bind(match_id)
    .bind(json!({ "before": { "status": "scheduled" }, "after": { "status": "finished" } }))
    .execute(&pool)
    .await
    .unwrap();
    let app = router(app_state(pool));
    let uri = format!("/v1/match/{match_id}/history");

    let (status, _) = call(&app, "GET", &uri, None, Value::Null).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);

    let (status, body) = call(&app, "GET", &uri, Some("read-test"), Value::Null).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["entries"].as_array().unwrap().len(), 1);
    assert_eq!(body["entries"][0]["action"], "manual_match_edit");
    assert_eq!(body["entries"][0]["before"]["status"], "scheduled");

    let (status, _) = call(
        &app,
        "GET",
        "/v1/match/00000000-0000-0000-0000-000000000009/history",
        Some("read-test"),
        Value::Null,
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND);

    for uri in [format!("{uri}?limit=0"), format!("{uri}?limit=201")] {
        let (status, _) = call(&app, "GET", &uri, Some("read-test"), Value::Null).await;
        assert_eq!(status, StatusCode::BAD_REQUEST);
    }
}
#[tokio::test]
async fn issues_support_cursor_facets_subject_label_search_and_size_cap() {
    let pool = test_pool().await;
    let (match_id, _) = seed_min_match(&pool).await;
    let app = router(app_state(pool.clone()));

    let ids = [
        "11111111-1111-1111-1111-111111111111",
        "22222222-2222-2222-2222-222222222222",
        "33333333-3333-3333-3333-333333333333",
        "44444444-4444-4444-4444-444444444444",
    ];
    let rows = [
        (
            ids[0],
            "match",
            match_id,
            "missing_odds",
            "warning",
            json!({"source": "research"}),
            "2026-11-20T10:00:00Z",
            "2026-11-20T12:00:00Z",
            None,
            "daily-check",
        ),
        (
            ids[1],
            "match",
            match_id,
            "missing_logo",
            "info",
            json!({}),
            "2026-11-20T09:00:00Z",
            "2026-11-20T11:00:00Z",
            None,
            "integrity",
        ),
        (
            ids[2],
            "match",
            match_id,
            "duplicate_suspect",
            "hard",
            json!({}),
            "2026-11-20T08:00:00Z",
            "2026-11-20T09:00:00Z",
            None,
            "daily-check",
        ),
        (
            ids[3],
            "team",
            Uuid::nil(),
            "identity_review",
            "info",
            json!({}),
            "2026-11-20T07:00:00Z",
            "2026-11-20T08:00:00Z",
            Some("2026-11-20T12:30:00Z"),
            "integrity",
        ),
    ];
    for (id, kind, subject, code, severity, detail, first, last, resolved, source) in rows {
        sqlx::query(
            "INSERT INTO ops.issue
               (id, subject_kind, subject_id, code, severity, detail, source,
                first_seen_at, last_seen_at, resolved_at)
             VALUES ($1,$2,$3,$4,$5,$6,$7,$8::timestamptz,$9::timestamptz,$10::timestamptz)",
        )
        .bind(Uuid::parse_str(id).unwrap())
        .bind(kind)
        .bind(subject)
        .bind(code)
        .bind(severity)
        .bind(detail)
        .bind(source)
        .bind(first)
        .bind(last)
        .bind(resolved)
        .execute(&pool)
        .await
        .unwrap();
    }

    // Emberi tárgynév a joinból, total a cursor előtt.
    let (status, page1) = call(
        &app,
        "GET",
        "/v1/issues?limit=1",
        Some("read-test"),
        Value::Null,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(page1["count"], 1);
    assert_eq!(page1["total"], 4);
    assert_eq!(page1["has_more"], true);
    let label = page1["issues"][0]["subject_label"].as_str().unwrap();
    assert_eq!(label, "Újpest – Győr · NB I · 2026-11-14 19:00 · scheduled");
    let cursor1 = page1["next_cursor"].as_str().unwrap().to_owned();

    // A cursor determinisztikus, nem ismétel és a total nem zsugorodik.
    let (status, page2) = call(
        &app,
        "GET",
        &format!("/v1/issues?limit=1&cursor={cursor1}"),
        Some("read-test"),
        Value::Null,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(page2["total"], 4);
    assert_eq!(page2["count"], 1);
    assert_ne!(page2["issues"][0]["id"], page1["issues"][0]["id"]);
    let cursor2 = page2["next_cursor"].as_str().unwrap().to_owned();
    let (status, page3) = call(
        &app,
        "GET",
        &format!("/v1/issues?limit=1&cursor={cursor2}"),
        Some("read-test"),
        Value::Null,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_ne!(page3["issues"][0]["id"], page1["issues"][0]["id"]);
    assert_ne!(page3["issues"][0]["id"], page2["issues"][0]["id"]);

    // Facetek: kód/súlyosság/forrás szerint, a kód-szűrő előtti képletből.
    let (status, all) = call(
        &app,
        "GET",
        "/v1/issues?code=missing_odds",
        Some("read-test"),
        Value::Null,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(all["count"], 1);
    assert_eq!(all["total"], 1);
    assert_eq!(all["facets"]["by_code"].as_array().unwrap().len(), 4);
    let severity_warning = all["facets"]["by_severity"]
        .as_array()
        .unwrap()
        .iter()
        .find(|f| f["key"] == "warning")
        .unwrap();
    assert_eq!(severity_warning["count"], 1);

    // open_only kizárja a megoldottat; a keresés a tárgy nevére illeszkedik.
    let (status, open) = call(
        &app,
        "GET",
        "/v1/issues?open_only=true",
        Some("read-test"),
        Value::Null,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(open["total"], 3);
    let (status, found) = call(
        &app,
        "GET",
        "/v1/issues?q=Gy%C5%91r&open_only=true",
        Some("read-test"),
        Value::Null,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(found["total"], 3);

    // Súlyosság szerinti rendezés: hard -> warning -> info.
    let (status, sorted) = call(
        &app,
        "GET",
        "/v1/issues?sort=severity&open_only=true",
        Some("read-test"),
        Value::Null,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(sorted["issues"][0]["severity"], "hard");
    assert_eq!(sorted["issues"][1]["severity"], "warning");

    // Hibás cursor 400.
    let (status, _) = call(
        &app,
        "GET",
        "/v1/issues?cursor=rossz",
        Some("read-test"),
        Value::Null,
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);

    // 128 KB-os válaszkeret: 150 hosszú sor kérése is legfeljebb 128 KB.
    let big_detail = json!({ "note": "x".repeat(1024) });
    for _ in 0..150 {
        sqlx::query(
            "INSERT INTO ops.issue
               (id, subject_kind, subject_id, code, severity, detail, source,
                first_seen_at, last_seen_at)
             VALUES ($1,'match',$2,'missing_odds','warning',$3,'daily-check',now(),now())",
        )
        .bind(Uuid::now_v7())
        .bind(Uuid::now_v7())
        .bind(&big_detail)
        .execute(&pool)
        .await
        .unwrap();
    }
    let (status, capped) = call(
        &app,
        "GET",
        "/v1/issues?limit=200",
        Some("read-test"),
        Value::Null,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(capped["has_more"], true);
    assert!(capped["next_cursor"].is_string());
    let serialized = serde_json::to_vec(&capped).unwrap();
    assert!(
        serialized.len() <= 128 * 1024,
        "a válasz {} byte, meghaladja a 128 KB-ot",
        serialized.len()
    );
    assert!(capped["count"].as_u64().unwrap() >= 1);
}
