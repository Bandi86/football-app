//! A helyi research detail-JSON-ek játékos-mezőinek olvasása.
//!
//! A meglévő `research.rs` adapter csak `meta/uid/odds/events/team_statistics`
//! mezőket deserializál; a `lineups`, `player_statistics` és `shotmap` blokkokat
//! a serde eldobja. Ez a modul ezeket olvassa, séma-drift-tűrően (hiányzó mező
//! → None, szöveges/formázott érték → nem találgatott numerikus érték).
//!
//! A modul nem ír adatot és nem hív hálózatot — az importot a CLI végzi.

use anyhow::{Context, Result};
use chrono::{DateTime, Utc};
use serde::Deserialize;
use serde_json::Value;

#[derive(Debug, Deserialize)]
pub struct ResearchPlayerDetail {
    /// A research match uid, pl. `fm:1000015510` — a kanonikus meccsref kulcsa.
    #[serde(default)]
    pub id: Option<String>,
    #[serde(default)]
    pub meta: Option<PlayerDetailMeta>,
    #[serde(default)]
    pub lineups: Option<Lineups>,
    #[serde(default)]
    pub player_statistics: Option<Vec<PlayerStatistic>>,
    #[serde(default)]
    pub shotmap: Option<Vec<Shot>>,
    /// A játékos-forrás előtagja: `fm` (FotMob) vagy `espn`. Az importer
    /// ebből képzi a stabil `<prefix>:<id>` forrás-játékos kulcsot.
    #[serde(skip)]
    pub source_prefix: Option<String>,
    /// ESPN boxscore csapatstatisztika (a `fact.match_stats` oszlopaira).
    #[serde(skip)]
    pub team_stats: Option<TeamStats>,
}

/// Csapatstatisztika a `fact.match_stats` oszlopaira bontva.
#[derive(Debug, Clone, Default)]
pub struct TeamStats {
    pub home: TeamStatLine,
    pub away: TeamStatLine,
}

#[derive(Debug, Clone, Default)]
pub struct TeamStatLine {
    pub shots: Option<f64>,
    pub shots_on_target: Option<f64>,
    pub corners: Option<f64>,
    pub yellow: Option<f64>,
    pub red: Option<f64>,
    pub fouls: Option<f64>,
    pub xg: Option<f64>,
}

#[derive(Debug, Deserialize)]
pub struct PlayerDetailMeta {
    #[serde(default)]
    pub generated_at: Option<DateTime<Utc>>,
}

#[derive(Debug, Deserialize)]
pub struct Lineups {
    #[serde(default)]
    pub home: Option<LineupSide>,
    #[serde(default)]
    pub away: Option<LineupSide>,
}

#[derive(Debug, Deserialize)]
pub struct LineupSide {
    #[serde(default)]
    pub name: Option<String>,
    // 2026-12-16: az ESPN-export a team_id-t NEMAZONOS tipusban adja
    // ("131707" string az egyik fajlban, 5321 szam a masikban). Az i64
    // serde elhasalt -> az egesz nap kimaradt ("research player detail
    // JSON" hiba). Ezert szam-vagy-szoveg deserializalas.
    #[serde(default, deserialize_with = "optional_number_or_string_i64")]
    pub team_id: Option<i64>,
    #[serde(default)]
    pub formation: Option<String>,
    #[serde(default)]
    pub starters: Vec<LineupPlayer>,
    #[serde(default)]
    pub substitutes: Vec<LineupPlayer>,
}

/// A játékos stabíl forrás-ID-ja (`id`) és kontextusa. A `market_value_eur`
/// csak a forrásban marad, nem kerül automatikusan kanonikus táblába.
#[derive(Debug, Deserialize)]
pub struct LineupPlayer {
    #[serde(deserialize_with = "number_or_string_i64")]
    pub id: i64,
    #[serde(default)]
    pub name: Option<String>,
    #[serde(default, deserialize_with = "optional_number_or_string")]
    pub shirt_number: Option<i32>,
    #[serde(default)]
    pub position_id: Option<i32>,
    #[serde(default)]
    pub age: Option<i32>,
    #[serde(default)]
    pub country: Option<String>,
    #[serde(default)]
    pub rating: Option<f64>,
    #[serde(default)]
    pub captain: bool,
}

#[derive(Debug, Deserialize)]
pub struct PlayerStatistic {
    #[serde(deserialize_with = "number_or_string_i64")]
    pub player_id: i64,
    #[serde(default)]
    pub name: Option<String>,
    #[serde(default, deserialize_with = "optional_number_or_string_i64")]
    pub team_id: Option<i64>,
    #[serde(default)]
    pub stats: std::collections::BTreeMap<String, Value>,
}

#[derive(Debug, Deserialize)]
pub struct Shot {
    #[serde(default)]
    pub id: Option<i64>,
    #[serde(default)]
    pub minute: Option<i32>,
    #[serde(default)]
    pub team: Option<String>,
    #[serde(default, deserialize_with = "optional_number_or_string_i64")]
    pub player_id: Option<i64>,
    #[serde(default)]
    pub player: Option<String>,
    #[serde(default)]
    pub xg: Option<f64>,
    #[serde(default)]
    pub xgot: Option<f64>,
    #[serde(default)]
    pub x: Option<f64>,
    #[serde(default)]
    pub y: Option<f64>,
    #[serde(default)]
    pub shot_type: Option<String>,
}

/// A forrásban a player-id és a mezszám egyaránt lehet szám vagy szöveg;
/// csak tiszta egész számot engedünk át, minden más None (nem találgatunk).
fn number_or_string_i64<'de, D>(deserializer: D) -> std::result::Result<i64, D::Error>
where
    D: serde::Deserializer<'de>,
{
    let value = Value::deserialize(deserializer)?;
    match value {
        Value::Number(n) => n
            .as_i64()
            .ok_or_else(|| serde::de::Error::custom("player_id nem egész szám")),
        Value::String(s) => s
            .trim()
            .parse::<i64>()
            .map_err(|_| serde::de::Error::custom("player_id nem számítható")),
        _ => Err(serde::de::Error::custom("player_id hiányzik")),
    }
}

fn optional_number_or_string_i64<'de, D>(
    deserializer: D,
) -> std::result::Result<Option<i64>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    let value = Option::<Value>::deserialize(deserializer)?;
    Ok(value.and_then(|v| match v {
        Value::Number(n) => n.as_i64(),
        Value::String(s) => s.trim().parse::<i64>().ok(),
        _ => None,
    }))
}

/// `shirt_number` lehet szám vagy szöveg a forrásban; csak tiszta egész számot
/// engedünk át, minden más None (nem találgatunk).
fn optional_number_or_string<'de, D>(deserializer: D) -> std::result::Result<Option<i32>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    let value = Option::<Value>::deserialize(deserializer)?;
    Ok(value.and_then(|v| match v {
        Value::Number(n) => n.as_i64().map(|n| n as i32),
        Value::String(s) => s.trim().parse::<i32>().ok(),
        _ => None,
    }))
}

/// ESPN boxscore / roster detail (a research tool `espn-*.json` fájlja).
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct EspnDetail {
    header: EspnHeader,
    #[serde(default)]
    rosters: Vec<EspnRoster>,
    #[serde(default)]
    boxscore: Option<EspnBoxscore>,
}

#[derive(Debug, Deserialize)]
struct EspnHeader {
    id: String,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct EspnRoster {
    #[serde(default)]
    home_away: String,
    #[serde(default)]
    team: Option<EspnTeam>,
    #[serde(default)]
    roster: Vec<EspnRosterPlayer>,
    #[serde(default)]
    formation: Option<String>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct EspnTeam {
    #[serde(default)]
    id: Option<String>,
    #[serde(default)]
    display_name: Option<String>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct EspnRosterPlayer {
    #[serde(default)]
    starter: bool,
    #[serde(default)]
    jersey: Option<String>,
    athlete: EspnAthlete,
    /// ESPN meccs-szintű játékos-statisztika (14 kulcs: totalGoals, totalShots,
    /// shotsOnTarget, goalAssists, saves, foulsCommitted, yellowCards,
    /// redCards, appearances, ...). 2026-12-16-ig a parser ezt ELDOBTA.
    #[serde(default)]
    stats: Vec<EspnStat>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct EspnAthlete {
    #[serde(default)]
    id: Option<String>,
    #[serde(default)]
    display_name: Option<String>,
    #[serde(default)]
    full_name: Option<String>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct EspnBoxscore {
    #[serde(default)]
    teams: Vec<EspnBoxTeam>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct EspnBoxTeam {
    #[serde(default)]
    home_away: String,
    #[serde(default)]
    statistics: Vec<EspnStat>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct EspnStat {
    #[serde(default)]
    name: String,
    #[serde(default)]
    display_value: Option<String>,
}

/// ESPN stat -> JSON Value (szám, ha parse-olható; különben a nyers string).
fn espn_stat_value(stat: &EspnStat) -> Option<Value> {
    let text = stat.display_value.as_deref()?.trim();
    if text.is_empty() {
        return None;
    }
    if let Ok(number) = text.parse::<f64>() {
        return Some(
            serde_json::Number::from_f64(number)
                .map(Value::Number)
                .unwrap_or(Value::Null),
        );
    }
    Some(Value::String(text.to_string()))
}

fn espn_stat(stats: &[EspnStat], name: &str) -> Option<f64> {
    stats
        .iter()
        .find(|s| s.name == name)
        .and_then(|s| s.display_value.as_deref())
        .and_then(|v| v.trim().parse::<f64>().ok())
}

fn parse_espn(value: &Value) -> Result<ResearchPlayerDetail> {
    let detail: EspnDetail =
        serde_json::from_value(value.clone()).context("ESPN research detail JSON")?;
    let mut lineups = Lineups {
        home: None,
        away: None,
    };
    for roster in &detail.rosters {
        let side = match roster.home_away.as_str() {
            "home" => &mut lineups.home,
            "away" => &mut lineups.away,
            _ => continue,
        };
        let mut starters = Vec::new();
        let mut substitutes = Vec::new();
        for player in &roster.roster {
            let Some(id) = player
                .athlete
                .id
                .as_deref()
                .and_then(|s| s.trim().parse::<i64>().ok())
            else {
                continue;
            };
            let entry = LineupPlayer {
                id,
                name: player
                    .athlete
                    .display_name
                    .clone()
                    .or_else(|| player.athlete.full_name.clone()),
                shirt_number: player
                    .jersey
                    .as_deref()
                    .and_then(|s| s.trim().parse::<i32>().ok()),
                position_id: None,
                age: None,
                country: None,
                rating: None,
                captain: false,
            };
            if player.starter {
                starters.push(entry);
            } else {
                substitutes.push(entry);
            }
        }
        *side = Some(LineupSide {
            name: roster.team.as_ref().and_then(|t| t.display_name.clone()),
            team_id: roster
                .team
                .as_ref()
                .and_then(|t| t.id.as_deref())
                .and_then(|s| s.trim().parse::<i64>().ok()),
            formation: roster.formation.clone(),
            starters,
            substitutes,
        });
    }
    // ESPN: a rosters[].roster[].stats a játékos meccs-statisztikája. Itt
    // fordítjuk át a PlayerStatistic sémára (stats: Map<name, Value>).
    let mut player_statistics: Vec<PlayerStatistic> = Vec::new();
    for roster in &detail.rosters {
        let team_id = roster
            .team
            .as_ref()
            .and_then(|t| t.id.as_deref())
            .and_then(|s| s.trim().parse::<i64>().ok());
        for player in &roster.roster {
            let Some(id) = player
                .athlete
                .id
                .as_deref()
                .and_then(|s| s.trim().parse::<i64>().ok())
            else {
                continue;
            };
            let mut stats = std::collections::BTreeMap::new();
            for stat in &player.stats {
                if let Some(v) = espn_stat_value(stat) {
                    stats.insert(stat.name.clone(), v);
                }
            }
            if stats.is_empty() {
                continue;
            }
            player_statistics.push(PlayerStatistic {
                player_id: id,
                name: player
                    .athlete
                    .display_name
                    .clone()
                    .or_else(|| player.athlete.full_name.clone()),
                team_id,
                stats,
            });
        }
    }
    let mut team_stats = None;
    if let Some(boxscore) = &detail.boxscore {
        let mut stats = TeamStats::default();
        for team in &boxscore.teams {
            let line = TeamStatLine {
                shots: espn_stat(&team.statistics, "totalShots"),
                shots_on_target: espn_stat(&team.statistics, "shotsOnTarget"),
                corners: espn_stat(&team.statistics, "wonCorners"),
                yellow: espn_stat(&team.statistics, "yellowCards"),
                red: espn_stat(&team.statistics, "redCards"),
                fouls: espn_stat(&team.statistics, "foulsCommitted"),
                xg: espn_stat(&team.statistics, "expectedGoals"),
            };
            match team.home_away.as_str() {
                "home" => stats.home = line,
                "away" => stats.away = line,
                _ => {}
            }
        }
        team_stats = Some(stats);
    }
    Ok(ResearchPlayerDetail {
        id: Some(format!("espn:{}", detail.header.id)),
        meta: None,
        lineups: Some(lineups),
        player_statistics: if player_statistics.is_empty() {
            None
        } else {
            Some(player_statistics)
        },
        shotmap: None,
        source_prefix: Some("espn".into()),
        team_stats,
    })
}

pub fn parse(bytes: &[u8]) -> Result<ResearchPlayerDetail> {
    let value: Value = serde_json::from_slice(bytes).context("research player detail JSON")?;
    if value.get("object").and_then(Value::as_str) == Some("uf_mcp_detail") {
        let inner = value.get("data").cloned().unwrap_or(Value::Null);
        let uid = value
            .get("match")
            .and_then(|m| m.get("uid"))
            .and_then(Value::as_str)
            .map(str::to_string);
        return parse_ufmcp(inner, uid);
    }
    if value.get("header").is_some()
        && value.get("rosters").is_some()
        && value.get("lineups").is_none()
    {
        return parse_espn(&value);
    }
    let mut detail: ResearchPlayerDetail =
        serde_json::from_value(value).context("research player detail JSON")?;
    if detail.source_prefix.is_none() {
        detail.source_prefix = Some("fm".into());
    }
    Ok(detail)
}

/// Az uf-mcp (SofaScore) detail boríték: `{object:"uf_mcp_detail", match:{uid}, data:{...}}`.
/// A `data` a FotMob-hoz hasonló alakú (lineups/player_statistics/shotmap), ezért
/// ugyanaz a ResearchPlayerDetail-deszerializálás megy rá. A uid a `match.uid`
/// (pl. `livescore:1926963` / `espn:401878500`), ami a kanonikus meccsref kulcsa.
fn parse_ufmcp(data: Value, uid: Option<String>) -> Result<ResearchPlayerDetail> {
    let mut detail: ResearchPlayerDetail =
        serde_json::from_value(data).context("uf_mcp_detail data JSON")?;
    detail.id = uid;
    // A sofascore és a FotMob játékos-id-k nem azonosak; a source_prefix a
    // játékos-oldali forrás kulcsa (nem lehet `fm`, mert az a FotMob id-ket
    // ütköztetné). A sofascore id-k stabilak.
    if detail.source_prefix.is_none() {
        detail.source_prefix = Some("ss".into());
    }
    Ok(detail)
}

/// Csak a numerikus stat értékeket engedjük be; a formázott szöveg nem lesz 0.
pub fn numeric_value(value: &Value) -> Option<f64> {
    match value {
        Value::Number(n) => n.as_f64(),
        Value::String(s) => s.trim().parse::<f64>().ok(),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_players_stats_and_shots_tolerantly() {
        let json = serde_json::json!({
            "id": "fm:1000015510",
            "meta": {"generated_at": "2026-11-22T11:44:31Z"},
            "lineups": {
                "home": {"team_id": 1173026, "starters": [
                    {"id": 1553027, "name": "Argus", "shirt_number": "81",
                     "position_id": 11, "age": 19, "country": "Belgium", "rating": 6.7}
                ], "substitutes": []},
                "away": {"team_id": 8174, "starters": [], "substitutes": []}
            },
            "player_statistics": [
                {"player_id": 149150, "name": "Denis", "team_id": 1173026,
                 "stats": {"FotMob rating": 7.26, "Goals": 0, "Shots": "n/a"}}
            ],
            "shotmap": [
                {"id": 299871760, "minute": 8, "team": "home", "player_id": 1553027,
                 "xg": 0.0355, "xgot": 0.0233, "x": 79.6, "y": 32.7}
            ],
            "unknown_future_field": {"ignored": true}
        });
        let parsed = parse(&serde_json::to_vec(&json).unwrap()).unwrap();
        assert_eq!(parsed.id.as_deref(), Some("fm:1000015510"));
        let home = parsed.lineups.as_ref().unwrap().home.as_ref().unwrap();
        assert_eq!(home.starters[0].shirt_number, Some(81));
        assert_eq!(home.starters[0].country.as_deref(), Some("Belgium"));
        let stats = &parsed.player_statistics.as_ref().unwrap()[0].stats;
        assert_eq!(numeric_value(&stats["FotMob rating"]), Some(7.26));
        assert_eq!(
            numeric_value(&stats["Shots"]),
            None,
            "formázott szöveg nem 0"
        );
        assert_eq!(parsed.shotmap.as_ref().unwrap()[0].player_id, Some(1553027));
    }

    #[test]
    fn parses_espn_roster_and_team_stats() {
        let json = serde_json::json!({
            "header": {"id": "401885025"},
            "rosters": [
                {"homeAway": "home",
                 "team": {"id": "2506", "displayName": "Arminia Bielefeld"},
                 "formation": "4-4-2",
                 "roster": [
                    {"starter": true, "jersey": "1",
                     "athlete": {"id": "343848", "displayName": "Jonas Kersken"}},
                    {"starter": false, "jersey": "12",
                     "athlete": {"id": "999", "displayName": "Sub Player"}}
                 ]},
                {"homeAway": "away",
                 "team": {"id": "2507", "displayName": "Opponent"},
                 "roster": []}
            ],
            "boxscore": {"teams": [
                {"homeAway": "home", "statistics": [
                    {"name": "totalShots", "displayValue": "12"},
                    {"name": "shotsOnTarget", "displayValue": "6"},
                    {"name": "yellowCards", "displayValue": "3"}
                ]},
                {"homeAway": "away", "statistics": [
                    {"name": "totalShots", "displayValue": "7"}
                ]}
            ]}
        });
        let parsed = parse(&serde_json::to_vec(&json).unwrap()).unwrap();
        assert_eq!(parsed.id.as_deref(), Some("espn:401885025"));
        assert_eq!(parsed.source_prefix.as_deref(), Some("espn"));
        let home = parsed.lineups.as_ref().unwrap().home.as_ref().unwrap();
        assert_eq!(home.team_id, Some(2506));
        assert_eq!(home.starters.len(), 1);
        assert_eq!(home.starters[0].shirt_number, Some(1));
        assert_eq!(home.substitutes.len(), 1);
        let stats = parsed.team_stats.as_ref().unwrap();
        assert_eq!(stats.home.shots, Some(12.0));
        assert_eq!(stats.away.shots, Some(7.0));
    }

    #[test]
    fn parses_ufmcp_detail_envelope() {
        let json = serde_json::json!({
            "object": "uf_mcp_detail",
            "version": 1,
            "source": "sofascore",
            "event_id": 17741193,
            "match": {"match_id": "ls1926963", "uid": "livescore:1926963", "date": "2026-12-23"},
            "data": {
                "source": "sofascore",
                "event_id": 17741193,
                "lineups": {
                    "home": {"name": "Shimizu", "formation": "4-4-2",
                             "starters": [{"id": 882204, "name": "Togo Umeda", "shirt_number": 0}],
                             "substitutes": []},
                    "away": {"name": "Kashima", "formation": "4-2-3-1",
                             "starters": [{"id": 2449917, "name": "Haruki Hayashi", "shirt_number": 11}],
                             "substitutes": []}
                },
                "player_statistics": [{"player_id": 882204, "name": "Togo Umeda",
                                       "stats": {"totalPass": 19}}],
                "shotmap": [{"id": 10271735, "minute": 90, "team": "away",
                             "player_id": 2449917, "player": "Haruki Hayashi", "xg": 0.047}]
            }
        });
        let parsed = parse(&serde_json::to_vec(&json).unwrap()).unwrap();
        assert_eq!(parsed.id.as_deref(), Some("livescore:1926963"));
        assert_eq!(parsed.source_prefix.as_deref(), Some("ss"));
        let home = parsed.lineups.as_ref().unwrap().home.as_ref().unwrap();
        assert_eq!(home.starters.len(), 1);
        assert_eq!(home.starters[0].id, 882204);
        assert_eq!(home.starters[0].shirt_number, Some(0));
        assert_eq!(parsed.player_statistics.as_ref().unwrap().len(), 1);
        assert_eq!(parsed.shotmap.as_ref().unwrap()[0].player_id, Some(2449917));
    }
}
