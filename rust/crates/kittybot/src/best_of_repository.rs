//! Kitti Labor — „5 Best of” adatbetöltés (2026-12-24).
//!
//! Csak olvas: a produkciós modellverzió napi jelöltjeit köti össze a
//! kickoff előtti utolsó piaci árral és a 90 perces eredménnyel. A tiszta
//! kiválasztás és pontozás a `best_of` modulban van.

use anyhow::{Context, Result};
use chrono::{Duration, NaiveDate};
use football_prediction::market;
use football_storage::repositories::analytics;
use sqlx::{FromRow, PgPool};
use uuid::Uuid;

use crate::best_of::{self, BestOfCandidate, BestOfDay, BestOfSummary};
use crate::lab_repository::MarketPrices;

/// Egy backtest-riport a napi „5 Best of” stratégiára.
#[derive(Debug, Clone, PartialEq)]
pub struct BestOfReport {
    pub model_version: String,
    pub from: NaiveDate,
    pub to: NaiveDate,
    pub markets: Vec<String>,
    pub days: Vec<BestOfDay>,
    pub summary: BestOfSummary,
}

/// Piaci árak a `from..=to` napokra (UTC kickoff dátum), a lezárt és a még
/// nyitott meccsekre is. Ugyanaz a fair-számítás, mint a laborban.
async fn fetch_market_prices_all(
    pool: &PgPool,
    from: NaiveDate,
    to: NaiveDate,
    markets: &[&str],
) -> Result<MarketPrices> {
    let cutoff = from
        .and_hms_opt(0, 0, 0)
        .context("érvénytelen kezdő nap")?
        .and_utc()
        - Duration::microseconds(1);
    let until = to
        .succ_opt()
        .context("dátum-túlcsordulás")?
        .and_hms_opt(0, 0, 0)
        .context("érvénytelen záró nap")?
        .and_utc()
        - Duration::microseconds(1);

    let mut odds: MarketPrices = std::collections::HashMap::new();
    for market_name in markets {
        let Some(outcomes) = market::canonical_outcomes(market_name) else {
            continue;
        };
        let samples = analytics::prematch_market_samples(pool, cutoff, until, market_name)
            .await
            .with_context(|| format!("korai piaci árak lekérése: {market_name}"))?;
        for sample in samples {
            let mut prices = vec![sample.odds_a, sample.odds_b];
            if let Some(third) = sample.odds_c {
                prices.push(third);
            }
            if prices.len() != outcomes.len() {
                continue;
            }
            let Some(fair) = market::fair_probabilities(market_name, &prices) else {
                continue;
            };
            for (index, outcome) in outcomes.iter().enumerate() {
                odds.insert(
                    (
                        sample.match_id,
                        (*market_name).to_string(),
                        (*outcome).to_string(),
                    ),
                    (prices[index], fair[index]),
                );
            }
        }
    }
    Ok(odds)
}

#[derive(Debug, FromRow)]
struct CandidateRow {
    match_id: Uuid,
    kickoff_at: chrono::DateTime<chrono::Utc>,
    status: String,
    home: String,
    away: String,
    market: String,
    outcome: String,
    line: f64,
    probability: f64,
    home_ft: Option<i16>,
    away_ft: Option<i16>,
}

/// A napi jelöltek betöltése (predikció + kickoff előtti ár + eredmény).
async fn fetch_candidates(
    pool: &PgPool,
    model_version: &str,
    from: NaiveDate,
    to: NaiveDate,
    markets: &[&str],
) -> Result<Vec<BestOfCandidate>> {
    let prices = fetch_market_prices_all(pool, from, to, markets).await?;
    let market_names: Vec<String> = markets.iter().map(|m| (*m).to_string()).collect();
    let rows = sqlx::query_as::<_, CandidateRow>(
        "WITH pre AS (
             SELECT p.match_id, p.market, p.outcome, p.line::float8 AS line,
                    p.probability, p.as_of,
                    m.kickoff_at, m.status,
                    ht.name AS home, at.name AS away,
                    r.home_ft, r.away_ft
               FROM analytics.prediction p
               JOIN core.match m ON m.id = p.match_id
               JOIN core.team ht ON ht.id = m.home_team_id
               JOIN core.team at ON at.id = m.away_team_id
               LEFT JOIN core.match_result r ON r.match_id = m.id
              WHERE p.model_version = $1
                AND p.quality = 'ok'
                AND (m.kickoff_at AT TIME ZONE 'UTC')::date BETWEEN $2 AND $3
                AND p.market = ANY($4)
                AND (p.market NOT IN ('ou','cards','corners')
                     OR (p.market = 'ou' AND p.line = 2.5)
                     OR (p.market = 'cards' AND p.line = 4.5)
                     OR (p.market = 'corners' AND p.line = 9.5))
                AND p.as_of <= m.kickoff_at
         ), snapshot AS (
             SELECT match_id, market, line, as_of,
                    count(DISTINCT outcome) AS outcomes
               FROM pre
              GROUP BY match_id, market, line, as_of
         ), picked AS (
             SELECT DISTINCT ON (match_id, market, line)
                    match_id, market, line, as_of
               FROM snapshot
              ORDER BY match_id, market, line, outcomes DESC, as_of DESC
         )
         SELECT DISTINCT ON (p.match_id, p.market, p.outcome)
                p.match_id, p.kickoff_at, p.status, p.home, p.away,
                p.market, p.outcome, p.line, p.probability, p.home_ft, p.away_ft
           FROM pre p
           JOIN picked k
             ON k.match_id = p.match_id AND k.market = p.market
            AND k.line = p.line AND k.as_of = p.as_of
          ORDER BY p.match_id, p.market, p.outcome, p.as_of DESC",
    )
    .bind(model_version)
    .bind(from)
    .bind(to)
    .bind(&market_names)
    .fetch_all(pool)
    .await
    .context("5 Best of jelöltek lekérése")?;

    let mut out = Vec::with_capacity(rows.len());
    for row in rows {
        let Some((odds, fair)) =
            prices.get(&(row.match_id, row.market.clone(), row.outcome.clone()))
        else {
            continue;
        };
        out.push(BestOfCandidate {
            match_id: row.match_id,
            match_date: row.kickoff_at.date_naive(),
            home: row.home,
            away: row.away,
            market: row.market,
            outcome: row.outcome,
            line: row.line,
            model_probability: row.probability,
            odds: *odds,
            fair_probability: *fair,
            match_status: row.status,
            home_ft: row.home_ft,
            away_ft: row.away_ft,
        });
    }
    out.sort_by(|a, b| {
        a.match_date
            .cmp(&b.match_date)
            .then_with(|| a.match_id.cmp(&b.match_id))
            .then_with(|| a.market.cmp(&b.market))
            .then_with(|| a.outcome.cmp(&b.outcome))
    });
    Ok(out)
}

/// Backtest a megadott modellverzióra és ablakra (csak olvasás). A stratégia
/// piacai rögzítettek: `best_of::MARKETS` (1x2, ou, btts).
pub async fn run_backtest(
    pool: &PgPool,
    from: NaiveDate,
    to: NaiveDate,
    model_version: &str,
) -> Result<BestOfReport> {
    run_backtest_with(pool, from, to, model_version, &best_of::DEFAULT_STRATEGY).await
}

/// Ugyanaz, adott stratégia-változattal (láb-szám, odds-sáv).
pub async fn run_backtest_with(
    pool: &PgPool,
    from: NaiveDate,
    to: NaiveDate,
    model_version: &str,
    config: &best_of::StrategyConfig,
) -> Result<BestOfReport> {
    let markets = &best_of::MARKETS;
    let candidates = fetch_candidates(pool, model_version, from, to, markets).await?;
    let days = best_of::build_days_with(&candidates, config);
    let summary = best_of::summarize(&days);
    Ok(BestOfReport {
        model_version: model_version.to_string(),
        from,
        to,
        markets: markets.iter().map(|m| (*m).to_string()).collect(),
        days,
        summary,
    })
}

/// A stratégia-változatok egymás melletti mérése ugyanazon a mintán (csak
/// olvasás, nem tárol). A jelölteket egyszer tölti be.
pub async fn run_backtest_variants(
    pool: &PgPool,
    from: NaiveDate,
    to: NaiveDate,
    model_version: &str,
) -> Result<Vec<(&'static str, BestOfReport)>> {
    let markets = &best_of::MARKETS;
    let candidates = fetch_candidates(pool, model_version, from, to, markets).await?;
    Ok(best_of::VARIANTS
        .iter()
        .map(|config| {
            let days = best_of::build_days_with(&candidates, config);
            let summary = best_of::summarize(&days);
            (
                config.name,
                BestOfReport {
                    model_version: model_version.to_string(),
                    from,
                    to,
                    markets: markets.iter().map(|m| (*m).to_string()).collect(),
                    days,
                    summary,
                },
            )
        })
        .collect())
}
