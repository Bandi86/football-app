//! Napi modell-összegzés (2026-12-16, app-reform 3a/2): meccsenkénti
//! legfrissebb 1X2 / O2.5 / BTTS valószínűségek a napi kártyákhoz,
//! egyetlen lekérdezésből. Hiányzó modell esetén a meccs kimarad; a kliens
//! ezt „nincs modell” állapotként kezeli, nem 0-ként.

use anyhow::{Context, Result};
use chrono::NaiveDate;
use serde::{Deserialize, Serialize};
use sqlx::{FromRow, PgPool};
use utoipa::ToSchema;
use uuid::Uuid;

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema, FromRow)]
pub struct DayMatchPredictionSummary {
    pub match_id: Uuid,
    pub model_version: String,
    pub home: Option<f64>,
    pub draw: Option<f64>,
    pub away: Option<f64>,
    pub over25: Option<f64>,
    pub btts_yes: Option<f64>,
    pub top_outcome: Option<String>,
    pub top_probability: Option<f64>,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct DaySummary {
    pub date: NaiveDate,
    pub timezone: String,
    pub model_version: Option<String>,
    pub matches: Vec<DayMatchPredictionSummary>,
}

#[derive(FromRow)]
struct SummaryRow {
    match_id: Uuid,
    model_version: String,
    home: Option<f64>,
    draw: Option<f64>,
    away: Option<f64>,
    over25: Option<f64>,
    btts_yes: Option<f64>,
}

pub async fn fetch_day_summary(
    pool: &PgPool,
    date: NaiveDate,
    timezone: &str,
) -> Result<DaySummary> {
    // A nap a megadott időzóna helyi napja (a /v1/day/{date} szerződésével
    // azonos). A legfrissebb as_of-ú és legfrissebb modellverziójú sorokat
    // vesszük; ha egy meccsnek nincs predikciója, nem szerepel a listában.
    let rows = sqlx::query_as::<_, SummaryRow>(
        "WITH latest AS (
             SELECT p.match_id, max(p.as_of) AS max_as_of
               FROM analytics.prediction p
               JOIN core.match m ON m.id = p.match_id
              WHERE m.kickoff_at >= (($1::date)::timestamp AT TIME ZONE $2)
                AND m.kickoff_at < ((($1::date + 1)::timestamp) AT TIME ZONE $2)
              GROUP BY p.match_id
         )
         SELECT p.match_id,
                p.model_version,
                max(p.probability) FILTER (WHERE p.market = '1x2' AND p.outcome = 'home')::float8 AS home,
                max(p.probability) FILTER (WHERE p.market = '1x2' AND p.outcome = 'draw')::float8 AS draw,
                max(p.probability) FILTER (WHERE p.market = '1x2' AND p.outcome = 'away')::float8 AS away,
                max(p.probability) FILTER (WHERE p.market = 'ou' AND p.outcome = 'over' AND p.line = 2.5)::float8 AS over25,
                max(p.probability) FILTER (WHERE p.market = 'btts' AND p.outcome = 'yes')::float8 AS btts_yes
           FROM latest l
           JOIN analytics.prediction p
             ON p.match_id = l.match_id AND p.as_of = l.max_as_of
          WHERE p.model_version = (
              SELECT p2.model_version
                FROM analytics.prediction p2
               WHERE p2.match_id = l.match_id AND p2.as_of = l.max_as_of
               ORDER BY p2.model_version DESC LIMIT 1
          )
          GROUP BY p.match_id, p.model_version
          ORDER BY p.match_id",
    )
    .bind(date)
    .bind(timezone)
    .fetch_all(pool)
    .await
    .context("napi modell-összegzés lekérése")?;

    let mut matches: Vec<DayMatchPredictionSummary> = rows
        .into_iter()
        .map(|row| {
            let candidates = [("home", row.home), ("draw", row.draw), ("away", row.away)];
            let top = candidates
                .iter()
                .filter_map(|(outcome, p)| p.map(|value| (*outcome, value)))
                .max_by(|a, b| a.1.partial_cmp(&b.1).unwrap_or(std::cmp::Ordering::Equal));
            DayMatchPredictionSummary {
                match_id: row.match_id,
                model_version: row.model_version,
                home: row.home,
                draw: row.draw,
                away: row.away,
                over25: row.over25,
                btts_yes: row.btts_yes,
                top_outcome: top.map(|(outcome, _)| outcome.to_string()),
                top_probability: top.map(|(_, value)| value),
            }
        })
        .collect();
    matches.sort_by_key(|m| m.match_id);
    let model_version = matches.first().map(|m| m.model_version.clone());
    Ok(DaySummary {
        date,
        timezone: timezone.to_string(),
        model_version,
        matches,
    })
}
