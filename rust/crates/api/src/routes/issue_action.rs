//! `POST /v1/issue/{id}/resolve` — hiányjel megoldottnak jelölése (ops token).
//!
//! Kötelező indoklás és `Idempotency-Key` fejléc; a változás, az audit-esemény
//! és az integritás-cache érvénytelenítése egyetlen tranzakcióban commitol.
//! A jel megmarad az idővonalban; csak a `resolved_at` töltődik ki.

use axum::{
    Json,
    extract::{Path, State},
    http::HeaderMap,
};
use chrono::{DateTime, Utc};
use football_storage::repositories::issue::{
    self, ResolveIssueError, ResolveIssueInput, ResolveIssueOutcome,
};
use serde::{Deserialize, Serialize};
use utoipa::ToSchema;
use uuid::Uuid;

use crate::{
    AppState,
    auth::{Scope, authorize},
    error::{ApiError, AppError},
};

const REASON_MAX_CHARS: usize = 1000;
const IDEMPOTENCY_KEY_MAX_CHARS: usize = 200;

#[derive(Debug, Deserialize, ToSchema)]
pub struct ResolveRequest {
    /// Kötelező indoklás; az audit-eseménybe és a válaszba is bekerül.
    pub reason: String,
}

#[derive(Debug, Serialize, ToSchema)]
pub struct ResolveResponse {
    pub issue_id: Uuid,
    pub resolved: bool,
    /// Igaz, ha ez a hívás ténylegesen lezárta a jelet.
    pub changed: bool,
    /// Igaz, ha a kérés ismétlés vagy a jel már korábban megoldott volt.
    pub reused: bool,
    /// A lezárást rögzítő audit-esemény azonosítója (ha van ilyen).
    pub audit_id: Option<Uuid>,
    pub resolved_at: DateTime<Utc>,
    pub subject_kind: String,
    pub subject_id: Uuid,
}

fn idempotency_key(headers: &HeaderMap) -> Result<String, AppError> {
    let raw = headers
        .get("idempotency-key")
        .and_then(|value| value.to_str().ok())
        .map(str::trim)
        .filter(|value| !value.is_empty())
        .ok_or_else(|| AppError::bad_request("Az Idempotency-Key fejléc kötelező."))?;
    if raw.chars().count() > IDEMPOTENCY_KEY_MAX_CHARS {
        return Err(AppError::bad_request(format!(
            "Az Idempotency-Key legfeljebb {IDEMPOTENCY_KEY_MAX_CHARS} karakter lehet."
        )));
    }
    if raw.chars().any(char::is_control) {
        return Err(AppError::bad_request(
            "Az Idempotency-Key nem tartalmazhat vezérlőkaraktert.",
        ));
    }
    Ok(raw.to_owned())
}

#[utoipa::path(
    post,
    path = "/v1/issue/{id}/resolve",
    tag = "hiány",
    summary = "Hiányjel lezárása (ops token, auditált, idempotens)",
    params(
        ("id" = String, Path, description = "Hiány UUID"),
        ("Idempotency-Key" = String, Header, description = "Kötelező kéréskulcs (max 200 karakter)")
    ),
    request_body = ResolveRequest,
    responses(
        (status = 200, body = ResolveResponse),
        (status = 400, body = ApiError),
        (status = 401, body = ApiError),
        (status = 404, body = ApiError),
        (status = 409, body = ApiError),
        (status = 422, body = ApiError),
        (status = 500, body = ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn resolve_issue(
    State(state): State<AppState>,
    headers: HeaderMap,
    Path(id): Path<String>,
    Json(body): Json<ResolveRequest>,
) -> Result<Json<ResolveResponse>, AppError> {
    let principal = authorize(&headers, Scope::Ops, &state.read_token, &state.ops_token)?;
    let issue_id =
        Uuid::parse_str(&id).map_err(|_| AppError::bad_request("Érvénytelen jel-azonosító."))?;
    let key = idempotency_key(&headers)?;
    let reason = body.reason.trim();
    if reason.is_empty() {
        return Err(AppError::bad_request("A megoldás indoklása kötelező."));
    }
    if reason.chars().count() > REASON_MAX_CHARS {
        return Err(AppError::bad_request(format!(
            "Az indoklás legfeljebb {REASON_MAX_CHARS} karakter lehet."
        )));
    }

    let outcome = issue::resolve_with_audit(
        &state.pool,
        ResolveIssueInput {
            issue_id,
            actor: principal.actor(),
            reason,
            idempotency_key: &key,
        },
    )
    .await
    .map_err(|error| match error {
        ResolveIssueError::NotFound(_) => AppError::not_found("A hiányjel nem található."),
        ResolveIssueError::IdempotencyConflict => AppError::conflict_with_code(
            "IDEMPOTENCY_CONFLICT",
            "Ez az Idempotency-Key már más kéréssel vagy indoklással volt használva.",
        ),
        ResolveIssueError::Other(error) => {
            tracing::error!(error = %error, %issue_id, "hiányjel lezárása sikertelen");
            AppError::internal("A hiányjel lezárása sikertelen.")
        }
    })?;

    Ok(Json(resolve_response(outcome)))
}

fn resolve_response(outcome: ResolveIssueOutcome) -> ResolveResponse {
    ResolveResponse {
        issue_id: outcome.issue_id,
        resolved: outcome.resolved,
        changed: outcome.changed,
        reused: outcome.reused,
        audit_id: outcome.audit_id,
        resolved_at: outcome.resolved_at,
        subject_kind: outcome.subject_kind,
        subject_id: outcome.subject_id,
    }
}
