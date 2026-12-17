//! `GET /v1/ops/audit` — globális, időrendi audit-feed (Ops scope).
//!
//! Cursor-alapú (keyset) lapozás, actor/action/tárgy/időszűrés és allowlistelt
//! `detail`; a teljes találatszám a `total` mezőben jön.

use axum::{
    Json,
    extract::{Query, State},
    http::HeaderMap,
};
use chrono::{DateTime, Utc};
use football_storage::repositories::ops_audit::{AuditCursor, AuditEntryRow, AuditFilter};
use serde::{Deserialize, Serialize};
use utoipa::ToSchema;
use uuid::Uuid;

use crate::{
    AppState,
    auth::{Scope, authorize},
    error::{ApiError, AppError},
};

const FILTER_TEXT_MAX_CHARS: usize = 120;

#[derive(Debug, Deserialize)]
pub struct AuditQuery {
    /// Legfrissebb események száma (1–200, alap 50).
    #[serde(default = "default_limit")]
    pub limit: i64,
    pub subject_kind: Option<String>,
    pub subject_id: Option<Uuid>,
    /// Actor szerinti pontos szűrő (pl. ops, ui, detect).
    pub actor: Option<String>,
    /// Action szerinti pontos szűrő (pl. issue_resolved).
    pub action: Option<String>,
    /// Alsó időkorlát (RFC 3339, befoglaló).
    pub from: Option<String>,
    /// Felső időkorlát (RFC 3339, befoglaló).
    pub to: Option<String>,
    /// Előző oldal `next_cursor` értéke.
    pub cursor: Option<String>,
}

fn default_limit() -> i64 {
    50
}

#[derive(Debug, Serialize, ToSchema)]
pub struct AuditResponse {
    pub entries: Vec<AuditEntryRow>,
    pub count: usize,
    /// A szűrésnek megfelelő összes esemény a lapméret és cursor előtt.
    pub total: i64,
    pub has_more: bool,
    pub next_cursor: Option<String>,
    pub as_of: DateTime<Utc>,
}

fn filter_text(raw: Option<String>, name: &str) -> Result<Option<String>, AppError> {
    match raw {
        None => Ok(None),
        Some(value) => {
            let trimmed = value.trim();
            if trimmed.is_empty() {
                Ok(None)
            } else if trimmed.chars().count() > FILTER_TEXT_MAX_CHARS {
                Err(AppError::bad_request(format!(
                    "A(z) {name} szűrő legfeljebb {FILTER_TEXT_MAX_CHARS} karakter lehet."
                )))
            } else {
                Ok(Some(trimmed.to_owned()))
            }
        }
    }
}

fn parse_time(raw: Option<String>, name: &str) -> Result<Option<DateTime<Utc>>, AppError> {
    match raw {
        None => Ok(None),
        Some(value) if value.trim().is_empty() => Ok(None),
        Some(value) => DateTime::parse_from_rfc3339(value.trim())
            .map(|parsed| Some(parsed.with_timezone(&Utc)))
            .map_err(|_| {
                AppError::bad_request(format!(
                    "A(z) {name} időpont formátuma RFC 3339 legyen (pl. 2026-11-20T12:00:00Z)."
                ))
            }),
    }
}

#[utoipa::path(
    get,
    path = "/v1/ops/audit",
    tag = "ops",
    summary = "Globális audit-események időrendben, cursor-lapozással (ops token)",
    params(
        ("limit" = Option<i64>, Query, description = "1–200, alap 50"),
        ("subject_kind" = Option<String>, Query, description = "match|team|competition|day"),
        ("subject_id" = Option<Uuid>, Query, description = "Tárgy UUID"),
        ("actor" = Option<String>, Query, description = "Actor pontos szűrő"),
        ("action" = Option<String>, Query, description = "Action pontos szűrő"),
        ("from" = Option<String>, Query, description = "Alsó időkorlát (RFC 3339)"),
        ("to" = Option<String>, Query, description = "Felső időkorlát (RFC 3339)"),
        ("cursor" = Option<String>, Query, description = "Előző oldal next_cursor értéke")
    ),
    responses(
        (status = 200, body = AuditResponse),
        (status = 400, body = ApiError),
        (status = 401, body = ApiError),
        (status = 500, body = ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn audit(
    State(state): State<AppState>,
    headers: HeaderMap,
    Query(query): Query<AuditQuery>,
) -> Result<Json<AuditResponse>, AppError> {
    authorize(&headers, Scope::Ops, &state.read_token, &state.ops_token)?;
    if !(1..=200).contains(&query.limit) {
        return Err(AppError::bad_request(
            "A limit értéke 1 és 200 között lehet.",
        ));
    }
    let from = parse_time(query.from, "from")?;
    let to = parse_time(query.to, "to")?;
    if let (Some(from), Some(to)) = (from, to)
        && from > to
    {
        return Err(AppError::bad_request(
            "A kezdő időpont (from) nem lehet későbbi a záró időpontnál (to).",
        ));
    }
    let cursor = match query.cursor.as_deref().map(str::trim) {
        None | Some("") => None,
        Some(raw) => Some(
            AuditCursor::parse(raw)
                .ok_or_else(|| AppError::bad_request("Érvénytelen audit cursor."))?,
        ),
    };
    let page = football_storage::repositories::ops_audit::list_page(
        &state.pool,
        &AuditFilter {
            limit: query.limit,
            subject_kind: filter_text(query.subject_kind, "subject_kind")?,
            subject_id: query.subject_id,
            actor: filter_text(query.actor, "actor")?,
            action: filter_text(query.action, "action")?,
            from,
            to,
            cursor,
        },
    )
    .await
    .map_err(|err| {
        tracing::error!(error = %err, "audit feed lekérdezése");
        AppError::internal("Az audit-események lekérdezése sikertelen.")
    })?;

    Ok(Json(AuditResponse {
        count: page.entries.len(),
        entries: page.entries,
        total: page.total,
        has_more: page.has_more,
        next_cursor: page.next_cursor,
        as_of: Utc::now(),
    }))
}
