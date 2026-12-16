//! Csapat advanced metrikák (támadás/védelem/kapus/középpálya/eredmény) és
//! ligaátlag-összehasonlítás egy verseny/szezon szeletben.
use axum::Json;
use axum::extract::{Path, Query, State};
use axum::http::HeaderMap;
use football_storage::repositories::team_metrics::{TeamMetricsResponse, fetch_team_metrics};
use serde::Deserialize;
use uuid::Uuid;

use crate::AppState;
use crate::auth::{Scope, authorize};
use crate::error::{ApiError, AppError};

#[derive(Debug, Deserialize)]
pub struct TeamMetricsQuery {
    pub competition_id: Option<Uuid>,
}

#[utoipa::path(
    get,
    path = "/v1/team/{id}/metrics",
    tag = "csapat",
    summary = "Csapat advanced metrikák ligaátlag-összehasonlítással",
    params(
        ("id" = String, Path, description = "Csapat UUID"),
        ("competition_id" = Option<String>, Query, description = "Verseny UUID (alap: legutóbbi befejezett meccs versenye)")
    ),
    responses(
        (status = 200, body = TeamMetricsResponse),
        (status = 400, body = ApiError),
        (status = 401, body = ApiError),
        (status = 404, body = ApiError),
        (status = 500, body = ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn team_metrics(
    State(state): State<AppState>,
    headers: HeaderMap,
    Path(id): Path<String>,
    Query(query): Query<TeamMetricsQuery>,
) -> Result<Json<TeamMetricsResponse>, AppError> {
    authorize(&headers, Scope::Read, &state.read_token, &state.ops_token)?;
    let team_id =
        Uuid::parse_str(&id).map_err(|_| AppError::bad_request("Érvénytelen csapat-azonosító."))?;
    let data = fetch_team_metrics(&state.pool, team_id, query.competition_id)
        .await
        .map_err(|e| {
            tracing::error!(error=%e, %team_id, "csapat advanced metrikák lekérése");
            AppError::internal("A csapat metrikáinak lekérdezése sikertelen.")
        })?
        .ok_or_else(|| {
            AppError::not_found("A csapatnak nincs befejezett mérkőzése ebben a szeletben.")
        })?;
    Ok(Json(data))
}
