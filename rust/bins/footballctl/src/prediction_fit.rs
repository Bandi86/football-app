//! S198: shadow predikciók as-of paraméterekből — csak olvasott kanonikus adat,
//! `--apply` nélkül nem ír. A modell elfogadása a P0 mérési szerződés szerint
//! külön lépés; ez a parancs nem ad fogadási tanácsot.

use anyhow::{Context, Result};
use chrono::{NaiveDate, Utc};
use football_prediction::{fit, goals};
use football_storage::repositories::analytics::{self, NewPrediction, ScoredMatchRow};
use sha2::{Digest, Sha256};
use sqlx::PgPool;

const MODEL_VERSION: &str = "dixon-coles-eb-v1";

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
            "  {} λ={:.3}/{:.3} 1X2={:.3}/{:.3}/{:.3} fair={:.2}/{:.2}/{:.2}",
            match_row.id,
            params.lambda_home,
            params.lambda_away,
            markets.home,
            markets.draw,
            markets.away,
            odds[0],
            odds[1],
            odds[2]
        );
        if apply {
            // Kalibrálás után a kimeneteket PIACONKÉNT renormáljuk: a metrics
            // (Brier, log-loss) csak összeg=1 valószínűség-vektort fogad el,
            // a külön-külön sigmoid ezt megtörné. A fair odds a kalibrált
            // (renormált) p-ből számolódik, hogy a két mező konzisztens legyen.
            let cal3 = if calibrate {
                let h = football_prediction::calibration::transform("1x2", markets.home);
                let d = football_prediction::calibration::transform("1x2", markets.draw);
                let a = football_prediction::calibration::transform("1x2", markets.away);
                let s = h + d + a;
                (h / s, d / s, a / s)
            } else {
                (markets.home, markets.draw, markets.away)
            };
            let cal2 = |market: &'static str, x: f64, y: f64| {
                if calibrate {
                    let cx = football_prediction::calibration::transform(market, x);
                    let cy = football_prediction::calibration::transform(market, y);
                    let s = cx + cy;
                    (cx / s, cy / s)
                } else {
                    (x, y)
                }
            };
            let (over, under) = cal2("ou", markets.over25, markets.under25);
            let (btts_y, btts_n) = cal2("btts", markets.btts_yes, markets.btts_no);
            let outcome = |market: &'static str, name: &'static str, line: f64, value: f64| {
                (market, name, line, value, (1.0 / value).max(1.000001), 0.0)
            };
            let outcomes = [
                outcome("1x2", "home", 0.0, cal3.0),
                outcome("1x2", "draw", 0.0, cal3.1),
                outcome("1x2", "away", 0.0, cal3.2),
                outcome("ou", "over", 2.5, over),
                outcome("ou", "under", 2.5, under),
                outcome("btts", "yes", 0.0, btts_y),
                outcome("btts", "no", 0.0, btts_n),
            ];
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
