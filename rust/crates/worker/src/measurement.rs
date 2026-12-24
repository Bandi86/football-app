//! Napi predikció-mérés a worker ciklusában (2026-12-21, M3).
//!
//! A mérés nem fetch-job: a `ops.job` sorok forráshoz, lease-hez és kvótához
//! kötöttek, ezért a mérés a ciklus-lock alatt, a tick után fut, saját
//! napi őrrel.
//!
//! Őr: helyi (Europe/Budapest) idő szerint `MEASURE_AT` (alap 08:30) után
//! egyszer. A „már futott ma” állapot a DB-ből jön
//! (`analytics.measurement` legfrissebb `created_at`-ja a verzióra), ezért a
//! daemon újraindítása nem futtat kétszer, és egy sikertelen futás a
//! következő tickben újrapróbál.
//!
//! Ablak: gördülő `MEASURE_WINDOW_DAYS` nap (alap 30), a helyi mai napig.
//! Verzió: a legfrissebb rögzített predikció verziója (mint az API
//! `latest_model_version`-je), vagy `MEASURE_MODEL_VERSION`.

use std::sync::Mutex;
use std::time::Instant;

use anyhow::{Context, Result};
use chrono::{DateTime, Duration, NaiveDate, NaiveTime, Utc};
use chrono_tz::Europe::Budapest;
use sqlx::PgPool;

pub use football_measure::DEFAULT_ALERT_MARGIN;

/// Ennyi órán belüli korábbi futás után a napi őr kihagyja a mérést.
pub const GUARD_HOURS: i64 = 20;
/// Tartós hiba után ennyi ideig nem próbálkozik újra (M4). A worker tick 60
/// s-es, ezért enélkül egy DB-hiba percenként newpróbálna.
pub const FAILURE_RETRY_MINUTES: i64 = 60;
/// Alapértelmezett helyi időpont.
pub const DEFAULT_AT: &str = "08:30";
/// Alapértelmezett ablakhossz napban.
pub const DEFAULT_WINDOW_DAYS: i64 = 30;

/// A mérés beállításai (`MEASURE_*` env).
#[derive(Debug, Clone, PartialEq)]
pub struct MeasureConfig {
    pub enabled: bool,
    pub at: NaiveTime,
    pub window_days: i64,
    /// Nem üres: ezt a verziót méri a legfrissebb helyett.
    pub model_version: Option<String>,
    /// Ráhagyás a piaci Brierrel szembeni riasztáshoz (brier − piac > ennyi).
    pub alert_margin: f64,
}

impl Default for MeasureConfig {
    fn default() -> Self {
        Self {
            enabled: true,
            at: NaiveTime::from_hms_opt(8, 30, 0).expect("08:30 érvényes időpont"),
            window_days: DEFAULT_WINDOW_DAYS,
            model_version: None,
            alert_margin: football_measure::DEFAULT_ALERT_MARGIN,
        }
    }
}

impl MeasureConfig {
    /// Beállítások egy tetszőleges kulcs-keresőből (tesztelhető, nincs
    /// `std::env`). A második érték a hibás bemenetek magyar figyelmeztetése.
    pub fn from_lookup<F>(lookup: F) -> (Self, Vec<String>)
    where
        F: Fn(&str) -> Option<String>,
    {
        let default = Self::default();
        let mut warnings = Vec::new();
        let enabled = match lookup("MEASURE_ENABLED") {
            // Kis- és nagybetű nem számít: `FALSE`, `Off`, `No` is kikapcsol.
            Some(raw) => !matches!(
                raw.trim().to_lowercase().as_str(),
                "false" | "0" | "no" | "off"
            ),
            None => default.enabled,
        };
        let at = match lookup("MEASURE_AT") {
            Some(raw) => match NaiveTime::parse_from_str(raw.trim(), "%H:%M") {
                Ok(at) => at,
                Err(err) => {
                    warnings.push(format!("MEASURE_AT hibás ({}): {raw}, alap: 08:30", err));
                    default.at
                }
            },
            None => default.at,
        };
        let window_days = match lookup("MEASURE_WINDOW_DAYS") {
            Some(raw) => match raw.trim().parse::<i64>() {
                Ok(days) if days >= 1 => days,
                _ => {
                    warnings.push(format!("MEASURE_WINDOW_DAYS hibás: {raw}, alap: 30"));
                    default.window_days
                }
            },
            None => default.window_days,
        };
        let model_version = lookup("MEASURE_MODEL_VERSION")
            .map(|v| v.trim().to_owned())
            .filter(|v| !v.is_empty());
        let alert_margin = match lookup("MEASURE_ALERT_MARGIN") {
            Some(raw) => match raw.trim().parse::<f64>() {
                // 0 ≤ érték < 1: az 1 már érvénytelen (soha nem riasztana).
                Ok(margin) if margin.is_finite() && (0.0..1.0).contains(&margin) => margin,
                _ => {
                    warnings.push(format!(
                        "MEASURE_ALERT_MARGIN hibás: {raw}, alap: {}",
                        football_measure::DEFAULT_ALERT_MARGIN
                    ));
                    default.alert_margin
                }
            },
            None => default.alert_margin,
        };
        (
            Self {
                enabled,
                at,
                window_days,
                model_version,
                alert_margin,
            },
            warnings,
        )
    }

    /// Beállítások az env-ből. Hibás érték nem állítja meg a daemont: a
    /// default marad. A figyelmeztetést folyamatonként egyszer naplózza,
    /// hogy ne percenként ismétlődjön.
    pub fn from_env() -> Self {
        let (cfg, warnings) = Self::from_lookup(|key| std::env::var(key).ok());
        warn_once(&warnings);
        cfg
    }
}

/// Már naplózott figyelmeztetések (a `warn` percenkénti ismétlése ellen).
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

/// A mérendő ablak (bezáró napok).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct MeasureWindow {
    pub from: NaiveDate,
    pub to: NaiveDate,
}

/// A napi őr döntése.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MeasureDecision {
    Disabled,
    /// Helyi idő szerint még nincs `at` előtt.
    BeforeTime,
    /// `GUARD_HOURS`-on belül már volt futás.
    AlreadyRan {
        last_run: DateTime<Utc>,
    },
    Due(MeasureWindow),
}

/// A napi őr: tiszta döntés a beállításból, az aktuális időből és a legutóbbi
/// futásból. Nincs I/O, ezért tesztelhető.
pub fn plan(
    cfg: &MeasureConfig,
    now: DateTime<Utc>,
    last_run: Option<DateTime<Utc>>,
) -> MeasureDecision {
    if !cfg.enabled {
        return MeasureDecision::Disabled;
    }
    let local = now.with_timezone(&Budapest);
    if local.time() < cfg.at {
        return MeasureDecision::BeforeTime;
    }
    if let Some(last_run) = last_run
        && now.signed_duration_since(last_run) < Duration::hours(GUARD_HOURS)
    {
        return MeasureDecision::AlreadyRan { last_run };
    }
    let to = local.date_naive();
    let from = to - Duration::days(cfg.window_days - 1);
    MeasureDecision::Due(MeasureWindow { from, to })
}

/// Hiba-throttle: egy tartós hiba után `FAILURE_RETRY_MINUTES` ideig nem
/// próbálkozik újra. Tiszta állapot, nincs I/O, ezért tesztelhető.
#[derive(Debug, Default, Clone, Copy)]
pub struct FailureThrottle {
    last_failure: Option<DateTime<Utc>>,
}

impl FailureThrottle {
    pub const fn new() -> Self {
        Self { last_failure: None }
    }

    /// Lehet-e most próbálkozni?
    pub fn allows(&self, now: DateTime<Utc>) -> bool {
        match self.last_failure {
            None => true,
            Some(last) => {
                now.signed_duration_since(last) >= Duration::minutes(FAILURE_RETRY_MINUTES)
            }
        }
    }

    /// Hiba történt: ezt az időpontot jegyzi fel.
    pub fn record_failure(&mut self, now: DateTime<Utc>) {
        self.last_failure = Some(now);
    }

    /// Sikeres futás után a throttle törlődik.
    pub fn clear(&mut self) {
        self.last_failure = None;
    }
}

/// A folyamat-szintű hiba-throttle (mint a `tick.rs` dedupe-sweep őre).
static FAILURE_THROTTLE: Mutex<FailureThrottle> = Mutex::new(FailureThrottle::new());

/// A throttle enged-e próbálkozni most. Méreg (poison) esetén igen: egy hibás
/// lock ne blokkolja örökre a mérést.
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
pub enum MeasureOutcome {
    Disabled,
    BeforeTime,
    AlreadyRan,
    /// Nincs rögzített predikció, tehát nincs mit mérni.
    NoPredictions,
    /// Az előző hiba óta még nem telt el a várakozási idő.
    Throttled,
    Ran {
        markets: usize,
        /// Hány piac maradt minta nélkül.
        empty: usize,
        elapsed_ms: u64,
    },
}

/// Az üres futás (0 jelentés) memóriabeli időbélyege. A DB-ben ilyenkor nincs
/// sor, ezért a napi őr e nélkül 60 s-enként újrafuttatná a mérést.
static EMPTY_RUN_AT: Mutex<Option<DateTime<Utc>>> = Mutex::new(None);

/// A napi őr bemenete: a DB-beli és a memóriabeli legutóbbi futás közül a
/// későbbi. Így az üres futás is lefutottnak számít.
pub fn latest_run(
    from_db: Option<DateTime<Utc>>,
    from_memory: Option<DateTime<Utc>>,
) -> Option<DateTime<Utc>> {
    match (from_db, from_memory) {
        (Some(a), Some(b)) => Some(a.max(b)),
        (a, b) => a.or(b),
    }
}

fn memory_last_run() -> Option<DateTime<Utc>> {
    EMPTY_RUN_AT.lock().ok().and_then(|state| *state)
}

fn memory_record_run(now: DateTime<Utc>) {
    if let Ok(mut state) = EMPTY_RUN_AT.lock() {
        *state = Some(now);
    }
}

// 2026-12-24: nem a legnagyobb `as_of` nyer, hanem a legutóbb megjelent
// verzió (`min(as_of)`): egy régi verzió új sorai (pl. másik munkakönyvtár
// vagy kézi futtatás) így nem nyomják el az új verziót.
const LATEST_MODEL_VERSION_SQL: &str = "SELECT model_version FROM analytics.prediction
     GROUP BY model_version
     ORDER BY min(as_of) DESC, max(created_at) DESC, model_version DESC
     LIMIT 1";
const LAST_RUN_SQL: &str =
    "SELECT max(created_at) FROM analytics.measurement WHERE model_version=$1";

/// A legfrissebb rögzített predikció verziója, ugyanazzal a szabállyal, mint
/// az API `latest_model_version`-je.
pub async fn latest_model_version(pool: &PgPool) -> Result<Option<String>> {
    sqlx::query_scalar::<_, String>(LATEST_MODEL_VERSION_SQL)
        .fetch_optional(pool)
        .await
        .context("legfrissebb modelverzió lekérdezése")
}

/// A napi mérés futtatása, ha esedékes. `Ok` a döntés, `Err` csak valódi hiba
/// (a hívó naplózza és folytatja).
pub async fn maybe_run(pool: &PgPool, now: DateTime<Utc>) -> Result<MeasureOutcome> {
    let cfg = MeasureConfig::from_env();
    if !cfg.enabled {
        return Ok(MeasureOutcome::Disabled);
    }
    if !failure_allows(now) {
        return Ok(MeasureOutcome::Throttled);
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

async fn run_due(pool: &PgPool, cfg: &MeasureConfig, now: DateTime<Utc>) -> Result<MeasureOutcome> {
    let model_version = match cfg.model_version.clone() {
        Some(version) => version,
        None => match latest_model_version(pool).await? {
            Some(version) => version,
            None => return Ok(MeasureOutcome::NoPredictions),
        },
    };
    let db_last: Option<DateTime<Utc>> = sqlx::query_scalar(LAST_RUN_SQL)
        .bind(&model_version)
        .fetch_one(pool)
        .await
        .context("legutóbbi mérés idejének lekérdezése")?;
    let last_run = latest_run(db_last, memory_last_run());
    match plan(cfg, now, last_run) {
        MeasureDecision::Disabled => Ok(MeasureOutcome::Disabled),
        MeasureDecision::BeforeTime => Ok(MeasureOutcome::BeforeTime),
        MeasureDecision::AlreadyRan { .. } => Ok(MeasureOutcome::AlreadyRan),
        MeasureDecision::Due(window) => {
            let started = Instant::now();
            let outcomes =
                football_measure::run(pool, window.from, window.to, Some(&model_version), true)
                    .await
                    .context("napi predikció-mérés futtatása")?;
            let elapsed_ms = started.elapsed().as_millis() as u64;
            let empty = outcomes
                .iter()
                .filter(|o| matches!(o, football_measure::MeasureOutcome::Empty { .. }))
                .count();
            let markets = outcomes.len();
            // Riasztás: a piac Brierje rosszabb a bázisnál vagy a piaci Brierrel
            // szemben. A mérés szigorúan összehasonlít (`football_measure::alerts`).
            let mut alert_count = 0usize;
            for outcome in &outcomes {
                if let football_measure::MeasureOutcome::Report(report) = outcome {
                    for alert in football_measure::alerts(report, cfg.alert_margin) {
                        alert_count += 1;
                        let reference = alert.reference.as_str();
                        let message = match alert.reference {
                            football_measure::AlertReference::Baseline => {
                                "napi mérés riasztás: a piac rosszabb a bázisnál"
                            }
                            football_measure::AlertReference::Market => {
                                "napi mérés riasztás: a piac rosszabb a piaci Brierrel szemben"
                            }
                        };
                        tracing::warn!(
                            market = %alert.market,
                            reference,
                            brier = alert.brier,
                            reference_brier = alert.reference_brier,
                            margin = cfg.alert_margin,
                            sample_size = alert.sample_size,
                            "{message}"
                        );
                    }
                }
            }
            if markets == 0 || empty == markets {
                // Nincs mérhető minta: nincs DB-sor, ezért a memóriabeli
                // időbélyeggel számít lefutottnak. A következő próba a napi
                // őr lejárta után jön.
                memory_record_run(now);
                tracing::info!(
                    %model_version,
                    date_from = %window.from,
                    date_to = %window.to,
                    markets,
                    empty,
                    alerts = alert_count,
                    elapsed_ms,
                    "napi predikció-mérés lefutott, nincs mérhető minta"
                );
            } else {
                tracing::info!(
                    %model_version,
                    date_from = %window.from,
                    date_to = %window.to,
                    markets,
                    empty,
                    alerts = alert_count,
                    elapsed_ms,
                    "napi predikció-mérés kész"
                );
            }
            Ok(MeasureOutcome::Ran {
                markets,
                empty,
                elapsed_ms,
            })
        }
    }
}
