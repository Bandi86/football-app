//! `GET /v1/trends` — trend-tábla (streak board) a következő napokban
//! játszó csapatok aktuális sorozataiból. Read-only, `read` scope.

use axum::Json;
use axum::extract::{Query, State};
use axum::http::HeaderMap;
use chrono::NaiveDate;
use football_storage::repositories::trends::{
    DEFAULT_DAYS, DEFAULT_LIMIT, DEFAULT_WINDOW, MAX_DAYS, MAX_LIMIT, MAX_WINDOW, MIN_DAYS,
    MIN_LIMIT, MIN_WINDOW, TrendsQuery, TrendsResponse, fetch_trends,
};
use serde::Deserialize;
use uuid::Uuid;

use crate::AppState;
use crate::auth::{Scope, authorize};
use crate::error::{ApiError, AppError};

#[derive(Debug, Deserialize)]
pub struct TrendsHttpQuery {
    pub date: Option<NaiveDate>,
    pub window: Option<i32>,
    pub days: Option<i32>,
    pub limit: Option<i64>,
    pub competition_id: Option<Uuid>,
}

#[utoipa::path(
    get,
    path = "/v1/trends",
    tag = "nap",
    summary = "Trend-tábla: a következő napokban játszó csapatok aktuális sorozatai",
    params(
        ("date" = Option<String>, Query, description = "Viszonyítási nap YYYY-MM-DD (alap: ma Budapesten)"),
        ("window" = Option<i32>, Query, description = "Csapatonkénti utolsó lezárt meccsek száma (5–30, alap 20)"),
        ("days" = Option<i32>, Query, description = "Következő meccsek ablaka napokban (1–14, alap 7)"),
        ("limit" = Option<i64>, Query, description = "Táblánkénti sorlimit (1–100, alap 30)"),
        ("competition_id" = Option<String>, Query, description = "Csak az ebben a versenyben következő meccsel rendelkező csapatok")
    ),
    responses(
        (status = 200, body = TrendsResponse),
        (status = 400, body = ApiError),
        (status = 401, body = ApiError),
        (status = 500, body = ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn trends(
    State(state): State<AppState>,
    headers: HeaderMap,
    Query(query): Query<TrendsHttpQuery>,
) -> Result<Json<TrendsResponse>, AppError> {
    authorize(&headers, Scope::Read, &state.read_token, &state.ops_token)?;
    let date = query.date.unwrap_or_else(crate::routes::today_budapest);
    let window = query.window.unwrap_or(DEFAULT_WINDOW);
    let days = query.days.unwrap_or(DEFAULT_DAYS);
    let limit = query.limit.unwrap_or(DEFAULT_LIMIT);
    if !(MIN_WINDOW..=MAX_WINDOW).contains(&window) {
        return Err(AppError::bad_request("A window 5 és 30 között legyen."));
    }
    if !(MIN_DAYS..=MAX_DAYS).contains(&days) {
        return Err(AppError::bad_request("A days 1 és 14 között legyen."));
    }
    if !(MIN_LIMIT..=MAX_LIMIT).contains(&limit) {
        return Err(AppError::bad_request("A limit 1 és 100 között legyen."));
    }
    let response = fetch_trends(
        &state.pool,
        &TrendsQuery {
            date,
            window,
            days,
            limit,
            competition_id: query.competition_id,
        },
    )
    .await
    .map_err(|e| {
        tracing::error!(error=%e, "trend tábla lekérdezése");
        AppError::internal("A trend-tábla lekérdezése sikertelen.")
    })?;
    Ok(Json(response))
}
