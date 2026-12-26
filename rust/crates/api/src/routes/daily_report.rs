//! `GET /v1/report/daily/{date}` — napi részletes áttekintő JSON-ban.
//! Read-only; a HTML-fájlt nem ez a végpont írja (worker/CLI feladata).

use axum::Json;
use axum::extract::{Path, State};
use axum::http::HeaderMap;
use chrono::NaiveDate;
use football_storage::repositories::daily_report::{DailyReport, fetch_daily_report};

use crate::AppState;
use crate::auth::{Scope, authorize};
use crate::error::{ApiError, AppError};

#[utoipa::path(
    get,
    path = "/v1/report/daily/{date}",
    tag = "nap",
    summary = "Napi részletes áttekintő: összes meccs + piacok oddsal, modell- és Forebet-%-kal, Átlag % szerint",
    params(
        ("date" = String, Path, description = "Naptári nap YYYY-MM-DD (Europe/Budapest)")
    ),
    responses(
        (status = 200, body = DailyReport),
        (status = 400, body = ApiError),
        (status = 401, body = ApiError),
        (status = 500, body = ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn daily_report(
    State(state): State<AppState>,
    headers: HeaderMap,
    Path(date): Path<String>,
) -> Result<Json<DailyReport>, AppError> {
    authorize(&headers, Scope::Read, &state.read_token, &state.ops_token)?;
    let date = NaiveDate::parse_from_str(&date, "%Y-%m-%d")
        .map_err(|_| AppError::bad_request("A dátum formátuma YYYY-MM-DD legyen."))?;
    let report = fetch_daily_report(&state.pool, date).await.map_err(|e| {
        tracing::error!(error=%e, %date, "napi részletes áttekintő lekérdezése");
        AppError::internal("A napi áttekintő lekérdezése sikertelen.")
    })?;
    Ok(Json(report))
}
