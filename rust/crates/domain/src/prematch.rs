//! Tiszta pre-match összesítés a már lejátszott meccsekből.
//! Nincs adatbázis, hálózat vagy kanonikus írás — a storage réteg adja a
//! sorokat, itt csak számolunk. Minden átlaghoz tartozik a `with_stats`
//! coverage: a hiány nem nulla, hanem `None`.

/// Egy form-meccs és a hozzá tartozó (opcionális) statisztika.
#[derive(Debug, Clone, PartialEq)]
pub struct FormMatch {
    pub is_home: bool,
    pub team_goals: i16,
    pub opponent_goals: i16,
    pub stats: Option<TeamStatsSnapshot>,
}

/// A csapat szempontjából értelmezett statisztika (`for` = által szerzett,
/// `against` = ellene szerzett). A forrás `home_*`/`away_*` oszlopait a
/// storage oldalán át kell tükrögni ide.
#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct TeamStatsSnapshot {
    pub shots_for: i32,
    pub shots_against: i32,
    pub shots_on_target_for: i32,
    pub shots_on_target_against: i32,
    pub corners_for: i32,
    pub corners_against: i32,
    pub yellow_for: i32,
    pub yellow_against: i32,
    pub red_for: i32,
    pub red_against: i32,
    pub fouls_for: i32,
    pub fouls_against: i32,
    pub xg_for: f64,
    pub xg_against: f64,
}

#[derive(Debug, Clone, PartialEq, Default)]
pub struct PrematchSummary {
    /// Figyelembe vett form-meccs (eredmény mindegyikhez van).
    pub matches: usize,
    /// Ebből hányhoz volt rögzített statisztika.
    pub with_stats: usize,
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

fn average(total: f64, n: usize) -> Option<f64> {
    (n > 0).then_some(total / n as f64)
}

/// A form-meccsekből számolt pre-match mutatók. A százalékok 0–100
/// tartományban vannak; a hiány mindenhol `None`.
pub fn summarize_prematch(matches: &[FormMatch]) -> PrematchSummary {
    let n = matches.len();
    if n == 0 {
        return PrematchSummary::default();
    }
    let gf: i32 = matches.iter().map(|m| m.team_goals as i32).sum();
    let ga: i32 = matches.iter().map(|m| m.opponent_goals as i32).sum();
    let btts = matches
        .iter()
        .filter(|m| m.team_goals > 0 && m.opponent_goals > 0)
        .count();
    let over25 = matches
        .iter()
        .filter(|m| (m.team_goals + m.opponent_goals) > 2)
        .count();
    let clean = matches.iter().filter(|m| m.opponent_goals == 0).count();

    let with_stats: Vec<&TeamStatsSnapshot> =
        matches.iter().filter_map(|m| m.stats.as_ref()).collect();
    let k = with_stats.len();
    let sum =
        |pick: fn(&TeamStatsSnapshot) -> f64| -> f64 { with_stats.iter().map(|s| pick(s)).sum() };

    PrematchSummary {
        matches: n,
        with_stats: k,
        goals_for: Some(gf),
        goals_against: Some(ga),
        goals_for_avg: average(gf as f64, n),
        goals_against_avg: average(ga as f64, n),
        xg_for: (k > 0).then(|| sum(|s| s.xg_for)),
        xg_against: (k > 0).then(|| sum(|s| s.xg_against)),
        xg_for_avg: average(sum(|s| s.xg_for), k),
        xg_against_avg: average(sum(|s| s.xg_against), k),
        shots_for_avg: average(sum(|s| s.shots_for as f64), k),
        shots_against_avg: average(sum(|s| s.shots_against as f64), k),
        shots_on_target_for_avg: average(sum(|s| s.shots_on_target_for as f64), k),
        corners_for_avg: average(sum(|s| s.corners_for as f64), k),
        corners_against_avg: average(sum(|s| s.corners_against as f64), k),
        yellow_for_avg: average(sum(|s| s.yellow_for as f64), k),
        yellow_against_avg: average(sum(|s| s.yellow_against as f64), k),
        red_for_avg: average(sum(|s| s.red_for as f64), k),
        fouls_for_avg: average(sum(|s| s.fouls_for as f64), k),
        btts_pct: Some(btts as f64 * 100.0 / n as f64),
        over25_pct: Some(over25 as f64 * 100.0 / n as f64),
        clean_sheet_pct: Some(clean as f64 * 100.0 / n as f64),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn form(gf: i16, ga: i16, stats: Option<TeamStatsSnapshot>) -> FormMatch {
        FormMatch {
            is_home: true,
            team_goals: gf,
            opponent_goals: ga,
            stats,
        }
    }

    #[test]
    fn goals_and_rates_come_from_all_form_matches() {
        let rows = vec![form(2, 1, None), form(0, 0, None), form(3, 2, None)];
        let s = summarize_prematch(&rows);
        assert_eq!(s.matches, 3);
        assert_eq!(s.with_stats, 0);
        assert_eq!(s.goals_for, Some(5));
        assert_eq!(s.goals_against, Some(3));
        assert_eq!(s.goals_for_avg, Some(5.0 / 3.0));
        assert_eq!(s.btts_pct, Some(100.0 / 3.0 * 2.0)); // 2/3 meccs BTTS
        assert_eq!(s.over25_pct, Some(100.0 / 3.0 * 2.0));
        assert_eq!(s.clean_sheet_pct, Some(100.0 / 3.0));
        assert!(s.xg_for.is_none() && s.corners_for_avg.is_none());
    }

    #[test]
    fn stat_averages_use_only_matches_with_stats() {
        let a = TeamStatsSnapshot {
            shots_for: 10,
            corners_for: 5,
            yellow_for: 2,
            xg_for: 1.5,
            ..Default::default()
        };
        let b = TeamStatsSnapshot {
            shots_for: 20,
            corners_for: 7,
            yellow_for: 4,
            xg_for: 2.5,
            ..Default::default()
        };
        let s = summarize_prematch(&[form(1, 0, Some(a)), form(2, 0, Some(b)), form(0, 1, None)]);
        assert_eq!(s.with_stats, 2);
        assert_eq!(s.xg_for_avg, Some(2.0));
        assert_eq!(s.shots_for_avg, Some(15.0));
        assert_eq!(s.corners_for_avg, Some(6.0));
        assert_eq!(s.yellow_for_avg, Some(3.0));
        // A gólátlag mindhárom meccset használja, nem csak a stattosakat.
        assert_eq!(s.goals_for_avg, Some(1.0));
    }

    #[test]
    fn empty_form_is_all_none() {
        let s = summarize_prematch(&[]);
        assert_eq!(s.matches, 0);
        assert!(s.goals_for_avg.is_none());
        assert!(s.btts_pct.is_none());
    }
}
