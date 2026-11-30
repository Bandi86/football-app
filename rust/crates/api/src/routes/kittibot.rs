//! Kitti Bot — teszt fogadórendszer: napi kiválasztás, Kelly-tét, validáció.

use axum::Json;
use axum::extract::{Path, Query, State};
use axum::http::HeaderMap;
use chrono::NaiveDate;
use football_kittybot::model::BotDay;
use football_kittybot::repository;
use serde::Deserialize;

use crate::AppState;
use crate::auth::{Scope, authorize};
use crate::error::AppError;

#[derive(Debug, Deserialize)]
pub struct BotQuery {
    pub date: NaiveDate,
    #[serde(default = "default_fresh")]
    pub fresh_hours: i64,
}

fn default_fresh() -> i64 {
    24
}

fn empty_day(date: NaiveDate) -> BotDay {
    BotDay {
        date,
        status: "no_day".into(),
        decision_notes: String::new(),
        portfolio: 0.0,
        day_profit: 0.0,
        drawdown: 0.0,
        rule_version: football_kittybot::RULE_VERSION.into(),
        slips: Vec::new(),
        ledger: Vec::new(),
        lessons: Vec::new(),
    }
}

pub async fn day(
    State(state): State<AppState>,
    headers: HeaderMap,
    Path(date): Path<NaiveDate>,
) -> Result<Json<BotDay>, AppError> {
    authorize(&headers, Scope::Read, &state.read_token, &state.ops_token)?;
    let day = repository::fetch_day(&state.pool, date)
        .await
        .map_err(|e| AppError::internal(e.to_string()))?
        .unwrap_or_else(|| empty_day(date));
    Ok(Json(day))
}

pub async fn generate(
    State(state): State<AppState>,
    headers: HeaderMap,
    Query(query): Query<BotQuery>,
) -> Result<Json<BotDay>, AppError> {
    authorize(&headers, Scope::Ops, &state.read_token, &state.ops_token)?;
    repository::generate_day(&state.pool, query.date, query.fresh_hours)
        .await
        .map_err(|e| AppError::internal(e.to_string()))?;
    let day = repository::fetch_day(&state.pool, query.date)
        .await
        .map_err(|e| AppError::internal(e.to_string()))?
        .unwrap_or_else(|| empty_day(query.date));
    Ok(Json(day))
}

pub async fn settle(
    State(state): State<AppState>,
    headers: HeaderMap,
    Query(query): Query<BotQuery>,
) -> Result<Json<BotDay>, AppError> {
    authorize(&headers, Scope::Ops, &state.read_token, &state.ops_token)?;
    repository::settle_day(&state.pool, query.date)
        .await
        .map_err(|e| AppError::internal(e.to_string()))?;
    let day = repository::fetch_day(&state.pool, query.date)
        .await
        .map_err(|e| AppError::internal(e.to_string()))?
        .unwrap_or_else(|| empty_day(query.date));
    Ok(Json(day))
}

#[derive(Debug, Deserialize)]
pub struct StatsQuery {
    pub from: NaiveDate,
    pub to: NaiveDate,
}

pub async fn stats(
    State(state): State<AppState>,
    headers: HeaderMap,
    Query(query): Query<StatsQuery>,
) -> Result<Json<Vec<football_kittybot::model::ThemeStat>>, AppError> {
    authorize(&headers, Scope::Read, &state.read_token, &state.ops_token)?;
    let rows = repository::fetch_stats(&state.pool, query.from, query.to)
        .await
        .map_err(|e| AppError::internal(e.to_string()))?;
    Ok(Json(rows))
}

pub async fn theme_overlap(
    State(state): State<AppState>,
    headers: HeaderMap,
    Query(query): Query<StatsQuery>,
) -> Result<Json<Vec<football_kittybot::model::ThemeOverlap>>, AppError> {
    authorize(&headers, Scope::Read, &state.read_token, &state.ops_token)?;
    let rows = repository::fetch_theme_overlap(&state.pool, query.from, query.to)
        .await
        .map_err(|e| AppError::internal(e.to_string()))?;
    Ok(Json(rows))
}

pub async fn rules(
    State(state): State<AppState>,
    headers: HeaderMap,
) -> Result<Json<serde_json::Value>, AppError> {
    authorize(&headers, Scope::Read, &state.read_token, &state.ops_token)?;
    Ok(Json(repository::rules()))
}
