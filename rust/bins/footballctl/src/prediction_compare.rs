//! Saját előrejelzés és Forebet összehasonlítása — CLI kimenet (2026-12-23).
//!
//! A számítás a `football-worker::forebet_compare` modulban él (a napi
//! trend-napló is ugyanazt használja); ez a modul csak a kimenetért felel.

use anyhow::Result;
use chrono::NaiveDate;
use football_worker::forebet_compare::{self, CompareReport};
use sqlx::PgPool;

fn print_report(report: &CompareReport, details: bool) {
    println!(
        "Forebet-összehasonlítás [{} – {}] modell={} közös meccsek={}",
        report.from, report.to, report.label, report.common_matches
    );
    println!(
        "{:<12} {:>6} {:>9} {:>10} {:>7} {:>11} {:>13} {:>10} {:>12}",
        "piac",
        "közös",
        "egyezés%",
        "átlag|Δp|",
        "lezárt",
        "saját Brier",
        "Forebet Brier",
        "saját top1",
        "Forebet top1"
    );
    for s in &report.markets {
        let agree = if s.common > 0 {
            format!("{:.1}%", 100.0 * s.pick_agree as f64 / s.common as f64)
        } else {
            "0.0%".to_owned()
        };
        let diff = s
            .mean_abs_diff
            .map(|d| format!("{d:.3}"))
            .unwrap_or_else(|| "—".to_owned());
        let brier = |v: Option<f64>| {
            v.map(|x| format!("{x:.4}"))
                .unwrap_or_else(|| "—".to_owned())
        };
        let hit = |v: Option<f64>| {
            v.map(|x| format!("{:.1}%", 100.0 * x))
                .unwrap_or_else(|| "—".to_owned())
        };
        println!(
            "{:<12} {:>6} {:>9} {:>10} {:>7} {:>11} {:>13} {:>10} {:>12}",
            s.market,
            s.common,
            agree,
            diff,
            s.closed,
            brier(s.own_brier),
            brier(s.fb_brier),
            hit(s.own_top1),
            hit(s.fb_top1)
        );
    }
    if details {
        println!("\nRészletek:");
        for line in &report.details {
            println!("{line}");
        }
    }
}

/// Összehasonlítás a `[from, to]` (UTC kickoff-nap) ablakban. Alapból a
/// tárolt predikciókat olvassa; `backtest` esetén naponta as-of újraszámol.
/// Csak olvas.
pub async fn run(
    pool: &PgPool,
    from: NaiveDate,
    to: NaiveDate,
    model_version: Option<&str>,
    details: bool,
    backtest: bool,
) -> Result<()> {
    let report = if backtest {
        forebet_compare::run_asof(pool, from, to).await?
    } else {
        forebet_compare::run_stored(pool, from, to, model_version).await?
    };
    print_report(&report, details);
    Ok(())
}
