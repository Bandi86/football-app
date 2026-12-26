//! `GET /v1/report/validation/{date}` — napi piac-adatminőségi audit.

use axum::Json;
use axum::extract::{Path, State};
use axum::http::HeaderMap;
use chrono::NaiveDate;
use football_storage::repositories::market_validation::{MarketValidationReport, validate_markets};

use crate::AppState;
use crate::auth::{Scope, authorize};
use crate::error::{ApiError, AppError};

#[utoipa::path(
    get,
    path = "/v1/report/validation/{date}",
    tag = "nap",
    summary = "Piac-adatok minőségi ellenőrzése: modell-összegek, Forebet helyőrzők, odds teljesség, hit-sanity",
    params(
        ("date" = String, Path, description = "Naptári nap YYYY-MM-DD (Europe/Budapest)")
    ),
    responses(
        (status = 200, body = MarketValidationReport),
        (status = 400, body = ApiError),
        (status = 401, body = ApiError),
        (status = 500, body = ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn market_validation(
    State(state): State<AppState>,
    headers: HeaderMap,
    Path(date): Path<String>,
) -> Result<Json<MarketValidationReport>, AppError> {
    authorize(&headers, Scope::Read, &state.read_token, &state.ops_token)?;
    let date = NaiveDate::parse_from_str(&date, "%Y-%m-%d")
        .map_err(|_| AppError::bad_request("A dátum formátuma YYYY-MM-DD legyen."))?;
    let report = validate_markets(&state.pool, date).await.map_err(|e| {
        tracing::error!(error=%e, %date, "piac-validáció lekérdezése");
        AppError::internal("A piac-adatok ellenőrzése sikertelen.")
    })?;
    Ok(Json(report))
}
