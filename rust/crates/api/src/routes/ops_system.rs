//! `GET /v1/ops/system` — read-only rendszer-egészség (ops token).
//!
//! Daemon-uptime és utolsó tick, következő futások, adatbázis-méret és fő
//! darabszámok, publish gate megoszlás és withheld okok. A hiányzó érték
//! `null`, a valódi nulla 0; a napló-rész szándékosan nem része.

use axum::Json;
use axum::extract::State;
use axum::http::HeaderMap;
use chrono::{DateTime, Utc};
use serde::Serialize;

use crate::AppState;
use crate::auth::{Scope, authorize};
use crate::error::{ApiError, AppError};

#[derive(Debug, Serialize, utoipa::ToSchema)]
pub struct OpsNextRun {
    pub source_slug: String,
    pub due_at: DateTime<Utc>,
}

#[derive(Debug, Serialize, utoipa::ToSchema)]
pub struct OpsDaemonInfo {
    pub pid: i64,
    pub started_at: DateTime<Utc>,
    pub uptime_seconds: i64,
}

#[derive(Debug, Serialize, utoipa::ToSchema)]
pub struct OpsWorkerInfo {
    /// Az utolsó worker tick-kísérlet ideje; `null`, ha még nem futott vagy
    /// a régi daemon nem küldi.
    pub last_tick_at: Option<DateTime<Utc>>,
    pub pending_jobs: i64,
    pub leased_jobs: i64,
    pub failed_jobs: i64,
    /// A legkorábbi függő job ideje; `null`, ha nincs függő job.
    pub next_run_at: Option<DateTime<Utc>>,
    pub next_runs: Vec<OpsNextRun>,
}

#[derive(Debug, Serialize, utoipa::ToSchema)]
pub struct OpsDatabaseInfo {
    pub size_bytes: i64,
    pub matches: i64,
    pub teams: i64,
    pub issues: i64,
    pub audit_events: i64,
}

#[derive(Debug, Serialize, utoipa::ToSchema)]
pub struct OpsGateDistribution {
    pub verified_publish: i64,
    pub provisional_publish: i64,
    pub withheld: i64,
    pub quarantined: i64,
}

#[derive(Debug, Serialize, utoipa::ToSchema)]
pub struct OpsWithheldReason {
    pub rule_key: String,
    pub count: i64,
}

#[derive(Debug, Serialize, utoipa::ToSchema)]
pub struct OpsSystemResponse {
    pub as_of: DateTime<Utc>,
    pub daemon: OpsDaemonInfo,
    pub worker: OpsWorkerInfo,
    pub database: OpsDatabaseInfo,
    pub publish_gates: OpsGateDistribution,
    pub withheld_reasons: Vec<OpsWithheldReason>,
    /// Withheld gate-ek blocker-azonosító nélkül (nem nulla, ha van ilyen).
    pub withheld_without_blocker: i64,
}

#[utoipa::path(
    get,
    path = "/v1/ops/system",
    tag = "ops",
    summary = "Rendszer-egészség: daemon, tick, következő futások, DB, gate-ek (ops token)",
    responses(
        (status = 200, body = OpsSystemResponse),
        (status = 401, body = ApiError),
        (status = 500, body = ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn system(
    State(state): State<AppState>,
    headers: HeaderMap,
) -> Result<Json<OpsSystemResponse>, AppError> {
    authorize(&headers, Scope::Ops, &state.read_token, &state.ops_token)?;
    let snapshot = football_storage::repositories::ops_system::snapshot(&state.pool)
        .await
        .map_err(|error| {
            tracing::error!(error = %error, "rendszer-egészség lekérdezése");
            AppError::internal("A rendszer-egészség lekérdezése sikertelen.")
        })?;
    let telemetry = crate::telemetry::snapshot();
    Ok(Json(OpsSystemResponse {
        as_of: Utc::now(),
        daemon: OpsDaemonInfo {
            pid: i64::from(std::process::id()),
            started_at: telemetry.started_at,
            uptime_seconds: telemetry.uptime_seconds,
        },
        worker: OpsWorkerInfo {
            last_tick_at: telemetry.last_tick_at,
            pending_jobs: snapshot.pending_jobs,
            leased_jobs: snapshot.leased_jobs,
            failed_jobs: snapshot.failed_jobs,
            next_run_at: snapshot.next_run_at,
            next_runs: snapshot
                .next_runs
                .into_iter()
                .map(|run| OpsNextRun {
                    source_slug: run.source_slug,
                    due_at: run.due_at,
                })
                .collect(),
        },
        database: OpsDatabaseInfo {
            size_bytes: snapshot.database_size_bytes,
            matches: snapshot.matches,
            teams: snapshot.teams,
            issues: snapshot.issues,
            audit_events: snapshot.audit_events,
        },
        publish_gates: OpsGateDistribution {
            verified_publish: snapshot.publish_gates.verified_publish,
            provisional_publish: snapshot.publish_gates.provisional_publish,
            withheld: snapshot.publish_gates.withheld,
            quarantined: snapshot.publish_gates.quarantined,
        },
        withheld_reasons: snapshot
            .withheld_reasons
            .into_iter()
            .map(|reason| OpsWithheldReason {
                rule_key: reason.rule_key,
                count: reason.count,
            })
            .collect(),
        withheld_without_blocker: snapshot.withheld_without_blocker,
    }))
}
