//! `GET /v1/goal-windows` — a következő órák meccseinek legvalószínűbb
//! gólidő-ablaka. Read-only, `read` scope.

use axum::Json;
use axum::extract::{Query, State};
use axum::http::HeaderMap;
use chrono::{DateTime, Utc};
use football_storage::repositories::goal_windows::{
    DEFAULT_HOURS, DEFAULT_LIMIT, GoalWindowsQuery, GoalWindowsResponse, MAX_HOURS, MAX_LIMIT,
    MIN_HOURS, MIN_LIMIT, fetch_goal_windows,
};
use serde::Deserialize;

use crate::AppState;
use crate::auth::{Scope, authorize};
use crate::error::{ApiError, AppError};

#[derive(Debug, Deserialize)]
pub struct GoalWindowsHttpQuery {
    /// RFC 3339 UTC viszonyítási pillanat; elhagyva a mostani idő.
    pub at: Option<DateTime<Utc>>,
    pub hours: Option<i32>,
    pub limit: Option<i64>,
}

#[utoipa::path(
    get,
    path = "/v1/goal-windows",
    tag = "nap",
    summary = "Gólablakok: a következő órák meccseinek legvalószínűbb 15 perces gólsávja",
    params(
        ("at" = Option<String>, Query, description = "Viszonyítási pillanat RFC 3339 UTC (alap: most)"),
        ("hours" = Option<i32>, Query, description = "Előretekintés órákban (1–48, alap 24)"),
        ("limit" = Option<i64>, Query, description = "Hány meccs kerüljön a listába (1–50, alap 14)")
    ),
    responses(
        (status = 200, body = GoalWindowsResponse),
        (status = 400, body = ApiError),
        (status = 401, body = ApiError),
        (status = 500, body = ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn goal_windows(
    State(state): State<AppState>,
    headers: HeaderMap,
    Query(query): Query<GoalWindowsHttpQuery>,
) -> Result<Json<GoalWindowsResponse>, AppError> {
    authorize(&headers, Scope::Read, &state.read_token, &state.ops_token)?;
    let hours = query.hours.unwrap_or(DEFAULT_HOURS);
    let limit = query.limit.unwrap_or(DEFAULT_LIMIT);
    if !(MIN_HOURS..=MAX_HOURS).contains(&hours) {
        return Err(AppError::bad_request("A hours 1 és 48 között legyen."));
    }
    if !(MIN_LIMIT..=MAX_LIMIT).contains(&limit) {
        return Err(AppError::bad_request("A limit 1 és 50 között legyen."));
    }
    let response = fetch_goal_windows(
        &state.pool,
        &GoalWindowsQuery {
            at: query.at.unwrap_or_else(Utc::now),
            hours,
            limit,
        },
    )
    .await
    .map_err(|e| {
        tracing::error!(error=%e, "gólablakok lekérdezése");
        AppError::internal("A gólablakok lekérdezése sikertelen.")
    })?;
    Ok(Json(response))
}
