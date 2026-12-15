use chrono::{DateTime, NaiveDate, Utc};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

/// Egy kiválasztható (meccs, piac, kiválasztás) láb a modell valószínűségével
/// és a kiválasztáskori odds-szal.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Candidate {
    pub match_id: Uuid,
    pub home: String,
    pub away: String,
    pub market: String,
    pub outcome: String,
    pub line: f64,
    pub odds: f64,
    pub probability: f64,
    /// A piac devigolt (margin nélküli) valószínűsége erre a kimenetelre.
    /// A záró/legfrissebb quote-okból számolva; hiányában a `1/odds` a
    /// visszaesés, mert akkor nincs jobb piaci becslés.
    pub fair_probability: f64,
    pub model_version: String,
    pub source_code: String,
    pub source_record_key: String,
    pub source_url: String,
    pub observed_at: DateTime<Utc>,
    /// Hány külön forrás adott oddsot erre a lábra (lágy preferencia a rendezésben).
    pub odds_sources: i32,
}

impl Candidate {
    /// Kalibrált valószínűség (lásd `crate::math::calibrated_probability`).
    pub fn calibrated_probability(&self) -> f64 {
        crate::math::calibrated_probability(&self.market, self.probability)
    }

    /// `p_kalibrált - piaci fair p`: a kalibrált modell-érték a devigolt
    /// (margin nélküli) piaci valószínűség felett. A nyers `1/odds` a
    /// bukméker marginját is tartalmazza (1X2 ≈ 9–11%), ezért a fair p-hoz
    /// kell mérni; ha a fair p nem ismert, `1/odds` a visszaesés.
    /// A Kelly-tét a kalibrált p-t használja, az edge csak a küszöb/rangsor.
    pub fn edge(&self) -> f64 {
        if self.odds <= 1.0 {
            return f64::NEG_INFINITY;
        }
        let fair = if (0.0..=1.0).contains(&self.fair_probability) && self.fair_probability > 0.0 {
            self.fair_probability
        } else {
            1.0 / self.odds
        };
        self.calibrated_probability() - fair
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct PickLeg {
    pub match_id: Uuid,
    pub home: String,
    pub away: String,
    pub market: String,
    pub outcome: String,
    pub line: f64,
    pub odds: f64,
    pub model_probability: f64,
    pub edge: f64,
    pub source_url: String,
    pub observed_at: DateTime<Utc>,
    pub reason: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct PickSlip {
    pub date: NaiveDate,
    pub legs: Vec<PickLeg>,
    pub combined_odds: f64,
    pub combined_probability: f64,
    pub kelly_raw: f64,
    pub kelly_fraction: f64,
    pub stake: f64,
    pub rule_version: String,
    /// `"core"` vagy `"experiment"` (nyerés utáni piacteszt).
    pub kind: String,
    pub experiment_reason: String,
    /// `"mixed"`, `"draw"`, `"btts_over"`, `"home_over"`.
    pub theme: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct SettlementLeg {
    pub match_id: Uuid,
    pub market: String,
    pub outcome: String,
    pub correct: bool,
    /// `"graded"` vagy `"void"` — a void láb 1.00 odds, nem vesztes.
    pub result_kind: String,
    pub explanation: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct SlipWithSettlement {
    pub slip_id: Uuid,
    pub slip: PickSlip,
    pub status: String,
    pub payout: f64,
    /// Tényleges szorzó: a void lábak 1.00-zal számítanak.
    pub effective_odds: Option<f64>,
    pub settled_at: Option<DateTime<Utc>>,
    pub legs: Vec<SettlementLeg>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct LedgerRow {
    pub date: NaiveDate,
    pub opening: f64,
    pub stake_total: f64,
    pub payout_total: f64,
    pub closing: f64,
    pub drawdown: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Lesson {
    pub date: NaiveDate,
    pub scope: String,
    pub finding: String,
    pub evidence_url: String,
    pub next_action: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct ReplayRow {
    pub date: chrono::NaiveDate,
    pub stored_slips: usize,
    pub replay_slips: usize,
    pub stored_payout: f64,
    pub replay_payout: f64,
    pub note: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct ThemeStat {
    pub theme: String,
    /// Csak lezárt szelvények számítanak a profitba.
    pub slips: i64,
    pub open_slips: i64,
    pub wins: i64,
    pub staked: f64,
    pub payout: f64,
    pub profit: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct ThemeOverlap {
    pub first: String,
    pub second: String,
    /// Hány napon fordult elő a két téma együtt.
    pub days: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct BotDay {
    pub date: NaiveDate,
    pub status: String,
    /// A generálás döntési lánca (kulcs=érték párok, lásd repository::generate_day).
    /// A kliens ebből magyarázza a tétet és a kiválasztott ágat — nem számít újra.
    pub decision_notes: String,
    pub portfolio: f64,
    pub day_profit: f64,
    pub drawdown: f64,
    pub rule_version: String,
    pub slips: Vec<SlipWithSettlement>,
    pub ledger: Vec<LedgerRow>,
    pub lessons: Vec<Lesson>,
}
