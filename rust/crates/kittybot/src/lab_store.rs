//! Kitti Labor — napi eredmény tárolása a külön `kitti_lab.*` sémában
//! (2026-12-23).
//!
//! A labor a core Kitti Buttől független: nem ír a `kitti_bot.*` táblákba,
//! nincs portfólió és nincs Kelly-tét. Minden nap egy `kitti_lab.run` sor és
//! karonként egy `kitti_lab.arm_result` sor keletkezik; a tét lapos
//! (`STAKE_UNIT` = 1 egység/láb), amit a mag a `bets` és `staked` mezőben
//! számol.

use anyhow::{Context, Result};
use chrono::NaiveDate;
use sqlx::PgPool;
use uuid::Uuid;

use crate::lab::BacktestReport;
use crate::lab_repository;

/// Lapos tét: 1 egység minden lábra. A labor nem kamatoztat és nem használ
/// Kelly-tét; ez a szerződés része, ezért a DB is kikényszeríti.
pub const STAKE_UNIT: f64 = 1.0;

/// A riport tárolása egy tranzakcióban. Ugyanarra a napra (`run_date`) a
/// korábbi futtatás felülíródik: a napi futás idempotens.
pub async fn store_report(
    pool: &PgPool,
    run_date: NaiveDate,
    report: &BacktestReport,
) -> Result<Uuid> {
    let mut tx = pool
        .begin()
        .await
        .context("kitti_lab tranzakció indítása")?;
    sqlx::query("DELETE FROM kitti_lab.run WHERE run_date = $1")
        .bind(run_date)
        .execute(&mut *tx)
        .await
        .context("korábbi kitti_lab futtatás törlése")?;

    let run_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO kitti_lab.run
         (id, run_date, model_version, date_from, date_to, markets, samples,
          matches, stake_unit)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9)",
    )
    .bind(run_id)
    .bind(run_date)
    .bind(&report.model_version)
    .bind(report.from)
    .bind(report.to)
    .bind(&report.markets)
    .bind(report.samples as i32)
    .bind(report.matches as i32)
    .bind(STAKE_UNIT)
    .execute(&mut *tx)
    .await
    .context("kitti_lab.run írása")?;

    for arm in &report.arms {
        // A CI 2 fogadás alatt NaN; ez a DB-ben NULL, nem hamis nulla.
        let ci_low = arm.roi_ci_low.is_finite().then_some(arm.roi_ci_low);
        let ci_high = arm.roi_ci_high.is_finite().then_some(arm.roi_ci_high);
        sqlx::query(
            "INSERT INTO kitti_lab.arm_result
             (run_id, arm, description, bets, matches, excluded, staked, payout,
              profit, roi, roi_ci_low, roi_ci_high, hit_rate, avg_odds, avg_edge)
             VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15)",
        )
        .bind(run_id)
        .bind(&arm.arm)
        .bind(&arm.description)
        .bind(arm.bets as i32)
        .bind(arm.matches as i32)
        .bind(arm.excluded as i32)
        .bind(arm.staked)
        .bind(arm.payout)
        .bind(arm.profit)
        .bind(arm.roi)
        .bind(ci_low)
        .bind(ci_high)
        .bind(arm.hit_rate)
        .bind(arm.avg_odds)
        .bind(arm.avg_edge)
        .execute(&mut *tx)
        .await
        .context("kitti_lab.arm_result írása")?;
    }

    tx.commit().await.context("kitti_lab tranzakció mentése")?;
    Ok(run_id)
}

/// Egy napi labor-futtatás: backtest + tárolás a `kitti_lab.*` sémába.
pub async fn run_daily(
    pool: &PgPool,
    run_date: NaiveDate,
    from: NaiveDate,
    to: NaiveDate,
    model_version: Option<&str>,
    markets: &[&str],
) -> Result<(Uuid, BacktestReport)> {
    let report = lab_repository::run_backtest(pool, from, to, model_version, markets).await?;
    let run_id = store_report(pool, run_date, &report).await?;
    Ok((run_id, report))
}
