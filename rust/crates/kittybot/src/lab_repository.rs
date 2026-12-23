//! Kitti Labor — olvasó adatbetöltés a backtesthez (2026-12-23).
//!
//! Csak olvas: a történelmi predikciókat (`analytics.prediction`) a kickoff
//! előtti `match_odds` megfigyelésekkel (`stage.observation`) és a 90 perces
//! eredménnyel köti össze. Semmit nem ír, a core `kitti_bot.*` táblákat nem
//! érinti.

use anyhow::{Context, Result};
use chrono::NaiveDate;
use football_prediction::market;
use football_storage::repositories::analytics;
use sqlx::PgPool;
use std::collections::HashMap;
use uuid::Uuid;

use crate::lab::{self, BacktestReport, LabCandidate};

/// A legfrissebb modellverzió az `analytics.prediction`-ből (ugyanaz a
/// szabály, mint a mérés és az API legfrissebb verziója).
pub async fn latest_model_version(pool: &PgPool) -> Result<Option<String>> {
    let version: Option<String> = sqlx::query_scalar(
        "SELECT model_version FROM analytics.prediction
          ORDER BY as_of DESC, created_at DESC LIMIT 1",
    )
    .fetch_optional(pool)
    .await
    .context("legfrissebb modellverzió lekérése")?;
    Ok(version)
}

/// Történelmi labor-jelöltek: predikció + kickoff előtti ár + devigolt fair
/// valószínűség + eredmény. Minden láb csak akkor kerül be, ha van hozzá
/// kickoff előtti piaci ár az adott piacon.
pub async fn fetch_samples(
    pool: &PgPool,
    from: NaiveDate,
    to: NaiveDate,
    model_version: &str,
    markets: &[&str],
) -> Result<Vec<LabCandidate>> {
    let predictions =
        analytics::prediction_market_samples(pool, model_version, from, to, markets).await?;
    if predictions.is_empty() {
        return Ok(Vec::new());
    }

    // (match, piac, kimenetel) → (ár, fair valószínűség). A kickoff előtti
    // legkésőbbi megfigyelésből, egy fogadóirodából, a piac saját devigjével.
    let mut odds: HashMap<(Uuid, String, String), (f64, f64)> = HashMap::new();
    for market_name in markets {
        let Some(outcomes) = market::canonical_outcomes(market_name) else {
            continue;
        };
        let samples = analytics::observation_market_samples(pool, from, to, market_name).await?;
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

    let mut out = Vec::new();
    for row in predictions {
        let Some((price, fair)) =
            odds.get(&(row.match_id, row.market.clone(), row.outcome.clone()))
        else {
            continue;
        };
        out.push(LabCandidate {
            match_id: row.match_id,
            competition_id: row.competition_id,
            market: row.market,
            outcome: row.outcome,
            line: row.line,
            model_probability: row.probability,
            odds: *price,
            fair_probability: *fair,
            home_ft: row.home_ft,
            away_ft: row.away_ft,
        });
    }
    // Determinisztikus sorrend, hogy a riport és a tesztek stabilak legyenek.
    out.sort_by(|a, b| {
        a.match_id
            .cmp(&b.match_id)
            .then_with(|| a.market.cmp(&b.market))
            .then_with(|| a.outcome.cmp(&b.outcome))
    });
    Ok(out)
}

/// A backtest lefuttatása az adatbázisból (csak olvasás).
pub async fn run_backtest(
    pool: &PgPool,
    from: NaiveDate,
    to: NaiveDate,
    model_version: Option<&str>,
    markets: &[&str],
) -> Result<BacktestReport> {
    let version = match model_version {
        Some(version) => version.to_string(),
        None => latest_model_version(pool)
            .await?
            .context("nincs predikció az adatbázisban (analytics.prediction üres)")?,
    };
    let samples = fetch_samples(pool, from, to, &version, markets).await?;
    let market_names: Vec<String> = markets.iter().map(|m| (*m).to_string()).collect();
    Ok(lab::run_backtest_memory(
        from,
        to,
        version,
        &market_names,
        &samples,
    ))
}
