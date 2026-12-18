//! statsinfo.co API parser — statisztika-forrás (2026-12-17).
//!
//! A forrás GYŰJTÉS-IDŐPONTJÁBAN (ez az egyetlen célja): `feed/1/{nap}/`
//! (napi meccslista) + `game/1/{id}/` (részletes meccs). Csak OLVASÓ
//! enrichment: nem hoz létre kanonikus meccset/csapatot/versenyt, csak a
//! MÁR LÉTEZŐ kanonikus meccshez linkelt `fact` statisztikát.
//!
//! A forrás JSON-ja stabil struktúra, de a `pstats` fix oszlopsorrendű
//! tömbben jön, ezért itt NEM parse-oljuk (Fázis 2). A `stats` kulcsai
//! emberi nevek (`xG`, `Shots`, `Ball Possession (%)` …) — a mapping a
//! `stat_key` canonicalizálásnál történik (`team_metrics::canonical_stat`).
//!
//! A hálózat itt NINCS: a parser csak a letöltött JSON-ból dolgozik, a
//! letöltést a `footballctl statsinfo-import` végzi (külön modul).

use std::collections::BTreeMap;

use serde::Deserialize;
use serde_json::Value;

pub const SOURCE_SLUG: &str = "statsinfo";
pub const BASE: &str = "https://d3skketn98dcjt.cloudfront.net/apiv3";

/// A `game/1/{id}/` `status` kódjai → kanonikus jelentés (a forrás
/// `_MOOSH_` szótárából). Csak a meccs „befejezett-e” kérdéshez kell.
pub fn is_finished_status(status: &str) -> bool {
    matches!(
        status,
        "FT" | "Pen" | "AET" | "Fin" | "Final" | "Res" | "AW"
    )
}

/// A `feed/1/{nap}/` egy meccs-sora (csak a linkeléshez szükséges mezők).
#[derive(Debug, Clone, Deserialize)]
pub struct FeedGame {
    pub id: i64,
    #[serde(rename = "dateT")]
    pub date_t: i64,
    pub side1: Option<String>,
    pub side2: Option<String>,
    #[serde(rename = "side1Id")]
    pub side1_id: Option<i64>,
    #[serde(rename = "side2Id")]
    pub side2_id: Option<i64>,
    #[serde(rename = "compId")]
    pub comp_id: Option<i64>,
    pub status: Option<String>,
    pub score1: Option<i64>,
    pub score2: Option<i64>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct FeedResponse {
    #[serde(default)]
    pub game: BTreeMap<String, FeedGame>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct FeedDoc {
    pub response: FeedResponse,
}

impl FeedDoc {
    pub fn parse(bytes: &[u8]) -> anyhow::Result<Self> {
        let doc: FeedDoc = serde_json::from_slice(bytes)?;
        Ok(doc)
    }

    /// A feed meccsei, a `game` map kulcsától függetlenül (a map kulcsa a
    /// game id stringje).
    pub fn games(&self) -> Vec<&FeedGame> {
        self.response.game.values().collect()
    }
}

/// A `game/1/{id}/` válasz egy `stats` eleme.
#[derive(Debug, Clone, Deserialize)]
pub struct StatItem {
    pub key: String,
    pub s1: Option<f64>,
    pub s2: Option<f64>,
}

/// A `game/1/{id}/` egy `events` eleme (gól/kártya/büntető).
#[derive(Debug, Clone, Deserialize)]
pub struct GameEvent {
    #[serde(rename = "type")]
    pub kind: String,
    pub side: Option<i64>,
    pub min: Option<String>,
    pub ct: Option<i64>,
    pub pl: Option<String>,
    #[serde(rename = "plId")]
    pub pl_id: Option<i64>,
    pub assist: Option<AssistRef>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct AssistRef {
    pub id: Option<i64>,
    pub pl: Option<String>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct LineupPlayer {
    #[serde(rename = "plId")]
    pub pl_id: Option<i64>,
    pub pl: Option<String>,
    /// A forrás „besorolása” (152/197…); nem használjuk, csak a sor jelenlétéhez.
    #[serde(default)]
    pub cnt: Option<String>,
    pub num: Option<String>,
    pub pos: Option<String>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct Substitution {
    pub min: Option<String>,
    pub side: Option<i64>,
    #[serde(rename = "outPl")]
    pub out_pl: Option<String>,
    #[serde(rename = "outPlId")]
    pub out_pl_id: Option<i64>,
    #[serde(rename = "inPl")]
    pub in_pl: Option<String>,
    #[serde(rename = "inPlId")]
    pub in_pl_id: Option<i64>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct GameDoc {
    pub id: i64,
    #[serde(rename = "dateT")]
    pub date_t: f64,
    pub side1: Option<String>,
    pub side2: Option<String>,
    #[serde(rename = "side1Id")]
    pub side1_id: Option<i64>,
    #[serde(rename = "side2Id")]
    pub side2_id: Option<i64>,
    #[serde(rename = "compId")]
    pub comp_id: Option<i64>,
    /// A verseny neve (pl. „ENGLAND: Premier League”); a feed-ben nincs meg.
    #[serde(rename = "compName", default)]
    pub comp_name: String,
    /// A verseny országának neve (pl. „England”).
    #[serde(rename = "compCountryName", default)]
    pub comp_country_name: String,
    pub status: Option<String>,
    pub score1: Option<i64>,
    pub score2: Option<i64>,
    #[serde(rename = "rc1")]
    pub rc1: Option<i64>,
    #[serde(rename = "rc2")]
    pub rc2: Option<i64>,
    #[serde(default)]
    pub stats: Vec<StatItem>,
    #[serde(default)]
    pub events: Vec<GameEvent>,
    /// Kezdőcsapat (oldal szerint); a forrás csak a kezdő 11-et hozza.
    #[serde(default)]
    pub lu1: Vec<LineupPlayer>,
    #[serde(default)]
    pub lu2: Vec<LineupPlayer>,
    /// Cserék oldal szerint.
    #[serde(default)]
    pub sub1: Vec<Substitution>,
    #[serde(default)]
    pub sub2: Vec<Substitution>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct GameResponseWrap {
    pub response: GameDoc,
}

impl GameDoc {
    pub fn parse(bytes: &[u8]) -> anyhow::Result<Self> {
        let wrap: GameResponseWrap = serde_json::from_slice(bytes)?;
        Ok(wrap.response)
    }

    /// Egy statisztika kulcs értéke oldal szerint.
    pub fn stat(&self, key: &str) -> Option<(f64, f64)> {
        let item = self.stats.iter().find(|s| s.key == key)?;
        Some((item.s1?, item.s2?))
    }

    /// Az `xG` mező (a hiány fő célpontja).
    pub fn xg(&self) -> Option<(f64, f64)> {
        self.stat("xG")
    }

    /// A stats-ból a `fact.match_stats` kanonikus mezői (None = hiányzik).
    ///
    /// A `red` kártya a `rc1/rc2` mezőből jön (a `stats`-ban nincs rá kulcs).
    pub fn canonical_stats(&self) -> CanonicalStats {
        let shots = self.stat("Shots");
        let on_target = self.stat("Shots on Goal");
        let corners = self.stat("Corner Kicks");
        let fouls = self.stat("Fouls");
        let xg = self.xg();
        // a sárga lap a nyers `stats`-ban nincs; a collect inkább az events-ből
        // jön — itt nulla, a hívó az events-szel pontosit.
        let yellow = self.stat("Yellow Cards");
        CanonicalStats {
            home_shots: shots.map(|(h, _)| h.round() as i32),
            away_shots: shots.map(|(_, a)| a.round() as i32),
            home_shots_on_target: on_target.map(|(h, _)| h.round() as i32),
            away_shots_on_target: on_target.map(|(_, a)| a.round() as i32),
            home_corners: corners.map(|(h, _)| h.round() as i32),
            away_corners: corners.map(|(_, a)| a.round() as i32),
            home_fouls: fouls.map(|(h, _)| h.round() as i32),
            away_fouls: fouls.map(|(_, a)| a.round() as i32),
            home_yellow: yellow.map(|(h, _)| h.round() as i32),
            away_yellow: yellow.map(|(_, a)| a.round() as i32),
            home_red: self.rc1.map(|v| v as i32),
            away_red: self.rc2.map(|v| v as i32),
            home_xg: xg.map(|(h, _)| h),
            away_xg: xg.map(|(_, a)| a),
        }
    }

    /// A `stats` lista teljes key/value párjai oldalanként a
    /// `fact.match_team_stats` táblához (a `s1` → `home`, `s2` → `away`).
    pub fn team_stat_rows(&self) -> Vec<(String, String, f64)> {
        let mut rows = Vec::new();
        for stat in &self.stats {
            let key = stat.key.trim();
            if key.is_empty() {
                continue;
            }
            if let Some(v) = stat.s1
                && v.is_finite()
            {
                rows.push(("home".to_string(), key.to_string(), v));
            }
            if let Some(v) = stat.s2
                && v.is_finite()
            {
                rows.push(("away".to_string(), key.to_string(), v));
            }
        }
        rows
    }
}

/// A `fact.match_stats` kanonikus mezői (a `canonical_stats` kimenete).
#[derive(Debug, Clone, Default, PartialEq)]
pub struct CanonicalStats {
    pub home_shots: Option<i32>,
    pub away_shots: Option<i32>,
    pub home_shots_on_target: Option<i32>,
    pub away_shots_on_target: Option<i32>,
    pub home_corners: Option<i32>,
    pub away_corners: Option<i32>,
    pub home_yellow: Option<i32>,
    pub away_yellow: Option<i32>,
    pub home_red: Option<i32>,
    pub away_red: Option<i32>,
    pub home_fouls: Option<i32>,
    pub away_fouls: Option<i32>,
    pub home_xg: Option<f64>,
    pub away_xg: Option<f64>,
}

impl CanonicalStats {
    /// Van-e bármi kitölthető mező (különben nincs értelme sort írni).
    pub fn is_empty(&self) -> bool {
        self.home_shots.is_none()
            && self.away_shots.is_none()
            && self.home_xg.is_none()
            && self.away_xg.is_none()
            && self.home_corners.is_none()
            && self.away_corners.is_none()
    }
}

/// A `competition/1/` ligalista egy eleme (ország-kontextus a névhez).
#[derive(Debug, Clone, Deserialize)]
pub struct CompetitionItem {
    pub id: i64,
    pub name: String,
    #[serde(rename = "countryCode")]
    pub country_code: Option<String>,
    pub cup: Option<i64>,
    pub gender: Option<String>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct CompetitionListWrap {
    pub response: Vec<CompetitionItem>,
}

pub fn parse_competition_list(bytes: &[u8]) -> anyhow::Result<Vec<CompetitionItem>> {
    let wrap: CompetitionListWrap = serde_json::from_slice(bytes)?;
    Ok(wrap.response)
}

/// Nyers JSON → szerkezet nélküli ellenőrzés (a feed `game` map kulcsa lehet
/// szám-string; a `FeedDoc` ezt BTreeMap-ként olvassa).
pub fn validate_feed(bytes: &[u8]) -> anyhow::Result<usize> {
    let doc = FeedDoc::parse(bytes)?;
    Ok(doc.games().len())
}

/// Az események `type` → v2 `fact.match_incidents` `incident_type` mapping.
///
/// A v2 értékkészlete (a DB CHECK szerint): `Goal`, `Card`, `Substitution`,
/// `MissedPenalty`, `PenaltyShootout`, `Half`, `AddedTime`, `VAR`, `Comment`.
/// A `detail` a konkrét típust hordozza (pl. `yellow`/`red`), a `pen` a
/// büntetőt.
pub fn map_event(kind: &str) -> Option<(&'static str, Option<&'static str>)> {
    match kind {
        "goal" => Some(("Goal", None)),
        "og" => Some(("Goal", Some("own_goal"))),
        "pen" => Some(("Goal", Some("penalty"))),
        "yc" => Some(("Card", Some("yellow"))),
        "rc" => Some(("Card", Some("red"))),
        "2yc" => Some(("Card", Some("second_yellow"))),
        "sub" => Some(("Substitution", None)),
        _ => None,
    }
}

/// A `min` mező perc-parse (pl. `"90"`, `"90.4"` → 90; a hosszabbítás `"120"`).
pub fn parse_minute(raw: Option<&str>) -> Option<i32> {
    let text = raw?.trim();
    let whole = text.split('.').next().unwrap_or(text);
    whole.parse::<i32>().ok()
}

/// Az `events` → (incident_type, detail, side, minute, player, related).
pub fn normalized_events(doc: &GameDoc) -> Vec<NormalizedEvent> {
    let mut out = Vec::new();
    for ev in &doc.events {
        let Some((mapped_kind, detail)) = map_event(&ev.kind) else {
            continue;
        };
        let side = match ev.side {
            Some(1) => Some("home".to_string()),
            Some(2) => Some("away".to_string()),
            _ => None,
        };
        let mut detail = detail.map(str::to_string);
        // A `pen` esemény a kihagyott büntetőt nem különbözteti meg a `stats`-ból;
        // a gól-eredmény az esemény-sorrendből nem dönthető el biztosan, ezért
        // a `pen` marad `Goal` + `penalty` detail (a tényleges találatot a
        // végeredmény és a `goal`/`pen` események együtt adják).
        if ev.kind == "pen" && detail.is_none() {
            detail = Some("penalty".to_string());
        }
        out.push(NormalizedEvent {
            incident_type: mapped_kind.to_string(),
            detail,
            side,
            minute: parse_minute(ev.min.as_deref()),
            player_name: ev.pl.clone(),
            related_player_name: ev.assist.as_ref().and_then(|a| a.pl.clone()),
            player_source_id: ev.pl_id.map(|v| v.to_string()),
            related_player_source_id: ev.assist.as_ref().and_then(|a| a.id).map(|v| v.to_string()),
        });
    }
    out
}

#[derive(Debug, Clone, PartialEq)]
pub struct NormalizedEvent {
    pub incident_type: String,
    pub detail: Option<String>,
    pub side: Option<String>,
    pub minute: Option<i32>,
    pub player_name: Option<String>,
    pub related_player_name: Option<String>,
    pub player_source_id: Option<String>,
    pub related_player_source_id: Option<String>,
}

/// Segéd: a `game/1/{id}/` válasz `response` mezőjének kinyerése nyers
/// `serde_json::Value`-ból (a hívó néha nem tudja előre a meccs-azonosítót).
pub fn game_from_value(value: &Value) -> Option<GameDoc> {
    let response = value.get("response")?;
    serde_json::from_value(response.clone()).ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn maps_stats_into_canonical_fields() {
        let raw = r#"{"response":{"id":1,"dateT":1797278400000.0,"side1":"A","side2":"B",
            "status":"FT","score1":2,"score2":1,"rc1":0,"rc2":1,
            "stats":[{"key":"xG","s1":1.37,"s2":1.86},
                     {"key":"Shots","s1":11,"s2":21},
                     {"key":"Shots on Goal","s1":5,"s2":6},
                     {"key":"Corner Kicks","s1":5,"s2":12},
                     {"key":"Fouls","s1":14,"s2":9}],
            "events":[]}}"#;
        let game = GameDoc::parse(raw.as_bytes()).unwrap();
        let c = game.canonical_stats();
        assert_eq!(c.home_xg, Some(1.37));
        assert_eq!(c.away_xg, Some(1.86));
        assert_eq!(c.home_shots, Some(11));
        assert_eq!(c.away_shots, Some(21));
        assert_eq!(c.home_shots_on_target, Some(5));
        assert_eq!(c.home_corners, Some(5));
        assert_eq!(c.home_fouls, Some(14));
        assert_eq!(c.home_red, Some(0));
        assert_eq!(c.away_red, Some(1));
        assert_eq!(c.home_yellow, None);
    }

    #[test]
    fn missing_stats_are_none_not_zero() {
        let raw = r#"{"response":{"id":2,"dateT":0.0,"side1":"A","side2":"B","status":"-","stats":[],"events":[]}}"#;
        let game = GameDoc::parse(raw.as_bytes()).unwrap();
        let c = game.canonical_stats();
        assert!(c.is_empty());
        assert_eq!(c.home_xg, None);
        assert_eq!(c.home_shots, None);
    }

    #[test]
    fn team_stat_rows_split_sides() {
        let raw = r#"{"response":{"id":3,"dateT":0.0,"side1":"A","side2":"B","status":"FT",
            "stats":[{"key":"Throw Ins","s1":12,"s2":15},{"key":"xG","s1":1.2,"s2":0.4}],"events":[]}}"#;
        let game = GameDoc::parse(raw.as_bytes()).unwrap();
        let rows = game.team_stat_rows();
        assert_eq!(rows.len(), 4);
        assert!(rows.contains(&("home".to_string(), "Throw Ins".to_string(), 12.0)));
        assert!(rows.contains(&("away".to_string(), "xG".to_string(), 0.4)));
    }

    #[test]
    fn events_map_to_v2_incident_types() {
        assert_eq!(map_event("goal"), Some(("Goal", None)));
        assert_eq!(map_event("og"), Some(("Goal", Some("own_goal"))));
        assert_eq!(map_event("yc"), Some(("Card", Some("yellow"))));
        assert_eq!(map_event("rc"), Some(("Card", Some("red"))));
        assert_eq!(map_event("2yc"), Some(("Card", Some("second_yellow"))));
        assert_eq!(map_event("pen"), Some(("Goal", Some("penalty"))));
        assert_eq!(map_event("xyz"), None);
    }

    #[test]
    fn minute_parses_decimal_and_whole() {
        assert_eq!(parse_minute(Some("90.4")), Some(90));
        assert_eq!(parse_minute(Some("120")), Some(120));
        assert_eq!(parse_minute(None), None);
    }

    #[test]
    fn finished_status_only_for_played_matches() {
        assert!(is_finished_status("FT"));
        assert!(is_finished_status("Pen"));
        assert!(!is_finished_status("-"));
        assert!(!is_finished_status("Pst"));
        assert!(!is_finished_status("Canc"));
    }

    #[test]
    fn feed_parses_game_map() {
        let raw = r#"{"response":{"game":{"1999431":{"id":1999431,"dateT":1797537600000,
            "side1":"Fleetwood Town","side2":"X","compId":75,"status":"FT",
            "score1":1,"score2":0}}}}"#;
        let doc = FeedDoc::parse(raw.as_bytes()).unwrap();
        let games = doc.games();
        assert_eq!(games.len(), 1);
        assert_eq!(games[0].id, 1999431);
        assert_eq!(games[0].side1.as_deref(), Some("Fleetwood Town"));
        assert_eq!(games[0].comp_id, Some(75));
    }
}
