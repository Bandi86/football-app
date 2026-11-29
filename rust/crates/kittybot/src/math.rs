use crate::model::{Candidate, PickLeg, PickSlip, SettlementLeg};

pub const RULE_VERSION: &str = "kittybot-2026-11-29.1";
pub const MIN_EDGE: f64 = 0.05;
pub const MIN_ODDS: f64 = 1.30;
pub const MAX_ODDS: f64 = 5.00;
pub const MIN_COMBINED_ODDS: f64 = 3.00;
pub const MAX_COMBINED_ODDS: f64 = 5.00;
pub const KELLY_FRACTION: f64 = 0.20;
pub const MIN_STAKE: f64 = 200.0;
pub const MAX_STAKE_PCT: f64 = 0.10;
pub const START_PORTFOLIO: f64 = 5_000.0;

/// Egy meccs eredménye a piac szempontjából. A sima piacok a 90 perces
/// (`home_ft`/`away_ft`) eredményt használják; a speciális piacok a
/// hosszabbítás utánit (`home_et`/`away_et`), ha van.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct MatchResultView {
    pub home_ft: Option<i16>,
    pub away_ft: Option<i16>,
    pub home_et: Option<i16>,
    pub away_et: Option<i16>,
    /// `canceled` / `postponed` / `abandoned` → a láb 1.00 odds, nem vesztes.
    pub status: Option<&'static str>,
}

impl MatchResultView {
    pub fn is_void(&self) -> bool {
        matches!(self.status, Some("canceled" | "postponed" | "abandoned"))
    }

    pub fn for_market(&self, market: &str) -> (Option<i16>, Option<i16>) {
        if is_special_market(market) && self.home_et.is_some() && self.away_et.is_some() {
            (self.home_et, self.away_et)
        } else {
            (self.home_ft, self.away_ft)
        }
    }

    pub fn phase(&self, market: &str) -> &'static str {
        if is_special_market(market) && self.home_et.is_some() && self.away_et.is_some() {
            "ET"
        } else {
            "90'"
        }
    }
}

/// Hosszabbítást csak a kifejezetten arra vonatkozó piacoknál számítunk bele.
pub fn is_special_market(market: &str) -> bool {
    let m = market.to_ascii_lowercase();
    m.starts_with("et")
        || m.starts_with("extra")
        || m.contains("extra_time")
        || m.contains("to_qualify")
        || m.contains("penalt")
}

/// A napi kiválasztás rugalmassága. A portfólió növekedése után több szelvény
/// és egy kísérleti piac is engedélyezett, de a teljes napi exponálás korlátos.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct SelectionConfig {
    pub max_slips: usize,
    pub max_daily_exposure_pct: f64,
    pub experiment: bool,
    /// Drawdown-védelem: 20% felett fél, 30% felett 30%-ra vágja a tétet.
    pub stake_multiplier: f64,
}

impl Default for SelectionConfig {
    fn default() -> Self {
        Self {
            max_slips: 1,
            max_daily_exposure_pct: MAX_STAKE_PCT,
            experiment: false,
            stake_multiplier: 1.0,
        }
    }
}

pub fn config_for(portfolio: f64, last_profit: f64, drawdown: f64) -> SelectionConfig {
    if drawdown >= 0.30 {
        return SelectionConfig {
            max_slips: 1,
            max_daily_exposure_pct: 0.05,
            experiment: false,
            stake_multiplier: 0.30,
        };
    }
    if drawdown >= 0.20 {
        return SelectionConfig {
            max_slips: 1,
            max_daily_exposure_pct: 0.10,
            experiment: false,
            stake_multiplier: 0.50,
        };
    }
    if portfolio > START_PORTFOLIO && last_profit > 0.0 {
        SelectionConfig {
            max_slips: 3,
            max_daily_exposure_pct: 0.25,
            experiment: true,
            stake_multiplier: 1.0,
        }
    } else if portfolio > START_PORTFOLIO {
        SelectionConfig {
            max_slips: 2,
            max_daily_exposure_pct: 0.20,
            experiment: false,
            stake_multiplier: 1.0,
        }
    } else {
        SelectionConfig::default()
    }
}

fn kelly_stake_fraction(
    odds: f64,
    probability: f64,
    portfolio: f64,
    fraction: f64,
) -> (f64, f64, f64) {
    if odds <= 1.0 || portfolio <= 0.0 || !(0.0..=1.0).contains(&probability) {
        return (0.0, 0.0, 0.0);
    }
    let b = odds - 1.0;
    let q = 1.0 - probability;
    let raw = ((b * probability - q) / b).max(0.0);
    let adjusted = raw * fraction;
    let cap = portfolio * MAX_STAKE_PCT;
    let stake = (portfolio * adjusted).clamp(MIN_STAKE.min(cap), cap);
    (raw, adjusted, stake)
}

/// Kelly-tét a scope 20%-os törtrészével.
pub fn kelly_stake(odds: f64, probability: f64, portfolio: f64) -> (f64, f64, f64) {
    kelly_stake_fraction(odds, probability, portfolio, KELLY_FRACTION)
}

/// A legjobb lábakból szelvényeket állít össze. Egy meccs csak egyszer
/// szerepelhet egy szelvényben; a szelvények nem fedik át egymás lábait.
/// A kombinált valószínűség a lábak szorzata (függetlenségi feltételezés).
pub fn select_slips(
    candidates: &[Candidate],
    date: chrono::NaiveDate,
    portfolio: f64,
    config: SelectionConfig,
) -> Vec<PickSlip> {
    let mut by_match: std::collections::HashMap<uuid::Uuid, Candidate> =
        std::collections::HashMap::new();
    for c in candidates {
        if is_special_market(&c.market)
            || c.edge() < MIN_EDGE
            || !(MIN_ODDS..=MAX_ODDS).contains(&c.odds)
        {
            continue;
        }
        let keep = by_match
            .get(&c.match_id)
            .is_none_or(|best| c.edge() > best.edge());
        if keep {
            by_match.insert(c.match_id, c.clone());
        }
    }
    let mut pool: Vec<Candidate> = by_match.into_values().collect();
    pool.sort_by(|a, b| b.edge().total_cmp(&a.edge()));
    // Csak a legnagyobb edge-ű lábakból merítve előfordulhat, hogy minden
    // odds 2,4 felett van és két láb szorzata már túllépi az 5-ös sávot.
    // Ezért a legjobb edge-űek mellé felvesszük a legalacsonyabb oddsú,
    // még pozitív edge-ű lábakat is — ezek nélkül `no_bet` lenne a nap.
    let mut shortlist = pool.iter().take(24).cloned().collect::<Vec<_>>();
    let mut cheap: Vec<Candidate> = pool.iter().filter(|c| c.odds <= 2.10).cloned().collect();
    cheap.sort_by(|a, b| a.odds.total_cmp(&b.odds));
    for c in cheap.into_iter().take(12) {
        if !shortlist.iter().any(|s| s.match_id == c.match_id) {
            shortlist.push(c);
        }
    }
    pool = shortlist;
    if pool.len() < 2 {
        return Vec::new();
    }

    let mut combos: Vec<(f64, f64, Vec<&Candidate>)> = Vec::new();
    for size in 2..=4 {
        if pool.len() < size {
            break;
        }
        let mut idx: Vec<usize> = (0..size).collect();
        loop {
            let legs: Vec<&Candidate> = idx.iter().map(|i| &pool[*i]).collect();
            let odds = legs.iter().fold(1.0, |acc, c| acc * c.odds);
            let prob = legs.iter().fold(1.0, |acc, c| acc * c.probability);
            if (MIN_COMBINED_ODDS..=MAX_COMBINED_ODDS).contains(&odds)
                && prob - 1.0 / odds >= MIN_EDGE * 0.5
            {
                combos.push((prob - 1.0 / odds, odds, legs));
            }
            if !next_combination(&mut idx, pool.len()) {
                break;
            }
        }
    }
    let base = build_slips(combos, date, portfolio, config);
    let spent: f64 = base.iter().map(|s| s.stake).sum();
    let mut all = base;
    all.extend(theme_slips(candidates, date, portfolio, config, spent));
    all
}

fn next_combination(idx: &mut [usize], n: usize) -> bool {
    let k = idx.len();
    let mut pos = k;
    loop {
        if pos == 0 {
            return false;
        }
        pos -= 1;
        if idx[pos] < n - k + pos {
            idx[pos] += 1;
            for j in pos + 1..k {
                idx[j] = idx[j - 1] + 1;
            }
            return true;
        }
    }
}

fn build_slips(
    mut combos: Vec<(f64, f64, Vec<&Candidate>)>,
    date: chrono::NaiveDate,
    portfolio: f64,
    config: SelectionConfig,
) -> Vec<PickSlip> {
    combos.sort_by(|a, b| b.0.total_cmp(&a.0));
    let mut used: Vec<uuid::Uuid> = Vec::new();
    let mut core_markets: Vec<String> = Vec::new();
    let mut out = Vec::new();
    let exposure_cap = portfolio * config.max_daily_exposure_pct;
    let mut spent = 0.0;
    let mut experiments = 0;

    for (_, odds, legs) in combos {
        if out.len() >= config.max_slips || spent >= exposure_cap {
            break;
        }
        if legs.iter().any(|c| used.contains(&c.match_id)) {
            continue;
        }
        let prob = legs.iter().fold(1.0, |acc, c| acc * c.probability);
        let is_experiment = config.experiment
            && !out.is_empty()
            && experiments < 1
            && legs.iter().any(|c| !core_markets.contains(&c.market));
        let fraction = if is_experiment {
            KELLY_FRACTION * 0.5
        } else {
            KELLY_FRACTION
        };
        let (raw, adjusted, base_stake) = kelly_stake_fraction(odds, prob, portfolio, fraction);
        let stake = (base_stake * config.stake_multiplier).max(100.0);
        if stake <= 0.0 || spent + stake > exposure_cap {
            continue;
        }
        let pick_legs: Vec<PickLeg> = legs
            .iter()
            .map(|c| PickLeg {
                match_id: c.match_id,
                home: c.home.clone(),
                away: c.away.clone(),
                market: c.market.clone(),
                outcome: c.outcome.clone(),
                line: c.line,
                odds: c.odds,
                model_probability: c.probability,
                edge: c.edge(),
                source_url: c.source_url.clone(),
                observed_at: c.observed_at,
                reason: format!(
                    "model {} p={:.3}, odds={:.2}, edge={:.3}",
                    c.model_version,
                    c.probability,
                    c.odds,
                    c.edge()
                ),
            })
            .collect();
        used.extend(legs.iter().map(|c| c.match_id));
        if is_experiment {
            experiments += 1;
        } else {
            for c in &legs {
                if !core_markets.contains(&c.market) {
                    core_markets.push(c.market.clone());
                }
            }
        }
        spent += stake;
        out.push(PickSlip {
            date,
            legs: pick_legs,
            combined_odds: odds,
            combined_probability: prob,
            kelly_raw: raw,
            kelly_fraction: adjusted,
            stake,
            rule_version: RULE_VERSION.to_string(),
            kind: if is_experiment { "experiment" } else { "core" }.to_string(),
            experiment_reason: if is_experiment {
                "portfolio növekedett: új piac tesztelése, fél Kelly".to_string()
            } else {
                String::new()
            },
            theme: "mixed".into(),
        });
    }
    out
}

/// Egy láb eredménye: sima piacnál 90 perc, speciális piacnál hosszabbítás.
pub fn settle_leg(
    market: &str,
    outcome: &str,
    line: f64,
    result: MatchResultView,
) -> (bool, String) {
    if result.is_void() {
        return (
            false,
            format!(
                "void: meccs {} — 1.00 odds, nem vesztes",
                result.status.unwrap_or("elmaradt")
            ),
        );
    }
    let (home, away) = result.for_market(market);
    let (Some(h), Some(a)) = (home, away) else {
        return (false, "no_result: nincs végeredmény".to_string());
    };
    let ok = match market {
        "1x2" => match outcome {
            "home" => h > a,
            "draw" => h == a,
            "away" => h < a,
            _ => return (false, format!("unknown_outcome: {outcome}")),
        },
        "ou" => {
            let total = (h + a) as f64;
            match outcome {
                "over" => total > line,
                "under" => total < line,
                _ => return (false, format!("unknown_outcome: {outcome}")),
            }
        }
        "btts" => match outcome {
            "yes" => h > 0 && a > 0,
            "no" => h == 0 || a == 0,
            _ => return (false, format!("unknown_outcome: {outcome}")),
        },
        "ah" => match outcome {
            "home" => (h as f64) + line > (a as f64),
            "away" => (h as f64) + line < (a as f64),
            _ => return (false, format!("unknown_outcome: {outcome}")),
        },
        // Speciális piacok: a hosszabbítás utáni állás (`et`) számít.
        "et_1x2" | "extra_time_1x2" => match outcome {
            "home" => h > a,
            "draw" => h == a,
            "away" => h < a,
            _ => return (false, format!("unknown_outcome: {outcome}")),
        },
        _ => return (false, format!("unsupported_market: {market}")),
    };
    let text = if ok { "talált" } else { "nem talált" };
    (
        ok,
        format!(
            "{market}/{outcome} line={line} {h}-{a} ({}): {text}",
            result.phase(market)
        ),
    )
}

/// A tényleges szorzó: a void lábak 1.00-tal számítanak, a graded lábak
/// oddsát összeszorozzuk. Ha mind void, az eredmény 1.00 (tét vissza).
pub fn effective_odds(slip: &PickSlip, legs: &[SettlementLeg]) -> f64 {
    if legs.len() != slip.legs.len() {
        return 1.0;
    }
    slip.legs
        .iter()
        .zip(legs.iter())
        .fold(1.0, |acc, (leg, s)| {
            if s.result_kind == "void" {
                acc
            } else {
                acc * leg.odds
            }
        })
}

/// Egy graded hibás láb → 0 nyeremény; void láb nem rontja a szelvényt.
pub fn slip_payout(slip: &PickSlip, legs: &[SettlementLeg]) -> f64 {
    if legs.len() != slip.legs.len() || legs.iter().any(|l| l.result_kind != "void" && !l.correct) {
        return 0.0;
    }
    slip.stake * effective_odds(slip, legs)
}

pub fn settlement_legs(slip: &PickSlip, results: &[MatchResultView]) -> Vec<SettlementLeg> {
    slip.legs
        .iter()
        .zip(results.iter())
        .map(|(leg, r)| {
            let (correct, explanation) = settle_leg(&leg.market, &leg.outcome, leg.line, *r);
            SettlementLeg {
                match_id: leg.match_id,
                market: leg.market.clone(),
                outcome: leg.outcome.clone(),
                correct,
                result_kind: if r.is_void() { "void" } else { "graded" }.to_string(),
                explanation,
            }
        })
        .collect()
}

/// Ugyanarra a meccsre szóló kombinált piacok. A közös valószínűséget a
/// két egypiaci modell-valószínűség **alsó korlátjával** becsüljük
/// (`min(p1,p2)`), tehát konzervatív; a szorzó a két odds szorzata.
/// Ez kísérleti téma, nem core döntés.
pub fn combined_candidates(candidates: &[Candidate]) -> Vec<Candidate> {
    let mut out = Vec::new();
    for c in candidates {
        let (need_market, need_outcome, new_market, new_outcome) =
            match (c.market.as_str(), c.outcome.as_str()) {
                ("btts", "yes") => ("ou", "over", "btts_over", "yes"),
                ("1x2", "home") => ("ou", "over", "home_over", "home"),
                _ => continue,
            };
        let Some(other) = candidates.iter().find(|o| {
            o.match_id == c.match_id && o.market == need_market && o.outcome == need_outcome
        }) else {
            continue;
        };
        let odds = c.odds * other.odds;
        let p = c.probability.min(other.probability);
        if !(MIN_ODDS..=MAX_ODDS).contains(&odds) || p - 1.0 / odds < MIN_EDGE {
            continue;
        }
        let mut combined = c.clone();
        combined.market = new_market.into();
        combined.outcome = new_outcome.into();
        combined.odds = odds;
        combined.probability = p;
        combined.model_version = format!("min-bound({}+{})", c.market, other.market);
        combined.source_url = format!("{} | {}", c.source_url, other.source_url);
        out.push(combined);
    }
    out
}

/// Döntetlen- és kombinált-piac témák: csak kísérleti módban, legfeljebb
/// egy-egy szelvény, a napi exponálási korlát betartásával.
pub fn theme_slips(
    candidates: &[Candidate],
    date: chrono::NaiveDate,
    portfolio: f64,
    config: SelectionConfig,
    spent: f64,
) -> Vec<PickSlip> {
    if !config.experiment {
        return Vec::new();
    }
    let cap = portfolio * config.max_daily_exposure_pct;
    let mut out = Vec::new();
    let mut current_spent = spent;

    let mut draw: Vec<&Candidate> = candidates
        .iter()
        .filter(|c| {
            c.market == "1x2"
                && c.outcome == "draw"
                && (MIN_COMBINED_ODDS..=MAX_COMBINED_ODDS).contains(&c.odds)
                && c.edge() >= MIN_EDGE
        })
        .collect();
    draw.sort_by(|a, b| b.edge().total_cmp(&a.edge()));
    draw.dedup_by_key(|c| c.match_id);

    let mut themed: Vec<(String, &Candidate)> = Vec::new();
    if let Some(c) = draw.first() {
        themed.push(("draw".into(), *c));
    }
    let combined = combined_candidates(candidates);
    for market in ["btts_over", "home_over"] {
        if let Some(c) = combined
            .iter()
            .filter(|c| {
                c.market == market && (MIN_COMBINED_ODDS..=MAX_COMBINED_ODDS).contains(&c.odds)
            })
            .max_by(|a, b| a.edge().total_cmp(&b.edge()))
        {
            themed.push((market.into(), c));
        }
    }

    for (theme, c) in themed {
        if out.len() >= 2 || current_spent >= cap {
            break;
        }
        let (raw, adjusted, base) =
            kelly_stake_fraction(c.odds, c.probability, portfolio, KELLY_FRACTION * 0.5);
        let stake = (base * config.stake_multiplier).max(100.0);
        if current_spent + stake > cap {
            continue;
        }
        current_spent += stake;
        out.push(PickSlip {
            date,
            legs: vec![PickLeg {
                match_id: c.match_id,
                home: c.home.clone(),
                away: c.away.clone(),
                market: c.market.clone(),
                outcome: c.outcome.clone(),
                line: c.line,
                odds: c.odds,
                model_probability: c.probability,
                edge: c.edge(),
                source_url: c.source_url.clone(),
                observed_at: c.observed_at,
                reason: format!("theme={theme}; {}", c.model_version),
            }],
            combined_odds: c.odds,
            combined_probability: c.probability,
            kelly_raw: raw,
            kelly_fraction: adjusted,
            stake,
            rule_version: RULE_VERSION.into(),
            kind: "experiment".into(),
            experiment_reason: format!("{theme} téma kísérlete"),
            theme,
        });
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use chrono::{TimeZone, Utc};

    fn cand(m: u32, market: &str, outcome: &str, odds: f64, p: f64) -> Candidate {
        Candidate {
            match_id: uuid::Uuid::from_u128(m as u128),
            home: format!("H{m}"),
            away: format!("A{m}"),
            market: market.into(),
            outcome: outcome.into(),
            line: 0.0,
            odds,
            probability: p,
            model_version: "test".into(),
            source_code: "research".into(),
            source_record_key: format!("fm:{m}"),
            source_url: format!("https://www.fotmob.com/match/{m}"),
            observed_at: Utc.timestamp_opt(1_800_000_000, 0).unwrap(),
        }
    }

    fn slip(legs: Vec<PickLeg>, stake: f64) -> PickSlip {
        PickSlip {
            date: chrono::NaiveDate::from_ymd_opt(2026, 11, 28).unwrap(),
            legs,
            combined_odds: 4.0,
            combined_probability: 0.3,
            kelly_raw: 0.1,
            kelly_fraction: 0.02,
            stake,
            rule_version: RULE_VERSION.into(),
            kind: "core".into(),
            experiment_reason: String::new(),
            theme: "mixed".into(),
        }
    }

    #[test]
    fn kelly_respects_fraction_and_caps() {
        let (raw, frac, stake) = kelly_stake(4.0, 0.40, 5_000.0);
        assert!(raw > 0.0);
        assert!((frac - raw * KELLY_FRACTION).abs() < 1e-9);
        assert!((MIN_STAKE..=5_000.0 * MAX_STAKE_PCT + 1e-9).contains(&stake));
    }

    #[test]
    fn high_odds_shortlist_still_finds_three_to_five_combination() {
        let cs = vec![
            cand(20, "1x2", "away", 3.90, 0.70),
            cand(21, "1x2", "away", 3.50, 0.65),
            cand(22, "1x2", "home", 1.30, 0.85),
            cand(23, "1x2", "home", 1.40, 0.80),
            cand(24, "1x2", "away", 3.20, 0.60),
        ];
        let slips = select_slips(
            &cs,
            chrono::NaiveDate::from_ymd_opt(2026, 11, 29).unwrap(),
            5_000.0,
            config_for(5_000.0, 0.0, 0.0),
        );
        assert!(
            !slips.is_empty(),
            "két alacsony oddsú láb nélkül a sáv üres lenne"
        );
        assert!(slips.iter().all(|s| (3.0..=5.0).contains(&s.combined_odds)));
    }

    #[test]
    fn theme_slips_include_draw_and_same_match_combinations() {
        let cs = vec![
            cand(10, "ou", "over", 1.8, 0.62),
            cand(10, "btts", "yes", 1.9, 0.60),
            cand(11, "1x2", "draw", 3.5, 0.40),
            cand(12, "1x2", "home", 2.0, 0.60),
            cand(13, "ou", "over", 1.9, 0.60),
            cand(14, "btts", "yes", 2.0, 0.58),
        ];
        let slips = select_slips(
            &cs,
            chrono::NaiveDate::from_ymd_opt(2026, 11, 28).unwrap(),
            6_000.0,
            config_for(6_000.0, 500.0, 0.0),
        );
        let themes: Vec<&str> = slips.iter().map(|s| s.theme.as_str()).collect();
        assert!(themes.contains(&"draw"), "themes={themes:?}");
        assert!(themes.contains(&"btts_over"), "themes={themes:?}");
    }

    #[test]
    fn drawdown_cuts_stake_and_disables_experiment() {
        let mild = config_for(6_000.0, 500.0, 0.10);
        assert_eq!(mild.stake_multiplier, 1.0);
        assert!(mild.experiment);
        let mid = config_for(6_000.0, 500.0, 0.25);
        assert_eq!(mid.stake_multiplier, 0.5);
        assert!(!mid.experiment);
        let deep = config_for(6_000.0, 500.0, 0.35);
        assert_eq!(deep.stake_multiplier, 0.3);
        assert_eq!(deep.max_slips, 1);
    }

    #[test]
    fn kelly_no_bet_without_edge() {
        let (_, frac, _) = kelly_stake(2.0, 0.40, 5_000.0);
        assert_eq!(frac, 0.0);
    }

    #[test]
    fn selection_respects_odds_window_and_unique_matches() {
        let cs = vec![
            cand(1, "1x2", "home", 1.9, 0.60),
            cand(2, "1x2", "away", 2.1, 0.55),
            cand(3, "ou", "over", 1.8, 0.62),
            cand(4, "btts", "yes", 2.0, 0.58),
            cand(5, "ou", "under", 2.0, 0.60),
            cand(6, "btts", "no", 1.9, 0.60),
        ];
        let slips = select_slips(
            &cs,
            chrono::NaiveDate::from_ymd_opt(2026, 11, 28).unwrap(),
            5_000.0,
            config_for(6_000.0, 500.0, 0.0),
        );
        assert!(!slips.is_empty());
        assert!(slips.len() <= 3);
        assert!(slips.iter().any(|s| s.kind == "experiment"));
        for s in &slips {
            assert!((MIN_COMBINED_ODDS..=MAX_COMBINED_ODDS).contains(&s.combined_odds));
            let mut ids: Vec<_> = s.legs.iter().map(|l| l.match_id).collect();
            ids.sort();
            ids.dedup();
            assert_eq!(ids.len(), s.legs.len());
        }
    }

    #[test]
    fn ninety_minutes_used_for_standard_markets() {
        let result = MatchResultView {
            home_ft: Some(1),
            away_ft: Some(1),
            home_et: Some(2),
            away_et: Some(2),
            status: None,
        };
        // 1X2: 90 percre döntetlen
        assert!(settle_leg("1x2", "draw", 0.0, result).0);
        assert!(!settle_leg("1x2", "home", 0.0, result).0);
        // OU a 90 perces 2 gólra
        assert!(settle_leg("ou", "under", 2.5, result).0);
        assert!(!settle_leg("ou", "over", 2.5, result).0);
        // Speciális piac a hosszabbítás utáni 2-2-re
        assert!(settle_leg("et_1x2", "draw", 0.0, result).0);
        assert!(settle_leg("et_1x2", "draw", 0.0, result).1.contains("ET"));
        assert!(!is_special_market("btts") && !is_special_market("1x2"));
    }

    #[test]
    fn settlement_one_bad_leg_zeroes_payout() {
        let leg = PickLeg {
            match_id: uuid::Uuid::nil(),
            home: "H".into(),
            away: "A".into(),
            market: "1x2".into(),
            outcome: "home".into(),
            line: 0.0,
            odds: 2.0,
            model_probability: 0.6,
            edge: 0.1,
            source_url: "https://example.test".into(),
            observed_at: Utc.timestamp_opt(1_800_000_000, 0).unwrap(),
            reason: "test".into(),
        };
        let bad = SettlementLeg {
            match_id: leg.match_id,
            market: "1x2".into(),
            outcome: "home".into(),
            correct: false,
            result_kind: "graded".into(),
            explanation: "x".into(),
        };
        assert_eq!(slip_payout(&slip(vec![leg], 200.0), &[bad]), 0.0);
    }

    #[test]
    fn market_resolution() {
        let r = MatchResultView {
            home_ft: Some(2),
            away_ft: Some(1),
            home_et: None,
            away_et: None,
            status: None,
        };
        assert!(settle_leg("1x2", "home", 0.0, r).0);
        assert!(!settle_leg("1x2", "draw", 0.0, r).0);
        assert!(settle_leg("ou", "over", 2.5, r).0);
        let (ok, why) = settle_leg("unknown", "x", 0.0, r);
        assert!(!ok && why.contains("unsupported"));
        let pending = MatchResultView {
            home_ft: None,
            away_ft: None,
            home_et: None,
            away_et: None,
            status: None,
        };
        assert!(!settle_leg("1x2", "home", 0.0, pending).0);
    }

    #[test]
    fn void_leg_is_odds_one_not_a_loss() {
        let void = MatchResultView {
            home_ft: None,
            away_ft: None,
            home_et: None,
            away_et: None,
            status: Some("canceled"),
        };
        let leg = PickLeg {
            match_id: uuid::Uuid::nil(),
            home: "H".into(),
            away: "A".into(),
            market: "1x2".into(),
            outcome: "home".into(),
            line: 0.0,
            odds: 2.0,
            model_probability: 0.6,
            edge: 0.1,
            source_url: "https://example.test".into(),
            observed_at: Utc.timestamp_opt(1_800_000_000, 0).unwrap(),
            reason: "test".into(),
        };
        let s = slip(vec![leg], 200.0);
        let settled = settlement_legs(&s, &[void]);
        assert_eq!(settled[0].result_kind, "void");
        assert!(settled[0].explanation.contains("1.00"));
        assert_eq!(effective_odds(&s, &settled), 1.0);
        // Minden láb void: a tét visszajár, nem vesztes.
        assert_eq!(slip_payout(&s, &settled), 200.0);
    }
}
