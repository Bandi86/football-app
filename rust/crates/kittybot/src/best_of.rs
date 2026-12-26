//! Kitti Labor — napi „5 Best of” stratégia (2026-12-24).
//!
//! Minden nap az összes meccs és a hét árazott piac jelöltjei közül az
//! 1,50–2,00 közötti oddsú, kalibrált modell-valószínűség szerint legjobb
//! öt külön meccs adja a kombinált szelvényt. Lapos tét: 1 egység/szelvény.
//! Ez a modul tiszta: nem olvas adatbázist.

use std::collections::BTreeMap;

use chrono::NaiveDate;
use uuid::Uuid;

use crate::math::calibrated_probability;

/// A stratégia azonosítója.
pub const STRATEGY: &str = "best-of-5";
/// A stratégiában használt piacok (2026-12-24): csak 1x2, ou és btts.
pub const MARKETS: [&str; 3] = ["1x2", "ou", "btts"];
/// Egy kombinált szelvény lábainak száma.
pub const LEGS_PER_TICKET: usize = 5;
/// Az odds-sáv alsó határa (beleértve).
pub const MIN_ODDS: f64 = 1.5;
/// Az odds-sáv felső határa (beleértve).
pub const MAX_ODDS: f64 = 2.0;
/// Lapos tét: 1 egység minden szelvényre.
pub const STAKE: f64 = 1.0;

/// Egy mérhető stratégia-változat (láb-szám + odds-sáv).
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct StrategyConfig {
    /// Rövid azonosító a riporthoz.
    pub name: &'static str,
    pub legs_per_ticket: usize,
    pub min_odds: f64,
    pub max_odds: f64,
}

/// Az alapértelmezett (tárolt, napi) stratégia: 5 láb, 1,50–2,00.
pub const DEFAULT_STRATEGY: StrategyConfig = StrategyConfig {
    name: STRATEGY,
    legs_per_ticket: LEGS_PER_TICKET,
    min_odds: MIN_ODDS,
    max_odds: MAX_ODDS,
};

/// Összehasonlítható változatok (2026-12-26): a 5 láb mellett egy rövidebb,
/// alacsonyabb oddsú és egy napi egy tippes változat. Nem tárolódnak, csak a
/// riport hasonlítja össze őket ugyanazon a mintán.
pub const VARIANTS: [StrategyConfig; 3] = [
    DEFAULT_STRATEGY,
    StrategyConfig {
        name: "best-of-3",
        legs_per_ticket: 3,
        min_odds: 1.20,
        max_odds: 1.60,
    },
    StrategyConfig {
        name: "best-of-1",
        legs_per_ticket: 1,
        min_odds: 1.50,
        max_odds: 2.00,
    },
];

/// Egy jelölt láb a napi stratégia számára.
#[derive(Debug, Clone, PartialEq)]
pub struct BestOfCandidate {
    pub match_id: Uuid,
    pub match_date: NaiveDate,
    pub home: String,
    pub away: String,
    pub market: String,
    pub outcome: String,
    pub line: f64,
    /// Nyers modell-valószínűség (a kalibrációt a `probability()` alkalmazza).
    pub model_probability: f64,
    /// Kickoff előtti fogadási szorzó.
    pub odds: f64,
    /// Devigolt (margin nélküli) piaci valószínűség.
    pub fair_probability: f64,
    /// `core.match.status` (pl. `finished`, `canceled`).
    pub match_status: String,
    pub home_ft: Option<i16>,
    pub away_ft: Option<i16>,
}

impl BestOfCandidate {
    pub fn probability(&self) -> f64 {
        calibrated_probability(&self.market, self.model_probability)
    }

    pub fn edge(&self) -> f64 {
        self.probability() - self.fair_probability
    }

    pub fn in_odds_band(&self) -> bool {
        self.in_odds_band_of(&DEFAULT_STRATEGY)
    }

    pub fn in_odds_band_of(&self, config: &StrategyConfig) -> bool {
        self.odds.is_finite() && (config.min_odds..=config.max_odds).contains(&self.odds)
    }
}

/// Egy láb eredménye.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LegResult {
    Open,
    Won,
    Lost,
    Void,
}

impl LegResult {
    pub fn as_str(self) -> &'static str {
        match self {
            LegResult::Open => "open",
            LegResult::Won => "won",
            LegResult::Lost => "lost",
            LegResult::Void => "void",
        }
    }
}

/// A kombinált szelvény állapota.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TicketStatus {
    Open,
    Won,
    Lost,
}

impl TicketStatus {
    pub fn as_str(self) -> &'static str {
        match self {
            TicketStatus::Open => "open",
            TicketStatus::Won => "won",
            TicketStatus::Lost => "lost",
        }
    }
}

/// Egy kiválasztott láb a szelvényben.
#[derive(Debug, Clone, PartialEq)]
pub struct BestOfLeg {
    pub rank: usize,
    pub match_id: Uuid,
    pub home: String,
    pub away: String,
    pub market: String,
    pub outcome: String,
    pub line: f64,
    pub odds: f64,
    pub model_probability: f64,
    /// Kalibrált modell-valószínűség (a rangsor alapja).
    pub probability: f64,
    pub edge: f64,
    pub result: LegResult,
    pub explanation: String,
}

/// Egy napi kombinált szelvény.
#[derive(Debug, Clone, PartialEq)]
pub struct BestOfTicket {
    pub match_date: NaiveDate,
    pub legs: Vec<BestOfLeg>,
    pub combined_odds: f64,
    pub combined_probability: f64,
    pub status: TicketStatus,
    pub won_legs: usize,
    pub lost_legs: usize,
    pub void_legs: usize,
    pub open_legs: usize,
    /// Csak lezárt szelvénynél van értéke (`Open` → `None`).
    pub payout: Option<f64>,
    pub profit: Option<f64>,
}

/// Egy nap eredménye: szelvény vagy `no_ticket` (kevés jelölt).
#[derive(Debug, Clone, PartialEq)]
pub struct BestOfDay {
    pub match_date: NaiveDate,
    /// Az adott nap összes jelöltje (mind a hét piac, minden kimenetel).
    pub candidates: usize,
    /// A sávba eső külön meccsek száma (legfeljebb egy láb meccsenként).
    pub eligible_matches: usize,
    pub ticket: Option<BestOfTicket>,
}

/// Összesített sikeresség a napokból.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct BestOfSummary {
    pub days: usize,
    pub no_ticket_days: usize,
    pub tickets: usize,
    pub won_tickets: usize,
    pub lost_tickets: usize,
    pub open_tickets: usize,
    pub tips: usize,
    pub tips_won: usize,
    pub tips_lost: usize,
    pub tips_void: usize,
    pub staked: f64,
    pub payout: f64,
    pub profit: f64,
    pub roi: f64,
    /// Nyert lábak / (nyert + vesztett lábak); a void és nyitott nem számít.
    pub hit_rate: f64,
    /// Nyert szelvények / (nyert + vesztett szelvények).
    pub ticket_hit_rate: f64,
    /// A szelvények átlagos kombinált oddsa.
    pub avg_odds: f64,
}

/// A jelöltekből naponta kiválasztja a top 5 szelvényt.
///
/// A napok a `match_date` szerint rendezve jönnek vissza. Egy nap akkor is
/// szerepel, ha nincs szelvény (`no_ticket`), feltéve hogy volt jelölt.
pub fn build_days(candidates: &[BestOfCandidate]) -> Vec<BestOfDay> {
    build_days_with(candidates, &DEFAULT_STRATEGY)
}

/// Ugyanaz, adott stratégia-változattal (láb-szám, odds-sáv).
pub fn build_days_with(candidates: &[BestOfCandidate], config: &StrategyConfig) -> Vec<BestOfDay> {
    let mut by_day: BTreeMap<NaiveDate, Vec<&BestOfCandidate>> = BTreeMap::new();
    for candidate in candidates {
        by_day
            .entry(candidate.match_date)
            .or_default()
            .push(candidate);
    }

    by_day
        .into_iter()
        .map(|(match_date, day_candidates)| build_day(match_date, &day_candidates, config))
        .collect()
}

fn build_day(
    match_date: NaiveDate,
    candidates: &[&BestOfCandidate],
    config: &StrategyConfig,
) -> BestOfDay {
    let mut eligible: Vec<&BestOfCandidate> = candidates
        .iter()
        .copied()
        .filter(|c| c.in_odds_band_of(config) && c.model_probability.is_finite())
        .collect();
    // Determinisztikus sorrend: egyenlő valószínűségnél a kulcs dönt.
    eligible.sort_by(|a, b| {
        a.match_id
            .cmp(&b.match_id)
            .then_with(|| a.market.cmp(&b.market))
            .then_with(|| a.outcome.cmp(&b.outcome))
    });

    // Meccsenként a legnagyobb kalibrált valószínűségű láb.
    let mut best_per_match: BTreeMap<Uuid, &BestOfCandidate> = BTreeMap::new();
    for candidate in eligible {
        best_per_match
            .entry(candidate.match_id)
            .and_modify(|current| {
                if candidate.probability() > current.probability() {
                    *current = candidate;
                }
            })
            .or_insert(candidate);
    }
    let eligible_matches = best_per_match.len();

    let mut ranked: Vec<&BestOfCandidate> = best_per_match.into_values().collect();
    ranked.sort_by(|a, b| {
        b.probability()
            .total_cmp(&a.probability())
            .then_with(|| a.match_id.cmp(&b.match_id))
            .then_with(|| a.market.cmp(&b.market))
            .then_with(|| a.outcome.cmp(&b.outcome))
    });

    let ticket = if ranked.len() >= config.legs_per_ticket {
        Some(build_ticket(
            match_date,
            ranked.into_iter().take(config.legs_per_ticket),
            config,
        ))
    } else {
        None
    };

    BestOfDay {
        match_date,
        candidates: candidates.len(),
        eligible_matches,
        ticket,
    }
}

fn build_ticket<'a>(
    match_date: NaiveDate,
    selected: impl Iterator<Item = &'a BestOfCandidate>,
    config: &StrategyConfig,
) -> BestOfTicket {
    let mut legs = Vec::with_capacity(config.legs_per_ticket);
    for (index, candidate) in selected.enumerate() {
        let (result, explanation) = settle_candidate(candidate);
        legs.push(BestOfLeg {
            rank: index + 1,
            match_id: candidate.match_id,
            home: candidate.home.clone(),
            away: candidate.away.clone(),
            market: candidate.market.clone(),
            outcome: candidate.outcome.clone(),
            line: candidate.line,
            odds: candidate.odds,
            model_probability: candidate.model_probability,
            probability: candidate.probability(),
            edge: candidate.edge(),
            result,
            explanation,
        });
    }

    let combined_odds = legs.iter().fold(1.0, |acc, leg| acc * leg.odds);
    let combined_probability = legs.iter().fold(1.0, |acc, leg| acc * leg.probability);
    let won_legs = legs
        .iter()
        .filter(|leg| leg.result == LegResult::Won)
        .count();
    let lost_legs = legs
        .iter()
        .filter(|leg| leg.result == LegResult::Lost)
        .count();
    let void_legs = legs
        .iter()
        .filter(|leg| leg.result == LegResult::Void)
        .count();
    let open_legs = legs
        .iter()
        .filter(|leg| leg.result == LegResult::Open)
        .count();

    let status = if lost_legs > 0 {
        TicketStatus::Lost
    } else if open_legs > 0 {
        TicketStatus::Open
    } else {
        TicketStatus::Won
    };
    // Void láb 1,00 oddsszal számít: a nem-void nyertes lábak szorzata.
    let effective_odds = legs
        .iter()
        .filter(|leg| leg.result != LegResult::Void)
        .fold(1.0, |acc, leg| acc * leg.odds);
    let payout = match status {
        TicketStatus::Open => None,
        TicketStatus::Lost => Some(0.0),
        TicketStatus::Won => Some(STAKE * effective_odds),
    };
    let profit = payout.map(|payout| payout - STAKE);

    BestOfTicket {
        match_date,
        legs,
        combined_odds,
        combined_probability,
        status,
        won_legs,
        lost_legs,
        void_legs,
        open_legs,
        payout,
        profit,
    }
}

fn settle_candidate(candidate: &BestOfCandidate) -> (LegResult, String) {
    if matches!(
        candidate.match_status.as_str(),
        "canceled" | "postponed" | "abandoned"
    ) {
        return (
            LegResult::Void,
            format!(
                "void: meccs {} — 1.00 odds, nem vesztes",
                candidate.match_status
            ),
        );
    }
    let (Some(home), Some(away)) = (candidate.home_ft, candidate.away_ft) else {
        return (LegResult::Open, "nyitott: nincs végeredmény".to_string());
    };
    match football_prediction::market::settled(
        &candidate.market,
        &candidate.outcome,
        candidate.line,
        home,
        away,
    ) {
        Some(won) => {
            let result = if won { LegResult::Won } else { LegResult::Lost };
            let text = if won { "talált" } else { "nem talált" };
            (
                result,
                format!(
                    "{}/{} line={} {home}-{away}: {text}",
                    candidate.market, candidate.outcome, candidate.line
                ),
            )
        }
        None => (
            LegResult::Void,
            format!(
                "{}/{} line={} {home}-{away}: void (push/döntetlen) — 1.00 odds, nem vesztes",
                candidate.market, candidate.outcome, candidate.line
            ),
        ),
    }
}

/// Összesíti a napok eredményeit.
pub fn summarize(days: &[BestOfDay]) -> BestOfSummary {
    let mut summary = BestOfSummary::default();
    let mut odds_sum = 0.0;
    for day in days {
        summary.days += 1;
        let Some(ticket) = &day.ticket else {
            summary.no_ticket_days += 1;
            continue;
        };
        summary.tickets += 1;
        odds_sum += ticket.combined_odds;
        summary.tips += ticket.legs.len();
        summary.tips_won += ticket.won_legs;
        summary.tips_lost += ticket.lost_legs;
        summary.tips_void += ticket.void_legs;
        match ticket.status {
            TicketStatus::Won => summary.won_tickets += 1,
            TicketStatus::Lost => summary.lost_tickets += 1,
            TicketStatus::Open => summary.open_tickets += 1,
        }
        if let (Some(payout), Some(profit)) = (ticket.payout, ticket.profit) {
            summary.staked += STAKE;
            summary.payout += payout;
            summary.profit += profit;
        }
    }
    summary.roi = if summary.staked > 0.0 {
        summary.profit / summary.staked
    } else {
        0.0
    };
    let decided_tips = summary.tips_won + summary.tips_lost;
    summary.hit_rate = if decided_tips > 0 {
        summary.tips_won as f64 / decided_tips as f64
    } else {
        0.0
    };
    let decided_tickets = summary.won_tickets + summary.lost_tickets;
    summary.ticket_hit_rate = if decided_tickets > 0 {
        summary.won_tickets as f64 / decided_tickets as f64
    } else {
        0.0
    };
    summary.avg_odds = if summary.tickets > 0 {
        odds_sum / summary.tickets as f64
    } else {
        0.0
    };
    summary
}

#[cfg(test)]
mod tests {
    use super::*;

    fn day(s: &str) -> NaiveDate {
        NaiveDate::parse_from_str(s, "%Y-%m-%d").unwrap()
    }

    #[allow(clippy::too_many_arguments)]
    fn cand(
        match_no: u128,
        date: &str,
        market: &str,
        outcome: &str,
        odds: f64,
        p: f64,
        home_ft: Option<i16>,
        away_ft: Option<i16>,
    ) -> BestOfCandidate {
        BestOfCandidate {
            match_id: Uuid::from_u128(match_no),
            match_date: day(date),
            home: format!("H{match_no}"),
            away: format!("A{match_no}"),
            market: market.into(),
            outcome: outcome.into(),
            line: if market == "ou" { 2.5 } else { 0.0 },
            model_probability: p,
            odds,
            fair_probability: 1.0 / odds,
            match_status: "finished".into(),
            home_ft,
            away_ft,
        }
    }

    fn won_day(match_nos: std::ops::RangeInclusive<u128>, date: &str) -> Vec<BestOfCandidate> {
        match_nos
            .map(|i| cand(i, date, "1x2", "home", 2.0, 0.60, Some(2), Some(1)))
            .collect()
    }

    #[test]
    fn top_five_distinct_matches_in_odds_band_ranked_by_calibrated_probability() {
        let date = "2026-12-20";
        let candidates = vec![
            // m1: két sávos jelölt; csak a nagyobb valószínűségű kerülhet be.
            cand(1, date, "1x2", "home", 1.80, 0.75, Some(2), Some(1)),
            cand(1, date, "1x2", "draw", 1.90, 0.10, Some(2), Some(1)),
            // m2: alsó határ (1.50) belül.
            cand(2, date, "1x2", "home", 1.50, 0.70, Some(2), Some(1)),
            // m3: felső határ (2.00) belül.
            cand(3, date, "1x2", "home", 2.00, 0.65, Some(2), Some(1)),
            // m4: 1.49 kívül.
            cand(4, date, "1x2", "home", 1.49, 0.60, Some(2), Some(1)),
            // m5: 2.01 kívül.
            cand(5, date, "1x2", "home", 2.01, 0.55, Some(2), Some(1)),
            cand(6, date, "1x2", "home", 1.70, 0.50, Some(2), Some(1)),
            cand(7, date, "1x2", "home", 1.60, 0.45, Some(2), Some(1)),
            cand(8, date, "1x2", "home", 1.60, 0.40, Some(2), Some(1)),
        ];
        let days = build_days(&candidates);
        assert_eq!(days.len(), 1);
        let day = &days[0];
        assert_eq!(day.candidates, 9);
        assert_eq!(day.eligible_matches, 6, "m1,m2,m3,m6,m7,m8");
        let ticket = day.ticket.as_ref().expect("5 meccs van");
        let ids: Vec<u128> = ticket.legs.iter().map(|l| l.match_id.as_u128()).collect();
        assert_eq!(ids, vec![1, 2, 3, 6, 7]);
        assert_eq!(ticket.legs[0].rank, 1);
        assert_eq!(ticket.legs[0].outcome, "home", "m1 hazai lába nyer");
        assert!(
            !ticket
                .legs
                .iter()
                .any(|l| l.match_id.as_u128() == 1 && l.outcome == "draw"),
            "ugyanarra a meccsre csak egy láb kerülhet be"
        );
        for pair in ticket.legs.windows(2) {
            assert!(pair[0].probability >= pair[1].probability);
        }
        let expected_odds = 1.80 * 1.50 * 2.00 * 1.70 * 1.60;
        assert!((ticket.combined_odds - expected_odds).abs() < 1e-9);
    }

    #[test]
    fn variants_use_their_own_leg_count_and_odds_band() {
        let date = "2026-12-20";
        let candidates = vec![
            cand(1, date, "1x2", "home", 1.30, 0.60, Some(2), Some(1)),
            cand(2, date, "1x2", "home", 1.45, 0.55, Some(2), Some(1)),
            cand(3, date, "1x2", "home", 1.55, 0.50, Some(2), Some(1)),
            cand(4, date, "1x2", "home", 1.66, 0.45, Some(2), Some(1)),
        ];
        // best-of-3: 1,20–1,60 sáv, 3 láb; az 1,66 kívül esik.
        let days = build_days_with(&candidates, &VARIANTS[1]);
        let ticket = days[0].ticket.as_ref().expect("3 meccs a sávban");
        assert_eq!(ticket.legs.len(), 3);
        assert!(ticket.legs.iter().all(|leg| leg.odds <= 1.60));
        // best-of-1: 1,50–2,00 sáv, napi egy láb.
        let days = build_days_with(&candidates, &VARIANTS[2]);
        let ticket = days[0].ticket.as_ref().expect("4 meccs, 1 láb");
        assert_eq!(ticket.legs.len(), 1);
    }

    #[test]
    fn fewer_than_five_eligible_matches_has_no_ticket() {
        let date = "2026-12-20";
        let candidates: Vec<BestOfCandidate> = (1..=4)
            .map(|i| cand(i, date, "1x2", "home", 1.70, 0.50, Some(1), Some(0)))
            .collect();
        let days = build_days(&candidates);
        let day = &days[0];
        assert_eq!(day.eligible_matches, 4);
        assert!(day.ticket.is_none(), "4 meccshez nincs 5 lábas szelvény");
    }

    #[test]
    fn one_lost_leg_loses_ticket_and_void_counts_one_odds() {
        let date = "2026-12-20";
        // m1..m4: 2:1 → a hazai 1x2 nyer; m5: 0:1 → veszít.
        let mut candidates: Vec<BestOfCandidate> = (1..=4)
            .map(|i| {
                cand(
                    i,
                    date,
                    "1x2",
                    "home",
                    1.50 + i as f64 * 0.10,
                    0.70,
                    Some(2),
                    Some(1),
                )
            })
            .collect();
        candidates.push(cand(5, date, "1x2", "home", 1.90, 0.60, Some(0), Some(1)));
        let lost = build_days(&candidates)[0].ticket.clone().expect("ticket");
        assert_eq!(lost.status, TicketStatus::Lost);
        assert_eq!(lost.won_legs, 4);
        assert_eq!(lost.lost_legs, 1);
        assert_eq!(lost.payout, Some(0.0));
        assert_eq!(lost.profit, Some(-1.0));

        // m5 void (törölt meccs): a 4 nyertes láb kifizetése nyer.
        let mut void_candidates = candidates.clone();
        void_candidates[4].match_status = "canceled".into();
        void_candidates[4].home_ft = None;
        void_candidates[4].away_ft = None;
        let won = build_days(&void_candidates)[0]
            .ticket
            .clone()
            .expect("ticket");
        assert_eq!(won.status, TicketStatus::Won);
        assert_eq!(won.void_legs, 1);
        let expected_payout = 1.60 * 1.70 * 1.80 * 1.90;
        assert!(
            (won.payout.unwrap() - expected_payout).abs() < 1e-9,
            "payout={:?}",
            won.payout
        );
        assert!((won.profit.unwrap() - (expected_payout - 1.0)).abs() < 1e-9);

        // Hiányzó eredmény → nyitott szelvény, nem hamis nyerés/vesztés.
        let mut open_candidates = candidates.clone();
        open_candidates[4].home_ft = None;
        open_candidates[4].away_ft = None;
        open_candidates[4].match_status = "scheduled".into();
        let open = build_days(&open_candidates)[0]
            .ticket
            .clone()
            .expect("ticket");
        assert_eq!(open.status, TicketStatus::Open);
        assert_eq!(open.open_legs, 1);
        assert_eq!(open.payout, None);
        assert_eq!(open.profit, None);
    }

    #[test]
    fn summary_counts_leg_and_ticket_success() {
        let mut all = Vec::new();
        all.extend(build_days(&won_day(1..=5, "2026-12-20")));
        let mut lose = won_day(11..=15, "2026-12-21");
        lose[4].home_ft = Some(0);
        lose[4].away_ft = Some(1);
        all.extend(build_days(&lose));
        let short: Vec<BestOfCandidate> = (21..=24)
            .map(|i| cand(i, "2026-12-22", "1x2", "home", 1.70, 0.50, Some(1), Some(0)))
            .collect();
        all.extend(build_days(&short));

        let summary = summarize(&all);
        assert_eq!(summary.days, 3);
        assert_eq!(summary.no_ticket_days, 1);
        assert_eq!(summary.tickets, 2);
        assert_eq!(summary.won_tickets, 1);
        assert_eq!(summary.lost_tickets, 1);
        assert_eq!(summary.tips, 10);
        assert_eq!(summary.tips_won, 9);
        assert_eq!(summary.tips_lost, 1);
        assert_eq!(summary.tips_void, 0);
        assert!((summary.hit_rate - 0.9).abs() < 1e-9);
        assert!((summary.ticket_hit_rate - 0.5).abs() < 1e-9);
        let won_payout = 2.0_f64.powi(5);
        assert!((summary.payout - won_payout).abs() < 1e-9);
        assert!((summary.staked - 2.0).abs() < 1e-9);
        assert!((summary.profit - (won_payout - 2.0)).abs() < 1e-9);
        assert!((summary.roi - (won_payout - 2.0) / 2.0).abs() < 1e-9);
        assert!(
            (summary.avg_odds - 2.0_f64.powi(5)).abs() < 1e-9,
            "avg_odds={}",
            summary.avg_odds
        );
    }
}
