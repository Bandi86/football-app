//! Research események közös leképezése (S276).
//!
//! A research két alakban hordozza ugyanazt a meccs-idővonalat:
//!
//! - `events[]` — a `matches/**/*.json` exporter formátuma; a régi ESPN-export
//!   csak gólokat ír, és a `type` mezőt `null`-ra hagyja (innen a hiányzó
//!   gólszerzők a részletezőben);
//! - `keyEvents[]` — a nyers ESPN detail JSON teljes eseménylistája
//!   (gólok, lapok, cserék).
//!
//! Mindkettőt a `match_events` observation kanonikus payloadjára képezzük,
//! amit a `canonicalize` a `fact.match_incidents` táblába ír. A hiányzó
//! típusú, játékost tartalmazó sor **csak** gól lehet: a régi exporter ezt a
//! formátumot használta, és a sor minden mezője (minute/player/player_id/team)
//! a gólszerzőt írja le. Cserénél és kártyánál a forrás mindig ad `type`-ot,
//! tehát nincs félrevezető következtetés.

use serde_json::{Value, json};

/// Egy research detail-dokumentum összes eseménye, kanonikus payloadként.
pub fn detail_incidents(doc: &Value) -> Vec<Value> {
    if let Some(events) = doc.get("events").and_then(Value::as_array) {
        let out: Vec<Value> = events.iter().filter_map(event_payload).collect();
        if !out.is_empty() {
            return out;
        }
    }
    if let Some(events) = doc.get("keyEvents").and_then(Value::as_array) {
        let sides = side_map(doc);
        return events
            .iter()
            .filter_map(|event| key_event_payload(event, &sides))
            .collect();
    }
    Vec::new()
}

fn text(value: Option<&Value>) -> Option<String> {
    value
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
}

/// "assist by Marcus Kirchheiner" → "Marcus Kirchheiner"; más forma változatlan.
fn assist_name(value: Option<&Value>) -> Option<String> {
    let raw = text(value)?;
    match raw.strip_prefix("assist by ") {
        Some(name) => {
            let name = name.trim();
            (!name.is_empty()).then(|| name.to_owned())
        }
        None => Some(raw),
    }
}

fn int(value: Option<&Value>) -> Option<i32> {
    value
        .and_then(Value::as_i64)
        .and_then(|v| i32::try_from(v).ok())
}

/// `events[]` (fotmob / régi ESPN exporter) → kanonikus esemény.
fn event_payload(event: &Value) -> Option<Value> {
    let explicit = text(event.get("type"));
    let player = text(event.get("player"));
    let player_id = text(event.get("player_id"));
    // A régi ESPN exporter minden eseménye gól, de a típust nullra hagyja.
    let incident_type = explicit.or_else(|| {
        // Csak akkor következtetünk gólra, ha van perc ÉS játékos: a
        // NULL típusú, perc nélküli „ghost” sor nem esemény.
        if int(event.get("minute")).is_some() && (player.is_some() || player_id.is_some()) {
            Some("Goal".to_owned())
        } else {
            None
        }
    })?;
    let flag_detail = |flag: &str, label: &str| -> Option<String> {
        event
            .get(flag)
            .and_then(Value::as_bool)
            .unwrap_or(false)
            .then(|| label.to_owned())
    };
    let side = text(event.get("team")).filter(|s| s == "home" || s == "away");
    let detail = text(event.get("detail"))
        .or_else(|| flag_detail("own_goal", "Own goal"))
        .or_else(|| flag_detail("penalty", "Penalty"));
    let (player_name, related_name, player_source_id, related_source_id) =
        match incident_type.as_str() {
            "Substitution" => (
                text(event.get("player_in")).or_else(|| player.clone()),
                text(event.get("player_out")),
                text(event.get("player_in_id")).or_else(|| player_id.clone()),
                text(event.get("player_out_id")),
            ),
            "Goal" => (player, assist_name(event.get("assist")), player_id, None),
            _ => (player, None, player_id, None),
        };
    let (home, away) = match event.get("score_after").and_then(Value::as_array) {
        Some(values) if values.len() >= 2 => (int(values.first()), int(values.get(1))),
        _ => (None, None),
    };
    Some(json!({
        "minute": int(event.get("minute")),
        "incident_type": incident_type,
        "side": side,
        "player_name": player_name,
        "related_player_name": related_name,
        "player_source_id": player_source_id,
        "related_player_source_id": related_source_id,
        "detail": detail,
        "score_after_home": home,
        "score_after_away": away,
    }))
}

/// ESPN `header.competitions[].competitors[]` → (source team id, home/away).
fn side_map(doc: &Value) -> std::collections::HashMap<String, String> {
    let mut sides = std::collections::HashMap::new();
    let Some(competitions) = doc
        .get("header")
        .and_then(|h| h.get("competitions"))
        .and_then(Value::as_array)
    else {
        return sides;
    };
    for competition in competitions {
        let Some(competitors) = competition.get("competitors").and_then(Value::as_array) else {
            continue;
        };
        for competitor in competitors {
            let Some(id) = text(competitor.get("id")) else {
                continue;
            };
            if let Some(side) = text(competitor.get("homeAway")) {
                sides.insert(id, side);
            }
        }
    }
    sides
}

/// `keyEvents[]` (nyers ESPN detail) → kanonikus esemény.
fn key_event_payload(
    event: &Value,
    sides: &std::collections::HashMap<String, String>,
) -> Option<Value> {
    let kind = text(event.get("type").and_then(|t| t.get("text")))?;
    let lower = kind.to_ascii_lowercase();
    let (incident_type, detail) = if lower.contains("goal") || kind == "Penalty - Scored" {
        ("Goal", Some(kind.clone()))
    } else if lower.contains("penalty")
        && (lower.contains("missed") || lower.contains("saved") || lower.contains("woodwork"))
    {
        ("MissedPenalty", Some(kind.clone()))
    } else if lower == "yellow card" || lower == "red card" {
        ("Card", Some(kind.clone()))
    } else if lower == "substitution" {
        ("Substitution", Some(kind.clone()))
    } else {
        // Kickoff, Halftime, Start/End Delay stb. nem játékosesemény; a
        // kanonikus idővonal nem ígér ilyet.
        return None;
    };
    let participants = event.get("participants").and_then(Value::as_array);
    let athlete = |index: usize| -> (Option<String>, Option<String>) {
        let Some(participant) = participants.and_then(|p| p.get(index)) else {
            return (None, None);
        };
        let athlete = participant.get("athlete");
        (
            text(athlete.and_then(|a| a.get("displayName"))),
            text(athlete.and_then(|a| a.get("id"))),
        )
    };
    let (first_name, first_id) = athlete(0);
    let (second_name, second_id) = athlete(1);
    let (player_name, related_name, player_source_id, related_source_id) =
        if incident_type == "Substitution" {
            (first_name, second_name, first_id, second_id)
        } else {
            (first_name, None, first_id, None)
        };
    let side =
        text(event.get("team").and_then(|t| t.get("id"))).and_then(|id| sides.get(&id).cloned());
    let minute = text(event.get("clock").and_then(|c| c.get("displayValue")))
        .map(|value| {
            // ESPN írja a hosszabbítást "90'+5'" alakban: a perc a két
            // tag összege (95), nem csak a második tag (5).
            value
                .replace('\'', "")
                .split('+')
                .filter_map(|part| part.trim().parse::<i32>().ok())
                .sum::<i32>()
        })
        .filter(|value| *value > 0);
    Some(json!({
        "minute": minute,
        "incident_type": incident_type,
        "side": side,
        "player_name": player_name,
        "related_player_name": related_name,
        "player_source_id": player_source_id,
        "related_player_source_id": related_source_id,
        "detail": detail,
        "score_after_home": null,
        "score_after_away": null,
    }))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn null_typed_espn_goal_becomes_a_goal_with_stable_player_id() {
        let doc: Value = serde_json::from_str(
            r#"{"id":"espn:401882293","events":[
                {"minute":5,"type":null,"team":"away","player":"Borja Vázquez","player_id":"384598","detail":null}
            ]}"#,
        )
        .unwrap();
        let incidents = detail_incidents(&doc);
        assert_eq!(incidents.len(), 1);
        assert_eq!(incidents[0]["incident_type"], "Goal");
        assert_eq!(incidents[0]["minute"], 5);
        assert_eq!(incidents[0]["side"], "away");
        assert_eq!(incidents[0]["player_source_id"], "384598");
        assert_eq!(incidents[0]["related_player_name"], Value::Null);
    }

    #[test]
    fn typed_fotmob_events_keep_substitution_player_ids() {
        let doc: Value = serde_json::from_str(
            r#"{"events":[
                {"minute":46,"type":"Substitution","team":"home",
                 "player":"Ihab Goudani","player_in":"Andrej Vasovic","player_out":"Ihab Goudani",
                 "player_id":"2035207","player_in_id":"2323116","player_out_id":"1698721"}
            ]}"#,
        )
        .unwrap();
        let incidents = detail_incidents(&doc);
        assert_eq!(incidents[0]["player_source_id"], "2323116");
        assert_eq!(incidents[0]["related_player_source_id"], "1698721");
    }

    #[test]
    fn espn_key_events_cover_goals_cards_and_substitutions() {
        let doc: Value = serde_json::from_str(
            r#"{"uid":"espn:1","header":{"competitions":[{"competitors":[
                {"id":"100","homeAway":"home"},{"id":"200","homeAway":"away"}
            ]}]},"keyEvents":[
                {"type":{"text":"Goal"},"team":{"id":"200"},"clock":{"displayValue":"5'"},
                 "participants":[{"athlete":{"id":"11","displayName":"Scorer"}}]},
                {"type":{"text":"Own Goal"},"team":{"id":"100"},"clock":{"displayValue":"23'"},
                 "participants":[{"athlete":{"id":"12","displayName":"Own scorer"}}]},
                {"type":{"text":"Yellow Card"},"team":{"id":"100"},"clock":{"displayValue":"25'"},
                 "participants":[{"athlete":{"id":"13","displayName":"Booked"}}]},
                {"type":{"text":"Substitution"},"team":{"id":"100"},"clock":{"displayValue":"65'"},
                 "participants":[{"athlete":{"id":"14","displayName":"In"}},
                                 {"athlete":{"id":"15","displayName":"Out"}}]},
                {"type":{"text":"Start 2nd Half"},"clock":{"displayValue":"45'"}},
                {"type":{"text":"Penalty - Missed"},"team":{"id":"200"},
                 "clock":{"displayValue":"71'"},
                 "participants":[{"athlete":{"id":"16","displayName":"Missed"}}]}
            ]}"#,
        )
        .unwrap();
        let incidents = detail_incidents(&doc);
        assert_eq!(incidents.len(), 5);
        assert_eq!(incidents[0]["incident_type"], "Goal");
        assert_eq!(incidents[0]["side"], "away");
        assert_eq!(incidents[0]["player_source_id"], "11");
        assert_eq!(incidents[1]["detail"], "Own Goal");
        assert_eq!(incidents[2]["incident_type"], "Card");
        assert_eq!(incidents[3]["related_player_source_id"], "15");
        assert_eq!(incidents[4]["incident_type"], "MissedPenalty");
    }

    #[test]
    fn added_time_display_value_sums_both_parts() {
        let doc: Value = serde_json::from_str(
            r#"{"keyEvents":[{"type":{"text":"Goal"},
                "clock":{"displayValue":"90'+5'"},
                "participants":[{"athlete":{"id":"9","displayName":"Late"}}]}]}"#,
        )
        .unwrap();
        let incidents = detail_incidents(&doc);
        assert_eq!(incidents[0]["minute"], 95);
        assert_eq!(incidents[0]["score_after_home"], Value::Null);
        assert_eq!(incidents[0]["player_source_id"], "9");
    }
}
