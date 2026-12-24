//! Offline odds-visszatöltés a research LiveScore/Forebet detail fájljaiból.
//!
//! A napi envelope `detail:<uid>` jobjai csak az envelope meccseire futnak;
//! a külön `livescore-fixtures` / `forebet` feedből származó `_ls` / `_fb`
//! detail fájlok `odds.markets` szótárblokkja ezért eddig nem jutott el a
//! `fact.odds_quote` kanonikus piaci táblába, noha a meccsek stabil
//! `identity.source_entity_ref`-fel rendelkeznek. A modul kizárólag ezt a
//! szakadást pótolja, determinisztikus ref-kötéssel, nincs név-alapú
//! találgatás. Alapból dry-run; `--apply` esetén napi tranzakció + audit.

use std::path::{Path, PathBuf};

use anyhow::{Context, Result};
use chrono::{DateTime, Datelike, NaiveDate, Utc};
use serde_json::Value;
use sqlx::PgPool;
use uuid::Uuid;

#[derive(Debug, Clone, PartialEq)]
pub struct MarketQuote {
    pub market: String,
    pub outcome: String,
    pub line: f64,
    pub price: f64,
}

/// A `_ls` / `_fb` detail fájl `odds.markets` szótárának kanonikus
/// `fact.odds_quote` sorokká alakítása. Csak a 7 kanonikus piacot engedi át;
/// ismeretlen piac vagy érvénytelen ár csendben kimarad (nem találgatunk).
pub fn parse_market_quotes(doc: &Value) -> Vec<MarketQuote> {
    let Some(markets) = doc
        .get("odds")
        .and_then(|o| o.get("markets"))
        .and_then(Value::as_object)
    else {
        return Vec::new();
    };
    let mut out = Vec::new();
    for (raw_market, outcomes) in markets {
        let Some(map) = outcomes.as_object() else {
            continue;
        };
        let upper = raw_market.trim().to_ascii_uppercase();
        let (market, line) = if upper == "1X2" {
            ("1x2", 0.0)
        } else if upper == "BTTS" {
            ("btts", 0.0)
        } else if upper == "DC" {
            ("dc", 0.0)
        } else if let Some(rest) = upper.strip_prefix("OU") {
            let Ok(line) = rest.trim().parse::<f64>() else {
                continue;
            };
            if line <= 0.0 || !line.is_finite() {
                continue;
            }
            ("ou", line)
        } else {
            continue;
        };
        for (raw_outcome, raw_price) in map {
            let outcome = match (market, raw_outcome.trim().to_ascii_uppercase().as_str()) {
                ("1x2", "HOME") => "home",
                ("1x2", "DRAW") => "draw",
                ("1x2", "AWAY") => "away",
                ("btts", "YES") => "yes",
                ("btts", "NO") => "no",
                ("dc", "HD") | ("dc", "HOME_DRAW") => "home_draw",
                ("dc", "HA") | ("dc", "HOME_AWAY") => "home_away",
                ("dc", "DA") | ("dc", "DRAW_AWAY") => "draw_away",
                ("ou", "OVER") => "over",
                ("ou", "UNDER") => "under",
                _ => continue,
            };
            let Some(price) = raw_price.as_f64().filter(|v| v.is_finite() && *v > 1.0) else {
                continue;
            };
            out.push(MarketQuote {
                market: market.to_string(),
                outcome: outcome.to_string(),
                line,
                price,
            });
        }
    }
    out
}

fn is_ls_fb_file(name: &str) -> bool {
    Path::new(name).extension().and_then(|e| e.to_str()) == Some("json")
        && (name.contains("_ls") || name.contains("_fb"))
}

fn bookmaker(name: &str) -> Option<&'static str> {
    if name.contains("_ls") {
        Some("LiveScore")
    } else if name.contains("_fb") {
        Some("Forebet")
    } else {
        None
    }
}

fn day_dir(api_root: &Path, date: NaiveDate) -> PathBuf {
    api_root
        .join("matches")
        .join(format!("{:04}", date.year()))
        .join(format!("{:02}", date.month()))
        .join(format!("{:02}", date.day()))
}

fn captured_at(doc: &Value, path: &Path) -> DateTime<Utc> {
    doc.get("meta")
        .and_then(|m| m.get("generated_at"))
        .and_then(Value::as_str)
        .and_then(|s| DateTime::parse_from_rfc3339(s).ok())
        .map(|d| d.with_timezone(&Utc))
        .or_else(|| {
            std::fs::metadata(path)
                .ok()
                .and_then(|m| m.modified().ok())
                .map(DateTime::<Utc>::from)
        })
        .unwrap_or_else(Utc::now)
}

#[derive(Debug, Default)]
pub struct OddsImportReport {
    pub files: usize,
    pub matches: usize,
    pub quotes: usize,
    pub written: usize,
    pub skipped: Vec<String>,
    pub applied: bool,
}

pub async fn run(
    pool: &PgPool,
    api_root: &Path,
    from: NaiveDate,
    to: NaiveDate,
    apply: bool,
) -> Result<OddsImportReport> {
    let source_id: Uuid = sqlx::query_scalar("SELECT id FROM ops.source WHERE code='research'")
        .fetch_one(pool)
        .await
        .context("research forrás hiányzik")?;
    let mut report = OddsImportReport {
        applied: apply,
        ..Default::default()
    };
    let mut date = from;
    loop {
        let dir = day_dir(api_root, date);
        let mut files: Vec<PathBuf> = std::fs::read_dir(&dir)
            .into_iter()
            .flatten()
            .filter_map(|entry| entry.ok().map(|e| e.path()))
            .filter(|p| {
                p.file_name()
                    .and_then(|n| n.to_str())
                    .is_some_and(is_ls_fb_file)
            })
            .collect();
        files.sort();
        let mut tx = if apply {
            Some(pool.begin().await.context("napi tranzakció indítása")?)
        } else {
            None
        };
        for path in files {
            let bytes = std::fs::read(&path)
                .with_context(|| format!("detail olvasása: {}", path.display()))?;
            let doc: Value = serde_json::from_slice(&bytes)
                .with_context(|| format!("{} JSON", path.display()))?;
            report.files += 1;
            let name = path.file_name().and_then(|n| n.to_str()).unwrap_or("");
            let Some(bm) = bookmaker(name) else {
                continue;
            };
            let Some(uid) = doc.get("id").and_then(Value::as_str) else {
                report.skipped.push(format!("{name}: nincs id"));
                continue;
            };
            let quotes = parse_market_quotes(&doc);
            if quotes.is_empty() {
                report
                    .skipped
                    .push(format!("{uid}: nincs kanonikus markets blokk"));
                continue;
            }
            let match_id: Option<Uuid> = sqlx::query_scalar(
                "SELECT entity_id FROM identity.source_entity_ref
                  WHERE source_id=$1 AND entity_kind='match' AND source_entity_id=$2 LIMIT 1",
            )
            .bind(source_id)
            .bind(uid)
            .fetch_optional(pool)
            .await?;
            let Some(match_id) = match_id else {
                report
                    .skipped
                    .push(format!("{uid}: nincs kanonikus meccs-ref"));
                continue;
            };
            let captured = captured_at(&doc, &path);
            let phase = if doc
                .get("odds")
                .and_then(|o| o.get("phase"))
                .and_then(Value::as_str)
                .is_some_and(|p| p.eq_ignore_ascii_case("opening"))
            {
                "opening"
            } else {
                "closing"
            };
            report.matches += 1;
            report.quotes += quotes.len();
            if let Some(tx) = tx.as_mut() {
                sqlx::query(
                    "INSERT INTO fact.odds_snapshot (match_id, source_id, captured_at, market_count, trust_state)
                     VALUES ($1, $2, $3, 0, 'provisional')
                     ON CONFLICT (match_id, source_id) DO UPDATE
                       SET captured_at = GREATEST(fact.odds_snapshot.captured_at, EXCLUDED.captured_at)",
                )
                .bind(match_id)
                .bind(source_id)
                .bind(captured)
                .execute(&mut **tx)
                .await?;
                for q in &quotes {
                    sqlx::query(
                        "INSERT INTO fact.odds_quote
                           (match_id, source_id, bookmaker, market, outcome, line, phase, price)
                         VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
                         ON CONFLICT (match_id, source_id, bookmaker, market, outcome, line, phase)
                         DO UPDATE SET price = EXCLUDED.price",
                    )
                    .bind(match_id)
                    .bind(source_id)
                    .bind(bm)
                    .bind(&q.market)
                    .bind(&q.outcome)
                    .bind(q.line)
                    .bind(phase)
                    .bind(q.price)
                    .execute(&mut **tx)
                    .await?;
                }
                sqlx::query(
                    "UPDATE fact.odds_snapshot
                        SET market_count = (SELECT count(DISTINCT market) FROM fact.odds_quote
                                             WHERE match_id=$1 AND source_id=$2)
                      WHERE match_id=$1 AND source_id=$2",
                )
                .bind(match_id)
                .bind(source_id)
                .execute(&mut **tx)
                .await?;
                sqlx::query(
                    "INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
                     VALUES (gen_random_uuid(), 'cli', 'research_odds_import', 'match', $1,
                             jsonb_build_object(
                               'policy', 'research-odds-import-2026-12-24',
                               'source_ref', $2,
                               'bookmaker', $3,
                               'quotes', $4::int,
                               'captured_at', $5::timestamptz,
                               'file', $6),
                             now())",
                )
                .bind(match_id)
                .bind(uid)
                .bind(bm)
                .bind(quotes.len() as i32)
                .bind(captured)
                .bind(name)
                .execute(&mut **tx)
                .await?;
                report.written += 1;
            }
        }
        if let Some(tx) = tx {
            tx.commit().await.context("napi tranzakció commit")?;
        }
        if date == to {
            break;
        }
        let Some(next) = date.succ_opt() else { break };
        date = next;
    }
    Ok(report)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn parses_livescore_market_dict_into_canonical_quotes() {
        let doc = json!({
            "odds": {
                "phase": "closing",
                "markets": {
                    "1X2": {"home": 2.02, "draw": 2.76, "away": 3.4},
                    "BTTS": {"yes": 2.11, "no": 1.57},
                    "DC": {"HD": 1.2, "HA": 1.29, "DA": 1.45},
                    "OU2.5": {"under": 1.45, "over": 2.38},
                    "UNKNOWN": {"x": 2.0}
                }
            }
        });
        let quotes = parse_market_quotes(&doc);
        assert_eq!(quotes.len(), 10);
        assert!(quotes.contains(&MarketQuote {
            market: "1x2".into(),
            outcome: "home".into(),
            line: 0.0,
            price: 2.02
        }));
        assert!(quotes.contains(&MarketQuote {
            market: "btts".into(),
            outcome: "yes".into(),
            line: 0.0,
            price: 2.11
        }));
        assert!(quotes.contains(&MarketQuote {
            market: "dc".into(),
            outcome: "home_draw".into(),
            line: 0.0,
            price: 1.2
        }));
        assert!(quotes.contains(&MarketQuote {
            market: "ou".into(),
            outcome: "over".into(),
            line: 2.5,
            price: 2.38
        }));
    }

    #[test]
    fn skips_non_ls_fb_files_and_invalid_prices() {
        assert!(is_ls_fb_file(
            "2026-12-20_vizela-vs-penafiel_ls1816810.json"
        ));
        assert!(is_ls_fb_file("2026-12-21_al-jeel_fb2567849.json"));
        assert!(!is_ls_fb_file("2026-12-20_as-real_espn401932578.json"));
        let doc = json!({"odds": {"markets": {"1X2": {"home": 1.0, "draw": 3.2}}}});
        assert_eq!(parse_market_quotes(&doc).len(), 1);
    }
}
