//! Kitti Labor — napi eredmény tárolása és olvasása a külön `kitti_lab.*`
//! sémában (2026-12-23).
//!
//! A labor a core Kitti Buttől független: nem ír a `kitti_bot.*` táblákba,
//! nincs portfólió és nincs Kelly-tét. Minden futás egy `kitti_lab.run` sor és
//! karonként egy `kitti_lab.arm_result` sor (`stake_unit = 1` = lapos tét,
//! 1 egység/láb). Egy napon több futás lehet: modellverziónként egy `all`
//! (minden piac együtt) és piaconként egy-egy `market:<név>` futás.

use anyhow::{Context, Result};
use chrono::{DateTime, NaiveDate, Utc};
use sqlx::{FromRow, PgPool};
use uuid::Uuid;

use crate::lab::{self, BacktestReport, LabCandidate};
use crate::lab_repository;

/// Lapos tét: 1 egység minden lábra. A labor nem kamatoztat és nem használ
/// Kelly-tét; ez a szerződés része, ezért a DB is kikényszeríti.
pub const STAKE_UNIT: f64 = 1.0;

/// Az összes piacot együtt mérő futás neve.
pub const SCOPE_ALL: &str = "all";

/// Egy piac-szűrt futás scope-neve (`market:<piac>`).
pub fn market_scope(market: &str) -> String {
    format!("market:{market}")
}

/// Egy verzió összes riportjának tárolása EGY tranzakcióban. Ha bármelyik
/// scope írása elhasal, semmi sem íródik be (nincs félkész verzió), így a
/// következő tick a teljes verziót újra lefuttatja. Ugyanarra a napra,
/// verzióra és scope-ra a korábbi sor felülíródik.
pub async fn store_reports(
    pool: &PgPool,
    run_date: NaiveDate,
    model_version: &str,
    reports: &[(&str, &BacktestReport)],
) -> Result<Vec<Uuid>> {
    let mut tx = pool
        .begin()
        .await
        .context("kitti_lab tranzakció indítása")?;
    let mut ids = Vec::with_capacity(reports.len());

    for (scope, report) in reports {
        sqlx::query(
            "DELETE FROM kitti_lab.run
              WHERE run_date = $1 AND model_version = $2 AND scope = $3",
        )
        .bind(run_date)
        .bind(model_version)
        .bind(*scope)
        .execute(&mut *tx)
        .await
        .context("korábbi kitti_lab futtatás törlése")?;

        let run_id = Uuid::now_v7();
        sqlx::query(
            "INSERT INTO kitti_lab.run
             (id, run_date, model_version, scope, date_from, date_to, markets,
              samples, matches, stake_unit)
             VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)",
        )
        .bind(run_id)
        .bind(run_date)
        .bind(model_version)
        .bind(*scope)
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
        ids.push(run_id);
    }

    tx.commit().await.context("kitti_lab tranzakció mentése")?;
    Ok(ids)
}

/// Egyetlen riport tárolása (a többit a `store_reports` írja egyben).
pub async fn store_report(
    pool: &PgPool,
    run_date: NaiveDate,
    model_version: &str,
    scope: &str,
    report: &BacktestReport,
) -> Result<Uuid> {
    let ids = store_reports(pool, run_date, model_version, &[(scope, report)]).await?;
    Ok(ids[0])
}

/// Egy napi labor-futtatás az `all` scope-ra: backtest + tárolás.
pub async fn run_daily(
    pool: &PgPool,
    run_date: NaiveDate,
    from: NaiveDate,
    to: NaiveDate,
    model_version: Option<&str>,
    markets: &[&str],
) -> Result<(Uuid, BacktestReport)> {
    let version = match model_version {
        Some(version) => version.to_string(),
        None => lab_repository::latest_model_version(pool)
            .await?
            .context("nincs predikció az adatbázisban (analytics.prediction üres)")?,
    };
    let report = lab_repository::run_backtest(pool, from, to, Some(&version), markets).await?;
    let run_id = store_report(pool, run_date, &version, SCOPE_ALL, &report).await?;
    Ok((run_id, report))
}

/// Több scope egy napi futásban: egy `all` és piaconként egy `market:<név>`
/// futás, ugyanazon a betöltött mintán (a minta csak egyszer olvasódik).
pub async fn run_daily_scopes(
    pool: &PgPool,
    run_date: NaiveDate,
    from: NaiveDate,
    to: NaiveDate,
    model_version: Option<&str>,
    markets: &[&str],
) -> Result<Vec<(String, BacktestReport)>> {
    let version = match model_version {
        Some(version) => version.to_string(),
        None => lab_repository::latest_model_version(pool)
            .await?
            .context("nincs predikció az adatbázisban (analytics.prediction üres)")?,
    };
    let samples = lab_repository::fetch_samples(pool, from, to, &version, markets).await?;
    let market_names: Vec<String> = markets.iter().map(|m| (*m).to_string()).collect();
    let mut out = Vec::new();

    let all = lab::run_backtest_memory(from, to, version.clone(), &market_names, &samples);
    out.push((SCOPE_ALL.to_string(), all));

    for market in markets {
        let filtered: Vec<LabCandidate> = samples
            .iter()
            .filter(|c| c.market == *market)
            .cloned()
            .collect();
        let report = lab::run_backtest_memory(
            from,
            to,
            version.clone(),
            &[(*market).to_string()],
            &filtered,
        );
        out.push((market_scope(market), report));
    }
    // A verzió minden scope-ja egy tranzakcióban íródik: részleges verzió
    // nem maradhat a DB-ben, különben a napi őr késznek látná a napot.
    let pairs: Vec<(&str, &BacktestReport)> = out
        .iter()
        .map(|(scope, report)| (scope.as_str(), report))
        .collect();
    store_reports(pool, run_date, &version, &pairs).await?;
    Ok(out)
}

/// Egy tárolt futás fejadatai.
#[derive(Debug, Clone, FromRow)]
pub struct StoredRun {
    pub id: Uuid,
    pub run_date: NaiveDate,
    pub model_version: String,
    pub scope: String,
    pub date_from: NaiveDate,
    pub date_to: NaiveDate,
    pub samples: i32,
    pub matches: i32,
    pub created_at: DateTime<Utc>,
}

/// Egy tárolt kar-eredmény.
#[derive(Debug, Clone, FromRow)]
pub struct StoredArm {
    pub arm: String,
    pub description: String,
    pub bets: i32,
    pub matches: i32,
    pub excluded: i32,
    pub staked: f64,
    pub payout: f64,
    pub profit: f64,
    pub roi: f64,
    pub roi_ci_low: Option<f64>,
    pub roi_ci_high: Option<f64>,
    pub hit_rate: f64,
    pub avg_odds: f64,
    pub avg_edge: f64,
}

const RUN_COLUMNS: &str = "id, run_date, model_version, scope, date_from, date_to,
     samples, matches, created_at";

/// Az utolsó `days` nap futásai (a mai helyi dátumhoz képest), legújabb elöl.
pub async fn recent_runs(pool: &PgPool, days: i64) -> Result<Vec<StoredRun>> {
    let days = days.max(1);
    sqlx::query_as::<_, StoredRun>(&format!(
        "SELECT {RUN_COLUMNS} FROM kitti_lab.run
          WHERE run_date > current_date - ($1::int)
          ORDER BY run_date DESC, model_version, scope"
    ))
    .bind(days as i32)
    .fetch_all(pool)
    .await
    .context("kitti_lab futások lekérése")
}

/// Modellverziónként a legfrissebb `all` futás.
pub async fn latest_all_runs(pool: &PgPool) -> Result<Vec<StoredRun>> {
    sqlx::query_as::<_, StoredRun>(&format!(
        "SELECT DISTINCT ON (model_version) {RUN_COLUMNS}
           FROM kitti_lab.run
          WHERE scope = 'all'
          ORDER BY model_version, run_date DESC, created_at DESC"
    ))
    .fetch_all(pool)
    .await
    .context("legutóbbi kitti_lab futások lekérése")
}

/// Ugyanannak a modellverziónak a legutóbbi `all` futása egy adott nap előtt
/// (a napi összehasonlító riasztáshoz).
pub async fn previous_all_run(
    pool: &PgPool,
    model_version: &str,
    before: NaiveDate,
) -> Result<Option<StoredRun>> {
    sqlx::query_as::<_, StoredRun>(&format!(
        "SELECT {RUN_COLUMNS} FROM kitti_lab.run
          WHERE scope = 'all' AND model_version = $1 AND run_date < $2
          ORDER BY run_date DESC, created_at DESC
          LIMIT 1"
    ))
    .bind(model_version)
    .bind(before)
    .fetch_optional(pool)
    .await
    .context("korábbi kitti_lab futás lekérése")
}

/// Ugyanannak a modellverziónak az adott napi `all` futása (a riasztáshoz).
pub async fn latest_all_run_on_date(
    pool: &PgPool,
    model_version: &str,
    run_date: NaiveDate,
) -> Result<Option<StoredRun>> {
    sqlx::query_as::<_, StoredRun>(&format!(
        "SELECT {RUN_COLUMNS} FROM kitti_lab.run
          WHERE scope = 'all' AND model_version = $1 AND run_date = $2
          ORDER BY created_at DESC
          LIMIT 1"
    ))
    .bind(model_version)
    .bind(run_date)
    .fetch_optional(pool)
    .await
    .context("napi kitti_lab futás lekérése")
}

/// Egy futás kar-eredményei a riport sorrendjében (a `run_id` sorrendje nem
/// számít, ezért az `arm` neve szerint rendezünk).
pub async fn run_arms(pool: &PgPool, run_id: Uuid) -> Result<Vec<StoredArm>> {
    sqlx::query_as::<_, StoredArm>(
        "SELECT arm, description, bets, matches, excluded, staked, payout,
                profit, roi, roi_ci_low, roi_ci_high, hit_rate, avg_odds, avg_edge
           FROM kitti_lab.arm_result
          WHERE run_id = $1
          ORDER BY arm",
    )
    .bind(run_id)
    .fetch_all(pool)
    .await
    .context("kitti_lab kar-eredmények lekérése")
}
