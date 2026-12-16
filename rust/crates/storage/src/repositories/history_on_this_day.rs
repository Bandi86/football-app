//! „Ezen a napon régen” (2026-12-16, app-reform 7): ugyanazon naptári nap
//! korábbi évekből származó, eredménnyel rendelkező meccsek. Csak olvasott
//! kanonikus adat; a dátum Budapest szerinti nap.

use anyhow::{Context, Result};
use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use sqlx::{FromRow, PgPool};
use utoipa::ToSchema;
use uuid::Uuid;

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema, FromRow)]
pub struct OnThisDayMatch {
    pub match_id: Uuid,
    pub kickoff_at: DateTime<Utc>,
    pub home_name: String,
    pub away_name: String,
    pub home_ft: Option<i16>,
    pub away_ft: Option<i16>,
    pub competition_name: String,
}

pub async fn fetch_on_this_day(
    pool: &PgPool,
    month: i32,
    day: i32,
    limit: i64,
) -> Result<Vec<OnThisDayMatch>> {
    sqlx::query_as::<_, OnThisDayMatch>(
        "SELECT m.id AS match_id, m.kickoff_at,
                ht.name AS home_name, at.name AS away_name,
                r.home_ft, r.away_ft, c.name AS competition_name
           FROM core.match m
           JOIN core.team ht ON ht.id = m.home_team_id
           JOIN core.team at ON at.id = m.away_team_id
           JOIN core.competition c ON c.id = m.competition_id
           JOIN core.match_result r ON r.match_id = m.id
          WHERE m.status IN ('finished', 'awarded')
            AND r.home_ft IS NOT NULL AND r.away_ft IS NOT NULL
            AND EXTRACT(MONTH FROM (m.kickoff_at AT TIME ZONE 'Europe/Budapest')) = $1
            AND EXTRACT(DAY FROM (m.kickoff_at AT TIME ZONE 'Europe/Budapest')) = $2
            AND EXTRACT(YEAR FROM (m.kickoff_at AT TIME ZONE 'Europe/Budapest'))
                < EXTRACT(YEAR FROM (now() AT TIME ZONE 'Europe/Budapest'))
          ORDER BY m.kickoff_at DESC
          LIMIT $3",
    )
    .bind(month)
    .bind(day)
    .bind(limit)
    .fetch_all(pool)
    .await
    .context("ezen a napon régen lekérése")
}
