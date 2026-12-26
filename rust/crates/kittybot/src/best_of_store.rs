//! Kitti Labor — „5 Best of” tárolása és olvasása a `kitti_lab.best_of_*`
//! táblákból (2026-12-24). A core `kitti_bot.*` portfóliót nem érinti.

use anyhow::{Context, Result};
use chrono::NaiveDate;
use sqlx::{FromRow, PgPool};
use uuid::Uuid;

use crate::best_of::STAKE;
use crate::best_of_repository::BestOfReport;

/// Egy tárolt napi „5 Best of” futás összesítője.
#[derive(Debug, Clone, FromRow)]
pub struct StoredBestOfRun {
    pub run_date: NaiveDate,
    pub model_version: String,
    pub date_from: NaiveDate,
    pub date_to: NaiveDate,
    pub markets: Vec<String>,
    pub days: i32,
    pub no_ticket_days: i32,
    pub tickets: i32,
    pub won_tickets: i32,
    pub lost_tickets: i32,
    pub open_tickets: i32,
    pub tips: i32,
    pub tips_won: i32,
    pub tips_lost: i32,
    pub tips_void: i32,
    pub staked: f64,
    pub payout: f64,
    pub profit: f64,
    pub roi: f64,
    pub hit_rate: f64,
    pub ticket_hit_rate: f64,
    pub avg_odds: f64,
}

/// Egy tárolt napi szelvény (vagy `no_ticket` nap).
#[derive(Debug, Clone, FromRow)]
pub struct StoredBestOfTicket {
    pub id: Uuid,
    pub model_version: String,
    pub match_date: NaiveDate,
    pub status: String,
    pub candidates: i32,
    pub eligible_matches: i32,
    pub legs: i32,
    pub combined_odds: Option<f64>,
    pub combined_probability: Option<f64>,
    pub won_legs: i32,
    pub lost_legs: i32,
    pub void_legs: i32,
    pub open_legs: i32,
    pub payout: Option<f64>,
    pub profit: Option<f64>,
    pub computed_on: NaiveDate,
}

/// Egy tárolt láb.
#[derive(Debug, Clone, FromRow)]
pub struct StoredBestOfLeg {
    pub rank: i16,
    pub match_id: Uuid,
    pub home: String,
    pub away: String,
    pub market: String,
    pub outcome: String,
    pub line: f64,
    pub odds: f64,
    pub model_probability: f64,
    pub probability: f64,
    pub edge: f64,
    pub result: String,
    pub explanation: String,
}

/// 0 napos riport: nincs mit tárolni, ezért a korábbi szelvények nem
/// törölhetők (2026-12-26: az árazási adatok hiánya miatt üres futás törölte
/// a szelvény-történetet).
#[derive(Debug, Clone)]
pub struct EmptyBestOfError {
    pub model_version: String,
}

impl std::fmt::Display for EmptyBestOfError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(
            f,
            "0 napos Best of futás ({}): nincs felülírás, a korábbi szelvények maradnak",
            self.model_version
        )
    }
}

impl std::error::Error for EmptyBestOfError {}

/// Egy riport tárolása: a (`run_date`, `model_version`) futás és a
/// `date_from..date_to` napi szelvényei felülíródnak, egy tranzakcióban.
pub async fn store_run(pool: &PgPool, run_date: NaiveDate, report: &BestOfReport) -> Result<()> {
    // Őr: üres futás nem törölheti a korábbi szelvény-történetet.
    if report.days.is_empty() {
        return Err(anyhow::Error::new(EmptyBestOfError {
            model_version: report.model_version.clone(),
        }))
        .with_context(|| format!("best_of tárolás megtagadva: {}", report.model_version));
    }
    let mut tx = pool
        .begin()
        .await
        .context("kitti_lab best_of tranzakció indítása")?;

    sqlx::query("DELETE FROM kitti_lab.best_of_run WHERE run_date = $1 AND model_version = $2")
        .bind(run_date)
        .bind(&report.model_version)
        .execute(&mut *tx)
        .await
        .context("korábbi best_of futás törlése")?;
    sqlx::query(
        "DELETE FROM kitti_lab.best_of_ticket
          WHERE model_version = $1 AND match_date BETWEEN $2 AND $3",
    )
    .bind(&report.model_version)
    .bind(report.from)
    .bind(report.to)
    .execute(&mut *tx)
    .await
    .context("korábbi best_of szelvények törlése")?;

    let summary = &report.summary;
    sqlx::query(
        "INSERT INTO kitti_lab.best_of_run
         (run_date, model_version, date_from, date_to, markets, days, no_ticket_days,
          tickets, won_tickets, lost_tickets, open_tickets, tips, tips_won, tips_lost,
          tips_void, staked, payout, profit, roi, hit_rate, ticket_hit_rate, avg_odds)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$20,$21,$22)",
    )
    .bind(run_date)
    .bind(&report.model_version)
    .bind(report.from)
    .bind(report.to)
    .bind(&report.markets)
    .bind(summary.days as i32)
    .bind(summary.no_ticket_days as i32)
    .bind(summary.tickets as i32)
    .bind(summary.won_tickets as i32)
    .bind(summary.lost_tickets as i32)
    .bind(summary.open_tickets as i32)
    .bind(summary.tips as i32)
    .bind(summary.tips_won as i32)
    .bind(summary.tips_lost as i32)
    .bind(summary.tips_void as i32)
    .bind(summary.staked)
    .bind(summary.payout)
    .bind(summary.profit)
    .bind(summary.roi)
    .bind(summary.hit_rate)
    .bind(summary.ticket_hit_rate)
    .bind(summary.avg_odds)
    .execute(&mut *tx)
    .await
    .context("kitti_lab.best_of_run írása")?;

    for day in &report.days {
        let ticket_id = Uuid::now_v7();
        let (
            status,
            legs,
            combined_odds,
            combined_probability,
            won_legs,
            lost_legs,
            void_legs,
            open_legs,
            payout,
            profit,
        ) = match &day.ticket {
            Some(ticket) => (
                ticket.status.as_str(),
                ticket.legs.len() as i32,
                Some(ticket.combined_odds),
                Some(ticket.combined_probability),
                ticket.won_legs as i32,
                ticket.lost_legs as i32,
                ticket.void_legs as i32,
                ticket.open_legs as i32,
                ticket.payout,
                ticket.profit,
            ),
            None => ("no_ticket", 0, None, None, 0, 0, 0, 0, None, None),
        };
        sqlx::query(
            "INSERT INTO kitti_lab.best_of_ticket
             (id, model_version, match_date, status, candidates, eligible_matches, legs,
              combined_odds, combined_probability, won_legs, lost_legs, void_legs,
              open_legs, stake, payout, profit, computed_on)
             VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17)",
        )
        .bind(ticket_id)
        .bind(&report.model_version)
        .bind(day.match_date)
        .bind(status)
        .bind(day.candidates as i32)
        .bind(day.eligible_matches as i32)
        .bind(legs)
        .bind(combined_odds)
        .bind(combined_probability)
        .bind(won_legs)
        .bind(lost_legs)
        .bind(void_legs)
        .bind(open_legs)
        .bind(STAKE)
        .bind(payout)
        .bind(profit)
        .bind(run_date)
        .execute(&mut *tx)
        .await
        .context("kitti_lab.best_of_ticket írása")?;

        if let Some(ticket) = &day.ticket {
            for leg in &ticket.legs {
                sqlx::query(
                    "INSERT INTO kitti_lab.best_of_leg
                     (ticket_id, rank, match_id, home, away, market, outcome, line, odds,
                      model_probability, probability, edge, result, explanation)
                     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14)",
                )
                .bind(ticket_id)
                .bind(leg.rank as i16)
                .bind(leg.match_id)
                .bind(&leg.home)
                .bind(&leg.away)
                .bind(&leg.market)
                .bind(&leg.outcome)
                .bind(leg.line)
                .bind(leg.odds)
                .bind(leg.model_probability)
                .bind(leg.probability)
                .bind(leg.edge)
                .bind(leg.result.as_str())
                .bind(&leg.explanation)
                .execute(&mut *tx)
                .await
                .context("kitti_lab.best_of_leg írása")?;
            }
        }
    }

    tx.commit()
        .await
        .context("kitti_lab best_of tranzakció mentése")?;
    Ok(())
}

const RUN_COLUMNS: &str = "run_date, model_version, date_from, date_to, markets, days, \
     no_ticket_days, tickets, won_tickets, lost_tickets, open_tickets, tips, tips_won, \
     tips_lost, tips_void, staked, payout, profit, roi, hit_rate, ticket_hit_rate, avg_odds";

/// Modellverziónként a legfrissebb „5 Best of” futás.
pub async fn latest_runs(pool: &PgPool) -> Result<Vec<StoredBestOfRun>> {
    sqlx::query_as::<_, StoredBestOfRun>(&format!(
        "SELECT {RUN_COLUMNS} FROM (
             SELECT DISTINCT ON (model_version) {RUN_COLUMNS}
               FROM kitti_lab.best_of_run
              ORDER BY model_version, run_date DESC
         ) latest
         ORDER BY run_date DESC, model_version"
    ))
    .fetch_all(pool)
    .await
    .context("legutóbbi best_of futások lekérése")
}

/// Egy verzió napi szelvényei a megadott napokra, legújabb elöl.
pub async fn recent_tickets(
    pool: &PgPool,
    model_version: &str,
    from: NaiveDate,
    to: NaiveDate,
) -> Result<Vec<StoredBestOfTicket>> {
    sqlx::query_as::<_, StoredBestOfTicket>(
        "SELECT id, model_version, match_date, status, candidates, eligible_matches, legs,
                combined_odds, combined_probability, won_legs, lost_legs, void_legs,
                open_legs, payout, profit, computed_on
           FROM kitti_lab.best_of_ticket
          WHERE model_version = $1 AND match_date BETWEEN $2 AND $3
          ORDER BY match_date DESC",
    )
    .bind(model_version)
    .bind(from)
    .bind(to)
    .fetch_all(pool)
    .await
    .context("best_of napi szelvények lekérése")
}

/// Egy szelvény lábai rangsor szerint.
pub async fn ticket_legs(pool: &PgPool, ticket_id: Uuid) -> Result<Vec<StoredBestOfLeg>> {
    sqlx::query_as::<_, StoredBestOfLeg>(
        "SELECT rank, match_id, home, away, market, outcome, line, odds,
                model_probability, probability, edge, result, explanation
           FROM kitti_lab.best_of_leg
          WHERE ticket_id = $1
          ORDER BY rank",
    )
    .bind(ticket_id)
    .fetch_all(pool)
    .await
    .context("best_of szelvény lábainak lekérése")
}

/// A napi futás során már eltárolt modellverziók a megadott napra.
pub async fn versions_on_run_date(pool: &PgPool, run_date: NaiveDate) -> Result<Vec<String>> {
    sqlx::query_scalar(
        "SELECT model_version FROM kitti_lab.best_of_run
          WHERE run_date = $1
          ORDER BY model_version",
    )
    .bind(run_date)
    .fetch_all(pool)
    .await
    .context("best_of napi verziók lekérése")
}

/// Létezik-e már a napi futás erre a napra és verzióra.
pub async fn run_exists(pool: &PgPool, run_date: NaiveDate, model_version: &str) -> Result<bool> {
    sqlx::query_scalar(
        "SELECT EXISTS(
             SELECT 1 FROM kitti_lab.best_of_run
              WHERE run_date = $1 AND model_version = $2
         )",
    )
    .bind(run_date)
    .bind(model_version)
    .fetch_one(pool)
    .await
    .context("best_of futás létezésének ellenőrzése")
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::best_of::BestOfSummary;

    fn lazy_pool() -> PgPool {
        sqlx::postgres::PgPoolOptions::new()
            .connect_lazy("postgres://user:pass@127.0.0.1:1/none")
            .expect("lazy pool")
    }

    #[tokio::test]
    async fn empty_report_does_not_delete_tickets() {
        let report = BestOfReport {
            model_version: "test-empty".to_string(),
            from: NaiveDate::from_ymd_opt(2026, 12, 18).expect("dátum"),
            to: NaiveDate::from_ymd_opt(2026, 12, 24).expect("dátum"),
            markets: vec!["1x2".to_string()],
            days: Vec::new(),
            summary: BestOfSummary::default(),
        };
        let err = store_run(
            &lazy_pool(),
            NaiveDate::from_ymd_opt(2026, 12, 26).expect("dátum"),
            &report,
        )
        .await
        .expect_err("0 napos riport nem tárolható");
        assert!(
            err.chain().any(|cause| cause.is::<EmptyBestOfError>()),
            "a hiba típusa EmptyBestOfError: {err}"
        );
    }
}
