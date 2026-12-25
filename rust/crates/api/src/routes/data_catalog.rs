//! `GET /v1/ops/data-catalog` és `GET /v1/ops/data-catalog/issues` —
//! teljes adatrendszer-naplózás és hiány/hiba-követés (ops token).
//!
//! Ország → verseny (liga/bajnokság/kupa) → szezon bontásban mutatja a
//! meccs- és részletes adat-számlálókat, valamint tételesen a hibás/hiányos
//! meccseket. Üzleti szabályok a `storage::repositories::data_catalog`-ban.

use axum::Json;
use axum::extract::{Query, State};
use axum::http::HeaderMap;
use chrono::NaiveDate;
use serde::Deserialize;
use uuid::Uuid;

use football_storage::repositories::data_catalog as catalog;

use crate::AppState;
use crate::auth::{Scope, authorize};
use crate::error::{ApiError, AppError};

#[derive(Debug, Deserialize)]
pub struct CatalogQuery {
    pub country: Option<String>,
    pub competition: Option<Uuid>,
    pub from: Option<NaiveDate>,
    pub to: Option<NaiveDate>,
    pub limit: Option<i64>,
}

impl From<CatalogQuery> for catalog::DataCatalogFilter {
    fn from(q: CatalogQuery) -> Self {
        Self {
            country_code: q.country,
            competition_id: q.competition,
            from: q.from,
            to: q.to,
            limit: q.limit.unwrap_or(50),
        }
    }
}

#[derive(Debug, Deserialize)]
pub struct CatalogIssuesQuery {
    pub country: Option<String>,
    pub competition: Option<Uuid>,
    pub kind: Option<String>,
    pub from: Option<NaiveDate>,
    pub to: Option<NaiveDate>,
    pub limit: Option<i64>,
}

#[utoipa::path(
    get,
    path = "/v1/ops/data-catalog",
    tag = "ops",
    summary = "Teljes adatrendszer-katalógus: ország/verseny/szezon számok és hiányok (ops token)",
    params(
        ("country" = Option<String>, Query, description = "Országkód, pl. HU"),
        ("competition" = Option<Uuid>, Query, description = "Verseny UUID"),
        ("from" = Option<NaiveDate>, Query, description = "Kezdő UTC-nap"),
        ("to" = Option<NaiveDate>, Query, description = "Záró UTC-nap"),
        ("limit" = Option<i64>, Query, description = "Szintenkénti sorlétszám (1..500)")
    ),
    responses(
        (status = 200, body = catalog::DataCatalogSnapshot),
        (status = 401, body = ApiError),
        (status = 500, body = ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn data_catalog(
    State(state): State<AppState>,
    headers: HeaderMap,
    Query(query): Query<CatalogQuery>,
) -> Result<Json<catalog::DataCatalogSnapshot>, AppError> {
    authorize(&headers, Scope::Ops, &state.read_token, &state.ops_token)?;
    let snapshot = catalog::snapshot(&state.pool, &query.into(), false)
        .await
        .map_err(|error| {
            tracing::error!(error = %error, "adatrendszer-katalógus lekérdezése");
            AppError::internal("Az adatrendszer-katalógus lekérdezése sikertelen.")
        })?;
    Ok(Json(snapshot))
}

#[utoipa::path(
    get,
    path = "/v1/ops/data-catalog/issues",
    tag = "ops",
    summary = "Hibás/hiányos meccsek tételes listája szűrőkkel (ops token)",
    params(
        ("country" = Option<String>, Query, description = "Országkód"),
        ("competition" = Option<Uuid>, Query, description = "Verseny UUID"),
        ("kind" = Option<String>, Query, description = "Hibatípus vagy all"),
        ("from" = Option<NaiveDate>, Query, description = "Kezdő UTC-nap"),
        ("to" = Option<NaiveDate>, Query, description = "Záró UTC-nap"),
        ("limit" = Option<i64>, Query, description = "Sorlétszám (1..500)")
    ),
    responses(
        (status = 200, body = Vec<catalog::MatchIssueRow>),
        (status = 401, body = ApiError),
        (status = 500, body = ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn data_catalog_issues(
    State(state): State<AppState>,
    headers: HeaderMap,
    Query(query): Query<CatalogIssuesQuery>,
) -> Result<Json<Vec<catalog::MatchIssueRow>>, AppError> {
    authorize(&headers, Scope::Ops, &state.read_token, &state.ops_token)?;
    let filter = catalog::DataCatalogFilter {
        country_code: query.country,
        competition_id: query.competition,
        from: query.from,
        to: query.to,
        limit: query.limit.unwrap_or(100),
    };
    let rows = catalog::issues(&state.pool, &filter, query.kind.as_deref())
        .await
        .map_err(|error| {
            tracing::error!(error = %error, "adatrendszer-hibák lekérdezése");
            AppError::internal("A hibás meccsek lekérdezése sikertelen.")
        })?;
    Ok(Json(rows))
}
