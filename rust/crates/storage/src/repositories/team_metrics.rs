//! Csapat advanced metrikák egy verseny/szezon szeletből (2026-12-16).
//!
//! Források: fact.match_team_stats (research team_statistics: birtoklás,
//! passzok, lövésblokkok, szerelések, védések, tizenegyesek), fact.match_stats
//! (kanonikus lövés/szöglet/lap/xG) és core.match_result. Csak meglévő adatból
//! számol; amit a forrás nem ad (pl. kisebb liga), az a metrika kimarad.

use std::collections::HashMap;

use anyhow::{Context, Result};
use serde::{Deserialize, Serialize};
use sqlx::{FromRow, PgPool};
use utoipa::ToSchema;
use uuid::Uuid;

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct TeamMetricRow {
    pub key: String,
    pub label: String,
    pub category: String,
    pub team_avg: f64,
    pub league_avg: f64,
    pub team_total: Option<f64>,
    pub league_total: Option<f64>,
    pub diff_pct: f64,
    pub sample: i64,
    pub league_sample: i64,
    pub unit: String,
    pub higher_is_better: bool,
    pub direction: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct MetricHighlight {
    pub kind: String,
    pub metric_key: String,
    pub label: String,
    pub detail: String,
    pub diff_pct: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct MetricCorrelation {
    pub key: String,
    pub label: String,
    pub detail: String,
    pub sample: i64,
    pub win_pct: Option<f64>,
    pub draw_pct: Option<f64>,
    pub loss_pct: Option<f64>,
    pub no_win_pct: Option<f64>,
    pub points_per_match: Option<f64>,
    pub overall_win_pct: Option<f64>,
    pub note: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct TeamMetricsResponse {
    pub team_id: Uuid,
    pub team_name: String,
    pub competition_id: Uuid,
    pub competition_name: String,
    pub season_id: Uuid,
    pub season_label: String,
    pub matches_played: i64,
    pub stats_matches: i64,
    pub xg_matches: i64,
    pub team_stats_matches: i64,
    pub metrics: Vec<TeamMetricRow>,
    pub strengths: Vec<MetricHighlight>,
    pub weaknesses: Vec<MetricHighlight>,
    pub correlations: Vec<MetricCorrelation>,
    pub note: String,
}

#[derive(Debug, Clone, FromRow)]
struct KeeperAggRow {
    match_id: Uuid,
    side: String,
    saves: Option<f64>,
    goals_prevented: Option<f64>,
}

#[derive(Debug, Clone, FromRow)]
struct XgAggRow {
    match_id: Uuid,
    side: String,
    xg: Option<f64>,
}

#[derive(Debug, Clone, FromRow)]
struct StatsMatchRow {
    match_id: Uuid,
    home_team_id: Uuid,
    away_team_id: Uuid,
    home_goals: Option<i16>,
    away_goals: Option<i16>,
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

struct MetricDef {
    key: &'static str,
    label: &'static str,
    category: &'static str,
    unit: &'static str,
    higher_is_better: bool,
}

const DEFS: &[MetricDef] = &[
    MetricDef {
        key: "goals_for",
        label: "Gól / meccs",
        category: "Támadás",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "xg_for",
        label: "xG / meccs",
        category: "Támadás",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "shots_for",
        label: "Lövés / meccs",
        category: "Támadás",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "shots_on_target_for",
        label: "Kaput talált lövés / meccs",
        category: "Támadás",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "shot_accuracy",
        label: "Kaput találati arány (SOT/lövés)",
        category: "Támadás",
        unit: "percent",
        higher_is_better: true,
    },
    MetricDef {
        key: "conversion",
        label: "Gólkonverzió (gól/lövés)",
        category: "Támadás",
        unit: "percent",
        higher_is_better: true,
    },
    MetricDef {
        key: "big_chances",
        label: "Nagy helyzet / meccs",
        category: "Támadás",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "penalty_shots",
        label: "Tizenegyes kísérlet / meccs",
        category: "Támadás",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "penalty_goals",
        label: "Tizenegyes gól / meccs",
        category: "Támadás",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "goals_against",
        label: "Kapott gól / meccs",
        category: "Védelem",
        unit: "number",
        higher_is_better: false,
    },
    MetricDef {
        key: "xg_against",
        label: "Kapott xG / meccs",
        category: "Védelem",
        unit: "number",
        higher_is_better: false,
    },
    MetricDef {
        key: "shots_against",
        label: "Kapott lövés / meccs",
        category: "Védelem",
        unit: "number",
        higher_is_better: false,
    },
    MetricDef {
        key: "shots_on_target_against",
        label: "Kapott kaput talált lövés / meccs",
        category: "Védelem",
        unit: "number",
        higher_is_better: false,
    },
    MetricDef {
        key: "clean_sheet_pct",
        label: "Kapott gól nélküli meccsek",
        category: "Védelem",
        unit: "percent",
        higher_is_better: true,
    },
    MetricDef {
        key: "blocked_shots",
        label: "Blokkolt lövés / meccs",
        category: "Védelem",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "tackles",
        label: "Szerelés / meccs",
        category: "Védelem",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "interceptions",
        label: "Labdaszerzés / meccs",
        category: "Védelem",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "clearances",
        label: "Felszabadítás / meccs",
        category: "Védelem",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "saves",
        label: "Védés / meccs",
        category: "Kapus",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "save_pct",
        label: "Védési arány (védés / kaput talált ellenfél)",
        category: "Kapus",
        unit: "percent",
        higher_is_better: true,
    },
    MetricDef {
        key: "goals_prevented",
        label: "Megelőzött gól (Goals prevented) / meccs",
        category: "Kapus",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "possession",
        label: "Birtoklás",
        category: "Birtoklás / középpálya",
        unit: "percent",
        higher_is_better: true,
    },
    MetricDef {
        key: "passes",
        label: "Passz / meccs",
        category: "Birtoklás / középpálya",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "accurate_passes",
        label: "Pontos passz / meccs",
        category: "Birtoklás / középpálya",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "pass_pct",
        label: "Passzpontosság",
        category: "Birtoklás / középpálya",
        unit: "percent",
        higher_is_better: true,
    },
    MetricDef {
        key: "crosses",
        label: "Beadás / meccs",
        category: "Birtoklás / középpálya",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "accurate_crosses",
        label: "Pontos beadás / meccs",
        category: "Birtoklás / középpálya",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "long_balls",
        label: "Hosszú labda / meccs",
        category: "Birtoklás / középpálya",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "accurate_long_balls",
        label: "Pontos hosszú labda / meccs",
        category: "Birtoklás / középpálya",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "fouls_for",
        label: "Szabálytalanság / meccs",
        category: "Fegyelem",
        unit: "number",
        higher_is_better: false,
    },
    MetricDef {
        key: "yellow_for",
        label: "Sárga lap / meccs",
        category: "Fegyelem",
        unit: "number",
        higher_is_better: false,
    },
    MetricDef {
        key: "red_for",
        label: "Piros lap / meccs",
        category: "Fegyelem",
        unit: "number",
        higher_is_better: false,
    },
    MetricDef {
        key: "offsides",
        label: "Les / meccs",
        category: "Fegyelem",
        unit: "number",
        higher_is_better: false,
    },
    MetricDef {
        key: "corners_for",
        label: "Szöglet / meccs",
        category: "Támadás",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "points",
        label: "Pont / meccs",
        category: "Eredmény",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "win_pct",
        label: "Győzelmi arány",
        category: "Eredmény",
        unit: "percent",
        higher_is_better: true,
    },
    MetricDef {
        key: "btts_pct",
        label: "BTTS meccsek",
        category: "Eredmény",
        unit: "percent",
        higher_is_better: true,
    },
    MetricDef {
        key: "over25_pct",
        label: "O2.5 meccsek",
        category: "Eredmény",
        unit: "percent",
        higher_is_better: true,
    },
];

/// A research team_statistics kulcsát kanonikus, kisbetűs metrika-kulcsra
/// és skálára képezi. A százalékos értékeket 0..1 törtre hozzuk.
fn canonical_stat(raw: &str) -> Option<(&'static str, f64)> {
    let folded: String = raw
        .chars()
        .filter(|c| c.is_ascii_alphanumeric())
        .flat_map(char::to_lowercase)
        .collect();
    let mapped: (&'static str, f64) = match folded.as_str() {
        "possessionpct" | "possession" | "ballpossession" | "ballpossesion" => ("possession", 0.01),
        "totalshots" | "totalshot" => ("shots_for", 1.0),
        "shotsontarget" => ("shots_on_target_for", 1.0),
        "shotpct" => ("shot_pct", 1.0),
        "woncorners" | "corners" => ("corners_for", 1.0),
        "foulscommitted" | "fouls" => ("fouls_for", 1.0),
        "yellowcards" => ("yellow_for", 1.0),
        "redcards" => ("red_for", 1.0),
        "offsides" => ("offsides", 1.0),
        "saves" => ("saves", 1.0),
        "penaltykickgoals" => ("penalty_goals", 1.0),
        "penaltykickshots" => ("penalty_shots", 1.0),
        "totalpasses" | "passes" => ("passes", 1.0),
        "accuratepasses" => ("accurate_passes", 1.0),
        "passpct" => ("pass_pct", 1.0),
        "totalcrosses" => ("crosses", 1.0),
        "accuratecrosses" => ("accurate_crosses", 1.0),
        "crosspct" => ("cross_pct", 1.0),
        "totallongballs" => ("long_balls", 1.0),
        "accuratelongballs" => ("accurate_long_balls", 1.0),
        "longballpct" => ("long_ball_pct", 1.0),
        "blockedshots" => ("blocked_shots", 1.0),
        "totaltackles" | "tackles" => ("tackles", 1.0),
        "effectivetackles" => ("effective_tackles", 1.0),
        "tacklepct" => ("tackle_pct", 1.0),
        "totalclearance" | "clearances" => ("clearances", 1.0),
        "effectiveclearance" => ("effective_clearances", 1.0),
        "interceptions" => ("interceptions", 1.0),
        "bigchances" => ("big_chances", 1.0),
        "bigchancesmissed" => ("big_chances_missed", 1.0),
        "expectedgoals" | "expectedgoalsxg" | "xg" => ("xg_for", 1.0),
        "expectedgoalsconceded" | "xgconceded" => ("xg_against", 1.0),
        _ => return None,
    };
    Some(mapped)
}

/// Mérkőzés-oldal értékei: kanonikus kulcs -> érték.
type SideMap = HashMap<&'static str, f64>;

/// Játékos-statisztikából és shotmapből származó kiegészítések egy meccs-oldalhoz.
#[derive(Debug, Clone, Copy, Default)]
struct MatchSideExtras {
    saves: Option<f64>,
    goals_prevented: Option<f64>,
    shot_xg: Option<f64>,
    player_xg: Option<f64>,
}

fn put_opt(map: &mut SideMap, key: &'static str, value: Option<f64>) {
    if let Some(v) = value
        && v.is_finite()
    {
        map.insert(key, v);
    }
}

fn put_int(map: &mut SideMap, key: &'static str, value: Option<i32>) {
    put_opt(map, key, value.map(|v| v as f64));
}

#[derive(Clone, Copy)]
enum Side {
    Home,
    Away,
}

impl Side {
    fn key(self) -> &'static str {
        match self {
            Side::Home => "home",
            Side::Away => "away",
        }
    }

    fn opposite(self) -> Self {
        match self {
            Side::Home => Side::Away,
            Side::Away => Side::Home,
        }
    }
}

fn apply_extras(map: &mut SideMap, extras: Option<&MatchSideExtras>) {
    let Some(extras) = extras else { return };
    if !map.contains_key("saves")
        && let Some(v) = extras.saves
        && v.is_finite()
    {
        map.insert("saves", v);
    }
    if let Some(v) = extras.goals_prevented
        && v.is_finite()
    {
        map.insert("goals_prevented", v);
    }
    if !map.contains_key("xg_for") {
        let xg = extras
            .shot_xg
            .filter(|v| v.is_finite())
            .or_else(|| extras.player_xg.filter(|v| v.is_finite()));
        if let Some(v) = xg {
            map.insert("xg_for", v);
        }
    }
}

fn build_side_map(
    row: &StatsMatchRow,
    side: Side,
    team_stats: &HashMap<(Uuid, String, String), f64>,
    side_extras: &HashMap<(Uuid, String), MatchSideExtras>,
) -> SideMap {
    let mut map = build_raw_side(row, side, team_stats, side_extras);
    let (goals_for, goals_against) = match side {
        Side::Home => (row.home_goals, row.away_goals),
        Side::Away => (row.away_goals, row.home_goals),
    };
    let opp = build_raw_side(row, side.opposite(), team_stats, side_extras);
    let opp_get = |key: &'static str| opp.get(key).copied();
    put_opt(&mut map, "shots_against", opp_get("shots_for"));
    put_opt(
        &mut map,
        "shots_on_target_against",
        opp_get("shots_on_target_for"),
    );
    put_opt(&mut map, "corners_against", opp_get("corners_for"));
    put_opt(&mut map, "fouls_against", opp_get("fouls_for"));
    put_opt(&mut map, "yellow_against", opp_get("yellow_for"));
    put_opt(&mut map, "red_against", opp_get("red_for"));
    put_opt(&mut map, "xg_against", opp_get("xg_for"));
    put_opt(&mut map, "possession_against", opp_get("possession"));
    put_opt(&mut map, "pass_pct_against", opp_get("pass_pct"));
    put_opt(&mut map, "passes_against", opp_get("passes"));

    if let (Some(gf), Some(ga)) = (goals_for, goals_against) {
        map.insert("goals_for", gf as f64);
        map.insert("goals_against", ga as f64);
        let points = if gf > ga {
            3.0
        } else if gf == ga {
            1.0
        } else {
            0.0
        };
        map.insert("points", points);
        map.insert("win_pct", if gf > ga { 1.0 } else { 0.0 });
        map.insert("btts_pct", if gf > 0 && ga > 0 { 1.0 } else { 0.0 });
        map.insert("over25_pct", if gf + ga >= 3 { 1.0 } else { 0.0 });
        map.insert("clean_sheet_pct", if ga == 0 { 1.0 } else { 0.0 });
    }
    if let (Some(shots), Some(gf)) = (map.get("shots_for").copied(), goals_for)
        && shots > 0.0
    {
        map.insert("conversion", gf as f64 / shots);
    }
    if let (Some(shots), Some(sot)) = (
        map.get("shots_for").copied(),
        map.get("shots_on_target_for").copied(),
    ) && shots > 0.0
    {
        map.insert("shot_accuracy", (sot / shots).clamp(0.0, 1.0));
    }
    if let (Some(saves), Some(sot_ag)) = (
        map.get("saves").copied(),
        map.get("shots_on_target_against").copied(),
    ) && sot_ag > 0.0
    {
        map.insert("save_pct", (saves / sot_ag).clamp(0.0, 1.0));
    }
    map
}

/// Egy meccs-oldal nyers mutatói (ellenfél-értékek nélkül), a research
/// team_statistics, a kanonikus match_stats és a játékos/shotmap xG fallbackök
/// összefésülésével.
fn build_raw_side(
    row: &StatsMatchRow,
    side: Side,
    team_stats: &HashMap<(Uuid, String, String), f64>,
    side_extras: &HashMap<(Uuid, String), MatchSideExtras>,
) -> SideMap {
    let mut map: SideMap = HashMap::new();
    let prefix = side.key();
    for ((match_id, stat_side, stat_key), value) in team_stats {
        if *match_id != row.match_id || stat_side != prefix {
            continue;
        }
        if let Some((key, scale)) = canonical_stat(stat_key) {
            map.entry(key).or_insert_with(|| value * scale);
        }
    }
    let (shots, sot, corners, yellow, red, fouls, xg) = match side {
        Side::Home => (
            row.home_shots,
            row.home_shots_on_target,
            row.home_corners,
            row.home_yellow,
            row.home_red,
            row.home_fouls,
            row.home_xg,
        ),
        Side::Away => (
            row.away_shots,
            row.away_shots_on_target,
            row.away_corners,
            row.away_yellow,
            row.away_red,
            row.away_fouls,
            row.away_xg,
        ),
    };
    // A kanonikus match_stats kiegészíti, ami a team_statisticsből hiányzik
    // (pl. xG, vagy ha a meccshez csak match_stats sor van).
    let mut fallback: SideMap = SideMap::new();
    put_int(&mut fallback, "shots_for", shots);
    put_int(&mut fallback, "shots_on_target_for", sot);
    put_int(&mut fallback, "corners_for", corners);
    put_int(&mut fallback, "yellow_for", yellow);
    put_int(&mut fallback, "red_for", red);
    put_int(&mut fallback, "fouls_for", fouls);
    put_opt(&mut fallback, "xg_for", xg);
    for (key, value) in fallback {
        map.entry(key).or_insert(value);
    }
    apply_extras(
        &mut map,
        side_extras.get(&(row.match_id, prefix.to_string())),
    );
    map.retain(|_, v| v.is_finite());
    map
}

pub async fn fetch_team_metrics(
    pool: &PgPool,
    team_id: Uuid,
    competition_filter: Option<Uuid>,
) -> Result<Option<TeamMetricsResponse>> {
    let team_name: Option<String> = sqlx::query_scalar("SELECT name FROM core.team WHERE id = $1")
        .bind(team_id)
        .fetch_optional(pool)
        .await
        .context("csapat név lekérése")?;
    let Some(team_name) = team_name else {
        return Ok(None);
    };

    let resolved: Option<(Uuid, String, Uuid, String)> = sqlx::query_as(
        "SELECT m.competition_id, c.name, m.season_id, s.label
           FROM core.match m
           JOIN core.competition c ON c.id = m.competition_id
           JOIN core.season s ON s.id = m.season_id
          WHERE (m.home_team_id = $1 OR m.away_team_id = $1)
            AND ($2::uuid IS NULL OR m.competition_id = $2)
            AND m.status IN ('finished', 'awarded')
          ORDER BY m.kickoff_at DESC LIMIT 1",
    )
    .bind(team_id)
    .bind(competition_filter)
    .fetch_optional(pool)
    .await
    .context("csapat verseny/szezon feloldása")?;
    let Some((competition_id, competition_name, season_id, season_label)) = resolved else {
        return Ok(None);
    };

    let rows = sqlx::query_as::<_, StatsMatchRow>(
        "SELECT m.id AS match_id, m.home_team_id, m.away_team_id,
                COALESCE(r.home_et, r.home_ft) AS home_goals,
                COALESCE(r.away_et, r.away_ft) AS away_goals,
                ms.home_shots, ms.away_shots,
                ms.home_shots_on_target, ms.away_shots_on_target,
                ms.home_corners, ms.away_corners,
                ms.home_yellow, ms.away_yellow,
                ms.home_red, ms.away_red,
                ms.home_fouls, ms.away_fouls,
                COALESCE(ms.home_xg, (SELECT x.home_xg FROM fact.match_stats x
                    WHERE x.match_id = m.id AND x.home_xg IS NOT NULL
                    ORDER BY x.captured_at DESC LIMIT 1))::float8 AS home_xg,
                COALESCE(ms.away_xg, (SELECT x.away_xg FROM fact.match_stats x
                    WHERE x.match_id = m.id AND x.away_xg IS NOT NULL
                    ORDER BY x.captured_at DESC LIMIT 1))::float8 AS away_xg
           FROM core.match m
           LEFT JOIN core.match_result r ON r.match_id = m.id AND r.validity = 'valid'
           LEFT JOIN LATERAL (
               SELECT x.* FROM fact.match_stats x
               JOIN ops.source s ON s.id = x.source_id
              WHERE x.match_id = m.id
              ORDER BY (s.code = 'research') DESC, x.captured_at DESC
              LIMIT 1
           ) ms ON true
          WHERE m.competition_id = $1 AND m.season_id = $2
            AND m.status IN ('finished', 'awarded')",
    )
    .bind(competition_id)
    .bind(season_id)
    .fetch_all(pool)
    .await
    .context("csapat statisztika-meccsek lekérése")?;

    let stat_rows: Vec<(Uuid, String, String, f64)> = sqlx::query_as(
        "SELECT DISTINCT ON (t.match_id, t.side, t.stat_key)
                t.match_id, t.side, t.stat_key, t.value::float8
           FROM fact.match_team_stats t
           JOIN ops.source src ON src.id = t.source_id
           JOIN core.match m ON m.id = t.match_id
          WHERE m.competition_id = $1 AND m.season_id = $2
            AND m.status IN ('finished', 'awarded')
            AND t.period = 'all' AND t.value IS NOT NULL
          ORDER BY t.match_id, t.side, t.stat_key,
                   (src.code = 'research') DESC, t.captured_at DESC",
    )
    .bind(competition_id)
    .bind(season_id)
    .fetch_all(pool)
    .await
    .context("csapat team-statisztika lekérése")?;
    let mut team_stats: HashMap<(Uuid, String, String), f64> = HashMap::new();
    for (match_id, side, stat_key, value) in stat_rows {
        team_stats.insert((match_id, side, stat_key), value);
    }

    // Kapus-metrikák a játékos-statisztikából (FotMob aug-nov: Saves,
    // Goals prevented). A Dec ESPN player stat sorai minden játékosra
    // ismétlik a csapat-értéket, ezért azokat nem összegezzük.
    let keeper_rows = sqlx::query_as::<_, KeeperAggRow>(
        "SELECT p.match_id, p.side,
                sum(p.value) FILTER (WHERE p.stat_key = 'Saves')::float8 AS saves,
                sum(p.value) FILTER (WHERE p.stat_key = 'Goals prevented')::float8 AS goals_prevented
           FROM fact.match_player_stats p
           JOIN core.match m ON m.id = p.match_id
          WHERE m.competition_id = $1 AND m.season_id = $2
            AND m.status IN ('finished', 'awarded')
            AND p.stat_key IN ('Saves', 'Goals prevented')
          GROUP BY p.match_id, p.side",
    )
    .bind(competition_id)
    .bind(season_id)
    .fetch_all(pool)
    .await
    .context("kapus player-statisztika lekérése")?;

    let shot_xg_rows = sqlx::query_as::<_, XgAggRow>(
        "SELECT s.match_id, s.side, sum(s.xg)::float8 AS xg
           FROM fact.match_shots s
           JOIN core.match m ON m.id = s.match_id
          WHERE m.competition_id = $1 AND m.season_id = $2
            AND m.status IN ('finished', 'awarded')
            AND s.xg IS NOT NULL
          GROUP BY s.match_id, s.side",
    )
    .bind(competition_id)
    .bind(season_id)
    .fetch_all(pool)
    .await
    .context("shotmap xG lekérése")?;

    let player_xg_rows = sqlx::query_as::<_, XgAggRow>(
        "SELECT p.match_id, p.side,
                COALESCE(
                    sum(p.value) FILTER (WHERE p.stat_key = 'Expected goals (xG)'),
                    sum(p.value) FILTER (WHERE p.stat_key = 'xG Non-penalty')
                )::float8 AS xg
           FROM fact.match_player_stats p
           JOIN core.match m ON m.id = p.match_id
          WHERE m.competition_id = $1 AND m.season_id = $2
            AND m.status IN ('finished', 'awarded')
            AND p.stat_key IN ('Expected goals (xG)', 'xG Non-penalty')
            AND p.value IS NOT NULL
          GROUP BY p.match_id, p.side",
    )
    .bind(competition_id)
    .bind(season_id)
    .fetch_all(pool)
    .await
    .context("játékos xG lekérése")?;

    let mut side_extras: HashMap<(Uuid, String), MatchSideExtras> = HashMap::new();
    for row in keeper_rows {
        let entry = side_extras.entry((row.match_id, row.side)).or_default();
        entry.saves = row.saves;
        entry.goals_prevented = row.goals_prevented;
    }
    for row in shot_xg_rows {
        if let Some(xg) = row.xg {
            side_extras
                .entry((row.match_id, row.side))
                .or_default()
                .shot_xg = Some(xg);
        }
    }
    for row in player_xg_rows {
        if let Some(xg) = row.xg {
            side_extras
                .entry((row.match_id, row.side))
                .or_default()
                .player_xg = Some(xg);
        }
    }

    let mut team_acc: HashMap<&'static str, (f64, i64)> = HashMap::new();
    let mut league_acc: HashMap<&'static str, (f64, i64)> = HashMap::new();
    let mut matches_played = 0i64;
    let mut stats_matches = 0i64;
    let mut xg_matches = 0i64;
    let mut team_stats_matches = 0i64;

    let mut appearances: Vec<(SideMap, Option<(i16, i16)>)> = Vec::new();
    for row in &rows {
        let home = build_side_map(row, Side::Home, &team_stats, &side_extras);
        let away = build_side_map(row, Side::Away, &team_stats, &side_extras);
        let is_team = row.home_team_id == team_id || row.away_team_id == team_id;
        if is_team {
            matches_played += 1;
            if row.home_shots.is_some()
                || row.away_shots.is_some()
                || home.contains_key("shots_for")
            {
                stats_matches += 1;
            }
            if row.home_xg.is_some() || row.away_xg.is_some() {
                xg_matches += 1;
            }
            if team_stats.keys().any(|(m, _, _)| *m == row.match_id) {
                team_stats_matches += 1;
            }
        }
        for (side_id, map) in [(row.home_team_id, &home), (row.away_team_id, &away)] {
            for def in DEFS {
                if let Some(value) = map.get(def.key) {
                    let l = league_acc.entry(def.key).or_insert((0.0, 0));
                    l.0 += value;
                    l.1 += 1;
                    if side_id == team_id {
                        let t = team_acc.entry(def.key).or_insert((0.0, 0));
                        t.0 += value;
                        t.1 += 1;
                    }
                }
            }
            if side_id == team_id {
                let goals = match (row.home_team_id == team_id, row.home_goals, row.away_goals) {
                    (true, Some(h), Some(a)) => Some((h, a)),
                    (false, Some(h), Some(a)) => Some((a, h)),
                    _ => None,
                };
                appearances.push((map.clone(), goals));
            }
        }
    }

    let mut metrics = Vec::new();
    for def in DEFS {
        let Some((t_sum, t_n)) = team_acc.get(def.key) else {
            continue;
        };
        let Some((l_sum, l_n)) = league_acc.get(def.key) else {
            continue;
        };
        if *t_n == 0 || *l_n == 0 {
            continue;
        }
        let team_avg = t_sum / *t_n as f64;
        let league_avg = l_sum / *l_n as f64;
        if !team_avg.is_finite() || !league_avg.is_finite() {
            continue;
        }
        let diff_pct = if league_avg.abs() > 1e-12 {
            (team_avg - league_avg) / league_avg * 100.0
        } else {
            0.0
        };
        let direction = if diff_pct > 8.0 {
            "above"
        } else if diff_pct < -8.0 {
            "below"
        } else {
            "near"
        };
        let totals = if def.unit == "number" {
            (Some(*t_sum), Some(*l_sum))
        } else {
            (None, None)
        };
        metrics.push(TeamMetricRow {
            key: def.key.into(),
            label: def.label.into(),
            category: def.category.into(),
            team_avg,
            league_avg,
            team_total: totals.0,
            league_total: totals.1,
            diff_pct,
            sample: *t_n,
            league_sample: *l_n,
            unit: def.unit.into(),
            higher_is_better: def.higher_is_better,
            direction: direction.into(),
        });
    }

    let mut strengths = Vec::new();
    let mut weaknesses = Vec::new();
    for m in &metrics {
        if m.sample < 3 || m.diff_pct.abs() < 10.0 {
            continue;
        }
        let is_good = if m.higher_is_better {
            m.diff_pct > 0.0
        } else {
            m.diff_pct < 0.0
        };
        let detail = format!(
            "{} vs ligaátlag {} ({})",
            format_metric(&m.team_avg, &m.unit),
            format_metric(&m.league_avg, &m.unit),
            signed_pct(m.diff_pct)
        );
        let item = MetricHighlight {
            kind: if is_good {
                "strength".into()
            } else {
                "weakness".into()
            },
            metric_key: m.key.clone(),
            label: m.label.clone(),
            detail,
            diff_pct: m.diff_pct,
        };
        if is_good {
            strengths.push(item);
        } else {
            weaknesses.push(item);
        }
    }
    strengths.sort_by(|a, b| {
        b.diff_pct
            .abs()
            .partial_cmp(&a.diff_pct.abs())
            .unwrap_or(std::cmp::Ordering::Equal)
    });
    weaknesses.sort_by(|a, b| {
        b.diff_pct
            .abs()
            .partial_cmp(&a.diff_pct.abs())
            .unwrap_or(std::cmp::Ordering::Equal)
    });
    strengths.truncate(5);
    weaknesses.truncate(5);

    // Összefüggések a csapat saját befejezett meccsein.
    let mut overall_win_pct = None;
    let mut overall_ppm = None;
    let played_with_result = appearances.iter().filter(|(_, g)| g.is_some()).count();
    if played_with_result > 0 {
        let wins = appearances
            .iter()
            .filter(|(_, g)| matches!(g, Some((gf, ga)) if gf > ga))
            .count();
        let points: f64 = appearances
            .iter()
            .filter_map(|(_, g)| {
                g.map(|(gf, ga)| {
                    if gf > ga {
                        3.0
                    } else if gf == ga {
                        1.0
                    } else {
                        0.0
                    }
                })
            })
            .sum();
        overall_win_pct = Some(wins as f64 / played_with_result as f64);
        overall_ppm = Some(points / played_with_result as f64);
    }

    type CondFn = fn(&SideMap) -> Option<bool>;
    let conditions: [(&str, &str, CondFn); 11] = [
        ("shots_more", "Több lövés mint az ellenfél", |s| {
            Some(s.get("shots_for")? > s.get("shots_against")?)
        }),
        ("sot_more", "Több kaput talált lövés", |s| {
            Some(s.get("shots_on_target_for")? > s.get("shots_on_target_against")?)
        }),
        ("xg_more", "Több xG mint az ellenfél", |s| {
            Some(s.get("xg_for")? > s.get("xg_against")?)
        }),
        ("possession_more", "Több birtoklás", |s| {
            Some(s.get("possession")? > s.get("possession_against")?)
        }),
        ("pass_pct_more", "Jobb passzpontosság", |s| {
            Some(s.get("pass_pct")? > s.get("pass_pct_against")?)
        }),
        ("passes_more", "Több passz", |s| {
            Some(s.get("passes")? > s.get("passes_against")?)
        }),
        ("corners_more", "Több szöglet", |s| {
            Some(s.get("corners_for")? > s.get("corners_against")?)
        }),
        ("cards_more", "Több lap mint az ellenfél", |s| {
            Some(
                s.get("yellow_for")? + s.get("red_for")?
                    > s.get("yellow_against")? + s.get("red_against")?,
            )
        }),
        ("cards_fewer", "Kevesebb lap mint az ellenfél", |s| {
            Some(
                s.get("yellow_for")? + s.get("red_for")?
                    < s.get("yellow_against")? + s.get("red_against")?,
            )
        }),
        ("penalty_awarded", "Tizenegyeshez jutott", |s| {
            Some(*s.get("penalty_shots")? > 0.0)
        }),
        ("red_card", "Piros lapot kapott", |s| {
            Some(*s.get("red_for")? > 0.0)
        }),
    ];
    let mut correlations = Vec::new();
    for (key, label, cond) in conditions {
        let mut sample = 0i64;
        let mut wins = 0i64;
        let mut draws = 0i64;
        let mut losses = 0i64;
        let mut points = 0.0f64;
        for (map, goals) in &appearances {
            let Some(true) = cond(map) else { continue };
            let Some((gf, ga)) = goals else { continue };
            sample += 1;
            if gf > ga {
                wins += 1;
                points += 3.0;
            } else if gf == ga {
                draws += 1;
                points += 1.0;
            } else {
                losses += 1;
            }
        }
        if sample < 2 {
            continue;
        }
        let win_pct = wins as f64 / sample as f64;
        let draw_pct = draws as f64 / sample as f64;
        let loss_pct = losses as f64 / sample as f64;
        let ppm = points / sample as f64;
        let ppm_text = format!("{:.2}", ppm);
        let mut detail = format!(
            "{} meccs · győzelem {} · döntetlen {} · vereség {} · {} pont/meccs",
            sample,
            pct(win_pct),
            pct(draw_pct),
            pct(loss_pct),
            ppm_text
        );
        if let Some(overall) = overall_win_pct {
            let delta = (win_pct - overall) * 100.0;
            detail += &format!(
                " · győzelem összesen {} ({})",
                pct(overall),
                signed_pp(delta)
            );
        }
        if let Some(overall) = overall_ppm {
            detail += &format!(" · összesen {:.2} pont/meccs", overall);
        }
        let note = if losses == 0 && draws == 0 {
            "minden ilyen meccsen nyert".into()
        } else if wins == 0 {
            "nem hozott győzelmet".into()
        } else {
            String::new()
        };
        correlations.push(MetricCorrelation {
            key: key.into(),
            label: label.into(),
            detail,
            sample,
            win_pct: Some(win_pct),
            draw_pct: Some(draw_pct),
            loss_pct: Some(loss_pct),
            no_win_pct: Some(draw_pct + loss_pct),
            points_per_match: Some(ppm),
            overall_win_pct,
            note,
        });
    }

    Ok(Some(TeamMetricsResponse {
        team_id, team_name, competition_id, competition_name, season_id, season_label,
        matches_played, stats_matches, xg_matches, team_stats_matches,
        metrics, strengths, weaknesses, correlations,
        note: "A statisztikák a research team_statistics (birtoklás, passzok, védelem, kapus), a kanonikus match_stats, valamint hiány esetén a shotmap/játékos-statisztika xG és kapus (Saves, Goals prevented) adataiból számoltak; ahol a forrás nem adott adatot, ott a metrika kimarad.".into(),
    }))
}

fn format_metric(value: &f64, unit: &str) -> String {
    if unit == "percent" {
        pct(*value)
    } else {
        format!("{:.2}", value)
    }
}

fn pct(value: f64) -> String {
    format!("{:.0}%", value * 100.0)
}

fn signed_pct(value: f64) -> String {
    format!("{:+.0}%", value)
}

fn signed_pp(value: f64) -> String {
    format!("{:+.0} pp", value)
}
