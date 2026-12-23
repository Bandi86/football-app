//! `GET /v1/signals` — reggeli, meccs előtti „Top jelzések” szűrhető listája.
//! A napi áttekintőből (egyetlen adatforrásból) válogat: Átlag % (modell +
//! Forebet) szerint csökkenően, piac/vonal/kimenet, verseny, küszöb és
//! időbeli előretekintés szerint szűrve.

use std::cmp::Ordering;
use std::collections::HashMap;

use axum::Json;
use axum::extract::{Query, State};
use axum::http::HeaderMap;
use chrono::{NaiveDate, Utc};
use football_storage::repositories::daily_report::{
    DailyReport, DailyReportBoardRow, REPORT_TIMEZONE, fetch_daily_report,
};
use serde::{Deserialize, Serialize};
use utoipa::ToSchema;
use uuid::Uuid;

use crate::AppState;
use crate::auth::{Scope, authorize};
use crate::error::{ApiError, AppError};
use crate::routes::today_budapest;

#[derive(Debug, Deserialize)]
pub struct SignalsQuery {
    pub date: Option<NaiveDate>,
    #[serde(default = "default_true")]
    pub upcoming_only: bool,
    pub market: Option<String>,
    pub line: Option<f64>,
    pub outcome: Option<String>,
    pub competition_id: Option<Uuid>,
    pub min_avg_pct: Option<f64>,
    pub require: Option<String>,
    pub limit: Option<i64>,
}

fn default_true() -> bool {
    true
}

#[derive(Debug, Serialize, Deserialize, ToSchema)]
pub struct SignalRow {
    pub rank: i32,
    pub match_id: Uuid,
    pub kickoff_at: chrono::DateTime<Utc>,
    pub kickoff_local: String,
    pub home: String,
    pub away: String,
    pub competition_id: Uuid,
    pub competition_name: String,
    pub board_key: String,
    pub market: String,
    pub line: Option<f64>,
    pub outcome: String,
    pub title: String,
    pub avg_pct: f64,
    pub model_pct: Option<f64>,
    pub forebet_pct: Option<f64>,
    pub fair_market_pct: Option<f64>,
    pub best_odds: Option<f64>,
    pub best_odds_source: Option<String>,
    pub sources: Vec<String>,
}

#[derive(Debug, Serialize, Deserialize, ToSchema)]
pub struct FacetItem {
    pub key: String,
    pub label: String,
    pub count: usize,
}

#[derive(Debug, Serialize, Deserialize, ToSchema)]
pub struct SignalsFacets {
    pub markets: Vec<FacetItem>,
    pub outcomes: Vec<FacetItem>,
    pub competitions: Vec<FacetItem>,
    pub upcoming_matches: usize,
    pub total_matches: usize,
}

#[derive(Debug, Serialize, Deserialize, ToSchema)]
pub struct SignalsResponse {
    pub date: NaiveDate,
    pub as_of: chrono::DateTime<Utc>,
    pub timezone: String,
    pub upcoming_only: bool,
    pub limit: i64,
    pub facets: SignalsFacets,
    pub signals: Vec<SignalRow>,
}

fn market_label(market: &str) -> &'static str {
    match market {
        "1x2" => "1X2",
        "ou" => "Gólszám",
        "btts" => "BTTS",
        "dc" => "Dupla esély",
        "dnb" => "DNB",
        "home_clean_sheet" => "Hazai clean sheet",
        "away_clean_sheet" => "Vendég clean sheet",
        "odd_even" => "Páratlan/Páros",
        "cards" => "Kártyák",
        "corners" => "Szögletek",
        "ht_1x2" => "Félidő 1X2",
        _ => "Extra",
    }
}

fn matches_require(row: &DailyReportBoardRow, require: &str) -> bool {
    match require {
        "both" => row.model_pct.is_some() && row.forebet_pct.is_some(),
        "model" => row.model_pct.is_some(),
        "forebet" => row.forebet_pct.is_some(),
        _ => true,
    }
}

fn build_response(
    report: &DailyReport,
    now: chrono::DateTime<Utc>,
    query: &SignalsQuery,
    limit: i64,
) -> SignalsResponse {
    let matches_by_id: HashMap<
        Uuid,
        &football_storage::repositories::daily_report::DailyReportMatch,
    > = report.matches.iter().map(|m| (m.id, m)).collect();
    let upcoming = |id: &Uuid| -> bool {
        !query.upcoming_only
            || matches_by_id
                .get(id)
                .map(|m| m.kickoff_at > now)
                .unwrap_or(false)
    };

    // Facetek a dátum + előretekintés (+ opcionális verseny) alapján, hogy a
    // szűrők közötti váltáskor látszódjanak a rendelkezésre álló lehetőségek.
    let mut markets: HashMap<String, usize> = HashMap::new();
    let mut outcomes: HashMap<String, String> = HashMap::new();
    let mut outcome_counts: HashMap<String, usize> = HashMap::new();
    let mut comps: HashMap<(Uuid, String), usize> = HashMap::new();
    for board in &report.boards {
        for row in &board.rows {
            if !upcoming(&row.match_id) {
                continue;
            }
            if let Some(cid) = query.competition_id
                && matches_by_id.get(&row.match_id).map(|m| m.competition_id) != Some(cid)
            {
                continue;
            }
            if row.avg_pct.is_none() {
                continue;
            }
            *markets.entry(board.market.clone()).or_default() += 1;
            *outcome_counts.entry(board.key.clone()).or_default() += 1;
            outcomes
                .entry(board.key.clone())
                .or_insert_with(|| board.title.clone());
            if let Some(m) = matches_by_id.get(&row.match_id) {
                *comps
                    .entry((m.competition_id, m.competition_name.clone()))
                    .or_default() += 1;
            }
        }
    }

    let mut market_items: Vec<FacetItem> = markets
        .into_iter()
        .map(|(key, count)| FacetItem {
            label: market_label(&key).to_string(),
            key,
            count,
        })
        .collect();
    market_items.sort_by(|a, b| b.count.cmp(&a.count).then_with(|| a.key.cmp(&b.key)));

    let mut outcome_items: Vec<FacetItem> = outcome_counts
        .into_iter()
        .map(|(key, count)| FacetItem {
            label: outcomes.get(&key).cloned().unwrap_or_else(|| key.clone()),
            key,
            count,
        })
        .collect();
    outcome_items.sort_by(|a, b| a.label.cmp(&b.label));

    let mut comp_items: Vec<FacetItem> = comps
        .into_iter()
        .map(|((id, name), count)| FacetItem {
            key: id.to_string(),
            label: name,
            count,
        })
        .collect();
    comp_items.sort_by(|a, b| b.count.cmp(&a.count).then_with(|| a.label.cmp(&b.label)));

    let mut signals = Vec::new();
    for board in &report.boards {
        if let Some(market) = query.market.as_deref()
            && market != "all"
            && board.market != market
        {
            continue;
        }
        if let Some(line) = query.line
            && board.line.map(|l| (l * 10.0).round() / 10.0) != Some((line * 10.0).round() / 10.0)
        {
            continue;
        }
        if let Some(outcome) = query.outcome.as_deref()
            && board.outcome != outcome
            && board.key != outcome
        {
            continue;
        }
        for row in &board.rows {
            if !upcoming(&row.match_id) {
                continue;
            }
            if let Some(cid) = query.competition_id
                && matches_by_id.get(&row.match_id).map(|m| m.competition_id) != Some(cid)
            {
                continue;
            }
            let Some(avg) = row.avg_pct else { continue };
            if let Some(min) = query.min_avg_pct
                && avg < min
            {
                continue;
            }
            if !matches_require(row, query.require.as_deref().unwrap_or("none")) {
                continue;
            }
            let Some(m) = matches_by_id.get(&row.match_id) else {
                continue;
            };
            signals.push(SignalRow {
                rank: 0,
                match_id: row.match_id,
                kickoff_at: m.kickoff_at,
                kickoff_local: m.kickoff_local.clone(),
                home: m.home.clone(),
                away: m.away.clone(),
                competition_id: m.competition_id,
                competition_name: m.competition_name.clone(),
                board_key: board.key.clone(),
                market: board.market.clone(),
                line: board.line,
                outcome: board.outcome.clone(),
                title: board.title.clone(),
                avg_pct: avg,
                model_pct: row.model_pct,
                forebet_pct: row.forebet_pct,
                fair_market_pct: row.fair_market_pct,
                best_odds: row.best_odds,
                best_odds_source: row.best_odds_source.clone(),
                sources: row.sources.clone(),
            });
        }
    }
    signals.sort_by(|a, b| {
        b.avg_pct
            .partial_cmp(&a.avg_pct)
            .unwrap_or(Ordering::Equal)
            .then_with(|| a.kickoff_at.cmp(&b.kickoff_at))
            .then_with(|| a.match_id.cmp(&b.match_id))
            .then_with(|| a.board_key.cmp(&b.board_key))
    });
    signals.truncate(limit as usize);
    for (i, row) in signals.iter_mut().enumerate() {
        row.rank = i as i32 + 1;
    }

    let upcoming_matches = report.matches.iter().filter(|m| m.kickoff_at > now).count();
    let filter_comp = |cid: Uuid| query.competition_id.map(|c| c == cid).unwrap_or(true);
    let total_matches = report
        .matches
        .iter()
        .filter(|m| filter_comp(m.competition_id))
        .count();

    SignalsResponse {
        date: report.date,
        as_of: now,
        timezone: REPORT_TIMEZONE.into(),
        upcoming_only: query.upcoming_only,
        limit,
        facets: SignalsFacets {
            markets: market_items,
            outcomes: outcome_items,
            competitions: comp_items,
            upcoming_matches,
            total_matches,
        },
        signals,
    }
}

#[utoipa::path(
    get,
    path = "/v1/signals",
    tag = "nap",
    summary = "Meccs előtti Top jelzések: Átlag % szerint szűrhető piac/kimenet ranglista",
    params(
        ("date" = Option<String>, Query, description = "Naptári nap YYYY-MM-DD (alap: ma Budapesten)"),
        ("upcoming_only" = Option<bool>, Query, description = "Csak el nem kezdődött meccsek (alap: true)"),
        ("market" = Option<String>, Query, description = "Piac család (pl. cards, corners, btts, ou, 1x2) vagy all"),
        ("line" = Option<f64>, Query, description = "Vonal (pl. 4.5 kártya, 9.5 szöglet)"),
        ("outcome" = Option<String>, Query, description = "Kimenet (pl. over, under, yes) vagy board kulcs"),
        ("competition_id" = Option<String>, Query, description = "Verseny UUID"),
        ("min_avg_pct" = Option<f64>, Query, description = "Minimális Átlag % (0–100)"),
        ("require" = Option<String>, Query, description = "none|both|model|forebet"),
        ("limit" = Option<i64>, Query, description = "Top N (1–50, alap 5)")
    ),
    responses(
        (status = 200, body = SignalsResponse),
        (status = 400, body = ApiError),
        (status = 401, body = ApiError),
        (status = 500, body = ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn signals(
    State(state): State<AppState>,
    headers: HeaderMap,
    Query(query): Query<SignalsQuery>,
) -> Result<Json<SignalsResponse>, AppError> {
    authorize(&headers, Scope::Read, &state.read_token, &state.ops_token)?;
    let date = query.date.unwrap_or_else(today_budapest);
    let limit = query.limit.unwrap_or(5).clamp(1, 50);
    if let Some(min) = query.min_avg_pct
        && !(0.0..=100.0).contains(&min)
    {
        return Err(AppError::bad_request(
            "A min_avg_pct 0 és 100 között legyen.",
        ));
    }
    if let Some(require) = query.require.as_deref()
        && !["none", "both", "model", "forebet"].contains(&require)
    {
        return Err(AppError::bad_request(
            "A require none|both|model|forebet legyen.",
        ));
    }
    let report = fetch_daily_report(&state.pool, date).await.map_err(|e| {
        tracing::error!(error=%e, %date, "Top jelzések lekérdezése");
        AppError::internal("A jelzések lekérdezése sikertelen.")
    })?;
    Ok(Json(build_response(&report, Utc::now(), &query, limit)))
}
