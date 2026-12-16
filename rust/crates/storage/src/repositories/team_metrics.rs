//! Csapat advanced metrikák egy verseny/szezon szeletből (2026-12-16).
//!
//! A `fact.match_stats` és `core.match_result` adataiból számol csapat- és
//! ligaátlagokat kategóriákra bontva (támadás, védelem, kapus-becslés,
//! középpálya/fegyelem, eredmény), kiemeli az erősségeket/gyengeségeket és
//! összefüggés-mutatókat ad (pl. több lövés mint az ellenfél -> győzelmi%).
//! Csak ellenőrzött, meglévő adatból számol; amit a forrás nem ad (pl.
//! birtoklás), azt nem találja ki.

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
    pub metrics: Vec<TeamMetricRow>,
    pub strengths: Vec<MetricHighlight>,
    pub weaknesses: Vec<MetricHighlight>,
    pub correlations: Vec<MetricCorrelation>,
    pub note: String,
}

#[derive(Debug, Clone, FromRow)]
struct StatsMatchRow {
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

#[derive(Clone)]
struct SideData {
    team_id: Uuid,
    goals_for: Option<i16>,
    goals_against: Option<i16>,
    shots_for: Option<i32>,
    shots_against: Option<i32>,
    sot_for: Option<i32>,
    sot_against: Option<i32>,
    corners_for: Option<i32>,
    corners_against: Option<i32>,
    fouls_for: Option<i32>,
    yellow_for: Option<i32>,
    red_for: Option<i32>,
    yellow_against: Option<i32>,
    red_against: Option<i32>,
    xg_for: Option<f64>,
    xg_against: Option<f64>,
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
        key: "conversion",
        label: "Gólkonverzió (gól/lövés)",
        category: "Támadás",
        unit: "percent",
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
        key: "saves",
        label: "Becsült védés / meccs",
        category: "Kapus (becsült)",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "save_pct",
        label: "Becsült védési arány",
        category: "Kapus (becsült)",
        unit: "percent",
        higher_is_better: true,
    },
    MetricDef {
        key: "corners_for",
        label: "Szöglet / meccs",
        category: "Középpálya / fegyelem",
        unit: "number",
        higher_is_better: true,
    },
    MetricDef {
        key: "corners_against",
        label: "Kapott szöglet / meccs",
        category: "Középpálya / fegyelem",
        unit: "number",
        higher_is_better: false,
    },
    MetricDef {
        key: "fouls_for",
        label: "Szabálytalanság / meccs",
        category: "Középpálya / fegyelem",
        unit: "number",
        higher_is_better: false,
    },
    MetricDef {
        key: "yellow_for",
        label: "Sárga lap / meccs",
        category: "Középpálya / fegyelem",
        unit: "number",
        higher_is_better: false,
    },
    MetricDef {
        key: "red_for",
        label: "Piros lap / meccs",
        category: "Középpálya / fegyelem",
        unit: "number",
        higher_is_better: false,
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

fn push_opt(out: &mut Vec<(&'static str, f64)>, key: &'static str, v: Option<f64>) {
    if let Some(v) = v {
        out.push((key, v));
    }
}

fn side_values(s: &SideData) -> Vec<(&'static str, f64)> {
    let mut out: Vec<(&'static str, f64)> = Vec::new();
    if let (Some(gf), Some(ga)) = (s.goals_for, s.goals_against) {
        out.push(("goals_for", gf as f64));
        out.push(("goals_against", ga as f64));
        let points = if gf > ga {
            3.0
        } else if gf == ga {
            1.0
        } else {
            0.0
        };
        out.push(("points", points));
        out.push(("win_pct", if gf > ga { 1.0 } else { 0.0 }));
        out.push(("btts_pct", if gf > 0 && ga > 0 { 1.0 } else { 0.0 }));
        out.push(("over25_pct", if gf + ga >= 3 { 1.0 } else { 0.0 }));
        out.push(("clean_sheet_pct", if ga == 0 { 1.0 } else { 0.0 }));
    }
    push_opt(&mut out, "shots_for", s.shots_for.map(|v| v as f64));
    push_opt(&mut out, "shots_against", s.shots_against.map(|v| v as f64));
    push_opt(&mut out, "shots_on_target_for", s.sot_for.map(|v| v as f64));
    push_opt(
        &mut out,
        "shots_on_target_against",
        s.sot_against.map(|v| v as f64),
    );
    push_opt(&mut out, "corners_for", s.corners_for.map(|v| v as f64));
    push_opt(
        &mut out,
        "corners_against",
        s.corners_against.map(|v| v as f64),
    );
    push_opt(&mut out, "fouls_for", s.fouls_for.map(|v| v as f64));
    push_opt(&mut out, "yellow_for", s.yellow_for.map(|v| v as f64));
    push_opt(&mut out, "red_for", s.red_for.map(|v| v as f64));
    push_opt(&mut out, "xg_for", s.xg_for);
    push_opt(&mut out, "xg_against", s.xg_against);
    if let (Some(shots), Some(gf)) = (s.shots_for, s.goals_for)
        && shots > 0
    {
        out.push(("conversion", gf as f64 / shots as f64));
    }
    if let (Some(sot_ag), Some(ga)) = (s.sot_against, s.goals_against) {
        out.push(("saves", (sot_ag - ga as i32).max(0) as f64));
        if sot_ag > 0 {
            out.push((
                "save_pct",
                (1.0 - ga as f64 / sot_ag as f64).clamp(0.0, 1.0),
            ));
        }
    }
    out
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
        "SELECT m.home_team_id, m.away_team_id,
                COALESCE(r.home_et, r.home_ft) AS home_goals,
                COALESCE(r.away_et, r.away_ft) AS away_goals,
                ms.home_shots, ms.away_shots,
                ms.home_shots_on_target, ms.away_shots_on_target,
                ms.home_corners, ms.away_corners,
                ms.home_yellow, ms.away_yellow,
                ms.home_red, ms.away_red,
                ms.home_fouls, ms.away_fouls,
                COALESCE(ms.home_xg, (SELECT x2.home_xg FROM fact.match_stats x2
                    WHERE x2.match_id = m.id AND x2.home_xg IS NOT NULL
                    ORDER BY x2.captured_at DESC LIMIT 1))::float8 AS home_xg,
                COALESCE(ms.away_xg, (SELECT x2.away_xg FROM fact.match_stats x2
                    WHERE x2.match_id = m.id AND x2.away_xg IS NOT NULL
                    ORDER BY x2.captured_at DESC LIMIT 1))::float8 AS away_xg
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

    let mut team_acc: HashMap<&'static str, (f64, i64)> = HashMap::new();
    let mut league_acc: HashMap<&'static str, (f64, i64)> = HashMap::new();
    let mut matches_played = 0i64;
    let mut stats_matches = 0i64;
    let mut xg_matches = 0i64;
    let mut team_wins = 0i64;
    let mut team_result_matches = 0i64;

    for row in &rows {
        let home = SideData {
            team_id: row.home_team_id,
            goals_for: row.home_goals,
            goals_against: row.away_goals,
            shots_for: row.home_shots,
            shots_against: row.away_shots,
            sot_for: row.home_shots_on_target,
            sot_against: row.away_shots_on_target,
            corners_for: row.home_corners,
            corners_against: row.away_corners,
            fouls_for: row.home_fouls,
            yellow_for: row.home_yellow,
            red_for: row.home_red,
            yellow_against: row.away_yellow,
            red_against: row.away_red,
            xg_for: row.home_xg,
            xg_against: row.away_xg,
        };
        let away = SideData {
            team_id: row.away_team_id,
            goals_for: row.away_goals,
            goals_against: row.home_goals,
            shots_for: row.away_shots,
            shots_against: row.home_shots,
            sot_for: row.away_shots_on_target,
            sot_against: row.home_shots_on_target,
            corners_for: row.away_corners,
            corners_against: row.home_corners,
            fouls_for: row.away_fouls,
            yellow_for: row.away_yellow,
            red_for: row.away_red,
            yellow_against: row.home_yellow,
            red_against: row.home_red,
            xg_for: row.away_xg,
            xg_against: row.home_xg,
        };
        let is_team_match = row.home_team_id == team_id || row.away_team_id == team_id;
        if is_team_match {
            matches_played += 1;
            if row.home_shots.is_some() || row.away_shots.is_some() {
                stats_matches += 1;
            }
            if row.home_xg.is_some() || row.away_xg.is_some() {
                xg_matches += 1;
            }
        }
        for side in [&home, &away] {
            for (key, value) in side_values(side) {
                let l = league_acc.entry(key).or_insert((0.0, 0));
                l.0 += value;
                l.1 += 1;
                if side.team_id == team_id {
                    let t = team_acc.entry(key).or_insert((0.0, 0));
                    t.0 += value;
                    t.1 += 1;
                }
            }
            if side.team_id == team_id
                && let (Some(gf), Some(ga)) = (side.goals_for, side.goals_against)
            {
                team_result_matches += 1;
                if gf > ga {
                    team_wins += 1;
                }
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
        metrics.push(TeamMetricRow {
            key: def.key.into(),
            label: def.label.into(),
            category: def.category.into(),
            team_avg,
            league_avg,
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
        if m.sample < 3 {
            continue;
        }
        if m.diff_pct.abs() < 10.0 {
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
    strengths.truncate(4);
    weaknesses.truncate(4);

    // Összefüggések: a csapat saját meccsein a mutató > ellenfél esetén
    // elért győzelmi arány és pont/meccs, az összesített arányhoz képest.
    let overall_win_pct = if team_result_matches > 0 {
        Some(team_wins as f64 / team_result_matches as f64)
    } else {
        None
    };
    let mut correlations = Vec::new();
    type CompareFn = fn(&SideData) -> Option<(f64, f64)>;
    let comparisons: [(&str, &str, CompareFn); 5] = [
        (
            "shots_more",
            "Több lövés mint az ellenfél",
            |s| match (s.shots_for, s.shots_against) {
                (Some(a), Some(b)) => Some((a as f64, b as f64)),
                _ => None,
            },
        ),
        ("sot_more", "Több kaput talált lövés", |s| {
            match (s.sot_for, s.sot_against) {
                (Some(a), Some(b)) => Some((a as f64, b as f64)),
                _ => None,
            }
        }),
        ("xg_more", "Több xG mint az ellenfél", |s| {
            match (s.xg_for, s.xg_against) {
                (Some(a), Some(b)) => Some((a, b)),
                _ => None,
            }
        }),
        ("corners_more", "Több szöglet mint az ellenfél", |s| match (
            s.corners_for,
            s.corners_against,
        ) {
            (Some(a), Some(b)) => Some((a as f64, b as f64)),
            _ => None,
        }),
        ("cards_more", "Több lap mint az ellenfél", |s| {
            match (s.yellow_for, s.red_for, s.yellow_against, s.red_against) {
                (Some(yf), Some(rf), Some(ya), Some(ra)) => {
                    Some(((yf + rf) as f64, (ya + ra) as f64))
                }
                _ => None,
            }
        }),
    ];
    for (key, label, f) in comparisons {
        let mut sample = 0i64;
        let mut wins = 0i64;
        let mut points = 0.0f64;
        for row in &rows {
            let is_home = row.home_team_id == team_id;
            let is_away = row.away_team_id == team_id;
            if !is_home && !is_away {
                continue;
            }
            let side = if is_home {
                SideData {
                    team_id: row.home_team_id,
                    goals_for: row.home_goals,
                    goals_against: row.away_goals,
                    shots_for: row.home_shots,
                    shots_against: row.away_shots,
                    sot_for: row.home_shots_on_target,
                    sot_against: row.away_shots_on_target,
                    corners_for: row.home_corners,
                    corners_against: row.away_corners,
                    fouls_for: row.home_fouls,
                    yellow_for: row.home_yellow,
                    red_for: row.home_red,
                    yellow_against: row.away_yellow,
                    red_against: row.away_red,
                    xg_for: row.home_xg,
                    xg_against: row.away_xg,
                }
            } else {
                SideData {
                    team_id: row.away_team_id,
                    goals_for: row.away_goals,
                    goals_against: row.home_goals,
                    shots_for: row.away_shots,
                    shots_against: row.home_shots,
                    sot_for: row.away_shots_on_target,
                    sot_against: row.home_shots_on_target,
                    corners_for: row.away_corners,
                    corners_against: row.home_corners,
                    fouls_for: row.away_fouls,
                    yellow_for: row.away_yellow,
                    red_for: row.away_red,
                    yellow_against: row.home_yellow,
                    red_against: row.home_red,
                    xg_for: row.away_xg,
                    xg_against: row.home_xg,
                }
            };
            if let Some((a, b)) = f(&side)
                && a > b
            {
                sample += 1;
                if let (Some(gf), Some(ga)) = (side.goals_for, side.goals_against) {
                    if gf > ga {
                        wins += 1;
                        points += 3.0;
                    } else if gf == ga {
                        points += 1.0;
                    }
                }
            }
        }
        if sample < 2 {
            continue;
        }
        let win_pct = wins as f64 / sample as f64;
        let ppm = points / sample as f64;
        let mut note = format!("{} meccs, ahol ez teljesült", sample);
        if let Some(overall) = overall_win_pct {
            let delta = (win_pct - overall) * 100.0;
            note += &format!(
                " · győzelem {} (összesen {}, {})",
                pct(win_pct),
                pct(overall),
                signed_pp(delta)
            );
        }
        correlations.push(MetricCorrelation {
            key: key.into(),
            label: label.into(),
            detail: note,
            sample,
            win_pct: Some(win_pct),
            points_per_match: Some(ppm),
            overall_win_pct,
            note: if wins == 0 {
                "nem hozott győzelmet".into()
            } else {
                String::new()
            },
        });
    }

    Ok(Some(TeamMetricsResponse {
        team_id, team_name, competition_id, competition_name, season_id, season_label,
        matches_played, stats_matches, xg_matches, metrics, strengths, weaknesses, correlations,
        note: "A kapus/védelmi bontás a kaput talált lövésekből és kapott gólokból becsült; a birtoklás a kanonikus adatokban nem szerepel.".into(),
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
