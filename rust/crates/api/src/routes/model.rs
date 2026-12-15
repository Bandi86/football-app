//! Modellszintű diagnosztika — read-only, read scope.
//!
//! A predikciós modell munkáját, eredményeit, piaconkénti erősségét,
//! kalibrációját, lefedettségi hiányait és a potenciális value beteket
//! mutatja. Nem ad fogadási tanácsot; minden szám a rögzített kanonikus
//! adatból jön (analytics.measurement / prediction, core.match_result,
//! fact.odds_quote).

use axum::{Json, extract::Query, extract::State, http::HeaderMap};
use chrono::NaiveDate;
use serde::{Deserialize, Serialize};
use sqlx::PgPool;
use utoipa::ToSchema;

use crate::{
    AppState,
    auth::{Scope, authorize},
    error::AppError,
};

#[derive(Debug, Serialize, Deserialize, ToSchema)]
pub struct ModelOverview {
    pub model_version: String,
    pub predictions_total: i64,
    pub measurement_from: Option<NaiveDate>,
    pub measurement_to: Option<NaiveDate>,
    pub markets: i64,
}

#[derive(Debug, Serialize, Deserialize, ToSchema)]
pub struct ModelMarket {
    pub market: String,
    pub sample_size: i32,
    pub brier: f64,
    pub brier_baseline: f64,
    pub brier_market: Option<f64>,
    pub difference: f64,
    pub ci_low: f64,
    pub ci_high: f64,
    pub top1_hits: i64,
    pub wilson_low: f64,
    pub wilson_high: f64,
    pub log_loss: f64,
    pub verdict: String,
}

#[derive(Debug, Serialize, Deserialize, ToSchema)]
pub struct ModelCalibration {
    pub bucket: i32,
    pub n: i64,
    pub predicted: f64,
    pub actual: f64,
    pub bias: f64,
}

#[derive(Debug, Serialize, Deserialize, ToSchema)]
pub struct ModelValueBet {
    pub match_id: String,
    pub home: String,
    pub away: String,
    pub market: String,
    pub outcome: String,
    pub model_probability: f64,
    pub market_probability: f64,
    pub edge: f64,
    pub odds: f64,
    pub source_url: String,
}

#[derive(Debug, Serialize, Deserialize, ToSchema)]
pub struct ModelCoverage {
    pub date: NaiveDate,
    pub finished: i64,
    pub pred_1x2: i64,
    pub pred_ou: i64,
    pub pred_btts: i64,
}

#[derive(Debug, Deserialize)]
pub struct MarketQuery {
    #[serde(default = "default_market")]
    pub market: String,
}

fn default_market() -> String {
    "1x2".to_string()
}

#[derive(Debug, Deserialize)]
pub struct DateRange {
    pub from: NaiveDate,
    pub to: NaiveDate,
}

#[derive(Debug, Deserialize)]
pub struct ValueBetQuery {
    pub date: NaiveDate,
    #[serde(default = "default_min_edge")]
    pub min_edge: f64,
}

fn default_min_edge() -> f64 {
    0.05
}

async fn latest_model_version(pool: &PgPool) -> Result<String, AppError> {
    sqlx::query_scalar::<_, String>(
        "SELECT model_version FROM analytics.prediction ORDER BY as_of DESC LIMIT 1",
    )
    .fetch_optional(pool)
    .await
    .map_err(crate::routes::model_internal)?
    .ok_or_else(|| AppError::internal("Nincs rögzített predikció".to_string()))
}

/// Összkép: aktív modellverzió, predikciók száma, mérési ablak.
#[utoipa::path(
    get,
    path = "/v1/model/overview",
    tag = "modell",
    summary = "Aktív modellverzió, predikciószám és mérési ablak",
    responses(
        (status = 200, body = ModelOverview),
        (status = 401, body = crate::error::ApiError),
        (status = 500, body = crate::error::ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn overview(
    State(state): State<AppState>,
    headers: HeaderMap,
) -> Result<Json<ModelOverview>, AppError> {
    authorize(&headers, Scope::Read, &state.read_token, &state.ops_token)?;
    let model_version = latest_model_version(&state.pool).await?;
    let predictions_total: i64 = sqlx::query_scalar("SELECT count(*) FROM analytics.prediction")
        .fetch_one(&state.pool)
        .await
        .map_err(crate::routes::model_internal)?;
    let (from, to, markets): (Option<NaiveDate>, Option<NaiveDate>, i64) = sqlx::query_as(
        "SELECT min(date_from), max(date_to), count(DISTINCT market) FROM analytics.measurement",
    )
    .fetch_one(&state.pool)
    .await
    .map_err(crate::routes::model_internal)?;
    Ok(Json(ModelOverview {
        model_version,
        predictions_total,
        measurement_from: from,
        measurement_to: to,
        markets,
    }))
}

/// Top-1 találatok száma a modellverzióra (a measurement tábla nem tárolja).
async fn top1_hits(pool: &PgPool, model_version: &str, market: &str) -> Result<i64, AppError> {
    let sql = match market {
        "1x2" => {
            r#"
            WITH p AS (
              SELECT p.match_id,
                     max(p.probability) FILTER (WHERE p.outcome='home') ph,
                     max(p.probability) FILTER (WHERE p.outcome='draw') pd,
                     max(p.probability) FILTER (WHERE p.outcome='away') pa
              FROM analytics.prediction p JOIN core.match m ON m.id=p.match_id
              WHERE p.model_version=$1 AND p.market='1x2' AND p.quality='ok'
                AND p.as_of <= m.kickoff_at GROUP BY p.match_id)
            SELECT count(*) FROM p JOIN core.match_result r ON r.match_id=p.match_id
            WHERE r.home_ft IS NOT NULL AND (
              (ph>=pd AND ph>=pa AND r.home_ft>r.away_ft) OR
              (pd>ph AND pd>=pa AND r.home_ft=r.away_ft) OR
              (pa>ph AND pa>pd AND r.home_ft<r.away_ft))"#
        }
        "ou" => {
            r#"
            WITH p AS (
              SELECT p.match_id,
                     max(p.probability) FILTER (WHERE p.outcome='over') po,
                     max(p.probability) FILTER (WHERE p.outcome='under') pu
              FROM analytics.prediction p JOIN core.match m ON m.id=p.match_id
              WHERE p.model_version=$1 AND p.market='ou' AND p.quality='ok'
                AND p.as_of <= m.kickoff_at GROUP BY p.match_id)
            SELECT count(*) FROM p JOIN core.match_result r ON r.match_id=p.match_id
            WHERE r.home_ft IS NOT NULL AND (
              (po>=pu AND r.home_ft+r.away_ft>2.5) OR
              (pu>po AND r.home_ft+r.away_ft<2.5))"#
        }
        "btts" => {
            r#"
            WITH p AS (
              SELECT p.match_id,
                     max(p.probability) FILTER (WHERE p.outcome='yes') py,
                     max(p.probability) FILTER (WHERE p.outcome='no') pn
              FROM analytics.prediction p JOIN core.match m ON m.id=p.match_id
              WHERE p.model_version=$1 AND p.market='btts' AND p.quality='ok'
                AND p.as_of <= m.kickoff_at GROUP BY p.match_id)
            SELECT count(*) FROM p JOIN core.match_result r ON r.match_id=p.match_id
            WHERE r.home_ft IS NOT NULL AND (
              (py>=pn AND r.home_ft>0 AND r.away_ft>0) OR
              (pn>py AND (r.home_ft=0 OR r.away_ft=0)))"#
        }
        _ => return Ok(0),
    };
    sqlx::query_scalar(sql)
        .bind(model_version)
        .fetch_one(pool)
        .await
        .map_err(crate::routes::model_internal)
}

/// Piaconkénti teljesítmény a legfrissebb mérésből, bázishoz és piachoz képest.
#[utoipa::path(
    get,
    path = "/v1/model/markets",
    tag = "modell",
    summary = "Piaconkénti modell-teljesítmény és verdikt",
    responses(
        (status = 200, body = Vec<ModelMarket>),
        (status = 401, body = crate::error::ApiError),
        (status = 500, body = crate::error::ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn markets(
    State(state): State<AppState>,
    headers: HeaderMap,
) -> Result<Json<Vec<ModelMarket>>, AppError> {
    authorize(&headers, Scope::Read, &state.read_token, &state.ops_token)?;
    let model_version = latest_model_version(&state.pool).await?;
    #[derive(sqlx::FromRow)]
    struct Row {
        market: String,
        sample_size: i32,
        brier: f64,
        brier_baseline: f64,
        brier_market: Option<f64>,
        difference: f64,
        ci_low: f64,
        ci_high: f64,
        log_loss: f64,
        wilson_low: f64,
        wilson_high: f64,
    }
    let rows = sqlx::query_as::<_, Row>(
        r#"SELECT DISTINCT ON (market) market, sample_size, brier, brier_baseline,
                  brier_market, difference, ci_low, ci_high, log_loss,
                  wilson_low, wilson_high
           FROM analytics.measurement WHERE model_version=$1
           ORDER BY market, created_at DESC"#,
    )
    .bind(&model_version)
    .fetch_all(&state.pool)
    .await
    .map_err(crate::routes::model_internal)?;
    let mut out = Vec::new();
    for r in rows {
        let base_beaten = r.difference < 0.0 && r.ci_high < 0.0;
        let verdict = if r.difference >= 0.0 {
            "worse_than_baseline"
        } else if !base_beaten {
            "no_skill"
        } else if let Some(m) = r.brier_market {
            if r.brier < m {
                "beats_baseline_and_market"
            } else {
                "beats_baseline_loses_to_market"
            }
        } else {
            // Nincs piaci minta erre a piacra (OU/BTTS záró odds hiányában):
            // a modellt nem önmagával hasonlítjuk össze — nincs verdikt.
            "no_market_baseline"
        }
        .to_string();
        out.push(ModelMarket {
            market: r.market.clone(),
            sample_size: r.sample_size,
            brier: r.brier,
            brier_baseline: r.brier_baseline,
            brier_market: r.brier_market,
            difference: r.difference,
            ci_low: r.ci_low,
            ci_high: r.ci_high,
            top1_hits: top1_hits(&state.pool, &model_version, &r.market).await?,
            wilson_low: r.wilson_low,
            wilson_high: r.wilson_high,
            log_loss: r.log_loss,
            verdict,
        });
    }
    Ok(Json(out))
}

/// Kalibráció: jósolt valószínűség vs. tényleges gyakoriság, 10 sávban.
#[utoipa::path(
    get,
    path = "/v1/model/calibration",
    tag = "modell",
    summary = "Kalibrációs sávok piaconként",
    params(("market" = Option<String>, Query, description = "1x2 | ou | btts (alap: 1x2)")),
    responses(
        (status = 200, body = Vec<ModelCalibration>),
        (status = 400, body = crate::error::ApiError),
        (status = 401, body = crate::error::ApiError),
        (status = 500, body = crate::error::ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn calibration(
    State(state): State<AppState>,
    headers: HeaderMap,
    Query(q): Query<MarketQuery>,
) -> Result<Json<Vec<ModelCalibration>>, AppError> {
    authorize(&headers, Scope::Read, &state.read_token, &state.ops_token)?;
    let model_version = latest_model_version(&state.pool).await?;
    let actual_expr = match q.market.as_str() {
        "1x2" => {
            "CASE WHEN p.outcome='home' AND r.home_ft>r.away_ft THEN 1 WHEN p.outcome='draw' AND r.home_ft=r.away_ft THEN 1 WHEN p.outcome='away' AND r.home_ft<r.away_ft THEN 1 ELSE 0 END"
        }
        "ou" => {
            "CASE WHEN p.outcome='over' AND r.home_ft+r.away_ft>p.line THEN 1 WHEN p.outcome='under' AND r.home_ft+r.away_ft<p.line THEN 1 ELSE 0 END"
        }
        "btts" => {
            "CASE WHEN p.outcome='yes' AND r.home_ft>0 AND r.away_ft>0 THEN 1 WHEN p.outcome='no' AND (r.home_ft=0 OR r.away_ft=0) THEN 1 ELSE 0 END"
        }
        _ => return Err(AppError::bad_request("Ismeretlen piac")),
    };
    let sql = format!(
        r#"SELECT width_bucket(p.probability, 0.0, 1.0, 10)::int AS bucket,
                  count(*)::bigint AS n,
                  avg(p.probability) AS predicted,
                  avg(({actual_expr})::int)::double precision AS actual
             FROM analytics.prediction p
             JOIN core.match m ON m.id=p.match_id
             JOIN core.match_result r ON r.match_id=p.match_id
            WHERE p.model_version=$1 AND p.market=$2 AND p.quality='ok'
              AND p.as_of <= m.kickoff_at
              AND r.home_ft IS NOT NULL AND r.away_ft IS NOT NULL
            GROUP BY 1 ORDER BY 1"#
    );
    #[derive(sqlx::FromRow)]
    struct Row {
        bucket: i32,
        n: i64,
        predicted: f64,
        actual: f64,
    }
    let rows = sqlx::query_as::<_, Row>(&sql)
        .bind(&model_version)
        .bind(&q.market)
        .fetch_all(&state.pool)
        .await
        .map_err(crate::routes::model_internal)?;
    Ok(Json(
        rows.into_iter()
            .map(|r| ModelCalibration {
                bucket: r.bucket,
                n: r.n,
                predicted: r.predicted,
                actual: r.actual,
                bias: r.actual - r.predicted,
            })
            .collect(),
    ))
}

/// Potenciális value betek: a modell által a piacnál magasabbra értékelt kimenetek.
#[utoipa::path(
    get,
    path = "/v1/model/value-bets",
    tag = "modell",
    summary = "Potenciális value betek egy napra",
    params(
        ("date" = String, Query, description = "Naptári nap, YYYY-MM-DD"),
        ("min_edge" = Option<f64>, Query, description = "Minimális edge (alap: 0.05)")
    ),
    responses(
        (status = 200, body = Vec<ModelValueBet>),
        (status = 400, body = crate::error::ApiError),
        (status = 401, body = crate::error::ApiError),
        (status = 500, body = crate::error::ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn value_bets(
    State(state): State<AppState>,
    headers: HeaderMap,
    Query(q): Query<ValueBetQuery>,
) -> Result<Json<Vec<ModelValueBet>>, AppError> {
    authorize(&headers, Scope::Read, &state.read_token, &state.ops_token)?;
    let model_version = latest_model_version(&state.pool).await?;
    #[derive(sqlx::FromRow)]
    struct Row {
        match_id: String,
        home: String,
        away: String,
        market: String,
        outcome: String,
        model_probability: f64,
        odds: f64,
        source_code: String,
        source_key: String,
    }
    let rows = sqlx::query_as::<_, Row>(
        r#"SELECT DISTINCT ON (p.match_id, p.market, p.outcome)
                  m.id::text AS match_id, ht.name AS home, aw.name AS away,
                  p.market, p.outcome, p.probability AS model_probability,
                  q.price::double precision AS odds,
                  s.code AS source_code, o.source_record_key AS source_key
             FROM analytics.prediction p
             JOIN core.match m ON m.id=p.match_id
             JOIN core.team ht ON ht.id=m.home_team_id
             JOIN core.team aw ON aw.id=m.away_team_id
             JOIN fact.odds_quote q ON q.match_id=m.id AND q.market=p.market
                  AND q.outcome=p.outcome AND q.line=p.line
             JOIN identity.source_entity_ref r ON r.entity_id=m.id AND r.entity_kind='match'
             JOIN stage.observation o ON o.source_record_key=r.source_entity_id
                  AND o.entity_kind='match' AND o.aspect='match_odds'
             JOIN ops.source s ON s.id=o.source_id
            WHERE (m.kickoff_at AT TIME ZONE 'UTC')::date=$1 AND p.model_version=$2 AND p.quality='ok'
                  AND p.as_of <= m.kickoff_at AND q.price BETWEEN 1.30 AND 5.00
                  AND p.probability - 1.0/q.price::double precision >= $3
            ORDER BY p.match_id, p.market, p.outcome, p.as_of DESC, q.price DESC"#,
    )
    .bind(q.date)
    .bind(&model_version)
    .bind(q.min_edge)
    .fetch_all(&state.pool)
    .await
    .map_err(crate::routes::model_internal)?;
    Ok(Json(
        rows.into_iter()
            .map(|r| {
                let digits: String = r
                    .source_key
                    .chars()
                    .skip_while(|c| !c.is_ascii_digit())
                    .collect();
                let url = match (r.source_code.as_str(), digits.is_empty()) {
                    ("research" | "fotmob", false) => {
                        format!("https://www.fotmob.com/match/{digits}")
                    }
                    ("espn", false) => {
                        format!("https://www.espn.com/soccer/match/_/gameId/{digits}")
                    }
                    ("livescore", false) => {
                        format!("https://www.livescore.com/en/football/match/{digits}")
                    }
                    ("tipplap", _) => format!("https://www.tipplap.hu/meccsek/{}", r.source_key),
                    _ => format!("source://{}/{}", r.source_code, r.source_key),
                };
                let market_probability = 1.0 / r.odds;
                ModelValueBet {
                    match_id: r.match_id,
                    home: r.home,
                    away: r.away,
                    market: r.market,
                    outcome: r.outcome,
                    edge: r.model_probability - market_probability,
                    model_probability: r.model_probability,
                    market_probability,
                    odds: r.odds,
                    source_url: url,
                }
            })
            .collect(),
    ))
}

/// Lefedettség: lezárt meccsek vs. rögzített predikciók piaconként.
#[utoipa::path(
    get,
    path = "/v1/model/coverage",
    tag = "modell",
    summary = "Lezárt meccsek és predikciók lefedettsége",
    params(
        ("from" = String, Query, description = "Kezdő nap, YYYY-MM-DD"),
        ("to" = String, Query, description = "Záró nap, YYYY-MM-DD")
    ),
    responses(
        (status = 200, body = Vec<ModelCoverage>),
        (status = 400, body = crate::error::ApiError),
        (status = 401, body = crate::error::ApiError),
        (status = 500, body = crate::error::ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn coverage(
    State(state): State<AppState>,
    headers: HeaderMap,
    Query(q): Query<DateRange>,
) -> Result<Json<Vec<ModelCoverage>>, AppError> {
    authorize(&headers, Scope::Read, &state.read_token, &state.ops_token)?;
    let model_version = latest_model_version(&state.pool).await?;
    #[derive(sqlx::FromRow)]
    struct Row {
        date: NaiveDate,
        finished: i64,
        pred_1x2: i64,
        pred_ou: i64,
        pred_btts: i64,
    }
    let rows = sqlx::query_as::<_, Row>(
        r#"SELECT (m.kickoff_at AT TIME ZONE 'UTC')::date AS date,
                  count(*)::bigint AS finished,
                  count(DISTINCT p1.match_id)::bigint AS pred_1x2,
                  count(DISTINCT p2.match_id)::bigint AS pred_ou,
                  count(DISTINCT p3.match_id)::bigint AS pred_btts
             FROM core.match m
             LEFT JOIN analytics.prediction p1 ON p1.match_id=m.id AND p1.market='1x2' AND p1.model_version=$3
             LEFT JOIN analytics.prediction p2 ON p2.match_id=m.id AND p2.market='ou' AND p2.model_version=$3
             LEFT JOIN analytics.prediction p3 ON p3.match_id=m.id AND p3.market='btts' AND p3.model_version=$3
            WHERE m.status='finished' AND (m.kickoff_at AT TIME ZONE 'UTC')::date BETWEEN $1 AND $2
            GROUP BY 1 ORDER BY 1"#,
    )
    .bind(q.from)
    .bind(q.to)
    .bind(&model_version)
    .fetch_all(&state.pool)
    .await
    .map_err(crate::routes::model_internal)?;
    Ok(Json(
        rows.into_iter()
            .map(|r| ModelCoverage {
                date: r.date,
                finished: r.finished,
                pred_1x2: r.pred_1x2,
                pred_ou: r.pred_ou,
                pred_btts: r.pred_btts,
            })
            .collect(),
    ))
}
