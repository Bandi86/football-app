//! `research` forrás-adapter (S38): a football-research fájl-alapú JSON API-ját
//! olvassa (nincs hálózat, `Transport::LocalFile`).
//!
//! A napi envelope (`daily/YYYY/MM/<date>.json`) adja a meccseket, a
//! csapat-identitást, a játékvezetőt és a versenyt; a meccs-detail fájlokból
//! (`matches/YYYY/MM/DD/<slug>.json`) jön az odds (`odds.markets`), a
//! mérkőzés-események (`events[]`) és a csapatstatisztika
//! (`team_statistics.groups[].items[]`). A terv egy napi kérést és a naphoz
//! tartozó detail-fájlokat tartalmaz (S82: egységes `detail:<uid>` kulccsal).

use std::collections::BTreeSet;
use std::path::PathBuf;

use chrono::{DateTime, Datelike, NaiveDate, Timelike, Utc};
use football_domain::error::ParseError;
use football_domain::identity::normalize_country_code;
use football_domain::policy::{FetchJob, Transport};
use serde::Deserialize;
use serde_json::json;

use crate::adapter::{AdapterMeta, Observation, ParseCtx, SourceAdapter};
use crate::fetch::{FetchRequest, RawPayload};
use crate::normalized::NormalizedTeamStats;

pub const SOURCE_SLUG: &str = "research";
pub const ADAPTER_VERSION: &str = "1.0.0";
pub const PARSER_VERSION: &str = "1.0.0";

/// A football-research API gyökere (az `api/v1` könyvtár).
pub fn default_api_root() -> PathBuf {
    if let Ok(dir) = std::env::var("FOOTBALL_RESEARCH_API_DIR") {
        let trimmed = dir.trim();
        if !trimmed.is_empty() {
            return PathBuf::from(trimmed);
        }
    }
    let home = std::env::var("HOME").unwrap_or_else(|_| "/Users/susleczandras".into());
    PathBuf::from(home).join("Library/Application Support/FootballResearch/api/v1")
}

#[derive(Debug, Clone)]
pub struct ResearchAdapter {
    api_root: PathBuf,
}

impl Default for ResearchAdapter {
    fn default() -> Self {
        Self::new(default_api_root())
    }
}

impl ResearchAdapter {
    pub fn new(api_root: PathBuf) -> Self {
        Self { api_root }
    }

    /// `api/v1/daily/2026/11/2026-11-20.json` (a gyökérhez viszonyítva).
    pub fn daily_rel(date: NaiveDate) -> String {
        format!(
            "daily/{:04}/{:02}/{}.json",
            date.year(),
            date.month(),
            date.format("%Y-%m-%d")
        )
    }

    /// A napi `links.self` értékéből a detail-fájl gyökérhez viszonyított útja.
    fn detail_rel(link: &str) -> Option<String> {
        let rel = link.trim_start_matches("/api/v1/").trim_start_matches('/');
        if rel.starts_with("matches/") && rel.ends_with(".json") {
            Some(rel.to_string())
        } else {
            None
        }
    }
}

#[derive(Debug, Deserialize)]
struct DailyDoc {
    meta: DailyMeta,
    data: Vec<DayMatch>,
}

#[derive(Debug, Deserialize)]
struct DailyMeta {
    generated_at: DateTime<Utc>,
}

#[derive(Debug, Deserialize)]
struct DayMatch {
    uid: String,
    kickoff: Kickoff,
    status: Status,
    competition: Competition,
    teams: Teams,
    #[serde(default)]
    score: Option<Score>,
    #[serde(default)]
    referee: Option<Referee>,
    /// S90: a stadion-blokk; a hiányzó blokk `None` (a régi envelope-ban sincs).
    #[serde(default)]
    venue: Option<Venue>,
    /// S90: az időjárás-blokk; a forrás nem minden meccsnél adja.
    #[serde(default)]
    weather: Option<Weather>,
    #[serde(default)]
    links: Option<Links>,
    #[serde(default)]
    coverage: Option<Coverage>,
    /// `enriched` | `fixture_only`; a részletes forrás-adat jelzése.
    #[serde(default)]
    data_tier: Option<String>,
    /// A meccs forrásonkénti ID-i (egyesített dokumentumnál több forrás is
    /// szerepelhet). A csapat-ID-k névterének meghatározásához kell.
    #[serde(default)]
    source_ids: Option<SourceIds>,
}

#[derive(Debug, Deserialize)]
struct SourceIds {
    #[serde(default, deserialize_with = "de_opt_id_string")]
    espn: Option<String>,
    #[serde(default, deserialize_with = "de_opt_id_string")]
    livescore: Option<String>,
}

fn de_opt_id_string<'de, D>(deserializer: D) -> Result<Option<String>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    use serde::de::Error as _;
    let value = Option::<serde_json::Value>::deserialize(deserializer)?;
    match value {
        None | Some(serde_json::Value::Null) => Ok(None),
        Some(serde_json::Value::String(value)) if !value.trim().is_empty() => Ok(Some(value)),
        Some(serde_json::Value::String(_)) => Ok(None),
        Some(serde_json::Value::Number(value)) => Ok(Some(value.to_string())),
        Some(other) => Err(D::Error::custom(format!(
            "forrás-ID csak szöveg vagy szám lehet: {other}"
        ))),
    }
}

#[derive(Debug, Deserialize)]
struct Kickoff {
    utc: Option<DateTime<Utc>>,
    #[serde(default)]
    timezone: Option<String>,
}

#[derive(Debug, Deserialize)]
struct Status {
    code: String,
    /// A forrás emberi címkéje (`FT`, `Aband.`, `AW`). A `code` néha `live`
    /// marad a terminális címke mellett (S230) — ilyenkor a címke dönt.
    #[serde(default)]
    label: Option<String>,
    /// Élő meccs játékideje a research pillanatképben (pl. 87). A kliens
    /// ennek hiányában a kezdésből becsül — S134.
    #[serde(default)]
    minute: Option<i32>,
}

#[derive(Debug, Deserialize)]
struct Competition {
    name: String,
    #[serde(default)]
    display_name: Option<String>,
    #[serde(default)]
    country: Option<String>,
    #[serde(default)]
    country_name: Option<String>,
    /// A forrás hol szövegként (`"11"`, `"Round 12"`), hol számként (`11`)
    /// adja; a 2026-12-22/23-i séma-drift miatt mindkettőt elfogadjuk.
    #[serde(default, deserialize_with = "de_string_or_number_opt")]
    round: Option<String>,
    /// A research verseny-referencia blokkja. A `list_type` a forrás saját
    /// ág-besorolása (`women` / `youth` / `league` / `cup`); a Copa de la
    /// Reina nevében nincs női jelölő, ezért ez a mező mondja meg, hogy a
    /// napi envelope női verseny (2026-12-20-i hiba: a csapatok férfi
    /// kontextussal oldódtak fel).
    #[serde(default)]
    reference: Option<CompetitionReference>,
}

#[derive(Debug, Deserialize)]
struct CompetitionReference {
    #[serde(default)]
    list_type: Option<String>,
}

#[derive(Debug, Deserialize)]
struct Teams {
    home: TeamRef,
    away: TeamRef,
}

#[derive(Debug, Deserialize)]
struct TeamRef {
    /// A research forrásonként hol szövegként, hol számként adja az id-t.
    #[serde(deserialize_with = "de_string_or_number")]
    id: String,
    name: String,
}

fn de_string_or_number<'de, D>(deserializer: D) -> Result<String, D::Error>
where
    D: serde::Deserializer<'de>,
{
    use serde::de::Error as _;
    match serde_json::Value::deserialize(deserializer)? {
        serde_json::Value::String(value) => Ok(value),
        serde_json::Value::Number(value) => Ok(value.to_string()),
        other => Err(D::Error::custom(format!(
            "csak szöveg vagy szám lehet: {other}"
        ))),
    }
}

fn de_string_or_number_opt<'de, D>(deserializer: D) -> Result<Option<String>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    let value = Option::<serde_json::Value>::deserialize(deserializer)?;
    match value {
        None | Some(serde_json::Value::Null) => Ok(None),
        Some(serde_json::Value::String(s)) => Ok(Some(s)),
        Some(serde_json::Value::Number(n)) => Ok(Some(n.to_string())),
        Some(other) => Err(serde::de::Error::custom(format!(
            "csak szöveg vagy szám lehet: {other}"
        ))),
    }
}

#[derive(Debug, Deserialize)]
struct Score {
    #[serde(default)]
    home: Option<i16>,
    #[serde(default)]
    away: Option<i16>,
    #[serde(default)]
    halftime: Option<Halftime>,
    /// 2026-12-18: élő meccs pillanatnyi állása (`score.live`). A `home/away`
    /// a lezárt eredményé (nyitott státusznál null), ezért élő státuszhoz
    /// külön blokk kell. Régi envelope-ekben nincs → None.
    #[serde(default)]
    live: Option<Halftime>,
}

#[derive(Debug, Deserialize)]
struct Halftime {
    #[serde(default)]
    home: Option<i16>,
    #[serde(default)]
    away: Option<i16>,
}

#[derive(Debug, Deserialize)]
struct Referee {
    name: String,
    /// A forrás által kimondott bíró-ország; régi envelope-ekben nincs → None.
    #[serde(default)]
    country: Option<String>,
}

/// A napi envelope `venue` blokkja (S90). A stadion nem kanonikus entitás,
/// ezért a meccs-környezet része; minden mező opcionális (hiányzó = NULL).
#[derive(Debug, Deserialize)]
struct Venue {
    #[serde(default)]
    name: Option<String>,
    #[serde(default)]
    city: Option<String>,
    #[serde(default)]
    country: Option<String>,
    #[serde(default)]
    capacity: Option<i32>,
    #[serde(default)]
    surface: Option<String>,
    #[serde(default)]
    coordinates: Option<Coordinates>,
}

#[derive(Debug, Deserialize)]
struct Coordinates {
    #[serde(default)]
    lat: Option<f64>,
    /// A forrás `long` kulcsot használ (nem `lon`); a payload `venue_lon`.
    #[serde(default)]
    long: Option<f64>,
}

/// A napi envelope `weather` blokkja (S90). A hőmérséklet a forrás
/// szerződése szerint Celsius-fok; más egységet nem konvertálunk, mert a
/// DB-oszlop is Celsius. A forrás `unit`/`source` kulcsait szándékosan nem
/// olvassuk be (nincs DB-oszlopuk); a serde az ismeretlen kulcsokat elveti.
#[derive(Debug, Deserialize)]
struct Weather {
    #[serde(default)]
    temperature_c: Option<f64>,
    #[serde(default)]
    description: Option<String>,
    #[serde(default)]
    wind_speed: Option<f64>,
    #[serde(default)]
    wind_direction: Option<String>,
    #[serde(default)]
    humidity_pct: Option<i32>,
    #[serde(default)]
    precipitation: Option<f64>,
    #[serde(default)]
    cloud_cover_pct: Option<i32>,
    #[serde(default)]
    observed_at: Option<DateTime<Utc>>,
}

#[derive(Debug, Deserialize)]
struct Links {
    #[serde(default)]
    #[serde(rename = "self")]
    self_link: Option<String>,
}

#[derive(Debug, Deserialize)]
struct Coverage {
    #[serde(default)]
    odds: bool,
    /// `ok` | `none`; hiányzó mező (idősebb envelope) → `None`.
    #[serde(default)]
    detail: Option<String>,
}

/// A detail-fájl (meccs) releváns része: odds, események, statisztika.
///
/// A séma-drift tolerancia: ismeretlen gyökér-mezőket a serde kihagy, a
/// hiányzó blokkok `None`/üres értéket adnak, a mezők hiánya NULL-lá válik.
#[derive(Debug, Deserialize)]
struct DetailDoc {
    #[serde(default)]
    meta: Option<DetailMeta>,
    #[serde(default)]
    uid: Option<String>,
    #[serde(default)]
    odds: Option<OddsSection>,
    #[serde(default)]
    team_statistics: Option<TeamStatistics>,
}

#[derive(Debug, Deserialize)]
struct DetailMeta {
    #[serde(default)]
    generated_at: Option<DateTime<Utc>>,
}

/// A `team_statistics` blokk két formátumban jön.
///
/// - FotMob: `{"groups":[{items:[{key,title,home,away}]}]}`
/// - ESPN (2026-12-01 óta ez az egyetlen forrás, a FotMob 403 miatt):
///   `{"home":[{name,label,value},...],"away":[...]}`
///
/// A régi struct csak a `groups`-t ismerte, ezért az ESPN-nél a `groups` üres
/// lett -> `stats_observation` None -> 2026-12-01-tól egyetlen match_stats
/// observation sem készült (a `fact.match_stats` xG-je aug..nov van, dec 0).
#[derive(Debug, Deserialize)]
struct TeamStatistics {
    #[serde(default)]
    groups: Vec<StatGroup>,
    /// ESPN-forma: oldalankénti statisztika-lista.
    #[serde(default)]
    home: Vec<EspnStat>,
    #[serde(default)]
    away: Vec<EspnStat>,
}

/// ESPN boxscore egy statisztika-sora: `{"name":"totalShots","displayValue":"23"}`.
#[derive(Debug, Deserialize)]
struct EspnStat {
    #[serde(default)]
    name: Option<String>,
    #[serde(default, rename = "displayValue")]
    display_value: Option<serde_json::Value>,
    #[serde(default)]
    value: Option<serde_json::Value>,
}

#[derive(Debug, Deserialize)]
struct StatGroup {
    #[serde(default)]
    items: Vec<StatItem>,
}

/// Egy statisztika-sor; az érték bármilyen JSON lehet (szám vagy formázott
/// szöveg), a szöveges/formázott értékeket nem találgatjuk át.
#[derive(Debug, Deserialize)]
struct StatItem {
    #[serde(default)]
    title: Option<String>,
    #[serde(default)]
    key: Option<String>,
    #[serde(default)]
    home: Option<serde_json::Value>,
    #[serde(default)]
    away: Option<serde_json::Value>,
}

#[derive(Debug, Deserialize)]
struct OddsSection {
    #[serde(default)]
    phase: Option<String>,
    #[serde(default)]
    observed_at: Option<String>,
    #[serde(default)]
    by_bookmaker: Option<serde_json::Map<String, serde_json::Value>>,
    #[serde(default)]
    markets: Option<serde_json::Map<String, serde_json::Value>>,
}

impl SourceAdapter for ResearchAdapter {
    fn meta(&self) -> AdapterMeta {
        AdapterMeta {
            source_slug: SOURCE_SLUG.into(),
            adapter_version: ADAPTER_VERSION.into(),
            parser_version: PARSER_VERSION.into(),
            domains: vec!["day".into()],
            transport: Transport::LocalFile,
        }
    }

    fn plan(&self, job: &FetchJob) -> Vec<FetchRequest> {
        // S45 catch-up: a scheduler a múltbeli napot az entity_key-ben hordozza,
        // a time_window a mai nap marad (napi coverage/idempotencia miatt).
        // A tervnek mégis a JELÖLT nap fájlját kell olvasnia, különben minden
        // catch-up job újra és újra a mai napot tölti be és a tegnapi eredmény
        // soha nem jut el a v2-be.
        let target = job
            .entity_key
            .strip_prefix("catchup-")
            .and_then(|value| NaiveDate::parse_from_str(value, "%Y-%m-%d").ok())
            .or_else(|| NaiveDate::parse_from_str(&job.time_window, "%Y-%m-%d").ok());
        let Some(date) = target else {
            return Vec::new();
        };
        let daily_rel = Self::daily_rel(date);
        let mut requests = vec![FetchRequest {
            url: daily_rel.clone(),
            request_key: format!("day:{date}"),
            endpoint_key: "daily".into(),
            ready_marker: None,
            bearer_token: None,
        }];

        // S82: a detail-fájlok egyetlen jobban hozzák az oddsot, az
        // eseményeket és a csapatstatisztikát, ezért a korábbi `odds:<uid>`
        // request_key helyett egységes `detail:<uid>` kulcs megy. A parse a
        // régi `odds:<uid>` kulcsot is elfogadja (a stádiumban maradt
        // payloadok és a korábban tervezett jobok miatt); a plan már csak az
        // új kulcsot állítja elő.
        //
        // Detail jobot akkor kérünk, ha a napi envelope szerint van odds
        // (`coverage.odds`), van részletes adat (`coverage.detail != "none"`),
        // vagy a meccs `data_tier` értéke `enriched`.
        let path = self.api_root.join(&daily_rel);
        if let Ok(bytes) = std::fs::read(&path)
            && let Ok(doc) = serde_json::from_slice::<DailyDoc>(&bytes)
        {
            let mut seen = BTreeSet::new();
            for m in &doc.data {
                if !wants_detail(m) {
                    continue;
                }
                let Some(link) = m.links.as_ref().and_then(|l| l.self_link.as_deref()) else {
                    continue;
                };
                let Some(rel) = Self::detail_rel(link) else {
                    continue;
                };
                if !seen.insert(rel.clone()) {
                    continue;
                }
                // S179: a napi index elavult detail-hivatkozást is hordozhat —
                // a meccs más napra került, de a `links.self` a régi útra mutat.
                // Egy hiányzó detail nem buktathatja az egész napi kört (a
                // catch-up így soha nem jutna el a többi meccs eredményéhez).
                if !self.api_root.join(&rel).is_file() {
                    tracing::warn!(%rel, "research detail-fájl hiányzik, kihagyva a tervből");
                    continue;
                }
                requests.push(FetchRequest {
                    url: rel,
                    request_key: format!("detail:{}", m.uid),
                    endpoint_key: "detail".into(),
                    ready_marker: None,
                    bearer_token: None,
                });
            }
        }
        requests
    }

    fn parse(&self, raw: &RawPayload, ctx: &ParseCtx) -> Result<Vec<Observation>, ParseError> {
        if ctx.request_key.starts_with("day:") {
            self.parse_day(raw)
        } else if ctx.request_key.starts_with("detail:") || ctx.request_key.starts_with("odds:") {
            self.parse_detail(raw, ctx)
        } else {
            Err(ParseError::Parse(format!(
                "ismeretlen research kérés: {}",
                ctx.request_key
            )))
        }
    }
}

impl ResearchAdapter {
    fn parse_day(&self, raw: &RawPayload) -> Result<Vec<Observation>, ParseError> {
        let doc: DailyDoc = serde_json::from_slice(&raw.bytes)
            .map_err(|e| ParseError::SchemaDrift(format!("research napi envelope: {e}")))?;
        let captured_at = doc.meta.generated_at;
        let mut observations = Vec::new();
        let mut seen_teams = BTreeSet::new();

        for m in &doc.data {
            let team_prefix = team_source_prefix(m);
            let home_key = format!("{team_prefix}:{}", m.teams.home.id);
            let away_key = format!("{team_prefix}:{}", m.teams.away.id);
            if home_key == away_key {
                continue;
            }
            let country_name = m
                .competition
                .country_name
                .clone()
                .or_else(|| m.competition.country.clone())
                .unwrap_or_default();
            let (comp_name, country_code) = competition_identity(&m.competition);
            // A verseny source-ref kulcsa ország-szkópolt: a puszta név több
            // országban is él (Ligue 1 FR/DZ/BF, Premier League GB/KE/TZ...),
            // és a név-alapú ref az elsőként látott ország versenyére ragadtatta
            // a többi ország azonos nevű versenyét (S89 adatkorrupció).
            let competition_ref = format!("{comp_name}|{country_code}");
            let list_type = m
                .competition
                .reference
                .as_ref()
                .and_then(|reference| reference.list_type.as_deref());
            for (key, team) in [(&home_key, &m.teams.home), (&away_key, &m.teams.away)] {
                // A napi dokumentumban ugyanaz az ESPN/LiveScore csapat-ID a
                // férfi és a női (vagy utánpótlás-) meccsen is szerepelhet
                // (pl. `espn:11337` Kolumbia férfi és női válogatottja).
                // A kulcs ezért a kontextust is tartalmazza: mindkét
                // team_identity megfigyelés kimenjen, különben az első
                // előfordulás neme ragad a másik ágra (2026-12-01..05 WWC
                // selejtező 28 férfi-csapatos duplikátuma).
                let (gender, age_group, branch) =
                    team_context_with_reference(&comp_name, &team.name, list_type);
                let seen_key = format!("{key}|{gender}|{age_group}|{branch}");
                if !seen_teams.insert(seen_key) {
                    continue;
                }
                observations.push(Observation {
                    entity_kind: "team".into(),
                    aspect: "team_identity".into(),
                    natural_key: key.clone(),
                    source_record_key: key.clone(),
                    observed_at: captured_at,
                    payload: json!({
                        "source_entity_id": key,
                        "name": team.name,
                        "country_code": country_code,
                        "gender": gender,
                        "age_group": age_group,
                        "branch": branch,
                        "competition_list_type": list_type,
                    }),
                });
            }

            let Some(kickoff_at) = m.kickoff.utc else {
                continue;
            };
            // S148: a research éjfél UTC-t ír, ha a forrás csak dátumot ismer.
            // A kliens `exact`ként hamis 01:00-at mutatna — `date_only`-ként
            // helyette „időpont egyeztetés alatt"-ot jelenít meg (AGENTS.md §6).
            let kickoff_precision =
                if kickoff_at.hour() == 0 && kickoff_at.minute() == 0 && kickoff_at.second() == 0 {
                    "date_only"
                } else {
                    "exact"
                };
            let status = canonical_status(&m.status);
            let result = result_payload(status, m.score.as_ref());
            // 2026-12-18: élő pontszám a payloadban. A `result` csak lezárt
            // meccsre mehet (`result_payload`), ezért élő státuszhoz külön
            // mező kell — a napi lista LATERAL-ja ebből olvas (mint a perc).
            let live_score = if status == "live" || status == "halftime" {
                m.score
                    .as_ref()
                    .and_then(|s| s.live.as_ref())
                    .and_then(|s| match (s.home, s.away) {
                        (Some(h), Some(a)) if h >= 0 && a >= 0 => {
                            Some(json!({ "home": h, "away": a }))
                        }
                        _ => None,
                    })
            } else {
                None
            };
            let season_label = season_label(kickoff_at);
            observations.push(Observation {
                entity_kind: "match".into(),
                aspect: "match_core".into(),
                natural_key: m.uid.clone(),
                source_record_key: m.uid.clone(),
                observed_at: captured_at,
                payload: json!({
                    "canonical_match_id": null,
                    "source_home_id": home_key,
                    "source_away_id": away_key,
                    "kickoff_at": kickoff_at,
                    "kickoff_precision": kickoff_precision,
                    "status": status,
                    "status_minute": m.status.minute,
                    "live_score": live_score,
                    "result": result,
                    "round_label": m.competition.round,
                    "competition_timezone": m
                        .kickoff
                        .timezone
                        .clone()
                        .unwrap_or_else(|| "Europe/Budapest".into()),
                    "competition": {
                        "source_entity_id": competition_ref.as_str(),
                        "name": comp_name,
                        "country_code": country_code,
                        "country_name": country_name,
                        "list_type": list_type,
                        // Ismeretlen tier: a kanonikus versenyszótár tudja
                        // csak megmondani (a forrás 1-es tierje mindenre igaz).
                        "tier": 0,
                        "priority": 30,
                    },
                    "season": { "label": season_label },
                    "source_code": SOURCE_SLUG,
                    "captured_at": captured_at,
                }),
            });

            if let Some(referee) = &m.referee
                && !referee.name.trim().is_empty()
            {
                observations.push(Observation {
                    entity_kind: "match".into(),
                    aspect: "match_referee".into(),
                    natural_key: m.uid.clone(),
                    // S90: a bare `m.uid` a szerződés — a `normalized` a
                    // referee-t a meccs `source_match_id`-jével párosítja
                    // (a footballdata adapter is bare id-t ad). A korábbi
                    // `"{uid}:referee"` kulcs miatt a research játékvezető
                    // soha nem linkelődött a meccshez.
                    source_record_key: m.uid.clone(),
                    observed_at: captured_at,
                    payload: json!({
                        "name": referee.name.trim(),
                        "country": referee.country.as_deref()
                            .map(str::trim)
                            .filter(|code| !code.is_empty()),
                    }),
                });
            }

            // S90: a stadion és az időjárás a meccs-forrás-sorhoz tartozik,
            // ezért ugyanaz a natural_key/source_record_key, mint a
            // match_core-nál (a normalized a source_match_id-vel párosít).
            // Csak akkor emisszálunk, ha legalább az egyik blokk jelen van.
            if m.venue.is_some() || m.weather.is_some() {
                observations.push(Observation {
                    entity_kind: "match".into(),
                    aspect: "match_environment".into(),
                    natural_key: m.uid.clone(),
                    source_record_key: m.uid.clone(),
                    observed_at: captured_at,
                    payload: environment_payload(m.venue.as_ref(), m.weather.as_ref()),
                });
            }
        }

        Ok(observations)
    }

    /// Egy detail-fájl teljes feldolgozása: odds + események + statisztika.
    ///
    /// Az ismeretlen kulcsok a serde viselkedése miatt nem dobnak hibát; a
    /// hiányzó blokk kimarad, a hiányzó mező NULL lesz a payloadban.
    fn parse_detail(
        &self,
        raw: &RawPayload,
        ctx: &ParseCtx,
    ) -> Result<Vec<Observation>, ParseError> {
        let value: serde_json::Value = serde_json::from_slice(&raw.bytes)
            .map_err(|e| ParseError::SchemaDrift(format!("research detail: {e}")))?;
        let doc: DetailDoc = serde_json::from_value(value.clone())
            .map_err(|e| ParseError::SchemaDrift(format!("research detail: {e}")))?;
        let match_key = doc.uid.clone().unwrap_or_else(|| {
            ctx.request_key
                .trim_start_matches("detail:")
                .trim_start_matches("odds:")
                .to_string()
        });
        // A detail-fájl generálási ideje a közös rögzítési idő; ha hiányzik,
        // a feldolgozás ideje (a régi odds-viselkedéshez hasonlóan).
        let captured_at = doc
            .meta
            .as_ref()
            .and_then(|meta| meta.generated_at)
            .unwrap_or_else(Utc::now);
        let mut observations = Vec::new();
        if let Some(odds) = self.odds_observation(&doc, &match_key) {
            observations.push(odds);
        }
        // S276: a régi ESPN exporter a typust nullra hagyja, a nyers ESPN
        // detail pedig keyEvents[] alatt hordozza a teljes idővonalat. A
        // közös leképezés mindkettőt a kanonikus match_events payloadra hozza.
        let incidents = crate::research_events::detail_incidents(&value);
        if !incidents.is_empty() {
            observations.push(Observation {
                entity_kind: "match".into(),
                aspect: "match_events".into(),
                natural_key: match_key.clone(),
                source_record_key: match_key.clone(),
                observed_at: captured_at,
                payload: json!({ "incidents": incidents }),
            });
        }
        if let Some(stats) = self.stats_observation(&doc, &match_key, captured_at) {
            observations.push(stats);
        }
        // 2026-12-16: a research team_statistics teljes numerikus blokkja a
        // fact.match_team_stats key/value taraba (birtoklas, passzok, vedesek,
        // szogletek, belezo, tizlik stb.) - nem csak a 7 kanonikus mezo.
        let team_stats = crate::research_insight::team_stats_rows(&value);
        if !team_stats.is_empty() {
            observations.push(Observation {
                entity_kind: "match".into(),
                aspect: "match_team_stats".into(),
                natural_key: match_key.clone(),
                source_record_key: match_key.clone(),
                observed_at: captured_at,
                payload: json!({
                    "rows": team_stats
                        .iter()
                        .map(|(side, stat_key, value)| json!({
                            "side": side,
                            "stat_key": stat_key,
                            "value": value,
                        }))
                        .collect::<Vec<_>>()
                }),
            });
        }
        // S113: a research detail gazdag szekciói (preview, predikció, H2H,
        // tabella, sérülések, teljes odds, stadion) külön observationben.
        if let Some(payload) = crate::research_insight::insight_payload(&value) {
            observations.push(Observation {
                entity_kind: "match".into(),
                aspect: "match_insight".into(),
                natural_key: match_key.clone(),
                source_record_key: match_key.clone(),
                observed_at: captured_at,
                payload,
            });
        }
        // S181: a research detailben szereplő http(s) forráslinkek.
        if let Ok(value) = serde_json::from_slice::<serde_json::Value>(&raw.bytes)
            && let Some(payload) = crate::research_insight::link_payload(&value)
        {
            observations.push(Observation {
                entity_kind: "match".into(),
                aspect: "match_link".into(),
                natural_key: match_key.clone(),
                source_record_key: match_key.clone(),
                observed_at: captured_at,
                payload,
            });
        }
        Ok(observations)
    }

    /// Az odds-megfigyelés (a korábbi `odds:<uid>` parse tartalma).
    fn odds_observation(&self, doc: &DetailDoc, match_key: &str) -> Option<Observation> {
        let odds = doc.odds.as_ref()?;
        let phase = match odds.phase.as_deref() {
            Some("closing") => "closing",
            _ => "opening",
        };
        // Bookmaker: az első by_bookmaker kulcs (pl. tipplap), különben research.
        let bookmaker = odds
            .by_bookmaker
            .as_ref()
            .and_then(|m| m.keys().next())
            .cloned()
            .unwrap_or_else(|| SOURCE_SLUG.to_string());
        let markets = odds.markets.as_ref()?;
        let mut quotes = Vec::new();
        for (market_name, outcomes) in markets {
            let Some(outcomes) = outcomes.as_object() else {
                continue;
            };
            let (market, line) = normalize_market(market_name);
            for (outcome_name, price) in outcomes {
                let Some(price) = price.as_f64() else {
                    continue;
                };
                if !(1.0..=1000.0).contains(&price) {
                    continue;
                }
                let Some(outcome) = normalize_outcome(&market, outcome_name) else {
                    continue;
                };
                quotes.push(json!({
                    "bookmaker": bookmaker,
                    "market": market,
                    "outcome": outcome,
                    "line": line,
                    "phase": phase,
                    "price": price,
                }));
            }
        }
        if quotes.is_empty() {
            return None;
        }
        // A forrás-oldali megfigyelési idő (pl. "2026-11-18 17:46:23");
        // ha nem értelmezhető, a feldolgozás ideje lesz a rögzítés.
        let observed_at = odds
            .observed_at
            .as_deref()
            .and_then(|value| {
                chrono::NaiveDateTime::parse_from_str(value, "%Y-%m-%d %H:%M:%S").ok()
            })
            .map(|naive| naive.and_utc())
            .unwrap_or_else(Utc::now);
        let market_count = quotes
            .iter()
            .filter_map(|q| q.get("market").and_then(|m| m.as_str()))
            .collect::<BTreeSet<_>>()
            .len() as i64;
        Some(Observation {
            entity_kind: "match".into(),
            aspect: "match_odds".into(),
            natural_key: match_key.to_string(),
            // A napi match_core observation `source_record_key`-jével kell
            // egyeznie, különben az összeállítás nem kapcsolja a meccshez.
            source_record_key: match_key.to_string(),
            observed_at,
            payload: json!({
                "canonical_match_id": null,
                "quotes": quotes,
                "market_count": market_count,
            }),
        })
    }

    /// A `match_stats` megfigyelés: a `team_statistics` blokk kanonikus
    /// metrikái. Formázott/százalékos értéket nem találgatunk át.
    fn stats_observation(
        &self,
        doc: &DetailDoc,
        match_key: &str,
        captured_at: DateTime<Utc>,
    ) -> Option<Observation> {
        let ts = doc.team_statistics.as_ref()?;
        let (home, away) = if !ts.groups.is_empty() {
            (
                team_stats_from_groups(&ts.groups, true),
                team_stats_from_groups(&ts.groups, false),
            )
        } else if !ts.home.is_empty() || !ts.away.is_empty() {
            (
                team_stats_from_espn(&ts.home),
                team_stats_from_espn(&ts.away),
            )
        } else {
            return None;
        };
        if home.is_empty() && away.is_empty() {
            return None;
        }
        Some(Observation {
            entity_kind: "match".into(),
            aspect: "match_stats".into(),
            natural_key: match_key.to_string(),
            source_record_key: match_key.to_string(),
            observed_at: captured_at,
            payload: json!({
                "home_shots": home.shots,
                "away_shots": away.shots,
                "home_shots_on_target": home.shots_on_target,
                "away_shots_on_target": away.shots_on_target,
                "home_corners": home.corners,
                "away_corners": away.corners,
                "home_yellow": home.yellow,
                "away_yellow": away.yellow,
                "home_red": home.red,
                "away_red": away.red,
                "home_fouls": home.fouls,
                "away_fouls": away.fouls,
                "home_xg": home.xg,
                "away_xg": away.xg,
            }),
        })
    }
}

/// Az egyesített napi dokumentum csapat-ID-jének forrás-névtere.
///
/// A research napi dokumentum több forrást egyesít egy meccsbe (`uid` +
/// `source_ids`). A `teams` ID-párja nem mindig az `uid` forrásából jön:
/// mérve a 2026-12-21..24 napi dokumentumokon, a `forebet:` uid-ú, más
/// forrással is egyesített 14 meccsből 13 a livescore, 1 az espn névteret
/// használta (a forebet saját csapat-ID-i mások: forebet:6096 = Buqa'a
/// Amman, livescore:6096 = Avenir de La Marsa). Rossz prefix esetén a kulcs
/// ütközik egy másik csapattal, és a névváltozás-őr csendben eldobja a
/// megfigyelést.
fn team_source_prefix(m: &DayMatch) -> &str {
    let uid_prefix = m.uid.split(':').next().unwrap_or("research");
    if uid_prefix == "forebet"
        && let Some(ids) = &m.source_ids
    {
        if ids.livescore.is_some() {
            return "livescore";
        }
        if ids.espn.is_some() {
            return "espn";
        }
    }
    uid_prefix
}

/// S82: kér-e a nap meccse detail-fájlt?
///
/// Akkor igen, ha `coverage.odds` igaz, a `coverage.detail` értéke nem
/// `none` (tehát van részletes adat), vagy a meccs `data_tier` értéke
/// `enriched`. A hiányzó coverage/data_tier nem igényel detail jobot.
fn wants_detail(m: &DayMatch) -> bool {
    let odds = m.coverage.as_ref().map(|c| c.odds).unwrap_or(false);
    let has_detail = m
        .coverage
        .as_ref()
        .and_then(|c| c.detail.as_deref())
        .map(|value| !value.eq_ignore_ascii_case("none"))
        .unwrap_or(false);
    let enriched = m.data_tier.as_deref() == Some("enriched");
    odds || has_detail || enriched
}

/// A team_statistics egy kanonikus metrikája.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum StatMetric {
    Shots,
    ShotsOnTarget,
    Corners,
    Yellow,
    Red,
    Fouls,
    Xg,
}

/// `key` vagy `title` alapján felismert metrika; mindkettőt ékezet- és
/// írásjel-függetlenül hasonlítjuk (pl. `total_shots` = "Total shots").
fn metric_of(item: &StatItem) -> Option<StatMetric> {
    let folded = |value: &str| {
        value
            .chars()
            .filter(|c| c.is_ascii_alphanumeric())
            .flat_map(char::to_lowercase)
            .collect::<String>()
    };
    for candidate in [&item.key, &item.title].into_iter().flatten() {
        let metric = match folded(candidate).as_str() {
            "totalshots" => StatMetric::Shots,
            "shotsontarget" => StatMetric::ShotsOnTarget,
            "corners" => StatMetric::Corners,
            "yellowcards" => StatMetric::Yellow,
            "redcards" => StatMetric::Red,
            "fouls" | "foulscommitted" => StatMetric::Fouls,
            "expectedgoals" | "expectedgoalsxg" => StatMetric::Xg,
            _ => continue,
        };
        return Some(metric);
    }
    None
}

/// A `groups[].items[]` listából az egyik oldal hét metrikája.
///
/// Determinisztikus: a csoportok és a sorok forrás-sorrendjében az első
/// értelmezhető érték nyer (a duplikált kulcsok értéke a forrásban egyezik;
/// a group-header sorok értéke NULL, az nem nyer).
fn team_stats_from_groups(groups: &[StatGroup], is_home: bool) -> NormalizedTeamStats {
    let mut stats = NormalizedTeamStats::default();
    for group in groups {
        for item in &group.items {
            let Some(metric) = metric_of(item) else {
                continue;
            };
            let value = if is_home { &item.home } else { &item.away };
            let Some(value) = value.as_ref().filter(|v| !v.is_null()) else {
                continue;
            };
            match metric {
                StatMetric::Shots => stats.shots = stats.shots.or_else(|| int_value(value)),
                StatMetric::ShotsOnTarget => {
                    stats.shots_on_target = stats.shots_on_target.or_else(|| int_value(value))
                }
                StatMetric::Corners => stats.corners = stats.corners.or_else(|| int_value(value)),
                StatMetric::Yellow => stats.yellow = stats.yellow.or_else(|| int_value(value)),
                StatMetric::Red => stats.red = stats.red.or_else(|| int_value(value)),
                StatMetric::Fouls => stats.fouls = stats.fouls.or_else(|| int_value(value)),
                StatMetric::Xg => stats.xg = stats.xg.or_else(|| xg_value(value)),
            }
        }
    }
    stats
}

/// ESPN boxscore-sor -> NormalizedTeamStats (2026-12-16).
///
/// Az ESPN `name` kulcsai: totalShots, shotsOnTarget, wonCorners,
/// yellowCards, redCards, foulsCommitted, expectedGoals (ha adja).
fn team_stats_from_espn(rows: &[EspnStat]) -> NormalizedTeamStats {
    let mut stats = NormalizedTeamStats::default();
    for row in rows {
        let Some(name) = row.name.as_deref() else {
            continue;
        };
        let folded: String = name
            .chars()
            .filter(|c| c.is_ascii_alphanumeric())
            .flat_map(char::to_lowercase)
            .collect();
        let metric = match folded.as_str() {
            "totalshots" => StatMetric::Shots,
            "shotsontarget" => StatMetric::ShotsOnTarget,
            "woncorners" | "corners" => StatMetric::Corners,
            "yellowcards" => StatMetric::Yellow,
            "redcards" => StatMetric::Red,
            "foulscommitted" | "fouls" => StatMetric::Fouls,
            "expectedgoals" | "expectedgoalsxg" => StatMetric::Xg,
            _ => continue,
        };
        let text_value = row.display_value.clone().or_else(|| row.value.clone());
        let Some(value) = text_value.as_ref().filter(|v| !v.is_null()) else {
            continue;
        };
        match metric {
            StatMetric::Shots => stats.shots = stats.shots.or_else(|| int_text(value)),
            StatMetric::ShotsOnTarget => {
                stats.shots_on_target = stats.shots_on_target.or_else(|| int_text(value))
            }
            StatMetric::Corners => stats.corners = stats.corners.or_else(|| int_text(value)),
            StatMetric::Yellow => stats.yellow = stats.yellow.or_else(|| int_text(value)),
            StatMetric::Red => stats.red = stats.red.or_else(|| int_text(value)),
            StatMetric::Fouls => stats.fouls = stats.fouls.or_else(|| int_text(value)),
            StatMetric::Xg => stats.xg = stats.xg.or_else(|| xg_value(value)),
        }
    }
    stats
}

/// ESPN `displayValue` szöveges szám ("23") vagy JSON-szám: egész érték.
fn int_text(value: &serde_json::Value) -> Option<i32> {
    if let Some(number) = value.as_i64() {
        return i32::try_from(number).ok();
    }
    let text = value.as_str()?.trim();
    text.parse::<i32>().ok()
}

/// Egész statisztika-érték; csak JSON-szám, a formázott szöveg NULL marad.
fn int_value(value: &serde_json::Value) -> Option<i32> {
    i32::try_from(value.as_i64()?).ok()
}

/// xG-érték: JSON-szám vagy tiszta tizedestört-szöveg ("1.32"); százalékos
/// vagy más formázott szöveg nem értelmezhető (NULL, nem találgatunk).
fn xg_value(value: &serde_json::Value) -> Option<f64> {
    if let Some(number) = value.as_f64() {
        return Some(number);
    }
    let text = value.as_str()?.trim();
    if text.is_empty()
        || !text
            .chars()
            .all(|c| c.is_ascii_digit() || c == '.' || c == '-')
    {
        return None;
    }
    text.parse().ok()
}

/// A research `country` mezője lehet ISO3 (`GER`, `ENG`, `WAL`) vagy már
/// normalizált kód; a v2-ben a brit hazai nemzetek versenyei GB alatt élnek.
fn competition_country_code(raw_country: &str) -> String {
    let raw = raw_country.trim();
    let normalized = normalize_country_code(&raw.to_ascii_uppercase());
    match normalized.as_str() {
        "WAL" | "NIR" | "SCO" | "GB-SCT" | "GB-WLS" | "GB-NIR" | "ENG" => "GB".into(),
        other => other.into(),
    }
}

/// A research versenyneve és országa a v2 kanonikus versenyére képezve.
///
/// A research a `name` mezőben rövid, szponzor-szuffix nélküli nevet ad
/// (`Ligue 1`), a `display_name` a szponzoros változatot (`Ligue 1 McDonald's`).
/// A kanonikus név ezért elsődlegesen a `name`; a `display_name` csak fallback.
/// A brit hazai nemzetek ligái a v2-ben GB alatt, más néven élnek (S38b).
fn competition_identity(competition: &Competition) -> (String, String) {
    let base_name = if competition.name.trim().is_empty() {
        competition
            .display_name
            .as_deref()
            .unwrap_or("")
            .trim()
            .to_string()
    } else {
        competition.name.trim().to_string()
    };
    let raw_country = competition
        .country
        .as_deref()
        .map(str::trim)
        .filter(|code| !code.is_empty())
        .unwrap_or("INT");
    let name = base_name.trim();
    if let Some((canonical_name, canonical_country)) =
        competition_alias(raw_country, &name.to_ascii_lowercase())
    {
        return (canonical_name.to_string(), canonical_country.to_string());
    }
    let country_code = competition_country_code(raw_country);
    let name = if name.is_empty() {
        "Ismeretlen verseny".to_string()
    } else {
        name.to_string()
    };
    (name, country_code)
}

/// (research országkód, folded versenynév) → (kanonikus név, kanonikus országkód).
///
/// Csak dokumentált, egyértelmű átnevezések vannak itt: a brit hazai nemzetek
/// ligái (League 1/2 → League One/Two, Premiership → Scottish/NIFL Premiership,
/// walesi Premier League → Cymru Premier) és a spanyol LaLiga névforma.
/// Minden más azonos néven megy tovább (nincs találgatás).
const COMPETITION_ALIASES: &[(&str, &str, &str, &str)] = &[
    ("ENG", "league 1", "League One", "GB"),
    ("ENG", "league 2", "League Two", "GB"),
    ("ENG", "league one", "League One", "GB"),
    ("ENG", "league two", "League Two", "GB"),
    ("WAL", "premier league", "Cymru Premier", "GB"),
    ("WAL", "premier division", "Cymru Premier", "GB"),
    ("SCO", "premiership", "Scottish Premiership", "GB"),
    ("SCO", "championship", "Scottish Championship", "GB"),
    ("SCO", "league 1", "Scottish League One", "GB"),
    ("SCO", "league one", "Scottish League One", "GB"),
    ("SCO", "league 2", "Scottish League Two", "GB"),
    ("SCO", "league two", "Scottish League Two", "GB"),
    ("SCO", "swpl 1", "SWPL 1 - női", "GB"),
    ("NIR", "premiership", "NIFL Premiership", "GB"),
    ("NIR", "championship", "NIFL Championship", "GB"),
    ("ESP", "laliga", "La Liga", "ES"),
    ("ESP", "laliga2", "LaLiga 2", "ES"),
    ("ESP", "copa del rey - 1st round", "Copa del Rey", "ES"),
    // A research napi envelope a LiveScore-os CAF Confederation Cup meccseket
    // "Confederation Cup" néven adja (ország nélkül -> INT), az ESPN-eseket
    // "CAF Confederation Cup" néven. Ugyanaz a sorozat; alias nélkül két
    // külön verseny-entitás és duplikált meccsek keletkeztek (2026-12-20).
    ("INT", "confederation cup", "CAF Confederation Cup", "INT"),
];

/// Nemzetközi sorozatok nevei: a research tagekben felbontva jönnek
/// (pl. „Africa Cup of Nations Qualification Grp. A"), a v2-ben viszont egy
/// kanonikus selejtező-verseny él. Itt a csoport-taget eldobjuk.
fn international_alias(folded_name: &str) -> Option<(&'static str, &'static str)> {
    if folded_name == "afcon qualifying"
        || folded_name.starts_with("africa cup of nations qualification")
    {
        Some(("Afrikai Nemzetek Kupája - Selejtező", "INT"))
    } else if folded_name == "mens international friendly" {
        Some(("Friendlies", "INT"))
    } else {
        None
    }
}

fn competition_alias(raw_country: &str, folded_name: &str) -> Option<(&'static str, &'static str)> {
    if let Some(alias) = international_alias(folded_name) {
        return Some(alias);
    }
    let code = raw_country.trim().to_ascii_uppercase();
    COMPETITION_ALIASES
        .iter()
        .find(|(country, name, _, _)| *country == code && *name == folded_name)
        .map(|(_, _, canonical, canonical_country)| (*canonical, *canonical_country))
}

pub(crate) fn name_has_women_marker(name: &str) -> bool {
    let lower = name.to_lowercase();
    let marked = [
        "(w)",
        "(női)",
        "női",
        " women",
        "women's",
        "wfc",
        "femin",
        "femenil",
        "femenina",
        "femenino",
        "femminile",
        "frauen",
        "vrouwen",
        "damen",
        "damer",
        "kvinde",
        "kvinne",
        "ladies",
        "girls",
    ]
    .iter()
    .any(|marker| lower.contains(marker));
    marked || lower.ends_with(" w")
}

/// A verseny referencia-blokkjának `list_type` mezőjét is figyelembe vevő
/// kontextus. A forrás `list_type = "women"` jelzése akkor is női ágat ad,
/// ha a versenynévben nincs női szó (pl. Copa de la Reina).
pub(crate) fn team_context_with_reference(
    competition_name: &str,
    team_name: &str,
    list_type: Option<&str>,
) -> (&'static str, &'static str, &'static str) {
    let list_type = list_type.map(str::trim);
    if list_type.is_some_and(|value| value.eq_ignore_ascii_case("women")) {
        return ("female", "senior", "women");
    }
    if list_type.is_some_and(|value| value.eq_ignore_ascii_case("youth")) {
        let base = team_context_with_name(competition_name, team_name);
        if base.0 == "female" {
            return base;
        }
        return ("male", "youth", "youth");
    }
    team_context_with_name(competition_name, team_name)
}

pub(crate) fn team_context_with_name(
    competition_name: &str,
    team_name: &str,
) -> (&'static str, &'static str, &'static str) {
    let base = team_context(competition_name);
    if base.0 == "female" || name_has_women_marker(team_name) {
        return ("female", "senior", "women");
    }
    if base.1 == "youth" {
        return base;
    }
    let lower = team_name.to_lowercase();
    for group in ["u23", "u21", "u20", "u19", "u18", "u17", "u16", "u15"] {
        if lower.contains(group) {
            return ("male", "youth", "youth");
        }
    }
    base
}

fn team_context(competition_name: &str) -> (&'static str, &'static str, &'static str) {
    let lower = competition_name.to_lowercase();
    let women = [
        "(w)",
        "women",
        "női",
        "frauen",
        "vrouwen",
        "feminine",
        "féminine",
        "femenine",
        "femenina",
        "femenino",
        "femenil",
        "feminin",
        "femminile",
        "dames",
        "kvinde",
        "damallsvenskan",
        "nwsl",
        "wsl",
        "swpl",
        "we league",
        "toppserien",
        "ncaaw",
        "primera division femenina",
        "a-league women",
        "uwcl",
        // S317: az ESPN a francia női élvonalat „Première Ligue" néven adja
        // (a férfi liga „Ligue 1"). A név önmagában női ligát jelöl; enélkül
        // a forrás csapatai férfiként oldódtak fel, és a női meccs a férfi
        // Ligue 1 alá került.
        "première ligue",
        "premiere ligue",
        // 2026-12-20: a spanyol női kupa nevében nincs női jelölő (`reina`
        // = királynő); a forrás `list_type` mellett a név-marker is védi a
        // régi envelope-ek és a normalizált csoportosítás útját.
        "copa de la reina",
    ]
    .iter()
    .any(|marker| lower.contains(marker));
    // A spanyol női Liga F pontos névforma: a puszta „liga f" részstring
    // korábban a férfi Liga FPD (Costa Rica) és Liga FUTVE (Venezuela)
    // versenyeket is nőiként jelölte meg. Csak önálló „liga" + „f" token
    // számít, így a Liga FPD / Liga FUTVE férfi marad.
    let tokens: Vec<&str> = lower
        .split(|c: char| !c.is_alphanumeric())
        .filter(|part| !part.is_empty())
        .collect();
    let liga_f = tokens.windows(2).any(|pair| pair == ["liga", "f"]);
    if women || liga_f {
        return ("female", "senior", "women");
    }
    // A kanonikus age_group csak `senior` / `youth`: a forrás U15–U21 tokenjei
    // nem kerülhetnek be önálló értékként, mert azok párhuzamos (XX/u17 stb.)
    // csapatentitásokat hoznak létre a meglévő youth entitások mellett.
    for group in ["u23", "u21", "u20", "u19", "u18", "u17", "u16", "u15"] {
        if lower.contains(group) {
            return ("male", "youth", "youth");
        }
    }
    ("male", "senior", "senior")
}

/// A `match_environment` observation payloadja az API-kontraktus mezőneveivel
/// (S90). A hiányzó adat `null`, soha nem 0; az üres/whitespace szöveg is
/// `null`. A DB CHECK-jei miatt a tartományon kívüli kapacitás és százalék
/// `null` (nem hackelünk érvényes értéket).
fn environment_payload(venue: Option<&Venue>, weather: Option<&Weather>) -> serde_json::Value {
    let coordinates = venue.and_then(|venue| venue.coordinates.as_ref());
    json!({
        "venue_name": venue.and_then(|venue| non_empty(venue.name.as_deref())),
        "venue_city": venue.and_then(|venue| non_empty(venue.city.as_deref())),
        "venue_country": venue.and_then(|venue| non_empty(venue.country.as_deref())),
        "venue_capacity": venue
            .and_then(|venue| venue.capacity)
            .filter(|capacity| *capacity >= 0),
        "venue_surface": venue.and_then(|venue| non_empty(venue.surface.as_deref())),
        "venue_lat": coordinates.and_then(|coordinates| coordinates.lat),
        "venue_lon": coordinates.and_then(|coordinates| coordinates.long),
        // A forrás szerződése Celsius-fok; a `unit` mező csak jelzés, más
        // egységet nem konvertálunk (a DB-oszlop is Celsius).
        "temperature_c": weather.and_then(|weather| weather.temperature_c),
        "weather_description": weather.and_then(|weather| non_empty(weather.description.as_deref())),
        "wind_speed": weather.and_then(|weather| weather.wind_speed),
        "wind_direction": weather.and_then(|weather| non_empty(weather.wind_direction.as_deref())),
        "humidity_pct": weather
            .and_then(|weather| weather.humidity_pct)
            .filter(|pct| (0..=100).contains(pct)),
        "precipitation": weather.and_then(|weather| weather.precipitation),
        "cloud_cover_pct": weather
            .and_then(|weather| weather.cloud_cover_pct)
            .filter(|pct| (0..=100).contains(pct)),
        "weather_observed_at": weather.and_then(|weather| weather.observed_at),
    })
}

/// Üres vagy csak whitespace-ből álló szöveg → `None` (a payload `null`).
fn non_empty(value: Option<&str>) -> Option<&str> {
    value.map(str::trim).filter(|value| !value.is_empty())
}

fn season_label(kickoff_at: DateTime<Utc>) -> String {
    let year = kickoff_at.year();
    let month = kickoff_at.month();
    if month >= 7 {
        format!("{year}/{:02}", (year + 1) % 100)
    } else {
        format!("{}/{:02}", year - 1, year % 100)
    }
}

/// A research `status` kanonikus státuszra képezése. A terminális `label`
/// elsőbbséget élvez a `code`-dal szemben: a forrás az `Aband.`/`AW` címkét
/// néha `code: "live"` mellett adja, és a kód alapján a meccs örökre `live`
/// maradna (S230). Nem terminális címke (pl. `63'`, `FT`) nem írja felül a kódot.
fn canonical_status(status: &Status) -> &'static str {
    if let Some(label) = status.label.as_deref()
        && let Some(mapped) = terminal_status_from_label(label)
    {
        return mapped;
    }
    match status.code.as_str() {
        "finished" => "finished",
        "live" => "live",
        "postponed" => "postponed",
        // A kanonikus szótár a "canceled" írásmódot használja
        // (a DB CHECK is ezt engedi); a research "cancelled"-t ad.
        "cancelled" | "canceled" => "canceled",
        "abandoned" => "abandoned",
        "awarded" => "awarded",
        _ => "scheduled",
    }
}

/// A research terminális címkéi (`Aband.`, `AW`) és a hosszú alakjaik.
/// A pontot és a kis/nagybetűt elhagyjuk; minden más címke `None`.
fn terminal_status_from_label(label: &str) -> Option<&'static str> {
    let normalized = label.trim().trim_end_matches('.').to_ascii_lowercase();
    match normalized.as_str() {
        "aband" | "abandoned" => Some("abandoned"),
        "aw" | "awarded" => Some("awarded"),
        _ => None,
    }
}

fn result_payload(status: &str, score: Option<&Score>) -> Option<serde_json::Value> {
    if !matches!(status, "finished" | "awarded") {
        return None;
    }
    let score = score?;
    let (home, away) = (score.home?, score.away?);
    let (home_ht, away_ht) = match score.halftime.as_ref() {
        Some(ht) => (ht.home, ht.away),
        None => (None, None),
    };
    Some(json!({
        "home_ft": home,
        "away_ft": away,
        "home_ht": home_ht,
        "away_ht": away_ht,
    }))
}

fn normalize_market(market: &str) -> (String, f64) {
    match market {
        "1X2" | "1x2" => ("1x2".into(), 0.0),
        "BTTS" | "btts" => ("btts".into(), 0.0),
        "DC" | "dc" => ("dc".into(), 0.0),
        other => {
            if let Some(line) = other
                .strip_prefix("OU")
                .or_else(|| other.strip_prefix("ou"))
                .and_then(|value| value.parse::<f64>().ok())
            {
                ("ou".into(), line)
            } else {
                (other.to_lowercase(), 0.0)
            }
        }
    }
}

/// A normalizált market-névből (1x2/btts/dc/ou) és a forrás kimeneteléből
/// képezi a v2 kanonikus kimenetel-kódot. Az ismeretlen kimeneteleket kihagyjuk.
fn normalize_outcome(market: &str, outcome: &str) -> Option<String> {
    let outcome = outcome.to_lowercase();
    let mapped = match (market, outcome.as_str()) {
        ("1x2", "home") => "home",
        ("1x2", "draw") => "draw",
        ("1x2", "away") => "away",
        ("btts", "yes") => "yes",
        ("btts", "no") => "no",
        ("dc", "hd") => "home_draw",
        ("dc", "ha") => "home_away",
        ("dc", "da") => "draw_away",
        ("ou", "over") => "over",
        ("ou", "under") => "under",
        _ => return None,
    };
    Some(mapped.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn competition(name: &str, display: Option<&str>, country: Option<&str>) -> Competition {
        Competition {
            name: name.into(),
            display_name: display.map(str::to_string),
            country: country.map(str::to_string),
            country_name: None,
            round: None,
            reference: None,
        }
    }

    #[test]
    fn welsh_premier_league_is_cymru_premier_not_the_english_league() {
        let identity = competition_identity(&competition(
            "Premier League",
            Some("Premier League"),
            Some("WAL"),
        ));
        assert_eq!(identity, ("Cymru Premier".to_string(), "GB".to_string()));
    }

    #[test]
    fn english_and_scottish_division_names_are_canonicalised() {
        assert_eq!(
            competition_identity(&competition("League 1", None, Some("ENG"))),
            ("League One".to_string(), "GB".to_string())
        );
        assert_eq!(
            competition_identity(&competition("Premiership", None, Some("SCO"))),
            ("Scottish Premiership".to_string(), "GB".to_string())
        );
        assert_eq!(
            competition_identity(&competition("Premiership", None, Some("NIR"))),
            ("NIFL Premiership".to_string(), "GB".to_string())
        );
    }

    #[test]
    fn spanish_laliga_names_are_canonicalised() {
        assert_eq!(
            competition_identity(&competition("LaLiga", None, Some("ESP"))),
            ("La Liga".to_string(), "ES".to_string())
        );
        assert_eq!(
            competition_identity(&competition("LaLiga2", None, Some("ESP"))),
            ("LaLiga 2".to_string(), "ES".to_string())
        );
    }

    #[test]
    fn sponsor_suffix_of_display_name_is_not_used_when_name_exists() {
        let identity = competition_identity(&competition(
            "Ligue 1",
            Some("Ligue 1 McDonald's"),
            Some("FRA"),
        ));
        assert_eq!(identity, ("Ligue 1".to_string(), "FR".to_string()));
    }

    #[test]
    fn international_qualification_groups_fold_into_one_canonical_competition() {
        let a = competition_identity(&competition(
            "Africa Cup of Nations Qualification Grp. A",
            None,
            Some("INT"),
        ));
        let b = competition_identity(&competition("AFCON Qualifying", None, Some("INT")));
        assert_eq!(a.0, "Afrikai Nemzetek Kupája - Selejtező");
        assert_eq!(b.0, "Afrikai Nemzetek Kupája - Selejtező");
        assert_eq!(a.1, "INT");
        assert_eq!(b.1, "INT");
    }

    #[test]
    fn unknown_competition_passes_through_with_normalised_country() {
        let identity = competition_identity(&competition("FNL", None, Some("CZE")));
        assert_eq!(identity, ("FNL".to_string(), "CZ".to_string()));
    }

    #[test]
    fn women_and_youth_competitions_are_flagged() {
        assert_eq!(team_context("SWPL 1").0, "female");
        assert_eq!(team_context("WE League").0, "female");
        assert_eq!(team_context("NWSL").0, "female");
        // S96: a holland és a szó eleji „Women's" alakok is női kontextust adnak,
        // különben a női liga csapatai férfi entitásra oldódnak.
        assert_eq!(team_context("Eredivisie Vrouwen").0, "female");
        assert_eq!(team_context("Women's FA Cup").0, "female");
        assert_eq!(team_context("Première Ligue Féminine").0, "female");
        // S317: az ESPN a francia női élvonalat „Première Ligue" néven adja.
        assert_eq!(team_context("Première Ligue").0, "female");
        assert_eq!(team_context("Premiere Ligue").0, "female");
        assert_eq!(team_context("Eredivisie").0, "male");
        assert_eq!(team_context("Premier League").0, "male");
        // A forrás U18 tokenje a kanonikus `youth` age_group-ra képeződik.
        assert_eq!(team_context("Premier League U18").1, "youth");
        assert_eq!(team_context("Premier League").2, "senior");
    }

    #[test]
    fn copa_de_la_reina_is_a_womens_competition() {
        // 2026-12-20: a névben nincs női jelölő, mégis női kupa; a forrás
        // list_type mezője mellett a név-marker is női ágat ad.
        assert_eq!(team_context("Copa de la Reina").0, "female");
        assert_eq!(
            team_context_with_name("Copa de la Reina", "Alavés").0,
            "female"
        );
        assert_eq!(
            team_context_with_reference("Cupa Necunoscută", "Alavés", Some("women")),
            ("female", "senior", "women")
        );
        assert_eq!(
            team_context_with_reference("Cupa Necunoscută", "Alavés", None),
            ("male", "senior", "senior")
        );
        // A forrás `list_type = "youth"` jelzése akkor is utánpótlást ad, ha
        // a versenynévben/teamnévben nincs U-jelölő; a női névjelölő nyer.
        assert_eq!(
            team_context_with_reference("Campionato Primavera 1", "Juventus", Some("youth")),
            ("male", "youth", "youth")
        );
        assert_eq!(
            team_context_with_reference("Campionato Primavera 1", "Juventus W", Some("youth")),
            ("female", "senior", "women")
        );
    }

    #[test]
    fn confederation_cup_livescore_name_maps_to_canonical_caf_competition() {
        let livescore = competition_identity(&competition("Confederation Cup", None, None));
        let espn = competition_identity(&competition("CAF Confederation Cup", None, Some("INT")));
        assert_eq!(
            livescore,
            ("CAF Confederation Cup".to_string(), "INT".to_string())
        );
        assert_eq!(
            espn,
            ("CAF Confederation Cup".to_string(), "INT".to_string())
        );
    }

    #[test]
    fn daily_reference_women_list_type_sets_team_identity_context() {
        let raw = RawPayload {
            bytes: serde_json::json!({
                "meta": {"generated_at": "2026-12-20T09:06:00Z"},
                "data": [{
                    "uid": "espn:401936916",
                    "kickoff": {"utc": "2026-12-20T11:00:00Z"},
                    "status": {"code": "scheduled"},
                    "competition": {
                        "name": "Copa de la Reina",
                        "country": "ESP",
                        "reference": {"list_type": "women"}
                    },
                    "teams": {
                        "home": {"id": "21378", "name": "Alavés"},
                        "away": {"id": "20093", "name": "Atlético Madrid"}
                    }
                }]
            })
            .to_string()
            .into_bytes(),
            content_type: "application/json".into(),
            http_status: 200,
            fetched_at: chrono::Utc::now(),
            sha256: String::new(),
        };
        let ctx = ParseCtx {
            requested_date: chrono::NaiveDate::from_ymd_opt(2026, 12, 20).unwrap(),
            request_key: "day:2026-12-20".into(),
        };
        let observations = ResearchAdapter::new(PathBuf::from("/tmp"))
            .parse(&raw, &ctx)
            .expect("parse_day");
        let teams: Vec<_> = observations
            .iter()
            .filter(|o| o.entity_kind == "team" && o.aspect == "team_identity")
            .collect();
        assert_eq!(teams.len(), 2);
        for team in teams {
            assert_eq!(
                team.payload
                    .get("competition_list_type")
                    .and_then(|v| v.as_str()),
                Some("women")
            );
            assert_eq!(
                team.payload.get("gender").and_then(|v| v.as_str()),
                Some("female")
            );
            assert_eq!(
                team.payload.get("age_group").and_then(|v| v.as_str()),
                Some("senior")
            );
            assert_eq!(
                team.payload.get("branch").and_then(|v| v.as_str()),
                Some("women")
            );
        }
    }

    #[test]
    fn team_name_markers_and_femenil_override_default_male_context() {
        // A spanyol Liga F pontos névforma női, de a „liga f" részstring
        // nem ragadhat a férfi Liga FPD / Liga FUTVE versenyekre.
        assert_eq!(team_context("Liga F").0, "female");
        assert_eq!(team_context("Liga FPD").0, "male");
        assert_eq!(team_context("Liga FUTVE").0, "male");
        assert_eq!(team_context("Liga FUTVE Femenina").0, "female");
        assert_eq!(team_context("Liga MX Femenil").0, "female");
        assert_eq!(
            team_context_with_name("Coupe de France", "Arsenal W").0,
            "female"
        );
        assert_eq!(
            team_context_with_name("Coupe de France", "Paris FC (W)").2,
            "women"
        );
        assert_eq!(
            team_context_with_name("Elitedivisionen", "Fortuna Hjørring (W)").0,
            "female"
        );
        assert_eq!(team_context_with_name("Ligue 1", "Lens").0, "male");
        assert_eq!(
            team_context_with_name("Premier League U18", "Arsenal U18").1,
            "youth"
        );
    }

    /// R1.1: a stabil esemény-ID-k eljutnak a match_events payloadba is, hogy
    /// a canonicalize a meglévő `player_source_id` oszlopokba írja őket.
    /// S134: a research `status.minute` megérkezik az ingestbe; a kliens
    /// ennek hiányában csak a kezdésből tud becsülni.
    #[test]
    fn status_minute_survives_deserialisation() {
        let live: Status = serde_json::from_str(r#"{"code":"live","minute":87}"#).unwrap();
        assert_eq!(live.minute, Some(87));
        let finished: Status = serde_json::from_str(r#"{"code":"finished"}"#).unwrap();
        assert_eq!(finished.minute, None);
    }

    /// 2026-12-18: az élő pontszám (`score.live`) a napi envelope-ból
    /// deszerializálható, a lezárt `score.home/away` érintetlen marad.
    #[test]
    fn live_score_deserialises_next_to_final_score() {
        let live: Score = serde_json::from_str(
            r#"{"home":null,"away":null,"live":{"home":2,"away":1},
                "halftime":{"home":1,"away":0},"halftime_source":"livescore"}"#,
        )
        .unwrap();
        assert_eq!(live.home, None);
        assert_eq!(live.away, None);
        let live_score = live.live.expect("live blokk");
        assert_eq!(live_score.home, Some(2));
        assert_eq!(live_score.away, Some(1));

        // Régi envelope: nincs `live` kulcs -> None, nem hiba.
        let old: Score = serde_json::from_str(r#"{"home":3,"away":0,"halftime":null}"#).unwrap();
        assert!(old.live.is_none());
        assert_eq!(old.home, Some(3));
    }

    /// S230: a forrás a terminális címkét (`Aband.`, `AW`) `code: "live"`
    /// mellett is adhatja; a címke ilyenkor a mérvadó.
    #[test]
    fn terminal_label_overrides_live_code() {
        let abandoned: Status =
            serde_json::from_str(r#"{"code":"live","label":"Aband.","minute":63}"#).unwrap();
        assert_eq!(canonical_status(&abandoned), "abandoned");

        let awarded: Status = serde_json::from_str(r#"{"code":"live","label":"AW"}"#).unwrap();
        assert_eq!(canonical_status(&awarded), "awarded");

        let abandoned_long: Status =
            serde_json::from_str(r#"{"code":"live","label":"Abandoned"}"#).unwrap();
        assert_eq!(canonical_status(&abandoned_long), "abandoned");
    }

    /// Nem terminális címke nem írhatja felül a kódot.
    #[test]
    fn non_terminal_label_keeps_the_code() {
        let live: Status =
            serde_json::from_str(r#"{"code":"live","label":"63'","minute":63}"#).unwrap();
        assert_eq!(canonical_status(&live), "live");

        let finished: Status = serde_json::from_str(r#"{"code":"finished","label":"FT"}"#).unwrap();
        assert_eq!(canonical_status(&finished), "finished");
    }

    /// Döntés (2026-12-03): az `Int.` (interrupted / félbeszakított) NEM
    /// terminális címke. A meccs folytatódhat, ezért a kód (`live`) marad az
    /// irányadó, és nem gyártunk `abandoned`/`awarded` állapotot eredmény nélkül.
    #[test]
    fn u23_team_name_is_youth_context() {
        assert_eq!(
            team_context_with_name("Premier League 2", "Aston Villa U23s"),
            ("male", "youth", "youth")
        );
        assert_eq!(
            team_context_with_name("Premier League 2", "West Brom U23s"),
            ("male", "youth", "youth")
        );
    }

    #[test]
    fn interrupted_label_is_not_terminal() {
        let interrupted: Status =
            serde_json::from_str(r#"{"code":"live","label":"Int.","minute":null}"#).unwrap();
        assert_eq!(canonical_status(&interrupted), "live");
        assert_eq!(terminal_status_from_label("Int."), None);
        assert_eq!(terminal_status_from_label("Int"), None);
    }

    #[test]
    fn espn_team_statistics_is_parsed_not_dropped() {
        // 2026-12-01 ota a FotMob 403, csak az ESPN megy: a team_statistics
        // formaja {"home":[{name,displayValue}],"away":[...]}, NEM groups.
        // A regi struct ezt eldobta -> 0 match_stats observation.
        let raw = serde_json::json!({
            "team_statistics": {
                "home": [
                    {"name": "foulsCommitted", "label": "Fouls", "displayValue": "11"},
                    {"name": "yellowCards", "label": "Yellow Cards", "displayValue": "2"},
                    {"name": "wonCorners", "label": "Corner Kicks", "displayValue": "9"},
                    {"name": "totalShots", "label": "Shots", "displayValue": "23"},
                    {"name": "shotsOnTarget", "label": "Shots on Target", "displayValue": "7"},
                    {"name": "expectedGoals", "label": "Expected Goals", "displayValue": "1.85"}
                ],
                "away": [
                    {"name": "foulsCommitted", "displayValue": "6"},
                    {"name": "totalShots", "displayValue": "3"}
                ]
            }
        });
        let doc: DetailDoc = serde_json::from_value(raw).unwrap();
        let ts = doc.team_statistics.as_ref().unwrap();
        assert!(!ts.groups.is_empty() || !ts.home.is_empty());
        let h = team_stats_from_espn(&ts.home);
        let a = team_stats_from_espn(&ts.away);
        assert_eq!(h.shots, Some(23));
        assert_eq!(h.shots_on_target, Some(7));
        assert_eq!(h.corners, Some(9));
        assert_eq!(h.yellow, Some(2));
        assert_eq!(h.fouls, Some(11));
        assert_eq!(h.xg, Some(1.85));
        assert_eq!(a.shots, Some(3));
        assert!(h == h && !h.is_empty());
    }

    #[test]
    fn fotmob_groups_format_still_parses() {
        // A regi (FotMob) format ne toerjen el.
        let raw = serde_json::json!({
            "team_statistics": {
                "groups": [{"items": [
                    {"key": "totalShots", "title": "Total shots", "home": 10, "away": 5},
                    {"key": "expectedGoals", "title": "Expected goals (xG)", "home": "1.20", "away": "0.80"}
                ]}],
                "home": [], "away": []
            }
        });
        let doc: DetailDoc = serde_json::from_value(raw).unwrap();
        let ts = doc.team_statistics.as_ref().unwrap();
        assert!(!ts.groups.is_empty());
        let h = team_stats_from_groups(&ts.groups, true);
        assert_eq!(h.shots, Some(10));
        assert_eq!(h.xg, Some(1.20));
    }
}
