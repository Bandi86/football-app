use anyhow::Result;
use chrono::{DateTime, NaiveDate, Utc};
use sqlx::{FromRow, PgPool};
use uuid::Uuid;

#[derive(Debug, Clone)]
pub struct DayFilter {
    pub date: NaiveDate,
    pub timezone: String,
    pub include_all: bool,
    /// Opcionális verseny-szűrő (verseny-adatlap).
    pub competition_id: Option<Uuid>,
    /// A nap körüli ablak napokban (0 = csak az adott nap).
    pub window_days: i64,
    /// Opcionális csapat-szűrő (csapat-adatlap: hazai vagy vendég).
    pub team_id: Option<Uuid>,
}

#[derive(Debug, Clone, FromRow, serde::Serialize)]
pub struct DayMatchRow {
    pub match_id: Uuid,
    /// S215: a duplikátum-szűrés ID-alapú, nem név-alapú (a név-fuzzy merge tiltott).
    pub home_team_id: Uuid,
    pub away_team_id: Uuid,
    pub kickoff_at: DateTime<Utc>,
    pub kickoff_precision: String,
    pub status: String,
    pub home_name: String,
    pub away_name: String,
    pub home_score: Option<i16>,
    pub away_score: Option<i16>,
    pub publish_state: String,
    pub blockers: serde_json::Value,
    pub competition_id: Uuid,
    pub competition_name: String,
    pub country_code: Option<String>,
    pub country_name: Option<String>,
    pub tier: i16,
    pub priority: i32,
    pub round_label: Option<String>,
    pub home_ht: Option<i16>,
    pub away_ht: Option<i16>,
    pub home_et: Option<i16>,
    pub away_et: Option<i16>,
    pub home_pens: Option<i16>,
    pub away_pens: Option<i16>,
    pub home_position: Option<i16>,
    pub away_position: Option<i16>,
    pub odds: Option<serde_json::Value>,
    pub market_count: Option<i32>,
    pub odds_source: Option<String>,
    pub odds_captured_at: Option<DateTime<Utc>>,
    pub odds_trust_state: Option<String>,
    pub home_logo: Option<String>,
    pub away_logo: Option<String>,
    pub competition_logo: Option<String>,
    pub home_elo: Option<f64>,
    pub away_elo: Option<f64>,
    /// A research élő játékideje (perc), ha van — S134.
    pub minute: Option<i32>,
}

/// 2026-12-02: egy már lejátszott meccs `date_only` helyőrzője akkor sem valós
/// fixture, ha a forrás napja éjfélen átcsúszott (Coventry–Ipswich: v1 12-02
/// 12:00Z, research 12-01 20:00Z, finished 2:0). A `fetch_day` és a
/// `fetch_day_gaps` ugyanezt a szűrést használja, hogy a lista és a
/// hiány-mutatók ne csússzanak el egymástól.
///
/// Csak eredmény nélküli placeholdert rejt el: egy lezárt helyőrző-sor
/// eredménye nem tűnhet el.
const PLAYED_DATE_ONLY_GUARD: &str = "NOT (
    m.kickoff_precision = 'date_only'
    AND NOT EXISTS (SELECT 1 FROM core.match_result pr WHERE pr.match_id = m.id)
    AND EXISTS (
        SELECT 1 FROM core.match pm
         WHERE pm.competition_id = m.competition_id
           AND pm.kickoff_precision = 'exact'
           AND pm.status = 'finished'
           AND least(pm.home_team_id, pm.away_team_id)
               = least(m.home_team_id, m.away_team_id)
           AND greatest(pm.home_team_id, pm.away_team_id)
               = greatest(m.home_team_id, m.away_team_id)
           AND pm.kickoff_at BETWEEN m.kickoff_at - interval '36 hours'
                                 AND m.kickoff_at + interval '36 hours'
    )
)";

/// 2026-12-12: ha egy `date_only` helyőrzőnek ugyanarra a csapatpárra van
/// **egyetlen** `exact` testvére ±3 napon belül (bármely versenyben), a
/// helyőrző nem hiteles napi fixture: a forrás dátuma vagy verseny-besorolása
/// hibás. A pontos sor a hiteles, ezért a helyőrző nem jelenhet meg rossz
/// napon/versenyben. Csak eredmény nélküli helyőrzőt rejtünk el, és csak
/// egyértelmű (1 db) pontos testvérnél — két valódi meccs (pl. kupa + liga)
/// esetén nem tippelünk.
const ORPHAN_DATE_ONLY_GUARD: &str = "NOT (
    m.kickoff_precision = 'date_only'
    AND NOT EXISTS (SELECT 1 FROM core.match_result pr WHERE pr.match_id = m.id)
    AND 1 = (
        SELECT count(*) FROM core.match pm
         WHERE pm.kickoff_precision = 'exact'
           AND pm.status <> 'canceled'
           AND pm.id <> m.id
           AND least(pm.home_team_id, pm.away_team_id)
               = least(m.home_team_id, m.away_team_id)
           AND greatest(pm.home_team_id, pm.away_team_id)
               = greatest(m.home_team_id, m.away_team_id)
           AND pm.kickoff_at BETWEEN m.kickoff_at - interval '3 days'
                                 AND m.kickoff_at + interval '3 days'
    )
)";

pub async fn fetch_day(pool: &PgPool, filter: &DayFilter) -> Result<Vec<DayMatchRow>> {
    // A tabella-helyezés a lezárt szezonmeccsekből számolódik (ugyanaz a
    // pont → gólkülönbség → lőtt gól → név szabály, mint a verseny-tabellánál),
    // nem a `core.standing` pillanatképből, mert az a research-frissítés óta
    // elavulhat (2026-12-20: az NB I napi pozíciói 3 hetes pillanatképet
    // mutattak, pl. Győr 1. helyen). Csak a nap ablakában érintett
    // verseny-szezonokra számol, hogy ne fusson a teljes archívumon.
    let sql = format!(
        "WITH day_window AS (
             SELECT DISTINCT m0.competition_id, m0.season_id
             FROM core.match m0
             WHERE m0.kickoff_at >= ((($1::date - ($5::int))::timestamp) AT TIME ZONE $2)
               AND m0.kickoff_at < (((($1::date + ($5::int)) + 1)::timestamp) AT TIME ZONE $2)
               AND m0.status <> 'canceled'
         ), season_positions AS (
             SELECT c.competition_id, c.season_id, c.team_id,
                    row_number() OVER (
                        PARTITION BY c.competition_id, c.season_id
                        ORDER BY (c.wins * 3 + c.draws) DESC,
                                 (c.goals_for - c.goals_against) DESC,
                                 c.goals_for DESC,
                                 tm.name
                    )::smallint AS position
             FROM (
                 SELECT m.competition_id, m.season_id, a.team_id,
                        count(*)::bigint AS played,
                        count(*) FILTER (WHERE a.gf > a.ga)::bigint AS wins,
                        count(*) FILTER (WHERE a.gf = a.ga)::bigint AS draws,
                        COALESCE(sum(a.gf), 0)::bigint AS goals_for,
                        COALESCE(sum(a.ga), 0)::bigint AS goals_against
                 FROM day_window w
                 JOIN core.match m
                   ON m.competition_id = w.competition_id AND m.season_id = w.season_id
                 JOIN core.match_result r ON r.match_id = m.id
                 CROSS JOIN LATERAL (
                     VALUES
                       (m.home_team_id, COALESCE(r.home_et, r.home_ft), COALESCE(r.away_et, r.away_ft)),
                       (m.away_team_id, COALESCE(r.away_et, r.away_ft), COALESCE(r.home_et, r.home_ft))
                 ) AS a(team_id, gf, ga)
                 WHERE m.status IN ('finished', 'awarded')
                   AND r.validity = 'valid'
                   AND COALESCE(r.home_et, r.home_ft) IS NOT NULL
                   AND COALESCE(r.away_et, r.away_ft) IS NOT NULL
                 GROUP BY m.competition_id, m.season_id, a.team_id
             ) c
             JOIN core.team tm ON tm.id = c.team_id
         )
         SELECT
            m.id AS match_id,
            m.home_team_id, m.away_team_id,
            m.kickoff_at,
            m.kickoff_precision,
            m.status,
            home.name AS home_name,
            away.name AS away_name,
            -- 2026-12-18: élő pontszám. Csak élő/félidős státusznál és csak
            -- ÉRVÉNYES (nem-negatív, szám) értéknél — a lezárt eredmény a
            -- core.match_result-ból jön, ez kizárólag a pillanatnyi állás.
            CASE WHEN m.status IN ('live', 'halftime')
                 THEN NULLIF(ls.live_home, '')::smallint
                 ELSE r.home_ft
            END AS home_score,
            CASE WHEN m.status IN ('live', 'halftime')
                 THEN NULLIF(ls.live_away, '')::smallint
                 ELSE r.away_ft
            END AS away_score,
            g.state AS publish_state,
            g.blockers,
            c.id AS competition_id,
            c.name AS competition_name,
            co.code AS country_code,
            co.name AS country_name,
            c.tier,
            c.priority,
            m.round_label,
            r.home_ht, r.away_ht, r.home_et, r.away_et, r.home_pens, r.away_pens,
            sh.position AS home_position,
            sa.position AS away_position,
            o.odds,
            o.market_count,
            os.display_name AS odds_source,
            o.captured_at AS odds_captured_at,
            o.trust_state AS odds_trust_state,
            hl.logo AS home_logo,
            al.logo AS away_logo,
            cl.logo AS competition_logo,
            he.elo AS home_elo,
            ae.elo AS away_elo,
            sm.minute
         FROM core.match m
         JOIN core.team home ON home.id = m.home_team_id
         JOIN core.team away ON away.id = m.away_team_id
         JOIN core.competition c ON c.id = m.competition_id
         LEFT JOIN core.country co ON co.id = c.country_id
         LEFT JOIN core.match_result r ON r.match_id = m.id
         LEFT JOIN season_positions sh
           ON sh.competition_id = m.competition_id AND sh.season_id = m.season_id
          AND sh.team_id = m.home_team_id
         LEFT JOIN season_positions sa
           ON sa.competition_id = m.competition_id AND sa.season_id = m.season_id
          AND sa.team_id = m.away_team_id
         LEFT JOIN LATERAL (
             SELECT jsonb_build_object(
                        'home', COALESCE(max(q.price) FILTER (WHERE q.bookmaker='default' AND q.market='1x2' AND q.outcome='home'), max(q.price) FILTER (WHERE q.bookmaker='B365' AND q.market='1x2' AND q.outcome='home'), max(q.price) FILTER (WHERE q.bookmaker='Tippmix' AND q.market='1x2' AND q.outcome='home'), max(q.price) FILTER (WHERE q.bookmaker='Avg' AND q.market='1x2' AND q.outcome='home'), max(q.price) FILTER (WHERE q.bookmaker='Max' AND q.market='1x2' AND q.outcome='home'), max(q.price) FILTER (WHERE q.market='1x2' AND q.outcome='home')),
                        'draw', COALESCE(max(q.price) FILTER (WHERE q.bookmaker='default' AND q.market='1x2' AND q.outcome='draw'), max(q.price) FILTER (WHERE q.bookmaker='B365' AND q.market='1x2' AND q.outcome='draw'), max(q.price) FILTER (WHERE q.bookmaker='Tippmix' AND q.market='1x2' AND q.outcome='draw'), max(q.price) FILTER (WHERE q.bookmaker='Avg' AND q.market='1x2' AND q.outcome='draw'), max(q.price) FILTER (WHERE q.bookmaker='Max' AND q.market='1x2' AND q.outcome='draw'), max(q.price) FILTER (WHERE q.market='1x2' AND q.outcome='draw')),
                        'away', COALESCE(max(q.price) FILTER (WHERE q.bookmaker='default' AND q.market='1x2' AND q.outcome='away'), max(q.price) FILTER (WHERE q.bookmaker='B365' AND q.market='1x2' AND q.outcome='away'), max(q.price) FILTER (WHERE q.bookmaker='Tippmix' AND q.market='1x2' AND q.outcome='away'), max(q.price) FILTER (WHERE q.bookmaker='Avg' AND q.market='1x2' AND q.outcome='away'), max(q.price) FILTER (WHERE q.bookmaker='Max' AND q.market='1x2' AND q.outcome='away'), max(q.price) FILTER (WHERE q.market='1x2' AND q.outcome='away')),
                        'btts_yes', COALESCE(max(q.price) FILTER (WHERE q.bookmaker='default' AND q.market='btts' AND q.outcome='yes'), max(q.price) FILTER (WHERE q.bookmaker='B365' AND q.market='btts' AND q.outcome='yes'), max(q.price) FILTER (WHERE q.bookmaker='Tippmix' AND q.market='btts' AND q.outcome='yes'), max(q.price) FILTER (WHERE q.bookmaker='Avg' AND q.market='btts' AND q.outcome='yes'), max(q.price) FILTER (WHERE q.bookmaker='Max' AND q.market='btts' AND q.outcome='yes'), max(q.price) FILTER (WHERE q.market='btts' AND q.outcome='yes')),
                        'btts_no', COALESCE(max(q.price) FILTER (WHERE q.bookmaker='default' AND q.market='btts' AND q.outcome='no'), max(q.price) FILTER (WHERE q.bookmaker='B365' AND q.market='btts' AND q.outcome='no'), max(q.price) FILTER (WHERE q.bookmaker='Tippmix' AND q.market='btts' AND q.outcome='no'), max(q.price) FILTER (WHERE q.bookmaker='Avg' AND q.market='btts' AND q.outcome='no'), max(q.price) FILTER (WHERE q.bookmaker='Max' AND q.market='btts' AND q.outcome='no'), max(q.price) FILTER (WHERE q.market='btts' AND q.outcome='no')),
                        'over25', COALESCE(max(q.price) FILTER (WHERE q.bookmaker='default' AND q.market='ou' AND q.outcome='over' AND q.line=2.5), max(q.price) FILTER (WHERE q.bookmaker='B365' AND q.market='ou' AND q.outcome='over' AND q.line=2.5), max(q.price) FILTER (WHERE q.bookmaker='Tippmix' AND q.market='ou' AND q.outcome='over' AND q.line=2.5), max(q.price) FILTER (WHERE q.bookmaker='Avg' AND q.market='ou' AND q.outcome='over' AND q.line=2.5), max(q.price) FILTER (WHERE q.bookmaker='Max' AND q.market='ou' AND q.outcome='over' AND q.line=2.5), max(q.price) FILTER (WHERE q.market='ou' AND q.outcome='over' AND q.line=2.5)),
                        'under25', COALESCE(max(q.price) FILTER (WHERE q.bookmaker='default' AND q.market='ou' AND q.outcome='under' AND q.line=2.5), max(q.price) FILTER (WHERE q.bookmaker='B365' AND q.market='ou' AND q.outcome='under' AND q.line=2.5), max(q.price) FILTER (WHERE q.bookmaker='Tippmix' AND q.market='ou' AND q.outcome='under' AND q.line=2.5), max(q.price) FILTER (WHERE q.bookmaker='Avg' AND q.market='ou' AND q.outcome='under' AND q.line=2.5), max(q.price) FILTER (WHERE q.bookmaker='Max' AND q.market='ou' AND q.outcome='under' AND q.line=2.5), max(q.price) FILTER (WHERE q.market='ou' AND q.outcome='under' AND q.line=2.5))
                    ) AS odds,
                    o.market_count, o.source_id, o.captured_at, o.trust_state
             FROM fact.odds_snapshot o
             JOIN LATERAL (
                 SELECT DISTINCT ON (bookmaker, market, outcome, line) *
                 FROM fact.odds_quote
                 WHERE match_id = o.match_id AND source_id = o.source_id
                 ORDER BY bookmaker, market, outcome, line, (phase = 'closing') DESC
             ) q ON true
             WHERE o.match_id = m.id
             GROUP BY o.market_count, o.source_id, o.captured_at, o.trust_state
             ORDER BY (o.trust_state = 'verified') DESC, o.source_id
             LIMIT 1
         ) o ON true
         LEFT JOIN ops.source os ON os.id = o.source_id
         -- S134: a research pillanatkép játékideje a legfrissebb kiválasztott
         -- match_core obszervációból. Nincs új oszlop a kanonikus meccsen.
         LEFT JOIN LATERAL (
             SELECT (o2.normalized_payload->>'status_minute')::int AS minute
             FROM fact.provenance p
             JOIN stage.observation o2 ON o2.id = p.observation_id
             JOIN ops.source s ON s.id = o2.source_id
             WHERE p.subject_id = m.id AND s.code = 'research'
               AND o2.normalized_payload->>'status_minute' IS NOT NULL
             ORDER BY o2.observed_at DESC
             LIMIT 1
         ) sm ON true
         -- 2026-12-18: élő pontszám (a lezárt eredmény a core.match_result-ból
         -- jön). Külön LATERAL, hogy a perc és a pontszám ne szorítsa egymást:
         -- ha az egyik pillanatképben csak az egyik van meg, a másik ne essen ki.
         LEFT JOIN LATERAL (
             SELECT o2.normalized_payload->'live_score'->>'home' AS live_home,
                    o2.normalized_payload->'live_score'->>'away' AS live_away
             FROM fact.provenance p
             JOIN stage.observation o2 ON o2.id = p.observation_id
             JOIN ops.source s ON s.id = o2.source_id
             WHERE p.subject_id = m.id AND s.code = 'research'
               AND o2.normalized_payload->'live_score' IS NOT NULL
             ORDER BY o2.observed_at DESC
             LIMIT 1
         ) ls ON true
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
             SELECT CASE WHEN a.storage_key IS NOT NULL
                         THEN '/v1/asset/' || a.storage_key
                         ELSE a.url END AS logo
             FROM ops.asset a
             WHERE a.entity_kind = 'competition' AND a.kind = 'logo'
               AND a.entity_id = c.entity_id
             ORDER BY (a.storage_key IS NULL), a.captured_at DESC
             LIMIT 1
         ) cl ON true
         LEFT JOIN LATERAL (
             SELECT e.elo::double precision AS elo
             FROM fact.club_elo e
             WHERE e.club_entity_id = m.home_team_id AND e.as_of <= $1
             ORDER BY e.as_of DESC
             LIMIT 1
         ) he ON true
         LEFT JOIN LATERAL (
             SELECT e.elo::double precision AS elo
             FROM fact.club_elo e
             WHERE e.club_entity_id = m.away_team_id AND e.as_of <= $1
             ORDER BY e.as_of DESC
             LIMIT 1
         ) ae ON true
         JOIN ops.publish_gate g ON g.match_id = m.id
           AND g.publish_date = (m.kickoff_at AT TIME ZONE $2)::date
         -- S216: leállított (canceled) meccsek nem jelennek meg a napi listában.
         WHERE m.status <> 'canceled'
           -- S317: a kezdés nélküli (date_only) helyőrző nem publikálódik,
           -- kivéve ha már van végeredménye: a lejátszott meccs adata nem
           -- tűnhet el.
           AND (m.kickoff_precision = 'exact'
                OR r.home_ft IS NOT NULL OR r.away_ft IS NOT NULL)
           AND {PLAYED_DATE_ONLY_GUARD}
           AND m.kickoff_at >= ((($1::date - ($5::int))::timestamp) AT TIME ZONE $2)
           AND m.kickoff_at < (((($1::date + ($5::int)) + 1)::timestamp) AT TIME ZONE $2)
           AND ($4::uuid IS NULL OR m.competition_id = $4)
           AND ($6::uuid IS NULL OR m.home_team_id = $6 OR m.away_team_id = $6)
           AND ($3::boolean
               OR g.state IN ('verified_publish', 'provisional_publish'))
           AND NOT EXISTS (
               SELECT 1 FROM ops.editorial_hold h WHERE h.match_id = m.id
           )
           -- placeholder_team: helyettesítő csapatnév sor NEM valós meccs;
           -- publish gate / API se mutassa valós meccsként.
           AND lower(btrim(home.name)) NOT IN ('4th ranked','5th ranked','tbd home','tbd away','tbd','to be determined')
                  AND lower(btrim(away.name)) NOT IN ('4th ranked','5th ranked','tbd home','tbd away','tbd','to be determined')
                  AND lower(btrim(home.name)) NOT LIKE 'winner of %' AND lower(btrim(away.name)) NOT LIKE 'winner of %'
                  AND lower(btrim(home.name)) NOT LIKE 'loser of %' AND lower(btrim(away.name)) NOT LIKE 'loser of %'
                  AND lower(btrim(home.name)) NOT LIKE 'winner/loser of %' AND lower(btrim(away.name)) NOT LIKE 'winner/loser of %'
                  AND lower(btrim(home.name)) NOT LIKE 'winner / loser of %' AND lower(btrim(away.name)) NOT LIKE 'winner / loser of %'
         ORDER BY m.kickoff_at, home.name, away.name"
    );
    // Nem perzisztens (nevesítetlen) statement: a Postgres 5 futás után
    // generikus tervre váltana, és a LATERAL-os napi lista ott 0,2 s helyett
    // 6,7 s-ra fut. Így mindig custom terv készül (2026-12-02-i mérés).
    let rows = sqlx::query_as::<_, DayMatchRow>(&sql)
        .persistent(false)
        .bind(filter.date)
        .bind(&filter.timezone)
        .bind(filter.include_all)
        .bind(filter.competition_id)
        .bind(filter.window_days)
        .bind(filter.team_id)
        .fetch_all(pool)
        .await?;

    // S215: a napi lekérés determinisztikusan kiszűri a feloldatlan
    // cross-source duplikátumokat. Az adatot nem írjuk át — a mögöttes sorok
    // továbbra is auditálhatók, és az integritási riport kemény hibát jelez.
    let keys: Vec<_> = rows
        .iter()
        .map(|r| {
            (
                r.home_team_id,
                r.away_team_id,
                r.kickoff_at.date_naive(),
                r.kickoff_precision.as_str(),
                r.match_id,
                r.home_score.is_some() && r.away_score.is_some(),
            )
        })
        .collect();
    let mut losers = duplicate_fixture_losers(&keys);
    losers.extend(orphan_date_only_losers(pool, &rows).await?);
    // 2026-12-12: név-alapú azonos-napos védelem. A S215 ID-alapú kulcsa
    // nem látja, ha ugyanaz a fixture két csapat-entitás alatt él (pl.
    // "Machida" / "Machida Zelvia", "CD Guadalajara" / "Chivas"). Ilyenkor
    // a date_only helyőrzőt rejtjük el, ha ±36 órán belül van pontosan
    // egy névrokon, idővel (vagy eredménnyel) rendelkező testvére. Adatot
    // nem írunk át; ez csak a napi lista determinisztikus szűrése.
    let name_keys: Vec<_> = rows
        .iter()
        .map(|r| {
            (
                r.match_id,
                r.kickoff_at,
                r.home_name.as_str(),
                r.away_name.as_str(),
                r.kickoff_precision == "date_only",
                match (r.home_score, r.away_score) {
                    (Some(home), Some(away)) => Some((home, away)),
                    _ => None,
                },
            )
        })
        .collect();
    let competition_ids: Vec<Uuid> = rows.iter().map(|r| r.competition_id).collect();
    losers.extend(name_variant_same_day_losers_scoped(
        &name_keys,
        Some(&competition_ids),
    ));
    // Ugyanaz a csapatpár ugyanabban a kickoff-pillanatban szintén duplikátum
    // (a két pontos sor esete a paraguayi csoportban) — determinisztikusan
    // egyet megjelenítünk, az adatot itt sem írjuk át.
    let instant_keys: Vec<_> = rows
        .iter()
        .map(|r| {
            (
                r.home_team_id,
                r.away_team_id,
                r.kickoff_at,
                r.kickoff_precision.as_str(),
                r.match_id,
            )
        })
        .collect();
    losers.extend(duplicate_instant_losers(&instant_keys));
    let rows = rows
        .into_iter()
        .filter(|r| !losers.contains(&r.match_id))
        .collect();
    Ok(rows)
}

/// S215: determinisztikus duplikátum-kulcs. A csapatok kanonikus ID-i és az
/// UTC nap alapján dönt — ez nem fuzzy név-összevonás. Csak akkor avatkozik
/// közbe, ha a csoportban van `date_only` placeholder sor. A győztes a
/// lezárt eredményt hordozó sor, utána a pontos kezdésű (több ilyen esetén a
/// legalacsonyabb UUID). 2026-12-02: a tipplap pontos sora `scheduled` volt,
/// míg a v1 placeholder már lezárt eredményt hordozott — a régi szabály a
/// státusz nélküli `exact` sort tartotta meg, és elrejtette az eredményt.
pub fn duplicate_fixture_losers(
    rows: &[(Uuid, Uuid, NaiveDate, &str, Uuid, bool)],
) -> std::collections::HashSet<Uuid> {
    use std::collections::{HashMap, HashSet};

    let mut groups: HashMap<(Uuid, Uuid, NaiveDate), Vec<usize>> = HashMap::new();
    for (i, (home, away, day, _, _, _)) in rows.iter().enumerate() {
        let key = if home <= away {
            (*home, *away, *day)
        } else {
            (*away, *home, *day)
        };
        groups.entry(key).or_default().push(i);
    }

    let mut losers = HashSet::new();
    for indices in groups.values() {
        if indices.len() < 2 || !indices.iter().any(|&i| rows[i].3 == "date_only") {
            continue;
        }
        let winner = indices.iter().copied().max_by_key(|&i| {
            (
                rows[i].5,
                rows[i].3 == "exact",
                std::cmp::Reverse(rows[i].4),
            )
        });
        let Some(winner) = winner else {
            continue;
        };
        for &i in indices {
            if i != winner {
                losers.insert(rows[i].4);
            }
        }
    }
    losers
}

/// Ugyanaz a kanonikus csapatpár ugyanabban a pontos kickoff-pillanatban.
/// Itt nem kell `date_only` jelzés: két `exact` sor esetén is egyet mutatunk.
pub fn duplicate_instant_losers(
    rows: &[(Uuid, Uuid, DateTime<Utc>, &str, Uuid)],
) -> std::collections::HashSet<Uuid> {
    use std::collections::{HashMap, HashSet};
    let mut groups: HashMap<(Uuid, Uuid, DateTime<Utc>), Vec<usize>> = HashMap::new();
    for (i, (home, away, instant, precision, _)) in rows.iter().enumerate() {
        if *precision != "exact" {
            continue;
        }
        let key = if home <= away {
            (*home, *away, *instant)
        } else {
            (*away, *home, *instant)
        };
        groups.entry(key).or_default().push(i);
    }
    let mut losers = HashSet::new();
    for indices in groups.values() {
        if indices.len() < 2 {
            continue;
        }
        let winner = indices.iter().copied().min_by_key(|&i| rows[i].4);
        let Some(winner) = winner else {
            continue;
        };
        for &i in indices {
            if i != winner {
                losers.insert(rows[i].4);
            }
        }
    }
    losers
}

/// A nap `date_only` helyőrzői, amelyeknek ±3 napon belül pontosan egy
/// pontos (`exact`) testvére van ugyanarra a csapatpárra. Egyetlen
/// batch-lekérdezés a nap helyőrzőire: a fő napi SQL-be ágyazott korrelált
/// `count` a teljes táblát pásztázta (mért: 27 s / 768 sor), míg így az
/// `id = ANY(...)` + csapatpár-index 0,04 s alatt fut.
async fn orphan_date_only_losers(
    pool: &PgPool,
    rows: &[DayMatchRow],
) -> Result<std::collections::HashSet<Uuid>> {
    let ids: Vec<Uuid> = rows
        .iter()
        .filter(|row| {
            row.kickoff_precision == "date_only"
                && (row.home_score.is_none() || row.away_score.is_none())
        })
        .map(|row| row.match_id)
        .collect();
    if ids.is_empty() {
        return Ok(std::collections::HashSet::new());
    }
    let losers: Vec<Uuid> = sqlx::query_scalar(
        "SELECT p.id
           FROM core.match p
          WHERE p.id = ANY($1)
            AND 1 = (
                SELECT count(*) FROM core.match e
                 WHERE e.kickoff_precision = 'exact'
                   AND e.status <> 'canceled'
                   AND e.id <> p.id
                   AND least(e.home_team_id, e.away_team_id)
                       = least(p.home_team_id, p.away_team_id)
                   AND greatest(e.home_team_id, e.away_team_id)
                       = greatest(p.home_team_id, p.away_team_id)
                   AND e.kickoff_at BETWEEN p.kickoff_at - interval '3 days'
                                         AND p.kickoff_at + interval '3 days'
            )",
    )
    .bind(&ids)
    .fetch_all(pool)
    .await?;
    Ok(losers.into_iter().collect())
}

/// Név-alapú, azonos-napos duplikátum-szűrő (S-duplikatum-2026-12-12).
///
/// A S215 ID-alapú kulcsa nem látja, ha ugyanaz a fixture két csapat- vagy
/// verseny-entitás alatt él (pl. "Machida" / "Machida Zelvia", "J. League"
/// / "Japanese J1 League"). Ez a szűrő ±36 órán belül névrokon sorokat
/// csoportosít, és a csoportból egyet megtart. **Eredmény-ütközésnél nem
/// rejt el semmit** (két különböző, eredményes sor emberi döntést kér), és
/// adatot nem ír át — ez csak a napi lista determinisztikus szűrése.
pub type NamedFixtureRow<'a> = (
    Uuid,
    DateTime<Utc>,
    &'a str,
    &'a str,
    bool,
    Option<(i16, i16)>,
);

/// A záró női jelölő tokenek eltávolítása (a linker WOMEN_NAME_MARKERS
/// listájával egyezően, ismétlődően is: "Ternana Femminile (W)" → "Ternana").
fn strip_all_women_markers(name: &str) -> String {
    const MARKERS: [&str; 7] = [
        "w",
        "women",
        "frauen",
        "femenino",
        "femenina",
        "femminile",
        "noi",
    ];
    fn marker(token: &str) -> bool {
        let cleaned = token.trim_matches(|c: char| !c.is_alphanumeric());
        !cleaned.is_empty()
            && MARKERS.contains(&football_domain::identity::fold_keep_separators(cleaned).as_str())
    }
    let mut current = name.trim().to_string();
    loop {
        let trimmed = current.trim();
        let next = if let Some(before_close) = trimmed.strip_suffix(')')
            && let Some(open) = before_close.rfind('(')
            && marker(&before_close[open + 1..])
        {
            Some(before_close[..open].trim_end().to_string())
        } else if let Some((before, last)) = trimmed.rsplit_once(char::is_whitespace)
            && marker(last)
        {
            Some(before.trim_end().to_string())
        } else {
            None
        };
        match next {
            Some(base) if !base.is_empty() => current = base,
            _ => return current,
        }
    }
}

pub fn name_variant_same_day_losers(
    rows: &[NamedFixtureRow<'_>],
) -> std::collections::HashSet<Uuid> {
    name_variant_same_day_losers_scoped(rows, None)
}

/// Ugyanaz, opcionális verseny-azonosítóval: azonos versenyen belül a női
/// jelölő eltérése (pl. "Tenerife" vs "Tenerife (női)") is ugyanannak a
/// fixture-nek számít, még akkor is, ha az egyik sor csapata hibás
/// kontextussal (férfiként) jött létre. Külön versenyek között a jelölő
/// eltérése nem számít egyezésnek (férfi PL vs női WSL ugyanaznap lehet két
/// valódi meccs).
pub fn name_variant_same_day_losers_scoped(
    rows: &[NamedFixtureRow<'_>],
    competitions: Option<&[Uuid]>,
) -> std::collections::HashSet<Uuid> {
    use std::collections::{HashMap, HashSet};

    fn root(parent: &mut [usize], mut index: usize) -> usize {
        while parent[index] != index {
            parent[index] = parent[parent[index]];
            index = parent[index];
        }
        index
    }

    // Blokkoló index: csak azok a párok jönnek szóba, amelyeknek van közös,
    // megkülönböztető névtokenje. A 750 soros napokon a teljes O(n²) több
    // tízezer felesleges név-hasonlítást jelentett (mért: 39 s API).
    fn blocking_tokens(name: &str) -> Vec<String> {
        const STOP: [&str; 24] = [
            "fc", "cf", "sc", "ac", "afc", "cd", "ud", "sv", "fk", "sk", "bk", "if", "club",
            "calcio", "cfc", "the", "de", "do", "of", "and", "u19", "u20", "u21", "u23",
        ];
        name.to_lowercase()
            .split(|c: char| !c.is_alphanumeric())
            .filter(|token| token.len() >= 3 && !STOP.contains(token))
            .map(str::to_string)
            .collect()
    }
    let mut buckets: HashMap<String, Vec<usize>> = HashMap::new();
    // A foldolást/tokenizálást soronként egyszer végezzük (S307 mintája):
    // a páronkénti újraszámolás korábban 20 s-ra lassította a nagy napot.
    let name_keys: Vec<(
        football_domain::identity::NameKey,
        football_domain::identity::NameKey,
    )> = rows
        .iter()
        .map(|(_, _, home, away, _, _)| {
            (
                football_domain::identity::NameKey::of(home),
                football_domain::identity::NameKey::of(away),
            )
        })
        .collect();
    let stripped_keys: Vec<(
        football_domain::identity::NameKey,
        football_domain::identity::NameKey,
    )> = rows
        .iter()
        .map(|(_, _, home, away, _, _)| {
            (
                football_domain::identity::NameKey::of(&strip_all_women_markers(home)),
                football_domain::identity::NameKey::of(&strip_all_women_markers(away)),
            )
        })
        .collect();
    for (index, (_, _, home, away, _, _)) in rows.iter().enumerate() {
        let mut tokens = blocking_tokens(home);
        tokens.extend(blocking_tokens(away));
        let sh = strip_all_women_markers(home);
        let sa = strip_all_women_markers(away);
        tokens.extend(blocking_tokens(&sh));
        tokens.extend(blocking_tokens(&sa));
        tokens.sort();
        tokens.dedup();
        for token in tokens {
            buckets.entry(token).or_default().push(index);
        }
    }
    let mut seen: HashSet<(usize, usize)> = HashSet::new();

    let mut parent: Vec<usize> = (0..rows.len()).collect();
    for indices in buckets.values() {
        for a in 0..indices.len() {
            for b in (a + 1)..indices.len() {
                let (i, j) = (indices[a].min(indices[b]), indices[a].max(indices[b]));
                if !seen.insert((i, j)) {
                    continue;
                }
                let (_, kickoff_i, _, _, _, result_i) = rows[i];
                let (_, kickoff_j, _, _, _, result_j) = rows[j];
                if (kickoff_j - kickoff_i).num_seconds().abs() > 36 * 3600 {
                    continue;
                }
                if let (Some(a), Some(b)) = (result_i, result_j)
                    && a != b
                {
                    continue;
                }
                // Csak akkor vonunk össze, ha legalább az egyik sor informativebb:
                // date_only helyőrző, vagy már van eredménye. Két pontos,
                // eredmény nélküli sor lehet két külön (jövőbeli) fixture —
                // ilyenkor nem tippelünk.
                if !rows[i].4 && result_i.is_none() && !rows[j].4 && result_j.is_none() {
                    continue;
                }
                let same_direct = (name_keys[i].0.likely_same(&name_keys[j].0)
                    && name_keys[i].1.likely_same(&name_keys[j].1))
                    || (name_keys[i].0.likely_same(&name_keys[j].1)
                        && name_keys[i].1.likely_same(&name_keys[j].0));
                let same_competition_women = competitions.is_some_and(|c| c[i] == c[j])
                    && ((stripped_keys[i].0.likely_same(&stripped_keys[j].0)
                        && stripped_keys[i].1.likely_same(&stripped_keys[j].1))
                        || (stripped_keys[i].0.likely_same(&stripped_keys[j].1)
                            && stripped_keys[i].1.likely_same(&stripped_keys[j].0)));
                if !same_direct && !same_competition_women {
                    continue;
                }
                let (ri, rj) = (root(&mut parent, i), root(&mut parent, j));
                if ri != rj {
                    parent[ri] = rj;
                }
            }
        }
    }

    let mut groups: HashMap<usize, Vec<usize>> = HashMap::new();
    for index in 0..rows.len() {
        let key = root(&mut parent, index);
        groups.entry(key).or_default().push(index);
    }

    let mut losers = HashSet::new();
    for indices in groups.values() {
        if indices.len() < 2 {
            continue;
        }
        // Ha a csoportban két különböző eredmény él, nem tippelünk.
        let results: HashSet<(i16, i16)> =
            indices.iter().filter_map(|&index| rows[index].5).collect();
        if results.len() > 1 {
            continue;
        }
        let winner = indices.iter().copied().max_by_key(|&index| {
            (
                rows[index].5.is_some(),
                !rows[index].4,
                std::cmp::Reverse(rows[index].0),
            )
        });
        if let Some(winner) = winner {
            for &index in indices {
                if index != winner {
                    losers.insert(rows[index].0);
                }
            }
        }
    }
    losers
}
/// A nap legutóbbi gate-kiértékelésének ideje (batch/frissítés jelzés).
pub async fn fetch_day_refreshed_at(
    pool: &PgPool,
    date: NaiveDate,
) -> Result<Option<DateTime<Utc>>> {
    let value: Option<DateTime<Utc>> = sqlx::query_scalar(
        "SELECT max(evaluated_at) FROM ops.publish_gate WHERE publish_date = $1",
    )
    .bind(date)
    .fetch_one(pool)
    .await?;
    Ok(value)
}

/// Napi hiány-mutatók (a nap adatminőségének áttekintéséhez).
#[derive(Debug, Clone, Default, FromRow, serde::Serialize)]
pub struct DayGaps {
    /// Kezdésidő nélküli (date_only) meccsek.
    pub missing_kickoff: i64,
    /// Kezdés elmúlt, de a meccs nincs lezárva.
    pub open_past: i64,
    /// Lezárt meccs eredmény nélkül.
    pub missing_result: i64,
    /// Legalább egyik csapatlogó hiányzik.
    pub missing_team_logo: i64,
    /// Verseny-logó hiányzik.
    pub missing_competition_logo: i64,
    /// Nincs odds-snapshot.
    pub missing_odds: i64,
    /// A napon visszatartott (withheld) meccsek.
    pub withheld: i64,
}

/// A nap hiány-mutatói a publishable (verified/provisional) meccsekre.
///
/// Az SQL halmazalapú: a napi ablakot egyszer materializálja (`scoped`), a
/// duplikátum-veszteseket egyszer (`losers`), és a nagy táblák (`core.match`,
/// `match_result`, `team`) csak hash joinban szerepelnek. A korábbi korrelált
/// NOT EXISTS nested loopban 274M `match_result` sort járt be (32 s), ezért itt
/// tilos visszaállítani a korrelált alakot.
pub async fn fetch_day_gaps(pool: &PgPool, filter: &DayFilter) -> Result<DayGaps> {
    let sql = format!(
        "WITH scoped AS MATERIALIZED (
            SELECT m.id, m.competition_id, m.home_team_id, m.away_team_id,
                   m.kickoff_at, m.kickoff_precision, m.status
              FROM core.match m
             WHERE m.kickoff_at
                       >= ((($1::date - ($4::int))::timestamp) AT TIME ZONE $2)
               AND m.kickoff_at
                       < (((($1::date + ($4::int)) + 1)::timestamp) AT TIME ZONE $2)
               AND m.status <> 'canceled'
               -- S317: a kezdes nelkuli (date_only) helyorzo nem publikalodik,
               -- kiveve ha mar van vegeredmenye (a lejatszott meccs adata nem
               -- tunhet el). A tobbi date_only sor a DB-ben marad.
               AND (m.kickoff_precision = 'exact'
                    OR EXISTS (SELECT 1 FROM core.match_result rr
                                WHERE rr.match_id = m.id
                                  AND (rr.home_ft IS NOT NULL OR rr.away_ft IS NOT NULL)))
        ),
        -- S216 + S215: ugyanaz a determinisztikus duplikátum-szűrés, mint a
        -- fetch_day-ben, de egyszer kiszámolva az egész ablakra.
        losers AS MATERIALIZED (
            SELECT id FROM (
                SELECT s.id,
                       row_number() OVER (
                           PARTITION BY least(s.home_team_id, s.away_team_id),
                                        greatest(s.home_team_id, s.away_team_id),
                                        s.kickoff_at
                           ORDER BY s.id
                       ) AS rn
                  FROM scoped s
                 WHERE s.kickoff_precision = 'exact'
            ) s216
             WHERE s216.rn > 1
            UNION
            SELECT id FROM (
                SELECT s.id, s.kickoff_precision,
                       row_number() OVER (
                           PARTITION BY least(s.home_team_id, s.away_team_id),
                                        greatest(s.home_team_id, s.away_team_id),
                                        (s.kickoff_at AT TIME ZONE 'UTC')::date
                           ORDER BY (s.kickoff_precision = 'exact') DESC, s.id
                       ) AS rn
                  FROM scoped s
                 WHERE s.kickoff_precision IN ('exact', 'date_only')
            ) s215
             WHERE s215.rn > 1 AND s215.kickoff_precision = 'date_only'
        ),
        base AS MATERIALIZED (
            SELECT m.id, m.kickoff_at, m.kickoff_precision, m.status, r.home_ft,
                   hl.logo IS NOT NULL AS has_home_logo,
                   al.logo IS NOT NULL AS has_away_logo,
                   cl.logo IS NOT NULL AS has_comp_logo,
                   EXISTS (SELECT 1 FROM fact.odds_snapshot o WHERE o.match_id = m.id) AS has_odds
            FROM scoped m
            JOIN core.competition c ON c.id = m.competition_id
            JOIN core.team home ON home.id = m.home_team_id
            JOIN core.team away ON away.id = m.away_team_id
            JOIN ops.publish_gate g ON g.match_id = m.id
              AND g.publish_date = (m.kickoff_at AT TIME ZONE $2)::date
            LEFT JOIN core.match_result r ON r.match_id = m.id
            LEFT JOIN LATERAL (
                SELECT COALESCE(a.storage_key, a.url) AS logo FROM ops.asset a
                WHERE a.entity_kind = 'team' AND a.kind = 'logo' AND a.entity_id = m.home_team_id
                ORDER BY (a.storage_key IS NULL), a.captured_at DESC LIMIT 1
            ) hl ON true
            LEFT JOIN LATERAL (
                SELECT COALESCE(a.storage_key, a.url) AS logo FROM ops.asset a
                WHERE a.entity_kind = 'team' AND a.kind = 'logo' AND a.entity_id = m.away_team_id
                ORDER BY (a.storage_key IS NULL), a.captured_at DESC LIMIT 1
            ) al ON true
            LEFT JOIN LATERAL (
                SELECT COALESCE(a.storage_key, a.url) AS logo FROM ops.asset a
                WHERE a.entity_kind = 'competition' AND a.kind = 'logo' AND a.entity_id = c.entity_id
                ORDER BY (a.storage_key IS NULL), a.captured_at DESC LIMIT 1
            ) cl ON true
            -- S216: a leállított sorok nem számítanak hiánynak sem.
            WHERE NOT EXISTS (SELECT 1 FROM losers l WHERE l.id = m.id)
              AND {PLAYED_DATE_ONLY_GUARD}
              AND {ORPHAN_DATE_ONLY_GUARD}
              AND ($3::uuid IS NULL OR m.competition_id = $3)
              AND g.state IN ('verified_publish', 'provisional_publish')
              AND NOT EXISTS (
                  SELECT 1 FROM ops.editorial_hold h WHERE h.match_id = m.id
              )
              -- placeholder_team nem valós meccs; nem számoljuk/shown
              AND lower(btrim(home.name)) NOT IN ('4th ranked','5th ranked','tbd home','tbd away','tbd','to be determined')
                  AND lower(btrim(away.name)) NOT IN ('4th ranked','5th ranked','tbd home','tbd away','tbd','to be determined')
                  AND lower(btrim(home.name)) NOT LIKE 'winner of %' AND lower(btrim(away.name)) NOT LIKE 'winner of %'
                  AND lower(btrim(home.name)) NOT LIKE 'loser of %' AND lower(btrim(away.name)) NOT LIKE 'loser of %'
                  AND lower(btrim(home.name)) NOT LIKE 'winner/loser of %' AND lower(btrim(away.name)) NOT LIKE 'winner/loser of %'
                  AND lower(btrim(home.name)) NOT LIKE 'winner / loser of %' AND lower(btrim(away.name)) NOT LIKE 'winner / loser of %'
        )
        SELECT
            count(*) FILTER (WHERE kickoff_precision = 'date_only') AS missing_kickoff,

            -- S163: a kliens szűrőjével azonos küszöb. Az elo/felidos sorok
            -- addig az Elo csoportban vannak (150 perc), csak utana szamitanak
            -- lejartnak, kulonben ketszer jelennenek meg.
            count(*) FILTER (WHERE kickoff_precision <> 'date_only'
                AND status NOT IN ('finished','postponed','canceled','abandoned','awarded')
                AND kickoff_at < now() - CASE
                    WHEN status IN ('live','halftime') THEN interval '150 minutes'
                    ELSE interval '10 minutes' END) AS open_past,
            count(*) FILTER (WHERE status = 'finished' AND home_ft IS NULL) AS missing_result,
            count(*) FILTER (WHERE NOT has_home_logo OR NOT has_away_logo) AS missing_team_logo,
            count(*) FILTER (WHERE NOT has_comp_logo) AS missing_competition_logo,
            count(*) FILTER (WHERE NOT has_odds) AS missing_odds,
            (SELECT count(*) FROM ops.publish_gate gw
              WHERE gw.publish_date = $1 AND gw.state = 'withheld') AS withheld
        FROM base"
    );
    let gaps = sqlx::query_as::<_, DayGaps>(&sql)
        .bind(filter.date)
        .bind(&filter.timezone)
        .bind(filter.competition_id)
        .bind(filter.window_days)
        .fetch_one(pool)
        .await?;
    Ok(gaps)
}

/// A research policy alapértelmezett refresh-intervalja percben (óránkénti
/// belső frissítés; a DB policy ettől eltérhet, pl. régi 360 perces telepítés).
pub const DEFAULT_RESEARCH_REFRESH_INTERVAL_MINUTES: i64 = 60;

/// A scheduler UTC-éjféltől számolt sávjai közül a következő jövőbeli slot.
/// Az `interval_minutes` a policy `refresh` eseményéből jön (a jelenlegi
/// research policy 60 perc → óránkénti sávok, Budapesten :00-kor).
pub fn next_slot_after(now: DateTime<Utc>, interval_minutes: i64) -> DateTime<Utc> {
    let interval = if (30..1440).contains(&interval_minutes) && 1440 % interval_minutes == 0 {
        interval_minutes
    } else {
        DEFAULT_RESEARCH_REFRESH_INTERVAL_MINUTES
    };
    let today = now.date_naive();
    let Some(midnight) = today.and_hms_opt(0, 0, 0) else {
        return now;
    };
    let midnight = midnight.and_utc();
    let slots = 1440 / interval;
    for slot in 0..slots {
        let candidate = midnight + chrono::Duration::minutes(slot * interval);
        if candidate > now {
            return candidate;
        }
    }
    let tomorrow = today + chrono::Duration::days(1);
    tomorrow
        .and_hms_opt(0, 0, 0)
        .map(|t| t.and_utc())
        .unwrap_or(now)
}

/// A research policy refresh-intervalja percben (ha hiányzik, 60).
pub async fn research_refresh_interval_minutes(pool: &PgPool) -> Result<Option<i64>> {
    sqlx::query_scalar(
        "SELECT (e->>'interval_minutes')::bigint
           FROM ops.source_policy p
           CROSS JOIN LATERAL jsonb_array_elements(p.events) e
          WHERE p.source_slug = 'research'
            AND e->>'event_type' = 'refresh'
            AND (e->>'interval_minutes') ~ '^[0-9]+$'
          ORDER BY (e->>'interval_minutes')::bigint DESC
          LIMIT 1",
    )
    .fetch_optional(pool)
    .await
    .map_err(Into::into)
}

/// A következő valós research refresh-időpont (UTC) a policy sávjaiból.
pub async fn next_research_refresh_at(pool: &PgPool, now: DateTime<Utc>) -> Result<DateTime<Utc>> {
    let interval = research_refresh_interval_minutes(pool)
        .await?
        .unwrap_or(DEFAULT_RESEARCH_REFRESH_INTERVAL_MINUTES);
    Ok(next_slot_after(now, interval))
}

#[cfg(test)]
mod refresh_slot_tests {
    use super::next_slot_after;
    use chrono::{TimeZone, Utc};

    #[test]
    fn next_slot_follows_utc_midnight_six_hour_bands() {
        let t = Utc.with_ymd_and_hms(2026, 12, 15, 8, 12, 0).unwrap();
        let next = next_slot_after(t, 360);
        assert_eq!(next, Utc.with_ymd_and_hms(2026, 12, 15, 12, 0, 0).unwrap());
        let late = Utc.with_ymd_and_hms(2026, 12, 15, 20, 0, 0).unwrap();
        assert_eq!(
            next_slot_after(late, 360),
            Utc.with_ymd_and_hms(2026, 12, 16, 0, 0, 0).unwrap()
        );
    }

    #[test]
    fn invalid_interval_falls_back_to_hourly_default() {
        let t = Utc.with_ymd_and_hms(2026, 12, 15, 8, 12, 0).unwrap();
        assert_eq!(next_slot_after(t, 0), next_slot_after(t, 60));
    }

    #[test]
    fn hourly_slots_are_every_full_hour_utc() {
        let t = Utc.with_ymd_and_hms(2026, 12, 15, 8, 12, 0).unwrap();
        assert_eq!(
            next_slot_after(t, 60),
            Utc.with_ymd_and_hms(2026, 12, 15, 9, 0, 0).unwrap()
        );
    }
}

#[cfg(test)]
mod duplicate_fixture_tests {
    use super::{duplicate_fixture_losers, duplicate_instant_losers};
    use chrono::{NaiveDate, TimeZone, Utc};
    use uuid::Uuid;

    fn row(
        id: u8,
        home: u8,
        away: u8,
        precision: &'static str,
    ) -> (Uuid, Uuid, NaiveDate, &'static str, Uuid, bool) {
        row_with_result(id, home, away, precision, false)
    }

    fn row_with_result(
        id: u8,
        home: u8,
        away: u8,
        precision: &'static str,
        has_result: bool,
    ) -> (Uuid, Uuid, NaiveDate, &'static str, Uuid, bool) {
        (
            Uuid::from_u128(home as u128),
            Uuid::from_u128(away as u128),
            NaiveDate::from_ymd_opt(2026, 11, 25).unwrap(),
            precision,
            Uuid::from_u128(id as u128),
            has_result,
        )
    }

    #[test]
    fn date_only_placeholder_duplicates_drop_all_but_exact() {
        // A paraguayi eset: egy pontos ESPN-sor + ket FotMob placeholder.
        let rows = vec![
            row(1, 10, 20, "exact"),
            row(2, 10, 20, "date_only"),
            row(3, 10, 20, "date_only"),
        ];
        let losers = duplicate_fixture_losers(&rows);
        assert_eq!(losers.len(), 2);
        assert!(!losers.contains(&rows[0].4));
        assert!(losers.contains(&rows[1].4));
        assert!(losers.contains(&rows[2].4));
    }

    #[test]
    fn reversed_teams_are_still_one_fixture() {
        let rows = vec![row(1, 20, 10, "exact"), row(2, 10, 20, "date_only")];
        let losers = duplicate_fixture_losers(&rows);
        assert_eq!(losers.len(), 1);
        assert!(losers.contains(&rows[1].4));
    }

    #[test]
    fn the_row_with_the_result_wins_over_a_bare_exact_fixture() {
        // 2026-12-01, League Two: a tipplap pontos sora `scheduled` volt, a v1
        // placeholder viszont már lezárt eredményt hordozott. Az eredményt
        // mutató sor nyer, különben a lista elrejtené a végeredményt.
        let rows = vec![
            row_with_result(1, 10, 20, "date_only", true),
            row(2, 10, 20, "exact"),
        ];
        let losers = duplicate_fixture_losers(&rows);
        assert_eq!(losers.len(), 1);
        assert!(losers.contains(&rows[1].4));
        assert!(!losers.contains(&rows[0].4));
    }

    #[test]
    fn two_exact_matches_on_same_day_are_not_merged() {
        // Ket different competition, mindkETTŐ pontos idővel: nem döntünk,
        // az integritási riport jelez, de az API nem rejt el adatot.
        let rows = vec![row(1, 10, 20, "exact"), row(2, 10, 20, "exact")];
        assert!(duplicate_fixture_losers(&rows).is_empty());
    }

    #[test]
    fn two_exact_rows_at_same_instant_keep_only_one() {
        let instant = Utc.with_ymd_and_hms(2026, 11, 25, 20, 0, 0).unwrap();
        let rows = vec![
            (
                Uuid::from_u128(10),
                Uuid::from_u128(20),
                instant,
                "exact",
                Uuid::from_u128(1),
            ),
            (
                Uuid::from_u128(10),
                Uuid::from_u128(20),
                instant,
                "exact",
                Uuid::from_u128(2),
            ),
        ];
        let losers = duplicate_instant_losers(&rows);
        assert_eq!(losers.len(), 1);
        assert!(losers.contains(&rows[1].4));
    }

    fn name_row(
        id: u8,
        home: &'static str,
        away: &'static str,
        date_only: bool,
        result: Option<(i16, i16)>,
        hours_from_base: i64,
    ) -> super::NamedFixtureRow<'static> {
        let base = Utc.with_ymd_and_hms(2026, 12, 12, 12, 0, 0).unwrap();
        (
            Uuid::from_u128(id as u128),
            base + chrono::Duration::hours(hours_from_base),
            home,
            away,
            date_only,
            result,
        )
    }

    #[test]
    fn placeholder_is_hidden_when_one_named_sibling_has_time_or_result() {
        use super::name_variant_same_day_losers;
        let rows = vec![
            name_row(1, "Machida", "Cerezo Osaka", true, None, 0),
            name_row(2, "Machida Zelvia", "Cerezo Osaka", false, Some((2, 1)), 1),
        ];
        let losers = name_variant_same_day_losers(&rows);
        assert_eq!(losers.len(), 1);
        assert!(losers.contains(&rows[0].0));
    }

    #[test]
    fn equal_results_are_one_fixture_but_conflicting_results_are_kept() {
        use super::name_variant_same_day_losers;
        let equal = vec![
            name_row(
                1,
                "Austria Lustenau",
                "TSV Hartberg",
                false,
                Some((0, 5)),
                0,
            ),
            name_row(
                2,
                "Austria Lustenau",
                "TSV Hartberg",
                false,
                Some((0, 5)),
                0,
            ),
        ];
        let losers = name_variant_same_day_losers(&equal);
        assert_eq!(losers.len(), 1, "azonos eredmény: egy sor marad");

        let conflict = vec![
            name_row(
                1,
                "Santa Fe",
                "Independiente Medellin",
                false,
                Some((2, 1)),
                0,
            ),
            name_row(
                2,
                "Independiente Santa Fe",
                "Independiente Medellin",
                false,
                Some((0, 3)),
                0,
            ),
        ];
        assert!(
            name_variant_same_day_losers(&conflict).is_empty(),
            "eltérő eredmény: emberi döntés, nem rejtünk"
        );
    }

    #[test]
    fn result_bearing_row_wins_over_a_bare_exact_row() {
        use super::name_variant_same_day_losers;
        let rows = vec![
            name_row(1, "Jong AZ Alkmaar", "NAC Breda", false, None, 0),
            name_row(2, "Jong AZ", "NAC Breda", false, Some((1, 2)), 0),
        ];
        let losers = name_variant_same_day_losers(&rows);
        assert_eq!(losers.len(), 1);
        assert!(losers.contains(&rows[0].0));
    }

    #[test]
    fn two_exact_scheduled_rows_are_not_collapsed_without_evidence() {
        use super::name_variant_same_day_losers;
        let rows = vec![
            name_row(1, "Machida", "Cerezo Osaka", false, None, 0),
            name_row(2, "Machida Zelvia", "Cerezo Osaka", false, None, 1),
        ];
        assert!(
            name_variant_same_day_losers(&rows).is_empty(),
            "két pontos, eredmény nélküli sor nem bizonyítottan ugyanaz"
        );
    }

    #[test]
    fn distant_or_unrelated_names_are_never_hidden() {
        use super::name_variant_same_day_losers;
        let far = vec![
            name_row(1, "Machida", "Cerezo Osaka", true, None, 0),
            name_row(2, "Machida Zelvia", "Cerezo Osaka", false, Some((2, 1)), 40),
        ];
        assert!(name_variant_same_day_losers(&far).is_empty());
        let unrelated = vec![
            name_row(1, "Machida", "Cerezo Osaka", true, None, 0),
            name_row(2, "Vissel Kobe", "Urawa Reds", false, Some((2, 1)), 1),
        ];
        assert!(name_variant_same_day_losers(&unrelated).is_empty());
    }
    #[test]
    fn different_teams_or_days_are_never_merged() {
        let rows = vec![
            row(1, 10, 20, "exact"),
            row(2, 10, 21, "date_only"),
            row(3, 11, 20, "date_only"),
        ];
        assert!(duplicate_fixture_losers(&rows).is_empty());
    }
    #[test]
    fn same_competition_women_marker_variant_hides_stale_scheduled_twin() {
        use super::name_variant_same_day_losers_scoped;
        let rows = vec![
            name_row(1, "Tenerife", "Eibar", false, None, 0),
            name_row(2, "Tenerife (női)", "Eibar (női)", false, Some((0, 0)), 0),
            name_row(3, "West Ham (W)", "Aston Villa (női)", false, None, 0),
            name_row(
                4,
                "West Ham United (női)",
                "Aston Villa (női)",
                false,
                Some((2, 1)),
                0,
            ),
            name_row(5, "Como Women", "Parma (női)", false, None, 0),
            name_row(
                6,
                "Calcio Como 1907",
                "Parma Calcio W",
                false,
                Some((1, 1)),
                0,
            ),
        ];
        let comps = vec![
            Uuid::from_u128(100),
            Uuid::from_u128(100),
            Uuid::from_u128(101),
            Uuid::from_u128(101),
            Uuid::from_u128(102),
            Uuid::from_u128(102),
        ];
        let losers = name_variant_same_day_losers_scoped(&rows, Some(&comps));
        for id in [1u128, 3, 5] {
            assert!(
                losers.contains(&Uuid::from_u128(id)),
                "a scheduled duplicate elrejtve"
            );
        }
    }

    #[test]
    fn women_marker_is_not_merged_across_different_competitions() {
        use super::name_variant_same_day_losers_scoped;
        let rows = vec![
            name_row(
                1,
                "Brighton & Hove Albion",
                "Everton",
                false,
                Some((2, 1)),
                0,
            ),
            name_row(
                2,
                "Brighton & Hove Albion (női)",
                "Everton (női)",
                false,
                None,
                0,
            ),
        ];
        let comps = vec![Uuid::from_u128(10), Uuid::from_u128(20)];
        let losers = name_variant_same_day_losers_scoped(&rows, Some(&comps));
        assert!(
            losers.is_empty(),
            "férfi PL és női WSL két külön meccs lehet"
        );
    }
}
