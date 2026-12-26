//! Kitti Labor — tiszta backtest-mag (2026-12-23).
//!
//! A labor célja nem a profit, hanem a mérés: minden stratégia-kar (arm)
//! külön, lapos téttel, edge-kapu nélkül fut a történelmi predikciókon és a
//! kickoff előtti piaci árakon. Ez a modul nem olvas adatbázist; a bemenetet
//! a `lab_repository` adja, a számítás itt történik.

use chrono::NaiveDate;
use std::collections::BTreeMap;
use uuid::Uuid;

use crate::math::calibrated_probability;

/// Egy jelölt láb a laborban: modell-valószínűség, kickoff előtti ár és a
/// devigolt fair valószínűség, valamint a 90 perces eredmény.
#[derive(Debug, Clone, PartialEq)]
pub struct LabCandidate {
    pub match_id: Uuid,
    pub competition_id: Uuid,
    pub market: String,
    pub outcome: String,
    pub line: f64,
    /// A modell nyers valószínűsége (a kalibrációt a `edge` alkalmazza).
    pub model_probability: f64,
    /// A kickoff előtti piaci szorzó (a tényleges fogadási ár).
    pub odds: f64,
    /// A piac de-vigolt (margin nélküli) valószínűsége erre a kimenetelre.
    pub fair_probability: f64,
    pub home_ft: i16,
    pub away_ft: i16,
}

impl LabCandidate {
    pub fn calibrated_probability(&self) -> f64 {
        calibrated_probability(&self.market, self.model_probability)
    }

    /// Kalibrált modell-valószínűség mínusz fair piaci valószínűség.
    pub fn edge(&self) -> f64 {
        self.calibrated_probability() - self.fair_probability
    }

    /// A láb nyert-e a 90 perces állásból. `None`: push vagy ismeretlen
    /// kimenetel — ilyen láb kizárásra kerül, nem lesz csendben vesztes.
    pub fn won(&self) -> Option<bool> {
        football_prediction::market::settled(
            &self.market,
            &self.outcome,
            self.line,
            self.home_ft,
            self.away_ft,
        )
    }
}

/// Egy kar kiválasztási szabálya.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum ArmRule {
    /// Minden jelölt (a piac × kimenetel alap-etanolja).
    All,
    /// Kalibrált edge >= küszöb.
    EdgeAtLeast(f64),
    /// Odds >= küszöb.
    OddsAtLeast(f64),
    /// Odds < felső korlát.
    OddsBelow(f64),
    /// Odds sáv: alsó <= odds < felső.
    OddsBetween(f64, f64),
    /// Csak egy adott piac adott kimenetele (pl. 1x2 döntetlen).
    MarketOutcome(&'static str, &'static str),
    /// Csak egy adott piac minden kimenetele (piaconkénti alapmérték).
    Market(&'static str),
    /// Meccsenként a legnagyobb edge-ű jelölt.
    BestEdgePerMatch,
    /// Meccsenként a legvalószínűbb (kalibrált) jelölt.
    BestProbabilityPerMatch,
    /// Odds >= küszöb és edge >= küszöb.
    OddsAtLeastWithEdge(f64, f64),
    /// Csak adott piac, kalibrált edge >= küszöb.
    MarketEdge(&'static str, f64),
    /// Csak adott piac, odds < felső korlát.
    MarketOddsBelow(&'static str, f64),
    /// Kalibrált valószínűség >= küszöb (erős favorit minta).
    ProbabilityAtLeast(f64),
}

#[derive(Debug, Clone)]
pub struct LabArm {
    pub name: String,
    pub description: String,
    pub rule: ArmRule,
}

/// A napi labor alapértelmezett piaclistája: a 7 árazott piac. Az `odd_even`
/// kimarad, mert nincs rá piaci ár (0 találat a megfigyelésekben).
pub const DEFAULT_LAB_MARKETS: [&str; 7] = [
    "1x2",
    "ou",
    "btts",
    "dc",
    "dnb",
    "home_clean_sheet",
    "away_clean_sheet",
];

/// Kar-építő rövidítés a determinisztikus kar-listához.
fn arm_entry(name: impl Into<String>, description: impl Into<String>, rule: ArmRule) -> LabArm {
    LabArm {
        name: name.into(),
        description: description.into(),
        rule,
    }
}

/// Piac és rövid név a generált karokhoz (determinisztikus sorrend).
const ARM_MARKETS: [(&str, &str); 7] = [
    ("1x2", "1x2"),
    ("ou", "ou"),
    ("btts", "btts"),
    ("dc", "dc"),
    ("dnb", "dnb"),
    ("home_clean_sheet", "home-clean-sheet"),
    ("away_clean_sheet", "away-clean-sheet"),
];

/// A széles alap-készlet (lapos tét, edge-kapu nélkül). A sorrend
/// determinisztikus, a riport ezt a sorrendet tartja.
///
/// 2026-12-24: a készlet stratégia-családokra bomlik, hogy a labor több
/// mintázatot mérjen naponta:
/// - globális karok (az eredeti 19),
/// - piaconkénti alapmérték mind a 7 piacra,
/// - piaconkénti irányok (1x2 hazai/vendég, ou over/under, btts igen/nem,
///   dnb hazai/vendég, dc három kimenetel, clean sheet igen),
/// - piaconkénti edge>=0.05 és favorit (odds < 2.0) karok,
/// - modell-valószínűségi sávok (prob>=0.50, prob>=0.65).
///
/// A karok száma nagy (51), ezért a `tartsd` verdikt jelölt, nem bizonyított
/// él: több egymást követő napon is a 0 felett kell lennie a CI-nek.
pub fn default_arms() -> Vec<LabArm> {
    let mut arms: Vec<LabArm> = vec![
        arm_entry("all-flat", "minden jelölt, lapos tét", ArmRule::All),
        arm_entry(
            "edge>=0.03",
            "kalibrált edge legalább 3%",
            ArmRule::EdgeAtLeast(0.03),
        ),
        arm_entry(
            "edge>=0.05",
            "kalibrált edge legalább 5%",
            ArmRule::EdgeAtLeast(0.05),
        ),
        arm_entry(
            "edge>=0.08",
            "kalibrált edge legalább 8%",
            ArmRule::EdgeAtLeast(0.08),
        ),
        arm_entry(
            "edge>=0.10",
            "kalibrált edge legalább 10%",
            ArmRule::EdgeAtLeast(0.10),
        ),
        arm_entry(
            "best-edge-per-match",
            "meccsenként a legnagyobb edge-ű jelölt",
            ArmRule::BestEdgePerMatch,
        ),
        arm_entry(
            "best-prob-per-match",
            "meccsenként a legvalószínűbb jelölt",
            ArmRule::BestProbabilityPerMatch,
        ),
        arm_entry(
            "high-odds>=3.5",
            "magas odds vadászat (3.50+)",
            ArmRule::OddsAtLeast(3.5),
        ),
        arm_entry(
            "high-odds>=5.0",
            "magas odds vadászat (5.00+)",
            ArmRule::OddsAtLeast(5.0),
        ),
        arm_entry(
            "high-odds-3.5-5.0",
            "magas odds sáv (3.50–5.00)",
            ArmRule::OddsBetween(3.5, 5.0),
        ),
        arm_entry(
            "high-odds>=3.5 & edge>=0.03",
            "magas odds pozitív edge-dzsel",
            ArmRule::OddsAtLeastWithEdge(3.5, 0.03),
        ),
        arm_entry(
            "favorites<2.0",
            "favorit sáv (odds 2.00 alatt)",
            ArmRule::OddsBelow(2.0),
        ),
        arm_entry(
            "odds-2.0-3.5",
            "középső odds-sáv (2.00–3.50)",
            ArmRule::OddsBetween(2.0, 3.5),
        ),
        arm_entry(
            "longshots>=4.0",
            "hosszú odds sáv (4.00+)",
            ArmRule::OddsAtLeast(4.0),
        ),
        arm_entry(
            "draw-hunt",
            "csak 1x2 döntetlen",
            ArmRule::MarketOutcome("1x2", "draw"),
        ),
        // Piaconkénti alapmérték a 2026-12-23-án bekötött piacokra (dc, dnb,
        // clean sheetek). Az odd_even egyelőre kimarad: nincs rá piaci ár.
        arm_entry(
            "market-dc",
            "csak dc piac (minden kimenetel)",
            ArmRule::Market("dc"),
        ),
        arm_entry(
            "market-dnb",
            "csak dnb piac (minden kimenetel)",
            ArmRule::Market("dnb"),
        ),
        arm_entry(
            "market-home-clean-sheet",
            "csak hazai kapott gól nélkül piac",
            ArmRule::Market("home_clean_sheet"),
        ),
        arm_entry(
            "market-away-clean-sheet",
            "csak vendég kapott gól nélkül piac",
            ArmRule::Market("away_clean_sheet"),
        ),
    ];

    // Piaconkénti alapmérték a még hiányzó három piacra (1x2, ou, btts).
    for (market, slug) in ARM_MARKETS {
        if matches!(
            market,
            "dc" | "dnb" | "home_clean_sheet" | "away_clean_sheet"
        ) {
            continue;
        }
        arms.push(arm_entry(
            format!("market-{slug}"),
            format!("csak {market} piac (minden kimenetel)"),
            ArmRule::Market(market),
        ));
    }

    // Piaconkénti irányok: egy konkrét kimenetel mintája.
    let directions: [(&str, &str, &str, &str); 13] = [
        ("1x2", "home", "1x2-home", "csak 1x2 hazai győzelem"),
        ("1x2", "away", "1x2-away", "csak 1x2 vendég győzelem"),
        ("ou", "over", "ou-over", "csak ou over"),
        ("ou", "under", "ou-under", "csak ou under"),
        ("btts", "yes", "btts-yes", "csak btts igen"),
        ("btts", "no", "btts-no", "csak btts nem"),
        ("dnb", "home", "dnb-home", "csak dnb hazai"),
        ("dnb", "away", "dnb-away", "csak dnb vendég"),
        (
            "dc",
            "home_draw",
            "dc-home_draw",
            "csak dc hazai vagy döntetlen",
        ),
        (
            "dc",
            "home_away",
            "dc-home_away",
            "csak dc hazai vagy vendég",
        ),
        (
            "dc",
            "draw_away",
            "dc-draw_away",
            "csak dc döntetlen vagy vendég",
        ),
        (
            "home_clean_sheet",
            "yes",
            "home-clean-sheet-yes",
            "csak hazai kapott gól nélkül (igen)",
        ),
        (
            "away_clean_sheet",
            "yes",
            "away-clean-sheet-yes",
            "csak vendég kapott gól nélkül (igen)",
        ),
    ];
    for (market, outcome, name, description) in directions {
        arms.push(arm_entry(
            name,
            description,
            ArmRule::MarketOutcome(market, outcome),
        ));
    }

    // Piaconkénti edge-küszöb és favorit-sáv.
    for (market, slug) in ARM_MARKETS {
        arms.push(arm_entry(
            format!("{slug}-edge>=0.05"),
            format!("{market}: kalibrált edge legalább 5%"),
            ArmRule::MarketEdge(market, 0.05),
        ));
        arms.push(arm_entry(
            format!("{slug}-favorites<2.0"),
            format!("{market}: favorit (odds 2.00 alatt)"),
            ArmRule::MarketOddsBelow(market, 2.0),
        ));
    }

    // Modell-valószínűségi sávok: erős és közepes favorit minta.
    arms.push(arm_entry(
        "prob>=0.50",
        "kalibrált valószínűség legalább 50%",
        ArmRule::ProbabilityAtLeast(0.50),
    ));
    arms.push(arm_entry(
        "prob>=0.65",
        "kalibrált valószínűség legalább 65%",
        ArmRule::ProbabilityAtLeast(0.65),
    ));

    arms
}

/// Egy kar eredménye. A `staked` lapos tét miatt a fogadások száma (1 egység/láb).
#[derive(Debug, Clone, PartialEq)]
pub struct ArmResult {
    pub arm: String,
    pub description: String,
    pub bets: usize,
    pub matches: usize,
    /// Kizárt lábak (push / ismeretlen kimenetel) — nem számítanak bele.
    pub excluded: usize,
    pub staked: f64,
    pub payout: f64,
    pub profit: f64,
    pub roi: f64,
    pub roi_ci_low: f64,
    pub roi_ci_high: f64,
    pub hit_rate: f64,
    pub avg_odds: f64,
    pub avg_edge: f64,
}

/// A teljes backtest-riport.
#[derive(Debug, Clone, PartialEq)]
pub struct BacktestReport {
    pub from: NaiveDate,
    pub to: NaiveDate,
    pub model_version: String,
    pub markets: Vec<String>,
    /// Összes betöltött jelölt (meccs × piac × kimenetel).
    pub samples: usize,
    /// Azon meccsek száma, amelyekhez legalább egy jelölt tartozik.
    pub matches: usize,
    pub arms: Vec<ArmResult>,
}

/// Egy kar kiválasztott lábai. Determinisztikus sorrend.
pub fn select_for_rule(rule: ArmRule, candidates: &[LabCandidate]) -> Vec<&LabCandidate> {
    match rule {
        ArmRule::All => candidates.iter().collect(),
        ArmRule::EdgeAtLeast(min) => candidates.iter().filter(|c| c.edge() >= min).collect(),
        ArmRule::OddsAtLeast(min) => candidates.iter().filter(|c| c.odds >= min).collect(),
        ArmRule::OddsBelow(max) => candidates.iter().filter(|c| c.odds < max).collect(),
        ArmRule::OddsBetween(lo, hi) => candidates
            .iter()
            .filter(|c| c.odds >= lo && c.odds < hi)
            .collect(),
        ArmRule::MarketOutcome(market, outcome) => candidates
            .iter()
            .filter(|c| c.market == market && c.outcome == outcome)
            .collect(),
        ArmRule::Market(market) => candidates.iter().filter(|c| c.market == market).collect(),
        ArmRule::OddsAtLeastWithEdge(min_odds, min_edge) => candidates
            .iter()
            .filter(|c| c.odds >= min_odds && c.edge() >= min_edge)
            .collect(),
        ArmRule::BestEdgePerMatch => best_per_match(candidates, |c| c.edge()),
        ArmRule::BestProbabilityPerMatch => {
            best_per_match(candidates, |c| c.calibrated_probability())
        }
        ArmRule::MarketEdge(market, min) => candidates
            .iter()
            .filter(|c| c.market == market && c.edge() >= min)
            .collect(),
        ArmRule::MarketOddsBelow(market, max) => candidates
            .iter()
            .filter(|c| c.market == market && c.odds < max)
            .collect(),
        ArmRule::ProbabilityAtLeast(min) => candidates
            .iter()
            .filter(|c| c.calibrated_probability() >= min)
            .collect(),
    }
}

/// Meccsenként a legnagyobb pontszámú jelölt. Az egyenlőséget a kulcs
/// (meccs, piac, kimenetel) dönti el, hogy a sorrend determinisztikus legyen.
fn best_per_match<F>(candidates: &[LabCandidate], score: F) -> Vec<&LabCandidate>
where
    F: Fn(&LabCandidate) -> f64,
{
    let mut best: BTreeMap<Uuid, &LabCandidate> = BTreeMap::new();
    for c in candidates {
        best.entry(c.match_id)
            .and_modify(|current| {
                if score(c) > score(current) {
                    *current = c;
                }
            })
            .or_insert(c);
    }
    best.into_values().collect()
}

/// Egy kar pontozása lapos tét mellett.
pub fn score_arm(arm: &LabArm, candidates: &[LabCandidate]) -> ArmResult {
    let selected = select_for_rule(arm.rule, candidates);
    let mut bets = 0usize;
    let mut excluded = 0usize;
    let mut wins = 0usize;
    let mut payout = 0.0;
    let mut odds_sum = 0.0;
    let mut edge_sum = 0.0;
    let mut returns: Vec<f64> = Vec::new();
    let mut match_ids: Vec<Uuid> = Vec::new();

    for c in selected {
        let Some(won) = c.won() else {
            excluded += 1;
            continue;
        };
        bets += 1;
        odds_sum += c.odds;
        edge_sum += c.edge();
        if !match_ids.contains(&c.match_id) {
            match_ids.push(c.match_id);
        }
        if won {
            wins += 1;
            payout += c.odds;
            returns.push(c.odds - 1.0);
        } else {
            returns.push(-1.0);
        }
    }

    let staked = bets as f64;
    let profit = payout - staked;
    let roi = if bets > 0 { profit / staked } else { 0.0 };
    let hit_rate = if bets > 0 {
        wins as f64 / bets as f64
    } else {
        0.0
    };
    let avg_odds = if bets > 0 {
        odds_sum / bets as f64
    } else {
        0.0
    };
    let avg_edge = if bets > 0 {
        edge_sum / bets as f64
    } else {
        0.0
    };
    let (roi_ci_low, roi_ci_high) = roi_interval(&returns);

    ArmResult {
        arm: arm.name.clone(),
        description: arm.description.clone(),
        bets,
        matches: match_ids.len(),
        excluded,
        staked,
        payout,
        profit,
        roi,
        roi_ci_low,
        roi_ci_high,
        hit_rate,
        avg_odds,
        avg_edge,
    }
}

/// A kar-döntési keret alsó mintaküszöbe: ennyi láb alatt a verdikt
/// `Review` (kevés minta), nem nyugdíjazás.
pub const MIN_BETS_FOR_VERDICT: usize = 200;

/// Egy kar verdiktje a legutóbbi `all` futás alapján.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ArmVerdict {
    /// A 95% CI teljesen a nulla felett: tartsd.
    Keep,
    /// Kevés minta, vagy a CI a nullát tartalmazza: figyeld.
    Review,
    /// Legalább 200 láb és a 95% CI teljesen a nulla alatt: nyugdíjazd.
    Retire,
}

impl ArmVerdict {
    pub fn as_str(self) -> &'static str {
        match self {
            ArmVerdict::Keep => "tartsd",
            ArmVerdict::Review => "figyeld",
            ArmVerdict::Retire => "nyugdíjazd",
        }
    }
}

/// A kar-döntési keret szabálya (2026-12-23):
/// - `bets < MIN_BETS_FOR_VERDICT` → `Review` (kevés minta);
/// - a 95% CI felső határa < 0 → `Retire`;
/// - a 95% CI alsó határa > 0 → `Keep`;
/// - különben (a CI a nullát tartalmazza) → `Review`.
///
/// A hiányzó CI (`NaN`) is `Review`.
pub fn arm_verdict(bets: usize, roi_ci_low: f64, roi_ci_high: f64) -> ArmVerdict {
    if bets < MIN_BETS_FOR_VERDICT || !roi_ci_low.is_finite() || !roi_ci_high.is_finite() {
        return ArmVerdict::Review;
    }
    if roi_ci_high < 0.0 {
        return ArmVerdict::Retire;
    }
    // Többszörös összehasonlítás: 51 kar mellett a 95%-os CI túl engedélysé
    // ad hamis ,,tartsd" jelölést. A ,,tartsd" ezért a családra korrigált
    // (Šidák) szintet használja: a 95%-os CI szélességéből becsült standard
    // hiba × Z_CORRECTED. A ,,nyugdíjazd" marad a szigorúbb, 95%-os szinten,
    // mert egy rossz kar kivétele kis kockázat.
    let point = (roi_ci_low + roi_ci_high) / 2.0;
    let standard_error = (roi_ci_high - roi_ci_low) / (2.0 * 1.96);
    if point - VERDICT_Z_CORRECTED * standard_error > 0.0 {
        ArmVerdict::Keep
    } else {
        ArmVerdict::Review
    }
}

/// Šidák-korrigált z a `default_arms()` 51 karjára, 5%-os családszinten
/// (`Φ⁻¹(1 − 0.05 / (2 × 51)) ≈ 3.03`).
pub const VERDICT_Z_CORRECTED: f64 = 3.03;

// ---------------------------------------------------------------------------
// Napi összehasonlító riasztás (2026-12-23).
// ---------------------------------------------------------------------------

/// ROI-riasztás küszöbe: ennyi százalékpont romlás ad figyelmeztetést.
pub const ROI_ALERT_DROP: f64 = 0.10;
/// Brier-riasztás küszöbe: ennyi növekedés ad figyelmeztetést.
pub const BRIER_ALERT_INCREASE: f64 = 0.02;
/// Legalább ennyi láb kell az ROI-riasztáshoz (kis minta zaj).
pub const ALERT_MIN_BETS: usize = 100;
/// Legalább ennyi minta kell a Brier-riasztáshoz.
pub const ALERT_MIN_SAMPLE: usize = 100;

/// Egy kar ROI-pontja két különböző futásból (összehasonlításhoz).
#[derive(Debug, Clone, PartialEq)]
pub struct ArmRoiPoint {
    pub arm: String,
    pub bets: usize,
    pub roi: f64,
}

/// Egy romlott kar: a korábbi és a mostani ROI különbsége.
#[derive(Debug, Clone, PartialEq)]
pub struct RoiRegression {
    pub arm: String,
    pub previous_roi: f64,
    pub current_roi: f64,
    pub drop: f64,
}

/// A karok ROI-romlása a korábbi és a mostani `all` futás között. Csak akkor
/// riaszt, ha mindkét futásban legalább `ALERT_MIN_BETS` láb van, és a ROI
/// legalább `ROI_ALERT_DROP`-pal (10 százalékponttal) romlott.
pub fn roi_regressions(previous: &[ArmRoiPoint], current: &[ArmRoiPoint]) -> Vec<RoiRegression> {
    let mut out = Vec::new();
    for cur in current {
        let Some(prev) = previous.iter().find(|p| p.arm == cur.arm) else {
            continue;
        };
        if prev.bets < ALERT_MIN_BETS || cur.bets < ALERT_MIN_BETS {
            continue;
        }
        let drop = prev.roi - cur.roi;
        if drop >= ROI_ALERT_DROP {
            out.push(RoiRegression {
                arm: cur.arm.clone(),
                previous_roi: prev.roi,
                current_roi: cur.roi,
                drop,
            });
        }
    }
    out
}

/// Egy piac Brier-pontja két különböző mérésből.
#[derive(Debug, Clone, PartialEq)]
pub struct BrierPoint {
    pub market: String,
    pub sample_size: usize,
    pub brier: f64,
}

/// Egy romlott piac: a korábbi és a mostani Brier különbsége.
#[derive(Debug, Clone, PartialEq)]
pub struct BrierRegression {
    pub market: String,
    pub previous_brier: f64,
    pub current_brier: f64,
    pub increase: f64,
}

/// A piacok Brier-romlása két mérés között. Csak akkor riaszt, ha mindkét
/// mérésben legalább `ALERT_MIN_SAMPLE` minta van, és a Brier legalább
/// `BRIER_ALERT_INCREASE`-szel nőtt.
pub fn brier_regressions(previous: &[BrierPoint], current: &[BrierPoint]) -> Vec<BrierRegression> {
    let mut out = Vec::new();
    for cur in current {
        let Some(prev) = previous.iter().find(|p| p.market == cur.market) else {
            continue;
        };
        if prev.sample_size < ALERT_MIN_SAMPLE || cur.sample_size < ALERT_MIN_SAMPLE {
            continue;
        }
        let increase = cur.brier - prev.brier;
        if increase >= BRIER_ALERT_INCREASE {
            out.push(BrierRegression {
                market: cur.market.clone(),
                previous_brier: prev.brier,
                current_brier: cur.brier,
                increase,
            });
        }
    }
    out
}

/// A ROI 95%-os konfidencia-intervalluma a tét-enkénti hozamok normál
/// közelítésével (`mean ± 1.96 · SE`). 2 fogadás alatt nincs értelmes
/// intervallum (`NaN`).
fn roi_interval(returns: &[f64]) -> (f64, f64) {
    let n = returns.len();
    if n < 2 {
        return (f64::NAN, f64::NAN);
    }
    let mean = returns.iter().sum::<f64>() / n as f64;
    let variance = returns.iter().map(|r| (r - mean).powi(2)).sum::<f64>() / (n as f64 - 1.0);
    let se = (variance / n as f64).sqrt();
    (mean - 1.96 * se, mean + 1.96 * se)
}

/// A backtest lefuttatása a memóriában lévő jelölteken.
pub fn run_backtest_memory(
    from: NaiveDate,
    to: NaiveDate,
    model_version: String,
    markets: &[String],
    candidates: &[LabCandidate],
) -> BacktestReport {
    let matches = {
        let mut ids: Vec<Uuid> = candidates.iter().map(|c| c.match_id).collect();
        ids.sort();
        ids.dedup();
        ids.len()
    };
    let arms = default_arms()
        .iter()
        .map(|arm| score_arm(arm, candidates))
        .collect();
    BacktestReport {
        from,
        to,
        model_version,
        markets: markets.to_vec(),
        samples: candidates.len(),
        matches,
        arms,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn cand(
        match_id: u128,
        market: &str,
        outcome: &str,
        odds: f64,
        p: f64,
        fair: f64,
    ) -> LabCandidate {
        LabCandidate {
            match_id: Uuid::from_u128(match_id),
            competition_id: Uuid::from_u128(1),
            market: market.into(),
            outcome: outcome.into(),
            line: if market == "ou" { 2.5 } else { 0.0 },
            model_probability: p,
            odds,
            fair_probability: fair,
            home_ft: 2,
            away_ft: 1,
        }
    }

    fn arm(name: &'static str, rule: ArmRule) -> LabArm {
        LabArm {
            name: name.to_string(),
            description: "teszt".to_string(),
            rule,
        }
    }

    #[test]
    fn all_flat_scores_every_outcome_and_losing_bets() {
        // 2:1 → a hazai 1x2 nyer; a döntetlen és a vendég veszít.
        let cs = vec![
            cand(1, "1x2", "home", 2.0, 0.6, 0.5),
            cand(1, "1x2", "draw", 3.5, 0.2, 0.28),
            cand(1, "1x2", "away", 4.0, 0.2, 0.22),
        ];
        let r = score_arm(&arm("all-flat", ArmRule::All), &cs);
        assert_eq!(r.bets, 3);
        assert_eq!(r.matches, 1);
        assert_eq!(r.excluded, 0);
        // Nyeremény 2.0, tét 3.0 → profit -1.0, ROI -1/3.
        assert!((r.payout - 2.0).abs() < 1e-12);
        assert!((r.staked - 3.0).abs() < 1e-12);
        assert!((r.profit + 1.0).abs() < 1e-12);
        assert!((r.roi + 1.0 / 3.0).abs() < 1e-12);
        assert!((r.hit_rate - 1.0 / 3.0).abs() < 1e-12);
        assert!((r.avg_odds - (2.0 + 3.5 + 4.0) / 3.0).abs() < 1e-12);
    }

    #[test]
    fn edge_arm_uses_calibrated_probability_minus_fair() {
        // A kalibráció 1x2-n: p=0.99 → ~0.97 (edge ~+0.47), p=0.40 → ~0.39
        // (edge ~-0.11). Ezért az edge>=0.10 csak a magas p-s lábat veszi be.
        let cs = vec![
            cand(1, "1x2", "home", 2.0, 0.99, 0.5),
            cand(2, "1x2", "home", 2.0, 0.40, 0.5),
        ];
        let r = score_arm(&arm("edge>=0.10", ArmRule::EdgeAtLeast(0.10)), &cs);
        assert_eq!(r.bets, 1, "csak a magas edge-ű láb");
        assert_eq!(r.matches, 1);
        assert!(r.avg_edge >= 0.10, "avg_edge={}", r.avg_edge);
    }

    #[test]
    fn odds_filters_and_high_odds_with_edge_select_correctly() {
        let cs = vec![
            cand(1, "1x2", "home", 1.5, 0.99, 0.5),
            cand(2, "1x2", "home", 2.5, 0.99, 0.5),
            cand(3, "1x2", "away", 4.5, 0.99, 0.5),
            cand(4, "1x2", "away", 6.0, 0.40, 0.5),
        ];
        assert_eq!(score_arm(&arm("fav", ArmRule::OddsBelow(2.0)), &cs).bets, 1);
        assert_eq!(
            score_arm(&arm("mid", ArmRule::OddsBetween(2.0, 3.5)), &cs).bets,
            1
        );
        assert_eq!(
            score_arm(&arm("high", ArmRule::OddsAtLeast(3.5)), &cs).bets,
            2
        );
        assert_eq!(
            score_arm(&arm("high5", ArmRule::OddsAtLeast(5.0)), &cs).bets,
            1
        );
        // 3.5+ és edge>=0.03: a 4.5-ös (p=0.99) bekerül, a 6.0-s (p=0.40) nem.
        let high_edge = score_arm(
            &arm("high-edge", ArmRule::OddsAtLeastWithEdge(3.5, 0.03)),
            &cs,
        );
        assert_eq!(high_edge.bets, 1);
        assert!((high_edge.avg_odds - 4.5).abs() < 1e-12);
    }

    #[test]
    fn per_match_rules_pick_exactly_one_candidate_per_match() {
        let cs = vec![
            cand(1, "1x2", "home", 2.0, 0.60, 0.50),
            cand(1, "1x2", "away", 4.0, 0.90, 0.30),
            cand(2, "1x2", "home", 2.2, 0.65, 0.50),
            cand(2, "1x2", "draw", 3.2, 0.25, 0.28),
        ];
        let best_edge = score_arm(&arm("best-edge", ArmRule::BestEdgePerMatch), &cs);
        assert_eq!(best_edge.bets, 2);
        assert_eq!(best_edge.matches, 2);
        let best_prob = score_arm(&arm("best-prob", ArmRule::BestProbabilityPerMatch), &cs);
        assert_eq!(best_prob.bets, 2);
        assert_eq!(best_prob.matches, 2);
    }

    #[test]
    fn draw_hunt_only_takes_1x2_draw() {
        let mut draw = cand(1, "1x2", "draw", 3.5, 0.30, 0.28);
        draw.home_ft = 1;
        draw.away_ft = 1;
        let cs = vec![
            draw,
            cand(2, "1x2", "home", 2.0, 0.60, 0.50),
            cand(2, "btts", "yes", 2.0, 0.60, 0.50),
        ];
        let r = score_arm(
            &arm("draw-hunt", ArmRule::MarketOutcome("1x2", "draw")),
            &cs,
        );
        assert_eq!(r.bets, 1);
        assert_eq!(r.excluded, 0);
        assert!((r.roi - 2.5).abs() < 1e-12, "3.5-es nyerés → +250%");
    }

    #[test]
    fn market_arm_takes_all_outcomes_of_one_market_only() {
        // dc: 2:1 hazai győzelem → home_draw és home_away nyer, draw_away veszít.
        let cs = vec![
            cand(1, "dc", "home_draw", 1.40, 0.8, 0.7),
            cand(1, "dc", "home_away", 1.30, 0.8, 0.7),
            cand(1, "dc", "draw_away", 1.60, 0.5, 0.6),
            cand(2, "dnb", "home", 1.80, 0.7, 0.6),
        ];
        let r = score_arm(&arm("market-dc", ArmRule::Market("dc")), &cs);
        assert_eq!(r.bets, 3, "csak a dc három kimenetele");
        assert_eq!(r.matches, 1);
        // Nyeremény 1.40 + 1.30 = 2.70, tét 3.00 → profit -0.30.
        assert!((r.payout - 2.70).abs() < 1e-9, "payout={}", r.payout);
        assert!((r.profit + 0.30).abs() < 1e-9);
    }

    #[test]
    fn push_is_excluded_not_a_loss() {
        // ou 2.0, eredmény 1:1 → push (None) → kizárás, nem -1.
        let mut c = cand(1, "ou", "over", 1.9, 0.9, 0.5);
        c.line = 2.0;
        c.home_ft = 1;
        c.away_ft = 1;
        let r = score_arm(&arm("all", ArmRule::All), &[c]);
        assert_eq!(r.bets, 0);
        assert_eq!(r.excluded, 1);
        assert_eq!(r.profit, 0.0);
        assert!(r.roi_ci_low.is_nan() && r.roi_ci_high.is_nan());
    }

    #[test]
    fn confidence_interval_brackets_zero_for_break_even_bets() {
        // Két tét 2.00 oddson: egy nyer (+1), egy veszít (-1) → ROI 0.
        let mut win = cand(1, "1x2", "home", 2.0, 0.6, 0.5);
        win.home_ft = 2;
        win.away_ft = 1;
        let mut lose = cand(2, "1x2", "home", 2.0, 0.6, 0.5);
        lose.home_ft = 0;
        lose.away_ft = 1;
        let r = score_arm(&arm("two", ArmRule::All), &[win, lose]);
        assert!((r.roi).abs() < 1e-12);
        assert!(
            (r.roi_ci_low + 1.96).abs() < 1e-9,
            "ci_low={}",
            r.roi_ci_low
        );
        assert!(
            (r.roi_ci_high - 1.96).abs() < 1e-9,
            "ci_high={}",
            r.roi_ci_high
        );
    }

    #[test]
    fn arm_verdict_uses_sample_size_and_ci() {
        // Kevés minta: Review, még akkor is, ha a CI a nulla alatt van.
        assert_eq!(arm_verdict(199, -0.5, -0.01), ArmVerdict::Review);
        // Elég minta, CI a nulla alatt: Retire.
        assert_eq!(arm_verdict(200, -0.3, -0.05), ArmVerdict::Retire);
        // Elég minta, a korrigált alsó határ is a nulla felett: Keep.
        assert_eq!(arm_verdict(500, 0.05, 0.20), ArmVerdict::Keep);
        // A 95%-os CI a nulla felett van, de a korrigált nem: Review
        // (51 kar mellett ez a hamis ,,tartsd" kiszűrése).
        assert_eq!(arm_verdict(500, 0.01, 0.08), ArmVerdict::Review);
        // CI a nullát tartalmazza: Review.
        assert_eq!(arm_verdict(500, -0.05, 0.08), ArmVerdict::Review);
        // Hiányzó CI: Review.
        assert_eq!(arm_verdict(500, f64::NAN, f64::NAN), ArmVerdict::Review);
        assert_eq!(ArmVerdict::Retire.as_str(), "nyugdíjazd");
        assert_eq!(ArmVerdict::Keep.as_str(), "tartsd");
        assert_eq!(ArmVerdict::Review.as_str(), "figyeld");
    }

    #[test]
    fn roi_regression_alerts_only_on_meaningful_drops_with_enough_bets() {
        let prev = vec![
            ArmRoiPoint {
                arm: "a".into(),
                bets: 200,
                roi: -0.05,
            },
            ArmRoiPoint {
                arm: "b".into(),
                bets: 200,
                roi: -0.20,
            },
            ArmRoiPoint {
                arm: "c".into(),
                bets: 50,
                roi: 0.10,
            },
            ArmRoiPoint {
                arm: "d".into(),
                bets: 200,
                roi: 0.00,
            },
        ];
        let curr = vec![
            // a: -5% → -20% = 15 százalékpont romlás → riaszt.
            ArmRoiPoint {
                arm: "a".into(),
                bets: 200,
                roi: -0.20,
            },
            // b: -20% → -25% = 5 százalékpont → nem riaszt.
            ArmRoiPoint {
                arm: "b".into(),
                bets: 200,
                roi: -0.25,
            },
            // c: kevés láb (50), pedig 30 pontot romlott → nem riaszt.
            ArmRoiPoint {
                arm: "c".into(),
                bets: 50,
                roi: -0.20,
            },
            // d: új kar, nincs korábbi párja → nem riaszt.
            ArmRoiPoint {
                arm: "e".into(),
                bets: 300,
                roi: -0.50,
            },
            // d: 0% → -10% = pontosan a küszöb → riaszt.
            ArmRoiPoint {
                arm: "d".into(),
                bets: 200,
                roi: -0.10,
            },
        ];
        let alerts = roi_regressions(&prev, &curr);
        let arms: Vec<&str> = alerts.iter().map(|a| a.arm.as_str()).collect();
        assert_eq!(arms, vec!["a", "d"]);
        assert!((alerts[0].drop - 0.15).abs() < 1e-12);
    }

    #[test]
    fn brier_regression_alerts_only_on_meaningful_increase_with_enough_sample() {
        let prev = vec![
            BrierPoint {
                market: "1x2".into(),
                sample_size: 300,
                brier: 0.60,
            },
            BrierPoint {
                market: "ou".into(),
                sample_size: 300,
                brier: 0.48,
            },
            BrierPoint {
                market: "dc".into(),
                sample_size: 50,
                brier: 0.20,
            },
        ];
        let curr = vec![
            // 1x2: +0.03 → riaszt.
            BrierPoint {
                market: "1x2".into(),
                sample_size: 300,
                brier: 0.63,
            },
            // ou: +0.01 → nem riaszt.
            BrierPoint {
                market: "ou".into(),
                sample_size: 300,
                brier: 0.49,
            },
            // dc: kevés minta → nem riaszt.
            BrierPoint {
                market: "dc".into(),
                sample_size: 50,
                brier: 0.50,
            },
            // dnb: nincs korábbi mérés → nem riaszt.
            BrierPoint {
                market: "dnb".into(),
                sample_size: 300,
                brier: 0.30,
            },
        ];
        let alerts = brier_regressions(&prev, &curr);
        let markets: Vec<&str> = alerts.iter().map(|a| a.market.as_str()).collect();
        assert_eq!(markets, vec!["1x2"]);
        assert!((alerts[0].increase - 0.03).abs() < 1e-12);
    }

    #[test]
    fn default_arms_are_deterministic_and_cover_the_base_set() {
        let arms = default_arms();
        let names: Vec<&str> = arms.iter().map(|a| a.name.as_str()).collect();
        assert_eq!(names[0], "all-flat");
        assert!(names.contains(&"high-odds>=3.5"));
        assert!(
            names.contains(&"high-odds-3.5-5.0"),
            "a 3.5–5.0 sáv külön kar"
        );
        assert!(names.contains(&"draw-hunt"));
        assert!(names.contains(&"edge>=0.05"));
        assert!(names.contains(&"best-edge-per-match"));
        assert!(names.contains(&"market-dc"));
        assert!(names.contains(&"market-dnb"));
        assert!(!names.contains(&"market-odd-even"));
        assert!(names.contains(&"market-home-clean-sheet"));
        assert!(names.contains(&"market-away-clean-sheet"));
        // 2026-12-24: a bővített stratégia-családok minden piacra.
        for name in [
            "market-1x2",
            "market-ou",
            "market-btts",
            "1x2-home",
            "1x2-away",
            "ou-over",
            "ou-under",
            "btts-yes",
            "btts-no",
            "dnb-home",
            "dnb-away",
            "dc-home_draw",
            "dc-home_away",
            "dc-draw_away",
            "home-clean-sheet-yes",
            "away-clean-sheet-yes",
            "1x2-edge>=0.05",
            "ou-edge>=0.05",
            "btts-edge>=0.05",
            "dc-edge>=0.05",
            "dnb-edge>=0.05",
            "home-clean-sheet-edge>=0.05",
            "away-clean-sheet-edge>=0.05",
            "1x2-favorites<2.0",
            "away-clean-sheet-favorites<2.0",
            "prob>=0.50",
            "prob>=0.65",
        ] {
            assert!(names.contains(&name), "hiányzó kar: {name}");
        }
        assert!(
            !names
                .iter()
                .any(|n| n.starts_with("corners-") || n.starts_with("cards-")),
            "a nem árazott piacok nem kapnak külön kart"
        );
        assert_eq!(arms.len(), 51, "a készlet mérete rögzített");
        let mut unique = names.clone();
        unique.sort_unstable();
        unique.dedup();
        assert_eq!(unique.len(), names.len(), "minden kar-név egyedi");
        assert_eq!(
            names,
            default_arms()
                .iter()
                .map(|a| a.name.as_str())
                .collect::<Vec<_>>()
        );
    }

    #[test]
    fn market_edge_and_favorite_rules_filter_by_market_and_threshold() {
        // 1x2 home: p=0.99 → edge ~+0.48; 1x2 draw: p=0.20 → edge ~-0.3;
        // ou over 2.50 oddson, p=0.60 (edge ~+0.1).
        let cs = vec![
            cand(1, "1x2", "home", 1.50, 0.99, 0.5),
            cand(1, "1x2", "draw", 4.00, 0.20, 0.28),
            cand(2, "ou", "over", 1.90, 0.60, 0.5),
            cand(2, "ou", "under", 2.10, 0.40, 0.5),
        ];
        let one = score_arm(&arm("m", ArmRule::MarketEdge("1x2", 0.05)), &cs);
        assert_eq!(one.bets, 1, "csak az 1x2 magas edge-ű lába");
        let fav = score_arm(&arm("f", ArmRule::MarketOddsBelow("1x2", 2.0)), &cs);
        assert_eq!(fav.bets, 1, "csak az 1x2 favorit (odds < 2.0)");
        assert!((fav.avg_odds - 1.50).abs() < 1e-12);
        let fav_ou = score_arm(&arm("fo", ArmRule::MarketOddsBelow("ou", 2.0)), &cs);
        assert_eq!(fav_ou.bets, 1, "csak az ou favorit");
    }

    #[test]
    fn probability_band_uses_calibrated_probability() {
        // 1x2-n a kalibráció a magas p-t lehúzza: 0.60 → ~0.58, 0.80 → ~0.76.
        // A 0.50 küszöb mindkettőt átengedi, a 0.65 csak a 0.80-asat.
        let cs = vec![
            cand(1, "1x2", "home", 1.70, 0.60, 0.5),
            cand(1, "1x2", "away", 4.00, 0.20, 0.25),
            cand(2, "1x2", "home", 1.25, 0.80, 0.75),
        ];
        assert_eq!(
            score_arm(&arm("p50", ArmRule::ProbabilityAtLeast(0.50)), &cs).bets,
            2
        );
        assert_eq!(
            score_arm(&arm("p65", ArmRule::ProbabilityAtLeast(0.65)), &cs).bets,
            1
        );
    }
}
