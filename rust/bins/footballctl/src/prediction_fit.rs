//! S198: shadow predikciók as-of paraméterekből — csak olvasott kanonikus adat,
//! `--apply` nélkül nem ír. A modell elfogadása a P0 mérési szerződés szerint
//! külön lépés; ez a parancs nem ad fogadási tanácsot.

use std::collections::HashMap;

use anyhow::{Context, Result};
use chrono::{NaiveDate, Utc};
use football_prediction::{fit, goals};
use football_storage::repositories::analytics::{self, NewPrediction, ScoredMatchRow};
use sha2::{Digest, Sha256};
use sqlx::PgPool;

const MODEL_VERSION: &str = "dixon-coles-eb-v2";

pub async fn run(
    pool: &PgPool,
    date: NaiveDate,
    as_of: Option<NaiveDate>,
    apply: bool,
    fit_rho: bool,
    calibrate: bool,
    opp: bool,
) -> Result<()> {
    let cutoff = match as_of {
        Some(day) => day
            .and_hms_opt(0, 0, 0)
            .map(|naive| naive.and_utc())
            .context("érvénytelen as-of dátum")?,
        None => Utc::now(),
    };
    let mut model_version = match as_of {
        Some(day) => format!("{MODEL_VERSION}-bt-{day}"),
        None => MODEL_VERSION.to_owned(),
    };
    // A kalibrált kimenet új modellverzió: a régi v1 sorok változatlanul
    // összehasonlíthatók maradnak (S232 mintájára).
    if calibrate {
        model_version.push_str("-temp");
    }
    // 2026-12-16: ellenfél-korrigált IPF erőbecslés — külön verzió, hogy a
    // régi EB-s sorok változatlanul összehasonlíthatók maradjanak.
    if opp {
        model_version.push_str("-opp");
    }
    let history = analytics::scored_matches_before(pool, cutoff, 365).await?;
    let scored: Vec<fit::ScoredMatch> = history
        .iter()
        .map(|m: &ScoredMatchRow| fit::ScoredMatch {
            kickoff_at: m.kickoff_at,
            home: m.home,
            away: m.away,
            home_goals: m.home_goals,
            away_goals: m.away_goals,
        })
        .collect();
    // S232: az illesztett rho külön modellverziót kap, hogy a régi fix
    // -0.05-ös sorok és mérések változatlanul összehasonlíthatók maradjanak.
    let rho = if fit_rho {
        let (hg, ag) = scored
            .iter()
            .fold((0.0, 0.0), |(h, a), m| (h + m.home_goals, a + m.away_goals));
        let n = scored.len() as f64;
        let fitted = (n > 0.0)
            .then(|| {
                fit::fit_rho(
                    &scored,
                    (hg / n).max(0.05),
                    (ag / n).max(0.05),
                    fit::V1_MIN_RHO_SAMPLES,
                )
            })
            .flatten()
            .unwrap_or(fit::V1_RHO_FALLBACK);
        model_version.push_str("-rho");
        fitted
    } else {
        fit::V1_RHO_FALLBACK
    };
    let upcoming = analytics::upcoming_matches(pool, date, cutoff).await?;
    // 2026-12-16: az IPF erőtérkép cutoffonként EGYSZER (a meccsenkénti
    // újraszámolás 579 meccsnél 10+ perc volt).
    let opp_model = if opp {
        Some(
            fit::OpponentAdjustedModel::new(cutoff, &scored, fit::V1_HALF_LIFE_DAYS, 8.0)
                .context("ellensúlyozott modell felépítése")?,
        )
    } else {
        None
    };
    if upcoming.is_empty() {
        println!("Nincs jövőbeli meccs a(z) {date} napon.");
        return Ok(());
    }
    println!(
        "Predikciók [{date}] modell={model_version} as-of={} history={} upcoming={}",
        cutoff.to_rfc3339(),
        history.len(),
        upcoming.len()
    );
    println!("  rho={rho:.4} (illesztett: {fit_rho}) opp={opp}");

    let mut written = 0usize;
    for match_row in &upcoming {
        let fitted = match &opp_model {
            Some(model) => model.lambdas(match_row.home, match_row.away),
            None => fit::fit_lambdas(
                match_row.home,
                match_row.away,
                cutoff,
                &scored,
                fit::V1_HALF_LIFE_DAYS,
                fit::V1_K,
            ),
        };
        let Some(params) = fitted else {
            println!("  {} — nincs elég as-of adat, kimarad", match_row.id);
            continue;
        };
        let Some(matrix) = goals::goal_matrix(params.lambda_home, params.lambda_away, rho, 14)
        else {
            continue;
        };
        let Some(markets) = goals::market_probabilities(&matrix) else {
            continue;
        };
        let Some(mut all) = goals::all_market_probabilities(&matrix) else {
            continue;
        };
        let odds = goals::fair_odds_for_markets(&markets).context("fair odds")?;
        let report = serde_json::json!({
            "model": model_version.clone(),
            "match_id": match_row.id,
            "as_of": cutoff,
            "lambda_home": params.lambda_home,
            "lambda_away": params.lambda_away,
            "home": markets.home,
            "draw": markets.draw,
            "away": markets.away,
        });
        let hash = hex::encode(Sha256::digest(serde_json::to_vec(&report)?));
        println!(
            "  {} λ={:.3}/{:.3} 1X2={:.3}/{:.3}/{:.3} fair={:.2}/{:.2}/{:.2} markets={}",
            match_row.id,
            params.lambda_home,
            params.lambda_away,
            markets.home,
            markets.draw,
            markets.away,
            odds[0],
            odds[1],
            odds[2],
            all.len()
        );
        if apply {
            // Kalibrálás után a kimeneteket PIACONKÉNT (és gólszám-vonalonként)
            // renormáljuk: kizáró piacokon összeg=1, a dc-nél összeg=2 (a
            // kiválasztások nem kizáróak, 2026-12-21). A mérés és a bot is ezt
            // a skálát használja. Ismeretlen piac hőmérséklete 1.0.
            if calibrate {
                let mut groups: HashMap<(&'static str, u64), Vec<usize>> = HashMap::new();
                for (i, q) in all.iter().enumerate() {
                    groups
                        .entry((q.market, q.line.to_bits()))
                        .or_default()
                        .push(i);
                }
                for indices in groups.values() {
                    let market = all[indices[0]].market;
                    let mut values: Vec<f64> = indices
                        .iter()
                        .map(|&i| {
                            football_prediction::calibration::transform(market, all[i].probability)
                        })
                        .collect();
                    football_prediction::calibration::renormalize_to(
                        &mut values,
                        football_prediction::calibration::expected_sum(market),
                    );
                    for (&i, value) in indices.iter().zip(values) {
                        all[i].probability = value;
                    }
                }
            }
            let outcomes: Vec<(&'static str, String, f64, f64, f64, f64)> = all
                .into_iter()
                .map(|q| {
                    let p = q.probability;
                    (
                        q.market,
                        q.outcome,
                        q.line,
                        p,
                        (1.0 / p).max(1.000001),
                        0.0_f64,
                    )
                })
                .collect();
            written += analytics::upsert_prediction(
                pool,
                &NewPrediction {
                    match_id: match_row.id,
                    model_version: model_version.clone(),
                    outcomes: outcomes.to_vec(),
                    quality: "ok",
                    inputs_hash: hash.clone(),
                    as_of: cutoff,
                },
            )
            .await?;
        }
    }
    if apply {
        println!("Predikciók rögzítve: {written} sor (analytics.prediction).");
    } else {
        println!("Dry-run — egyik predikció sem került rögzítésre (--apply).");
    }
    Ok(())
}
