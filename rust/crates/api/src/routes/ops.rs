//! Üzemeltetési állapot (S8): worker-számlálók, függő review-k és
//! forrásonkénti policy/breaker/kvóta — read-only, ops-token.

use axum::Json;
use axum::extract::State;
use axum::http::HeaderMap;
use chrono::Utc;
use serde::Serialize;

use crate::AppState;
use crate::auth::{Scope, authorize};
use crate::error::{ApiError, AppError};

#[derive(Debug, Serialize, utoipa::ToSchema)]
pub struct OpsStatus {
    pub pending_jobs: i64,
    pub leased_jobs: i64,
    pub quarantined: i64,
    pub pending_reviews: i64,
    pub sources: Vec<OpsSource>,
    pub integrity: OpsIntegrity,
}

/// Read-only integritás-pillanatkép a napi adatminőségről (S30).
#[derive(Debug, Serialize, utoipa::ToSchema)]
pub struct OpsIntegrity {
    pub verdict: String,
    pub duplicate_kickoff_groups: i64,
    pub duplicate_fixture_groups: i64,
    pub unresolved_duplicate_fixture_groups: i64,
    pub orphan_provenance: i64,
    pub active_refs_to_merged: i64,
    pub active_match_refs_without_match: i64,
    pub pending_reviews: i64,
    pub withheld_gates: i64,
    pub failed_jobs: i64,
    pub open_breakers: i64,
}

#[derive(Debug, Serialize, utoipa::ToSchema)]
pub struct OpsSource {
    pub source_slug: String,
    pub mode: String,
    pub enabled: bool,
    pub attempts_today: i64,
    pub daily_budget: i32,
    pub breaker_state: String,
}

#[utoipa::path(
    get,
    path = "/v1/ops/status",
    tag = "ops",
    summary = "Üzemeltetési állapot és integritás-verdikt (ops-token)",
    responses(
        (status = 200, body = OpsStatus),
        (status = 401, body = ApiError),
        (status = 500, body = ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn status(
    State(state): State<AppState>,
    headers: HeaderMap,
) -> Result<Json<OpsStatus>, AppError> {
    authorize(&headers, Scope::Ops, &state.read_token, &state.ops_token)?;

    let today = Utc::now().date_naive();
    // A három független olvasás párhuzamosan fut (a pool 16 kapcsolat).
    let (counts, source_rows, integrity) = tokio::join!(
        football_storage::repositories::worker::worker_status_counts(&state.pool),
        football_storage::repositories::worker::list_source_statuses(&state.pool, today),
        football_storage::repositories::integrity::report_fast(&state.pool, None, None),
    );
    let counts = counts.map_err(|e| {
        tracing::error!(error=%e, "ops status számlálók");
        AppError::internal("Az üzemeltetési állapot lekérdezése sikertelen.")
    })?;
    let source_rows = source_rows.map_err(|e| {
        tracing::error!(error=%e, "ops status forrás-státuszok");
        AppError::internal("Az üzemeltetési állapot lekérdezése sikertelen.")
    })?;
    let sources = source_rows
        .into_iter()
        .map(|row| OpsSource {
            source_slug: row.source_slug,
            mode: row.mode,
            enabled: row.enabled,
            attempts_today: row.attempts_today,
            daily_budget: row.daily_budget,
            breaker_state: row.breaker_state,
        })
        .collect();
    let integrity = integrity.map_err(|e| {
        tracing::error!(error=%e, "ops status integritás");
        AppError::internal("Az integritás-riport lekérdezése sikertelen.")
    })?;

    Ok(Json(OpsStatus {
        pending_jobs: counts.jobs_pending,
        leased_jobs: counts.jobs_leased,
        quarantined: counts.quarantined,
        pending_reviews: counts.reviews_pending,
        sources,
        integrity: OpsIntegrity {
            verdict: if integrity.has_hard_failures() {
                "FAIL".to_string()
            } else {
                "OK".to_string()
            },
            duplicate_kickoff_groups: integrity.duplicate_kickoff_groups,
            duplicate_fixture_groups: integrity.duplicate_fixture_groups,
            unresolved_duplicate_fixture_groups: integrity.unresolved_duplicate_fixture_groups,
            orphan_provenance: integrity.orphan_provenance,
            active_refs_to_merged: integrity.active_refs_to_merged,
            active_match_refs_without_match: integrity.active_match_refs_without_match,
            pending_reviews: integrity.pending_reviews,
            withheld_gates: integrity.withheld_gates,
            failed_jobs: integrity.failed_jobs,
            open_breakers: integrity.open_breakers,
        },
    }))
}
