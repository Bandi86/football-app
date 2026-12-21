//! A research detail JSON gazdag szekcióinak olvasása.
//!
//! A meglévő `research.rs` csak odds/events/team_statisticset dolgoz fel; ez a
//! modul a preview-t, predikciót, H2H-streaket, tabellát, szezonstatisztikát,
//! sérüléseket, fan-pollt, teljes odds-piacokat és stadion-részleteket
//! gyűjti egy `match_insight` observation payloadjába.
//!
//! Séma-drift-tűrő: ismeretlen mezők ignorálva, hiány → None. A számított
//! blokkok (`generated`, `verified`, `model`, `note`) változatlanul átmennek —
//! a kliens ezeket kötelezően jelöli.

use serde_json::{Map, Value};

/// A szekciók nevei a payloadban és a DB oszlopokban.
pub const SECTIONS: [&str; 11] = [
    "preview_hu",
    "prediction",
    "h2h_streaks",
    "standings",
    "season_stats",
    "injuries",
    "fan_poll",
    "odds_markets",
    "venue_details",
    "match_report_hu",
    "forebet",
];

fn non_empty(value: Option<Value>) -> Option<Value> {
    match value {
        Some(Value::Null) => None,
        Some(Value::Object(map)) if map.is_empty() => None,
        Some(Value::Array(items)) if items.is_empty() => None,
        other => other,
    }
}

/// Csak akkor ad observationt, ha van legalább egy nem üres szekció.
pub fn insight_payload(doc: &Value) -> Option<Value> {
    let mut out = Map::new();
    let odds = doc.get("odds");
    let venue = doc.get("match").and_then(|m| m.get("venue"));

    let values: [Option<Value>; 11] = [
        non_empty(doc.get("preview_hu").cloned()),
        non_empty(doc.get("prediction").cloned()),
        non_empty(
            doc.get("head_to_head")
                .and_then(|h| h.get("streaks"))
                .cloned(),
        ),
        non_empty(doc.get("standings").cloned()),
        non_empty(doc.get("season_statistics").cloned()),
        non_empty(doc.get("injuries").cloned()),
        non_empty(doc.get("fan_poll").cloned()),
        non_empty(odds.map(|o| {
            let mut markets = Map::new();
            for key in [
                "markets_raw",
                "by_bookmaker",
                "markets_source",
                "observed_at",
            ] {
                if let Some(value) = o.get(key).cloned() {
                    markets.insert(key.to_string(), value);
                }
            }
            Value::Object(markets)
        })),
        non_empty(venue.cloned()),
        non_empty(doc.get("match_report_hu").cloned()),
        non_empty(doc.get("forebet").cloned()),
    ];

    let mut has_section = false;
    for (key, value) in SECTIONS.iter().zip(values) {
        if let Some(value) = value {
            out.insert((*key).to_string(), value);
            has_section = true;
        }
    }
    if !has_section {
        return None;
    }
    // A research detail saját generálási ideje — ez a pontos as-of, nem a
    // napi envelope ideje. Hiány esetén a canonicalize a nap idejét használja.
    if let Some(generated) = doc.get("meta").and_then(|m| m.get("generated_at")).cloned() {
        out.insert("captured_at".to_string(), generated);
    }
    Some(Value::Object(out))
}

/// A research detailben ténylegesen szereplő, http(s) URL-ek.
/// Ismeretlen mezők és nem URL értékek kimaradnak; az azonos URL nem duplikálódik.
pub fn link_payload(doc: &Value) -> Option<Value> {
    use std::collections::HashSet;

    fn push(
        links: &mut Vec<Value>,
        seen: &mut HashSet<String>,
        kind: &str,
        label: &str,
        value: Option<&str>,
    ) {
        let Some(url) = value else { return };
        if !(url.starts_with("https://") || url.starts_with("http://")) {
            return;
        }
        if !seen.insert(url.to_string()) {
            return;
        }
        links.push(serde_json::json!({
            "kind": kind,
            "label": label,
            "url": url,
        }));
    }

    let mut seen = HashSet::new();
    let mut links = Vec::new();
    let match_obj = doc.get("match");
    push(
        &mut links,
        &mut seen,
        "source",
        "Meccs forrása",
        match_obj
            .and_then(|m| m.get("links"))
            .and_then(|l| l.get("source"))
            .and_then(Value::as_str),
    );
    if let Some(items) = match_obj
        .and_then(|m| m.get("source_urls"))
        .and_then(Value::as_array)
    {
        for item in items {
            let kind = match item.get("section").and_then(Value::as_str) {
                Some("standings") => "standing",
                Some("weather") => "weather",
                _ => "other",
            };
            let source = item
                .get("source")
                .and_then(Value::as_str)
                .unwrap_or("forrás");
            push(
                &mut links,
                &mut seen,
                kind,
                &format!("Forrás: {source}"),
                item.get("url").and_then(Value::as_str),
            );
        }
    }
    push(
        &mut links,
        &mut seen,
        "reference",
        "Hivatkozás",
        doc.get("links")
            .and_then(|l| l.get("reference"))
            .and_then(Value::as_str),
    );
    push(
        &mut links,
        &mut seen,
        "standing",
        "Tabella forrása",
        doc.get("standings")
            .and_then(|s| s.get("url"))
            .and_then(Value::as_str),
    );
    push(
        &mut links,
        &mut seen,
        "source",
        "Forebet",
        doc.get("forebet")
            .and_then(|f| f.get("source_url"))
            .and_then(Value::as_str),
    );
    if links.is_empty() {
        return None;
    }
    if let Some(generated) = doc
        .get("meta")
        .and_then(|m| m.get("generated_at"))
        .and_then(Value::as_str)
    {
        for link in &mut links {
            if let Some(map) = link.as_object_mut() {
                map.insert(
                    "captured_at".to_string(),
                    Value::String(generated.to_string()),
                );
            }
        }
    }
    Some(Value::Array(links))
}

/// Egy research team_statistics dokumentum osszes numerikus csapat-metrikaja
/// (side, stat_key, value). Az ESPN oldalankenti lista es a FotMob csoportos
/// alak is tamogatott; a nem numerikus ertekek (pl. "11/20") kimaradnak.
pub fn team_stats_rows(doc: &serde_json::Value) -> Vec<(String, String, f64)> {
    fn parse_num(value: &serde_json::Value) -> Option<f64> {
        if let Some(v) = value.as_f64() {
            return v.is_finite().then_some(v);
        }
        let text = value.as_str()?.trim();
        let cleaned = text
            .strip_suffix('%')
            .unwrap_or(text)
            .trim()
            .replace(',', ".");
        if cleaned.is_empty()
            || !cleaned
                .chars()
                .all(|c| c.is_ascii_digit() || c == '.' || c == '-')
        {
            return None;
        }
        cleaned.parse::<f64>().ok().filter(|v| v.is_finite())
    }
    fn key_of(
        name: Option<&serde_json::Value>,
        label: Option<&serde_json::Value>,
    ) -> Option<String> {
        let raw = name
            .and_then(|v| v.as_str())
            .filter(|s| !s.trim().is_empty())
            .or_else(|| {
                label
                    .and_then(|v| v.as_str())
                    .filter(|s| !s.trim().is_empty())
            })?;
        let trimmed = raw.trim();
        if trimmed.is_empty() {
            return None;
        }
        Some(trimmed.to_string())
    }
    let Some(ts) = doc.get("team_statistics") else {
        return Vec::new();
    };
    let mut out = Vec::new();
    let mut seen = std::collections::HashSet::new();
    for side in ["home", "away"] {
        let Some(items) = ts.get(side).and_then(|v| v.as_array()) else {
            continue;
        };
        for item in items {
            let Some(key) = key_of(item.get("name"), item.get("label")) else {
                continue;
            };
            let Some(value) = item.get("value").and_then(parse_num) else {
                continue;
            };
            if seen.insert((side.to_string(), key.to_lowercase())) {
                out.push((side.to_string(), key, value));
            }
        }
    }
    if out.is_empty()
        && let Some(groups) = ts.get("groups").and_then(|v| v.as_array())
    {
        for group in groups {
            let Some(items) = group.get("items").and_then(|v| v.as_array()) else {
                continue;
            };
            for item in items {
                let Some(key) = key_of(item.get("key"), item.get("title")) else {
                    continue;
                };
                for side in ["home", "away"] {
                    let Some(value) = item.get(side).and_then(parse_num) else {
                        continue;
                    };
                    if seen.insert((side.to_string(), key.to_lowercase())) {
                        out.push((side.to_string(), key.clone(), value));
                    }
                }
            }
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn extracts_sections_and_preserves_generated_flags() {
        let doc = json!({
            "preview_hu": {"generated": true, "verified": false, "title": "Előnézet"},
            "prediction": {"model": "poisson_v1", "note": "not a source fact"},
            "head_to_head": {"streaks": {"home": {"no_win": 1}}},
            "injuries": [{"player_id": 1, "name": "X"}],
            "fan_poll": {"available": true, "questions": []},
            "odds": {"markets_raw": {"1X2": {"Hazai": 3.9}},
                     "by_bookmaker": {"tipplap": {"markets": {}}},
                     "markets_source": "tipplap", "observed_at": "2026-11-22T05:33:15Z"},
            "match": {"venue": {"name": "Aréna", "capacity": 8400}},
            "unknown_future_field": 42
        });
        let payload = insight_payload(&doc).unwrap();
        assert_eq!(payload["preview_hu"]["generated"], true);
        assert_eq!(payload["prediction"]["model"], "poisson_v1");
        assert_eq!(payload["odds_markets"]["markets_source"], "tipplap");
        assert_eq!(payload["venue_details"]["capacity"], 8400);
        assert!(payload.get("standings").is_none(), "hiány nem kerül be");
    }

    #[test]
    fn empty_detail_has_no_insight() {
        assert!(insight_payload(&json!({"object": "match_detail"})).is_none());
    }

    #[test]
    fn report_is_preserved_as_a_generated_section() {
        let doc = json!({
            "match_report_hu": {"title": "Riport", "text": "Leírás", "generated": true,
                                "verified": false, "source": "derived:api/v1"}
        });
        let payload = insight_payload(&doc).unwrap();
        assert_eq!(payload["match_report_hu"]["generated"], true);
        assert_eq!(payload["match_report_hu"]["verified"], false);
    }

    #[test]
    fn links_are_http_only_deduplicated_and_labelled() {
        let doc = json!({
            "match": {
                "links": {"source": "https://www.fotmob.com/match/1", "self": "/local"},
                "source_urls": [
                    {"section": "standings", "source": "fotmob", "url": "https://data.fotmob.com/tables.ext.1.fot.gz"},
                    {"section": "match", "source": "fotmob", "url": "https://www.fotmob.com/match/1"}
                ]
            },
            "links": {"reference": "https://www.thefa.com", "self": "/local"},
            "standings": {"url": "https://data.fotmob.com/tables.ext.1.fot.gz"}
        });
        let links = link_payload(&doc).unwrap();
        let items = links.as_array().unwrap();
        assert_eq!(
            items.len(),
            3,
            "a duplikátumokat és a helyi útvonalakat kihagyjuk"
        );
        assert_eq!(items[0]["kind"], "source");
        assert_eq!(items[1]["kind"], "standing");
        assert_eq!(items[2]["kind"], "reference");
        assert!(
            items
                .iter()
                .all(|item| item["url"].as_str().unwrap().starts_with("https://"))
        );
        assert!(link_payload(&json!({"links": {"reference": "/local"}})).is_none());
    }
}

#[cfg(test)]
mod forebet_tests {
    use super::{insight_payload, link_payload};
    use serde_json::json;

    #[test]
    fn forebet_section_is_preserved_and_linked() {
        let doc = json!({
            "meta": {"generated_at": "2026-12-20T20:00:00Z"},
            "forebet": {
                "match_id": "9001",
                "captured_at": "2026-12-20T18:00:00Z",
                "source_url": "https://www.forebet.com/en/football/matches/alpha-beta-9001",
                "markets": [{"market": "1x2", "pick": "1", "prob_split": [50, 30, 20]}],
                "form": {"blocks": []}
            }
        });
        let payload = insight_payload(&doc).expect("forebet szekció insight payload");
        assert_eq!(payload["forebet"]["match_id"], "9001");
        assert_eq!(payload["forebet"]["markets"][0]["pick"], "1");
        assert_eq!(payload["captured_at"], "2026-12-20T20:00:00Z");
        let links = link_payload(&doc).expect("forebet link");
        let items = links.as_array().unwrap();
        assert!(items.iter().any(|item| {
            item["kind"] == "source"
                && item["label"] == "Forebet"
                && item["url"] == "https://www.forebet.com/en/football/matches/alpha-beta-9001"
        }));
    }

    #[test]
    fn empty_forebet_is_ignored() {
        assert!(insight_payload(&json!({"forebet": {}})).is_none());
        assert!(insight_payload(&json!({"forebet": null})).is_none());
    }
}

#[cfg(test)]
mod team_stats_rows_tests {
    use super::team_stats_rows;
    use serde_json::json;

    #[test]
    fn espn_format_keeps_all_numeric_metrics_and_skips_text() {
        let doc = json!({
            "team_statistics": {
                "home": [
                    {"name": "possessionPct", "label": "Possession", "value": "60.9"},
                    {"name": "totalShots", "label": "SHOTS", "value": "20"},
                    {"name": "oddFormat", "value": "11/20"}
                ],
                "away": [
                    {"name": "possessionPct", "label": "Possession", "value": "39.1"}
                ]
            }
        });
        let rows = team_stats_rows(&doc);
        assert_eq!(rows.len(), 3);
        assert!(rows.contains(&("home".into(), "possessionPct".into(), 60.9)));
        assert!(rows.contains(&("home".into(), "totalShots".into(), 20.0)));
        assert!(rows.contains(&("away".into(), "possessionPct".into(), 39.1)));
    }

    #[test]
    fn fotmob_group_format_is_supported() {
        let doc = json!({
            "team_statistics": {"groups": [{"items": [
                {"key": "ball_possession", "title": "Ball possession", "home": "55%", "away": "45%"},
                {"key": "saves", "title": "Saves", "home": 4, "away": 2}
            ]}]}
        });
        let rows = team_stats_rows(&doc);
        assert!(rows.contains(&("home".into(), "ball_possession".into(), 55.0)));
        assert!(rows.contains(&("away".into(), "saves".into(), 2.0)));
    }
}
