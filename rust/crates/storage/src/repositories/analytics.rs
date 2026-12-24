//! Predikciós analytics (S196): as-of piaci minták és mérési snapshotok.
//!
//! A nyers odds és eredmények olvasása a kanonikus táblákból történik; a
//! `football-prediction` tiszta modulja végzi a Shin-devigelést és a metrikákat.
//! A mérési sor csak `--apply` esetén íródik (auditált, idempotens upsert).

use anyhow::{Context, Result};
use chrono::{DateTime, NaiveDate, Utc};
use serde::{Deserialize, Serialize};
use sqlx::{FromRow, PgPool};
use utoipa::ToSchema;
use uuid::Uuid;

/// Piaci minta mindhárom piacra az idobelyeges `stage.observation`
/// (`aspect='match_odds'`) sorozatbol (2026-12-15).
///
/// A `fact.odds_snapshot` EGY sor (match, source), ezert a `captured_at` a
/// legutolso frissites ideje: a zaro quote-ok tobbsege kickoff UTAN irhato,
/// es a `captured_at < kickoff_at` szures az osszes meccsnek csak ~9.4%-at
/// fedi (9791-bol 922, a nagy ligakra tolva). A `stage.observation` viszont
/// idobelyeges sorozatot tart meccsenkent, payloadja
/// `{"quotes":[{market,outcome,line,phase,price,bookmaker}]}`, benne
/// 1x2 + ou 2.5 + btts. A legkesobbi KICKOFF ELOTTI sort vesszuk.
///
/// `market`: a `football_prediction::market::MEASURED_MARKETS` barmely eleme.
/// A devigelt valoszinusegeket a hivo szamitja (`market::fair_probabilities`).
/// A `dc` a Tippmix `double_chance` aliasat is olvassa (2026-12-21, E3):
/// `1x`/`12`/`2x` -> `home_draw`/`home_away`/`draw_away`, determinisztikusan.
#[derive(Debug, Clone, FromRow)]
pub struct ObservationMarketSample {
    pub match_id: Uuid,
    pub competition_id: Uuid,
    pub kickoff_at: DateTime<Utc>,
    pub home_ft: i16,
    pub away_ft: i16,
    pub odds_a: f64,
    pub odds_b: f64,
    /// 1x2-nel a harmadik szorzo (draw); ou/btts-nel ugyanaz mint `odds_b`
    /// (a hivo a market alapjan ertelmezi).
    pub odds_c: Option<f64>,
    pub observed_at: DateTime<Utc>,
}

/// A forrás piac-nevei és kimenetelei egy mért piachoz.
struct ObservationSpec {
    /// A piac forrás-nevei, a kanonikus névvel az élen. A `dc` alias­a a
    /// Tippmix `double_chance` (a régi sorok megőrzik ezt a nevet).
    names: &'static [&'static str],
    odds: [&'static str; 3],
    /// Van-e harmadik szorzó (1x2, dc).
    third: bool,
    line: f64,
}

fn observation_spec(market: &str) -> Option<ObservationSpec> {
    Some(match market {
        "1x2" => ObservationSpec {
            names: &["1x2"],
            odds: ["home", "draw", "away"],
            third: true,
            line: 0.0,
        },
        "ou" => ObservationSpec {
            names: &["ou"],
            odds: ["over", "under", "under"],
            third: false,
            line: 2.5,
        },
        "btts" => ObservationSpec {
            names: &["btts"],
            odds: ["yes", "no", "no"],
            third: false,
            line: 0.0,
        },
        "dc" => ObservationSpec {
            names: &["dc", "double_chance"],
            odds: ["home_draw", "home_away", "draw_away"],
            third: true,
            line: 0.0,
        },
        "dnb" => ObservationSpec {
            names: &["dnb"],
            odds: ["home", "away", "away"],
            third: false,
            line: 0.0,
        },
        "home_clean_sheet" => ObservationSpec {
            names: &["home_clean_sheet"],
            odds: ["yes", "no", "no"],
            third: false,
            line: 0.0,
        },
        "away_clean_sheet" => ObservationSpec {
            names: &["away_clean_sheet"],
            odds: ["yes", "no", "no"],
            third: false,
            line: 0.0,
        },
        "odd_even" => ObservationSpec {
            names: &["odd_even"],
            odds: ["odd", "even", "even"],
            third: false,
            line: 0.0,
        },
        _ => return None,
    })
}

pub async fn observation_market_samples(
    pool: &PgPool,
    from: NaiveDate,
    to: NaiveDate,
    market: &str,
) -> Result<Vec<ObservationMarketSample>> {
    let Some(spec) = observation_spec(market) else {
        return Ok(Vec::new());
    };
    let names: Vec<String> = spec.names.iter().map(|n| (*n).to_string()).collect();
    let sql = r#"WITH candidates AS (
         -- A kért piacot tartalmazó megfigyelések; a `market_name` a lista
         -- első olyan neve, amelyik szerepel a payloadban (a kanonikus `dc`
         -- előbb, mint a Tippmix `double_chance` alias).
         SELECT r.entity_id AS match_id, o.observed_at, o.normalized_payload,
                (SELECT q->>'market'
                   FROM jsonb_array_elements(o.normalized_payload->'quotes') q
                  WHERE q->>'market' = ANY($3)
                  GROUP BY 1
                  ORDER BY min(array_position($3::text[], q->>'market')), 1
                  LIMIT 1) AS market_name
           FROM stage.observation o
           JOIN identity.source_entity_ref r
             ON r.source_entity_id = o.source_record_key AND r.entity_kind = 'match'
           JOIN core.match m ON m.id = r.entity_id
          WHERE o.aspect = 'match_odds'
            AND (m.kickoff_at AT TIME ZONE 'UTC')::date BETWEEN $1 AND $2
            AND o.observed_at < m.kickoff_at
       ), mk AS (
         -- 2026-12-23: meccsenként a legkésőbbi olyan megfigyelés, amelyik
         -- TARTALMAZZA a kért piacot. Korábban a legfrissebb megfigyelés
         -- nyert: ha egy későbbi más forrás (pl. research 1x2) nem
         -- tartalmazta a dnb/clean sheet árat, a korábbi tipplap ár elveszett
         -- (az ablakban dnb 218 → 78, clean sheet 225 → 78 meccs).
         SELECT DISTINCT ON (c.match_id, c.market_name)
                c.match_id, c.observed_at, c.normalized_payload, c.market_name
           FROM candidates c
          WHERE c.market_name IS NOT NULL
          ORDER BY c.match_id, c.market_name, c.observed_at DESC
       ), bm AS (
         SELECT k.match_id, k.observed_at, k.normalized_payload, k.market_name,
                (SELECT q->>'bookmaker'
                   FROM jsonb_array_elements(k.normalized_payload->'quotes') q
                  WHERE q->>'market' = k.market_name
                  GROUP BY 1 ORDER BY count(*) DESC, 1 LIMIT 1) AS bookmaker
           FROM mk k
          WHERE k.market_name IS NOT NULL
       ), picked AS (
         -- A Tippmix kétesély kimenetelei (1x/12/2x) a kanonikus dc nevet
         -- kapják (2026-12-21): piac-alias, nem entitás-összevonás.
         SELECT b.match_id, b.observed_at,
                CASE b.market_name
                  WHEN 'double_chance' THEN CASE q->>'outcome'
                      WHEN '1x' THEN 'home_draw'
                      WHEN '12' THEN 'home_away'
                      WHEN '2x' THEN 'draw_away'
                      WHEN 'x2' THEN 'draw_away'
                      ELSE q->>'outcome' END
                  ELSE q->>'outcome' END AS outcome,
                (q->>'price')::float8 AS price
           FROM bm b
           CROSS JOIN LATERAL jsonb_array_elements(b.normalized_payload->'quotes') q
          WHERE q->>'market' = b.market_name AND q->>'bookmaker' = b.bookmaker
            AND (q->>'line')::float8 = $4::float8
       )
       SELECT m.id AS match_id, m.competition_id, m.kickoff_at, r.home_ft, r.away_ft,
              MAX(p.price) FILTER (WHERE p.outcome = $5) AS odds_a,
              MAX(p.price) FILTER (WHERE p.outcome = $6) AS odds_b,
              MAX(p.price) FILTER (WHERE p.outcome = $7) AS odds_c,
              p.observed_at
         FROM picked p
         JOIN core.match m ON m.id = p.match_id
         JOIN core.match_result r ON r.match_id = m.id
        WHERE r.home_ft IS NOT NULL
        GROUP BY m.id, m.competition_id, m.kickoff_at, r.home_ft, r.away_ft, p.observed_at
       HAVING MAX(p.price) FILTER (WHERE p.outcome = $5) IS NOT NULL
          AND MAX(p.price) FILTER (WHERE p.outcome = $6) IS NOT NULL
          AND ($7::text IS NULL OR MAX(p.price) FILTER (WHERE p.outcome = $7) IS NOT NULL)
       "#;
    sqlx::query_as::<_, ObservationMarketSample>(sql)
        .bind(from)
        .bind(to)
        .bind(&names)
        .bind(spec.line)
        .bind(spec.odds[0])
        .bind(spec.odds[1])
        .bind(spec.third.then_some(spec.odds[2]))
        .fetch_all(pool)
        .await
        .context("idobelyeges piaci mintak (match_odds) lekerese")
}

/// Egy közelgő meccs kickoff előtti piaci árai (a modell-piac keveréshez).
#[derive(Debug, Clone, FromRow)]
pub struct PrematchMarketSampleRow {
    pub match_id: Uuid,
    pub observed_at: DateTime<Utc>,
    pub odds_a: f64,
    pub odds_b: f64,
    pub odds_c: Option<f64>,
}

/// A `[cutoff, until]` ablakban kezdődő meccsek legkésőbbi kickoff előtti
/// `match_odds` megfigyelése a kért piacra, ugyanazzal a piac-alias
/// kezeléssel (dc ↔ double_chance, 1x/12/2x), mint a lezárt mintáknál.
pub async fn prematch_market_samples(
    pool: &PgPool,
    cutoff: DateTime<Utc>,
    until: DateTime<Utc>,
    market: &str,
) -> Result<Vec<PrematchMarketSampleRow>> {
    let Some(spec) = observation_spec(market) else {
        return Ok(Vec::new());
    };
    let names: Vec<String> = spec.names.iter().map(|n| (*n).to_string()).collect();
    let sql = r#"WITH candidates AS (
         SELECT r.entity_id AS match_id, o.observed_at, o.normalized_payload,
                (SELECT q->>'market'
                   FROM jsonb_array_elements(o.normalized_payload->'quotes') q
                  WHERE q->>'market' = ANY($3)
                  GROUP BY 1
                  ORDER BY min(array_position($3::text[], q->>'market')), 1
                  LIMIT 1) AS market_name
           FROM stage.observation o
           JOIN identity.source_entity_ref r
             ON r.source_entity_id = o.source_record_key AND r.entity_kind = 'match'
           JOIN core.match m ON m.id = r.entity_id
          WHERE o.aspect = 'match_odds'
            AND m.kickoff_at > $1 AND m.kickoff_at <= $2
            AND o.observed_at < m.kickoff_at
       ), mk AS (
         SELECT DISTINCT ON (c.match_id, c.market_name)
                c.match_id, c.observed_at, c.normalized_payload, c.market_name
           FROM candidates c
          WHERE c.market_name IS NOT NULL
          ORDER BY c.match_id, c.market_name, c.observed_at DESC
       ), bm AS (
         SELECT k.match_id, k.observed_at, k.normalized_payload, k.market_name,
                (SELECT q->>'bookmaker'
                   FROM jsonb_array_elements(k.normalized_payload->'quotes') q
                  WHERE q->>'market' = k.market_name
                  GROUP BY 1 ORDER BY count(*) DESC, 1 LIMIT 1) AS bookmaker
           FROM mk k
       ), picked AS (
         SELECT b.match_id, b.observed_at,
                CASE b.market_name
                  WHEN 'double_chance' THEN CASE q->>'outcome'
                      WHEN '1x' THEN 'home_draw'
                      WHEN '12' THEN 'home_away'
                      WHEN '2x' THEN 'draw_away'
                      WHEN 'x2' THEN 'draw_away'
                      ELSE q->>'outcome' END
                  ELSE q->>'outcome' END AS outcome,
                (q->>'price')::float8 AS price
           FROM bm b
           CROSS JOIN LATERAL jsonb_array_elements(b.normalized_payload->'quotes') q
          WHERE q->>'market' = b.market_name AND q->>'bookmaker' = b.bookmaker
            AND (q->>'line')::float8 = $4::float8
       )
       SELECT p.match_id, p.observed_at,
              MAX(p.price) FILTER (WHERE p.outcome = $5) AS odds_a,
              MAX(p.price) FILTER (WHERE p.outcome = $6) AS odds_b,
              MAX(p.price) FILTER (WHERE p.outcome = $7) AS odds_c
         FROM picked p
        GROUP BY p.match_id, p.observed_at
       HAVING MAX(p.price) FILTER (WHERE p.outcome = $5) IS NOT NULL
          AND MAX(p.price) FILTER (WHERE p.outcome = $6) IS NOT NULL
          AND ($7::text IS NULL OR MAX(p.price) FILTER (WHERE p.outcome = $7) IS NOT NULL)"#;
    sqlx::query_as::<_, PrematchMarketSampleRow>(sql)
        .bind(cutoff)
        .bind(until)
        .bind(&names)
        .bind(spec.line)
        .bind(spec.odds[0])
        .bind(spec.odds[1])
        .bind(spec.third.then_some(spec.odds[2]))
        .fetch_all(pool)
        .await
        .context("kickoff előtti piaci árak lekérése (közelgő meccsek)")
}

/// Egy lezárt meccs as-of 1X2 piaca + tényleges eredménye. A három szorzót
/// a kickoff ELŐTT rögzített snapshotokból választjuk (legfrissebb).
#[derive(Debug, Clone, FromRow)]
pub struct MarketOddsSample {
    pub match_id: Uuid,
    pub competition_id: Uuid,
    pub kickoff_at: DateTime<Utc>,
    pub home_ft: i16,
    pub away_ft: i16,
    pub home_odds: f64,
    pub draw_odds: f64,
    pub away_odds: f64,
    pub captured_at: DateTime<Utc>,
}

pub async fn market_odds_samples(
    pool: &PgPool,
    from: NaiveDate,
    to: NaiveDate,
) -> Result<Vec<MarketOddsSample>> {
    sqlx::query_as::<_, MarketOddsSample>(
        "SELECT m.id AS match_id, m.competition_id, m.kickoff_at,
                r.home_ft, r.away_ft,
                h.price::float8 AS home_odds,
                d.price::float8 AS draw_odds,
                a.price::float8 AS away_odds,
                GREATEST(h.captured_at, d.captured_at, a.captured_at) AS captured_at
           FROM core.match m
           JOIN core.match_result r ON r.match_id = m.id
           JOIN LATERAL (
             SELECT q.price, o.captured_at
               FROM fact.odds_quote q
               JOIN fact.odds_snapshot o
                 ON o.match_id = q.match_id AND o.source_id = q.source_id
              WHERE q.match_id = m.id AND q.market = '1x2' AND q.outcome = 'home'
                AND o.captured_at < m.kickoff_at
              ORDER BY o.captured_at DESC LIMIT 1
           ) h ON true
           JOIN LATERAL (
             SELECT q.price, o.captured_at
               FROM fact.odds_quote q
               JOIN fact.odds_snapshot o
                 ON o.match_id = q.match_id AND o.source_id = q.source_id
              WHERE q.match_id = m.id AND q.market = '1x2' AND q.outcome = 'draw'
                AND o.captured_at < m.kickoff_at
              ORDER BY o.captured_at DESC LIMIT 1
           ) d ON true
           JOIN LATERAL (
             SELECT q.price, o.captured_at
               FROM fact.odds_quote q
               JOIN fact.odds_snapshot o
                 ON o.match_id = q.match_id AND o.source_id = q.source_id
              WHERE q.match_id = m.id AND q.market = '1x2' AND q.outcome = 'away'
                AND o.captured_at < m.kickoff_at
              ORDER BY o.captured_at DESC LIMIT 1
           ) a ON true
          WHERE m.status = 'finished'
            AND (m.kickoff_at AT TIME ZONE 'UTC')::date BETWEEN $1 AND $2
          ORDER BY m.kickoff_at",
    )
    .bind(from)
    .bind(to)
    .fetch_all(pool)
    .await
    .context("as-of piaci minták lekérése")
}

/// Egy predikcióhoz használt, már lezárt meccs (as-of: kickoff < cutoff).
/// Az `home_xg`/`away_xg` a `fact.match_team_stats` `expected_goals` sorából
/// jön (meccsenként a legfrissebb rögzítés); hiányzó adat `None`, nem nulla.
#[derive(Debug, Clone, FromRow)]
pub struct ScoredMatchRow {
    pub kickoff_at: DateTime<Utc>,
    pub home: Uuid,
    pub away: Uuid,
    pub home_goals: f64,
    pub away_goals: f64,
    pub home_xg: Option<f64>,
    pub away_xg: Option<f64>,
}

pub async fn scored_matches_before(
    pool: &PgPool,
    cutoff: DateTime<Utc>,
    days_back: i64,
) -> Result<Vec<ScoredMatchRow>> {
    sqlx::query_as::<_, ScoredMatchRow>(
        "SELECT m.kickoff_at, m.home_team_id AS home, m.away_team_id AS away,
                r.home_ft::float8 AS home_goals, r.away_ft::float8 AS away_goals,
                hx.value::float8 AS home_xg, ax.value::float8 AS away_xg
           FROM core.match m
           JOIN core.match_result r ON r.match_id = m.id
           LEFT JOIN LATERAL (
               SELECT st.value FROM fact.match_team_stats st
                WHERE st.match_id = m.id AND st.side = 'home' AND st.period = 'all'
                  AND st.stat_key = 'expected_goals'
                ORDER BY st.captured_at DESC LIMIT 1
           ) hx ON true
           LEFT JOIN LATERAL (
               SELECT st.value FROM fact.match_team_stats st
                WHERE st.match_id = m.id AND st.side = 'away' AND st.period = 'all'
                  AND st.stat_key = 'expected_goals'
                ORDER BY st.captured_at DESC LIMIT 1
           ) ax ON true
          WHERE m.status = 'finished'
            AND m.kickoff_at < $1
            AND m.kickoff_at >= $1 - ($2::int) * interval '1 day'
          ORDER BY m.kickoff_at",
    )
    .bind(cutoff)
    .bind(days_back)
    .fetch_all(pool)
    .await
    .context("as-of eredmények lekérése")
}

#[derive(Debug, Clone, FromRow)]
pub struct UpcomingMatchRow {
    pub id: Uuid,
    pub home: Uuid,
    pub away: Uuid,
    pub kickoff_at: DateTime<Utc>,
}

pub async fn upcoming_matches(
    pool: &PgPool,
    date: NaiveDate,
    after: DateTime<Utc>,
) -> Result<Vec<UpcomingMatchRow>> {
    sqlx::query_as::<_, UpcomingMatchRow>(
        "SELECT id, home_team_id AS home, away_team_id AS away, kickoff_at
           FROM core.match
          WHERE (kickoff_at AT TIME ZONE 'UTC')::date = $1 AND kickoff_at > $2
          ORDER BY kickoff_at",
    )
    .bind(date)
    .bind(after)
    .fetch_all(pool)
    .await
    .context("jövőbeli meccsek lekérése")
}

/// Közelgő meccs a napi előrejelzéshez: a cutoff utáni ablakban kezdődik, és
/// még nem terminális állapotú.
#[derive(Debug, Clone, FromRow)]
pub struct ForecastMatchRow {
    pub id: Uuid,
    pub home: Uuid,
    pub away: Uuid,
    pub kickoff_at: DateTime<Utc>,
}

pub async fn forecast_matches(
    pool: &PgPool,
    cutoff: DateTime<Utc>,
    window_hours: i64,
) -> Result<Vec<ForecastMatchRow>> {
    sqlx::query_as::<_, ForecastMatchRow>(
        "SELECT id, home_team_id AS home, away_team_id AS away, kickoff_at
           FROM core.match
          WHERE kickoff_at > $1
            AND kickoff_at <= $1 + ($2::int) * interval '1 hour'
            AND status NOT IN ('finished','postponed','cancelled','canceled','awarded')
          ORDER BY kickoff_at, id",
    )
    .bind(cutoff)
    .bind(window_hours)
    .fetch_all(pool)
    .await
    .context("közelgő meccsek lekérése az előrejelzéshez")
}

/// A darabszám-modell forrása: sárgalap vagy szöglet.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CountStat {
    Cards,
    Corners,
}

impl CountStat {
    fn columns(self) -> (&'static str, &'static str) {
        match self {
            CountStat::Cards => ("home_yellow", "away_yellow"),
            CountStat::Corners => ("home_corners", "away_corners"),
        }
    }
}

/// Egy lezárt meccs darabszám-statisztikája az as-of illesztéshez.
#[derive(Debug, Clone, FromRow)]
pub struct CountMatchRow {
    pub kickoff_at: DateTime<Utc>,
    pub home: Uuid,
    pub away: Uuid,
    pub home_count: f64,
    pub away_count: f64,
}

/// Lezárt meccsek as-of darabszámai (csak kickoff < cutoff). A `fact.match_stats`
/// sorából meccsenként a legfrissebb rögzítés számít; a hiányzó érték kimarad,
/// nem nulla.
pub async fn count_matches_before(
    pool: &PgPool,
    cutoff: DateTime<Utc>,
    days_back: i64,
    stat: CountStat,
) -> Result<Vec<CountMatchRow>> {
    let (home_col, away_col) = stat.columns();
    let sql = format!(
        "SELECT DISTINCT ON (m.id)
                m.kickoff_at, m.home_team_id AS home, m.away_team_id AS away,
                s.{home_col}::float8 AS home_count, s.{away_col}::float8 AS away_count
           FROM core.match m
           JOIN core.match_result r ON r.match_id = m.id
           JOIN fact.match_stats s ON s.match_id = m.id
          WHERE m.status = 'finished'
            AND m.kickoff_at < $1
            AND m.kickoff_at >= $1 - ($2::int) * interval '1 day'
            AND s.{home_col} IS NOT NULL AND s.{away_col} IS NOT NULL
          ORDER BY m.id, s.captured_at DESC"
    );
    let mut rows: Vec<CountMatchRow> = sqlx::query_as(&sql)
        .bind(cutoff)
        .bind(days_back)
        .fetch_all(pool)
        .await
        .context("as-of darabszám-statisztikák lekérése")?;
    rows.sort_by_key(|row| row.kickoff_at);
    Ok(rows)
}

#[derive(Debug, Clone)]
pub struct NewPrediction {
    pub match_id: Uuid,
    pub model_version: String,
    /// (piac, kimenetel, vonal, valószínűség, fair odds, edge)
    pub outcomes: Vec<(&'static str, String, f64, f64, f64, f64)>,
    pub quality: &'static str,
    pub inputs_hash: String,
    pub as_of: DateTime<Utc>,
}

pub async fn upsert_prediction(pool: &PgPool, row: &NewPrediction) -> Result<usize> {
    let mut written = 0usize;
    for (market, outcome, line, probability, fair_odds, edge) in &row.outcomes {
        let res = sqlx::query(
            "INSERT INTO analytics.prediction
             (id, match_id, model_version, market, outcome, line, probability,
              fair_odds, edge, quality, inputs_hash, as_of)
             VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)
             ON CONFLICT (match_id, model_version, market, outcome, line)
             DO UPDATE SET probability=EXCLUDED.probability,
               fair_odds=EXCLUDED.fair_odds, edge=EXCLUDED.edge,
               quality=EXCLUDED.quality, inputs_hash=EXCLUDED.inputs_hash,
               as_of=EXCLUDED.as_of, created_at=now()",
        )
        .bind(Uuid::now_v7())
        .bind(row.match_id)
        .bind(row.model_version.clone())
        .bind(*market)
        .bind(outcome.as_str())
        .bind(*line)
        .bind(*probability)
        .bind(*fair_odds)
        .bind(*edge)
        .bind(row.quality)
        .bind(row.inputs_hash.clone())
        .bind(row.as_of)
        .execute(pool)
        .await
        .context("predikció írása")?;
        written += res.rows_affected() as usize;
    }
    Ok(written)
}

/// Egy meccs legfrissebb modellverziójának predikciói (csak olvasás).
#[derive(Debug, Clone, Serialize, Deserialize, ToSchema, FromRow)]
pub struct PredictionRow {
    pub model_version: String,
    pub market: String,
    pub outcome: String,
    pub line: f64,
    pub probability: f64,
    pub fair_odds: Option<f64>,
    pub edge: Option<f64>,
    pub quality: String,
    pub inputs_hash: String,
    pub as_of: DateTime<Utc>,
}

pub async fn latest_prediction(pool: &PgPool, match_id: Uuid) -> Result<Vec<PredictionRow>> {
    let rows = sqlx::query_as::<_, PredictionRow>(
        "SELECT model_version, market, outcome, line::float8 AS line, probability,
                fair_odds::float8 AS fair_odds, edge::float8 AS edge,
                quality, inputs_hash, as_of
           FROM analytics.prediction
          WHERE match_id = $1
          ORDER BY as_of DESC, model_version DESC, outcome",
    )
    .bind(match_id)
    .fetch_all(pool)
    .await
    .context("predikció lekérése")?;
    let Some(latest) = rows.first().map(|row| row.as_of) else {
        return Ok(Vec::new());
    };
    Ok(rows.into_iter().filter(|row| row.as_of == latest).collect())
}

/// Egy rögzített predikció és a tényleges eredmény a méréshez.
#[derive(Debug, Clone, FromRow)]
pub struct PredictionSampleRow {
    pub match_id: Uuid,
    pub competition_id: Uuid,
    pub home_prob: f64,
    pub draw_prob: f64,
    pub away_prob: f64,
    pub home_ft: i16,
    pub away_ft: i16,
}

pub async fn predicted_outcomes(
    pool: &PgPool,
    model_version: &str,
    from: NaiveDate,
    to: NaiveDate,
) -> Result<Vec<PredictionSampleRow>> {
    sqlx::query_as::<_, PredictionSampleRow>(
        "SELECT p.match_id, m.competition_id,
                max(p.probability) FILTER (WHERE p.outcome = 'home')::float8 AS home_prob,
                max(p.probability) FILTER (WHERE p.outcome = 'draw')::float8 AS draw_prob,
                max(p.probability) FILTER (WHERE p.outcome = 'away')::float8 AS away_prob,
                r.home_ft, r.away_ft
           FROM analytics.prediction p
           JOIN core.match m ON m.id = p.match_id
           JOIN core.match_result r ON r.match_id = m.id
          WHERE p.model_version = $1
            AND (m.kickoff_at AT TIME ZONE 'UTC')::date BETWEEN $2 AND $3
          GROUP BY p.match_id, m.competition_id, r.home_ft, r.away_ft
          HAVING count(*) FILTER (WHERE p.outcome IN ('home','draw','away')) = 3
          ORDER BY p.match_id",
    )
    .bind(model_version)
    .bind(from)
    .bind(to)
    .fetch_all(pool)
    .await
    .context("predikciók és eredmények lekérése")
}

/// Egy rögzített predikciós sor az eredménnyel — piaconkénti méréshez.
#[derive(Debug, Clone, FromRow)]
pub struct PredictionMarketSampleRow {
    pub match_id: Uuid,
    pub competition_id: Uuid,
    pub market: String,
    pub outcome: String,
    /// A predikció vonala (ou-nál a gólszám, sárgalapnál/szögletnél a
    /// darabszám-vonal, más piacon 0).
    pub line: f64,
    pub probability: f64,
    pub home_ft: i16,
    pub away_ft: i16,
    /// A méréshez szükséges darabszámok (a `fact.match_stats` legfrissebb
    /// sora); hiányzó érték `None`, nem nulla.
    pub home_yellow: Option<i32>,
    pub away_yellow: Option<i32>,
    pub home_corners: Option<i32>,
    pub away_corners: Option<i32>,
}

/// Piaconkénti predikciós minta a méréshez.
///
/// 2026-12-21 (E2): a piac-lista már nem fix három piac, hanem paraméter
/// (`markets`), hogy a dc, dnb, odd_even és a clean sheet piacok is mérhetők
/// legyenek. Az `exact_score` továbbra is kimarad.
///
/// A `ou` mérésének vonala a 2,5 (a mérési szerződés). Vonalszűrő nélkül a
/// `DISTINCT ON` az over és under sort más vonalról is veheti: 2026-12-18 –
/// 12-21 között 666 meccsből 612-nél a két valószínűség összege nem 1 volt,
/// ezért a Brier kiszűrte őket (530 kimaradt minta).
///
/// 2026-12-21 (E2 utáni ellenőrzés): a `DISTINCT ON` az `as_of`-ot is
/// keverhette. Az `analytics.prediction` sorai külön futásokból származhatnak
/// (a fejlesztői táblában 5 833 (meccs, piac, vonal) csoportnak több `as_of`-ja
/// van), ezért a minta most **egyetlen `as_of`-pillanatból** jön: a piac
/// (meccs, piac, vonal) csoportjában a legtöbb kimenetelt adó, majd a
/// legfrissebb kickoff előtti `as_of`. Ha a kiválasztott pillanat nem teljes,
/// a mérés kiszűri a meccset — nem kever két futást.
pub async fn prediction_market_samples(
    pool: &PgPool,
    model_version: &str,
    from: NaiveDate,
    to: NaiveDate,
    markets: &[&str],
) -> Result<Vec<PredictionMarketSampleRow>> {
    let markets: Vec<String> = markets.iter().map(|m| (*m).to_string()).collect();
    sqlx::query_as::<_, PredictionMarketSampleRow>(
        "WITH pre AS (
             SELECT p.match_id, p.market, p.outcome, p.line::float8 AS line,
                    p.probability, p.as_of,
                    m.competition_id, r.home_ft, r.away_ft
               FROM analytics.prediction p
               JOIN core.match m ON m.id = p.match_id
               JOIN core.match_result r ON r.match_id = m.id
              WHERE p.model_version = $1
                AND (m.kickoff_at AT TIME ZONE 'UTC')::date BETWEEN $2 AND $3
                AND p.market = ANY($4)
                AND (p.market NOT IN ('ou','cards','corners')
                     OR (p.market = 'ou' AND p.line = 2.5)
                     OR (p.market = 'cards' AND p.line = 4.5)
                     OR (p.market = 'corners' AND p.line = 9.5))
                AND p.as_of <= m.kickoff_at
         ), snapshot AS (
             SELECT match_id, market, line, as_of,
                    count(DISTINCT outcome) AS outcomes
               FROM pre
              GROUP BY match_id, market, line, as_of
         ), picked AS (
             SELECT DISTINCT ON (match_id, market, line)
                    match_id, market, line, as_of
               FROM snapshot
              ORDER BY match_id, market, line, outcomes DESC, as_of DESC
         )
         SELECT DISTINCT ON (p.match_id, p.market, p.outcome)
                p.match_id, p.competition_id, p.market, p.outcome,
                p.line, p.probability, p.home_ft, p.away_ft,
                s.home_yellow, s.away_yellow, s.home_corners, s.away_corners
           FROM pre p
           JOIN picked k
             ON k.match_id = p.match_id AND k.market = p.market
            AND k.line = p.line AND k.as_of = p.as_of
           LEFT JOIN LATERAL (
               SELECT st.home_yellow, st.away_yellow, st.home_corners, st.away_corners
                 FROM fact.match_stats st
                WHERE st.match_id = p.match_id
                ORDER BY st.captured_at DESC
                LIMIT 1
           ) s ON true
          ORDER BY p.match_id, p.market, p.outcome, p.as_of DESC",
    )
    .bind(model_version)
    .bind(from)
    .bind(to)
    .bind(markets)
    .fetch_all(pool)
    .await
    .context("piaconkénti predikciós minták lekérése")
}

#[derive(Debug, Clone)]
pub struct NewMeasurement {
    pub model_version: String,
    pub date_from: NaiveDate,
    pub date_to: NaiveDate,
    pub market: String,
    pub sample_size: i32,
    pub brier: f64,
    pub brier_baseline: f64,
    /// A piac Brier-e; `None`, ha arra a piacra nincs piaci minta (OU/BTTS
    /// záró odds hiányában). Ilyenkor NULL az adatbázisban, NEM a modell
    /// saját Brier-e — a modell önmagával összehasonlítva hamis verdiktet ad.
    pub brier_market: Option<f64>,
    pub difference: f64,
    pub ci_low: f64,
    pub ci_high: f64,
    pub log_loss: f64,
    pub wilson_low: f64,
    pub wilson_high: f64,
    pub inputs_hash: String,
}

pub async fn upsert_measurement(pool: &PgPool, row: &NewMeasurement) -> Result<Uuid> {
    sqlx::query_scalar::<_, Uuid>(
        "INSERT INTO analytics.measurement
         (id, model_version, date_from, date_to, market, sample_size,
          brier, brier_baseline, brier_market, difference, ci_low, ci_high,
          log_loss, wilson_low, wilson_high, inputs_hash)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16)
         ON CONFLICT (model_version, date_from, date_to, market)
         DO UPDATE SET sample_size=EXCLUDED.sample_size, brier=EXCLUDED.brier,
           brier_baseline=EXCLUDED.brier_baseline, brier_market=EXCLUDED.brier_market,
           difference=EXCLUDED.difference, ci_low=EXCLUDED.ci_low, ci_high=EXCLUDED.ci_high,
           log_loss=EXCLUDED.log_loss, wilson_low=EXCLUDED.wilson_low,
           wilson_high=EXCLUDED.wilson_high, inputs_hash=EXCLUDED.inputs_hash,
           created_at=now()
         RETURNING id",
    )
    .bind(Uuid::now_v7())
    .bind(row.model_version.clone())
    .bind(row.date_from)
    .bind(row.date_to)
    .bind(row.market.clone())
    .bind(row.sample_size)
    .bind(row.brier)
    .bind(row.brier_baseline)
    .bind(row.brier_market)
    .bind(row.difference)
    .bind(row.ci_low)
    .bind(row.ci_high)
    .bind(row.log_loss)
    .bind(row.wilson_low)
    .bind(row.wilson_high)
    .bind(row.inputs_hash.clone())
    .fetch_one(pool)
    .await
    .context("mérési snapshot írása")
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema, FromRow)]
pub struct MeasurementRow {
    pub model_version: String,
    pub date_from: NaiveDate,
    pub date_to: NaiveDate,
    pub market: String,
    pub sample_size: i32,
    pub brier: f64,
    pub brier_baseline: f64,
    pub difference: f64,
    pub ci_low: f64,
    pub ci_high: f64,
    pub log_loss: f64,
    pub inputs_hash: String,
    pub created_at: DateTime<Utc>,
}

pub async fn list_measurements(pool: &PgPool, limit: i64) -> Result<Vec<MeasurementRow>> {
    sqlx::query_as::<_, MeasurementRow>(
        "SELECT model_version, date_from, date_to, market, sample_size,
                brier, brier_baseline, difference, ci_low, ci_high,
                log_loss, inputs_hash, created_at
           FROM analytics.measurement
          ORDER BY created_at DESC LIMIT $1",
    )
    .bind(limit)
    .fetch_all(pool)
    .await
    .context("mérési snapshotok lekérése")
}
