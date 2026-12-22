//! S196/S199/S203: offline mérési snapshot — piaci oddsra vagy rögzített
//! shadow predikciókra (1X2, OU 2,5, BTTS, dc, dnb, odd_even, clean sheet).
//! Csak olvasott kanonikus adat; `--apply` nélkül nem ír.
//!
//! 2026-12-21: a számítás a `football-measure` crate-ben él (a daemon is
//! hívja); ez a modul csak a CLI kimenetéért felel. A kimenet szó szerint a
//! régi marad.

use anyhow::Result;
use chrono::NaiveDate;
use football_measure::{MARKET_MODEL, MeasureOutcome, run as measure_run};
use sqlx::PgPool;

/// A mérés futtatása és a kimenet nyomtatása.
pub async fn run(
    pool: &PgPool,
    from: NaiveDate,
    to: NaiveDate,
    model_version: Option<&str>,
    apply: bool,
) -> Result<()> {
    let market_model = model_version.unwrap_or(MARKET_MODEL) == MARKET_MODEL;
    let outcomes = measure_run(pool, from, to, model_version, apply).await?;
    for outcome in &outcomes {
        match outcome {
            MeasureOutcome::Empty {
                model_version,
                market,
                date_from,
                date_to,
            } => {
                println!(
                    "Nincs mérhető minta a(z) {date_from} – {date_to} ablakban (modell: {model_version}, piac: {market})."
                );
            }
            MeasureOutcome::Report(report) => {
                let market_brier = report.brier_market;
                let brier = report.brier;
                let baseline = report.brier_baseline;
                let log_loss = report.log_loss;
                let n = report.sample_size;
                let market = &report.market;
                let date_from = report.date_from;
                let date_to = report.date_to;
                let model_version = &report.model_version;
                println!(
                    "Mérés [{date_from} – {date_to}] modell={model_version} piac={market}\n\
                     minta={n} (kiszűrve: {})  Brier={brier:.4}  bázis={baseline:.4}  piac={}\n\
                     különbség={:.4}  bootstrap CI=[{:.4}, {:.4}]  log-loss={log_loss:.4}\n\
                     top-1={}/{n}  Wilson CI=[{:.4}, {:.4}]  hash={}",
                    report.excluded,
                    market_brier
                        .map(|m| format!("{m:.4}"))
                        .unwrap_or_else(|| "nincs piaci minta".into()),
                    brier - baseline,
                    report.ci_low,
                    report.ci_high,
                    report.top1_hits,
                    report.wilson_low,
                    report.wilson_high,
                    report.inputs_hash,
                );
                if let Some(id) = report.measurement_id {
                    println!("Mérés rögzítve: analytics.measurement id={id}");
                }
            }
        }
    }
    if !apply && !market_model {
        println!("Dry-run — egyik mérés sem került rögzítésre (--apply).");
    }
    Ok(())
}
