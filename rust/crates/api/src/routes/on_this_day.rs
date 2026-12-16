//! `GET /v1/history/on-this-day?month=&day=` — ezen a napon régen.

use axum::Json;
use axum::extract::{Query, State};
use axum::http::HeaderMap;
use football_storage::repositories::history_on_this_day::{OnThisDayMatch, fetch_on_this_day};
use serde::{Deserialize, Serialize};
use utoipa::ToSchema;

use crate::AppState;
use crate::auth::{Scope, authorize};
use crate::error::{ApiError, AppError};

#[derive(Debug, Deserialize)]
pub struct OnThisDayQuery {
    pub month: Option<i32>,
    pub day: Option<i32>,
    pub limit: Option<i64>,
}

#[derive(Debug, Serialize, Deserialize, ToSchema)]
pub struct OnThisDayResponse {
    pub month: i32,
    pub day: i32,
    pub matches: Vec<OnThisDayMatch>,
}

#[utoipa::path(
    get,
    path = "/v1/history/on-this-day",
    tag = "nap",
    summary = "Ezen a napon régen: korábbi évek azonos naptári napjának eredményei",
    params(
        ("month" = Option<i32>, Query, description = "Hónap (1-12), alap: ma Budapesten"),
        ("day" = Option<i32>, Query, description = "Nap (1-31), alap: ma Budapesten"),
        ("limit" = Option<i64>, Query, description = "Darabszám (1-20, alap: 5)")
    ),
    responses(
        (status = 200, body = OnThisDayResponse),
        (status = 400, body = ApiError),
        (status = 401, body = ApiError),
        (status = 500, body = ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn on_this_day(
    State(state): State<AppState>,
    headers: HeaderMap,
    Query(query): Query<OnThisDayQuery>,
) -> Result<Json<OnThisDayResponse>, AppError> {
    authorize(&headers, Scope::Read, &state.read_token, &state.ops_token)?;
    let (default_month, default_day) = {
        use chrono::Datelike;
        let today = chrono::Utc::now()
            .with_timezone(&chrono_tz::Europe::Budapest)
            .date_naive();
        (today.month() as i32, today.day() as i32)
    };
    let month = query.month.unwrap_or(default_month);
    let day = query.day.unwrap_or(default_day);
    if !(1..=12).contains(&month) || !(1..=31).contains(&day) {
        return Err(AppError::bad_request("Érvénytelen hónap vagy nap."));
    }
    let limit = query.limit.unwrap_or(5).clamp(1, 20);
    let matches = fetch_on_this_day(&state.pool, month, day, limit)
        .await
        .map_err(|e| {
            tracing::error!(error=%e, %month, %day, "ezen a napon régen lekérése");
            AppError::internal("A történelmi meccsek lekérdezése sikertelen.")
        })?;
    Ok(Json(OnThisDayResponse {
        month,
        day,
        matches,
    }))
}
