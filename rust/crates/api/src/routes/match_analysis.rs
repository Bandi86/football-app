//! Meccs-elemzés aggregátum (2026-12-16, app-reform 2b): modell-piacok,
//! piaci implied esélyek, edge/EV, forma, H2H, tabella-kontextus egy kérésben.

use axum::Json;
use axum::extract::{Path, State};
use axum::http::HeaderMap;
use football_storage::repositories::match_analysis::MatchAnalysis;
use uuid::Uuid;

use crate::AppState;
use crate::auth::{Scope, authorize};
use crate::error::{ApiError, AppError};

#[utoipa::path(
    get,
    path = "/v1/match/{id}/analysis",
    tag = "meccs",
    summary = "Meccs-elemzés: modell-piacok, piaci esélyek, edge/EV, kontextus",
    params(("id" = String, Path, description = "Meccs UUID")),
    responses(
        (status = 200, body = MatchAnalysis),
        (status = 400, body = ApiError),
        (status = 401, body = ApiError),
        (status = 404, body = ApiError),
        (status = 500, body = ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn match_analysis(
    State(state): State<AppState>,
    headers: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<MatchAnalysis>, AppError> {
    authorize(&headers, Scope::Read, &state.read_token, &state.ops_token)?;
    let match_id =
        Uuid::parse_str(&id).map_err(|_| AppError::bad_request("Érvénytelen meccs-azonosító."))?;
    let analysis =
        football_storage::repositories::match_analysis::fetch_match_analysis(&state.pool, match_id)
            .await
            .map_err(|e| {
                tracing::error!(error=%e, %match_id, "meccs-elemzés lekérdezése");
                AppError::internal("A meccselemzés lekérdezése sikertelen.")
            })?
            .ok_or_else(|| AppError::not_found("A meccs nem található."))?;
    Ok(Json(analysis))
}
