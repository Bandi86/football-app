//! Napi részletes áttekintő: a nap összes meccse + piac + vonal + kimenet
//! bontású táblák a legjobb oddssal, fair piaci %, saját modell % és Forebet %
//! értékekkel, Átlag % szerint csökkenő sorrendben.
//!
//! Read-only; a HTML-fájlt a `daily_report_html` modul írja a worker/CLI
//! kérésére. A riport nem ellenőrzött előrejelzés.

use std::cmp::Ordering;
use std::collections::{BTreeMap, HashMap, HashSet};

use anyhow::{Context, Result};
use chrono::{DateTime, NaiveDate, Utc};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use sqlx::{FromRow, PgPool};
use utoipa::ToSchema;
use uuid::Uuid;

pub const REPORT_TIMEZONE: &str = "Europe/Budapest";

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct DailyReport {
    pub date: NaiveDate,
    pub generated_at: DateTime<Utc>,
    pub timezone: String,
    /// A felhasznált aktív (nem `-bt-`) modellverzió, ha van.
    pub model_version: Option<String>,
    pub coverage: DailyReportCoverage,
    /// A nap összes kanonikus meccse, kezdési idő szerint.
    pub matches: Vec<DailyReportMatch>,
    /// Fő piacok: minden meccs minden fő táblában (hiány = null).
    /// Extra szekció: csak a ténylegesen elérhető dinamikus piacok.
    pub boards: Vec<DailyReportBoard>,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct DailyReportCoverage {
    pub matches: usize,
    pub with_odds: usize,
    pub with_model: usize,
    pub with_forebet: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct DailyReportMatch {
    pub id: Uuid,
    pub kickoff_at: DateTime<Utc>,
    /// `HH:MM` Europe/Budapest szerint.
    pub kickoff_local: String,
    pub home: String,
    pub away: String,
    pub competition_id: Uuid,
    pub competition_name: String,
    pub country_code: Option<String>,
    pub status: String,
    pub publish_state: Option<String>,
    pub odds_count: i32,
    pub model_count: i32,
    pub forebet_market_count: i32,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct DailyReportBoard {
    /// `main` vagy `extra`.
    pub section: String,
    /// Stabil azonosító: `1x2:home`, `ou:2.5:over`, `cards:4.5:under`, …
    pub key: String,
    pub market: String,
    pub line: Option<f64>,
    pub outcome: String,
    pub title: String,
    pub rows: Vec<DailyReportBoardRow>,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct DailyReportBoardRow {
    pub rank: i32,
    pub match_id: Uuid,
    pub kickoff_local: String,
    pub home: String,
    pub away: String,
    pub competition_name: String,
    /// `(modell_% + forebet_%) / 2`, vagy a rendelkezésre álló egyik érték.
    pub avg_pct: Option<f64>,
    pub model_pct: Option<f64>,
    pub forebet_pct: Option<f64>,
    /// De-vig fair piaci % koherens könyvárus-pillanatképből.
    pub fair_market_pct: Option<f64>,
    /// A legjobb elérhető ár (forrással és rögzítési idővel).
    pub best_odds: Option<f64>,
    pub best_odds_source: Option<String>,
    pub best_odds_captured_at: Option<DateTime<Utc>>,
    pub fair_snapshot_source: Option<String>,
    pub fair_snapshot_captured_at: Option<DateTime<Utc>>,
    /// Mely források adtak ehhez a cellához adatot (`model`, `forebet`, `odds`).
    pub sources: Vec<String>,
}

#[derive(Debug, Clone)]
struct BoardSpec {
    key: String,
    market: String,
    line: Option<f64>,
    outcome: String,
    title: String,
}

#[derive(Debug, Clone, Default)]
struct Cell {
    model_pct: Option<f64>,
    forebet_pct: Option<f64>,
    best_odds: Option<f64>,
    best_odds_source: Option<String>,
    best_odds_captured_at: Option<DateTime<Utc>>,
    fair_market_pct: Option<f64>,
    fair_snapshot_source: Option<String>,
    fair_snapshot_captured_at: Option<DateTime<Utc>>,
}

impl Cell {
    fn avg_pct(&self) -> Option<f64> {
        match (self.model_pct, self.forebet_pct) {
            (Some(m), Some(f)) => Some(round2((m + f) / 2.0)),
            (Some(m), None) => Some(round2(m)),
            (None, Some(f)) => Some(round2(f)),
            (None, None) => None,
        }
    }

    fn sources(&self) -> Vec<String> {
        let mut out = Vec::with_capacity(3);
        if self.model_pct.is_some() {
            out.push("model".to_string());
        }
        if self.forebet_pct.is_some() {
            out.push("forebet".to_string());
        }
        if self.best_odds.is_some() || self.fair_market_pct.is_some() {
            out.push("odds".to_string());
        }
        out
    }

    fn has_any(&self) -> bool {
        self.model_pct.is_some()
            || self.forebet_pct.is_some()
            || self.best_odds.is_some()
            || self.fair_market_pct.is_some()
    }
}

#[derive(Debug, FromRow)]
struct MatchDbRow {
    id: Uuid,
    kickoff_at: DateTime<Utc>,
    kickoff_local: String,
    home: String,
    away: String,
    competition_id: Uuid,
    competition_name: String,
    country_code: Option<String>,
    status: String,
    publish_state: Option<String>,
    odds_count: i32,
    model_count: i32,
    forebet_market_count: i32,
}

#[derive(Debug, FromRow)]
struct PredictionDbRow {
    match_id: Uuid,
    market: String,
    outcome: String,
    line: f64,
    probability: f64,
    model_version: String,
}

#[derive(Debug, FromRow)]
struct ForebetDbRow {
    match_id: Uuid,
    forebet: Value,
}

#[derive(Debug, FromRow)]
struct OddsDbRow {
    match_id: Uuid,
    source: String,
    phase: String,
    market: String,
    outcome: String,
    line: f64,
    price: f64,
    captured_at: Option<DateTime<Utc>>,
}

#[derive(Debug, Clone)]
struct OddsPoint {
    match_id: Uuid,
    key: String,
    family: String,
    outcome: String,
    price: f64,
    source: String,
    phase: String,
    captured_at: Option<DateTime<Utc>>,
}

fn round2(value: f64) -> f64 {
    (value * 100.0).round() / 100.0
}

fn format_line(line: f64) -> String {
    let rounded = (line * 10.0).round() / 10.0;
    if (rounded - rounded.round()).abs() < 1e-9 {
        format!("{}", rounded.round() as i32)
    } else {
        format!("{:.1}", rounded)
    }
}

fn key_for(market: &str, line: Option<f64>, outcome: &str) -> String {
    match line {
        Some(line) => format!("{market}:{}:{outcome}", format_line(line)),
        None => format!("{market}:{outcome}"),
    }
}

const OU_LINES: [f64; 5] = [0.5, 1.5, 2.5, 3.5, 4.5];
const CARD_LINES: [f64; 3] = [3.5, 4.5, 5.5];
const CORNER_LINES: [f64; 3] = [8.5, 9.5, 10.5];

fn main_boards() -> Vec<BoardSpec> {
    let mut specs = Vec::new();
    let mut add = |market: &str, line: Option<f64>, outcome: &str, title: String| {
        specs.push(BoardSpec {
            key: key_for(market, line, outcome),
            market: market.to_string(),
            line,
            outcome: outcome.to_string(),
            title,
        });
    };
    for (outcome, label) in [
        ("home", "Hazai győzelem"),
        ("draw", "Döntetlen"),
        ("away", "Vendég győzelem"),
    ] {
        add("1x2", None, outcome, format!("1X2 · {label}"));
    }
    for line in OU_LINES {
        let l = format_line(line);
        add("ou", Some(line), "over", format!("Gólszám Over {l}"));
        add("ou", Some(line), "under", format!("Gólszám Under {l}"));
    }
    add("btts", None, "yes", "BTTS · Igen".into());
    add("btts", None, "no", "BTTS · Nem".into());
    for (outcome, label) in [
        ("home_draw", "1X"),
        ("home_away", "12"),
        ("draw_away", "2X"),
    ] {
        add("dc", None, outcome, format!("Dupla esély · {label}"));
    }
    add("dnb", None, "home", "DNB · Hazai".into());
    add("dnb", None, "away", "DNB · Vendég".into());
    for (market, label) in [
        ("home_clean_sheet", "Hazai"),
        ("away_clean_sheet", "Vendég"),
    ] {
        add(market, None, "yes", format!("{label} clean sheet · Igen"));
        add(market, None, "no", format!("{label} clean sheet · Nem"));
    }
    add("odd_even", None, "odd", "Páratlan gólszám".into());
    add("odd_even", None, "even", "Páros gólszám".into());
    for line in CARD_LINES {
        let l = format_line(line);
        add("cards", Some(line), "over", format!("Kártyák Over {l}"));
        add("cards", Some(line), "under", format!("Kártyák Under {l}"));
    }
    for line in CORNER_LINES {
        let l = format_line(line);
        add("corners", Some(line), "over", format!("Szögletek Over {l}"));
        add(
            "corners",
            Some(line),
            "under",
            format!("Szögletek Under {l}"),
        );
    }
    for (outcome, label) in [("home", "Hazai"), ("draw", "Döntetlen"), ("away", "Vendég")] {
        add("ht_1x2", None, outcome, format!("Félidő 1X2 · {label}"));
    }
    specs
}

/// A modellpiac kanonikus (kulcs, family) azonosítója; `family` a koherens
/// de-vig pillanatkékhez tartozik (pl. `1x2`, `ou:2.5`).
fn map_model_market(market: &str, outcome: &str, line: f64) -> Option<(String, String)> {
    let rounded = (line * 10.0).round() / 10.0;
    match market {
        "1x2" if ["home", "draw", "away"].contains(&outcome) => {
            Some((key_for("1x2", None, outcome), "1x2".into()))
        }
        "ou" if OU_LINES.contains(&rounded) && ["over", "under"].contains(&outcome) => {
            let l = format_line(rounded);
            Some((key_for("ou", Some(rounded), outcome), format!("ou:{l}")))
        }
        "btts" if ["yes", "no"].contains(&outcome) => {
            Some((key_for("btts", None, outcome), "btts".into()))
        }
        "dc" if ["home_draw", "home_away", "draw_away"].contains(&outcome) => {
            Some((key_for("dc", None, outcome), "dc".into()))
        }
        "dnb" if ["home", "away"].contains(&outcome) => {
            Some((key_for("dnb", None, outcome), "dnb".into()))
        }
        "home_clean_sheet" | "away_clean_sheet" if ["yes", "no"].contains(&outcome) => {
            Some((key_for(market, None, outcome), market.into()))
        }
        "odd_even" if ["odd", "even"].contains(&outcome) => {
            Some((key_for("odd_even", None, outcome), "odd_even".into()))
        }
        "cards" if CARD_LINES.contains(&rounded) && ["over", "under"].contains(&outcome) => {
            let l = format_line(rounded);
            Some((
                key_for("cards", Some(rounded), outcome),
                format!("cards:{l}"),
            ))
        }
        "corners" if CORNER_LINES.contains(&rounded) && ["over", "under"].contains(&outcome) => {
            let l = format_line(rounded);
            Some((
                key_for("corners", Some(rounded), outcome),
                format!("corners:{l}"),
            ))
        }
        "ht_1x2" if ["home", "draw", "away"].contains(&outcome) => {
            Some((key_for("ht_1x2", None, outcome), "ht_1x2".into()))
        }
        "exact_score" if !outcome.is_empty() => Some((
            key_for("exact_score", None, outcome),
            format!("exact_score:{outcome}"),
        )),
        _ => None,
    }
}

fn normalize_double_chance(outcome: &str) -> Option<&'static str> {
    match outcome.to_ascii_lowercase().as_str() {
        "1x" | "home_draw" => Some("home_draw"),
        "12" | "home_away" => Some("home_away"),
        "2x" | "draw_away" => Some("draw_away"),
        _ => None,
    }
}

/// A nyers odds-piac kimeneteleinek kanonikus leképezése.
fn map_odds_point(market: &str, outcome: &str, line: f64) -> Option<(String, String, String)> {
    let rounded = (line * 10.0).round() / 10.0;
    let (mapped_market, mapped_outcome, mapped_line) = match market {
        "1x2" if ["home", "draw", "away"].contains(&outcome) => (market, outcome, None),
        "ou" if ["over", "under"].contains(&outcome) => ("ou", outcome, Some(rounded)),
        "btts" if (rounded - 0.0).abs() < 1e-9 && ["yes", "no"].contains(&outcome) => {
            ("btts", outcome, None)
        }
        "dc" => ("dc", normalize_double_chance(outcome)?, None),
        "double_chance" => ("dc", normalize_double_chance(outcome)?, None),
        "dnb" if ["home", "away"].contains(&outcome) => ("dnb", outcome, None),
        "home_clean_sheet" | "away_clean_sheet" if ["yes", "no"].contains(&outcome) => {
            (market, outcome, None)
        }
        "odd_even" if ["odd", "even"].contains(&outcome) => ("odd_even", outcome, None),
        "cards" if ["over", "under"].contains(&outcome) => ("cards", outcome, Some(rounded)),
        "corners" if ["over", "under"].contains(&outcome) => ("corners", outcome, Some(rounded)),
        "ht_1x2" if ["home", "draw", "away"].contains(&outcome) => ("ht_1x2", outcome, None),
        "ht_double_chance" => ("ht_double_chance", normalize_double_chance(outcome)?, None),
        _ => return None,
    };
    let family = mapped_line
        .map(|l| format!("{mapped_market}:{}", format_line(l)))
        .unwrap_or_else(|| mapped_market.to_string());
    Some((
        key_for(mapped_market, mapped_line, mapped_outcome),
        family,
        mapped_outcome.to_string(),
    ))
}

/// Egy koherens könyvárus-pillanat de-vig fair valószínűségei (%).
/// Csak akkor ad értéket, ha a family minden kötelező kimenetele megvan.
fn fair_probabilities(points: &[&OddsPoint]) -> Option<HashMap<String, f64>> {
    let mut implied = HashMap::new();
    for point in points {
        if point.price > 1.0 {
            implied.insert(point.outcome.clone(), 1.0 / point.price);
        }
    }
    let sum: f64 = implied.values().sum();
    if sum <= 0.0 {
        return None;
    }
    Some(
        implied
            .into_iter()
            .map(|(k, v)| (k, round2(v / sum * 100.0)))
            .collect(),
    )
}

fn required_outcomes(family: &str) -> Option<&'static [&'static str]> {
    const THREE: &[&str] = &["home", "draw", "away"];
    const TWO_OU: &[&str] = &["over", "under"];
    const TWO_YN: &[&str] = &["yes", "no"];
    const TWO_HOME: &[&str] = &["home", "away"];
    const TWO_OE: &[&str] = &["odd", "even"];
    const THREE_DC: &[&str] = &["home_draw", "home_away", "draw_away"];
    match family {
        "1x2" | "ht_1x2" => Some(THREE),
        "dc" => Some(THREE_DC),
        "dnb" => Some(TWO_HOME),
        "btts" | "home_clean_sheet" | "away_clean_sheet" => Some(TWO_YN),
        "odd_even" => Some(TWO_OE),
        f if f.starts_with("ou:") || f.starts_with("cards:") || f.starts_with("corners:") => {
            Some(TWO_OU)
        }
        _ => None,
    }
}

fn split_pcts(entry: &Value) -> Vec<f64> {
    entry
        .get("prob_split")
        .and_then(Value::as_array)
        .map(|items| {
            items
                .iter()
                .filter_map(|v| v.as_f64().or_else(|| v.as_i64().map(|i| i as f64)))
                .collect()
        })
        .unwrap_or_default()
}

fn pct(entry: &Value) -> Option<f64> {
    entry
        .get("prob_pct")
        .and_then(|v| v.as_f64().or_else(|| v.as_i64().map(|i| i as f64)))
        .filter(|v| (0.0..=100.0).contains(v))
}

/// A Forebet `prob_split` elfogadhatósága: az egész százalékok kerekítésből
/// adódó ±2 eltérést megengedjük, de a `[0, 0]`/hiányzó vonalú helyőrzőket
/// elutasítjuk (nem szabad 0%-os „jelzést” gyártani belőlük).
pub fn forebet_split_valid(entry: &Value, expected_len: usize) -> bool {
    let split = split_pcts(entry);
    if split.len() != expected_len || split.iter().any(|v| !v.is_finite() || *v < 0.0) {
        return false;
    }
    let sum: f64 = split.iter().sum();
    (98.0..=102.0).contains(&sum)
}

/// Egy Forebet `markets` eleméből (kulcs, százalék, extra cím) sorok.
fn map_forebet_entry(entry: &Value) -> Vec<(String, f64, Option<String>)> {
    let Some(market) = entry.get("market").and_then(Value::as_str) else {
        return Vec::new();
    };
    let split = split_pcts(entry);
    let mut out = Vec::new();
    match market {
        "1x2" | "ht_1x2" if forebet_split_valid(entry, 3) => {
            for (outcome, value) in ["home", "draw", "away"].into_iter().zip(split) {
                out.push((key_for(market, None, outcome), value, None));
            }
        }
        "btts" if forebet_split_valid(entry, 2) => {
            for (outcome, value) in ["no", "yes"].into_iter().zip(split) {
                out.push((key_for("btts", None, outcome), value, None));
            }
        }
        "ou25" if forebet_split_valid(entry, 2) => {
            for (outcome, value) in ["under", "over"].into_iter().zip(split) {
                out.push((key_for("ou", Some(2.5), outcome), value, None));
            }
        }
        "cards" | "corners" if forebet_split_valid(entry, 2) => {
            let Some(line) = entry.get("line").and_then(Value::as_f64) else {
                return Vec::new();
            };
            let rounded = (line * 10.0).round() / 10.0;
            if (market == "cards" && CARD_LINES.contains(&rounded))
                || (market == "corners" && CORNER_LINES.contains(&rounded))
            {
                for (outcome, value) in ["under", "over"].into_iter().zip(split) {
                    out.push((key_for(market, Some(rounded), outcome), value, None));
                }
            }
        }
        "double_chance" => {
            let pick = entry.get("pick").and_then(Value::as_str).unwrap_or("");
            if let (Some(outcome), Some(value)) = (normalize_double_chance(pick), pct(entry)) {
                out.push((key_for("dc", None, outcome), value, None));
            }
        }
        "htft" => {
            if let (Some(pick), Some(value)) =
                (entry.get("pick").and_then(Value::as_str), pct(entry))
            {
                let key = key_for("htft", None, &pick.to_ascii_lowercase());
                out.push((key, value, Some(format!("Forebet HT/FT · {pick}"))));
            }
        }
        "asian_handicap" => {
            if let (Some(pick), Some(value), line) = (
                entry.get("pick").and_then(Value::as_str),
                pct(entry),
                entry.get("line").and_then(Value::as_f64),
            ) {
                let line_text = line.map(format_line).unwrap_or_else(|| "?".into());
                let key = format!("asian_handicap:{}:{}", line_text, pick.to_ascii_lowercase());
                out.push((
                    key,
                    value,
                    Some(format!("Forebet ázsiai hendikep {line_text} · {pick}")),
                ));
            }
        }
        "goalscorers" => {
            if let (Some(pick), Some(value)) =
                (entry.get("pick").and_then(Value::as_str), pct(entry))
            {
                let key = format!("goalscorers:{}", pick.to_lowercase());
                out.push((key, value, Some(format!("Forebet gólszerző · {pick}"))));
            }
        }
        _ => {}
    }
    out
}

fn row_from_cell(rank: i32, m: &DailyReportMatch, cell: Option<&Cell>) -> DailyReportBoardRow {
    let cell = cell.cloned().unwrap_or_default();
    let sources = cell.sources();
    DailyReportBoardRow {
        rank,
        match_id: m.id,
        kickoff_local: m.kickoff_local.clone(),
        home: m.home.clone(),
        away: m.away.clone(),
        competition_name: m.competition_name.clone(),
        avg_pct: cell.avg_pct(),
        model_pct: cell.model_pct,
        forebet_pct: cell.forebet_pct,
        fair_market_pct: cell.fair_market_pct,
        best_odds: cell.best_odds,
        best_odds_source: cell.best_odds_source,
        best_odds_captured_at: cell.best_odds_captured_at,
        fair_snapshot_source: cell.fair_snapshot_source,
        fair_snapshot_captured_at: cell.fair_snapshot_captured_at,
        sources,
    }
}

fn sort_board_rows(rows: &mut [DailyReportBoardRow], matches: &[DailyReportMatch]) {
    let kickoff: HashMap<Uuid, (DateTime<Utc>, Uuid)> = matches
        .iter()
        .map(|m| (m.id, (m.kickoff_at, m.id)))
        .collect();
    rows.sort_by(|a, b| {
        let avg = b.avg_pct.partial_cmp(&a.avg_pct).unwrap_or(Ordering::Equal);
        let ka = kickoff.get(&a.match_id).copied().unwrap_or_default();
        let kb = kickoff.get(&b.match_id).copied().unwrap_or_default();
        avg.then_with(|| ka.0.cmp(&kb.0))
            .then_with(|| ka.1.cmp(&kb.1))
    });
    for (i, row) in rows.iter_mut().enumerate() {
        row.rank = i as i32 + 1;
    }
}

const MATCHES_SQL: &str = "
    SELECT m.id, m.kickoff_at,
           to_char(m.kickoff_at AT TIME ZONE 'Europe/Budapest', 'HH24:MI') AS kickoff_local,
           ht.name AS home, at.name AS away,
           c.id AS competition_id, c.name AS competition_name, co.code AS country_code,
           m.status, g.state AS publish_state,
           (SELECT count(*)::int FROM fact.odds_quote q WHERE q.match_id = m.id) AS odds_count,
           (SELECT count(*)::int FROM analytics.prediction p
             WHERE p.match_id = m.id AND p.model_version NOT LIKE '%-bt-%') AS model_count,
           (SELECT count(*)::int FROM fact.match_insight mi
             WHERE mi.match_id = m.id AND mi.forebet IS NOT NULL) AS forebet_market_count
    FROM core.match m
    JOIN core.team ht ON ht.id = m.home_team_id
    JOIN core.team at ON at.id = m.away_team_id
    JOIN core.competition c ON c.id = m.competition_id
    LEFT JOIN core.country co ON co.id = c.country_id
    LEFT JOIN ops.publish_gate g ON g.match_id = m.id
      AND g.publish_date = (m.kickoff_at AT TIME ZONE 'Europe/Budapest')::date
    WHERE (m.kickoff_at AT TIME ZONE 'Europe/Budapest')::date = $1
    ORDER BY m.kickoff_at, m.id
";

const PREDICTIONS_SQL: &str = "
    SELECT DISTINCT ON (p.match_id, p.market, p.outcome, p.line)
           p.match_id, p.market, p.outcome, p.line::double precision AS line,
           p.probability, p.model_version
    FROM analytics.prediction p
    JOIN core.match m ON m.id = p.match_id
    WHERE (m.kickoff_at AT TIME ZONE 'Europe/Budapest')::date = $1
      AND p.model_version NOT LIKE '%-bt-%'
    ORDER BY p.match_id, p.market, p.outcome, p.line, p.as_of DESC, p.model_version DESC
";

const FOREBET_SQL: &str = "
    SELECT DISTINCT ON (mi.match_id)
           mi.match_id, mi.forebet
    FROM fact.match_insight mi
    JOIN core.match m ON m.id = mi.match_id
    WHERE (m.kickoff_at AT TIME ZONE 'Europe/Budapest')::date = $1
      AND mi.forebet IS NOT NULL
    ORDER BY mi.match_id, mi.captured_at DESC
";

const ODDS_SQL: &str = "
    SELECT q.match_id, s.code AS source, q.phase, q.market, q.outcome,
           q.line::double precision AS line, q.price::double precision AS price,
           snap.captured_at
    FROM fact.odds_quote q
    JOIN ops.source s ON s.id = q.source_id
    JOIN core.match m ON m.id = q.match_id
    LEFT JOIN fact.odds_snapshot snap
      ON snap.match_id = q.match_id AND snap.source_id = q.source_id
    WHERE (m.kickoff_at AT TIME ZONE 'Europe/Budapest')::date = $1
      AND q.price > 1.0
";

/// A nap teljes riportja. Semmit nem ír az adatbázisba és nem hoz létre fájlt.
pub async fn fetch_daily_report(pool: &PgPool, date: NaiveDate) -> Result<DailyReport> {
    let matches = sqlx::query_as::<_, MatchDbRow>(MATCHES_SQL)
        .bind(date)
        .fetch_all(pool)
        .await
        .context("napi riport meccsek lekérdezése")?
        .into_iter()
        .map(|r| DailyReportMatch {
            id: r.id,
            kickoff_at: r.kickoff_at,
            kickoff_local: r.kickoff_local,
            home: r.home,
            away: r.away,
            competition_id: r.competition_id,
            competition_name: r.competition_name,
            country_code: r.country_code,
            status: r.status,
            publish_state: r.publish_state,
            odds_count: r.odds_count,
            model_count: r.model_count,
            forebet_market_count: r.forebet_market_count,
        })
        .collect::<Vec<_>>();

    let coverage = DailyReportCoverage {
        matches: matches.len(),
        with_odds: matches.iter().filter(|m| m.odds_count > 0).count(),
        with_model: matches.iter().filter(|m| m.model_count > 0).count(),
        with_forebet: matches
            .iter()
            .filter(|m| m.forebet_market_count > 0)
            .count(),
    };

    let mut cells: HashMap<(Uuid, String), Cell> = HashMap::new();
    let mut model_versions: HashSet<String> = HashSet::new();
    let mut extra_titles: BTreeMap<String, String> = BTreeMap::new();
    let mut odds_points: Vec<OddsPoint> = Vec::new();

    let predictions = sqlx::query_as::<_, PredictionDbRow>(PREDICTIONS_SQL)
        .bind(date)
        .fetch_all(pool)
        .await
        .context("napi riport modell-predikciók lekérdezése")?;
    for p in predictions {
        if let Some((key, _family)) = map_model_market(&p.market, &p.outcome, p.line) {
            model_versions.insert(p.model_version);
            cells.entry((p.match_id, key)).or_default().model_pct =
                Some(round2(p.probability * 100.0));
        }
    }

    let forebets = sqlx::query_as::<_, ForebetDbRow>(FOREBET_SQL)
        .bind(date)
        .fetch_all(pool)
        .await
        .context("napi riport Forebet-adatok lekérdezése")?;
    for row in forebets {
        if let Some(markets) = row.forebet.get("markets").and_then(Value::as_array) {
            for entry in markets {
                for (key, value, title) in map_forebet_entry(entry) {
                    if !(0.0..=100.0).contains(&value) {
                        continue;
                    }
                    if let Some(title) = title {
                        extra_titles.insert(key.clone(), title);
                    }
                    cells.entry((row.match_id, key)).or_default().forebet_pct = Some(round2(value));
                }
            }
        }
    }

    let odds_rows = sqlx::query_as::<_, OddsDbRow>(ODDS_SQL)
        .bind(date)
        .fetch_all(pool)
        .await
        .context("napi riport oddsok lekérdezése")?;
    for row in odds_rows {
        let Some((key, family, outcome)) = map_odds_point(&row.market, &row.outcome, row.line)
        else {
            continue;
        };
        // A fő családokon kívüli piacok (pl. ht_double_chance) csak legjobb
        // oddsot kapnak, koherens de-vig nélkül.
        odds_points.push(OddsPoint {
            match_id: row.match_id,
            key,
            family,
            outcome,
            price: row.price,
            source: row.source,
            phase: row.phase,
            captured_at: row.captured_at,
        });
    }

    // Legjobb elérhető odds kimenetenként.
    for point in &odds_points {
        let cell = cells
            .entry((point.match_id, point.key.clone()))
            .or_default();
        let better = match cell.best_odds {
            None => true,
            Some(current) if point.price > current + 1e-9 => true,
            Some(current) if (point.price - current).abs() <= 1e-9 => {
                match (point.captured_at, cell.best_odds_captured_at) {
                    (Some(new), Some(old)) => new > old,
                    (Some(_), None) => true,
                    _ => point.source < cell.best_odds_source.clone().unwrap_or_default(),
                }
            }
            _ => false,
        };
        if better {
            cell.best_odds = Some(point.price);
            cell.best_odds_source = Some(point.source.clone());
            cell.best_odds_captured_at = point.captured_at;
        }
    }

    // Fair piaci % koherens (forrás + fázis + időbélyeg + teljes kimenetkészlet)
    // pillanatképből; a legfrissebb, closing-elsőbbségű teljes kép nyer.
    type SnapshotKey = (Uuid, String, String, String, Option<i64>);
    let mut snapshots: HashMap<SnapshotKey, Vec<&OddsPoint>> = HashMap::new();
    for point in &odds_points {
        let ts = point.captured_at.map(|d| d.timestamp_millis());
        snapshots
            .entry((
                point.match_id,
                point.family.clone(),
                point.source.clone(),
                point.phase.clone(),
                ts,
            ))
            .or_default()
            .push(point);
    }
    let mut ordered: Vec<(SnapshotKey, Vec<&OddsPoint>)> = snapshots.into_iter().collect();
    ordered.sort_by(|(ka, _), (kb, _)| {
        kb.4.cmp(&ka.4)
            .then_with(|| (kb.3 == "closing").cmp(&(ka.3 == "closing")))
            .then_with(|| ka.2.cmp(&kb.2))
    });
    for ((match_id, family, source, _phase, ts), points) in ordered {
        let Some(required) = required_outcomes(&family) else {
            continue;
        };
        let covered = required
            .iter()
            .all(|o| points.iter().any(|p| p.outcome == *o && p.price > 1.0));
        if !covered {
            continue;
        }
        let Some(fair) = fair_probabilities(&points) else {
            continue;
        };
        let captured_at = ts.and_then(DateTime::from_timestamp_millis);
        for outcome in required {
            if let Some(pct) = fair.get(*outcome) {
                let (market, line) = match family.split_once(':') {
                    Some((m, l)) => (m, l.parse::<f64>().ok()),
                    None => (family.as_str(), None),
                };
                let key = key_for(market, line, outcome);
                let cell = cells.entry((match_id, key)).or_default();
                if cell.fair_market_pct.is_none() {
                    cell.fair_market_pct = Some(*pct);
                    cell.fair_snapshot_source = Some(source.clone());
                    cell.fair_snapshot_captured_at = captured_at;
                }
            }
        }
    }

    // Fő táblák: minden napi meccs minden fő piac-kimenetben.
    let main_keys: HashSet<String> = main_boards().iter().map(|s| s.key.clone()).collect();
    let mut boards = Vec::new();
    for spec in main_boards() {
        let mut rows: Vec<DailyReportBoardRow> = matches
            .iter()
            .map(|m| row_from_cell(0, m, cells.get(&(m.id, spec.key.clone()))))
            .collect();
        sort_board_rows(&mut rows, &matches);
        boards.push(DailyReportBoard {
            section: "main".into(),
            key: spec.key,
            market: spec.market,
            line: spec.line,
            outcome: spec.outcome,
            title: spec.title,
            rows,
        });
    }

    // Extra táblák: csak a ténylegesen előforduló kulcsok, legalább egy adattal.
    let mut extra_keys: Vec<String> = cells
        .iter()
        .filter(|((_, key), cell)| !main_keys.contains(key) && cell.has_any())
        .map(|((_, key), _)| key.clone())
        .collect::<HashSet<_>>()
        .into_iter()
        .collect();
    extra_keys.sort();
    for key in extra_keys {
        let title = extra_titles.get(&key).cloned().unwrap_or_else(|| {
            let (market, rest) = key.split_once(':').unwrap_or((&key, ""));
            format!("{market} · {rest}")
        });
        let mut rows: Vec<DailyReportBoardRow> = matches
            .iter()
            .filter_map(|m| {
                let cell = cells.get(&(m.id, key.clone()))?;
                cell.has_any().then(|| row_from_cell(0, m, Some(cell)))
            })
            .collect();
        sort_board_rows(&mut rows, &matches);
        if rows.is_empty() {
            continue;
        }
        let (market, line, outcome) = parse_extra_key(&key);
        boards.push(DailyReportBoard {
            section: "extra".into(),
            key,
            market,
            line,
            outcome,
            title,
            rows,
        });
    }

    let mut versions: Vec<String> = model_versions.into_iter().collect();
    versions.sort();

    Ok(DailyReport {
        date,
        generated_at: Utc::now(),
        timezone: REPORT_TIMEZONE.into(),
        model_version: versions.last().cloned(),
        coverage,
        matches,
        boards,
    })
}

fn parse_extra_key(key: &str) -> (String, Option<f64>, String) {
    let parts: Vec<&str> = key.split(':').collect();
    match parts.as_slice() {
        [market, line, outcome] => (
            market.to_string(),
            line.parse::<f64>().ok(),
            outcome.to_string(),
        ),
        [market, outcome] => (market.to_string(), None, outcome.to_string()),
        [market] => (market.to_string(), None, String::new()),
        _ => (key.to_string(), None, String::new()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn main_board_count_and_keys_are_stable() {
        let specs = main_boards();
        assert_eq!(specs.len(), 41);
        assert!(specs.iter().any(|s| s.key == "1x2:home"));
        assert!(specs.iter().any(|s| s.key == "ou:2.5:over"));
        assert!(specs.iter().any(|s| s.key == "cards:4.5:under"));
        assert!(specs.iter().any(|s| s.key == "corners:9.5:over"));
        assert!(specs.iter().any(|s| s.key == "ht_1x2:draw"));
        assert_eq!(
            specs.iter().map(|s| &s.key).collect::<HashSet<_>>().len(),
            41
        );
    }

    #[test]
    fn odds_mapping_normalizes_double_chance_and_aliases() {
        assert_eq!(
            map_odds_point("double_chance", "1x", 0.0).unwrap().0,
            "dc:home_draw"
        );
        assert_eq!(map_odds_point("dc", "12", 0.0).unwrap().0, "dc:home_away");
        assert_eq!(
            map_odds_point("ou", "over", 2.50).unwrap(),
            ("ou:2.5:over".into(), "ou:2.5".into(), "over".into())
        );
        assert!(map_odds_point("exact_score:101", "home10", 0.0).is_none());
        assert!(map_odds_point("btts", "01", 2.5).is_none());
    }

    #[test]
    fn fair_probabilities_devig_normalizes_to_100() {
        let points = [
            OddsPoint {
                match_id: Uuid::nil(),
                key: "1x2:home".into(),
                family: "1x2".into(),
                outcome: "home".into(),
                price: 2.0,
                source: "a".into(),
                phase: "closing".into(),
                captured_at: None,
            },
            OddsPoint {
                match_id: Uuid::nil(),
                key: "1x2:draw".into(),
                family: "1x2".into(),
                outcome: "draw".into(),
                price: 3.0,
                source: "a".into(),
                phase: "closing".into(),
                captured_at: None,
            },
            OddsPoint {
                match_id: Uuid::nil(),
                key: "1x2:away".into(),
                family: "1x2".into(),
                outcome: "away".into(),
                price: 6.0,
                source: "a".into(),
                phase: "closing".into(),
                captured_at: None,
            },
        ];
        let refs: Vec<&OddsPoint> = points.iter().collect();
        let fair = fair_probabilities(&refs).expect("van fair");
        // 1/2 + 1/3 + 1/6 = 1.0 → 50 / 33.33 / 16.67
        assert_eq!(fair["home"], 50.0);
        assert_eq!(fair["draw"], 33.33);
        assert_eq!(fair["away"], 16.67);
    }

    #[test]
    fn avg_uses_both_sources_or_available_one() {
        let mut cell = Cell::default();
        assert_eq!(cell.avg_pct(), None);
        cell.model_pct = Some(60.0);
        assert_eq!(cell.avg_pct(), Some(60.0));
        cell.forebet_pct = Some(70.0);
        assert_eq!(cell.avg_pct(), Some(65.0));
        assert_eq!(cell.sources(), vec!["model", "forebet"]);
    }

    #[test]
    fn forebet_placeholder_zero_split_is_rejected() {
        let placeholder =
            serde_json::json!({"market": "corners", "pick": "Over", "prob_split": [0, 0]});
        assert!(!forebet_split_valid(&placeholder, 2));
        assert!(map_forebet_entry(&placeholder).is_empty());
        let cards_no_line =
            serde_json::json!({"market": "cards", "pick": "Over", "prob_split": [40, 60]});
        assert!(
            map_forebet_entry(&cards_no_line).is_empty(),
            "vonal nélkül nem szabad alapértelmezett vonalra írni"
        );
        let valid = serde_json::json!({"market": "corners", "line": 9.5, "prob_split": [62, 38]});
        assert_eq!(map_forebet_entry(&valid).len(), 2);
    }

    #[test]
    fn forebet_split_mapping_matches_market_conventions() {
        let entries = vec![
            serde_json::json!({"market": "1x2", "prob_split": [40, 30, 30]}),
            serde_json::json!({"market": "btts", "prob_split": [45, 55]}),
            serde_json::json!({"market": "ou25", "line": 2.5, "prob_split": [60, 40]}),
            serde_json::json!({"market": "cards", "line": 4.5, "prob_split": [73, 27]}),
            serde_json::json!({"market": "double_chance", "pick": "2X", "prob_pct": 82}),
        ];
        let mut out: HashMap<String, f64> = HashMap::new();
        for e in &entries {
            for (key, value, _) in map_forebet_entry(e) {
                out.insert(key, value);
            }
        }
        assert_eq!(out["1x2:home"], 40.0);
        assert_eq!(out["btts:yes"], 55.0);
        assert_eq!(out["ou:2.5:under"], 60.0);
        assert_eq!(out["ou:2.5:over"], 40.0);
        assert_eq!(out["cards:4.5:under"], 73.0);
        assert_eq!(out["dc:draw_away"], 82.0);
    }

    #[test]
    fn sorting_puts_highest_avg_first_and_nulls_last() {
        let m = |id: Uuid, local: &str| DailyReportMatch {
            id,
            kickoff_at: DateTime::<Utc>::default(),
            kickoff_local: local.into(),
            home: "H".into(),
            away: "A".into(),
            competition_id: Uuid::nil(),
            competition_name: "L".into(),
            country_code: None,
            status: "scheduled".into(),
            publish_state: None,
            odds_count: 0,
            model_count: 0,
            forebet_market_count: 0,
        };
        let ids = [Uuid::from_u128(1), Uuid::from_u128(2), Uuid::from_u128(3)];
        let matches = vec![m(ids[0], "18:00"), m(ids[1], "19:00"), m(ids[2], "20:00")];
        let mut rows = vec![
            DailyReportBoardRow {
                rank: 0,
                match_id: ids[0],
                kickoff_local: "18:00".into(),
                home: "H".into(),
                away: "A".into(),
                competition_name: "L".into(),
                avg_pct: Some(40.0),
                model_pct: Some(40.0),
                forebet_pct: None,
                fair_market_pct: None,
                best_odds: None,
                best_odds_source: None,
                best_odds_captured_at: None,
                fair_snapshot_source: None,
                fair_snapshot_captured_at: None,
                sources: vec![],
            },
            DailyReportBoardRow {
                avg_pct: None,
                match_id: ids[2],
                kickoff_local: "20:00".into(),
                ..rows_dummy()
            },
            DailyReportBoardRow {
                avg_pct: Some(75.0),
                match_id: ids[1],
                kickoff_local: "19:00".into(),
                ..rows_dummy()
            },
        ];
        sort_board_rows(&mut rows, &matches);
        assert_eq!(
            rows.iter().map(|r| r.rank).collect::<Vec<_>>(),
            vec![1, 2, 3]
        );
        assert_eq!(rows[0].match_id, ids[1]);
        assert_eq!(rows[2].match_id, ids[2]);
        assert_eq!(rows[2].avg_pct, None);
    }

    fn rows_dummy() -> DailyReportBoardRow {
        DailyReportBoardRow {
            rank: 0,
            match_id: Uuid::nil(),
            kickoff_local: "".into(),
            home: "".into(),
            away: "".into(),
            competition_name: "".into(),
            avg_pct: None,
            model_pct: None,
            forebet_pct: None,
            fair_market_pct: None,
            best_odds: None,
            best_odds_source: None,
            best_odds_captured_at: None,
            fair_snapshot_source: None,
            fair_snapshot_captured_at: None,
            sources: vec![],
        }
    }
}
