//! Folyamaton belüli read-only telemetria a rendszer-egészség panelhez.
//!
//! A daemon indulásakor inicializálódik, a worker minden tick-kísérlet után
//! frissíti az utolsó tick idejét. Nem tartalmaz felhasználói adatot és nem
//! tárol fájlt; a régi daemon binárisnál a `last_tick_at` `None` marad.

use std::sync::{Mutex, OnceLock};
use std::time::Instant;

use chrono::{DateTime, Utc};

struct Telemetry {
    started_at: DateTime<Utc>,
    started: Instant,
    last_tick_at: Mutex<Option<DateTime<Utc>>>,
}

static TELEMETRY: OnceLock<Telemetry> = OnceLock::new();

fn telemetry() -> &'static Telemetry {
    TELEMETRY.get_or_init(|| Telemetry {
        started_at: Utc::now(),
        started: Instant::now(),
        last_tick_at: Mutex::new(None),
    })
}

/// A router létrehozásakor hívva rögzíti a folyamat kezdő idejét.
pub fn ensure_started() {
    let _ = telemetry();
}

/// A worker tick-kísérletének befejezése (siker és hiba esetén is).
pub fn record_worker_tick_now() {
    record_worker_tick(Utc::now());
}

/// Tesztelhető/újrahasználható tick-rögzítés.
pub fn record_worker_tick(at: DateTime<Utc>) {
    let slot = &telemetry().last_tick_at;
    match slot.lock() {
        Ok(mut guard) => *guard = Some(at),
        Err(poisoned) => *poisoned.into_inner() = Some(at),
    }
}

#[derive(Debug, Clone, Copy)]
pub struct TelemetrySnapshot {
    pub started_at: DateTime<Utc>,
    pub uptime_seconds: i64,
    pub last_tick_at: Option<DateTime<Utc>>,
}

pub fn snapshot() -> TelemetrySnapshot {
    let state = telemetry();
    let last_tick_at = match state.last_tick_at.lock() {
        Ok(guard) => *guard,
        Err(poisoned) => *poisoned.into_inner(),
    };
    TelemetrySnapshot {
        started_at: state.started_at,
        uptime_seconds: state.started.elapsed().as_secs() as i64,
        last_tick_at,
    }
}
