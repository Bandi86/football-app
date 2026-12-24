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
    /// Margin nélküli (de-vig) piaci valószínűség — ehhez mérünk edge-et.
    pub market_probability: f64,
    /// Nyers implied valószínűség (`1/odds`), csak összehasonlításhoz.
    pub raw_implied: f64,
    pub edge: f64,
    pub odds: f64,
    /// Forrás-link; üres, ha a meccshez nincs forrás-rekord.
    pub source_url: String,
}

#[derive(Debug, Serialize, Deserialize, ToSchema)]
pub struct ModelCoverage {
    pub date: NaiveDate,
    pub finished: i64,
    pub pred_1x2: i64,
    pub pred_ou: i64,
    pub pred_btts: i64,
    /// 2026-12-21 (E4): a mért új piacok is megjelennek. Új mezők, hogy a
    /// kliens eddigi válaszát ne törje; a régi mezők változatlanok.
    pub pred_dc: i64,
    pub pred_dnb: i64,
    pub pred_odd_even: i64,
    pub pred_home_clean_sheet: i64,
    pub pred_away_clean_sheet: i64,
    /// 2026-12-24: a darabszám-piacok (sárgalap 4.5, szöglet 9.5) is.
    pub pred_cards: i64,
    pub pred_corners: i64,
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
    // 2026-12-24: a legutóbb megjelent verzió (`min(as_of)`) a legfrissebb,
    // nem az, amelyiknek a legnagyobb `as_of`-ú sora van (egy régi verzió új
    // sorai nem nyomhatják el az újat). Ugyanez a szabály a mérésben és a
    // laborban.
    sqlx::query_scalar::<_, String>(
        "SELECT model_version FROM analytics.prediction
          GROUP BY model_version
          ORDER BY min(as_of) DESC, max(created_at) DESC, model_version DESC
          LIMIT 1",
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
    // 2026-12-24: sárgalap/szöglet (a mérés vonalai: 4.5, 9.5), a tény a
    // legfrissebb `fact.match_stats` sorból; hiányzó statisztika kimarad.
    if matches!(market, "cards" | "corners") {
        let (home_col, away_col, line) = if market == "cards" {
            ("home_yellow", "away_yellow", 4.5)
        } else {
            ("home_corners", "away_corners", 9.5)
        };
        let sql = format!(
            r#"
            WITH p AS (
              SELECT p.match_id,
                     max(p.probability) FILTER (WHERE p.outcome='over') po,
                     max(p.probability) FILTER (WHERE p.outcome='under') pu
              FROM analytics.prediction p JOIN core.match m ON m.id=p.match_id
              WHERE p.model_version=$1 AND p.market=$2 AND p.quality='ok'
                AND p.line={line}
                AND p.as_of <= m.kickoff_at
              GROUP BY p.match_id)
            SELECT count(*) FROM p
              JOIN LATERAL (
                SELECT s.{home_col}, s.{away_col}
                  FROM fact.match_stats s
                 WHERE s.match_id = p.match_id
                 ORDER BY s.captured_at DESC
                 LIMIT 1
              ) s ON true
            WHERE s.{home_col} IS NOT NULL AND s.{away_col} IS NOT NULL
              AND po IS NOT NULL AND pu IS NOT NULL AND (
              (po>=pu AND s.{home_col}+s.{away_col} > {line}) OR
              (pu>po AND s.{home_col}+s.{away_col} < {line}))"#
        );
        return sqlx::query_scalar(&sql)
            .bind(model_version)
            .bind(market)
            .fetch_one(pool)
            .await
            .map_err(crate::routes::model_internal);
    }
    // 2026-12-24: pontos eredmény — a legvalószínűbb kimenetel (az `other`
    // is lehet) találata; az `other` akkor nyer, ha a végeredmény nincs a
    // top 10 kimenetel között.
    if market == "exact_score" {
        let sql = r#"
            WITH best AS (
              SELECT p.match_id, p.outcome, p.probability,
                     row_number() OVER (PARTITION BY p.match_id
                                        ORDER BY p.probability DESC, p.outcome) AS rn
              FROM analytics.prediction p JOIN core.match m ON m.id=p.match_id
              WHERE p.model_version=$1 AND p.market='exact_score' AND p.quality='ok'
                AND p.as_of <= m.kickoff_at)
            SELECT count(*)
              FROM best b JOIN core.match_result r ON r.match_id=b.match_id
             WHERE b.rn=1 AND r.home_ft IS NOT NULL AND r.away_ft IS NOT NULL
               AND ((b.outcome = r.home_ft || '-' || r.away_ft)
                    OR (b.outcome='other' AND NOT EXISTS (
                        SELECT 1 FROM analytics.prediction p2
                          JOIN core.match m2 ON m2.id=p2.match_id
                         WHERE p2.match_id=b.match_id AND p2.model_version=$1
                           AND p2.market='exact_score' AND p2.quality='ok'
                           AND p2.as_of <= m2.kickoff_at
                           AND p2.outcome = r.home_ft || '-' || r.away_ft)))"#;
        return sqlx::query_scalar(sql)
            .bind(model_version)
            .fetch_one(pool)
            .await
            .map_err(crate::routes::model_internal);
    }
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
            // Csak a 2,5 vonal: a mérés is ezt a vonalat méri, különben a
            // vonalak legjobb esélye keveredne (2026-12-21).
            r#"
            WITH p AS (
              SELECT p.match_id,
                     max(p.probability) FILTER (WHERE p.outcome='over') po,
                     max(p.probability) FILTER (WHERE p.outcome='under') pu
              FROM analytics.prediction p JOIN core.match m ON m.id=p.match_id
              WHERE p.model_version=$1 AND p.market='ou' AND p.quality='ok'
                AND p.line=2.5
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
        // A kétesély kiválasztásai nem kizáróak: a találat a legvalószínűbb
        // kiválasztás nyerése (ugyanaz, mint `market::top1_hit`).
        "dc" => {
            r#"
            WITH p AS (
              SELECT p.match_id,
                     max(p.probability) FILTER (WHERE p.outcome='home_draw') p1,
                     max(p.probability) FILTER (WHERE p.outcome='home_away') p2,
                     max(p.probability) FILTER (WHERE p.outcome='draw_away') p3
              FROM analytics.prediction p JOIN core.match m ON m.id=p.match_id
              WHERE p.model_version=$1 AND p.market='dc' AND p.quality='ok'
                AND p.as_of <= m.kickoff_at GROUP BY p.match_id)
            SELECT count(*) FROM p JOIN core.match_result r ON r.match_id=p.match_id
            WHERE r.home_ft IS NOT NULL AND p1 IS NOT NULL AND p2 IS NOT NULL
              AND p3 IS NOT NULL AND (
              (p1>=p2 AND p1>=p3 AND r.home_ft>=r.away_ft) OR
              (p2>p1 AND p2>=p3 AND r.home_ft<>r.away_ft) OR
              (p3>p1 AND p3>p2 AND r.home_ft<=r.away_ft))"#
        }
        "dnb" => {
            r#"
            WITH p AS (
              SELECT p.match_id,
                     max(p.probability) FILTER (WHERE p.outcome='home') ph,
                     max(p.probability) FILTER (WHERE p.outcome='away') pa
              FROM analytics.prediction p JOIN core.match m ON m.id=p.match_id
              WHERE p.model_version=$1 AND p.market='dnb' AND p.quality='ok'
                AND p.as_of <= m.kickoff_at GROUP BY p.match_id)
            SELECT count(*) FROM p JOIN core.match_result r ON r.match_id=p.match_id
            WHERE r.home_ft IS NOT NULL AND ph IS NOT NULL AND pa IS NOT NULL AND (
              (ph>=pa AND r.home_ft>r.away_ft) OR
              (pa>ph AND r.home_ft<r.away_ft))"#
        }
        "home_clean_sheet" => {
            r#"
            WITH p AS (
              SELECT p.match_id,
                     max(p.probability) FILTER (WHERE p.outcome='yes') py,
                     max(p.probability) FILTER (WHERE p.outcome='no') pn
              FROM analytics.prediction p JOIN core.match m ON m.id=p.match_id
              WHERE p.model_version=$1 AND p.market='home_clean_sheet' AND p.quality='ok'
                AND p.as_of <= m.kickoff_at GROUP BY p.match_id)
            SELECT count(*) FROM p JOIN core.match_result r ON r.match_id=p.match_id
            WHERE r.home_ft IS NOT NULL AND py IS NOT NULL AND pn IS NOT NULL AND (
              (py>=pn AND r.away_ft=0) OR
              (pn>py AND r.away_ft>0))"#
        }
        "away_clean_sheet" => {
            r#"
            WITH p AS (
              SELECT p.match_id,
                     max(p.probability) FILTER (WHERE p.outcome='yes') py,
                     max(p.probability) FILTER (WHERE p.outcome='no') pn
              FROM analytics.prediction p JOIN core.match m ON m.id=p.match_id
              WHERE p.model_version=$1 AND p.market='away_clean_sheet' AND p.quality='ok'
                AND p.as_of <= m.kickoff_at GROUP BY p.match_id)
            SELECT count(*) FROM p JOIN core.match_result r ON r.match_id=p.match_id
            WHERE r.home_ft IS NOT NULL AND py IS NOT NULL AND pn IS NOT NULL AND (
              (py>=pn AND r.home_ft=0) OR
              (pn>py AND r.home_ft>0))"#
        }
        "odd_even" => {
            r#"
            WITH p AS (
              SELECT p.match_id,
                     max(p.probability) FILTER (WHERE p.outcome='odd') podd,
                     max(p.probability) FILTER (WHERE p.outcome='even') peven
              FROM analytics.prediction p JOIN core.match m ON m.id=p.match_id
              WHERE p.model_version=$1 AND p.market='odd_even' AND p.quality='ok'
                AND p.as_of <= m.kickoff_at GROUP BY p.match_id)
            SELECT count(*) FROM p JOIN core.match_result r ON r.match_id=p.match_id
            WHERE r.home_ft IS NOT NULL AND podd IS NOT NULL AND peven IS NOT NULL AND (
              (podd>=peven AND (r.home_ft+r.away_ft) % 2 <> 0) OR
              (peven>podd AND (r.home_ft+r.away_ft) % 2 = 0))"#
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
    params(("market" = Option<String>, Query, description = "1x2 | ou | btts | dc | dnb | odd_even | home_clean_sheet | away_clean_sheet | cards | corners (alap: 1x2)")),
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
        // 2026-12-21 (E4): a dc, dnb, odd_even és a clean sheet piacok.
        // A dc-nél egy meccsen két kiválasztás is igaz — ez itt helyes,
        // mert a kalibráció kiválasztásonként számol.
        "dc" => {
            "CASE WHEN p.outcome='home_draw' AND r.home_ft>=r.away_ft THEN 1 WHEN p.outcome='home_away' AND r.home_ft<>r.away_ft THEN 1 WHEN p.outcome='draw_away' AND r.home_ft<=r.away_ft THEN 1 ELSE 0 END"
        }
        "dnb" => {
            "CASE WHEN p.outcome='home' AND r.home_ft>r.away_ft THEN 1 WHEN p.outcome='away' AND r.home_ft<r.away_ft THEN 1 ELSE 0 END"
        }
        "home_clean_sheet" => {
            "CASE WHEN p.outcome='yes' AND r.away_ft=0 THEN 1 WHEN p.outcome='no' AND r.away_ft>0 THEN 1 ELSE 0 END"
        }
        "away_clean_sheet" => {
            "CASE WHEN p.outcome='yes' AND r.home_ft=0 THEN 1 WHEN p.outcome='no' AND r.home_ft>0 THEN 1 ELSE 0 END"
        }
        "odd_even" => {
            "CASE WHEN p.outcome='odd' AND (r.home_ft+r.away_ft)%2<>0 THEN 1 WHEN p.outcome='even' AND (r.home_ft+r.away_ft)%2=0 THEN 1 ELSE 0 END"
        }
        // 2026-12-24: sárgalap/szöglet — a tény a legfrissebb statisztika.
        "cards" => {
            "CASE WHEN p.outcome='over' AND (s.home_yellow+s.away_yellow) > p.line THEN 1 WHEN p.outcome='under' AND (s.home_yellow+s.away_yellow) < p.line THEN 1 ELSE 0 END"
        }
        "corners" => {
            "CASE WHEN p.outcome='over' AND (s.home_corners+s.away_corners) > p.line THEN 1 WHEN p.outcome='under' AND (s.home_corners+s.away_corners) < p.line THEN 1 ELSE 0 END"
        }
        _ => return Err(AppError::bad_request("Ismeretlen piac")),
    };
    // A darabszám-piacok ténye a legfrissebb statisztika-sorból; ha nincs
    // (vagy hiányos), a minta kimarad, nem nulla.
    let (stats_join, stats_filter) = match q.market.as_str() {
        "cards" | "corners" => (
            " LEFT JOIN LATERAL (SELECT home_yellow, away_yellow, home_corners, away_corners FROM fact.match_stats st WHERE st.match_id=p.match_id ORDER BY st.captured_at DESC LIMIT 1) s ON true",
            if q.market == "cards" {
                " AND s.home_yellow IS NOT NULL AND s.away_yellow IS NOT NULL"
            } else {
                " AND s.home_corners IS NOT NULL AND s.away_corners IS NOT NULL"
            },
        ),
        _ => ("", ""),
    };
    // DNB döntetlen = void (tét vissza), nem mindkét oldal vesztesége: a
    // döntetlen meccsek kimaradnak a kalibrációból (2026-12-23).
    let draw_filter = if q.market == "dnb" {
        " AND r.home_ft <> r.away_ft"
    } else {
        ""
    };
    let sql = format!(
        r#"SELECT width_bucket(p.probability, 0.0, 1.0, 10)::int AS bucket,
                  count(*)::bigint AS n,
                  avg(p.probability) AS predicted,
                  avg(({actual_expr})::int)::double precision AS actual
             FROM analytics.prediction p
             JOIN core.match m ON m.id=p.match_id
             JOIN core.match_result r ON r.match_id=p.match_id{stats_join}
            WHERE p.model_version=$1 AND p.market=$2 AND p.quality='ok'
              AND p.as_of <= m.kickoff_at
              AND r.home_ft IS NOT NULL AND r.away_ft IS NOT NULL{draw_filter}{stats_filter}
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
        fair_probability: Option<f64>,
        raw_implied: f64,
        odds: f64,
        source_code: Option<String>,
        source_key: Option<String>,
    }
    // A fair (de-vig) valószínűség a Kitti Bot szabályával azonos módon
    // készül: csak a piac kanonikus kimeneteit összegezzük, és ha a csoport
    // nem teljes (nincs meg minden kimenet), a fair érték NULL — ilyenkor a
    // nyers implied-re esünk vissza. A Tippmix `btts` piaca például
    // vegyes kimeneteket (01, 02, …) is tárol, ami torzítaná az összeget.
    // A lista csak a még el nem kezdődött meccseket adja vissza.
    let rows = sqlx::query_as::<_, Row>(
        r#"WITH cand AS (
               SELECT p.match_id, ht.name AS home, aw.name AS away,
                      p.market, p.outcome, p.probability,
                      q.price::double precision AS odds,
                      q.line, q.source_id, q.bookmaker, q.phase,
                      1.0/q.price::double precision AS raw_implied,
                      o.source_record_key AS source_key, s.code AS source_code,
                      (SELECT (1.0/q.price) / NULLIF(sum(1.0/qq.price), 0)
                         FROM fact.odds_quote qq
                        WHERE qq.match_id = q.match_id AND qq.market = q.market
                          AND qq.line = q.line AND qq.source_id = q.source_id
                          AND qq.bookmaker = q.bookmaker AND qq.phase = q.phase
                          AND qq.outcome = ANY (CASE q.market
                                WHEN '1x2' THEN ARRAY['home','draw','away']
                                WHEN 'dc' THEN ARRAY['home_draw','home_away','draw_away']
                                WHEN 'ou' THEN ARRAY['over','under']
                                WHEN 'dnb' THEN ARRAY['home','away']
                                WHEN 'odd_even' THEN ARRAY['odd','even']
                                WHEN 'home_clean_sheet' THEN ARRAY['yes','no']
                                WHEN 'away_clean_sheet' THEN ARRAY['yes','no']
                                ELSE ARRAY[p.outcome] END)
                        HAVING count(DISTINCT qq.outcome) >=
                               CASE WHEN q.market IN ('1x2','dc') THEN 3 ELSE 2 END
                      )::double precision AS fair_probability
                 FROM analytics.prediction p
                 JOIN core.match m ON m.id=p.match_id
                 JOIN core.team ht ON ht.id=m.home_team_id
                 JOIN core.team aw ON aw.id=m.away_team_id
                 JOIN fact.odds_quote q ON q.match_id=m.id AND q.market=p.market
                      AND q.outcome=p.outcome AND q.line=p.line
                 LEFT JOIN identity.source_entity_ref r ON r.entity_id=m.id
                      AND r.entity_kind='match'
                 LEFT JOIN stage.observation o ON o.source_record_key=r.source_entity_id
                      AND o.entity_kind='match' AND o.aspect='match_odds'
                      AND o.source_id=q.source_id
                 LEFT JOIN ops.source s ON s.id=o.source_id
                WHERE (m.kickoff_at AT TIME ZONE 'UTC')::date=$1
                  AND m.kickoff_at > now()
                  AND p.model_version=$2 AND p.quality='ok'
                  AND p.as_of <= m.kickoff_at
                  -- Ugyanaz a piac-készlet, mint a Kitti Bot jelöltjei.
                  AND p.market IN ('1x2','ou','dc','dnb','odd_even',
                                   'home_clean_sheet','away_clean_sheet')
                  AND q.price BETWEEN 1.30 AND 5.00
           )
           SELECT DISTINCT ON (match_id, market, outcome)
                  match_id::text, home, away, market, outcome,
                  probability AS model_probability,
                  fair_probability, raw_implied, odds, source_code, source_key
             FROM cand
            WHERE probability - coalesce(fair_probability, raw_implied) >= $3
            ORDER BY match_id, market, outcome, odds DESC"#,
    )
    .bind(q.date)
    .bind(&model_version)
    .bind(q.min_edge)
    .fetch_all(&state.pool)
    .await
    .map_err(crate::routes::model_internal)?;
    let mut out: Vec<ModelValueBet> = rows
        .into_iter()
        .map(|r| {
            let key = r.source_key.unwrap_or_default();
            let code = r.source_code.unwrap_or_default();
            let digits: String = key.chars().skip_while(|c| !c.is_ascii_digit()).collect();
            let url = match (code.as_str(), digits.is_empty()) {
                ("research" | "fotmob", false) => {
                    format!("https://www.fotmob.com/match/{digits}")
                }
                ("espn", false) => {
                    format!("https://www.espn.com/soccer/match/_/gameId/{digits}")
                }
                ("livescore", false) => {
                    format!("https://www.livescore.com/en/football/match/{digits}")
                }
                ("tipplap", false) => format!("https://www.tipplap.hu/meccsek/{key}"),
                _ => String::new(),
            };
            let fair = r.fair_probability.unwrap_or(r.raw_implied);
            ModelValueBet {
                edge: r.model_probability - fair,
                match_id: r.match_id,
                home: r.home,
                away: r.away,
                market: r.market,
                outcome: r.outcome,
                model_probability: r.model_probability,
                market_probability: fair,
                raw_implied: r.raw_implied,
                odds: r.odds,
                source_url: url,
            }
        })
        .collect();
    // A legnagyobb edge elöl.
    out.sort_by(|a, b| {
        b.edge
            .partial_cmp(&a.edge)
            .unwrap_or(std::cmp::Ordering::Equal)
    });
    Ok(Json(out))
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
        pred_dc: i64,
        pred_dnb: i64,
        pred_odd_even: i64,
        pred_home_clean_sheet: i64,
        pred_away_clean_sheet: i64,
        pred_cards: i64,
        pred_corners: i64,
    }
    let rows = sqlx::query_as::<_, Row>(
        // A `count(DISTINCT m.id)` kötelező: a predikció-JOIN nélküle
        // megsokszorozza a lezárt meccsek számát (2026-12-19: 514 helyett
        // 29 778-at adott). 2026-12-21 (E4): egy join az összes mért piacra,
        // a piacok a FILTER-ben számolódnak — így 8 join helyett egy van.
        r#"SELECT (m.kickoff_at AT TIME ZONE 'UTC')::date AS date,
                  count(DISTINCT m.id)::bigint AS finished,
                  count(DISTINCT p.match_id) FILTER (WHERE p.market='1x2')::bigint AS pred_1x2,
                  count(DISTINCT p.match_id) FILTER (WHERE p.market='ou')::bigint AS pred_ou,
                  count(DISTINCT p.match_id) FILTER (WHERE p.market='btts')::bigint AS pred_btts,
                  count(DISTINCT p.match_id) FILTER (WHERE p.market='dc')::bigint AS pred_dc,
                  count(DISTINCT p.match_id) FILTER (WHERE p.market='dnb')::bigint AS pred_dnb,
                  count(DISTINCT p.match_id) FILTER (WHERE p.market='odd_even')::bigint AS pred_odd_even,
                  count(DISTINCT p.match_id) FILTER (WHERE p.market='home_clean_sheet')::bigint AS pred_home_clean_sheet,
                  count(DISTINCT p.match_id) FILTER (WHERE p.market='away_clean_sheet')::bigint AS pred_away_clean_sheet,
                  count(DISTINCT p.match_id) FILTER (WHERE p.market='cards')::bigint AS pred_cards,
                  count(DISTINCT p.match_id) FILTER (WHERE p.market='corners')::bigint AS pred_corners
             FROM core.match m
             LEFT JOIN analytics.prediction p
               ON p.match_id=m.id AND p.model_version=$3
              AND p.market IN ('1x2','ou','btts','dc','dnb','odd_even',
                               'home_clean_sheet','away_clean_sheet','cards','corners')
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
                pred_dc: r.pred_dc,
                pred_dnb: r.pred_dnb,
                pred_odd_even: r.pred_odd_even,
                pred_home_clean_sheet: r.pred_home_clean_sheet,
                pred_away_clean_sheet: r.pred_away_clean_sheet,
                pred_cards: r.pred_cards,
                pred_corners: r.pred_corners,
            })
            .collect(),
    ))
}
