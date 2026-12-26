//! Piac-adatok minőségi ellenőrzése napra: modell-valószínűségek összege,
//! Forebet `prob_split` érvényessége (a `[0,0]`/vonal nélküli helyőrzők
//! kiszűrése), odds-pillanatképek teljessége, valamint lezárt meccseken a
//! Forebet `hit` jelző összevetése a kanonikus eredménnyel/statisztikával.

use std::collections::{BTreeMap, HashMap};

use anyhow::{Context, Result};
use chrono::{DateTime, NaiveDate, Utc};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use sqlx::{FromRow, PgPool};
use utoipa::ToSchema;
use uuid::Uuid;

use crate::repositories::daily_report::{REPORT_TIMEZONE, forebet_split_valid};

const MAIN_FAMILIES: [&str; 11] = [
    "1x2",
    "ou",
    "btts",
    "dc",
    "dnb",
    "home_clean_sheet",
    "away_clean_sheet",
    "odd_even",
    "cards",
    "corners",
    "ht_1x2",
];

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct MarketValidationIssue {
    pub severity: String,
    pub source: String,
    pub market: String,
    pub code: String,
    pub message: String,
    pub affected: i64,
    pub samples: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct MarketCoverageRow {
    pub market: String,
    pub model_matches: i64,
    pub forebet_valid_matches: i64,
    pub forebet_rejected_matches: i64,
    pub odds_quotes: i64,
    pub odds_coherent_matches: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct HitCheckRow {
    pub market: String,
    pub checked: i64,
    pub mismatches: i64,
    pub examples: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct MarketValidationReport {
    pub date: NaiveDate,
    pub generated_at: DateTime<Utc>,
    pub timezone: String,
    pub total_matches: i64,
    pub coverage: Vec<MarketCoverageRow>,
    pub hit_checks: Vec<HitCheckRow>,
    pub issues: Vec<MarketValidationIssue>,
    pub error_count: i64,
    pub warning_count: i64,
}

#[derive(Debug, FromRow)]
struct PredictionRow {
    match_id: Uuid,
    model_version: String,
    market: String,
    line: f64,
    probability: f64,
}

#[derive(Debug, FromRow)]
struct ForebetRow {
    match_id: Uuid,
    forebet: Value,
}

#[derive(Debug, FromRow)]
struct OddsRow {
    match_id: Uuid,
    source: String,
    phase: String,
    market: String,
    outcome: String,
    line: f64,
    captured_at: Option<DateTime<Utc>>,
}

#[derive(Debug, FromRow)]
struct FinishedRow {
    match_id: Uuid,
    home_ft: i32,
    away_ft: i32,
    home_corners: Option<i32>,
    away_corners: Option<i32>,
    home_yellow: Option<i32>,
    away_yellow: Option<i32>,
    home_red: Option<i32>,
    away_red: Option<i32>,
    forebet: Value,
}

fn expected_probability_sum(market: &str) -> f64 {
    // A dupla esély három átfedő pár (1X, 12, 2X): minden alap kimenet két
    // párban szerepel, ezért a helyes összeg 2.0, nem 1.0.
    if market == "dc" { 2.0 } else { 1.0 }
}

fn check_probability_group(market: &str, probabilities: &[f64]) -> Option<&'static str> {
    if probabilities
        .iter()
        .any(|p| !p.is_finite() || *p < 0.0 || *p > 1.0)
    {
        return Some("MODEL_PROBABILITY_RANGE");
    }
    let sum: f64 = probabilities.iter().sum();
    let expected = expected_probability_sum(market);
    if (sum - expected).abs() > 0.01 {
        return Some("MODEL_SUM_MISMATCH");
    }
    None
}

fn family_of(market: &str) -> &'static str {
    match market {
        "1x2" => "1x2",
        "btts" => "btts",
        "dc" => "dc",
        "dnb" => "dnb",
        "home_clean_sheet" => "home_clean_sheet",
        "away_clean_sheet" => "away_clean_sheet",
        "odd_even" => "odd_even",
        "ht_1x2" => "ht_1x2",
        "ou" | "ou25" => "ou",
        "cards" => "cards",
        "corners" => "corners",
        _ => "other",
    }
}

fn short_samples(samples: &mut Vec<String>) -> Vec<String> {
    samples.sort();
    samples.dedup();
    samples.drain(..).take(5).collect()
}

#[allow(clippy::too_many_arguments)]
fn push_issue(
    issues: &mut Vec<MarketValidationIssue>,
    severity: &str,
    source: &str,
    market: &str,
    code: &str,
    message: &str,
    affected: i64,
    samples: &mut Vec<String>,
) {
    issues.push(MarketValidationIssue {
        severity: severity.into(),
        source: source.into(),
        market: market.into(),
        code: code.into(),
        message: message.into(),
        affected,
        samples: short_samples(samples),
    });
}

/// A Forebet `hit` jelző ellenőrzése kanonikus eredmény/statisztika ellen.
fn expected_hit(entry: &Value, row: &FinishedRow) -> Option<bool> {
    let market = entry.get("market")?.as_str()?;
    let pick = entry.get("pick")?.as_str()?;
    let line = entry.get("line").and_then(Value::as_f64);
    let actual: Option<bool> = match market {
        "1x2" => match pick {
            "1" => Some(row.home_ft > row.away_ft),
            "X" => Some(row.home_ft == row.away_ft),
            "2" => Some(row.home_ft < row.away_ft),
            _ => None,
        },
        "btts" => match pick {
            "Yes" => Some(row.home_ft > 0 && row.away_ft > 0),
            "No" => Some(row.home_ft == 0 || row.away_ft == 0),
            _ => None,
        },
        "ou25" => {
            let total = row.home_ft + row.away_ft;
            match pick {
                "Over" => Some(total > 2),
                "Under" => Some(total <= 2),
                _ => None,
            }
        }
        "cards" => {
            // A Forebet kártyapiac a sárga + piros lapok összegét használja.
            let cards = row
                .home_yellow
                .zip(row.away_yellow)
                .zip(row.home_red.zip(row.away_red))
                .map(|((hy, ay), (hr, ar))| hy + ay + hr + ar)?;
            let line = line?;
            match pick {
                "Over" => Some(cards as f64 > line),
                "Under" => Some(cards as f64 <= line),
                _ => None,
            }
        }
        "corners" => {
            let corners = row.home_corners.zip(row.away_corners).map(|(h, a)| h + a)?;
            let line = line?;
            match pick {
                "Over" => Some(corners as f64 > line),
                "Under" => Some(corners as f64 <= line),
                _ => None,
            }
        }
        _ => None,
    };
    let hit = entry.get("hit")?.as_bool()?;
    actual.map(|a| a == hit)
}

/// A napi piac-adatok teljes auditja. Read-only.
pub async fn validate_markets(pool: &PgPool, date: NaiveDate) -> Result<MarketValidationReport> {
    let model = sqlx::query_as::<_, PredictionRow>(
        "SELECT p.match_id, p.model_version, p.market, p.line::double precision AS line,
                p.probability
         FROM analytics.prediction p
         JOIN core.match m ON m.id = p.match_id
         WHERE (m.kickoff_at AT TIME ZONE 'Europe/Budapest')::date = $1
           AND p.model_version NOT LIKE '%-bt-%'",
    )
    .bind(date)
    .fetch_all(pool)
    .await
    .context("modell-predikciók auditja")?;

    let mut model_groups: HashMap<(Uuid, String, String, i32), Vec<f64>> = HashMap::new();
    let mut model_matches: HashMap<String, std::collections::HashSet<Uuid>> = HashMap::new();
    for row in model {
        model_matches
            .entry(family_of(&row.market).to_string())
            .or_default()
            .insert(row.match_id);
        let line_key = (row.line * 10.0).round() as i32;
        model_groups
            .entry((row.match_id, row.model_version, row.market, line_key))
            .or_default()
            .push(row.probability);
    }
    let mut issues: Vec<MarketValidationIssue> = Vec::new();
    let mut range_samples = Vec::new();
    let mut sum_samples = Vec::new();
    let mut range_count = 0_i64;
    let mut sum_count = 0_i64;
    for ((match_id, _version, market, _line), probs) in &model_groups {
        match check_probability_group(market, probs) {
            Some("MODEL_PROBABILITY_RANGE") => {
                range_count += 1;
                if range_samples.len() < 5 {
                    range_samples.push(match_id.to_string());
                }
            }
            Some("MODEL_SUM_MISMATCH") => {
                sum_count += 1;
                if sum_samples.len() < 5 {
                    sum_samples.push(match_id.to_string());
                }
            }
            _ => {}
        }
    }
    if range_count > 0 {
        push_issue(
            &mut issues,
            "error",
            "model",
            "all",
            "MODEL_PROBABILITY_RANGE",
            "A predikció valószínűsége [0,1] tartományon kívül van.",
            range_count,
            &mut range_samples,
        );
    }
    if sum_count > 0 {
        push_issue(
            &mut issues,
            "error",
            "model",
            "all",
            "MODEL_SUM_MISMATCH",
            "A piac kimeneteleinek valószínűség-összege nem 1.0 (dupla esélynél 2.0).",
            sum_count,
            &mut sum_samples,
        );
    }

    let forebets = sqlx::query_as::<_, ForebetRow>(
        "SELECT DISTINCT ON (mi.match_id) mi.match_id, mi.forebet
         FROM fact.match_insight mi
         JOIN core.match m ON m.id = mi.match_id
         WHERE (m.kickoff_at AT TIME ZONE 'Europe/Budapest')::date = $1
           AND mi.forebet IS NOT NULL
         ORDER BY mi.match_id, mi.captured_at DESC",
    )
    .bind(date)
    .fetch_all(pool)
    .await
    .context("Forebet auditja")?;

    let mut fb_valid: HashMap<String, std::collections::HashSet<Uuid>> = HashMap::new();
    let mut fb_rejected: HashMap<String, std::collections::HashSet<Uuid>> = HashMap::new();
    let mut invalid_split_samples = Vec::new();
    let mut missing_line_samples = Vec::new();
    let mut invalid_split_count = 0_i64;
    let mut missing_line_count = 0_i64;
    for row in &forebets {
        let Some(markets) = row.forebet.get("markets").and_then(Value::as_array) else {
            continue;
        };
        for entry in markets {
            let Some(market) = entry.get("market").and_then(Value::as_str) else {
                continue;
            };
            let family = family_of(market);
            if family == "other" {
                continue;
            }
            let expected_len = match market {
                "1x2" | "ht_1x2" => 3,
                "btts" | "ou25" | "cards" | "corners" => 2,
                _ => 0,
            };
            if expected_len > 0 {
                let missing_line = matches!(market, "cards" | "corners" | "ou25")
                    && entry.get("line").and_then(Value::as_f64).is_none();
                if !forebet_split_valid(entry, expected_len) {
                    fb_rejected
                        .entry(family.to_string())
                        .or_default()
                        .insert(row.match_id);
                    if !missing_line {
                        invalid_split_count += 1;
                        if invalid_split_samples.len() < 5 {
                            invalid_split_samples.push(format!("{}:{}", row.match_id, market));
                        }
                    }
                }
                if missing_line {
                    missing_line_count += 1;
                    if missing_line_samples.len() < 5 {
                        missing_line_samples.push(format!("{}:{}", row.match_id, market));
                    }
                } else if forebet_split_valid(entry, expected_len) {
                    fb_valid
                        .entry(family.to_string())
                        .or_default()
                        .insert(row.match_id);
                }
            }
        }
    }
    if invalid_split_count > 0 {
        push_issue(
            &mut issues,
            "warning",
            "forebet",
            "all",
            "FOREBET_INVALID_SPLIT",
            "A Forebet prob_split összege nem ~100% (helyőrző [0,0]); a riport kizárja.",
            invalid_split_count,
            &mut invalid_split_samples,
        );
    }
    if missing_line_count > 0 {
        push_issue(
            &mut issues,
            "warning",
            "forebet",
            "all",
            "FOREBET_MISSING_LINE",
            "A Forebet kártya/szöglet/ou25 sorából hiányzik a vonal (nem használható).",
            missing_line_count,
            &mut missing_line_samples,
        );
    }

    let odds = sqlx::query_as::<_, OddsRow>(
        "SELECT q.match_id, s.code AS source, q.phase, q.market, q.outcome,
                q.line::double precision AS line, snap.captured_at
         FROM fact.odds_quote q
         JOIN ops.source s ON s.id = q.source_id
         JOIN core.match m ON m.id = q.match_id
         LEFT JOIN fact.odds_snapshot snap
           ON snap.match_id = q.match_id AND snap.source_id = q.source_id
         WHERE (m.kickoff_at AT TIME ZONE 'Europe/Budapest')::date = $1
           AND q.price > 1.0",
    )
    .bind(date)
    .fetch_all(pool)
    .await
    .context("odds auditja")?;

    let mut odds_quotes: HashMap<String, i64> = HashMap::new();
    let mut coherent: HashMap<(Uuid, String), Vec<&OddsRow>> = HashMap::new();
    for row in &odds {
        let family = family_of(&row.market);
        *odds_quotes.entry(family.to_string()).or_default() += 1;
        coherent
            .entry((row.match_id, family.to_string()))
            .or_default()
            .push(row);
    }
    let mut odds_coherent_matches: HashMap<String, std::collections::HashSet<Uuid>> =
        HashMap::new();
    for ((match_id, family), rows) in coherent {
        let required: &[&str] = match family.as_str() {
            "1x2" | "ht_1x2" => &["home", "draw", "away"],
            "dc" => &["home_draw", "home_away", "draw_away"],
            "dnb" => &["home", "away"],
            "btts" | "home_clean_sheet" | "away_clean_sheet" => &["yes", "no"],
            "odd_even" => &["odd", "even"],
            "ou" | "cards" | "corners" => &["over", "under"],
            _ => &[],
        };
        if required.is_empty() {
            continue;
        }
        let line = rows[0].line;
        let mut groups: HashMap<(String, String, Option<i64>), Vec<&OddsRow>> = HashMap::new();
        for point in rows {
            let ts = point.captured_at.map(|d| d.timestamp_millis());
            groups
                .entry((point.source.clone(), point.phase.clone(), ts))
                .or_default()
                .push(point);
        }
        let ok = groups.values().any(|group| {
            required.iter().all(|outcome| {
                group.iter().any(|p| {
                    p.outcome == *outcome
                        && (family != "ou" && family != "cards" && family != "corners"
                            || (p.line * 10.0).round() == (line * 10.0).round())
                })
            })
        });
        if ok {
            odds_coherent_matches
                .entry(family)
                .or_default()
                .insert(match_id);
        }
    }
    if odds_quotes.get("cards").copied().unwrap_or(0) == 0
        && odds_quotes.get("corners").copied().unwrap_or(0) == 0
    {
        push_issue(
            &mut issues,
            "warning",
            "odds",
            "cards/corners",
            "ODDS_MISSING_FOR_COUNT_MARKETS",
            "Nincs odds-forrás kártya/szöglet piacokra; a fair piaci % és odds cella „–”.",
            0,
            &mut Vec::new(),
        );
    }

    // Lezárt meccsek Forebet `hit` ellenőrzése az elmúlt 7 napban (a dátumig).
    let finished = sqlx::query_as::<_, FinishedRow>(
        "SELECT m.id AS match_id, r.home_ft::int, r.away_ft::int,
                s.home_corners, s.away_corners, s.home_yellow, s.away_yellow,
                s.home_red, s.away_red, mi.forebet
         FROM core.match m
         JOIN core.match_result r ON r.match_id = m.id AND r.validity = 'valid'
         JOIN fact.match_insight mi ON mi.match_id = m.id AND mi.forebet IS NOT NULL
         LEFT JOIN LATERAL (
             SELECT ms.home_corners, ms.away_corners, ms.home_yellow, ms.away_yellow,
                    ms.home_red, ms.away_red
             FROM fact.match_stats ms
             JOIN ops.source src ON src.id = ms.source_id
             WHERE ms.match_id = m.id
             ORDER BY (ms.home_shots IS NOT NULL OR ms.home_corners IS NOT NULL
                       OR ms.home_yellow IS NOT NULL OR ms.home_red IS NOT NULL) DESC,
                      (src.code = 'research') DESC,
                      (src.code = 'statsinfo') DESC,
                      ms.captured_at DESC
             LIMIT 1
         ) s ON true
         WHERE m.status = 'finished'
           AND (m.kickoff_at AT TIME ZONE 'Europe/Budapest')::date BETWEEN $1 - 7 AND $1",
    )
    .bind(date)
    .fetch_all(pool)
    .await
    .context("Forebet találat-ellenőrzés")?;

    let mut hit_checked: BTreeMap<String, (i64, i64, Vec<String>)> = BTreeMap::new();
    for row in &finished {
        let Some(markets) = row.forebet.get("markets").and_then(Value::as_array) else {
            continue;
        };
        for entry in markets {
            let Some(market) = entry.get("market").and_then(Value::as_str) else {
                continue;
            };
            let Some(ok) = expected_hit(entry, row) else {
                continue;
            };
            let stat = hit_checked
                .entry(market.to_string())
                .or_insert((0, 0, Vec::new()));
            stat.0 += 1;
            if !ok {
                stat.1 += 1;
                if stat.2.len() < 5 {
                    stat.2.push(format!(
                        "{} (pick={})",
                        row.match_id,
                        entry.get("pick").and_then(Value::as_str).unwrap_or("?")
                    ));
                }
            }
        }
    }
    let mut hit_checks = Vec::new();
    for (market, (checked, mismatches, examples)) in hit_checked {
        if mismatches > 0 {
            push_issue(
                &mut issues,
                "warning",
                "forebet",
                &market,
                "FOREBET_HIT_MISMATCH",
                "A rögzített Forebet hit jelző eltér a kanonikus eredménytől/statisztikától.",
                mismatches,
                &mut examples.clone(),
            );
        }
        hit_checks.push(HitCheckRow {
            market,
            checked,
            mismatches,
            examples,
        });
    }

    let total_matches = sqlx::query_scalar::<_, i64>(
        "SELECT count(*) FROM core.match
         WHERE (kickoff_at AT TIME ZONE 'Europe/Budapest')::date = $1",
    )
    .bind(date)
    .fetch_one(pool)
    .await?;

    let mut coverage = Vec::new();
    for family in MAIN_FAMILIES {
        coverage.push(MarketCoverageRow {
            market: family.to_string(),
            model_matches: model_matches
                .get(family)
                .map(|s| s.len() as i64)
                .unwrap_or(0),
            forebet_valid_matches: fb_valid.get(family).map(|s| s.len() as i64).unwrap_or(0),
            forebet_rejected_matches: fb_rejected.get(family).map(|s| s.len() as i64).unwrap_or(0),
            odds_quotes: odds_quotes.get(family).copied().unwrap_or(0),
            odds_coherent_matches: odds_coherent_matches
                .get(family)
                .map(|s| s.len() as i64)
                .unwrap_or(0),
        });
    }

    let error_count = issues.iter().filter(|i| i.severity == "error").count() as i64;
    let warning_count = issues.iter().filter(|i| i.severity == "warning").count() as i64;
    Ok(MarketValidationReport {
        date,
        generated_at: Utc::now(),
        timezone: REPORT_TIMEZONE.into(),
        total_matches,
        coverage,
        hit_checks,
        issues,
        error_count,
        warning_count,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn probability_sum_rules_follow_market_semantics() {
        assert_eq!(check_probability_group("1x2", &[0.4, 0.3, 0.3]), None);
        assert_eq!(check_probability_group("ou", &[0.6, 0.4]), None);
        assert_eq!(
            check_probability_group("dc", &[0.6, 0.7, 0.7]),
            None,
            "dupla esély összege 2.0"
        );
        assert_eq!(
            check_probability_group("dc", &[0.6, 0.4, 0.4]),
            Some("MODEL_SUM_MISMATCH")
        );
        assert_eq!(
            check_probability_group("1x2", &[0.9, 0.3, -0.2]),
            Some("MODEL_PROBABILITY_RANGE")
        );
        assert_eq!(check_probability_group("corners", &[0.65, 0.35]), None);
    }

    #[test]
    fn forebet_hit_check_uses_canonical_corners_and_cards() {
        let row = FinishedRow {
            match_id: Uuid::nil(),
            home_ft: 2,
            away_ft: 1,
            home_corners: Some(5),
            away_corners: Some(4),
            home_yellow: Some(2),
            away_yellow: Some(2),
            home_red: Some(0),
            away_red: Some(0),
            forebet: Value::Null,
        };
        let corners_over =
            serde_json::json!({"market":"corners","line":9.5,"pick":"Over","hit":true});
        assert_eq!(
            expected_hit(&corners_over, &row),
            Some(false),
            "9 szöglet nem >9.5: a hit=true ellentmondás"
        );
        let corners_under =
            serde_json::json!({"market":"corners","line":9.5,"pick":"Under","hit":true});
        assert_eq!(
            expected_hit(&corners_under, &row),
            Some(true),
            "9 szöglet <=9.5, a hit=true helyes"
        );
        let cards_over = serde_json::json!({"market":"cards","line":3.5,"pick":"Over","hit":true});
        assert_eq!(expected_hit(&cards_over, &row), Some(true));
        let one = serde_json::json!({"market":"1x2","pick":"1","hit":true});
        assert_eq!(expected_hit(&one, &row), Some(true));
    }
}
