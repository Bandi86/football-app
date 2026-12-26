//! Napi Kitti Labor „5 Best of” futás a worker ciklusában (2026-12-24).
//!
//! A meglévő laborablakkal (30 nap, tegnapig, `LAB_AT` után) minden
//! produkciós modellverzióra kiszámolja és a `kitti_lab.best_of_*` táblákba
//! írja a napi szelvényeket. Naponta verziónként egyszer fut; a core
//! `kitti_bot.*` portfóliót nem érinti.

use std::sync::Mutex;

use anyhow::{Context, Result};
use chrono::{DateTime, Utc};
use chrono_tz::Europe::Budapest;
use sqlx::PgPool;

use crate::measurement::FailureThrottle;

/// A napi Best of futás eredménye.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum BestOfOutcome {
    Disabled,
    BeforeTime,
    Throttled,
    NoPredictions,
    /// A backtest 0 napot adott (pl. hiányzó árazási adat): nincs tárolás,
    /// a korábbi szelvények megmaradnak, később újrapróbál.
    NoDays,
    AlreadyRan,
    Ran {
        versions: usize,
        ran_versions: usize,
        days: usize,
        tickets: usize,
    },
}

static FAILURE_THROTTLE: Mutex<FailureThrottle> = Mutex::new(FailureThrottle::new());

fn failure_allows(now: DateTime<Utc>) -> bool {
    match FAILURE_THROTTLE.lock() {
        Ok(state) => state.allows(now),
        Err(_) => true,
    }
}

fn failure_record(now: DateTime<Utc>) {
    if let Ok(mut state) = FAILURE_THROTTLE.lock() {
        state.record_failure(now);
    }
}

fn failure_clear() {
    if let Ok(mut state) = FAILURE_THROTTLE.lock() {
        state.clear();
    }
}

/// Azok a verziók, amelyekre ma még nem készült Best of futás.
pub fn versions_to_run(versions: &[String], present: &[String]) -> Vec<String> {
    versions
        .iter()
        .filter(|version| !present.contains(version))
        .cloned()
        .collect()
}

/// A napi Best of futtatása, ha esedékes. `Ok` a döntés; `Err` csak valódi
/// hiba (a hívó naplózza és folytatja).
pub async fn maybe_run(pool: &PgPool, now: DateTime<Utc>) -> Result<BestOfOutcome> {
    let cfg = crate::lab::LabConfig::from_env();
    if !cfg.enabled {
        return Ok(BestOfOutcome::Disabled);
    }
    let local = now.with_timezone(&Budapest);
    if local.time() < cfg.at {
        return Ok(BestOfOutcome::BeforeTime);
    }
    if !failure_allows(now) {
        return Ok(BestOfOutcome::Throttled);
    }
    match run_due(pool, &cfg, now).await {
        Ok(outcome) => {
            failure_clear();
            Ok(outcome)
        }
        Err(err) => {
            failure_record(now);
            Err(err)
        }
    }
}

async fn run_due(
    pool: &PgPool,
    cfg: &crate::lab::LabConfig,
    now: DateTime<Utc>,
) -> Result<BestOfOutcome> {
    let (run_date, from, to) = crate::lab::window(cfg, now);
    let versions: Vec<String> = match cfg.model_version.clone() {
        Some(version) => vec![version],
        None => {
            football_kittybot::lab_repository::production_model_versions_in_window(pool, from, to)
                .await?
        }
    };
    if versions.is_empty() {
        return Ok(BestOfOutcome::NoPredictions);
    }
    let present = football_kittybot::best_of_store::versions_on_run_date(pool, run_date).await?;
    let todo = versions_to_run(&versions, &present);
    if todo.is_empty() {
        return Ok(BestOfOutcome::AlreadyRan);
    }

    let mut days = 0usize;
    let mut tickets = 0usize;
    let mut ran_versions = 0usize;
    for version in &todo {
        let report = football_kittybot::best_of_repository::run_backtest(pool, from, to, version)
            .await
            .with_context(|| format!("5 Best of backtest: {version}"))?;
        let day_count = report.days.len();
        if day_count == 0 {
            // 0 nap: nincs tárolás, a korábbi szelvények megmaradnak.
            tracing::warn!(
                %run_date,
                model_version = %version,
                "napi Kitti Labor Best of kihagyva: 0 nap, a korábbi szelvények maradnak"
            );
            failure_record(now);
            continue;
        }
        let ticket_count = report.days.iter().filter(|d| d.ticket.is_some()).count();
        football_kittybot::best_of_store::store_run(pool, run_date, &report)
            .await
            .with_context(|| format!("5 Best of tárolása: {version}"))?;
        ran_versions += 1;
        days += day_count;
        tickets += ticket_count;
        tracing::info!(
            %run_date,
            model_version = %version,
            date_from = %report.from,
            date_to = %report.to,
            days = day_count,
            tickets = ticket_count,
            "napi Kitti Labor Best of verzió kész"
        );
    }
    if ran_versions == 0 {
        tracing::warn!(
            %run_date,
            versions = versions.len(),
            "napi Kitti Labor Best of: minden verzió 0 napos, nincs felülírás"
        );
        return Ok(BestOfOutcome::NoDays);
    }
    tracing::info!(
        %run_date,
        versions = versions.len(),
        ran_versions,
        days,
        tickets,
        "napi Kitti Labor Best of kész"
    );
    Ok(BestOfOutcome::Ran {
        versions: versions.len(),
        ran_versions,
        days,
        tickets,
    })
}
