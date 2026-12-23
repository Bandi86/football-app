//! Napi Kitti Labor futtatás a worker ciklusában (2026-12-23).
//!
//! A labor a core Kitti Bot portfóliójától független: külön `kitti_lab.*`
//! séma, lapos tét (1 egység/láb), a backtest alap kar-készlete. A napi
//! predikció-mérés mintájára a ciklus-lock alatt, a tick után fut.
//!
//! Őr: helyi (Europe/Budapest) idő szerint `LAB_AT` (alap 09:00) után napi
//! egyszer. A „már futott ma” állapot a DB-ből jön: ha van `kitti_lab.run` sor
//! a mai helyi napra, a kör kihagyja. Így a daemon újraindítása nem futtat
//! kétszer, és egy sikertelen futás a következő tickben újrapróbál.
//!
//! Ablak: gördülő `LAB_WINDOW_DAYS` nap (alap 30), a helyi tegnapi napig
//! (a mai meccsek még nincsenek lezárva). Verzió: a legfrissebb rögzített
//! predikció verziója, vagy `LAB_MODEL_VERSION`.

use std::sync::Mutex;
use std::time::Instant;

use anyhow::{Context, Result};
use chrono::{DateTime, Duration, NaiveDate, NaiveTime, Utc};
use chrono_tz::Europe::Budapest;
use sqlx::PgPool;

use crate::measurement::FailureThrottle;

/// Alapértelmezett helyi időpont: a 08:30-as predikció-mérés után.
pub const DEFAULT_AT: &str = "09:00";
/// Alapértelmezett ablakhossz napban.
pub const DEFAULT_WINDOW_DAYS: i64 = 30;

/// A napi labor beállításai (`LAB_*` env).
#[derive(Debug, Clone, PartialEq)]
pub struct LabConfig {
    pub enabled: bool,
    pub at: NaiveTime,
    pub window_days: i64,
    /// Nem üres: ezt a verziót méri a legfrissebb helyett.
    pub model_version: Option<String>,
}

impl Default for LabConfig {
    fn default() -> Self {
        Self {
            enabled: true,
            at: NaiveTime::from_hms_opt(9, 0, 0).expect("09:00 érvényes időpont"),
            window_days: DEFAULT_WINDOW_DAYS,
            model_version: None,
        }
    }
}

impl LabConfig {
    /// Beállítások egy tetszőleges kulcs-keresőből (tesztelhető, nincs
    /// `std::env`). A második érték a hibás bemenetek magyar figyelmeztetése.
    pub fn from_lookup<F>(lookup: F) -> (Self, Vec<String>)
    where
        F: Fn(&str) -> Option<String>,
    {
        let default = Self::default();
        let mut warnings = Vec::new();
        let enabled = match lookup("LAB_ENABLED") {
            Some(raw) => !matches!(
                raw.trim().to_lowercase().as_str(),
                "false" | "0" | "no" | "off"
            ),
            None => default.enabled,
        };
        let at = match lookup("LAB_AT") {
            Some(raw) => match NaiveTime::parse_from_str(raw.trim(), "%H:%M") {
                Ok(at) => at,
                Err(err) => {
                    warnings.push(format!("LAB_AT hibás ({}): {raw}, alap: 09:00", err));
                    default.at
                }
            },
            None => default.at,
        };
        let window_days = match lookup("LAB_WINDOW_DAYS") {
            Some(raw) => match raw.trim().parse::<i64>() {
                Ok(days) if days >= 1 => days,
                _ => {
                    warnings.push(format!("LAB_WINDOW_DAYS hibás: {raw}, alap: 30"));
                    default.window_days
                }
            },
            None => default.window_days,
        };
        let model_version = lookup("LAB_MODEL_VERSION")
            .map(|v| v.trim().to_owned())
            .filter(|v| !v.is_empty());
        (
            Self {
                enabled,
                at,
                window_days,
                model_version,
            },
            warnings,
        )
    }

    /// Beállítások az env-ből. Hibás érték nem állítja meg a daemont: a
    /// default marad. A figyelmeztetést folyamatonként egyszer naplózza.
    pub fn from_env() -> Self {
        let (cfg, warnings) = Self::from_lookup(|key| std::env::var(key).ok());
        warn_once(&warnings);
        cfg
    }
}

static WARNED: Mutex<Vec<String>> = Mutex::new(Vec::new());

fn warn_once(warnings: &[String]) {
    let Ok(mut seen) = WARNED.lock() else {
        return;
    };
    for warning in warnings {
        if seen.contains(warning) {
            continue;
        }
        tracing::warn!("{warning}");
        seen.push(warning.clone());
    }
}

/// A napi őr döntése.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LabDecision {
    Disabled,
    /// Helyi idő szerint még nincs `at` előtt.
    BeforeTime,
    /// A mai helyi napra már van `kitti_lab.run` sor.
    AlreadyRan,
    Due {
        run_date: NaiveDate,
        from: NaiveDate,
        to: NaiveDate,
    },
}

/// A napi őr: tiszta döntés a beállításból, az aktuális időből és a mai
/// futás tényéből. Nincs I/O, ezért tesztelhető.
pub fn plan(cfg: &LabConfig, now: DateTime<Utc>, already_ran_today: bool) -> LabDecision {
    if !cfg.enabled {
        return LabDecision::Disabled;
    }
    let local = now.with_timezone(&Budapest);
    if local.time() < cfg.at {
        return LabDecision::BeforeTime;
    }
    if already_ran_today {
        return LabDecision::AlreadyRan;
    }
    let run_date = local.date_naive();
    // A mai meccsek még nincsenek lezárva: az ablak a tegnapi napon végződik.
    let to = run_date - Duration::days(1);
    let from = to - Duration::days(cfg.window_days - 1);
    LabDecision::Due { run_date, from, to }
}

/// A folyamat-szintű hiba-throttle (mint a mérésé).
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

/// Egy kör eredménye a napi őr szempontjából.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LabOutcome {
    Disabled,
    BeforeTime,
    AlreadyRan,
    /// Nincs rögzített predikció, tehát nincs mit mérni.
    NoPredictions,
    /// Az előző hiba óta még nem telt el a várakozási idő.
    Throttled,
    Ran {
        arms: usize,
        samples: usize,
        matches: usize,
        elapsed_ms: u64,
    },
}

const RUN_EXISTS_SQL: &str =
    "SELECT EXISTS(SELECT 1 FROM kitti_lab.run WHERE run_date = $1 AND scope = 'all')";

/// A napi labor futtatása, ha esedékes. `Ok` a döntés, `Err` csak valódi
/// hiba (a hívó naplózza és folytatja).
pub async fn maybe_run(pool: &PgPool, now: DateTime<Utc>) -> Result<LabOutcome> {
    let cfg = LabConfig::from_env();
    if !cfg.enabled {
        return Ok(LabOutcome::Disabled);
    }
    if !failure_allows(now) {
        return Ok(LabOutcome::Throttled);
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

/// Az utolsó két mérési pont egy piacra (`analytics.measurement`).
#[derive(Debug, sqlx::FromRow)]
struct MeasurementPoint {
    market: String,
    sample_size: i32,
    brier: f64,
}

const LATEST_TWO_MEASUREMENTS_SQL: &str = "SELECT market, sample_size, brier FROM (
         SELECT market, sample_size, brier,
                row_number() OVER (PARTITION BY market ORDER BY created_at DESC) AS rn
           FROM analytics.measurement
          WHERE model_version = $1
     ) t WHERE rn <= 2 ORDER BY market, rn";

/// Napi összehasonlító riasztás: minden verzióra a korábbi `all` futás
/// karjaihoz képest romlott ROI, és a legfrissebb verzió mérésében a korábbi
/// méréshez képest romlott piaci Brier. Csak naplóz (`warn`), nem ír.
async fn emit_alerts(pool: &PgPool, versions: &[String], run_date: NaiveDate) -> Result<()> {
    use football_kittybot::lab::{ArmRoiPoint, BrierPoint, brier_regressions, roi_regressions};

    for version in versions {
        let Some(prev) =
            football_kittybot::lab_store::previous_all_run(pool, version, run_date).await?
        else {
            continue;
        };
        let Some(curr) =
            football_kittybot::lab_store::latest_all_run_on_date(pool, version, run_date).await?
        else {
            continue;
        };
        let prev_arms = football_kittybot::lab_store::run_arms(pool, prev.id).await?;
        let curr_arms = football_kittybot::lab_store::run_arms(pool, curr.id).await?;
        let points = |arms: &[football_kittybot::lab_store::StoredArm]| -> Vec<ArmRoiPoint> {
            arms.iter()
                .filter(|a| a.bets > 0)
                .map(|a| ArmRoiPoint {
                    arm: a.arm.clone(),
                    bets: a.bets as usize,
                    roi: a.roi,
                })
                .collect()
        };
        for alert in roi_regressions(&points(&prev_arms), &points(&curr_arms)) {
            tracing::warn!(
                model_version = %version,
                arm = %alert.arm,
                previous_roi = alert.previous_roi,
                current_roi = alert.current_roi,
                drop = alert.drop,
                "Kitti Labor riasztás: kar ROI romlott"
            );
        }
    }

    // Piaci Brier: a legfrissebb verzió utolsó két mérése.
    if let Some(version) = versions.last() {
        let rows: Vec<MeasurementPoint> = sqlx::query_as(LATEST_TWO_MEASUREMENTS_SQL)
            .bind(version)
            .fetch_all(pool)
            .await
            .context("legutóbbi két mérés lekérése")?;
        let mut previous = Vec::new();
        let mut current = Vec::new();
        for row in rows {
            let point = BrierPoint {
                market: row.market,
                sample_size: row.sample_size.max(0) as usize,
                brier: row.brier,
            };
            // A lekérdezés piaconként az rn=1 (mai), majd rn=2 (korábbi) sort
            // adja; a piac első előfordulása a mostani, a második a korábbi.
            if current
                .iter()
                .any(|p: &BrierPoint| p.market == point.market)
            {
                previous.push(point);
            } else {
                current.push(point);
            }
        }
        for alert in brier_regressions(&previous, &current) {
            tracing::warn!(
                model_version = %version,
                market = %alert.market,
                previous_brier = alert.previous_brier,
                current_brier = alert.current_brier,
                increase = alert.increase,
                "Kitti Labor riasztás: piac Brier romlott"
            );
        }
    }
    Ok(())
}

async fn run_due(pool: &PgPool, cfg: &LabConfig, now: DateTime<Utc>) -> Result<LabOutcome> {
    let today = now.with_timezone(&Budapest).date_naive();
    let already_ran: bool = sqlx::query_scalar(RUN_EXISTS_SQL)
        .bind(today)
        .fetch_one(pool)
        .await
        .context("mai kitti_lab futtatás ellenőrzése")?;
    match plan(cfg, now, already_ran) {
        LabDecision::Disabled => Ok(LabOutcome::Disabled),
        LabDecision::BeforeTime => Ok(LabOutcome::BeforeTime),
        LabDecision::AlreadyRan => Ok(LabOutcome::AlreadyRan),
        LabDecision::Due { run_date, from, to } => {
            // Az ablakban predikciót adó produkciós verziók (`-bt-` nélkül).
            // Így a korábbi verzió (pl. v1) a saját történetén is mérődik, nem
            // csak a legfrissebb.
            let versions: Vec<String> = match cfg.model_version.clone() {
                Some(version) => vec![version],
                None => {
                    football_kittybot::lab_repository::production_model_versions_in_window(
                        pool, from, to,
                    )
                    .await?
                }
            };
            if versions.is_empty() {
                return Ok(LabOutcome::NoPredictions);
            }
            let started = Instant::now();
            let markets = football_kittybot::lab::DEFAULT_LAB_MARKETS;
            let mut runs = 0usize;
            let mut arms = 0usize;
            let mut samples = 0usize;
            let mut matches = 0usize;
            for version in &versions {
                let reports = football_kittybot::lab_store::run_daily_scopes(
                    pool,
                    run_date,
                    from,
                    to,
                    Some(version),
                    &markets,
                )
                .await
                .context("napi Kitti Labor futtatása")?;
                runs += reports.len();
                if let Some((_, all)) = reports.iter().find(|(scope, _)| scope == "all") {
                    arms = all.arms.len();
                    samples += all.samples;
                    matches += all.matches;
                    tracing::info!(
                        %run_date,
                        date_from = %all.from,
                        date_to = %all.to,
                        model_version = %version,
                        runs = reports.len(),
                        samples = all.samples,
                        matches = all.matches,
                        arms = all.arms.len(),
                        "napi Kitti Labor verzió kész"
                    );
                }
            }
            let elapsed_ms = started.elapsed().as_millis() as u64;
            tracing::info!(
                %run_date,
                date_from = %from,
                date_to = %to,
                versions = versions.len(),
                runs,
                arms,
                samples,
                matches,
                elapsed_ms,
                "napi Kitti Labor kész"
            );
            // Napi összehasonlító riasztás: a tegnapi `all` futás és a mai
            // mérés között romlott karok és piacok. A hiba nem állítja meg a
            // futást (a tárolás már megtörtént).
            if let Err(err) = emit_alerts(pool, &versions, run_date).await {
                tracing::warn!(error = %err, "Kitti Labor riasztás hiba, a futás folytatódik");
            }
            Ok(LabOutcome::Ran {
                arms,
                samples,
                matches,
                elapsed_ms,
            })
        }
    }
}
