//! Read-only rendszer-egészség aggregátum (U4 / A6): adatbázis-méret és
//! fő darabszámok, publish gate megoszlás és withheld okok, következő futások.
//! Nem ír és nem indít teljes integritás-szkennert.

use anyhow::{Context, Result};
use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use sqlx::{FromRow, PgPool};

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct GateDistribution {
    pub verified_publish: i64,
    pub provisional_publish: i64,
    pub withheld: i64,
    pub quarantined: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct WithheldReason {
    pub rule_key: String,
    pub count: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct NextRun {
    pub source_slug: String,
    pub due_at: DateTime<Utc>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SystemSnapshot {
    pub database_size_bytes: i64,
    pub matches: i64,
    pub teams: i64,
    pub issues: i64,
    pub audit_events: i64,
    pub pending_jobs: i64,
    pub leased_jobs: i64,
    pub failed_jobs: i64,
    pub publish_gates: GateDistribution,
    pub withheld_reasons: Vec<WithheldReason>,
    /// Withheld gate-ek, amelyekhez egyáltalán nincs blocker-azonosító.
    pub withheld_without_blocker: i64,
    /// A legkorábbi függő job ideje; null, ha nincs függő job (nem nulla idő).
    pub next_run_at: Option<DateTime<Utc>>,
    pub next_runs: Vec<NextRun>,
}

#[derive(Debug, FromRow)]
struct CountRow {
    database_size_bytes: i64,
    matches: i64,
    teams: i64,
    issues: i64,
    audit_events: i64,
    pending_jobs: i64,
    leased_jobs: i64,
    failed_jobs: i64,
}

#[derive(Debug, FromRow)]
struct GateRow {
    state: String,
    count: i64,
}

#[derive(Debug, FromRow)]
struct ReasonRow {
    rule_key: String,
    count: i64,
}

#[derive(Debug, FromRow)]
struct NextRunRow {
    source_slug: String,
    due_at: DateTime<Utc>,
}

/// Az aggregátum pillanatképe. A név szerinti darabszámok pontosak; ha egy
/// tábla üres, az érték 0; az ismeretlen/ nem létező időpontok `None`-ok.
pub async fn snapshot(pool: &PgPool) -> Result<SystemSnapshot> {
    let counts = sqlx::query_as::<_, CountRow>(
        "SELECT
            pg_database_size(current_database())::bigint AS database_size_bytes,
            (SELECT count(*) FROM core.match)::bigint AS matches,
            (SELECT count(*) FROM core.team)::bigint AS teams,
            (SELECT count(*) FROM ops.issue)::bigint AS issues,
            (SELECT count(*) FROM ops.audit_event)::bigint AS audit_events,
            (SELECT count(*) FROM ops.job WHERE status = 'pending')::bigint AS pending_jobs,
            (SELECT count(*) FROM ops.job WHERE status = 'leased')::bigint AS leased_jobs,
            (SELECT count(*) FROM ops.job WHERE status = 'failed')::bigint AS failed_jobs",
    )
    .fetch_one(pool)
    .await
    .context("rendszer-egészség darabszámai")?;

    let gate_rows = sqlx::query_as::<_, GateRow>(
        "SELECT state, count(*)::bigint AS count
           FROM ops.publish_gate
          GROUP BY state",
    )
    .fetch_all(pool)
    .await
    .context("publish gate megoszlás")?;

    let mut publish_gates = GateDistribution::default();
    for row in gate_rows {
        match row.state.as_str() {
            "verified_publish" => publish_gates.verified_publish = row.count,
            "provisional_publish" => publish_gates.provisional_publish = row.count,
            "withheld" => publish_gates.withheld = row.count,
            "quarantined" => publish_gates.quarantined = row.count,
            _ => {}
        }
    }

    let withheld_reasons = sqlx::query_as::<_, ReasonRow>(
        "SELECT elem->>'rule_key' AS rule_key, count(DISTINCT g.match_id)::bigint AS count
           FROM ops.publish_gate g
           CROSS JOIN LATERAL jsonb_array_elements(
             CASE WHEN jsonb_typeof(g.blockers) = 'array' THEN g.blockers ELSE '[]'::jsonb END
           ) elem
          WHERE g.state = 'withheld'
            AND elem->>'rule_key' IS NOT NULL
            AND elem->>'rule_key' <> ''
          GROUP BY 1
          ORDER BY count DESC, rule_key ASC",
    )
    .fetch_all(pool)
    .await
    .context("withheld okok")?
    .into_iter()
    .map(|row| WithheldReason {
        rule_key: row.rule_key,
        count: row.count,
    })
    .collect();

    let withheld_without_blocker: i64 = sqlx::query_scalar(
        "SELECT count(*)::bigint
           FROM ops.publish_gate g
          WHERE g.state = 'withheld'
            AND NOT EXISTS (
              SELECT 1
                FROM jsonb_array_elements(
                  CASE WHEN jsonb_typeof(g.blockers) = 'array' THEN g.blockers ELSE '[]'::jsonb END
                ) elem
               WHERE elem->>'rule_key' IS NOT NULL AND elem->>'rule_key' <> ''
            )",
    )
    .fetch_one(pool)
    .await
    .context("blocker nélküli withheld gate-ek")?;

    let next_runs: Vec<NextRun> = sqlx::query_as::<_, NextRunRow>(
        "SELECT source_slug, min(due_at) AS due_at
           FROM ops.job
          WHERE status = 'pending'
          GROUP BY source_slug
          ORDER BY due_at ASC, source_slug ASC
          LIMIT 8",
    )
    .fetch_all(pool)
    .await
    .context("következő futások")?
    .into_iter()
    .map(|row| NextRun {
        source_slug: row.source_slug,
        due_at: row.due_at,
    })
    .collect();

    Ok(SystemSnapshot {
        database_size_bytes: counts.database_size_bytes,
        matches: counts.matches,
        teams: counts.teams,
        issues: counts.issues,
        audit_events: counts.audit_events,
        pending_jobs: counts.pending_jobs,
        leased_jobs: counts.leased_jobs,
        failed_jobs: counts.failed_jobs,
        publish_gates,
        withheld_reasons,
        withheld_without_blocker,
        next_run_at: next_runs.first().map(|run| run.due_at),
        next_runs,
    })
}
