//! Tiszta pre-match összesítés a már lejátszott meccsekből.
//! Nincs adatbázis, hálózat vagy kanonikus írás — a storage réteg adja a
//! sorokat, itt csak számolunk. Minden átlaghoz tartozik a saját coverage:
//! a hiány nem nulla, hanem `None` (AGENTS.md §6).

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
///
/// Minden mező `Option`: a forrás gyakran csak részleges statisztikát ad
/// (pl. lövést igen, xG-t nem). A hiányzó mezőt nem szabad 0-ként számolni,
/// mert az hamis átlagot és hamis „0,00 xG” kijelzést eredményezne.
#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct TeamStatsSnapshot {
    pub shots_for: Option<i32>,
    pub shots_against: Option<i32>,
    pub shots_on_target_for: Option<i32>,
    pub shots_on_target_against: Option<i32>,
    pub corners_for: Option<i32>,
    pub corners_against: Option<i32>,
    pub yellow_for: Option<i32>,
    pub yellow_against: Option<i32>,
    pub red_for: Option<i32>,
    pub red_against: Option<i32>,
    pub fouls_for: Option<i32>,
    pub fouls_against: Option<i32>,
    pub xg_for: Option<f64>,
    pub xg_against: Option<f64>,
}

#[derive(Debug, Clone, PartialEq, Default)]
pub struct PrematchSummary {
    /// Figyelembe vett form-meccs (eredmény mindegyikhez van).
    pub matches: usize,
    /// Ebből hányhoz volt rögzített statisztika-sor (bármely mező).
    pub with_stats: usize,
    /// Hány meccshez volt mindkét oldalon xG (a mutató coverage-e).
    pub xg_matches: usize,
    /// Hány meccshez volt lövés és kapura lövés mindkét oldalon.
    pub shots_matches: usize,
    /// Hány meccshez volt szöglet mindkét oldalon.
    pub corners_matches: usize,
    /// Hány meccshez volt sárga lap mindkét oldalon.
    pub cards_matches: usize,
    /// Hány meccshez volt szabálytalanság mindkét oldalon.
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

fn average(total: f64, n: usize) -> Option<f64> {
    (n > 0).then_some(total / n as f64)
}

fn average_slice(values: &[f64]) -> Option<f64> {
    average(values.iter().sum::<f64>(), values.len())
}

/// A form-meccsekből számolt pre-match mutatók. A százalékok 0–100
/// tartományban vannak; a hiány mindenhol `None`. Az átlagok csak azokat a
/// meccseket használják, ahol az adott mező tényleg megvolt.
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

    let int_values = |pick: fn(&TeamStatsSnapshot) -> Option<i32>| -> Vec<f64> {
        with_stats
            .iter()
            .filter_map(|s| pick(s).map(f64::from))
            .collect()
    };
    let float_values = |pick: fn(&TeamStatsSnapshot) -> Option<f64>| -> Vec<f64> {
        with_stats.iter().filter_map(|s| pick(s)).collect()
    };
    let pair_count = |pred: fn(&TeamStatsSnapshot) -> bool| -> usize {
        with_stats.iter().filter(|s| pred(s)).count()
    };

    let xg_for_values = float_values(|s| s.xg_for);
    let xg_against_values = float_values(|s| s.xg_against);
    let shots_for_values = int_values(|s| s.shots_for);
    let shots_against_values = int_values(|s| s.shots_against);
    let shots_on_target_values = int_values(|s| s.shots_on_target_for);
    let corners_for_values = int_values(|s| s.corners_for);
    let corners_against_values = int_values(|s| s.corners_against);
    let yellow_for_values = int_values(|s| s.yellow_for);
    let yellow_against_values = int_values(|s| s.yellow_against);
    let red_for_values = int_values(|s| s.red_for);
    let fouls_for_values = int_values(|s| s.fouls_for);

    PrematchSummary {
        matches: n,
        with_stats: k,
        xg_matches: pair_count(|s| s.xg_for.is_some() && s.xg_against.is_some()),
        shots_matches: pair_count(|s| {
            s.shots_for.is_some() && s.shots_against.is_some() && s.shots_on_target_for.is_some()
        }),
        corners_matches: pair_count(|s| s.corners_for.is_some() && s.corners_against.is_some()),
        cards_matches: pair_count(|s| s.yellow_for.is_some() && s.yellow_against.is_some()),
        fouls_matches: pair_count(|s| s.fouls_for.is_some() && s.fouls_against.is_some()),
        goals_for: Some(gf),
        goals_against: Some(ga),
        goals_for_avg: average(gf as f64, n),
        goals_against_avg: average(ga as f64, n),
        xg_for: (!xg_for_values.is_empty()).then(|| xg_for_values.iter().sum()),
        xg_against: (!xg_against_values.is_empty()).then(|| xg_against_values.iter().sum()),
        xg_for_avg: average_slice(&xg_for_values),
        xg_against_avg: average_slice(&xg_against_values),
        shots_for_avg: average_slice(&shots_for_values),
        shots_against_avg: average_slice(&shots_against_values),
        shots_on_target_for_avg: average_slice(&shots_on_target_values),
        corners_for_avg: average_slice(&corners_for_values),
        corners_against_avg: average_slice(&corners_against_values),
        yellow_for_avg: average_slice(&yellow_for_values),
        yellow_against_avg: average_slice(&yellow_against_values),
        red_for_avg: average_slice(&red_for_values),
        fouls_for_avg: average_slice(&fouls_for_values),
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
        assert_eq!(s.xg_matches, 0);
    }

    #[test]
    fn stat_averages_use_only_matches_with_stats() {
        let a = TeamStatsSnapshot {
            shots_for: Some(10),
            corners_for: Some(5),
            yellow_for: Some(2),
            xg_for: Some(1.5),
            ..Default::default()
        };
        let b = TeamStatsSnapshot {
            shots_for: Some(20),
            corners_for: Some(7),
            yellow_for: Some(4),
            xg_for: Some(2.5),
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
    fn missing_stat_is_none_not_zero() {
        // Van statisztika-sor, de xG nélkül: az xG nem 0, hanem hiányzik.
        let stats = TeamStatsSnapshot {
            shots_for: Some(12),
            shots_against: Some(8),
            shots_on_target_for: Some(4),
            shots_on_target_against: Some(3),
            ..Default::default()
        };
        let s = summarize_prematch(&[form(2, 1, Some(stats))]);
        assert_eq!(s.with_stats, 1);
        assert_eq!(s.xg_matches, 0);
        assert!(s.xg_for.is_none());
        assert!(s.xg_for_avg.is_none());
        assert!(s.xg_against_avg.is_none());
        assert_eq!(s.shots_matches, 1);
        assert_eq!(s.shots_for_avg, Some(12.0));
        // A hiányzó kapott lövés nem hígítja 6-ra az átlagot.
        assert_eq!(s.shots_against_avg, Some(8.0));
        assert!(s.corners_for_avg.is_none());
    }

    #[test]
    fn per_metric_coverage_ignores_partial_rows() {
        let complete = TeamStatsSnapshot {
            xg_for: Some(1.2),
            xg_against: Some(0.8),
            corners_for: Some(6),
            corners_against: Some(4),
            ..Default::default()
        };
        let only_corners = TeamStatsSnapshot {
            corners_for: Some(3),
            corners_against: Some(9),
            ..Default::default()
        };
        let s = summarize_prematch(&[form(1, 0, Some(complete)), form(0, 1, Some(only_corners))]);
        assert_eq!(s.with_stats, 2);
        assert_eq!(s.xg_matches, 1);
        assert_eq!(s.corners_matches, 2);
        assert_eq!(s.xg_for_avg, Some(1.2));
        assert_eq!(s.corners_for_avg, Some(4.5));
    }

    #[test]
    fn empty_form_is_all_none() {
        let s = summarize_prematch(&[]);
        assert_eq!(s.matches, 0);
        assert!(s.goals_for_avg.is_none());
        assert!(s.btts_pct.is_none());
        assert_eq!(s.xg_matches, 0);
    }
}
