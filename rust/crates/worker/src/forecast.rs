//! Napi előrejelzés minden közelgő meccsre (2026-12-23).
//!
//! A worker ciklusában, a tick után és a mérés előtt fut. Piacok: gólpiacok
//! (1x2, btts, ou 0.5–4.5, dc, dnb, clean sheet, odd_even, pontos eredmény) a
//! Dixon–Coles + ellenfél-korrigált (IPF) + kalibrált modellel, és
//! darabszám-piacok (sárgalap 3.5/4.5/5.5, szöglet 8.5/9.5/10.5) Poisson +
//! ellenfél-korrigált (IPF) modellel ugyanabból az as-of történetből.
//!
//! Őr: helyi (Europe/Budapest) idő szerint `FORECAST_AT` (alap 08:15) után
//! napi egyszer. A „már futott” állapot a memóriabeli és a DB-beli legutóbbi
//! futásból jön (`analytics.prediction` legfrissebb `created_at`-ja a
//! verzióra), ezért a daemon újraindítása nem futtat kétszer. Az ablak
//! `FORECAST_WINDOW_HOURS` óra (alap 72) a mostani időponttól.
//!
//! Tiszta modell: a számítás a `football-prediction` crate-ben él; ez a modul
//! csak az as-of adatbetöltést és a kanonikus írást (`analytics.prediction`)
//! végzi.

use std::collections::HashMap;
use std::sync::Mutex;
use std::time::Instant;

use anyhow::{Context, Result};
use chrono::{DateTime, Duration, NaiveTime, Utc};
use chrono_tz::Europe::Budapest;
use football_prediction::{calibration, fit, goals, market};
use football_storage::repositories::analytics::{self, CountStat, NewPrediction};
use sha2::{Digest, Sha256};
use sqlx::PgPool;
use uuid::Uuid;

use crate::measurement::FailureThrottle;

/// A napi előrejelzés modellverziója (gólpiacok + darabszám-piacok).
/// 2026-12-24: a gólpiacok a kickoff előtti piaci árral keverve
/// (`-blend`, modell súly 0.3: `-w30`), a darabszám-piacok
/// hőmérséklet-kalibrálva (`-cntcal`). A `-w30` javítja az `ou`-hibát is:
/// az `ou`-nál csak a 2.5-es vonal keveredik a piaccal.
pub const MODEL_VERSION: &str = "dixon-coles-eb-v2-temp-opp-rho-blend-w30-h1460-cntcal";
/// A modell súlya a modell–piac log-lineáris keverésben (a piacé a maradék).
/// 2026-12-24: 0.5 → 0.3 (a piac fair valószínűsége önmagában erősebb; a
/// tanító/validáló minta szerint a kisebb modell-súly jobb Brier-t ad).
pub const BLEND_WEIGHT: f64 = 0.3;
/// A keverésbe bevont piacok (csak `match_odds`; a Forebet nem számít).
pub const BLEND_MARKETS: &[&str] = &[
    "1x2",
    "ou",
    "btts",
    "dc",
    "dnb",
    "home_clean_sheet",
    "away_clean_sheet",
    "odd_even",
];
/// Alapértelmezett helyi időpont: 8 óra után, a 08:30-as mérés előtt.
pub const DEFAULT_AT: &str = "08:15";
/// Alapértelmezett előretekintő ablak órában.
pub const DEFAULT_WINDOW_HOURS: i64 = 72;
/// A darabszám-modell becslési történetének ablaka napban.
pub const HISTORY_DAYS: i64 = 365;
/// A gólmodell IPF erőbecslésének ablaka napban (2026-12-24: a 1460 nap
/// minden piacon javít az 365/730 naphoz képest; több szezon adata).
pub const GOALS_HISTORY_DAYS: i64 = 1460;
/// A gólmodell IPF felezési ideje napban (2026-12-24 mérés: 365 a 180-nál
/// jobb a tanítón és a validálón).
pub const GOALS_IPF_HALF_LIFE_DAYS: f64 = 365.0;
/// xG-alapú csapat-erősség a fedett meccseken (`fact.match_team_stats`
/// `expected_goals`); a nem fedett meccseken a gól-alapú IPF marad. Egyelőre
/// kikapcsolva, amíg az as-of mérés (11-20–12-23, fedett részhalmaz) dönt.
pub const USE_XG_STRENGTH: bool = false;
/// Ennyi órán belüli korábbi futás után a napi őr kihagyja az előrejelzést.
pub const GUARD_HOURS: i64 = 20;
/// Az ellenfél-korrigált darabszám-modell zsugorítási súlya.
pub const COUNT_K: f64 = 8.0;
/// Sárgalap-vonalak (fél egész, nincs tolódás).
pub const CARD_LINES: &[f64] = &[3.5, 4.5, 5.5];
/// Szöglet-vonalak (fél egész, nincs tolódás).
pub const CORNER_LINES: &[f64] = &[8.5, 9.5, 10.5];

/// A napi előrejelzés beállításai (`FORECAST_*` env).
#[derive(Debug, Clone, PartialEq)]
pub struct ForecastConfig {
    pub enabled: bool,
    pub at: NaiveTime,
    pub window_hours: i64,
}

impl Default for ForecastConfig {
    fn default() -> Self {
        Self {
            enabled: true,
            at: NaiveTime::from_hms_opt(8, 15, 0).expect("08:15 érvényes időpont"),
            window_hours: DEFAULT_WINDOW_HOURS,
        }
    }
}

impl ForecastConfig {
    /// Beállítások egy tetszőleges kulcs-keresőből (tesztelhető, nincs
    /// `std::env`). A második érték a hibás bemenetek magyar figyelmeztetése.
    pub fn from_lookup<F>(lookup: F) -> (Self, Vec<String>)
    where
        F: Fn(&str) -> Option<String>,
    {
        let default = Self::default();
        let mut warnings = Vec::new();
        let enabled = match lookup("FORECAST_ENABLED") {
            Some(raw) => !matches!(
                raw.trim().to_lowercase().as_str(),
                "false" | "0" | "no" | "off"
            ),
            None => default.enabled,
        };
        let at = match lookup("FORECAST_AT") {
            Some(raw) => match NaiveTime::parse_from_str(raw.trim(), "%H:%M") {
                Ok(at) => at,
                Err(err) => {
                    warnings.push(format!("FORECAST_AT hibás ({}): {raw}, alap: 08:15", err));
                    default.at
                }
            },
            None => default.at,
        };
        let window_hours = match lookup("FORECAST_WINDOW_HOURS") {
            Some(raw) => match raw.trim().parse::<i64>() {
                Ok(hours) if (1..=240).contains(&hours) => hours,
                _ => {
                    warnings.push(format!(
                        "FORECAST_WINDOW_HOURS hibás: {raw}, alap: {DEFAULT_WINDOW_HOURS}"
                    ));
                    default.window_hours
                }
            },
            None => default.window_hours,
        };
        (
            Self {
                enabled,
                at,
                window_hours,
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
pub enum ForecastDecision {
    Disabled,
    /// Helyi idő szerint még nincs `at` előtt.
    BeforeTime,
    /// `GUARD_HOURS`-on belül már volt futás.
    AlreadyRan {
        last_run: DateTime<Utc>,
    },
    Due {
        cutoff: DateTime<Utc>,
        until: DateTime<Utc>,
    },
}

/// A napi őr: tiszta döntés a beállításból, az aktuális időből és a legutóbbi
/// futásból. Nincs I/O, ezért tesztelhető.
pub fn plan(
    cfg: &ForecastConfig,
    now: DateTime<Utc>,
    last_run: Option<DateTime<Utc>>,
) -> ForecastDecision {
    if !cfg.enabled {
        return ForecastDecision::Disabled;
    }
    let local = now.with_timezone(&Budapest);
    if local.time() < cfg.at {
        return ForecastDecision::BeforeTime;
    }
    if let Some(last_run) = last_run
        && now.signed_duration_since(last_run) < Duration::hours(GUARD_HOURS)
    {
        return ForecastDecision::AlreadyRan { last_run };
    }
    ForecastDecision::Due {
        cutoff: now,
        until: now + Duration::hours(cfg.window_hours),
    }
}

static FAILURE_THROTTLE: Mutex<FailureThrottle> = Mutex::new(FailureThrottle::new());
static LAST_RUN: Mutex<Option<DateTime<Utc>>> = Mutex::new(None);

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

fn memory_last_run() -> Option<DateTime<Utc>> {
    LAST_RUN.lock().ok().and_then(|state| *state)
}

fn memory_record_run(now: DateTime<Utc>) {
    if let Ok(mut state) = LAST_RUN.lock() {
        *state = Some(now);
    }
}

const LAST_RUN_SQL: &str =
    "SELECT max(created_at) FROM analytics.prediction WHERE model_version = $1";

/// Egy kör eredménye a napi őr szempontjából.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ForecastOutcome {
    Disabled,
    BeforeTime,
    AlreadyRan,
    /// Az előző hiba óta még nem telt el a várakozási idő.
    Throttled,
    Ran {
        matches: usize,
        predicted: usize,
        skipped: usize,
        written: usize,
        cards: usize,
        corners: usize,
        elapsed_ms: u64,
    },
}

/// A napi előrejelzés futtatása, ha esedékes. `Ok` a döntés, `Err` csak valódi
/// hiba (a hívó naplózza és folytatja).
pub async fn maybe_run(pool: &PgPool, now: DateTime<Utc>) -> Result<ForecastOutcome> {
    let cfg = ForecastConfig::from_env();
    if !cfg.enabled {
        return Ok(ForecastOutcome::Disabled);
    }
    if !failure_allows(now) {
        return Ok(ForecastOutcome::Throttled);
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
    cfg: &ForecastConfig,
    now: DateTime<Utc>,
) -> Result<ForecastOutcome> {
    let db_last: Option<DateTime<Utc>> = sqlx::query_scalar(LAST_RUN_SQL)
        .bind(MODEL_VERSION)
        .fetch_one(pool)
        .await
        .context("legutóbbi előrejelzés idejének lekérdezése")?;
    let last_run = match (db_last, memory_last_run()) {
        (Some(a), Some(b)) => Some(a.max(b)),
        (a, b) => a.or(b),
    };
    match plan(cfg, now, last_run) {
        ForecastDecision::Disabled => Ok(ForecastOutcome::Disabled),
        ForecastDecision::BeforeTime => Ok(ForecastOutcome::BeforeTime),
        ForecastDecision::AlreadyRan { .. } => Ok(ForecastOutcome::AlreadyRan),
        ForecastDecision::Due { cutoff, until } => {
            let started = Instant::now();
            let summary = run_daily(pool, cutoff, cfg.window_hours, true).await?;
            let elapsed_ms = started.elapsed().as_millis() as u64;
            memory_record_run(now);
            tracing::info!(
                cutoff = %cutoff,
                until = %until,
                matches = summary.matches,
                predicted = summary.predicted,
                skipped = summary.skipped,
                written = summary.written,
                cards = summary.cards,
                corners = summary.corners,
                elapsed_ms,
                "napi előrejelzés kész"
            );
            // Napi Forebet-trend: az utolsó 3 nap as-of összehasonlítása az
            // előző 3 nappal (csak napló; a hiba nem érinti az előrejelzést).
            let today = now.with_timezone(&Budapest).date_naive();
            if let Err(err) = crate::forebet_compare::log_trend(pool, today, 3).await {
                tracing::warn!(error = %err, "Forebet-összehasonlítás napi trend hiba");
            }
            Ok(ForecastOutcome::Ran {
                matches: summary.matches,
                predicted: summary.predicted,
                skipped: summary.skipped,
                written: summary.written,
                cards: summary.cards,
                corners: summary.corners,
                elapsed_ms,
            })
        }
    }
}

/// Egy meccs gólpiac-előrejelzése.
#[derive(Debug, Clone)]
pub struct GoalsPrediction {
    pub params: fit::FitParams,
    pub markets: goals::GoalMarketProbabilities,
    pub quotes: Vec<goals::GoalMarketQuote>,
}

/// Gólmodell: Dixon–Coles + opcionális ellenfél-korrigált (IPF) erőbecslés és
/// opcionális hőmérséklet-kalibrálás. A történetet a hívó as-of kéri le.
pub struct GoalsModel {
    cutoff: DateTime<Utc>,
    rho: f64,
    opp: Option<fit::OpponentAdjustedModel>,
    scored: Vec<fit::ScoredMatch>,
}

impl GoalsModel {
    /// Modell a `cutoff` előtti lezárt meccsekből. `fit_rho` / `opp` /
    /// `use_xg` a CLI és a mérés kapcsolói; a napi futás mindegyiket használja.
    pub fn from_history(
        cutoff: DateTime<Utc>,
        scored: Vec<fit::ScoredMatch>,
        fit_rho: bool,
        opp: bool,
        use_xg: bool,
    ) -> Result<Self> {
        let rho = if fit_rho {
            let (hg, ag) = scored
                .iter()
                .fold((0.0, 0.0), |(h, a), m| (h + m.home_goals, a + m.away_goals));
            let n = scored.len() as f64;
            (n > 0.0)
                .then(|| {
                    fit::fit_rho(
                        &scored,
                        (hg / n).max(0.05),
                        (ag / n).max(0.05),
                        fit::V1_MIN_RHO_SAMPLES,
                    )
                })
                .flatten()
                .unwrap_or(fit::V1_RHO_FALLBACK)
        } else {
            fit::V1_RHO_FALLBACK
        };
        let opp_model = if opp {
            let model = if use_xg {
                fit::OpponentAdjustedModel::new_xg(cutoff, &scored, GOALS_IPF_HALF_LIFE_DAYS, 8.0)
            } else {
                fit::OpponentAdjustedModel::new(cutoff, &scored, GOALS_IPF_HALF_LIFE_DAYS, 8.0)
            };
            Some(model.context("ellensúlyozott modell felépítése")?)
        } else {
            None
        };
        Ok(Self {
            cutoff,
            rho,
            opp: opp_model,
            scored,
        })
    }

    pub fn rho(&self) -> f64 {
        self.rho
    }

    /// A meccs összes gólpiaca, opcionális kalibrálással (hőmérséklet-scaling,
    /// piaconként és vonalanként renormálva). `None`: nincs elég as-of adat.
    pub fn predict(&self, home: Uuid, away: Uuid, calibrate: bool) -> Option<GoalsPrediction> {
        let params = match &self.opp {
            Some(model) => model.lambdas(home, away)?,
            None => fit::fit_lambdas(
                home,
                away,
                self.cutoff,
                &self.scored,
                fit::V1_HALF_LIFE_DAYS,
                fit::V1_K,
            )?,
        };
        let matrix = goals::goal_matrix(params.lambda_home, params.lambda_away, self.rho, 14)?;
        let markets = goals::market_probabilities(&matrix)?;
        let mut quotes = goals::all_market_probabilities(&matrix)?;
        if calibrate {
            apply_temperature(&mut quotes);
        }
        Some(GoalsPrediction {
            params,
            markets,
            quotes,
        })
    }
}

/// Hőmérséklet-kalibrálás: piaconként és vonalanként `p^(1/T)`, majd
/// renormálás (kizáró piacokon összeg 1, a dc-nél összeg 2).
pub fn apply_temperature(quotes: &mut [goals::GoalMarketQuote]) {
    let mut groups: HashMap<(&'static str, u64), Vec<usize>> = HashMap::new();
    for (i, q) in quotes.iter().enumerate() {
        groups
            .entry((q.market, q.line.to_bits()))
            .or_default()
            .push(i);
    }
    for indices in groups.values() {
        let market = quotes[indices[0]].market;
        let mut values: Vec<f64> = indices
            .iter()
            .map(|&i| calibration::transform(market, quotes[i].probability))
            .collect();
        calibration::renormalize_to(&mut values, calibration::expected_sum(market));
        for (&i, value) in indices.iter().zip(values) {
            quotes[i].probability = value;
        }
    }
}

/// A gólpiac-ajánlatokat a piaci fair valószínűségekkel keveri
/// (`market::blend_log_linear`, modell súly `BLEND_WEIGHT`). Ahol nincs
/// piaci ár vagy hiányos a kimenetel-készlet, a modell értéke marad.
pub fn blend_quotes(
    quotes: &mut [goals::GoalMarketQuote],
    market_probs: &HashMap<String, Vec<f64>>,
) {
    let mut groups: HashMap<(&'static str, u64), Vec<usize>> = HashMap::new();
    for (i, q) in quotes.iter().enumerate() {
        groups
            .entry((q.market, q.line.to_bits()))
            .or_default()
            .push(i);
    }
    for indices in groups.values() {
        let market_name = quotes[indices[0]].market;
        if !BLEND_MARKETS.contains(&market_name) {
            continue;
        }
        // A piaci `ou` ár a 2.5-ös vonalra szól: a többi vonal a modell
        // értéke marad (különben a 2.5-es piacot keverné a 0.5–4.5-re).
        if market_name == "ou" && (quotes[indices[0]].line - 2.5).abs() > 1e-9 {
            continue;
        }
        let Some(canonical) = market::canonical_outcomes(market_name) else {
            continue;
        };
        let Some(market_vec) = market_probs.get(market_name) else {
            continue;
        };
        if market_vec.len() != canonical.len() {
            continue;
        }
        let mut model_vec = vec![0.0_f64; canonical.len()];
        let mut seen = vec![false; canonical.len()];
        for &i in indices {
            let Some(pos) = canonical
                .iter()
                .position(|outcome| *outcome == quotes[i].outcome)
            else {
                continue;
            };
            model_vec[pos] = quotes[i].probability;
            seen[pos] = true;
        }
        if !seen.iter().all(|s| *s) {
            continue;
        }
        let Some(blended) =
            market::blend_log_linear(market_name, &model_vec, market_vec, BLEND_WEIGHT)
        else {
            continue;
        };
        for &i in indices {
            let Some(pos) = canonical
                .iter()
                .position(|outcome| *outcome == quotes[i].outcome)
            else {
                continue;
            };
            quotes[i].probability = blended[pos];
        }
    }
}

/// Piaci fair valószínűségek a közelgő meccsekre (kickoff előtti utolsó
/// megfigyelés), piaconként kanonikus kimenetel-sorrendben. Csak olvas.
pub async fn load_upcoming_market_probs(
    pool: &PgPool,
    cutoff: DateTime<Utc>,
    until: DateTime<Utc>,
) -> Result<HashMap<(Uuid, String), Vec<f64>>> {
    let mut out = HashMap::new();
    for market_name in BLEND_MARKETS {
        for row in analytics::prematch_market_samples(pool, cutoff, until, market_name).await? {
            let prices: Vec<f64> = match row.odds_c {
                Some(c) => vec![row.odds_a, row.odds_b, c],
                None => vec![row.odds_a, row.odds_b],
            };
            if let Some(fair) = market::fair_probabilities(market_name, &prices) {
                out.insert((row.match_id, (*market_name).to_owned()), fair);
            }
        }
    }
    Ok(out)
}

/// Piaci fair valószínűségek a lezárt meccsekre (a `[from, to]` kickoff-nap
/// ablakban), a backtest-összehasonlításhoz. Csak olvas.
pub async fn load_closed_market_probs(
    pool: &PgPool,
    from: chrono::NaiveDate,
    to: chrono::NaiveDate,
) -> Result<HashMap<(Uuid, String), Vec<f64>>> {
    let mut out = HashMap::new();
    for market_name in BLEND_MARKETS {
        for row in analytics::observation_market_samples(pool, from, to, market_name).await? {
            let prices: Vec<f64> = match row.odds_c {
                Some(c) => vec![row.odds_a, row.odds_b, c],
                None => vec![row.odds_a, row.odds_b],
            };
            if let Some(fair) = market::fair_probabilities(market_name, &prices) {
                out.insert((row.match_id, (*market_name).to_owned()), fair);
            }
        }
    }
    Ok(out)
}

/// Darabszám-modell (sárgalap vagy szöglet): Poisson-eloszlás a csapatok
/// ellenfél-korrigált (IPF) várható darabszámából.
pub struct CountModel {
    market: &'static str,
    lines: &'static [f64],
    model: fit::OpponentAdjustedModel,
}

impl CountModel {
    /// Modell a `cutoff` előtti lezárt meccsek darabszámaiból (`None`, ha
    /// nincs elég történet).
    pub fn from_history(
        cutoff: DateTime<Utc>,
        matches: &[fit::CountMatch],
        market: &'static str,
        lines: &'static [f64],
    ) -> Option<Self> {
        let scored = fit::count_matches_to_scored(matches);
        let model =
            fit::OpponentAdjustedModel::new(cutoff, &scored, fit::V1_HALF_LIFE_DAYS, COUNT_K)?;
        Some(Self {
            market,
            lines,
            model,
        })
    }

    /// A meccs over/under ajánlatai a teljes várható darabszámra.
    pub fn predict(&self, home: Uuid, away: Uuid) -> Option<Vec<goals::GoalMarketQuote>> {
        let params = self.model.lambdas(home, away)?;
        goals::count_market_quotes(
            self.market,
            params.lambda_home + params.lambda_away,
            self.lines,
        )
    }
}

/// A napi futás összegzése.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct ForecastSummary {
    pub matches: usize,
    pub predicted: usize,
    pub skipped: usize,
    pub written: usize,
    pub cards: usize,
    pub corners: usize,
}

fn outcome_row(q: &goals::GoalMarketQuote) -> (&'static str, String, f64, f64, f64, f64) {
    let p = q.probability;
    (
        q.market,
        q.outcome.clone(),
        q.line,
        p,
        (1.0 / p).max(1.000001),
        0.0,
    )
}

/// Napi előrejelzés a `cutoff` utáni `window_hours` óra meccseire.
/// `apply` nélkül csak számol (a napi őr mindig `apply=true`-tal hívja).
pub async fn run_daily(
    pool: &PgPool,
    cutoff: DateTime<Utc>,
    window_hours: i64,
    apply: bool,
) -> Result<ForecastSummary> {
    let history = analytics::scored_matches_before(pool, cutoff, GOALS_HISTORY_DAYS).await?;
    let scored: Vec<fit::ScoredMatch> = history
        .iter()
        .map(|m| fit::ScoredMatch {
            kickoff_at: m.kickoff_at,
            home: m.home,
            away: m.away,
            home_goals: m.home_goals,
            away_goals: m.away_goals,
            home_xg: m.home_xg,
            away_xg: m.away_xg,
        })
        .collect();
    let goals_model = GoalsModel::from_history(cutoff, scored, true, true, USE_XG_STRENGTH)?;

    let cards_history =
        analytics::count_matches_before(pool, cutoff, HISTORY_DAYS, CountStat::Cards).await?;
    let cards: Vec<fit::CountMatch> = cards_history
        .iter()
        .map(|m| fit::CountMatch {
            kickoff_at: m.kickoff_at,
            home: m.home,
            away: m.away,
            home_count: m.home_count,
            away_count: m.away_count,
        })
        .collect();
    let cards_model = CountModel::from_history(cutoff, &cards, "cards", CARD_LINES);

    let corners_history =
        analytics::count_matches_before(pool, cutoff, HISTORY_DAYS, CountStat::Corners).await?;
    let corners: Vec<fit::CountMatch> = corners_history
        .iter()
        .map(|m| fit::CountMatch {
            kickoff_at: m.kickoff_at,
            home: m.home,
            away: m.away,
            home_count: m.home_count,
            away_count: m.away_count,
        })
        .collect();
    let corners_model = CountModel::from_history(cutoff, &corners, "corners", CORNER_LINES);

    let upcoming = analytics::forecast_matches(pool, cutoff, window_hours).await?;
    let market_probs =
        load_upcoming_market_probs(pool, cutoff, cutoff + Duration::hours(window_hours)).await?;
    let mut summary = ForecastSummary {
        matches: upcoming.len(),
        ..ForecastSummary::default()
    };

    for match_row in &upcoming {
        let mut outcomes: Vec<(&'static str, String, f64, f64, f64, f64)> = Vec::new();
        let mut report = serde_json::json!({
            "model": MODEL_VERSION,
            "match_id": match_row.id,
            "as_of": cutoff,
            "kickoff_at": match_row.kickoff_at,
        });
        if let Some(pred) = goals_model.predict(match_row.home, match_row.away, true) {
            report["lambda_home"] = serde_json::json!(pred.params.lambda_home);
            report["lambda_away"] = serde_json::json!(pred.params.lambda_away);
            let mut quotes = pred.quotes;
            let match_market: HashMap<String, Vec<f64>> = BLEND_MARKETS
                .iter()
                .filter_map(|m| {
                    market_probs
                        .get(&(match_row.id, (*m).to_owned()))
                        .map(|p| ((*m).to_owned(), p.clone()))
                })
                .collect();
            blend_quotes(&mut quotes, &match_market);
            report["blended_markets"] = serde_json::json!(match_market.len());
            outcomes.extend(quotes.iter().map(outcome_row));
        }
        if let Some(model) = &cards_model
            && let Some(quotes) = model.predict(match_row.home, match_row.away)
        {
            summary.cards += 1;
            report["cards_markets"] = serde_json::json!(quotes.len());
            outcomes.extend(quotes.iter().map(outcome_row));
        }
        if let Some(model) = &corners_model
            && let Some(quotes) = model.predict(match_row.home, match_row.away)
        {
            summary.corners += 1;
            report["corners_markets"] = serde_json::json!(quotes.len());
            outcomes.extend(quotes.iter().map(outcome_row));
        }
        if outcomes.is_empty() {
            summary.skipped += 1;
            continue;
        }
        summary.predicted += 1;
        if !apply {
            continue;
        }
        let hash = hex::encode(Sha256::digest(serde_json::to_vec(&report)?));
        summary.written += analytics::upsert_prediction(
            pool,
            &NewPrediction {
                match_id: match_row.id,
                model_version: MODEL_VERSION.to_owned(),
                outcomes,
                quality: "ok",
                inputs_hash: hash,
                as_of: cutoff,
            },
        )
        .await?;
    }
    Ok(summary)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn t(s: &str) -> DateTime<Utc> {
        DateTime::parse_from_rfc3339(s).unwrap().with_timezone(&Utc)
    }

    #[test]
    fn plan_waits_for_local_time_and_respects_the_guard() {
        let cfg = ForecastConfig::default();
        // 2026-12-23: Budapest = UTC+1, 08:15 helyi = 07:15Z.
        assert_eq!(
            plan(&cfg, t("2026-12-23T07:14:00Z"), None),
            ForecastDecision::BeforeTime
        );
        let ForecastDecision::Due { cutoff, until } = plan(&cfg, t("2026-12-23T07:15:00Z"), None)
        else {
            panic!("esedékesnek kell lennie");
        };
        assert_eq!(until - cutoff, Duration::hours(72));
        assert_eq!(
            plan(
                &cfg,
                t("2026-12-23T12:00:00Z"),
                Some(t("2026-12-23T07:15:00Z"))
            ),
            ForecastDecision::AlreadyRan {
                last_run: t("2026-12-23T07:15:00Z")
            }
        );
        // 20 óra után, a következő reggeli időpontban ismét esedékes.
        assert!(matches!(
            plan(
                &cfg,
                t("2026-12-24T07:15:00Z"),
                Some(t("2026-12-23T07:15:00Z"))
            ),
            ForecastDecision::Due { .. }
        ));
    }

    #[test]
    fn config_parses_env_values_with_defaults() {
        let (cfg, warnings) = ForecastConfig::from_lookup(|_| None);
        assert_eq!(cfg, ForecastConfig::default());
        assert!(warnings.is_empty());
        let (cfg, warnings) = ForecastConfig::from_lookup(|key| match key {
            "FORECAST_ENABLED" => Some("off".to_owned()),
            "FORECAST_AT" => Some("25:99".to_owned()),
            "FORECAST_WINDOW_HOURS" => Some("0".to_owned()),
            _ => None,
        });
        assert!(!cfg.enabled);
        assert_eq!(cfg.at, ForecastConfig::default().at);
        assert_eq!(cfg.window_hours, DEFAULT_WINDOW_HOURS);
        assert_eq!(cfg.window_hours, 72);
        assert_eq!(warnings.len(), 2);
    }

    #[test]
    fn count_model_gives_over_under_quotes_from_history() {
        let strong = Uuid::now_v7();
        let weak = Uuid::now_v7();
        let other = Uuid::now_v7();
        let mut matches = Vec::new();
        for day in 1..=10 {
            let kickoff = t(&format!("2026-11-{day:02}T18:00:00Z"));
            matches.push(fit::CountMatch {
                kickoff_at: kickoff,
                home: strong,
                away: weak,
                home_count: 9.0,
                away_count: 2.0,
            });
            matches.push(fit::CountMatch {
                kickoff_at: kickoff,
                home: strong,
                away: other,
                home_count: 8.0,
                away_count: 4.0,
            });
            matches.push(fit::CountMatch {
                kickoff_at: kickoff,
                home: other,
                away: weak,
                home_count: 5.0,
                away_count: 2.0,
            });
        }
        let model =
            CountModel::from_history(t("2026-12-01T00:00:00Z"), &matches, "corners", CORNER_LINES)
                .expect("darabszám-modell");
        let quotes = model.predict(strong, weak).expect("ajánlatok");
        assert_eq!(quotes.len(), 6);
        for line in CORNER_LINES {
            let over = quotes
                .iter()
                .find(|q| q.outcome == "over" && q.line == *line)
                .unwrap();
            let under = quotes
                .iter()
                .find(|q| q.outcome == "under" && q.line == *line)
                .unwrap();
            assert!((over.probability + under.probability - 1.0).abs() < 1e-12);
        }
    }

    #[test]
    fn blend_quotes_only_blends_the_ou_2_5_line() {
        let quote = |market: &'static str, outcome: &str, line: f64, probability: f64| {
            goals::GoalMarketQuote {
                market,
                outcome: outcome.to_owned(),
                line,
                probability,
            }
        };
        let mut quotes = vec![
            quote("ou", "over", 2.5, 0.60),
            quote("ou", "under", 2.5, 0.40),
            quote("ou", "over", 4.5, 0.20),
            quote("ou", "under", 4.5, 0.80),
        ];
        let mut market_probs = HashMap::new();
        market_probs.insert("ou".to_owned(), vec![0.40, 0.60]);
        blend_quotes(&mut quotes, &market_probs);
        // 2.5: a piac felé mozdul (a modell over 0.60 → kisebb).
        assert!(quotes[0].probability < 0.60);
        assert!((quotes[0].probability + quotes[1].probability - 1.0).abs() < 1e-12);
        // 4.5: érintetlen marad.
        assert!((quotes[2].probability - 0.20).abs() < 1e-12);
        assert!((quotes[3].probability - 0.80).abs() < 1e-12);
    }

    #[test]
    fn empty_history_has_no_count_model() {
        assert!(
            CountModel::from_history(t("2026-12-01T00:00:00Z"), &[], "cards", CARD_LINES).is_none()
        );
    }
}
