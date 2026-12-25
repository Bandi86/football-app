//! `GET /v1/ops/forebet-audit` — a Forebet-adatok napi illeszkedési naplója
//! és a nyitott problémák (ops token).
//!
//! A `ops.forebet_alignment_log` táblából olvas (amit a worker napi auditja
//! és a `footballctl forebet-audit --apply` ír), plusz a még függő forebet
//! review-kat adja vissza. Ha a kért napra még nincs napló, üres listát ad.

use axum::Json;
use axum::extract::{Query, State};
use axum::http::HeaderMap;
use chrono::{NaiveDate, Utc};
use serde::{Deserialize, Serialize};

use crate::AppState;
use crate::auth::{Scope, authorize};
use crate::error::{ApiError, AppError};

#[derive(Debug, Deserialize)]
pub struct ForebetAuditQuery {
    pub date: Option<NaiveDate>,
}

#[derive(Debug, Serialize, utoipa::ToSchema)]
pub struct ForebetAuditResponse {
    pub date: NaiveDate,
    pub logged: bool,
    pub total: i64,
    pub problem_rows: i64,
    pub problems: Vec<football_storage::repositories::forebet_audit::AlignmentRow>,
    pub pending_reviews: Vec<football_storage::repositories::forebet_audit::PendingForebetReview>,
}

#[utoipa::path(
    get,
    path = "/v1/ops/forebet-audit",
    tag = "ops",
    summary = "Forebet-adatok illeszkedési naplója és problémái (ops token)",
    params(
        ("date" = Option<NaiveDate>, Query, description = "Naplózott nap (UTC), alap: ma")
    ),
    responses(
        (status = 200, body = ForebetAuditResponse),
        (status = 401, body = ApiError),
        (status = 500, body = ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn forebet_audit(
    State(state): State<AppState>,
    headers: HeaderMap,
    Query(query): Query<ForebetAuditQuery>,
) -> Result<Json<ForebetAuditResponse>, AppError> {
    authorize(&headers, Scope::Ops, &state.read_token, &state.ops_token)?;
    let date = query.date.unwrap_or_else(|| Utc::now().date_naive());
    let (rows, pending) =
        football_storage::repositories::forebet_audit::stored_day(&state.pool, date)
            .await
            .map_err(|error| {
                tracing::error!(error = %error, "forebet illeszkedés lekérdezése");
                AppError::internal("A forebet illeszkedési napló lekérdezése sikertelen.")
            })?;
    let problems: Vec<_> = rows
        .iter()
        .filter(|row| !row.problems.is_empty())
        .cloned()
        .collect();
    Ok(Json(ForebetAuditResponse {
        date,
        logged: !rows.is_empty(),
        total: rows.len() as i64,
        problem_rows: problems.len() as i64,
        problems,
        pending_reviews: pending,
    }))
}
