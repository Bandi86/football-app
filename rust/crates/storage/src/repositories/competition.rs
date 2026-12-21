//! Verseny-lista és verseny-adatlap (S11): a napi/környéki, ellenőrzött
//! meccsekből számolt összesítők és csapat-mérlegek. A referencia a
//! Sofascore liga-oldala (fejléc + meccsek + csapatok), a mi adatainkra
//! szűkítve: nincs rating/forma, a W/D/L a megfigyelt ablakból számol.

use anyhow::{Context, Result};
use chrono::NaiveDate;
use sqlx::PgPool;
use uuid::Uuid;

#[derive(Debug, Clone, serde::Serialize, serde::Deserialize, sqlx::FromRow, utoipa::ToSchema)]
pub struct CompetitionListRow {
    pub competition_id: Uuid,
    pub name: String,
    pub country_code: Option<String>,
    pub country_name: Option<String>,
    pub tier: i16,
    pub priority: i32,
    pub logo: Option<String>,
    pub matches: i64,
    pub finished: i64,
    pub live: i64,
    pub scheduled: i64,
}

pub async fn fetch_competitions(
    pool: &PgPool,
    date: NaiveDate,
    timezone: &str,
) -> Result<Vec<CompetitionListRow>> {
    let rows = sqlx::query_as::<_, CompetitionListRow>(
        "SELECT
            c.id AS competition_id,
            c.name,
            co.code AS country_code,
            co.name AS country_name,
            c.tier,
            c.priority,
            lg.logo,
            count(*)::bigint AS matches,
            count(*) FILTER (WHERE m.status = 'finished')::bigint AS finished,
            count(*) FILTER (WHERE m.status IN ('live', 'halftime'))::bigint AS live,
            count(*) FILTER (WHERE m.status = 'scheduled')::bigint AS scheduled
         FROM core.match m
         JOIN ops.publish_gate g ON g.match_id = m.id
           AND g.publish_date = (m.kickoff_at AT TIME ZONE $2)::date
         JOIN core.competition c ON c.id = m.competition_id
         LEFT JOIN core.country co ON co.id = c.country_id
         LEFT JOIN LATERAL (
             SELECT CASE WHEN a.storage_key IS NOT NULL
                         THEN '/v1/asset/' || a.storage_key
                         ELSE a.url END AS logo
             FROM ops.asset a
             WHERE a.entity_kind = 'competition' AND a.kind = 'logo'
               AND a.entity_id = c.entity_id
             ORDER BY (a.storage_key IS NULL), a.captured_at DESC
             LIMIT 1
         ) lg ON true
         WHERE (m.kickoff_at AT TIME ZONE $2)::date = $1
           AND g.state = 'verified_publish'
         GROUP BY c.id, c.name, co.code, co.name, c.tier, c.priority, lg.logo
         ORDER BY c.priority, co.name NULLS LAST, c.name",
    )
    .bind(date)
    .bind(timezone)
    .fetch_all(pool)
    .await?;
    Ok(rows)
}

#[derive(Debug, Clone, serde::Serialize, serde::Deserialize, sqlx::FromRow, utoipa::ToSchema)]
pub struct CompetitionDetailRow {
    pub competition_id: Uuid,
    pub name: String,
    pub country_code: Option<String>,
    pub country_name: Option<String>,
    pub tier: i16,
    pub priority: i32,
    pub logo: Option<String>,
    pub season_label: Option<String>,
    pub matches: i64,
    pub goals: i64,
    pub btts_matches: i64,
    pub home_wins: i64,
    pub draws: i64,
    pub away_wins: i64,
}

pub async fn fetch_competition_detail(
    pool: &PgPool,
    competition_id: Uuid,
    date: NaiveDate,
    timezone: &str,
    window_days: i64,
) -> Result<Option<CompetitionDetailRow>> {
    let row = sqlx::query_as::<_, CompetitionDetailRow>(
        "WITH gated AS (
             SELECT m.id,
                    COALESCE(r.home_et, r.home_ft) AS hf,
                    COALESCE(r.away_et, r.away_ft) AS af
             FROM core.match m
             JOIN ops.publish_gate g ON g.match_id = m.id
               AND g.publish_date = (m.kickoff_at AT TIME ZONE $3)::date
             JOIN core.season s ON s.id = m.season_id
             LEFT JOIN core.match_result r ON r.match_id = m.id
             WHERE m.competition_id = $1
               AND m.kickoff_at >= ((($2::date - ($4::int))::timestamp) AT TIME ZONE $3)
               AND m.kickoff_at < (((($2::date + ($4::int)) + 1)::timestamp) AT TIME ZONE $3)
               AND g.state = 'verified_publish'
         )
         SELECT
            c.id AS competition_id,
            c.name,
            co.code AS country_code,
            co.name AS country_name,
            c.tier,
            c.priority,
            lg.logo,
            (SELECT label FROM core.season s2
              WHERE s2.id = (SELECT m2.season_id FROM core.match m2
                              WHERE m2.competition_id = c.id
                              ORDER BY m2.kickoff_at DESC LIMIT 1)) AS season_label,
            count(gated.id)::bigint AS matches,
            COALESCE(sum(gated.hf + gated.af), 0)::bigint AS goals,
            count(*) FILTER (WHERE gated.hf > 0 AND gated.af > 0)::bigint AS btts_matches,
            count(*) FILTER (WHERE gated.hf > gated.af)::bigint AS home_wins,
            count(*) FILTER (WHERE gated.hf = gated.af)::bigint AS draws,
            count(*) FILTER (WHERE gated.hf < gated.af)::bigint AS away_wins
         FROM core.competition c
         LEFT JOIN core.country co ON co.id = c.country_id
         LEFT JOIN LATERAL (
             SELECT CASE WHEN a.storage_key IS NOT NULL
                         THEN '/v1/asset/' || a.storage_key
                         ELSE a.url END AS logo
             FROM ops.asset a
             WHERE a.entity_kind = 'competition' AND a.kind = 'logo'
               AND a.entity_id = c.entity_id
             ORDER BY (a.storage_key IS NULL), a.captured_at DESC
             LIMIT 1
         ) lg ON true
         LEFT JOIN gated ON true
         WHERE c.id = $1
         GROUP BY c.id, c.name, co.code, co.name, c.tier, c.priority, lg.logo",
    )
    .bind(competition_id)
    .bind(date)
    .bind(timezone)
    .bind(window_days)
    .fetch_optional(pool)
    .await?;
    Ok(row)
}

#[derive(Debug, Clone, serde::Serialize, serde::Deserialize, sqlx::FromRow, utoipa::ToSchema)]
pub struct CompetitionTeamRow {
    pub team_id: Uuid,
    pub name: String,
    pub logo: Option<String>,
    pub played: i64,
    pub wins: i64,
    pub draws: i64,
    pub losses: i64,
    pub goals_for: i64,
    pub goals_against: i64,
}

pub async fn fetch_competition_teams(
    pool: &PgPool,
    competition_id: Uuid,
    date: NaiveDate,
    timezone: &str,
    window_days: i64,
) -> Result<Vec<CompetitionTeamRow>> {
    let rows = sqlx::query_as::<_, CompetitionTeamRow>(
        "WITH gated AS (
             SELECT m.home_team_id AS home_id, m.away_team_id AS away_id,
                    COALESCE(r.home_et, r.home_ft) AS hf,
                    COALESCE(r.away_et, r.away_ft) AS af
             FROM core.match m
             JOIN ops.publish_gate g ON g.match_id = m.id
               AND g.publish_date = (m.kickoff_at AT TIME ZONE $3)::date
             LEFT JOIN core.match_result r ON r.match_id = m.id
             WHERE m.competition_id = $1
               AND m.kickoff_at >= ((($2::date - ($4::int))::timestamp) AT TIME ZONE $3)
               AND m.kickoff_at < (((($2::date + ($4::int)) + 1)::timestamp) AT TIME ZONE $3)
               AND g.state = 'verified_publish'
               AND COALESCE(r.home_et, r.home_ft) IS NOT NULL
               AND COALESCE(r.away_et, r.away_ft) IS NOT NULL
         ), appearances AS (
             SELECT home_id AS team_id, hf AS goals_for, af AS goals_against FROM gated
             UNION ALL
             SELECT away_id, af, hf FROM gated
         )
         SELECT
            t.id AS team_id,
            t.name,
            tl.logo,
            count(*)::bigint AS played,
            count(*) FILTER (WHERE a.goals_for > a.goals_against)::bigint AS wins,
            count(*) FILTER (WHERE a.goals_for = a.goals_against)::bigint AS draws,
            count(*) FILTER (WHERE a.goals_for < a.goals_against)::bigint AS losses,
            COALESCE(sum(a.goals_for), 0)::bigint AS goals_for,
            COALESCE(sum(a.goals_against), 0)::bigint AS goals_against
         FROM appearances a
         JOIN core.team t ON t.id = a.team_id
         LEFT JOIN LATERAL (
             SELECT CASE WHEN ass.storage_key IS NOT NULL
                         THEN '/v1/asset/' || ass.storage_key
                         ELSE ass.url END AS logo
             FROM ops.asset ass
             WHERE ass.entity_kind = 'team' AND ass.kind = 'logo'
               AND ass.entity_id = t.id
             ORDER BY (ass.storage_key IS NULL), ass.captured_at DESC
             LIMIT 1
         ) tl ON true
         GROUP BY t.id, t.name, tl.logo
         ORDER BY wins DESC, (sum(a.goals_for) - sum(a.goals_against)) DESC, t.name",
    )
    .bind(competition_id)
    .bind(date)
    .bind(timezone)
    .bind(window_days)
    .fetch_all(pool)
    .await?;
    Ok(rows)
}

/// Egy verseny szezonjai meccs/eredmény/odds darabszámmal (kliens szezon-nézet).
#[derive(Debug, Clone, serde::Serialize, serde::Deserialize, sqlx::FromRow, utoipa::ToSchema)]
pub struct CompetitionSeasonRow {
    pub label: String,
    pub matches: i64,
    pub with_result: i64,
    pub with_odds: i64,
}

pub async fn fetch_competition_seasons(
    pool: &PgPool,
    competition_id: Uuid,
) -> Result<Vec<CompetitionSeasonRow>> {
    sqlx::query_as(
        "SELECT s.label, count(*)::bigint AS matches,
                count(r.match_id)::bigint AS with_result,
                count(*) FILTER (WHERE EXISTS (
                    SELECT 1 FROM fact.odds_snapshot o WHERE o.match_id = m.id))::bigint AS with_odds
         FROM core.match m
         JOIN core.season s ON s.id = m.season_id
         LEFT JOIN core.match_result r ON r.match_id = m.id
         WHERE m.competition_id = $1
         GROUP BY s.label
         ORDER BY s.label DESC",
    )
    .bind(competition_id)
    .fetch_all(pool)
    .await
    .context("verseny szezonjainak lekérése")
}

/// Tabella-sor a verseny aktuális szezonjából, lejátszott meccsekből számolva.
#[derive(Debug, Clone, serde::Serialize, serde::Deserialize, sqlx::FromRow, utoipa::ToSchema)]
pub struct CompetitionStandingRow {
    pub position: i64,
    pub team_id: Uuid,
    pub name: String,
    pub logo: Option<String>,
    pub played: i64,
    pub wins: i64,
    pub draws: i64,
    pub losses: i64,
    pub goals_for: i64,
    pub goals_against: i64,
    pub goal_diff: i64,
    pub points: i64,
    /// A szezonban erre a csapatra alkalmazott pontlevonások összege (nettó
    /// pontszám = wins*3 + draws - points_deduction). 0, ha nincs levonás.
    pub points_deduction: i64,
}

/// A verseny legfrissebb (legkésőbbi meccsű) szezonjának tabellája. Csak lejátszott,
/// érvényes eredménnyel rendelkező meccsekből számol (as-of: a szezon eddigi
/// állása), a pont 3–1–0, a sorrend nettó pont (bruttó pont - pontlevonás) →
/// gólkülönbség → lőtt gól → név. A pontlevonásokat a core.point_deduction
/// tárolja szezononként és csapatonként; a levonás a played/wins/draws/losses
/// értékeket nem érinti.
/// Minden érvényes, lezárt szezonmeccs számít, akkor is, ha a `round_label`
/// hiányzik (a v1-importált fordulók egy részének nincs címkéje; korábban ez
/// kihagyta a meccseket és hibás tabellát adott, pl. az NB I 2026/27-ben).
/// A szezon összes csapata szerepel (a sorsolásban szereplő, de még 0 lejátszott
/// meccses csapat is, 0 ponttal a tabella végén) — így nem tűnik el csapat.
pub async fn fetch_competition_standings(
    pool: &PgPool,
    competition_id: Uuid,
) -> Result<Vec<CompetitionStandingRow>> {
    let rows = sqlx::query_as::<_, CompetitionStandingRow>(
        "WITH current_season AS (
             SELECT m.season_id
             FROM core.match m
             WHERE m.competition_id = $1
             GROUP BY m.season_id
             ORDER BY max(m.kickoff_at) DESC
             LIMIT 1
         ), played AS (
             SELECT m.home_team_id AS home_id,
                    m.away_team_id AS away_id,
                    COALESCE(r.home_et, r.home_ft) AS hf,
                    COALESCE(r.away_et, r.away_ft) AS af
             FROM core.match m
             JOIN current_season s ON s.season_id = m.season_id
             JOIN core.match_result r ON r.match_id = m.id
             WHERE m.competition_id = $1
               AND m.status IN ('finished', 'awarded')
               AND COALESCE(r.home_et, r.home_ft) IS NOT NULL
               AND COALESCE(r.away_et, r.away_ft) IS NOT NULL
               AND r.validity = 'valid'
         ), appearances AS (
             SELECT home_id AS team_id, hf AS goals_for, af AS goals_against FROM played
             UNION ALL
             SELECT away_id, af, hf FROM played
         ), standing_calc AS (
             SELECT
                a.team_id,
                count(*)::bigint AS played,
                count(*) FILTER (WHERE a.goals_for > a.goals_against)::bigint AS wins,
                count(*) FILTER (WHERE a.goals_for = a.goals_against)::bigint AS draws,
                count(*) FILTER (WHERE a.goals_for < a.goals_against)::bigint AS losses,
                COALESCE(sum(a.goals_for), 0)::bigint AS goals_for,
                COALESCE(sum(a.goals_against), 0)::bigint AS goals_against
             FROM appearances a
             GROUP BY a.team_id
         ), deductions AS (
             SELECT pd.team_id,
                    COALESCE(sum(pd.points), 0)::bigint AS points_deducted
             FROM core.point_deduction pd
             JOIN current_season s ON s.season_id = pd.season_id
             GROUP BY pd.team_id
         ), season_teams AS (
             SELECT m.home_team_id AS team_id
             FROM core.match m
             JOIN current_season s ON s.season_id = m.season_id
             WHERE m.competition_id = $1
               AND m.status <> 'canceled'
               AND NOT m.duplicate_placeholder
             UNION
             SELECT m.away_team_id
             FROM core.match m
             JOIN current_season s ON s.season_id = m.season_id
             WHERE m.competition_id = $1
               AND m.status <> 'canceled'
               AND NOT m.duplicate_placeholder
         )
         SELECT
            row_number() OVER (
                ORDER BY (COALESCE(t.wins, 0) * 3 + COALESCE(t.draws, 0)
                          - COALESCE(d.points_deducted, 0)) DESC,
                         (COALESCE(t.goals_for, 0) - COALESCE(t.goals_against, 0)) DESC,
                         COALESCE(t.goals_for, 0) DESC,
                         tm.name
            )::bigint AS position,
            st.team_id,
            tm.name,
            tl.logo,
            COALESCE(t.played, 0)::bigint AS played,
            COALESCE(t.wins, 0)::bigint AS wins,
            COALESCE(t.draws, 0)::bigint AS draws,
            COALESCE(t.losses, 0)::bigint AS losses,
            COALESCE(t.goals_for, 0)::bigint AS goals_for,
            COALESCE(t.goals_against, 0)::bigint AS goals_against,
            (COALESCE(t.goals_for, 0) - COALESCE(t.goals_against, 0))::bigint AS goal_diff,
            (COALESCE(t.wins, 0) * 3 + COALESCE(t.draws, 0)
             - COALESCE(d.points_deducted, 0))::bigint AS points,
            COALESCE(d.points_deducted, 0)::bigint AS points_deduction
         FROM season_teams st
         LEFT JOIN standing_calc t ON t.team_id = st.team_id
         LEFT JOIN deductions d ON d.team_id = st.team_id
         JOIN core.team tm ON tm.id = st.team_id
         LEFT JOIN LATERAL (
             SELECT CASE WHEN ass.storage_key IS NOT NULL
                         THEN '/v1/asset/' || ass.storage_key
                         ELSE ass.url END AS logo
             FROM ops.asset ass
             WHERE ass.entity_kind = 'team' AND ass.kind = 'logo'
               AND ass.entity_id = tm.id
             ORDER BY (ass.storage_key IS NULL), ass.captured_at DESC
             LIMIT 1
         ) tl ON true
         ORDER BY position",
    )
    .bind(competition_id)
    .fetch_all(pool)
    .await?;
    Ok(rows)
}

/// Szezon-szintű játékosstatisztika a verseny legfrissebb szezonjából.
/// Közvetlenül a `fact.match_player_stats`-ból számol a szezon meccseire
/// (a játékosok a klubjuk szezonja alatt is szerepelhetnek a materializált
/// season_player_stats-ben, ezért az nem használható verseny-szinten).
/// Gól/assziszt/perc összeg, FotMob rating átlag; csapat a legtöbb meccsről.
#[derive(Debug, Clone, serde::Serialize, serde::Deserialize, sqlx::FromRow, utoipa::ToSchema)]
pub struct CompetitionPlayerRow {
    pub rank: i64,
    pub player_id: Uuid,
    pub name: String,
    pub team_name: Option<String>,
    pub goals: i64,
    pub assists: i64,
    pub minutes: i64,
    pub rating: Option<f64>,
}

pub async fn fetch_competition_players(
    pool: &PgPool,
    competition_id: Uuid,
    limit: i64,
) -> Result<Vec<CompetitionPlayerRow>> {
    let rows = sqlx::query_as::<_, CompetitionPlayerRow>(
        "WITH current_season AS (
             SELECT m.season_id
             FROM core.match m
             WHERE m.competition_id = $1
             GROUP BY m.season_id
             ORDER BY max(m.kickoff_at) DESC
             LIMIT 1
         ), season_matches AS (
             SELECT m.id, m.home_team_id, m.away_team_id
             FROM core.match m
             JOIN current_season s ON s.season_id = m.season_id
             WHERE m.competition_id = $1 AND m.status IN ('finished', 'awarded')
         ), player_stats AS (
             SELECT mps.player_entity_id,
                    CASE WHEN mps.side = 'home' THEN sm.home_team_id
                         ELSE sm.away_team_id END AS team_id,
                    mps.match_id, mps.stat_key, mps.value
             FROM fact.match_player_stats mps
             JOIN season_matches sm ON sm.id = mps.match_id
             WHERE mps.player_entity_id IS NOT NULL
               AND mps.stat_key IN ('Goals', 'Assists', 'Minutes played', 'FotMob rating')
         ), per_player AS (
             SELECT player_entity_id,
                    COALESCE(sum(value) FILTER (WHERE stat_key = 'Goals'), 0)::bigint AS goals,
                    COALESCE(sum(value) FILTER (WHERE stat_key = 'Assists'), 0)::bigint AS assists,
                    COALESCE(sum(value) FILTER (WHERE stat_key = 'Minutes played'), 0)::bigint AS minutes,
                    round(avg(value) FILTER (WHERE stat_key = 'FotMob rating')::numeric, 2)::float8 AS rating
             FROM player_stats
             GROUP BY player_entity_id
         ), player_team AS (
             SELECT DISTINCT ON (c.player_entity_id) c.player_entity_id, c.team_id
             FROM (
                 SELECT player_entity_id, team_id, count(DISTINCT match_id) AS matches
                 FROM player_stats
                 GROUP BY player_entity_id, team_id
             ) c
             ORDER BY c.player_entity_id, c.matches DESC, c.team_id
         ), with_team AS (
             SELECT p.*, tm.name AS team_name
             FROM per_player p
             LEFT JOIN player_team pt ON pt.player_entity_id = p.player_entity_id
             LEFT JOIN core.team tm ON tm.id = pt.team_id
             WHERE p.goals > 0 OR p.assists > 0 OR p.minutes > 0
         )
         SELECT row_number() OVER (ORDER BY w.goals DESC, w.assists DESC, w.rating DESC NULLS LAST, e.canonical_name)::bigint AS rank,
                w.player_entity_id AS player_id, e.canonical_name AS name, w.team_name,
                w.goals, w.assists, w.minutes, w.rating
         FROM with_team w
         JOIN core.entity e ON e.id = w.player_entity_id
         ORDER BY rank
         LIMIT $2",
    )
    .bind(competition_id)
    .bind(limit)
    .fetch_all(pool)
    .await?;
    Ok(rows)
}
