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
use crate::lab_repository::{self, MarketPrices};

/// Lapos tét: 1 egység minden lábra. A labor nem kamatoztat és nem használ
/// Kelly-tét; ez a szerződés része, ezért a DB is kikényszeríti.
pub const STAKE_UNIT: f64 = 1.0;

/// Az összes piacot együtt mérő futás neve.
pub const SCOPE_ALL: &str = "all";

/// Egy piac-szűrt futás scope-neve (`market:<piac>`).
pub fn market_scope(market: &str) -> String {
    format!("market:{market}")
}

/// Piac-szűrt futás-e a scope (`market:<piac>`).
pub fn is_market_scope(scope: &str) -> bool {
    scope.starts_with("market:")
}

/// 0 mintás riport: nincs mit mérni, ezért nem szabad felülírni a korábbi
/// tárolt eredményt (2026-12-26: az árazási megfigyelések hiánya miatt a napi
/// futás 0 mintát látott, és a jó előző napi sorokat felülírta).
#[derive(Debug, Clone)]
pub struct EmptySampleError {
    pub model_version: String,
}

impl std::fmt::Display for EmptySampleError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(
            f,
            "0 mintás laborfutás ({}): nincs felülírás, a korábbi eredmény marad",
            self.model_version
        )
    }
}

impl std::error::Error for EmptySampleError {}

/// Egy frissen lefuttatott, tárolt scope-eredmény.
#[derive(Debug, Clone)]
pub struct ScopedRun {
    pub scope: String,
    pub run_id: Uuid,
    pub report: BacktestReport,
}

/// A modellverzió feloldása: megadott verzió, vagy a legfrissebb rögzített.
pub async fn resolve_version(pool: &PgPool, model_version: Option<&str>) -> Result<String> {
    match model_version {
        Some(version) => Ok(version.to_string()),
        None => lab_repository::latest_model_version(pool)
            .await?
            .context("nincs predikció az adatbázisban (analytics.prediction üres)"),
    }
}

/// Egy verzió összes riportjának tárolása EGY tranzakcióban. Ha bármelyik
/// scope írása elhasal, semmi sem íródik be (nincs félkész verzió), így a
/// következő tick a teljes verziót újra lefuttatja. Ugyanarra a napra,
/// verzióra és scope-ra a korábbi sor felülíródik.
///
/// Piac-szűrt scope-nál csak a nem üres karok tárolódnak (0 láb és 0 kizárt
/// láb esetén a kar a piacon nem értelmezhető, nincs mit megőrizni).
pub async fn store_reports(
    pool: &PgPool,
    run_date: NaiveDate,
    model_version: &str,
    reports: &[(&str, &BacktestReport)],
) -> Result<Vec<Uuid>> {
    // Őr: 0 mintás futás nem törölheti és nem írhatja felül a korábbi
    // eredményt. A hiba a hívóhoz megy (a worker figyelmeztet és később
    // újrapróbál), így a nap nem lesz hamisan „kész”.
    if reports.iter().any(|(_, report)| report.samples == 0) {
        return Err(anyhow::Error::new(EmptySampleError {
            model_version: model_version.to_string(),
        }))
        .with_context(|| format!("kitti_lab tárolás megtagadva: {model_version}"));
    }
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

        let keep_empty = !is_market_scope(scope);
        for arm in &report.arms {
            if !keep_empty && arm.bets == 0 && arm.excluded == 0 {
                continue;
            }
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

/// Egy verzió napi futása az előre betöltött piaci árakkal: egy `all` és
/// piaconként egy `market:<név>` riport, majd egy tranzakciós tárolás.
pub async fn run_scopes_for_version(
    pool: &PgPool,
    run_date: NaiveDate,
    from: NaiveDate,
    to: NaiveDate,
    model_version: &str,
    markets: &[&str],
    prices: &MarketPrices,
) -> Result<Vec<ScopedRun>> {
    let samples =
        lab_repository::fetch_samples_with_prices(pool, from, to, model_version, markets, prices)
            .await?;
    let market_names: Vec<String> = markets.iter().map(|m| (*m).to_string()).collect();
    let mut reports = vec![(
        SCOPE_ALL.to_string(),
        lab::run_backtest_memory(from, to, model_version.to_string(), &market_names, &samples),
    )];
    for market in markets {
        let filtered: Vec<LabCandidate> = samples
            .iter()
            .filter(|c| c.market == *market)
            .cloned()
            .collect();
        reports.push((
            market_scope(market),
            lab::run_backtest_memory(
                from,
                to,
                model_version.to_string(),
                &[(*market).to_string()],
                &filtered,
            ),
        ));
    }
    // A verzió minden scope-ja egy tranzakcióban íródik: részleges verzió
    // nem maradhat a DB-ben, különben a napi őr késznek látná a napot.
    let pairs: Vec<(&str, &BacktestReport)> = reports
        .iter()
        .map(|(scope, report)| (scope.as_str(), report))
        .collect();
    let ids = store_reports(pool, run_date, model_version, &pairs).await?;
    Ok(reports
        .into_iter()
        .zip(ids)
        .map(|((scope, report), run_id)| ScopedRun {
            scope,
            run_id,
            report,
        })
        .collect())
}

/// Több scope egy napi futásban: a verzió feloldása, a piaci árak egyszeri
/// betöltése, majd `run_scopes_for_version`.
pub async fn run_daily_scopes(
    pool: &PgPool,
    run_date: NaiveDate,
    from: NaiveDate,
    to: NaiveDate,
    model_version: Option<&str>,
    markets: &[&str],
) -> Result<Vec<ScopedRun>> {
    let version = resolve_version(pool, model_version).await?;
    let prices = lab_repository::fetch_market_prices(pool, from, to, markets).await?;
    run_scopes_for_version(pool, run_date, from, to, &version, markets, &prices).await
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

/// Az utolsó `days` nap futásai a megadott mai naptól (`today`), legújabb elöl.
/// A `today` paraméter tesztelhetővé teszi az ablakot (nincs rejtett DB-óra).
pub async fn recent_runs(pool: &PgPool, days: i64, today: NaiveDate) -> Result<Vec<StoredRun>> {
    let days = days.max(1);
    sqlx::query_as::<_, StoredRun>(&format!(
        "SELECT {RUN_COLUMNS} FROM kitti_lab.run
          WHERE run_date > $2::date - ($1::int)
          ORDER BY run_date DESC, model_version, scope"
    ))
    .bind(days as i32)
    .bind(today)
    .fetch_all(pool)
    .await
    .context("kitti_lab futások lekérése")
}

/// Modellverziónként a legfrissebb `all` futás.
pub async fn latest_all_runs(pool: &PgPool) -> Result<Vec<StoredRun>> {
    sqlx::query_as::<_, StoredRun>(&format!(
        "SELECT DISTINCT ON (model_version) {RUN_COLUMNS}
           FROM kitti_lab.run
          WHERE scope = $1
          ORDER BY model_version, run_date DESC, created_at DESC"
    ))
    .bind(SCOPE_ALL)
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
          WHERE scope = $3 AND model_version = $1 AND run_date < $2
          ORDER BY run_date DESC, created_at DESC
          LIMIT 1"
    ))
    .bind(model_version)
    .bind(before)
    .bind(SCOPE_ALL)
    .fetch_optional(pool)
    .await
    .context("korábbi kitti_lab futás lekérése")
}

/// Egy futás kar-eredményei a riport sorrendjében (a `run_id` sorrendje nem
/// számít, ezért az `arm` neve szerint rendezünk).
pub async fn run_arms(pool: &PgPool, run_id: Uuid) -> Result<Vec<StoredArm>> {
    let rows = run_arms_many(pool, &[run_id]).await?;
    Ok(rows.into_iter().map(|(_, arm)| arm).collect())
}

/// Több futás kar-eredményei egy lekérdezéssel, `(run_id, kar)` párokban.
pub async fn run_arms_many(pool: &PgPool, run_ids: &[Uuid]) -> Result<Vec<(Uuid, StoredArm)>> {
    let ids: Vec<Uuid> = {
        let mut ids = run_ids.to_vec();
        ids.sort();
        ids.dedup();
        ids
    };
    if ids.is_empty() {
        return Ok(Vec::new());
    }
    #[derive(FromRow)]
    struct Row {
        run_id: Uuid,
        #[sqlx(flatten)]
        arm: StoredArm,
    }
    let rows: Vec<Row> = sqlx::query_as(
        "SELECT run_id, arm, description, bets, matches, excluded, staked, payout,
                profit, roi, roi_ci_low, roi_ci_high, hit_rate, avg_odds, avg_edge
           FROM kitti_lab.arm_result
          WHERE run_id = ANY($1)
          ORDER BY run_id, arm",
    )
    .bind(&ids)
    .fetch_all(pool)
    .await
    .context("kitti_lab kar-eredmények lekérése")?;
    Ok(rows.into_iter().map(|row| (row.run_id, row.arm)).collect())
}

#[cfg(test)]
mod tests {
    use super::*;
    use chrono::NaiveDate;

    fn lazy_pool() -> PgPool {
        sqlx::postgres::PgPoolOptions::new()
            .connect_lazy("postgres://user:pass@127.0.0.1:1/none")
            .expect("lazy pool")
    }

    #[tokio::test]
    async fn empty_sample_report_is_not_stored() {
        let report = BacktestReport {
            from: NaiveDate::from_ymd_opt(2026, 12, 18).expect("dátum"),
            to: NaiveDate::from_ymd_opt(2026, 12, 24).expect("dátum"),
            model_version: "test-empty".to_string(),
            markets: vec!["1x2".to_string()],
            samples: 0,
            matches: 0,
            arms: Vec::new(),
        };
        let err = store_report(
            &lazy_pool(),
            NaiveDate::from_ymd_opt(2026, 12, 26).expect("dátum"),
            "test-empty",
            SCOPE_ALL,
            &report,
        )
        .await
        .expect_err("0 mintás riport nem tárolható");
        assert!(
            err.chain().any(|cause| cause.is::<EmptySampleError>()),
            "a hiba típusa EmptySampleError: {err}"
        );
    }
}
