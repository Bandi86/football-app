//! Auditált kézi fordulócímke-revízió. A `rounds-backfill` csak a rögzített
//! research megfigyelésekből pótol; amikor a forrás nem ad kört, de a
//! naptár más forrásból egyértelmű, itt lehet tudatosan, visszafordíthatóan
//! rögzíteni (dry-run alapból).

use anyhow::{Result, bail};
use chrono::NaiveDate;
use sqlx::PgPool;
use uuid::Uuid;

#[derive(Debug, Default)]
pub struct RoundLabelReport {
    pub candidates: i64,
    pub updated: i64,
    pub applied: bool,
}

pub async fn run(
    pool: &PgPool,
    date: NaiveDate,
    competition: &str,
    round: &str,
    reason: &str,
    apply: bool,
) -> Result<RoundLabelReport> {
    let round = validate(round, reason)?;
    let rows: Vec<(Uuid, Option<String>)> = sqlx::query_as(
        "SELECT m.id, m.round_label
           FROM core.match m
           JOIN core.competition c ON c.id = m.competition_id
          WHERE (m.kickoff_at AT TIME ZONE 'Europe/Budapest')::date = $1
            AND c.name = $2
            AND (m.round_label IS NULL OR m.round_label <> $3)
          ORDER BY m.kickoff_at, m.id",
    )
    .bind(date)
    .bind(competition)
    .bind(round)
    .fetch_all(pool)
    .await?;
    let mut report = RoundLabelReport {
        candidates: rows.len() as i64,
        applied: apply,
        ..Default::default()
    };
    if !apply {
        return Ok(report);
    }
    for (match_id, old) in rows {
        let mut tx = pool.begin().await?;
        sqlx::query("UPDATE core.match SET round_label=$2, updated_at=now() WHERE id=$1")
            .bind(match_id)
            .bind(round)
            .execute(&mut *tx)
            .await?;
        sqlx::query(
            "INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
             VALUES ($1,'cli','round_label_revision','match',$2,$3)",
        )
        .bind(Uuid::now_v7())
        .bind(match_id)
        .bind(serde_json::json!({
            "reason": reason,
            "date": date.to_string(),
            "competition": competition,
            "old_round_label": old,
            "new_round_label": round,
        }))
        .execute(&mut *tx)
        .await?;
        tx.commit().await?;
        report.updated += 1;
    }
    Ok(report)
}

/// Tiszta validáció: üres címke vagy rövid indoklás nem írhat.
fn validate<'a>(round: &'a str, reason: &str) -> Result<&'a str> {
    let round = round.trim();
    if round.is_empty() {
        bail!("a fordulócímke nem lehet üres");
    }
    if reason.trim().len() < 10 {
        bail!("a revízió indoklása kötelező (legalább 10 karakter)");
    }
    Ok(round)
}
#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn empty_round_and_short_reason_are_refused() {
        assert!(validate(" ", "hosszú indoklás").is_err());
        assert!(validate("Round 14", "rövid").is_err());
        assert_eq!(
            validate(" Round 14 ", "Forrás: OneFootball, 2026-12-07").unwrap(),
            "Round 14"
        );
    }
}
