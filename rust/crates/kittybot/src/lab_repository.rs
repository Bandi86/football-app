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
/// szabály, mint a mérés és az API legfrissebb verziója): a legutóbb
/// megjelent verzió (`min(as_of)`), nem a legnagyobb `as_of`-ú sor
/// (2026-12-24: egy régi verzió új sorai nem nyomhatják el az újat).
pub async fn latest_model_version(pool: &PgPool) -> Result<Option<String>> {
    let version: Option<String> = sqlx::query_scalar(
        "SELECT model_version FROM analytics.prediction
          GROUP BY model_version
          ORDER BY min(as_of) DESC, max(created_at) DESC, model_version DESC
          LIMIT 1",
    )
    .fetch_optional(pool)
    .await
    .context("legfrissebb modellverzió lekérése")?;
    Ok(version)
}

/// Az ablakban predikciót adó produkciós modellverziók. A `-bt-` jelölésű
/// backtest/hangoló változatok kimaradnak: a labor a produkciós vonalat méri,
/// nem a napi hangolási pillanatképeket. A korábbi verziók (pl. v1) így a
/// saját történetükön mérhetők, nem csak a legfrissebb.
pub async fn production_model_versions_in_window(
    pool: &PgPool,
    from: NaiveDate,
    to: NaiveDate,
) -> Result<Vec<String>> {
    let versions: Vec<String> = sqlx::query_scalar(
        "SELECT p.model_version
           FROM analytics.prediction p
           JOIN core.match m ON m.id = p.match_id
          WHERE (m.kickoff_at AT TIME ZONE 'UTC')::date BETWEEN $1 AND $2
            AND p.model_version NOT LIKE '%-bt-%'
          GROUP BY p.model_version
          ORDER BY min(p.as_of), p.model_version",
    )
    .bind(from)
    .bind(to)
    .fetch_all(pool)
    .await
    .context("produkciós modellverziók lekérése")?;
    Ok(versions)
}

/// Piaci árak: `(meccs, piac, kimenetel)` → `(ár, devigolt fair
/// valószínűség)`. A kickoff előtti legkésőbbi megfigyelésből, egy
/// fogadóirodából, a piac saját devigjével. A verzióktól független, ezért a
/// hívó egyszer töltheti be és több verzióhoz is használhatja.
pub type MarketPrices = HashMap<(Uuid, String, String), (f64, f64)>;

/// A piaci árak betöltése az ablakra (verzióktól független).
pub async fn fetch_market_prices(
    pool: &PgPool,
    from: NaiveDate,
    to: NaiveDate,
    markets: &[&str],
) -> Result<MarketPrices> {
    let mut odds: MarketPrices = HashMap::new();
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
    Ok(odds)
}

/// Történelmi labor-jelöltek: predikció + előre betöltött piaci ár + devigolt
/// fair valószínűség + eredmény. Minden láb csak akkor kerül be, ha van hozzá
/// kickoff előtti piaci ár az adott piacon.
pub async fn fetch_samples_with_prices(
    pool: &PgPool,
    from: NaiveDate,
    to: NaiveDate,
    model_version: &str,
    markets: &[&str],
    odds: &MarketPrices,
) -> Result<Vec<LabCandidate>> {
    let predictions =
        analytics::prediction_market_samples(pool, model_version, from, to, markets).await?;
    if predictions.is_empty() {
        return Ok(Vec::new());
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

/// Történelmi labor-jelöltek egyetlen kiértékeléshez (ár + predikció együtt).
pub async fn fetch_samples(
    pool: &PgPool,
    from: NaiveDate,
    to: NaiveDate,
    model_version: &str,
    markets: &[&str],
) -> Result<Vec<LabCandidate>> {
    let odds = fetch_market_prices(pool, from, to, markets).await?;
    fetch_samples_with_prices(pool, from, to, model_version, markets, &odds).await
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
