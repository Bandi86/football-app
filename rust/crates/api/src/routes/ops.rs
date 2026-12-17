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
    /// A válasz pillanata (UTC).
    pub as_of: chrono::DateTime<chrono::Utc>,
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
    /// Az utolsó sikeres integritás-számítás időpontja (UTC).
    pub computed_at: chrono::DateTime<chrono::Utc>,
    /// Igaz, ha a cache a TTL-nél régebbi; a verdikt ilyenkor STALE.
    pub stale: bool,
    /// A bukott kemény ellenőrzések gépi kulcsai.
    pub failed_checks: Vec<String>,
    pub duplicate_kickoff_groups: i64,
    pub duplicate_fixture_groups: i64,
    pub unresolved_duplicate_fixture_groups: i64,
    pub orphan_provenance: i64,
    pub active_refs_to_merged: i64,
    pub active_match_refs_without_match: i64,
    pub stale_scheduled_without_result: i64,
    pub missing_finished_result: i64,
    pub same_pair_same_instant_groups: i64,
    pub same_pair_same_day_groups: i64,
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
        football_storage::repositories::integrity::cached_integrity(&state.pool),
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
    let football_storage::repositories::integrity::CachedIntegrity {
        report,
        computed_at,
        stale,
    } = integrity;
    let failed_checks: Vec<String> = report
        .failed_hard_checks()
        .into_iter()
        .map(str::to_owned)
        .collect();

    Ok(Json(OpsStatus {
        as_of: Utc::now(),
        pending_jobs: counts.jobs_pending,
        leased_jobs: counts.jobs_leased,
        quarantined: counts.quarantined,
        pending_reviews: counts.reviews_pending,
        sources,
        integrity: OpsIntegrity {
            verdict: if report.has_hard_failures() {
                "FAIL".to_string()
            } else {
                "OK".to_string()
            },
            computed_at,
            stale,
            failed_checks,
            duplicate_kickoff_groups: report.duplicate_kickoff_groups,
            duplicate_fixture_groups: report.duplicate_fixture_groups,
            unresolved_duplicate_fixture_groups: report.unresolved_duplicate_fixture_groups,
            orphan_provenance: report.orphan_provenance,
            active_refs_to_merged: report.active_refs_to_merged,
            active_match_refs_without_match: report.active_match_refs_without_match,
            stale_scheduled_without_result: report.stale_scheduled_without_result,
            missing_finished_result: report.missing_finished_result,
            same_pair_same_instant_groups: report.same_pair_same_instant_groups,
            same_pair_same_day_groups: report.same_pair_same_day_groups,
            pending_reviews: report.pending_reviews,
            withheld_gates: report.withheld_gates,
            failed_jobs: report.failed_jobs,
            open_breakers: report.open_breakers,
        },
    }))
}

#[derive(Debug, Serialize, utoipa::ToSchema)]
pub struct OpsBreakerHealth {
    pub state: String,
    pub failure_count: i32,
    pub opened_at: Option<chrono::DateTime<chrono::Utc>>,
    pub next_probe_at: Option<chrono::DateTime<chrono::Utc>>,
}

#[derive(Debug, Serialize, utoipa::ToSchema)]
pub struct OpsLastSuccess {
    pub at: chrono::DateTime<chrono::Utc>,
    pub latency_ms: Option<i64>,
    pub byte_size: Option<i64>,
}

#[derive(Debug, Serialize, utoipa::ToSchema)]
pub struct OpsLastError {
    pub at: chrono::DateTime<chrono::Utc>,
    pub outcome: String,
    pub http_status: Option<i16>,
}

#[derive(Debug, Serialize, utoipa::ToSchema)]
pub struct OpsLastAttempt {
    pub at: chrono::DateTime<chrono::Utc>,
    pub latency_ms: Option<i64>,
    pub byte_size: Option<i64>,
}

#[derive(Debug, Serialize, utoipa::ToSchema)]
pub struct OpsCoverageCounts {
    pub total: i64,
    pub done: i64,
    pub no_data: i64,
    pub failed: i64,
    pub blocked: i64,
    pub quarantined: i64,
    pub stale: i64,
    pub pending: i64,
    pub fetching: i64,
    pub skipped: i64,
}

#[derive(Debug, Serialize, utoipa::ToSchema)]
pub struct OpsSourceHealth {
    pub source_slug: String,
    pub transport: String,
    pub mode: String,
    pub enabled: bool,
    /// null = nincs napi keret (a policy 0 értéke).
    pub daily_budget: Option<i32>,
    pub attempts_today: i64,
    /// null = nincs napi keret; egyébként a hátralévő próbálkozások.
    pub remaining_quota: Option<i32>,
    pub min_delay_ms: i64,
    pub jitter_ms: i64,
    pub breaker: OpsBreakerHealth,
    pub last_success: Option<OpsLastSuccess>,
    pub last_error: Option<OpsLastError>,
    pub last_attempt: Option<OpsLastAttempt>,
    pub quota_blocked_24h: i64,
    pub breaker_open_24h: i64,
    pub coverage: OpsCoverageCounts,
    pub latest_quarantined_at: Option<chrono::DateTime<chrono::Utc>>,
    pub pending_jobs: i64,
    pub next_job_at: Option<chrono::DateTime<chrono::Utc>>,
}

#[derive(Debug, Serialize, utoipa::ToSchema)]
pub struct OpsSourcesResponse {
    pub as_of: chrono::DateTime<chrono::Utc>,
    pub sources: Vec<OpsSourceHealth>,
}

#[utoipa::path(
    get,
    path = "/v1/ops/sources",
    tag = "ops",
    summary = "Forrás-egészség: kvóta, breaker, utolsó siker/hiba, coverage, következő futás (ops token)",
    responses(
        (status = 200, body = OpsSourcesResponse),
        (status = 401, body = ApiError),
        (status = 500, body = ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn sources(
    State(state): State<AppState>,
    headers: HeaderMap,
) -> Result<Json<OpsSourcesResponse>, AppError> {
    authorize(&headers, Scope::Ops, &state.read_token, &state.ops_token)?;
    let today = Utc::now().date_naive();
    let rows = football_storage::repositories::worker::list_source_health(&state.pool, today)
        .await
        .map_err(|err| {
            tracing::error!(error = %err, "ops sources lekérdezése");
            AppError::internal("A forrás-egészség lekérdezése sikertelen.")
        })?;
    let sources = rows
        .into_iter()
        .map(|row| {
            let budget = (row.daily_budget > 0).then_some(row.daily_budget);
            let remaining_quota = budget.map(|b| (b - row.attempts_today as i32).max(0));
            OpsSourceHealth {
                source_slug: row.source_slug,
                transport: row.transport,
                mode: row.mode,
                enabled: row.enabled,
                daily_budget: budget,
                attempts_today: row.attempts_today,
                remaining_quota,
                min_delay_ms: row.min_delay_ms,
                jitter_ms: row.jitter_ms,
                breaker: OpsBreakerHealth {
                    state: row.breaker_state,
                    failure_count: row.breaker_failure_count,
                    opened_at: row.breaker_opened_at,
                    next_probe_at: row.breaker_next_probe_at,
                },
                last_success: row.last_success_at.map(|at| OpsLastSuccess {
                    at,
                    latency_ms: row.last_success_latency_ms,
                    byte_size: row.last_success_byte_size,
                }),
                last_error: row.last_error_at.map(|at| OpsLastError {
                    at,
                    outcome: row
                        .last_error_outcome
                        .unwrap_or_else(|| "unknown".to_owned()),
                    http_status: row.last_error_http_status,
                }),
                last_attempt: row.last_attempt_at.map(|at| OpsLastAttempt {
                    at,
                    latency_ms: row.last_latency_ms,
                    byte_size: row.last_byte_size,
                }),
                quota_blocked_24h: row.quota_blocked_24h,
                breaker_open_24h: row.breaker_open_24h,
                coverage: OpsCoverageCounts {
                    total: row.coverage_total,
                    done: row.coverage_done,
                    no_data: row.coverage_no_data,
                    failed: row.coverage_failed,
                    blocked: row.coverage_blocked,
                    quarantined: row.coverage_quarantined,
                    stale: row.coverage_stale,
                    pending: row.coverage_pending,
                    fetching: row.coverage_fetching,
                    skipped: row.coverage_skipped,
                },
                latest_quarantined_at: row.latest_quarantined_at,
                pending_jobs: row.pending_jobs,
                next_job_at: row.next_job_at,
            }
        })
        .collect();
    Ok(Json(OpsSourcesResponse {
        as_of: Utc::now(),
        sources,
    }))
}
