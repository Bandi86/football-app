//! Napi modell-összegzés (2026-12-16, app-reform 3a/2): meccsenkénti
//! legfrissebb 1X2 / O2.5 / BTTS valószínűségek a napi kártyákhoz.

use axum::Json;
use axum::extract::{Path, State};
use axum::http::HeaderMap;
use chrono::NaiveDate;
use football_storage::repositories::day_summary::{DaySummary, fetch_day_summary};

use crate::AppState;
use crate::auth::{Scope, authorize};
use crate::error::{ApiError, AppError};

#[utoipa::path(
    get,
    path = "/v1/day/{date}/summary",
    tag = "nap",
    summary = "Egy nap modell-összegzése meccsenként (1X2, O2.5, BTTS)",
    params(("date" = String, Path, description = "Naptári nap, YYYY-MM-DD")),
    responses(
        (status = 200, body = DaySummary),
        (status = 400, body = ApiError),
        (status = 401, body = ApiError),
        (status = 500, body = ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn day_summary(
    State(state): State<AppState>,
    headers: HeaderMap,
    Path(date): Path<String>,
) -> Result<Json<DaySummary>, AppError> {
    authorize(&headers, Scope::Read, &state.read_token, &state.ops_token)?;
    let date = NaiveDate::parse_from_str(&date, "%Y-%m-%d")
        .map_err(|_| AppError::bad_request("A dátum formátuma YYYY-MM-DD legyen."))?;
    let summary = fetch_day_summary(&state.pool, date, "Europe/Budapest")
        .await
        .map_err(|e| {
            tracing::error!(error=%e, %date, "napi modell-összegzés lekérdezése");
            AppError::internal("A napi modell-összegzés lekérdezése sikertelen.")
        })?;
    Ok(Json(summary))
}
