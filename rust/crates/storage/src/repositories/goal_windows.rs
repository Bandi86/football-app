//! Gólablakok (goal windows): a következő órákban kezdődő meccseknél melyik
//! 15 perces játékidő-ablakban a legvalószínűbb a gól, a két csapat korábbi
//! lezárt meccseinek gólidőzítéséből becsülve.
//!
//! Read-only; forrás a kanonikus `core.match` + `fact.match_incidents`
//! (`Goal`, perces adat). Meccsenként egy preferált esemény-forrást használ,
//! hogy ugyanaz a gól ne számolódjon kétszer. A becslés nem ellenőrzött
//! előrejelzés, és hiányzó mintánál a meccs kimarad.

use std::cmp::Ordering;
use std::collections::HashMap;

use anyhow::{Context, Result};
use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use sqlx::{FromRow, PgPool};
use utoipa::ToSchema;
use uuid::Uuid;

pub const DEFAULT_HOURS: i32 = 24;
pub const MIN_HOURS: i32 = 1;
pub const MAX_HOURS: i32 = 48;
pub const DEFAULT_LIMIT: i64 = 14;
pub const MIN_LIMIT: i64 = 1;
pub const MAX_LIMIT: i64 = 50;
pub const SAMPLE_MATCHES: i32 = 20;
pub const MIN_MATCHES: i32 = 5;

/// A hat 15 perces ablak (a 76+ a hosszabbítás nélküli 90+ percet is fedi).
pub const WINDOW_LABELS: [&str; 6] = ["0–15'", "16–30'", "31–45'", "46–60'", "61–75'", "76–90+'"];

#[derive(Debug, Clone)]
pub struct GoalWindowsQuery {
    pub at: DateTime<Utc>,
    pub hours: i32,
    pub limit: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct GoalWindowsResponse {
    /// A viszonyítási pillanat (UTC); a történet ez alatt, a meccsek ez után.
    pub as_of: DateTime<Utc>,
    pub hours: i32,
    pub sample_matches: i32,
    pub min_matches: i32,
    /// Hány következő meccsnek volt mindkét csapatánál elég mintája.
    pub eligible_matches: i32,
    /// Hány következő meccs maradt ki elégtelen minta miatt.
    pub skipped_matches: i32,
    pub windows: Vec<GoalWindowRow>,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct GoalWindowRow {
    pub match_id: Uuid,
    pub kickoff_at: DateTime<Utc>,
    pub competition_id: Uuid,
    pub competition_name: String,
    pub home_team_id: Uuid,
    pub home: String,
    pub away_team_id: Uuid,
    pub away: String,
    pub home_sample: i32,
    pub away_sample: i32,
    pub window_index: i32,
    pub window_label: String,
    /// A csúcsablak várható gólja a meccs saját ablak-átlagához (%) mérve.
    pub lift_pct: f64,
    /// A 6 ablak várható góljának összege (a két csapat gólrátáinak összege).
    pub expected_goals: f64,
    pub baseline_expected_goals: f64,
    pub peak_expected_goals: f64,
    /// A hat ablak becsült várható gólja (körüli sorrend: 0–15' … 76–90+').
    pub window_expected_goals: Vec<f64>,
}

#[derive(Debug, Clone, Default)]
struct TeamTiming {
    matches: i32,
    goals: [i32; 6],
}

#[derive(Debug, Clone)]
struct MatchContext {
    match_id: Uuid,
    kickoff_at: DateTime<Utc>,
    competition_id: Uuid,
    competition_name: String,
    home_team_id: Uuid,
    home: String,
    away_team_id: Uuid,
    away: String,
}

#[derive(Debug, FromRow)]
struct UpcomingRow {
    match_id: Uuid,
    kickoff_at: DateTime<Utc>,
    competition_id: Uuid,
    competition_name: String,
    home_team_id: Uuid,
    home: String,
    away_team_id: Uuid,
    away: String,
}

#[derive(Debug, FromRow)]
struct TimingRow {
    team_id: Uuid,
    matches: i32,
    w0: i32,
    w1: i32,
    w2: i32,
    w3: i32,
    w4: i32,
    w5: i32,
}

#[cfg(test)]
fn window_index(minute: i32) -> Option<usize> {
    if minute < 0 {
        return None;
    }
    if minute <= 15 {
        Some(0)
    } else if minute <= 30 {
        Some(1)
    } else if minute <= 45 {
        Some(2)
    } else if minute <= 60 {
        Some(3)
    } else if minute <= 75 {
        Some(4)
    } else {
        Some(5)
    }
}

fn round3(value: f64) -> f64 {
    (value * 1000.0).round() / 1000.0
}

/// A csapatok gól-rátáiból egy meccs csúcsablakának kiszámítása. Akkor ad
/// sort, ha mindkét csapat mintája eléri a minimumot és van legalább egy
/// becsült gól a hat ablakban.
fn evaluate_match(
    ctx: &MatchContext,
    home: &TeamTiming,
    away: &TeamTiming,
    min_matches: i32,
) -> Option<GoalWindowRow> {
    if home.matches < min_matches || away.matches < min_matches {
        return None;
    }
    let mut expected = [0.0_f64; 6];
    for (i, slot) in expected.iter_mut().enumerate() {
        let home_rate = home.goals[i] as f64 / home.matches as f64;
        let away_rate = away.goals[i] as f64 / away.matches as f64;
        *slot = home_rate + away_rate;
    }
    let total: f64 = expected.iter().sum();
    if total <= 0.0 {
        return None;
    }
    let baseline = total / 6.0;
    // Első maximum: holtversenynél a korábbi ablak marad.
    let mut peak = 0usize;
    for (i, value) in expected.iter().enumerate() {
        if *value > expected[peak] {
            peak = i;
        }
    }
    let peak_value = expected[peak];
    let lift = if baseline > 0.0 {
        (peak_value - baseline) / baseline * 100.0
    } else {
        0.0
    };
    Some(GoalWindowRow {
        match_id: ctx.match_id,
        kickoff_at: ctx.kickoff_at,
        competition_id: ctx.competition_id,
        competition_name: ctx.competition_name.clone(),
        home_team_id: ctx.home_team_id,
        home: ctx.home.clone(),
        away_team_id: ctx.away_team_id,
        away: ctx.away.clone(),
        home_sample: home.matches,
        away_sample: away.matches,
        window_index: peak as i32,
        window_label: WINDOW_LABELS[peak].to_string(),
        lift_pct: round3(lift),
        expected_goals: round3(total),
        baseline_expected_goals: round3(baseline),
        peak_expected_goals: round3(peak_value),
        window_expected_goals: expected.iter().map(|v| round3(*v)).collect(),
    })
}

fn compare_rows(a: &GoalWindowRow, b: &GoalWindowRow) -> Ordering {
    b.lift_pct
        .partial_cmp(&a.lift_pct)
        .unwrap_or(Ordering::Equal)
        .then_with(|| {
            b.peak_expected_goals
                .partial_cmp(&a.peak_expected_goals)
                .unwrap_or(Ordering::Equal)
        })
        .then_with(|| a.kickoff_at.cmp(&b.kickoff_at))
        .then_with(|| a.match_id.cmp(&b.match_id))
}

const UPCOMING_SQL: &str = "
    SELECT m.id AS match_id,
           m.kickoff_at,
           m.competition_id,
           c.name AS competition_name,
           m.home_team_id,
           ht.name AS home,
           m.away_team_id,
           at.name AS away
    FROM core.match m
    JOIN core.competition c ON c.id = m.competition_id
    JOIN core.team ht ON ht.id = m.home_team_id
    JOIN core.team at ON at.id = m.away_team_id
    WHERE m.status IN ('scheduled', 'confirmed')
      AND m.kickoff_at >= $1
      AND m.kickoff_at < $1 + make_interval(hours => $2::int)
    ORDER BY m.kickoff_at, m.id
";

// A gólokat a meccsenként preferált forrásból számoljuk (research előbb,
// különben a legfrissebb rögzítés), hogy a kettős forrású meccsek ne
// duplázzák a gólokat. A félidő-adat nélküli / hiányos eredményű és a
// hosszabbításos meccsek kimaradnak.
const TIMING_SQL: &str = "
    WITH teams AS (
        SELECT m.home_team_id AS team_id
        FROM core.match m
        WHERE m.status IN ('scheduled', 'confirmed')
          AND m.kickoff_at >= $1
          AND m.kickoff_at < $1 + make_interval(hours => $2::int)
        UNION
        SELECT m.away_team_id
        FROM core.match m
        WHERE m.status IN ('scheduled', 'confirmed')
          AND m.kickoff_at >= $1
          AND m.kickoff_at < $1 + make_interval(hours => $2::int)
    ),
    recent AS (
        SELECT t.team_id, m.id AS match_id, m.kickoff_at, true AS is_home,
               pick.source_id
        FROM teams t
        CROSS JOIN LATERAL (
            SELECT m.id, m.kickoff_at
            FROM core.match m
            JOIN core.match_result r ON r.match_id = m.id
            WHERE m.home_team_id = t.team_id
              AND m.status = 'finished'
              AND m.kickoff_at < $1
              AND r.validity = 'valid'
              AND r.home_ft IS NOT NULL AND r.away_ft IS NOT NULL
              AND r.home_et IS NULL AND r.away_et IS NULL
              AND EXISTS (SELECT 1 FROM fact.match_incidents i WHERE i.match_id = m.id)
            ORDER BY m.kickoff_at DESC, m.id DESC
            LIMIT $3
        ) m
        CROSS JOIN LATERAL (
            SELECT i.source_id
            FROM fact.match_incidents i
            JOIN ops.source s ON s.id = i.source_id
            WHERE i.match_id = m.id
            ORDER BY (s.code = 'research') DESC, i.captured_at DESC, i.source_id
            LIMIT 1
        ) pick
        UNION ALL
        SELECT t.team_id, m.id, m.kickoff_at, false, pick.source_id
        FROM teams t
        CROSS JOIN LATERAL (
            SELECT m.id, m.kickoff_at
            FROM core.match m
            JOIN core.match_result r ON r.match_id = m.id
            WHERE m.away_team_id = t.team_id
              AND m.status = 'finished'
              AND m.kickoff_at < $1
              AND r.validity = 'valid'
              AND r.home_ft IS NOT NULL AND r.away_ft IS NOT NULL
              AND r.home_et IS NULL AND r.away_et IS NULL
              AND EXISTS (SELECT 1 FROM fact.match_incidents i WHERE i.match_id = m.id)
            ORDER BY m.kickoff_at DESC, m.id DESC
            LIMIT $3
        ) m
        CROSS JOIN LATERAL (
            SELECT i.source_id
            FROM fact.match_incidents i
            JOIN ops.source s ON s.id = i.source_id
            WHERE i.match_id = m.id
            ORDER BY (s.code = 'research') DESC, i.captured_at DESC, i.source_id
            LIMIT 1
        ) pick
    )
    SELECT r.team_id,
           count(*)::int AS matches,
           count(*) FILTER (
               WHERE i.incident_type = 'Goal' AND i.minute BETWEEN 0 AND 15
           )::int AS w0,
           count(*) FILTER (
               WHERE i.incident_type = 'Goal' AND i.minute BETWEEN 16 AND 30
           )::int AS w1,
           count(*) FILTER (
               WHERE i.incident_type = 'Goal' AND i.minute BETWEEN 31 AND 45
           )::int AS w2,
           count(*) FILTER (
               WHERE i.incident_type = 'Goal' AND i.minute BETWEEN 46 AND 60
           )::int AS w3,
           count(*) FILTER (
               WHERE i.incident_type = 'Goal' AND i.minute BETWEEN 61 AND 75
           )::int AS w4,
           count(*) FILTER (
               WHERE i.incident_type = 'Goal' AND i.minute > 75
           )::int AS w5
    FROM recent r
    LEFT JOIN fact.match_incidents i
      ON i.match_id = r.match_id
     AND i.source_id = r.source_id
     AND i.incident_type = 'Goal'
     AND i.minute IS NOT NULL
     AND (
         (r.is_home AND i.side = 'home')
         OR (NOT r.is_home AND i.side = 'away')
     )
    GROUP BY r.team_id
";

/// Gólablakok számítása a `at` pillanattól induló `hours` órás ablakra.
pub async fn fetch_goal_windows(
    pool: &PgPool,
    query: &GoalWindowsQuery,
) -> Result<GoalWindowsResponse> {
    let hours = query.hours.clamp(MIN_HOURS, MAX_HOURS);
    let limit = query.limit.clamp(MIN_LIMIT, MAX_LIMIT);

    let upcoming = sqlx::query_as::<_, UpcomingRow>(UPCOMING_SQL)
        .bind(query.at)
        .bind(hours)
        .fetch_all(pool)
        .await
        .context("gólablakok következő meccseinek lekérdezése")?;

    if upcoming.is_empty() {
        return Ok(GoalWindowsResponse {
            as_of: query.at,
            hours,
            sample_matches: SAMPLE_MATCHES,
            min_matches: MIN_MATCHES,
            eligible_matches: 0,
            skipped_matches: 0,
            windows: Vec::new(),
        });
    }

    let timings = sqlx::query_as::<_, TimingRow>(TIMING_SQL)
        .bind(query.at)
        .bind(hours)
        .bind(SAMPLE_MATCHES)
        .fetch_all(pool)
        .await
        .context("gólablakok csapat-gólidőzítés lekérdezése")?;

    let mut by_team: HashMap<Uuid, TeamTiming> = HashMap::with_capacity(timings.len());
    for row in timings {
        by_team.insert(
            row.team_id,
            TeamTiming {
                matches: row.matches,
                goals: [row.w0, row.w1, row.w2, row.w3, row.w4, row.w5],
            },
        );
    }

    let empty = TeamTiming::default();
    let mut eligible = 0_i32;
    let mut rows = Vec::new();
    for next in &upcoming {
        let ctx = MatchContext {
            match_id: next.match_id,
            kickoff_at: next.kickoff_at,
            competition_id: next.competition_id,
            competition_name: next.competition_name.clone(),
            home_team_id: next.home_team_id,
            home: next.home.clone(),
            away_team_id: next.away_team_id,
            away: next.away.clone(),
        };
        let home = by_team.get(&next.home_team_id).unwrap_or(&empty);
        let away = by_team.get(&next.away_team_id).unwrap_or(&empty);
        if home.matches >= MIN_MATCHES && away.matches >= MIN_MATCHES {
            eligible += 1;
        }
        if let Some(row) = evaluate_match(&ctx, home, away, MIN_MATCHES) {
            rows.push(row);
        }
    }
    rows.sort_by(compare_rows);
    rows.truncate(limit as usize);

    Ok(GoalWindowsResponse {
        as_of: query.at,
        hours,
        sample_matches: SAMPLE_MATCHES,
        min_matches: MIN_MATCHES,
        eligible_matches: eligible,
        skipped_matches: upcoming.len() as i32 - eligible,
        windows: rows,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ctx() -> MatchContext {
        MatchContext {
            match_id: Uuid::nil(),
            kickoff_at: DateTime::<Utc>::default(),
            competition_id: Uuid::nil(),
            competition_name: "Liga".into(),
            home_team_id: Uuid::nil(),
            home: "Hazai".into(),
            away_team_id: Uuid::nil(),
            away: "Vendég".into(),
        }
    }

    #[test]
    fn window_index_maps_boundaries_and_ignores_negative() {
        assert_eq!(window_index(-1), None);
        assert_eq!(window_index(0), Some(0));
        assert_eq!(window_index(15), Some(0));
        assert_eq!(window_index(16), Some(1));
        assert_eq!(window_index(45), Some(2));
        assert_eq!(window_index(46), Some(3));
        assert_eq!(window_index(75), Some(4));
        assert_eq!(window_index(76), Some(5));
        assert_eq!(window_index(90), Some(5));
        assert_eq!(window_index(120), Some(5));
    }

    #[test]
    fn computes_peak_window_and_lift_from_both_teams() {
        // Hazai: 5 meccs, 10 gól a 31–45 sávban (2.0/meccs), más sávokban 0.
        // Vendég: 5 meccs, 5 gól a 31–45-ben (1.0/meccs), másutt 0.
        // Össz 3.0 a csúcsban, össz 3.0 a hat ablakban → baseline 0.5,
        // lift = (3.0 - 0.5) / 0.5 * 100 = 500%.
        let home = TeamTiming {
            matches: 5,
            goals: [0, 0, 10, 0, 0, 0],
        };
        let away = TeamTiming {
            matches: 5,
            goals: [0, 0, 5, 0, 0, 0],
        };
        let row = evaluate_match(&ctx(), &home, &away, MIN_MATCHES).expect("van sor");
        assert_eq!(row.window_index, 2);
        assert_eq!(row.window_label, "31–45'");
        assert!((row.peak_expected_goals - 3.0).abs() < 1e-9);
        assert!((row.expected_goals - 3.0).abs() < 1e-9);
        assert!((row.baseline_expected_goals - 0.5).abs() < 1e-9);
        assert!((row.lift_pct - 500.0).abs() < 1e-9);
        assert_eq!(row.window_expected_goals.len(), 6);
        assert!((row.window_expected_goals[2] - 3.0).abs() < 1e-9);
        assert!((row.window_expected_goals[0]).abs() < 1e-9);
        assert_eq!(row.home_sample, 5);
        assert_eq!(row.away_sample, 5);
    }

    #[test]
    fn peak_tie_keeps_earlier_window() {
        let home = TeamTiming {
            matches: 5,
            goals: [5, 0, 5, 0, 0, 0],
        };
        let away = TeamTiming {
            matches: 5,
            goals: [0; 6],
        };
        let row = evaluate_match(&ctx(), &home, &away, MIN_MATCHES).expect("van sor");
        assert_eq!(row.window_index, 0, "holtversenynél a korábbi ablak nyer");
    }

    #[test]
    fn insufficient_sample_or_zero_goals_yields_no_row() {
        let home = TeamTiming {
            matches: 4,
            goals: [8, 0, 0, 0, 0, 0],
        };
        let away = TeamTiming {
            matches: 20,
            goals: [0; 6],
        };
        assert!(evaluate_match(&ctx(), &home, &away, MIN_MATCHES).is_none());

        let home = TeamTiming {
            matches: 20,
            goals: [0; 6],
        };
        let away = TeamTiming {
            matches: 20,
            goals: [0; 6],
        };
        assert!(evaluate_match(&ctx(), &home, &away, MIN_MATCHES).is_none());
    }

    #[test]
    fn ranking_orders_by_lift_then_kickoff() {
        let make = |lift: f64, kickoff_secs: i64| GoalWindowRow {
            match_id: Uuid::nil(),
            kickoff_at: DateTime::from_timestamp(kickoff_secs, 0).unwrap(),
            competition_id: Uuid::nil(),
            competition_name: "Liga".into(),
            home_team_id: Uuid::nil(),
            home: "H".into(),
            away_team_id: Uuid::nil(),
            away: "V".into(),
            home_sample: 10,
            away_sample: 10,
            window_index: 2,
            window_label: "31–45'".into(),
            lift_pct: lift,
            expected_goals: 1.0,
            baseline_expected_goals: 0.2,
            peak_expected_goals: lift / 100.0,
            window_expected_goals: vec![0.0; 6],
        };
        let mut rows = [make(10.0, 200), make(30.0, 300), make(10.0, 100)];
        rows.sort_by(compare_rows);
        assert_eq!(rows[0].lift_pct, 30.0);
        assert_eq!(rows[1].kickoff_at.timestamp(), 100);
        assert_eq!(rows[2].kickoff_at.timestamp(), 200);
    }
}
