//! Meccs-elemzés aggregátum (2026-12-16, app-reform 2b).
//!
//! Egyetlen válaszban adja a modell-piacokat, a kanonikus piaci oddsokat
//! (legjobb ár, implied esély, overround), a modell–piac eltérést (edge/EV),
//! a formát, H2H-t, pre-match mutatókat és a tabella-kontextust. Csak
//! olvasott, ellenőrzött adatot használ; a hiányzó részeket a `missing`
//! lista jelzi (nem 0-val pótol).

use std::collections::HashMap;

use anyhow::{Context, Result};
use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use sqlx::{FromRow, PgPool};
use utoipa::ToSchema;
use uuid::Uuid;

use crate::repositories::analytics::{PredictionRow, latest_prediction};
use crate::repositories::competition::CompetitionStandingRow;
use crate::repositories::match_detail::{
    FormEntry, H2HSummary, HeadToHeadEntry, PrematchStats, VenueRow, WeatherRow,
    fetch_match_detail, fetch_match_extras,
};

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct AnalysisModel {
    pub model_version: String,
    pub as_of: DateTime<Utc>,
    pub quality: String,
    pub inputs_hash: String,
    pub outcomes: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct AnalysisMarketOutcome {
    pub market: String,
    pub outcome: String,
    pub line: f64,
    pub best_price: f64,
    pub bookmaker: String,
    pub phase: String,
    pub source_code: String,
    pub captured_at: DateTime<Utc>,
    /// 1 / best_price (a piac saját, nyers implied esélye).
    pub raw_implied: f64,
    /// A piac kimeneteleire normalizált implied esély (overround nélkül);
    /// csak akkor van, ha a csoportban legalább 2 kimenetel van.
    pub market_probability: Option<f64>,
    pub model_probability: Option<f64>,
    pub model_fair_odds: Option<f64>,
    /// model_probability - market_probability (csak mindkettő meglétekor).
    pub edge: Option<f64>,
    /// model_probability * best_price - 1 (csak modell-esély esetén).
    pub expected_value: Option<f64>,
    /// A (market, line) csoport overroundja (sum(1/ár) - 1).
    pub group_overround: Option<f64>,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct AnalysisForm {
    pub home: Vec<FormEntry>,
    pub away: Vec<FormEntry>,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct AnalysisH2H {
    pub recent: Vec<HeadToHeadEntry>,
    pub summary: Option<H2HSummary>,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct AnalysisPrematch {
    pub home: PrematchStats,
    pub away: PrematchStats,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct AnalysisTableContext {
    pub home_position: Option<i64>,
    pub away_position: Option<i64>,
    pub table_slice: Vec<CompetitionStandingRow>,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct MatchAnalysis {
    pub match_id: Uuid,
    pub kickoff_at: DateTime<Utc>,
    pub kickoff_precision: String,
    pub status: String,
    pub competition_id: Uuid,
    pub competition_name: String,
    pub round_label: Option<String>,
    pub home_team_id: Uuid,
    pub away_team_id: Uuid,
    pub home_name: String,
    pub away_name: String,
    pub home_logo: Option<String>,
    pub away_logo: Option<String>,
    pub home_elo: Option<f64>,
    pub away_elo: Option<f64>,
    pub home_ft: Option<i16>,
    pub away_ft: Option<i16>,
    pub home_ht: Option<i16>,
    pub away_ht: Option<i16>,
    pub referee: Option<String>,
    pub venue: Option<VenueRow>,
    pub weather: Option<WeatherRow>,
    pub model: Option<AnalysisModel>,
    pub predictions: Vec<PredictionRow>,
    pub market_outcomes: Vec<AnalysisMarketOutcome>,
    pub form: AnalysisForm,
    pub h2h: AnalysisH2H,
    pub prematch: AnalysisPrematch,
    pub table: AnalysisTableContext,
    /// A hiányzó elemzés-részek neve (pl. "prediction", "odds", "form"),
    /// hogy a kliens őszinte üres állapotot mutasson.
    pub missing: Vec<String>,
    pub generated_at: DateTime<Utc>,
}

#[derive(Debug, Clone, FromRow)]
struct RawQuoteRow {
    market: String,
    outcome: String,
    line: f64,
    price: f64,
    bookmaker: String,
    phase: String,
    source_code: String,
    captured_at: DateTime<Utc>,
}

fn canonical_outcome(market: &str, outcome: &str) -> Option<(&'static str, &'static str)> {
    let m = market.trim().to_ascii_lowercase();
    let o = outcome.trim().to_ascii_lowercase();
    match m.as_str() {
        "1x2" => match o.as_str() {
            "home" => Some(("1x2", "home")),
            "draw" => Some(("1x2", "draw")),
            "away" => Some(("1x2", "away")),
            _ => None,
        },
        "dc" => match o.as_str() {
            "home_draw" => Some(("dc", "home_draw")),
            "home_away" => Some(("dc", "home_away")),
            "draw_away" => Some(("dc", "draw_away")),
            _ => None,
        },
        "double_chance" => match o.as_str() {
            "1x" => Some(("dc", "home_draw")),
            "12" => Some(("dc", "home_away")),
            "2x" | "x2" => Some(("dc", "draw_away")),
            _ => None,
        },
        "dnb" => match o.as_str() {
            "home" => Some(("dnb", "home")),
            "away" => Some(("dnb", "away")),
            _ => None,
        },
        "btts" => match o.as_str() {
            "yes" => Some(("btts", "yes")),
            "no" => Some(("btts", "no")),
            _ => None,
        },
        "ou" => match o.as_str() {
            "over" => Some(("ou", "over")),
            "under" => Some(("ou", "under")),
            _ => None,
        },
        "home_clean_sheet" => match o.as_str() {
            "yes" => Some(("home_clean_sheet", "yes")),
            "no" => Some(("home_clean_sheet", "no")),
            _ => None,
        },
        "away_clean_sheet" => match o.as_str() {
            "yes" => Some(("away_clean_sheet", "yes")),
            "no" => Some(("away_clean_sheet", "no")),
            _ => None,
        },
        _ => None,
    }
}

/// A modell és a piac összevetéséhez használt kanonikus piacok.
const CANONICAL_MARKETS_SQL: &str =
    "'1x2','ou','btts','dc','double_chance','dnb','home_clean_sheet','away_clean_sheet'";

/// Piaci implied esély és overround egy (market, line) csoporthoz.
///
/// A kölcsönösen kizáró piacoknál (1X2, BTTS, O/U, DNB, kapott gól nélkül)
/// az implied esélyek összege a normáló. A **kétesély (dc)** kimenetelei nem
/// kizáróak: 1X, 12, 2X mindegyike két egyetlen kimenetel összege, ezért a
/// három implied esély összege nagyjából 2 (nem 1) — az overround a felével
/// számolandó, és a valószínűségeket is ezzel a félösszeggel kell osztani.
/// Hiányos (nem 3 kimenetelű) kétesély-csoportnál nincs megbízható normáló:
/// ilyenkor mindkettő `None` (nem kitalált szám).
pub(crate) fn market_probability_and_overround(
    market: &str,
    raw_implied: f64,
    sum: f64,
    count: usize,
) -> (Option<f64>, Option<f64>) {
    if market == "dc" {
        if count < 3 || sum <= 0.0 {
            return (None, None);
        }
        let denom = sum / 2.0;
        return (Some(raw_implied / denom), Some(denom - 1.0));
    }
    if count < 2 || sum <= 0.0 {
        return (None, None);
    }
    (Some(raw_implied / sum), Some(sum - 1.0))
}

pub async fn fetch_match_analysis(pool: &PgPool, match_id: Uuid) -> Result<Option<MatchAnalysis>> {
    let (detail_res, predictions_res, quotes_res) = tokio::join!(
        fetch_match_detail(pool, match_id),
        latest_prediction(pool, match_id),
        fetch_canonical_quotes(pool, match_id),
    );
    let Some(detail) = detail_res? else {
        return Ok(None);
    };
    let predictions = predictions_res?;
    let raw_quotes = quotes_res?;
    let Some(extras) = fetch_match_extras(pool, match_id, detail.kickoff_at).await? else {
        return Ok(None);
    };

    // Modell-esélyek kulcsa: (market, outcome, line_bits).
    let mut model_map: HashMap<(String, String, u64), (f64, Option<f64>)> = HashMap::new();
    for row in &predictions {
        model_map.insert(
            (row.market.clone(), row.outcome.clone(), row.line.to_bits()),
            (row.probability, row.fair_odds),
        );
    }

    // Legjobb ár kanonikus kulcsonként (több forrás/bookmaker közül a max ár).
    let mut best: HashMap<(String, String, u64), (RawQuoteRow, f64, f64)> = HashMap::new();
    for q in raw_quotes {
        let Some((market, outcome)) = canonical_outcome(&q.market, &q.outcome) else {
            continue;
        };
        let line = if market == "ou" { q.line } else { 0.0 };
        if !q.price.is_finite() || q.price <= 1.0 {
            continue;
        }
        let key = (market.to_string(), outcome.to_string(), line.to_bits());
        let replace = match best.get(&key) {
            None => true,
            Some((old, price, _)) => {
                q.price > *price
                    || (q.price == *price
                        && (q.source_code.as_str(), q.bookmaker.as_str())
                            < (old.source_code.as_str(), old.bookmaker.as_str()))
            }
        };
        if replace {
            best.insert(key, (q, line, 0.0));
        }
    }

    // Csoportonkénti (market, line) implied összeg és overround.
    let mut group_sum: HashMap<(String, u64), f64> = HashMap::new();
    let mut group_count: HashMap<(String, u64), usize> = HashMap::new();
    for ((market, _outcome, line_bits), (q, _line, _)) in &best {
        let gkey = (market.clone(), *line_bits);
        *group_sum.entry(gkey.clone()).or_default() += 1.0 / q.price;
        *group_count.entry(gkey).or_default() += 1;
    }

    let mut market_outcomes: Vec<AnalysisMarketOutcome> = best
        .into_values()
        .map(|(q, line, _)| {
            let (market, outcome) = canonical_outcome(&q.market, &q.outcome)
                .expect("csak kanonikus kulcs kerül a mapbe");
            let raw_implied = 1.0 / q.price;
            let gkey = (market.to_string(), line.to_bits());
            let sum = group_sum.get(&gkey).copied().unwrap_or(raw_implied);
            let count = group_count.get(&gkey).copied().unwrap_or(1);
            let (market_probability, group_overround) =
                market_probability_and_overround(market, raw_implied, sum, count);
            let model_entry =
                model_map.get(&(market.to_string(), outcome.to_string(), line.to_bits()));
            let model_probability = model_entry.map(|(p, _)| *p);
            let model_fair_odds = model_entry
                .and_then(|(_, fair)| *fair)
                .or_else(|| model_probability.map(|p| (1.0 / p).max(1.000001)));
            let edge = match (model_probability, market_probability) {
                (Some(m), Some(mp)) => Some(m - mp),
                _ => None,
            };
            let expected_value = model_probability.map(|m| m * q.price - 1.0);
            AnalysisMarketOutcome {
                market: market.to_string(),
                outcome: outcome.to_string(),
                line,
                best_price: q.price,
                bookmaker: q.bookmaker,
                phase: q.phase,
                source_code: q.source_code,
                captured_at: q.captured_at,
                raw_implied,
                market_probability,
                model_probability,
                model_fair_odds,
                edge,
                expected_value,
                group_overround,
            }
        })
        .collect();
    market_outcomes.sort_by(|a, b| {
        (a.market.as_str(), a.line.to_bits(), a.outcome.as_str()).cmp(&(
            b.market.as_str(),
            b.line.to_bits(),
            b.outcome.as_str(),
        ))
    });

    let model = predictions.first().map(|first| AnalysisModel {
        model_version: first.model_version.clone(),
        as_of: first.as_of,
        quality: first.quality.clone(),
        inputs_hash: first.inputs_hash.clone(),
        outcomes: predictions.len(),
    });

    let mut missing = Vec::new();
    if predictions.is_empty() {
        missing.push("prediction".to_string());
    }
    if market_outcomes.is_empty() {
        missing.push("odds".to_string());
    }
    if extras.home_form.is_empty() && extras.away_form.is_empty() {
        missing.push("form".to_string());
    }
    if extras.head_to_head.is_empty() {
        missing.push("h2h".to_string());
    }
    if extras.home_prematch.matches == 0 && extras.away_prematch.matches == 0 {
        missing.push("prematch".to_string());
    }
    if extras.home_position.is_none()
        && extras.away_position.is_none()
        && extras.table_slice.is_empty()
    {
        missing.push("table".to_string());
    }
    if detail.insight.is_none() {
        missing.push("insight".to_string());
    }

    Ok(Some(MatchAnalysis {
        match_id: detail.id,
        kickoff_at: detail.kickoff_at,
        kickoff_precision: detail.kickoff_precision,
        status: detail.status,
        competition_id: detail.competition_id,
        competition_name: detail.competition_name,
        round_label: detail.round_label,
        home_team_id: detail.home_team_id,
        away_team_id: detail.away_team_id,
        home_name: detail.home_name,
        away_name: detail.away_name,
        home_logo: detail.home_logo,
        away_logo: detail.away_logo,
        home_elo: detail.home_elo,
        away_elo: detail.away_elo,
        home_ft: detail.home_ft,
        away_ft: detail.away_ft,
        home_ht: detail.home_ht,
        away_ht: detail.away_ht,
        referee: detail.referee,
        venue: detail.venue,
        weather: detail.weather,
        model,
        predictions,
        market_outcomes,
        form: AnalysisForm {
            home: extras.home_form,
            away: extras.away_form,
        },
        h2h: AnalysisH2H {
            recent: extras.head_to_head,
            summary: extras.h2h_summary,
        },
        prematch: AnalysisPrematch {
            home: extras.home_prematch,
            away: extras.away_prematch,
        },
        table: AnalysisTableContext {
            home_position: extras.home_position,
            away_position: extras.away_position,
            table_slice: extras.table_slice,
        },
        missing,
        generated_at: Utc::now(),
    }))
}

async fn fetch_canonical_quotes(pool: &PgPool, match_id: Uuid) -> Result<Vec<RawQuoteRow>> {
    let sql = format!(
        "SELECT DISTINCT ON (lower(q.market), lower(q.outcome), q.line, q.bookmaker, s.code)
                lower(q.market) AS market, lower(q.outcome) AS outcome,
                q.line::float8 AS line, q.price::float8 AS price,
                q.bookmaker, q.phase, s.code AS source_code, o.captured_at
           FROM fact.odds_quote q
           JOIN fact.odds_snapshot o
             ON o.match_id = q.match_id AND o.source_id = q.source_id
           JOIN ops.source s ON s.id = q.source_id
          WHERE q.match_id = $1
            AND lower(q.market) IN ({})
          ORDER BY lower(q.market), lower(q.outcome), q.line, q.bookmaker, s.code,
                   o.captured_at DESC",
        CANONICAL_MARKETS_SQL
    );
    sqlx::query_as::<_, RawQuoteRow>(&sql)
        .bind(match_id)
        .fetch_all(pool)
        .await
        .context("kanonikus odds-piacok lekérése")
}

#[cfg(test)]
mod probability_tests {
    use super::market_probability_and_overround;

    #[test]
    fn exclusive_market_normalises_by_sum_and_reports_overround() {
        let sum = 0.5 + 0.3 + 0.25;
        let (prob, overround) = market_probability_and_overround("1x2", 0.5, sum, 3);
        assert!((prob.unwrap() - 0.5 / sum).abs() < 1e-12);
        assert!((overround.unwrap() - 0.05).abs() < 1e-12);
    }

    #[test]
    fn double_chance_uses_half_sum_as_denominator() {
        // 1X=1.53, 12=1.21, 2X=1.28 → a nyers implied összeg ~2.26.
        let a = 1.0 / 1.53;
        let b = 1.0 / 1.21;
        let c = 1.0 / 1.28;
        let sum = a + b + c;
        let (prob, overround) = market_probability_and_overround("dc", a, sum, 3);
        let expected_denom = sum / 2.0;
        assert!((prob.unwrap() - a / expected_denom).abs() < 1e-12);
        assert!(prob.unwrap() < 1.0);
        assert!((overround.unwrap() - (expected_denom - 1.0)).abs() < 1e-12);
        assert!(overround.unwrap() < 0.2, "reális overround, nem 126%");
        // A három kimenetel valószínűsége 2-t ad (nem kizáróak).
        let total = sum / expected_denom;
        assert!((total - 2.0).abs() < 1e-12);
    }

    #[test]
    fn incomplete_double_chance_has_no_invented_probability() {
        let (prob, overround) = market_probability_and_overround("dc", 0.65, 1.3, 2);
        assert!(prob.is_none());
        assert!(overround.is_none());
    }
}
