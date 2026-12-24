//! S198: shadow predikciók as-of paraméterekből — csak olvasott kanonikus adat,
//! `--apply` nélkül nem ír. A modell elfogadása a P0 mérési szerződés szerint
//! külön lépés; ez a parancs nem ad fogadási tanácsot.
//!
//! 2026-12-23: a számítás a `football-worker::forecast` modulban él (a napi
//! automatikus futás is ugyanazt használja); ez a parancs a kézi/backtest
//! futtatásé.

use anyhow::{Context, Result};
use chrono::{NaiveDate, Utc};
use football_prediction::{fit, goals};
use football_storage::repositories::analytics::{self, NewPrediction, ScoredMatchRow};
use football_worker::forecast::GoalsModel;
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
            home_xg: m.home_xg,
            away_xg: m.away_xg,
        })
        .collect();
    // S232: az illesztett rho külön modellverziót kap, hogy a régi fix
    // -0.05-ös sorok és mérések változatlanul összehasonlíthatók maradjanak.
    if fit_rho {
        model_version.push_str("-rho");
    }
    let model = GoalsModel::from_history(cutoff, scored, fit_rho, opp, false)?;
    let rho = model.rho();
    let upcoming = analytics::upcoming_matches(pool, date, cutoff).await?;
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
        let Some(pred) = model.predict(match_row.home, match_row.away, calibrate) else {
            println!("  {} — nincs elég as-of adat, kimarad", match_row.id);
            continue;
        };
        let markets = pred.markets;
        let all = pred.quotes;
        let odds = goals::fair_odds_for_markets(&markets).context("fair odds")?;
        let report = serde_json::json!({
            "model": model_version.clone(),
            "match_id": match_row.id,
            "as_of": cutoff,
            "lambda_home": pred.params.lambda_home,
            "lambda_away": pred.params.lambda_away,
            "home": markets.home,
            "draw": markets.draw,
            "away": markets.away,
        });
        let hash = hex::encode(Sha256::digest(serde_json::to_vec(&report)?));
        println!(
            "  {} λ={:.3}/{:.3} 1X2={:.3}/{:.3}/{:.3} fair={:.2}/{:.2}/{:.2} markets={}",
            match_row.id,
            pred.params.lambda_home,
            pred.params.lambda_away,
            markets.home,
            markets.draw,
            markets.away,
            odds[0],
            odds[1],
            odds[2],
            all.len()
        );
        if apply {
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
                    outcomes,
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
