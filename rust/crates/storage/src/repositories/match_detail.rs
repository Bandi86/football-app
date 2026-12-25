//! Meccs-részletező (S10): egy kanonikus meccs teljes, ellenőrzött képe —
//! eredmény-bontás, statisztika, játékvezető, odds-lánc + trust, Elo és a
//! publikálási kapu állapota. A napi listánál részletesebb, de ugyanazokat
//! a bizalmi mezőket használja.

use anyhow::Result;
use chrono::{DateTime, NaiveDate, Utc};
use sqlx::PgPool;
use uuid::Uuid;

#[derive(Debug, Clone, serde::Serialize, serde::Deserialize, utoipa::ToSchema)]
pub struct MatchDetailRow {
    pub id: Uuid,
    pub kickoff_at: DateTime<Utc>,
    pub kickoff_precision: String,
    /// A meccs versenyének időzónája (a helyi megjelenítéshez, pl. kezdés-idő).
    pub competition_timezone: Option<String>,
    pub status: String,
    pub round_label: Option<String>,
    pub competition_id: Uuid,
    /// A hazai/vendég csapat kanonikus azonosítója — a kliens entitáslinkjeihez.
    pub home_team_id: Uuid,
    pub away_team_id: Uuid,
    pub competition_name: String,
    pub country_code: Option<String>,
    pub country_name: Option<String>,
    pub tier: i16,
    pub priority: i32,
    pub season_label: String,
    pub home_name: String,
    pub away_name: String,
    pub home_logo: Option<String>,
    pub away_logo: Option<String>,
    pub home_elo: Option<f64>,
    pub away_elo: Option<f64>,
    pub home_ft: Option<i16>,
    pub away_ft: Option<i16>,
    pub home_ht: Option<i16>,
    pub away_ht: Option<i16>,
    pub home_et: Option<i16>,
    pub away_et: Option<i16>,
    pub home_pens: Option<i16>,
    pub away_pens: Option<i16>,
    pub decided_by: Option<String>,
    pub referee: Option<String>,
    /// A stadion a legjobb forrású pillanatképből (S90); nincs adat → `null`.
    pub venue: Option<VenueRow>,
    /// Az időjárás a legjobb forrású pillanatképből (S90); nincs adat → `null`.
    pub weather: Option<WeatherRow>,
    pub stats_source: Option<String>,
    pub stats_captured_at: Option<DateTime<Utc>>,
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
    #[schema(value_type = Option<football_domain::trust::OddsValues>)]
    pub odds: Option<serde_json::Value>,
    pub market_count: Option<i32>,
    pub odds_source: Option<String>,
    pub odds_captured_at: Option<DateTime<Utc>>,
    pub odds_trust_state: Option<String>,
    pub gate_state: Option<String>,
    #[schema(value_type = Option<Vec<football_domain::verification::Finding>>)]
    pub gate_blockers: Option<serde_json::Value>,
    pub gate_evaluated_at: Option<DateTime<Utc>>,
    pub gate_rule_set_version: Option<String>,
    pub publish_date: Option<NaiveDate>,
    /// Az utolsó öt lejátszott meccs a hazai csapattól (a meccs kezdete előtt).
    #[serde(default)]
    pub home_form: Vec<FormEntry>,
    /// Az utolsó öt lejátszott meccs a vendég csapattól (a meccs kezdete előtt).
    #[serde(default)]
    pub away_form: Vec<FormEntry>,
    /// Az utolsó öt egymás elleni meccs (a meccs kezdete előtt).
    #[serde(default)]
    pub head_to_head: Vec<HeadToHeadEntry>,
    /// S221: a fenti H2H-listából számolt összesítő, `coverage` mezővel.
    /// Régi válaszokból hiányozhat → `null`.
    #[serde(default)]
    pub h2h_summary: Option<H2HSummary>,
    /// S234: a hazai csapat utolsó öt meccséből számolt pre-match mutatók.
    #[serde(default)]
    pub home_prematch: PrematchStats,
    /// S234: a vendég csapat pre-match mutatói.
    #[serde(default)]
    pub away_prematch: PrematchStats,
    /// A hazai csapat következő legfeljebb három meccse.
    #[serde(default)]
    pub home_next: Vec<NextMatchEntry>,
    /// A vendég csapat következő legfeljebb három meccse.
    #[serde(default)]
    pub away_next: Vec<NextMatchEntry>,
    /// A hazai csapat helyezése a verseny aktuális tabelláján (opcionális).
    #[serde(default)]
    pub home_position: Option<i64>,
    /// A vendég csapat helyezése a verseny aktuális tabelláján (opcionális).
    #[serde(default)]
    pub away_position: Option<i64>,
    /// A tabella kivágása a két csapat helyezése körül (opcionális).
    #[serde(default)]
    pub table_slice: Vec<crate::repositories::competition::CompetitionStandingRow>,
    /// A meccs eseményei (S82, research forrás): perc szerint növekvő,
    /// azonos percen belül a forrás sorrendje (`incident_no`) dönt.
    /// Üres esetén is üres tömb, nem `null`.
    #[serde(default)]
    pub incidents: Vec<MatchIncidentRow>,
    /// S113: research gazdag szekciói (forrással és rögzítési idővel).
    /// Régi válaszoknál a kulcs hiányozhat → `null`.
    #[serde(default)]
    pub insight: Option<serde_json::Value>,
    /// S181: a researchből eltárolt kattintható források; hiány esetén üres lista.
    #[serde(default)]
    pub links: Vec<crate::repositories::match_link::MatchLinkRow>,
}

/// A stadion a részletező válaszban (S90). A venue nem kanonikus entitás,
/// ezért itt csak a forrás által adott, ember által olvasható adatok vannak.
/// Minden mező opcionális: a hiányzó adat `null`, soha nem 0.
#[derive(Debug, Clone, serde::Serialize, serde::Deserialize, utoipa::ToSchema)]
pub struct VenueRow {
    pub name: Option<String>,
    pub city: Option<String>,
    pub country: Option<String>,
    pub capacity: Option<i32>,
    pub surface: Option<String>,
}

/// Az időjárás a részletező válaszban (S90); hiányzó adat `null`.
#[derive(Debug, Clone, serde::Serialize, serde::Deserialize, utoipa::ToSchema)]
pub struct WeatherRow {
    /// Celsius-fok; a forrás szerződése szerint (a `unit` mezőt nem adjuk ki).
    pub temperature_c: Option<f64>,
    pub description: Option<String>,
    pub wind_speed: Option<f64>,
    pub wind_direction: Option<String>,
    pub humidity_pct: Option<i32>,
    pub precipitation: Option<f64>,
    pub cloud_cover_pct: Option<i32>,
    pub observed_at: Option<DateTime<Utc>>,
}

/// Egy meccs-esemény a részletező válaszban (S82).
#[derive(Debug, Clone, serde::Serialize, serde::Deserialize, utoipa::ToSchema)]
pub struct MatchIncidentRow {
    /// A perc; hiányzó adat → `null` (a félidő/hosszabbítás jelzőknél lehet).
    pub minute: Option<i32>,
    /// A forrás esemény-típusa (`Goal`, `Card`, `Substitution`, `Half`, ...).
    pub incident_type: String,
    /// `home` | `away`; ismeretlen oldal → `null`.
    pub side: Option<String>,
    pub player_name: Option<String>,
    pub related_player_name: Option<String>,
    pub detail: Option<String>,
    pub score_after_home: Option<i16>,
    pub score_after_away: Option<i16>,
}

/// A meccs eseményei: `minute` szerint növekvő (a NULL a végére kerül),
/// azon belül az `incident_no` (forrás-sorrend) dönt. Az `source_id` csak
/// determinisztikus végső döntetlen-feltörés (ma egy forrás ír ide).
async fn fetch_match_incidents(pool: &PgPool, match_id: Uuid) -> Result<Vec<MatchIncidentRow>> {
    let rows = sqlx::query_as::<_, MatchIncidentDbRow>(
        "SELECT minute, incident_type, side, player_name, related_player_name,
                detail, score_after_home, score_after_away
         FROM fact.match_incidents
         WHERE match_id = $1
         ORDER BY minute ASC NULLS LAST, incident_no ASC, source_id",
    )
    .bind(match_id)
    .fetch_all(pool)
    .await?;
    Ok(rows.into_iter().map(Into::into).collect())
}

#[derive(sqlx::FromRow)]
struct MatchIncidentDbRow {
    minute: Option<i32>,
    incident_type: String,
    side: Option<String>,
    player_name: Option<String>,
    related_player_name: Option<String>,
    detail: Option<String>,
    score_after_home: Option<i16>,
    score_after_away: Option<i16>,
}

impl From<MatchIncidentDbRow> for MatchIncidentRow {
    fn from(row: MatchIncidentDbRow) -> Self {
        Self {
            minute: row.minute,
            incident_type: row.incident_type,
            side: row.side,
            player_name: row.player_name,
            related_player_name: row.related_player_name,
            detail: row.detail,
            score_after_home: row.score_after_home,
            score_after_away: row.score_after_away,
        }
    }
}

/// A meccs részletező sora + az események (S82).
///
/// Statisztika: forrás-preferencia `research` először, aztán a legfrissebb
/// rögzítés (`captured_at DESC`); események: `minute ASC`, majd
/// `incident_no ASC`. Üres esemény-lista esetén is üres tömböt ad.
pub async fn fetch_match_detail(pool: &PgPool, match_id: Uuid) -> Result<Option<MatchDetailRow>> {
    let row = sqlx::query_as::<_, MatchDetailDbRow>(
        "SELECT
            m.id,
            m.kickoff_at,
            m.kickoff_precision,
            m.competition_timezone,
            m.status,
            m.round_label,
            c.id AS competition_id,
            m.home_team_id, m.away_team_id,
            c.name AS competition_name,
            co.code AS country_code,
            co.name AS country_name,
            c.tier,
            c.priority,
            s.label AS season_label,
            home.name AS home_name,
            away.name AS away_name,
            hl.logo AS home_logo,
            al.logo AS away_logo,
            he.elo AS home_elo,
            ae.elo AS away_elo,
            r.home_ft, r.away_ft, r.home_ht, r.away_ht,
            r.home_et, r.away_et, r.home_pens, r.away_pens, r.decided_by,
            COALESCE(referee_entity.canonical_name, official.name) AS referee,
            env.venue_name, env.venue_city, env.venue_country,
            env.venue_capacity, env.venue_surface,
            env.temperature_c, env.weather_description,
            env.wind_speed, env.wind_direction, env.humidity_pct,
            env.precipitation, env.cloud_cover_pct,
            env.weather_observed_at,
            st.source_code AS stats_source,
            st.captured_at AS stats_captured_at,
            st.home_shots, st.away_shots,
            st.home_shots_on_target, st.away_shots_on_target,
            st.home_corners, st.away_corners,
            st.home_yellow, st.away_yellow,
            st.home_red, st.away_red,
            st.home_fouls, st.away_fouls,
            st.home_xg, st.away_xg,
            all_odds.odds, o.market_count, o.display_name AS odds_source,
            o.captured_at AS odds_captured_at, o.trust_state AS odds_trust_state,
            g.state AS gate_state,
            g.blockers AS gate_blockers,
            g.evaluated_at AS gate_evaluated_at,
            g.rule_set_version AS gate_rule_set_version,
            g.publish_date
         FROM core.match m
         JOIN core.team home ON home.id = m.home_team_id
         JOIN core.team away ON away.id = m.away_team_id
         JOIN core.competition c ON c.id = m.competition_id
         JOIN core.season s ON s.id = m.season_id
         LEFT JOIN core.country co ON co.id = c.country_id
         LEFT JOIN core.match_result r ON r.match_id = m.id
         LEFT JOIN core.entity referee_entity ON referee_entity.id = m.referee_entity_id
         -- S97: ha a játékvezető entitás-linkje nem jött létre (nem egzakt
         -- névforma), a forrás által kimondott nevet jelenítjük meg. Forrás-
         -- preferencia ugyanaz, mint a többi tény-táblánál.
         LEFT JOIN LATERAL (
             SELECT o.name
             FROM fact.match_official o
             JOIN ops.source src ON src.id = o.source_id
             WHERE o.match_id = m.id AND o.role = 'referee'
             ORDER BY (src.code = 'research') DESC, o.captured_at DESC
             LIMIT 1
         ) official ON true
         LEFT JOIN LATERAL (
             SELECT CASE WHEN a.storage_key IS NOT NULL
                         THEN '/v1/asset/' || a.storage_key
                         ELSE a.url END AS logo
             FROM ops.asset a
             WHERE a.entity_kind = 'team' AND a.kind = 'logo'
               AND a.entity_id = m.home_team_id
             ORDER BY (a.storage_key IS NULL), a.captured_at DESC
             LIMIT 1
         ) hl ON true
         LEFT JOIN LATERAL (
             SELECT CASE WHEN a.storage_key IS NOT NULL
                         THEN '/v1/asset/' || a.storage_key
                         ELSE a.url END AS logo
             FROM ops.asset a
             WHERE a.entity_kind = 'team' AND a.kind = 'logo'
               AND a.entity_id = m.away_team_id
             ORDER BY (a.storage_key IS NULL), a.captured_at DESC
             LIMIT 1
         ) al ON true
         LEFT JOIN LATERAL (
             SELECT e.elo::double precision AS elo
             FROM fact.club_elo e
             WHERE e.club_entity_id = m.home_team_id
               AND e.as_of <= (m.kickoff_at AT TIME ZONE 'UTC')::date
             ORDER BY e.as_of DESC
             LIMIT 1
         ) he ON true
         LEFT JOIN LATERAL (
             SELECT e.elo::double precision AS elo
             FROM fact.club_elo e
             WHERE e.club_entity_id = m.away_team_id
               AND e.as_of <= (m.kickoff_at AT TIME ZONE 'UTC')::date
             ORDER BY e.as_of DESC
             LIMIT 1
         ) ae ON true
         LEFT JOIN LATERAL (
             SELECT src.code AS source_code,
                    ms.captured_at,
                    ms.home_shots, ms.away_shots,
                    ms.home_shots_on_target, ms.away_shots_on_target,
                    ms.home_corners, ms.away_corners,
                    ms.home_yellow, ms.away_yellow,
                    ms.home_red, ms.away_red,
                    ms.home_fouls, ms.away_fouls,
                    -- S322: az xG mezőnként coalesce-olható bármely forrásból
                    -- (pl. a történelmi Understat-archívumból), miközben a
                    -- többi statisztika a preferált sorból jön. Így a
                    -- footballdata/research shots/fouls nem vész el, ha az
                    -- understat külön sorban hozza az xG-t.
                    COALESCE(
                        ms.home_xg,
                        (SELECT x.home_xg FROM fact.match_stats x
                          WHERE x.match_id = m.id AND x.home_xg IS NOT NULL
                          ORDER BY x.captured_at DESC LIMIT 1),
                        (SELECT sum(sh.xg) FROM fact.match_shots sh
                          WHERE sh.match_id = m.id AND sh.side = 'home' AND sh.xg IS NOT NULL),
                        (SELECT COALESCE(
                                    sum(p.value) FILTER (WHERE p.stat_key = 'Expected goals (xG)'),
                                    sum(p.value) FILTER (WHERE p.stat_key = 'xG Non-penalty'))
                           FROM fact.match_player_stats p
                          WHERE p.match_id = m.id AND p.side = 'home'
                            AND p.stat_key IN ('Expected goals (xG)', 'xG Non-penalty')
                            AND p.value IS NOT NULL)
                    )::double precision AS home_xg,
                    COALESCE(
                        ms.away_xg,
                        (SELECT x.away_xg FROM fact.match_stats x
                          WHERE x.match_id = m.id AND x.away_xg IS NOT NULL
                          ORDER BY x.captured_at DESC LIMIT 1),
                        (SELECT sum(sh.xg) FROM fact.match_shots sh
                          WHERE sh.match_id = m.id AND sh.side = 'away' AND sh.xg IS NOT NULL),
                        (SELECT COALESCE(
                                    sum(p.value) FILTER (WHERE p.stat_key = 'Expected goals (xG)'),
                                    sum(p.value) FILTER (WHERE p.stat_key = 'xG Non-penalty'))
                           FROM fact.match_player_stats p
                          WHERE p.match_id = m.id AND p.side = 'away'
                            AND p.stat_key IN ('Expected goals (xG)', 'xG Non-penalty')
                            AND p.value IS NOT NULL)
                    )::double precision AS away_xg
             FROM fact.match_stats ms
             JOIN ops.source src ON src.id = ms.source_id
             WHERE ms.match_id = m.id
             -- S82: determinisztikus forrás-preferencia: a research (esemény-
             -- és statisztika-forrás) előbb, azon belül a legfrissebb rögzítés.
             -- S322: az understat csak xG-t hoz, ezért a teljes statisztikát
             -- adó sorok mögé kerül; a hiányzó xG-t a fenti COALESCE pótolja.
             -- 2026-12-17: a statsinfo enrichment (xG + 24-33 stat) a research
             -- mögé kerül, de az understat elé (az xG-t is adja, nem csak azt).
             -- 2026-12-18: az ÜRES sor (nincs egyetlen kanonikus mező sem) nem
             -- előzheti meg a valódi adatot adó forrást — a research-nek lehet
             -- stat nélküli sora, miközben a statsinfo hozza a lövéseket.
             -- Az adattartalom az ELSŐ kulcs (különben a nem-research sor is
             -- false-t kapna és a forrás-kulcs döntene), a preferencia csak
             -- az azonos tartalmú sorok között.
             ORDER BY (ms.home_shots IS NOT NULL OR ms.away_shots IS NOT NULL
                       OR ms.home_shots_on_target IS NOT NULL
                       OR ms.away_shots_on_target IS NOT NULL
                       OR ms.home_corners IS NOT NULL
                       OR ms.away_corners IS NOT NULL
                       OR ms.home_fouls IS NOT NULL
                       OR ms.away_fouls IS NOT NULL
                       OR ms.home_red IS NOT NULL
                       OR ms.away_red IS NOT NULL
                       OR ms.home_yellow IS NOT NULL
                       OR ms.away_yellow IS NOT NULL) DESC,
                      (src.code = 'research') DESC,
                      (src.code = 'statsinfo') DESC,
                      (src.code = 'understat') ASC,
                      ms.captured_at DESC
             LIMIT 1
         ) st ON true
         -- S90: meccs-környezet (stadion + időjárás) ugyanazzal a
         -- determinisztikus forrás-preferenciával, mint a statisztika:
         -- a research előbb, azon belül a legfrissebb rögzítés. Egy sor
         -- adja a venue és a weather pillanatképét, ezért egy LATERAL van.
         LEFT JOIN LATERAL (
             SELECT e.venue_name, e.venue_city, e.venue_country,
                    e.venue_capacity, e.venue_surface,
                    e.venue_lat, e.venue_lon,
                    e.temperature_c::double precision AS temperature_c,
                    e.weather_description,
                    e.wind_speed::double precision AS wind_speed,
                    e.wind_direction, e.humidity_pct,
                    e.precipitation::double precision AS precipitation,
                    e.cloud_cover_pct, e.weather_observed_at
             FROM fact.match_environment e
             JOIN ops.source src ON src.id = e.source_id
             WHERE e.match_id = m.id
             ORDER BY (src.code = 'research') DESC, e.captured_at DESC
             LIMIT 1
         ) env ON true
         -- Képesség-alapú odds-összeállítás: a metaadatot a leggazdagabb
         -- snapshot adja (verified > market_count > captured_at > source_id),
         -- de a 7 kanonikus piac értéke minden forrás quote-jaiból összefogódik.
         -- Így a tipplap BTTS, a footballdata OU és a research DC/OU együtt
         -- jelenik meg, nem veszik el a nem kiválasztott snapshottal.
         LEFT JOIN LATERAL (
             SELECT os.market_count, src.display_name, os.captured_at, os.trust_state
               FROM fact.odds_snapshot os
               JOIN ops.source src ON src.id = os.source_id
              WHERE os.match_id = m.id
              ORDER BY (os.trust_state = 'verified') DESC,
                       os.market_count DESC, os.captured_at DESC, os.source_id
              LIMIT 1
         ) o ON true
         LEFT JOIN LATERAL (
             SELECT jsonb_build_object(
                        'home', COALESCE(
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='default' AND q.market='1x2' AND q.outcome='home'),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='B365' AND q.market='1x2' AND q.outcome='home'),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='Avg' AND q.market='1x2' AND q.outcome='home'),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='Max' AND q.market='1x2' AND q.outcome='home'),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.market='1x2' AND q.outcome='home'),
                            max(q.price) FILTER (WHERE q.market='1x2' AND q.outcome='home')
                        ),
                        'draw', COALESCE(
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='default' AND q.market='1x2' AND q.outcome='draw'),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='B365' AND q.market='1x2' AND q.outcome='draw'),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='Avg' AND q.market='1x2' AND q.outcome='draw'),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='Max' AND q.market='1x2' AND q.outcome='draw'),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.market='1x2' AND q.outcome='draw'),
                            max(q.price) FILTER (WHERE q.market='1x2' AND q.outcome='draw')
                        ),
                        'away', COALESCE(
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='default' AND q.market='1x2' AND q.outcome='away'),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='B365' AND q.market='1x2' AND q.outcome='away'),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='Avg' AND q.market='1x2' AND q.outcome='away'),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='Max' AND q.market='1x2' AND q.outcome='away'),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.market='1x2' AND q.outcome='away'),
                            max(q.price) FILTER (WHERE q.market='1x2' AND q.outcome='away')
                        ),
                        'btts_yes', COALESCE(
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='default' AND q.market='btts' AND q.outcome='yes'),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='B365' AND q.market='btts' AND q.outcome='yes'),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='Avg' AND q.market='btts' AND q.outcome='yes'),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='Max' AND q.market='btts' AND q.outcome='yes'),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.market='btts' AND q.outcome='yes'),
                            max(q.price) FILTER (WHERE q.market='btts' AND q.outcome='yes')
                        ),
                        'btts_no', COALESCE(
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='default' AND q.market='btts' AND q.outcome='no'),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='B365' AND q.market='btts' AND q.outcome='no'),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='Avg' AND q.market='btts' AND q.outcome='no'),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='Max' AND q.market='btts' AND q.outcome='no'),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.market='btts' AND q.outcome='no'),
                            max(q.price) FILTER (WHERE q.market='btts' AND q.outcome='no')
                        ),
                        'over25', COALESCE(
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='default' AND q.market='ou' AND q.outcome='over' AND q.line=2.5),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='B365' AND q.market='ou' AND q.outcome='over' AND q.line=2.5),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='Avg' AND q.market='ou' AND q.outcome='over' AND q.line=2.5),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='Max' AND q.market='ou' AND q.outcome='over' AND q.line=2.5),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.market='ou' AND q.outcome='over' AND q.line=2.5),
                            max(q.price) FILTER (WHERE q.market='ou' AND q.outcome='over' AND q.line=2.5)
                        ),
                        'under25', COALESCE(
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='default' AND q.market='ou' AND q.outcome='under' AND q.line=2.5),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='B365' AND q.market='ou' AND q.outcome='under' AND q.line=2.5),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='Avg' AND q.market='ou' AND q.outcome='under' AND q.line=2.5),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.bookmaker='Max' AND q.market='ou' AND q.outcome='under' AND q.line=2.5),
                            max(q.price) FILTER (WHERE q.phase='closing' AND q.market='ou' AND q.outcome='under' AND q.line=2.5),
                            max(q.price) FILTER (WHERE q.market='ou' AND q.outcome='under' AND q.line=2.5)
                        )
                    ) AS odds
               FROM fact.odds_quote q
              WHERE q.match_id = m.id
         ) all_odds ON true
         LEFT JOIN LATERAL (
             SELECT state, blockers, evaluated_at, rule_set_version, publish_date
             FROM ops.publish_gate
             WHERE match_id = m.id
             ORDER BY publish_date DESC
             LIMIT 1
         ) g ON true
         WHERE m.id = $1",
    )
    .bind(match_id)
    .fetch_optional(pool)
    .await?;

    // Az események külön lekérdezéssel jönnek (a nagy join ne hízlalja a
    // fő sort); a sorrend determinisztikus, üres esetben is üres tömb marad.
    let Some(db_row) = row else {
        return Ok(None);
    };
    let mut detail: MatchDetailRow = db_row.into();
    detail.incidents = fetch_match_incidents(pool, match_id).await?;
    detail.insight = crate::repositories::match_insight::fetch_json(pool, match_id).await?;
    detail.links = crate::repositories::match_link::fetch(pool, match_id).await?;
    Ok(Some(detail))
}

#[derive(sqlx::FromRow)]
struct MatchDetailDbRow {
    id: Uuid,
    kickoff_at: DateTime<Utc>,
    kickoff_precision: String,
    competition_timezone: Option<String>,
    status: String,
    round_label: Option<String>,
    competition_id: Uuid,
    home_team_id: Uuid,
    away_team_id: Uuid,
    competition_name: String,
    country_code: Option<String>,
    country_name: Option<String>,
    tier: i16,
    priority: i32,
    season_label: String,
    home_name: String,
    away_name: String,
    home_logo: Option<String>,
    away_logo: Option<String>,
    home_elo: Option<f64>,
    away_elo: Option<f64>,
    home_ft: Option<i16>,
    away_ft: Option<i16>,
    home_ht: Option<i16>,
    away_ht: Option<i16>,
    home_et: Option<i16>,
    away_et: Option<i16>,
    home_pens: Option<i16>,
    away_pens: Option<i16>,
    decided_by: Option<String>,
    referee: Option<String>,
    venue_name: Option<String>,
    venue_city: Option<String>,
    venue_country: Option<String>,
    venue_capacity: Option<i32>,
    venue_surface: Option<String>,
    temperature_c: Option<f64>,
    weather_description: Option<String>,
    wind_speed: Option<f64>,
    wind_direction: Option<String>,
    humidity_pct: Option<i32>,
    precipitation: Option<f64>,
    cloud_cover_pct: Option<i32>,
    weather_observed_at: Option<DateTime<Utc>>,
    stats_source: Option<String>,
    stats_captured_at: Option<DateTime<Utc>>,
    home_shots: Option<i32>,
    away_shots: Option<i32>,
    home_shots_on_target: Option<i32>,
    away_shots_on_target: Option<i32>,
    home_corners: Option<i32>,
    away_corners: Option<i32>,
    home_yellow: Option<i32>,
    away_yellow: Option<i32>,
    home_red: Option<i32>,
    away_red: Option<i32>,
    home_fouls: Option<i32>,
    away_fouls: Option<i32>,
    home_xg: Option<f64>,
    away_xg: Option<f64>,
    odds: Option<serde_json::Value>,
    market_count: Option<i32>,
    odds_source: Option<String>,
    odds_captured_at: Option<DateTime<Utc>>,
    odds_trust_state: Option<String>,
    gate_state: Option<String>,
    gate_blockers: Option<serde_json::Value>,
    gate_evaluated_at: Option<DateTime<Utc>>,
    gate_rule_set_version: Option<String>,
    publish_date: Option<NaiveDate>,
}

impl From<MatchDetailDbRow> for MatchDetailRow {
    fn from(row: MatchDetailDbRow) -> Self {
        // S90: a venue/weather csak akkor jelenik meg, ha a forrás adott
        // valamit; különben `null` (nem üres objektum). A hiányzó mezők a
        // blokkon belül is `null`-ok maradnak.
        let venue = if row.venue_name.is_some()
            || row.venue_city.is_some()
            || row.venue_country.is_some()
            || row.venue_capacity.is_some()
            || row.venue_surface.is_some()
        {
            Some(VenueRow {
                name: row.venue_name,
                city: row.venue_city,
                country: row.venue_country,
                capacity: row.venue_capacity,
                surface: row.venue_surface,
            })
        } else {
            None
        };
        let weather = if row.temperature_c.is_some()
            || row.weather_description.is_some()
            || row.wind_speed.is_some()
            || row.wind_direction.is_some()
            || row.humidity_pct.is_some()
            || row.precipitation.is_some()
            || row.cloud_cover_pct.is_some()
            || row.weather_observed_at.is_some()
        {
            Some(WeatherRow {
                temperature_c: row.temperature_c,
                description: row.weather_description,
                wind_speed: row.wind_speed,
                wind_direction: row.wind_direction,
                humidity_pct: row.humidity_pct,
                precipitation: row.precipitation,
                cloud_cover_pct: row.cloud_cover_pct,
                observed_at: row.weather_observed_at,
            })
        } else {
            None
        };
        Self {
            id: row.id,
            kickoff_at: row.kickoff_at,
            kickoff_precision: row.kickoff_precision,
            competition_timezone: row.competition_timezone,
            status: row.status,
            round_label: row.round_label,
            competition_id: row.competition_id,
            home_team_id: row.home_team_id,
            away_team_id: row.away_team_id,
            competition_name: row.competition_name,
            country_code: row.country_code,
            country_name: row.country_name,
            tier: row.tier,
            priority: row.priority,
            season_label: row.season_label,
            home_name: row.home_name,
            away_name: row.away_name,
            home_logo: row.home_logo,
            away_logo: row.away_logo,
            home_elo: row.home_elo,
            away_elo: row.away_elo,
            home_ft: row.home_ft,
            away_ft: row.away_ft,
            home_ht: row.home_ht,
            away_ht: row.away_ht,
            home_et: row.home_et,
            away_et: row.away_et,
            home_pens: row.home_pens,
            away_pens: row.away_pens,
            decided_by: row.decided_by,
            referee: row.referee,
            insight: None,
            links: Vec::new(),
            venue,
            weather,
            stats_source: row.stats_source,
            stats_captured_at: row.stats_captured_at,
            home_shots: row.home_shots,
            away_shots: row.away_shots,
            home_shots_on_target: row.home_shots_on_target,
            away_shots_on_target: row.away_shots_on_target,
            home_corners: row.home_corners,
            away_corners: row.away_corners,
            home_yellow: row.home_yellow,
            away_yellow: row.away_yellow,
            home_red: row.home_red,
            away_red: row.away_red,
            home_fouls: row.home_fouls,
            away_fouls: row.away_fouls,
            home_xg: row.home_xg,
            away_xg: row.away_xg,
            odds: row.odds,
            market_count: row.market_count,
            odds_source: row.odds_source,
            odds_captured_at: row.odds_captured_at,
            odds_trust_state: row.odds_trust_state,
            gate_state: row.gate_state,
            gate_blockers: row.gate_blockers,
            gate_evaluated_at: row.gate_evaluated_at,
            gate_rule_set_version: row.gate_rule_set_version,
            publish_date: row.publish_date,
            home_form: Vec::new(),
            away_form: Vec::new(),
            head_to_head: Vec::new(),
            h2h_summary: None,
            home_prematch: PrematchStats::default(),
            away_prematch: PrematchStats::default(),
            home_next: Vec::new(),
            away_next: Vec::new(),
            home_position: None,
            away_position: None,
            table_slice: Vec::new(),
            incidents: Vec::new(),
        }
    }
}

/// Forma-mutató egy korábbi meccsről (a csapat szemszögéből).
#[derive(Debug, Clone, serde::Serialize, serde::Deserialize, utoipa::ToSchema)]
pub struct FormEntry {
    pub match_id: Uuid,
    pub kickoff_at: DateTime<Utc>,
    pub competition_name: String,
    pub opponent_name: String,
    pub is_home: bool,
    pub team_goals: i16,
    pub opponent_goals: i16,
    /// "W" | "D" | "L"
    pub outcome: String,
}

/// Egy korábbi egymás elleni meccs.
#[derive(Debug, Clone, serde::Serialize, serde::Deserialize, utoipa::ToSchema)]
pub struct HeadToHeadEntry {
    pub match_id: Uuid,
    pub kickoff_at: DateTime<Utc>,
    pub competition_name: String,
    pub home_name: String,
    pub away_name: String,
    pub home_goals: Option<i16>,
    pub away_goals: Option<i16>,
    /// S221: opcionális meccs-szintű mutatók a `fact.match_stats`-ból.
    /// Hiány esetén `null` — nem 0, nem becslés.
    #[serde(default)]
    pub home_corners: Option<i32>,
    #[serde(default)]
    pub away_corners: Option<i32>,
    #[serde(default)]
    pub home_yellow: Option<i32>,
    #[serde(default)]
    pub away_yellow: Option<i32>,
    #[serde(default)]
    pub home_red: Option<i32>,
    #[serde(default)]
    pub away_red: Option<i32>,
    #[serde(default)]
    pub home_xg: Option<f64>,
    #[serde(default)]
    pub away_xg: Option<f64>,
}

/// S221: az egymás elleni meccsekből számolt összesítő. Minden mező `null`,
/// ha a hozzá tartozó alapadat egyetlen H2H-meccsre sem áll rendelkezésre.
#[derive(Debug, Clone, PartialEq, serde::Serialize, serde::Deserialize, utoipa::ToSchema)]
pub struct H2HSummary {
    /// Hány H2H-meccs lett figyelembe véve.
    pub matches: usize,
    /// Hány H2H-meccshez volt bármelyik oldalon statisztika (bármely mező).
    pub with_stats: usize,
    /// Mutatónkénti coverage: hány meccshez volt meg a mezőpár mindkét oldalon.
    /// A `cards_matches` a `cards_avg` nevezője: sárga és piros mindkét oldalon.
    #[serde(default)]
    pub corners_matches: usize,
    #[serde(default)]
    pub cards_matches: usize,
    /// Összes gól a figyelembe vett meccseken (mindkét csapat).
    pub total_goals: Option<i32>,
    /// Hány százalékban szerzett mindkét csapat gólt (BTTS).
    pub btts_pct: Option<f64>,
    /// Hány százalékban esett legalább 3 gól (over 2.5).
    pub over25_pct: Option<f64>,
    /// Meccsenkénti összes szögletátlag (a statisztikával rendelkező meccsekből).
    pub corners_avg: Option<f64>,
    /// Meccsenkénti összes lapátlag (sárga + piros, mindkét csapat).
    pub cards_avg: Option<f64>,
}

/// S234: a csapat utolsó öt meccséből számolt pre-match mutatók.
/// A gólalapú értékek minden form-meccsből, a statisztikai átlagok csak
/// azokból a meccsekből jönnek, amelyekhez volt `fact.match_stats` sor.
#[derive(
    Debug, Clone, PartialEq, Default, serde::Serialize, serde::Deserialize, utoipa::ToSchema,
)]
pub struct PrematchStats {
    pub matches: usize,
    pub with_stats: usize,
    /// Mutatónkénti coverage: hány meccshez volt meg az adott mezőpár.
    /// A hiányzó statisztika nem 0, ezért az átlag mellett ez a szám a
    /// bizonyíték arra, mennyi meccsből számoltunk.
    #[serde(default)]
    pub xg_matches: usize,
    #[serde(default)]
    pub shots_matches: usize,
    #[serde(default)]
    pub corners_matches: usize,
    #[serde(default)]
    pub cards_matches: usize,
    #[serde(default)]
    pub fouls_matches: usize,
    pub goals_for: Option<i32>,
    pub goals_against: Option<i32>,
    pub goals_for_avg: Option<f64>,
    pub goals_against_avg: Option<f64>,
    pub xg_for: Option<f64>,
    pub xg_against: Option<f64>,
    pub xg_for_avg: Option<f64>,
    pub xg_against_avg: Option<f64>,
    pub shots_for_avg: Option<f64>,
    pub shots_against_avg: Option<f64>,
    pub shots_on_target_for_avg: Option<f64>,
    pub corners_for_avg: Option<f64>,
    pub corners_against_avg: Option<f64>,
    pub yellow_for_avg: Option<f64>,
    pub yellow_against_avg: Option<f64>,
    pub red_for_avg: Option<f64>,
    pub fouls_for_avg: Option<f64>,
    pub btts_pct: Option<f64>,
    pub over25_pct: Option<f64>,
    pub clean_sheet_pct: Option<f64>,
}

impl From<football_domain::prematch::PrematchSummary> for PrematchStats {
    fn from(s: football_domain::prematch::PrematchSummary) -> Self {
        Self {
            matches: s.matches,
            with_stats: s.with_stats,
            xg_matches: s.xg_matches,
            shots_matches: s.shots_matches,
            corners_matches: s.corners_matches,
            cards_matches: s.cards_matches,
            fouls_matches: s.fouls_matches,
            goals_for: s.goals_for,
            goals_against: s.goals_against,
            goals_for_avg: s.goals_for_avg,
            goals_against_avg: s.goals_against_avg,
            xg_for: s.xg_for,
            xg_against: s.xg_against,
            xg_for_avg: s.xg_for_avg,
            xg_against_avg: s.xg_against_avg,
            shots_for_avg: s.shots_for_avg,
            shots_against_avg: s.shots_against_avg,
            shots_on_target_for_avg: s.shots_on_target_for_avg,
            corners_for_avg: s.corners_for_avg,
            corners_against_avg: s.corners_against_avg,
            yellow_for_avg: s.yellow_for_avg,
            yellow_against_avg: s.yellow_against_avg,
            red_for_avg: s.red_for_avg,
            fouls_for_avg: s.fouls_for_avg,
            btts_pct: s.btts_pct,
            over25_pct: s.over25_pct,
            clean_sheet_pct: s.clean_sheet_pct,
        }
    }
}

/// A form-meccsek statisztikáit a legfrissebb rögzítésből olvassa;
/// több forrás esetén a `captured_at` dönt (determinisztikus).
pub async fn fetch_prematch_stats(pool: &PgPool, form: &[FormEntry]) -> Result<PrematchStats> {
    #[derive(sqlx::FromRow)]
    struct StatsDbRow {
        match_id: Uuid,
        home_shots: Option<i32>,
        away_shots: Option<i32>,
        home_shots_on_target: Option<i32>,
        away_shots_on_target: Option<i32>,
        home_corners: Option<i32>,
        away_corners: Option<i32>,
        home_yellow: Option<i32>,
        away_yellow: Option<i32>,
        home_red: Option<i32>,
        away_red: Option<i32>,
        home_fouls: Option<i32>,
        away_fouls: Option<i32>,
        home_xg: Option<f64>,
        away_xg: Option<f64>,
    }
    let ids: Vec<Uuid> = form.iter().map(|f| f.match_id).collect();
    let rows = sqlx::query_as::<_, StatsDbRow>(
        "SELECT DISTINCT ON (match_id) match_id, home_shots, away_shots,
                home_shots_on_target, away_shots_on_target, home_corners, away_corners,
                home_yellow, away_yellow, home_red, away_red, home_fouls, away_fouls,
                home_xg::float8 AS home_xg, away_xg::float8 AS away_xg
           FROM fact.match_stats WHERE match_id = ANY($1)
          ORDER BY match_id, captured_at DESC",
    )
    .bind(&ids)
    .fetch_all(pool)
    .await?;
    let missing: Vec<Uuid> = rows
        .iter()
        .filter(|r| r.home_xg.is_none() || r.away_xg.is_none())
        .map(|r| r.match_id)
        .collect();
    let mut by_id: std::collections::HashMap<Uuid, StatsDbRow> =
        rows.into_iter().map(|r| (r.match_id, r)).collect();
    if !missing.is_empty() {
        #[derive(sqlx::FromRow)]
        struct XgDbRow {
            match_id: Uuid,
            side: String,
            xg: Option<f64>,
        }
        let shot_rows = sqlx::query_as::<_, XgDbRow>(
            "SELECT match_id, side, sum(xg)::float8 AS xg
               FROM fact.match_shots
              WHERE match_id = ANY($1) AND xg IS NOT NULL
              GROUP BY match_id, side",
        )
        .bind(&missing)
        .fetch_all(pool)
        .await?;
        let player_rows = sqlx::query_as::<_, XgDbRow>(
            "SELECT match_id, side,
                    COALESCE(
                        sum(value) FILTER (WHERE stat_key = 'Expected goals (xG)'),
                        sum(value) FILTER (WHERE stat_key = 'xG Non-penalty')
                    )::float8 AS xg
               FROM fact.match_player_stats
              WHERE match_id = ANY($1)
                AND stat_key IN ('Expected goals (xG)', 'xG Non-penalty')
                AND value IS NOT NULL
              GROUP BY match_id, side",
        )
        .bind(&missing)
        .fetch_all(pool)
        .await?;
        for row in shot_rows.into_iter().chain(player_rows) {
            let Some(xg) = row.xg.filter(|v| v.is_finite()) else {
                continue;
            };
            let Some(stats) = by_id.get_mut(&row.match_id) else {
                continue;
            };
            match row.side.as_str() {
                "home" if stats.home_xg.is_none() => stats.home_xg = Some(xg),
                "away" if stats.away_xg.is_none() => stats.away_xg = Some(xg),
                _ => {}
            }
        }
    }
    let mapped: Vec<football_domain::prematch::FormMatch> = form
        .iter()
        .map(|f| football_domain::prematch::FormMatch {
            is_home: f.is_home,
            team_goals: f.team_goals,
            opponent_goals: f.opponent_goals,
            stats: by_id.get(&f.match_id).map(|s| {
                // A hiányzó mező `None` marad: a 0 hamis statisztikát adna.
                let (shots_for, shots_against) = if f.is_home {
                    (s.home_shots, s.away_shots)
                } else {
                    (s.away_shots, s.home_shots)
                };
                let (shots_on_target_for, shots_on_target_against) = if f.is_home {
                    (s.home_shots_on_target, s.away_shots_on_target)
                } else {
                    (s.away_shots_on_target, s.home_shots_on_target)
                };
                let (corners_for, corners_against) = if f.is_home {
                    (s.home_corners, s.away_corners)
                } else {
                    (s.away_corners, s.home_corners)
                };
                let (yellow_for, yellow_against) = if f.is_home {
                    (s.home_yellow, s.away_yellow)
                } else {
                    (s.away_yellow, s.home_yellow)
                };
                let (red_for, red_against) = if f.is_home {
                    (s.home_red, s.away_red)
                } else {
                    (s.away_red, s.home_red)
                };
                let (fouls_for, fouls_against) = if f.is_home {
                    (s.home_fouls, s.away_fouls)
                } else {
                    (s.away_fouls, s.home_fouls)
                };
                let (xg_for, xg_against) = if f.is_home {
                    (s.home_xg, s.away_xg)
                } else {
                    (s.away_xg, s.home_xg)
                };
                football_domain::prematch::TeamStatsSnapshot {
                    shots_for,
                    shots_against,
                    shots_on_target_for,
                    shots_on_target_against,
                    corners_for,
                    corners_against,
                    yellow_for,
                    yellow_against,
                    red_for,
                    red_against,
                    fouls_for,
                    fouls_against,
                    xg_for,
                    xg_against,
                }
            }),
        })
        .collect();
    Ok(football_domain::prematch::summarize_prematch(&mapped).into())
}

/// A részletező nézet kiegészítései: a két csapat utolsó meccsei és az
/// egymás elleni találkozók. Minden lekérdezés a meccs kezdete előtti
/// állapotra szűr, hogy jövőbeli információ ne szivárogjon vissza.
#[derive(Debug, Clone, serde::Serialize, serde::Deserialize, utoipa::ToSchema)]
pub struct MatchExtras {
    pub home_form: Vec<FormEntry>,
    pub away_form: Vec<FormEntry>,
    pub head_to_head: Vec<HeadToHeadEntry>,
    /// S221: az egymás elleni meccsekből számolt, hiányt jelző összesítő.
    pub h2h_summary: Option<H2HSummary>,
    /// S234: csapatonkénti pre-match mutatók az utolsó öt meccsből.
    pub home_prematch: PrematchStats,
    pub away_prematch: PrematchStats,
    /// A csapat helyezése a verseny aktuális tabelláján (ha van ilyen).
    pub home_position: Option<i64>,
    pub away_position: Option<i64>,
    /// A meccs után következő legfeljebb három meccs csapatonként.
    pub home_next: Vec<NextMatchEntry>,
    pub away_next: Vec<NextMatchEntry>,
    /// A tabella kivágása a két csapat helyezése körül (legfeljebb 9 sor).
    pub table_slice: Vec<crate::repositories::competition::CompetitionStandingRow>,
}

#[derive(sqlx::FromRow)]
struct FormDbRow {
    match_id: Uuid,
    kickoff_at: DateTime<Utc>,
    competition_name: String,
    opponent_name: String,
    is_home: bool,
    team_goals: i16,
    opponent_goals: i16,
}

pub async fn fetch_team_next(
    pool: &PgPool,
    team_id: Uuid,
    after: DateTime<Utc>,
    limit: i64,
) -> Result<Vec<NextMatchEntry>> {
    #[derive(sqlx::FromRow)]
    struct NextDbRow {
        match_id: Uuid,
        kickoff_at: DateTime<Utc>,
        competition_name: String,
        opponent_name: String,
        is_home: bool,
        home_logo: Option<String>,
        away_logo: Option<String>,
    }

    let rows = sqlx::query_as::<_, NextDbRow>(
        "SELECT m.id AS match_id,
                m.kickoff_at,
                c.name AS competition_name,
                CASE WHEN m.home_team_id = $1 THEN away.name ELSE home.name END AS opponent_name,
                (m.home_team_id = $1) AS is_home,
                hl.logo AS home_logo,
                al.logo AS away_logo
         FROM core.match m
         JOIN core.team home ON home.id = m.home_team_id
         JOIN core.team away ON away.id = m.away_team_id
         JOIN core.competition c ON c.id = m.competition_id
         LEFT JOIN LATERAL (
             SELECT CASE WHEN a.storage_key IS NOT NULL
                         THEN '/v1/asset/' || a.storage_key
                         ELSE a.url END AS logo
               FROM ops.asset a
              WHERE a.entity_kind = 'team' AND a.kind = 'logo'
                AND a.entity_id = m.home_team_id
              ORDER BY (a.storage_key IS NULL), a.captured_at DESC
              LIMIT 1
         ) hl ON true
         LEFT JOIN LATERAL (
             SELECT CASE WHEN a.storage_key IS NOT NULL
                         THEN '/v1/asset/' || a.storage_key
                         ELSE a.url END AS logo
               FROM ops.asset a
              WHERE a.entity_kind = 'team' AND a.kind = 'logo'
                AND a.entity_id = m.away_team_id
              ORDER BY (a.storage_key IS NULL), a.captured_at DESC
              LIMIT 1
         ) al ON true
         WHERE (m.home_team_id = $1 OR m.away_team_id = $1)
           AND m.kickoff_at > $2
           AND m.status IN ('scheduled', 'confirmed')
         ORDER BY m.kickoff_at ASC
         LIMIT $3",
    )
    .bind(team_id)
    .bind(after)
    .bind(limit)
    .fetch_all(pool)
    .await?;

    Ok(rows
        .into_iter()
        .map(|row| NextMatchEntry {
            match_id: row.match_id,
            kickoff_at: row.kickoff_at,
            competition_name: row.competition_name,
            opponent_name: row.opponent_name,
            is_home: row.is_home,
            home_logo: row.home_logo,
            away_logo: row.away_logo,
        })
        .collect())
}

pub async fn fetch_team_form(
    pool: &PgPool,
    team_id: Uuid,
    before: DateTime<Utc>,
    limit: i64,
) -> Result<Vec<FormEntry>> {
    let rows = sqlx::query_as::<_, FormDbRow>(
        "SELECT m.id AS match_id,
                m.kickoff_at,
                c.name AS competition_name,
                CASE WHEN m.home_team_id = $1 THEN away.name ELSE home.name END AS opponent_name,
                (m.home_team_id = $1) AS is_home,
                CASE WHEN m.home_team_id = $1 THEN r.home_ft ELSE r.away_ft END AS team_goals,
                CASE WHEN m.home_team_id = $1 THEN r.away_ft ELSE r.home_ft END AS opponent_goals
         FROM core.match m
         JOIN core.match_result r ON r.match_id = m.id
         JOIN core.team home ON home.id = m.home_team_id
         JOIN core.team away ON away.id = m.away_team_id
         JOIN core.competition c ON c.id = m.competition_id
         WHERE (m.home_team_id = $1 OR m.away_team_id = $1)
           AND m.kickoff_at < $2
           AND m.status = 'finished'
         ORDER BY m.kickoff_at DESC
         LIMIT $3",
    )
    .bind(team_id)
    .bind(before)
    .bind(limit)
    .fetch_all(pool)
    .await?;

    Ok(rows
        .into_iter()
        .map(|row| {
            let outcome = if row.team_goals > row.opponent_goals {
                "W"
            } else if row.team_goals == row.opponent_goals {
                "D"
            } else {
                "L"
            };
            FormEntry {
                match_id: row.match_id,
                kickoff_at: row.kickoff_at,
                competition_name: row.competition_name,
                opponent_name: row.opponent_name,
                is_home: row.is_home,
                team_goals: row.team_goals,
                opponent_goals: row.opponent_goals,
                outcome: outcome.to_string(),
            }
        })
        .collect())
}

#[derive(sqlx::FromRow)]
struct HeadToHeadDbRow {
    match_id: Uuid,
    kickoff_at: DateTime<Utc>,
    competition_name: String,
    home_name: String,
    away_name: String,
    home_goals: Option<i16>,
    away_goals: Option<i16>,
    home_corners: Option<i32>,
    away_corners: Option<i32>,
    home_yellow: Option<i32>,
    away_yellow: Option<i32>,
    home_red: Option<i32>,
    away_red: Option<i32>,
    home_xg: Option<f64>,
    away_xg: Option<f64>,
}

pub async fn fetch_head_to_head(
    pool: &PgPool,
    home_team_id: Uuid,
    away_team_id: Uuid,
    before: DateTime<Utc>,
    limit: i64,
) -> Result<Vec<HeadToHeadEntry>> {
    let rows = sqlx::query_as::<_, HeadToHeadDbRow>(
        "SELECT m.id AS match_id,
                m.kickoff_at,
                c.name AS competition_name,
                home.name AS home_name,
                away.name AS away_name,
                r.home_ft AS home_goals,
                r.away_ft AS away_goals,
                ms.home_corners, ms.away_corners,
                ms.home_yellow, ms.away_yellow,
                ms.home_red, ms.away_red,
                ms.home_xg, ms.away_xg
         FROM core.match m
         JOIN core.team home ON home.id = m.home_team_id
         JOIN core.team away ON away.id = m.away_team_id
         JOIN core.competition c ON c.id = m.competition_id
         LEFT JOIN core.match_result r ON r.match_id = m.id
         LEFT JOIN LATERAL (
             SELECT home_corners, away_corners, home_yellow, away_yellow,
                    home_red, away_red,
                    home_xg::double precision AS home_xg,
                    away_xg::double precision AS away_xg
               FROM fact.match_stats s
              WHERE s.match_id = m.id
              ORDER BY s.captured_at DESC
              LIMIT 1
         ) ms ON true
         WHERE ((m.home_team_id = $1 AND m.away_team_id = $2)
             OR (m.home_team_id = $2 AND m.away_team_id = $1))
           AND m.kickoff_at < $3
           AND m.status = 'finished'
         ORDER BY m.kickoff_at DESC
         LIMIT $4",
    )
    .bind(home_team_id)
    .bind(away_team_id)
    .bind(before)
    .bind(limit)
    .fetch_all(pool)
    .await?;

    Ok(rows
        .into_iter()
        .map(|row| HeadToHeadEntry {
            match_id: row.match_id,
            kickoff_at: row.kickoff_at,
            competition_name: row.competition_name,
            home_name: row.home_name,
            away_name: row.away_name,
            home_goals: row.home_goals,
            away_goals: row.away_goals,
            home_corners: row.home_corners,
            away_corners: row.away_corners,
            home_yellow: row.home_yellow,
            away_yellow: row.away_yellow,
            home_red: row.home_red,
            away_red: row.away_red,
            home_xg: row.home_xg,
            away_xg: row.away_xg,
        })
        .collect())
}

/// S221: a H2H-listából számolt összesítő. A BTTS/over-átlagot a kanonikus
/// gólokból, a szöglet- és lapátlagot a csatlakozó `fact.match_stats`-ból
/// számoljuk. Ahol nincs alapadat, ott `null` — nem 0. A `with_stats`
/// mező teszi láthatóvá, hány meccsből számoltunk.
pub fn summarise_head_to_head(entries: &[HeadToHeadEntry]) -> Option<H2HSummary> {
    if entries.is_empty() {
        return None;
    }
    let completed: Vec<&HeadToHeadEntry> = entries
        .iter()
        .filter(|e| e.home_goals.is_some() && e.away_goals.is_some())
        .collect();
    let with_stats = entries
        .iter()
        .filter(|e| {
            e.home_corners.is_some()
                || e.away_corners.is_some()
                || e.home_yellow.is_some()
                || e.away_yellow.is_some()
                || e.home_red.is_some()
                || e.away_red.is_some()
                || e.home_xg.is_some()
                || e.away_xg.is_some()
        })
        .count();
    // A coverage a mezőpár meglétét méri, nem a "van valamilyen stat" esetet:
    // a vendég-oldali adat így nem inflálja a nevezőt. A mutató nevezője
    // mindig a saját coverage-e: a lapátlag négy értéket (sárga és piros,
    // mindkét oldal) használ, ezért a coverage is ezt kéri számon.
    let corners_matches = entries
        .iter()
        .filter(|e| e.home_corners.is_some() && e.away_corners.is_some())
        .count();
    let cards_matches = entries
        .iter()
        .filter(|e| {
            e.home_yellow.is_some()
                && e.away_yellow.is_some()
                && e.home_red.is_some()
                && e.away_red.is_some()
        })
        .count();
    let total_goals: Option<i32> = if completed.is_empty() {
        None
    } else {
        Some(
            completed
                .iter()
                .map(|e| (e.home_goals.unwrap_or(0) + e.away_goals.unwrap_or(0)) as i32)
                .sum(),
        )
    };
    let pct = |count: usize| -> Option<f64> {
        if completed.is_empty() {
            None
        } else {
            Some(((count as f64 / completed.len() as f64) * 1000.0).round() / 10.0)
        }
    };
    let btts = completed
        .iter()
        .filter(|e| e.home_goals.unwrap_or(0) > 0 && e.away_goals.unwrap_or(0) > 0)
        .count();
    let over25 = completed
        .iter()
        .filter(|e| e.home_goals.unwrap_or(0) + e.away_goals.unwrap_or(0) >= 3)
        .count();
    let corners: Vec<i32> = entries
        .iter()
        .filter_map(|e| match (e.home_corners, e.away_corners) {
            (Some(h), Some(a)) => Some(h + a),
            _ => None,
        })
        .collect();
    let cards: Vec<i32> = entries
        .iter()
        .filter_map(
            |e| match (e.home_yellow, e.away_yellow, e.home_red, e.away_red) {
                (Some(hy), Some(ay), Some(hr), Some(ar)) => Some(hy + ay + hr + ar),
                _ => None,
            },
        )
        .collect();
    let avg = |vals: &[i32]| -> Option<f64> {
        if vals.is_empty() {
            None
        } else {
            Some(((vals.iter().sum::<i32>() as f64 / vals.len() as f64) * 10.0).round() / 10.0)
        }
    };
    Some(H2HSummary {
        matches: entries.len(),
        with_stats,
        corners_matches,
        cards_matches,
        total_goals,
        btts_pct: pct(btts),
        over25_pct: pct(over25),
        corners_avg: avg(&corners),
        cards_avg: avg(&cards),
    })
}

pub async fn fetch_match_extras(
    pool: &PgPool,
    match_id: Uuid,
    before: DateTime<Utc>,
) -> Result<Option<MatchExtras>> {
    let Some((home_team_id, away_team_id, competition_id, competition_name, competition_tier)) =
        sqlx::query_as::<_, (Uuid, Uuid, Uuid, String, i16)>(
            "SELECT m.home_team_id, m.away_team_id, m.competition_id, c.name, c.tier
               FROM core.match m
               JOIN core.competition c ON c.id = m.competition_id
              WHERE m.id = $1",
        )
        .bind(match_id)
        .fetch_optional(pool)
        .await?
    else {
        return Ok(None);
    };
    let home_form = fetch_team_form(pool, home_team_id, before, 5).await?;
    let away_form = fetch_team_form(pool, away_team_id, before, 5).await?;
    let head_to_head = fetch_head_to_head(pool, home_team_id, away_team_id, before, 5).await?;
    let h2h_summary = summarise_head_to_head(&head_to_head);
    let home_prematch = fetch_prematch_stats(pool, &home_form).await?;
    let away_prematch = fetch_prematch_stats(pool, &away_form).await?;
    let home_next = fetch_team_next(pool, home_team_id, before, 3).await?;
    let away_next = fetch_team_next(pool, away_team_id, before, 3).await?;
    // Bajnoki tabella csak liga-formátumú versenyhez: kupákban/sorozatokban
    // a mérkőzésekből aggregált tabella félrevezető lenne.
    let (home_position, away_position, table_slice) =
        if competition_has_league_table(&competition_name, competition_tier) {
            let standings =
                crate::repositories::competition::fetch_competition_standings(pool, competition_id)
                    .await
                    .unwrap_or_default();
            let hp = standings
                .iter()
                .find(|row| row.team_id == home_team_id)
                .map(|row| row.position);
            let ap = standings
                .iter()
                .find(|row| row.team_id == away_team_id)
                .map(|row| row.position);
            (hp, ap, standings_slice(&standings, &[hp, ap], 2))
        } else {
            (None, None, Vec::new())
        };
    Ok(Some(MatchExtras {
        home_form,
        away_form,
        head_to_head,
        h2h_summary,
        home_prematch,
        away_prematch,
        home_position,
        away_position,
        home_next,
        away_next,
        table_slice,
    }))
}

/// Egy soron következő (még le nem játszott) meccs a csapat szemszögéből.
#[derive(Debug, Clone, serde::Serialize, serde::Deserialize, utoipa::ToSchema)]
pub struct NextMatchEntry {
    pub match_id: Uuid,
    pub kickoff_at: DateTime<Utc>,
    pub competition_name: String,
    pub opponent_name: String,
    pub is_home: bool,
    /// S221: a következő meccs két csapatának címere (hiány esetén `null`).
    #[serde(default)]
    pub home_logo: Option<String>,
    #[serde(default)]
    pub away_logo: Option<String>,
}

/// A tabella azon sorai, amelyek a megadott helyezések körüli `radius` sávban
/// vannak (a két csapat környezete). Ismeretlen helyezés kimarad.
/// Ligatablazat csak akkor ertelmes, ha a verseny bajnoki/szekvencialis
/// formatumu (nem kupa/sorozat). A tier = 0 a kupak es rovid sorozatok
/// jelolese; nev szerint is kizarjuk a cup/kupa/copa/coupe/pokal szavakat.
pub(crate) fn competition_has_league_table(name: &str, tier: i16) -> bool {
    if tier <= 0 {
        return false;
    }
    let folded = name.to_lowercase();
    const KNOCKOUT: [&str; 11] = [
        "cup",
        "kupa",
        "copa",
        "coupe",
        "pokal",
        "trophy",
        "play-off",
        "playoff",
        "beker",
        "super cup",
        "szuperkupa",
    ];
    !KNOCKOUT.iter().any(|needle| folded.contains(needle))
}

pub(crate) fn standings_slice(
    rows: &[crate::repositories::competition::CompetitionStandingRow],
    positions: &[Option<i64>],
    radius: i64,
) -> Vec<crate::repositories::competition::CompetitionStandingRow> {
    // Kis liga (legfeljebb 20 csapat) teljes tabellája jelenik meg, hogy ne
    // maradjanak ki a két csapat közötti helyezések; nagy ligánál a két csapat
    // környezetét adjuk vissza.
    if rows.len() <= 20 {
        return rows.to_vec();
    }
    let mut selected: Vec<i64> = Vec::new();
    for position in positions.iter().flatten() {
        let low = (position - radius).max(1);
        let high = position + radius;
        for row_position in low..=high {
            if !selected.contains(&row_position) {
                selected.push(row_position);
            }
        }
    }
    rows.iter()
        .filter(|row| selected.contains(&row.position))
        .cloned()
        .collect()
}

#[cfg(test)]
mod table_slice_tests {
    use super::standings_slice;
    use crate::repositories::competition::CompetitionStandingRow;
    use uuid::Uuid;

    fn row(position: i64) -> CompetitionStandingRow {
        CompetitionStandingRow {
            position,
            team_id: Uuid::now_v7(),
            name: format!("Team {position}"),
            logo: None,
            played: 10,
            wins: 5,
            draws: 3,
            losses: 2,
            goals_for: 15,
            goals_against: 9,
            goal_diff: 6,
            points: 18,
            points_deduction: 0,
        }
    }

    #[test]
    fn small_league_returns_the_full_table() {
        let rows: Vec<_> = (1..=12).map(row).collect();
        let slice = standings_slice(&rows, &[Some(2), Some(9)], 2);
        let positions: Vec<i64> = slice.iter().map(|r| r.position).collect();
        assert_eq!(positions, (1..=12).collect::<Vec<_>>());
    }

    #[test]
    fn large_league_slice_covers_both_teams_neighbourhoods() {
        let rows: Vec<_> = (1..=30).map(row).collect();
        let slice = standings_slice(&rows, &[Some(2), Some(20)], 1);
        let positions: Vec<i64> = slice.iter().map(|r| r.position).collect();
        assert_eq!(positions, vec![1, 2, 3, 19, 20, 21]);
    }

    #[test]
    fn slice_without_positions_is_empty() {
        let rows: Vec<_> = (1..=25).map(row).collect();
        assert!(standings_slice(&rows, &[None, None], 2).is_empty());
    }
}

#[cfg(test)]
mod contract_tests {
    use super::*;

    /// S96 — a `GET /v1/match/{id}` válasz kontraktja. A `match-detail-response.json`
    /// a szerződés egyetlen forrása: ezt a teszt a `MatchDetailRow` teljes
    /// szerializációs körével méri, a Swift oldal (`DetailContractTests`) ugyanezt
    /// a fájlt dekódolja. Egy mezőátnevezés vagy típusváltás így valamelyik oldalon
    /// mindenképp elbukik — nem tud csendben elcsúszni.
    #[test]
    fn match_detail_response_round_trips_the_contract_fixture() {
        let raw = include_str!("../../../../../tests/fixtures/contract/match-detail-response.json");
        let contract: serde_json::Value = serde_json::from_str(raw).expect("érvényes JSON");
        let row: MatchDetailRow = serde_json::from_value(contract.clone())
            .expect("a fixture megfelel a MatchDetailRow szerkezetének");
        let produced = serde_json::to_value(&row).expect("a MatchDetailRow szerializálható");

        assert_eq!(
            produced, contract,
            "a /v1/match válasz alakja eltért a kontrakt-fixture-től"
        );
        let venue = row.venue.expect("a fixture stadiont tartalmaz");
        assert_eq!(venue.name.as_deref(), Some("Estadio Ricardo Gregor"));
        let weather = row.weather.expect("a fixture időjárást tartalmaz");
        assert_eq!(weather.temperature_c, Some(27.0));
    }
}

#[cfg(test)]
mod h2h_summary_tests {
    use super::{HeadToHeadEntry, summarise_head_to_head};
    use chrono::{TimeZone, Utc};
    use uuid::Uuid;

    fn entry(
        home_goals: Option<i16>,
        away_goals: Option<i16>,
        with_stats: bool,
    ) -> HeadToHeadEntry {
        HeadToHeadEntry {
            match_id: Uuid::now_v7(),
            kickoff_at: Utc.with_ymd_and_hms(2025, 11, 1, 18, 0, 0).unwrap(),
            competition_name: "NB I".into(),
            home_name: "A".into(),
            away_name: "B".into(),
            home_goals,
            away_goals,
            home_corners: with_stats.then_some(4),
            away_corners: with_stats.then_some(6),
            home_yellow: with_stats.then_some(2),
            away_yellow: with_stats.then_some(1),
            home_red: with_stats.then_some(0),
            away_red: with_stats.then_some(0),
            home_xg: None,
            away_xg: None,
        }
    }

    #[test]
    fn away_only_stats_do_not_inflate_coverage() {
        let mut one_sided = entry(Some(1), Some(0), false);
        one_sided.away_corners = Some(5);
        one_sided.away_yellow = Some(3);
        one_sided.away_red = Some(1);
        let s = summarise_head_to_head(&[one_sided]).unwrap();
        assert_eq!(s.with_stats, 1, "a vendég-oldali statisztika is számít");
        assert_eq!(s.corners_matches, 0, "pár nélkül nincs szöglet-coverage");
        assert_eq!(s.cards_matches, 0, "pár nélkül nincs lap-coverage");
        assert!(s.corners_avg.is_none(), "a fél oldal nem ad átlagot");
        assert!(s.cards_avg.is_none(), "a fél oldal nem ad átlagot");
    }

    /// A lap-coverage nevezője pontosan az, amiből a `cards_avg` számol:
    /// ha bármelyik piros hiányzik, a meccs nem növeli a coverage-et.
    #[test]
    fn cards_coverage_matches_the_average_denominator() {
        let mut missing_away_red = entry(Some(2), Some(1), true);
        missing_away_red.away_red = None;
        let s = summarise_head_to_head(&[missing_away_red]).unwrap();
        assert_eq!(s.with_stats, 1);
        assert_eq!(
            s.cards_matches, 0,
            "a hiányzó piros miatt nincs lap-coverage"
        );
        assert!(s.cards_avg.is_none());
        assert_eq!(s.corners_matches, 1, "a szögletpár teljes, ez számít");
    }

    #[test]
    fn summary_computes_goals_btts_and_over_with_coverage() {
        let entries = vec![
            entry(Some(1), Some(1), true),
            entry(Some(2), Some(0), true),
            entry(Some(0), Some(3), false),
        ];
        let s = summarise_head_to_head(&entries).unwrap();
        assert_eq!(s.matches, 3);
        assert_eq!(s.with_stats, 2);
        assert_eq!(s.corners_matches, 2);
        assert_eq!(s.cards_matches, 2);
        assert_eq!(s.total_goals, Some(7));
        assert_eq!(s.btts_pct, Some(33.3));
        assert_eq!(s.over25_pct, Some(33.3));
        assert_eq!(s.corners_avg, Some(10.0));
        assert_eq!(s.cards_avg, Some(3.0));
    }

    #[test]
    fn summary_is_none_without_matches_and_null_without_stats() {
        assert!(summarise_head_to_head(&[]).is_none());
        let s = summarise_head_to_head(&[entry(Some(1), Some(0), false)]).unwrap();
        assert_eq!(s.total_goals, Some(1));
        assert_eq!(s.corners_avg, None);
        assert_eq!(s.cards_avg, None);
        assert_eq!(s.with_stats, 0);
    }
}

#[cfg(test)]
mod competition_format_tests {
    use super::competition_has_league_table;

    #[test]
    fn cup_and_series_have_no_league_table() {
        assert!(!competition_has_league_table("Magyar Kupa", 0));
        assert!(!competition_has_league_table("League Cup", 0));
        assert!(!competition_has_league_table("FA Kupa", 0));
        assert!(!competition_has_league_table("World Cup", 1));
        assert!(!competition_has_league_table("Szuperkupa", 1));
    }

    #[test]
    fn domestic_leagues_keep_the_table() {
        assert!(competition_has_league_table("NB I", 1));
        assert!(competition_has_league_table("Premier League", 1));
        assert!(competition_has_league_table("La Liga", 1));
    }
}
