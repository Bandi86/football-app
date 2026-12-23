//! Trend-tábla (streak board): a következő napokban játszó csapatok aktuális
//! sorozatai a kanonikus lezárt meccsekből. Read-only, nincs írás és nincs
//! új adatforrás; a félidős táblák csak a félidő-adattal rendelkező meccseket
//! értékelik (`known` ≤ `sample`).

use std::cmp::Ordering;
use std::collections::HashMap;

use anyhow::{Context, Result};
use chrono::{DateTime, NaiveDate, Utc};
use serde::{Deserialize, Serialize};
use sqlx::{FromRow, PgPool};
use utoipa::ToSchema;
use uuid::Uuid;

pub const MIN_WINDOW: i32 = 5;
pub const MAX_WINDOW: i32 = 30;
pub const DEFAULT_WINDOW: i32 = 20;
pub const MIN_DAYS: i32 = 1;
pub const MAX_DAYS: i32 = 14;
pub const DEFAULT_DAYS: i32 = 7;
pub const MIN_LIMIT: i64 = 1;
pub const MAX_LIMIT: i64 = 100;
pub const DEFAULT_LIMIT: i64 = 30;

#[derive(Debug, Clone)]
pub struct TrendsQuery {
    pub date: NaiveDate,
    pub window: i32,
    pub days: i32,
    pub limit: i64,
    pub competition_id: Option<Uuid>,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct TrendsResponse {
    pub as_of: NaiveDate,
    pub window: i32,
    pub days: i32,
    pub boards: Vec<TrendBoard>,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct TrendBoard {
    pub key: String,
    pub title: String,
    pub description: String,
    pub rows: Vec<TrendRow>,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema)]
pub struct TrendRow {
    pub team_id: Uuid,
    pub team_name: String,
    pub competition_id: Uuid,
    pub competition_name: String,
    pub next_kickoff_at: DateTime<Utc>,
    pub next_opponent: String,
    pub next_is_home: bool,
    /// Az aktuális sorozat értéke: `W/D/L` (eredmény, HT/FT `W-D` alakban)
    /// vagy `Y` (feltétel-táblák).
    pub value: String,
    /// Magyar címke az aktuális sorozat értékéhez.
    pub label: String,
    pub length: i32,
    /// A `window` meccsből értékelhető meccsek száma (félidő-hiány csökkenti).
    pub known: i32,
    /// A `window` meccseinek száma (lezárt, érvényes FT eredménnyel).
    pub sample: i32,
    /// Hányszor fordult elő az aktuális érték az értékelt meccsek között.
    pub hits: i32,
    /// Legfrissebb elöl; csak az értékelt meccsek szimbólumai.
    pub sequence: Vec<String>,
}

#[derive(Debug, Clone, Copy)]
struct PerspectiveMatch {
    gf: i16,
    ga: i16,
    ht: Option<(i16, i16)>,
}

#[derive(Debug, Clone, Copy)]
enum BoardKind {
    Result,
    HtFt,
    Condition {
        label: &'static str,
        predicate: fn(&PerspectiveMatch) -> Option<bool>,
    },
}

struct BoardSpec {
    key: &'static str,
    title: &'static str,
    description: &'static str,
    kind: BoardKind,
}

fn cond(label: &'static str, predicate: fn(&PerspectiveMatch) -> Option<bool>) -> BoardKind {
    BoardKind::Condition { label, predicate }
}

fn over25(m: &PerspectiveMatch) -> Option<bool> {
    Some(m.gf + m.ga >= 3)
}
fn under25(m: &PerspectiveMatch) -> Option<bool> {
    Some(m.gf + m.ga <= 2)
}
fn btts(m: &PerspectiveMatch) -> Option<bool> {
    Some(m.gf > 0 && m.ga > 0)
}
fn clean_sheet(m: &PerspectiveMatch) -> Option<bool> {
    Some(m.ga == 0)
}
fn first_half_goal(m: &PerspectiveMatch) -> Option<bool> {
    m.ht.map(|(hgf, hga)| hgf + hga > 0)
}
fn ht_lead(m: &PerspectiveMatch) -> Option<bool> {
    m.ht.map(|(hgf, hga)| hgf > hga)
}

fn board_specs() -> Vec<BoardSpec> {
    vec![
        BoardSpec {
            key: "result",
            title: "Eredmény-sorozat",
            description: "Az aktuális győzelem/döntetlen/vereség sorozat a legutóbbi lezárt meccsekből.",
            kind: BoardKind::Result,
        },
        BoardSpec {
            key: "over25",
            title: "3+ gól (Over 2.5)",
            description: "Soron lévő meccsek, ahol legalább 3 gól esett.",
            kind: cond("3+ gól", over25),
        },
        BoardSpec {
            key: "under25",
            title: "Legfeljebb 2 gól (Under 2.5)",
            description: "Soron lévő meccsek, ahol legfeljebb 2 gól esett.",
            kind: cond("Legfeljebb 2 gól", under25),
        },
        BoardSpec {
            key: "btts",
            title: "Mindkét csapat betalál (BTTS)",
            description: "Soron lévő meccsek, ahol mindkét csapat szerzett gólt.",
            kind: cond("BTTS", btts),
        },
        BoardSpec {
            key: "clean_sheet",
            title: "Kapott gól nélkül",
            description: "Soron lévő meccsek, ahol a csapat nem kapott gólt.",
            kind: cond("Kapott gól nélkül", clean_sheet),
        },
        BoardSpec {
            key: "first_half_goal",
            title: "Gól az 1. félidőben",
            description: "Soron lévő meccsek, ahol az első félidőben esett gól (csak félidő-adattal).",
            kind: cond("Gól az 1. félidőben", first_half_goal),
        },
        BoardSpec {
            key: "ht_lead",
            title: "Vezetés a félidőben",
            description: "Soron lévő meccsek, ahol a csapat a félidőben vezetett (csak félidő-adattal).",
            kind: cond("Vezetés a félidőben", ht_lead),
        },
        BoardSpec {
            key: "ht_ft",
            title: "Félidő/végeredmény (HT/FT)",
            description: "Az aktuális félidő–végeredmény kombináció sorozat (csak félidő-adattal).",
            kind: BoardKind::HtFt,
        },
    ]
}

fn result_symbol(gf: i16, ga: i16) -> &'static str {
    match gf.cmp(&ga) {
        Ordering::Greater => "W",
        Ordering::Equal => "D",
        Ordering::Less => "L",
    }
}

fn result_label(value: &str) -> &'static str {
    match value {
        "W" => "Győzelem",
        "D" => "Döntetlen",
        "L" => "Vereség",
        _ => "Ismeretlen",
    }
}

fn ht_ft_label(value: &str) -> &'static str {
    match value {
        "W-W" => "Vezetett félidőben és nyert",
        "W-D" => "Vezetett félidőben, döntetlen",
        "W-L" => "Vezetett félidőben, vereség",
        "D-W" => "Döntetlen félidőben, győzelem",
        "D-D" => "Döntetlen félidőben és végig",
        "D-L" => "Döntetlen félidőben, vereség",
        "L-W" => "Hátrány félidőben, győzelem",
        "L-D" => "Hátrány félidőben, döntetlen",
        "L-L" => "Hátrány félidőben és vereség",
        _ => "Ismeretlen kombináció",
    }
}

impl BoardKind {
    fn symbol(&self, m: &PerspectiveMatch) -> Option<String> {
        match self {
            BoardKind::Result => Some(result_symbol(m.gf, m.ga).to_string()),
            BoardKind::HtFt => {
                let (hgf, hga) = m.ht?;
                Some(format!(
                    "{}-{}",
                    result_symbol(hgf, hga),
                    result_symbol(m.gf, m.ga)
                ))
            }
            BoardKind::Condition { predicate, .. } => {
                predicate(m).map(|hit| if hit { "Y" } else { "N" }.to_string())
            }
        }
    }

    fn label(&self, value: &str) -> String {
        match self {
            BoardKind::Result => result_label(value).to_string(),
            BoardKind::HtFt => ht_ft_label(value).to_string(),
            BoardKind::Condition { label, .. } => (*label).to_string(),
        }
    }

    fn is_condition(&self) -> bool {
        matches!(self, BoardKind::Condition { .. })
    }
}

struct BoardOutcome {
    value: String,
    label: String,
    length: i32,
    known: i32,
    hits: i32,
    sequence: Vec<String>,
}

/// Egy csapat sorozat-értékelése egy táblára. `matches` legfrissebb elöl.
/// Feltétel-táblánál csak aktív (első érték = `Y`) sorozat ad sort; a hiányzó
/// félidő kihagyódik a sorozatból (`known` < `sample`).
fn evaluate_board(kind: BoardKind, matches: &[PerspectiveMatch]) -> Option<BoardOutcome> {
    let sequence: Vec<String> = matches.iter().filter_map(|m| kind.symbol(m)).collect();
    let value = sequence.first()?.clone();
    if kind.is_condition() && value != "Y" {
        return None;
    }
    let length = sequence.iter().take_while(|s| **s == value).count() as i32;
    let hits = sequence.iter().filter(|s| **s == value).count() as i32;
    let label = kind.label(&value);
    Some(BoardOutcome {
        value,
        label,
        length,
        known: sequence.len() as i32,
        hits,
        sequence,
    })
}

#[derive(Debug, Clone, FromRow)]
struct NextMatchRow {
    team_id: Uuid,
    team_name: String,
    competition_id: Uuid,
    competition_name: String,
    next_kickoff_at: DateTime<Utc>,
    next_is_home: bool,
    next_opponent: String,
}

#[derive(Debug, Clone, FromRow)]
struct HistoryRow {
    team_id: Uuid,
    #[allow(dead_code)]
    kickoff_at: DateTime<Utc>,
    is_home: bool,
    home_ft: i16,
    away_ft: i16,
    home_ht: Option<i16>,
    away_ht: Option<i16>,
}

impl HistoryRow {
    fn perspective(&self) -> PerspectiveMatch {
        if self.is_home {
            PerspectiveMatch {
                gf: self.home_ft,
                ga: self.away_ft,
                ht: self.home_ht.zip(self.away_ht),
            }
        } else {
            PerspectiveMatch {
                gf: self.away_ft,
                ga: self.home_ft,
                ht: self.away_ht.zip(self.home_ht),
            }
        }
    }
}

const UPCOMING_SQL: &str = "
    WITH upcoming AS (
        SELECT m.id AS match_id, m.home_team_id AS team_id, m.away_team_id AS opponent_id,
               m.competition_id, m.kickoff_at, true AS is_home
        FROM core.match m
        WHERE m.status IN ('scheduled', 'confirmed')
          AND m.kickoff_at >= ($1::date::timestamp AT TIME ZONE 'Europe/Budapest')
          AND m.kickoff_at < (($1::date + $2::int)::timestamp AT TIME ZONE 'Europe/Budapest')
          AND ($3::uuid IS NULL OR m.competition_id = $3)
        UNION ALL
        SELECT m.id, m.away_team_id, m.home_team_id,
               m.competition_id, m.kickoff_at, false
        FROM core.match m
        WHERE m.status IN ('scheduled', 'confirmed')
          AND m.kickoff_at >= ($1::date::timestamp AT TIME ZONE 'Europe/Budapest')
          AND m.kickoff_at < (($1::date + $2::int)::timestamp AT TIME ZONE 'Europe/Budapest')
          AND ($3::uuid IS NULL OR m.competition_id = $3)
    )
    SELECT DISTINCT ON (u.team_id)
           u.team_id,
           t.name AS team_name,
           u.competition_id,
           c.name AS competition_name,
           u.kickoff_at AS next_kickoff_at,
           u.is_home AS next_is_home,
           opp.name AS next_opponent
    FROM upcoming u
    JOIN core.team t ON t.id = u.team_id
    JOIN core.team opp ON opp.id = u.opponent_id
    JOIN core.competition c ON c.id = u.competition_id
    ORDER BY u.team_id, u.kickoff_at, u.match_id
";

const HISTORY_SQL: &str = "
    WITH teams AS (
        SELECT m.home_team_id AS team_id
        FROM core.match m
        WHERE m.status IN ('scheduled', 'confirmed')
          AND m.kickoff_at >= ($1::date::timestamp AT TIME ZONE 'Europe/Budapest')
          AND m.kickoff_at < (($1::date + $2::int)::timestamp AT TIME ZONE 'Europe/Budapest')
          AND ($3::uuid IS NULL OR m.competition_id = $3)
        UNION
        SELECT m.away_team_id
        FROM core.match m
        WHERE m.status IN ('scheduled', 'confirmed')
          AND m.kickoff_at >= ($1::date::timestamp AT TIME ZONE 'Europe/Budapest')
          AND m.kickoff_at < (($1::date + $2::int)::timestamp AT TIME ZONE 'Europe/Budapest')
          AND ($3::uuid IS NULL OR m.competition_id = $3)
    ),
    sides AS (
        SELECT m.id AS match_id, t.team_id, true AS is_home, m.kickoff_at,
               m.home_ft, m.away_ft, m.home_ht, m.away_ht
        FROM teams t
        CROSS JOIN LATERAL (
            SELECT m.id, m.kickoff_at, r.home_ft, r.away_ft, r.home_ht, r.away_ht
            FROM core.match m
            JOIN core.match_result r ON r.match_id = m.id
            WHERE m.home_team_id = t.team_id
              AND m.status = 'finished'
              AND r.validity = 'valid'
              AND r.home_ft IS NOT NULL AND r.away_ft IS NOT NULL
              AND m.kickoff_at < (($1::date + 1)::timestamp AT TIME ZONE 'Europe/Budapest')
            ORDER BY m.kickoff_at DESC, m.id DESC
            LIMIT $4
        ) m
        UNION ALL
        SELECT m.id, t.team_id, false, m.kickoff_at,
               m.home_ft, m.away_ft, m.home_ht, m.away_ht
        FROM teams t
        CROSS JOIN LATERAL (
            SELECT m.id, m.kickoff_at, r.home_ft, r.away_ft, r.home_ht, r.away_ht
            FROM core.match m
            JOIN core.match_result r ON r.match_id = m.id
            WHERE m.away_team_id = t.team_id
              AND m.status = 'finished'
              AND r.validity = 'valid'
              AND r.home_ft IS NOT NULL AND r.away_ft IS NOT NULL
              AND m.kickoff_at < (($1::date + 1)::timestamp AT TIME ZONE 'Europe/Budapest')
            ORDER BY m.kickoff_at DESC, m.id DESC
            LIMIT $4
        ) m
    )
    SELECT team_id, kickoff_at, is_home, home_ft, away_ft, home_ht, away_ht
    FROM sides
    ORDER BY team_id, kickoff_at DESC, match_id DESC
";

fn compare_rows(a: &TrendRow, b: &TrendRow) -> Ordering {
    b.length
        .cmp(&a.length)
        .then_with(|| b.known.cmp(&a.known))
        .then_with(|| a.team_name.cmp(&b.team_name))
        .then_with(|| a.team_id.cmp(&b.team_id))
}

/// A trend-táblák lekérése. `date` a viszonyítási nap (nap vége számít
/// cutoffnak), `window` a csapatonkénti utolsó lezárt meccsek száma,
/// `days` a következő meccsek ablaka, `limit` a táblánkénti sorlimit.
pub async fn fetch_trends(pool: &PgPool, query: &TrendsQuery) -> Result<TrendsResponse> {
    let window = query.window.clamp(MIN_WINDOW, MAX_WINDOW);
    let days = query.days.clamp(MIN_DAYS, MAX_DAYS);
    let limit = query.limit.clamp(MIN_LIMIT, MAX_LIMIT);

    let upcoming = sqlx::query_as::<_, NextMatchRow>(UPCOMING_SQL)
        .bind(query.date)
        .bind(days)
        .bind(query.competition_id)
        .fetch_all(pool)
        .await
        .context("trend következő meccsek lekérdezése")?;

    let specs = board_specs();
    if upcoming.is_empty() {
        return Ok(TrendsResponse {
            as_of: query.date,
            window,
            days,
            boards: specs
                .into_iter()
                .map(|spec| TrendBoard {
                    key: spec.key.to_string(),
                    title: spec.title.to_string(),
                    description: spec.description.to_string(),
                    rows: Vec::new(),
                })
                .collect(),
        });
    }

    let history = sqlx::query_as::<_, HistoryRow>(HISTORY_SQL)
        .bind(query.date)
        .bind(days)
        .bind(query.competition_id)
        .bind(window)
        .fetch_all(pool)
        .await
        .context("trend előzmények lekérdezése")?;

    let mut by_team: HashMap<Uuid, Vec<PerspectiveMatch>> = HashMap::new();
    for row in &history {
        by_team
            .entry(row.team_id)
            .or_default()
            .push(row.perspective());
    }

    let mut collected: Vec<Vec<TrendRow>> = vec![Vec::new(); specs.len()];
    for next in &upcoming {
        let Some(matches) = by_team.get(&next.team_id) else {
            continue;
        };
        for (index, spec) in specs.iter().enumerate() {
            let Some(outcome) = evaluate_board(spec.kind, matches) else {
                continue;
            };
            collected[index].push(TrendRow {
                team_id: next.team_id,
                team_name: next.team_name.clone(),
                competition_id: next.competition_id,
                competition_name: next.competition_name.clone(),
                next_kickoff_at: next.next_kickoff_at,
                next_opponent: next.next_opponent.clone(),
                next_is_home: next.next_is_home,
                value: outcome.value,
                label: outcome.label,
                length: outcome.length,
                known: outcome.known,
                sample: matches.len() as i32,
                hits: outcome.hits,
                sequence: outcome.sequence,
            });
        }
    }

    let boards = specs
        .into_iter()
        .zip(collected)
        .map(|(spec, mut rows)| {
            rows.sort_by(compare_rows);
            rows.truncate(limit as usize);
            TrendBoard {
                key: spec.key.to_string(),
                title: spec.title.to_string(),
                description: spec.description.to_string(),
                rows,
            }
        })
        .collect();

    Ok(TrendsResponse {
        as_of: query.date,
        window,
        days,
        boards,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn spec(key: &str) -> BoardSpec {
        board_specs()
            .into_iter()
            .find(|s| s.key == key)
            .expect("board")
    }

    fn m(gf: i16, ga: i16, ht: Option<(i16, i16)>) -> PerspectiveMatch {
        PerspectiveMatch { gf, ga, ht }
    }

    #[test]
    fn result_streak_counts_current_run_and_hits() {
        let matches = [
            m(2, 1, None),
            m(1, 0, None),
            m(3, 3, None),
            m(0, 2, None),
            m(2, 0, None),
        ];
        let out = evaluate_board(spec("result").kind, &matches).expect("van sorozat");
        assert_eq!(out.value, "W");
        assert_eq!(out.label, "Győzelem");
        assert_eq!(out.length, 2);
        assert_eq!(out.known, 5);
        assert_eq!(out.hits, 3);
        assert_eq!(out.sequence, vec!["W", "W", "D", "L", "W"]);
    }

    #[test]
    fn goal_boards_evaluate_conditions_and_drop_inactive_runs() {
        let matches = [
            m(2, 1, None), // 3 gól, BTTS igen, clean sheet nem
            m(3, 1, None), // 4 gól, BTTS igen
            m(1, 0, None), // 1 gól, BTTS nem, clean sheet igen
        ];
        let over = evaluate_board(spec("over25").kind, &matches).expect("over sorozat");
        assert_eq!(over.value, "Y");
        assert_eq!(over.length, 2);
        assert_eq!(over.hits, 2);
        assert_eq!(over.sequence, vec!["Y", "Y", "N"]);
        assert_eq!(over.label, "3+ gól");

        assert!(
            evaluate_board(spec("under25").kind, &matches).is_none(),
            "a legutóbbi meccs nem under 2.5, nincs aktív sorozat"
        );
        assert!(
            evaluate_board(spec("clean_sheet").kind, &matches).is_none(),
            "a legutóbbi meccsen kapott gól, nincs aktív clean sheet"
        );

        let btts_out = evaluate_board(spec("btts").kind, &matches).expect("btts sorozat");
        assert_eq!(btts_out.length, 2);
        assert_eq!(btts_out.label, "BTTS");
    }

    #[test]
    fn missing_half_time_is_skipped_not_counted_as_miss() {
        let matches = [
            m(1, 0, None),         // nincs félidő-adat
            m(2, 1, Some((1, 0))), // HT: vezetett, gól volt
            m(1, 0, Some((0, 0))), // HT: döntetlen, nem volt gól
        ];
        let fh = evaluate_board(spec("first_half_goal").kind, &matches)
            .expect("van értékelhető félidő-adat");
        assert_eq!(fh.known, 2);
        assert_eq!(fh.sequence, vec!["Y", "N"]);
        assert_eq!(fh.length, 1);

        let lead = evaluate_board(spec("ht_lead").kind, &matches).expect("ht lead");
        assert_eq!(lead.sequence, vec!["Y", "N"]);
        assert_eq!(lead.label, "Vezetés a félidőben");
    }

    #[test]
    fn ht_ft_combination_uses_both_results_and_label() {
        let matches = [
            m(2, 1, Some((1, 0))), // W-W
            m(2, 1, Some((1, 0))), // W-W
            m(1, 1, Some((0, 1))), // L-D
        ];
        let out = evaluate_board(spec("ht_ft").kind, &matches).expect("ht_ft");
        assert_eq!(out.value, "W-W");
        assert_eq!(out.length, 2);
        assert_eq!(out.known, 3);
        assert_eq!(out.label, "Vezetett félidőben és nyert");
        assert_eq!(out.sequence, vec!["W-W", "W-W", "L-D"]);
    }

    #[test]
    fn no_evaluable_match_yields_no_row() {
        let matches = [m(1, 0, None), m(0, 0, None)];
        assert!(evaluate_board(spec("first_half_goal").kind, &matches).is_none());
        assert!(evaluate_board(spec("ht_ft").kind, &matches).is_none());
    }

    #[test]
    fn ranking_orders_by_run_then_known_then_name() {
        let row = |name: &str, length: i32, known: i32| TrendRow {
            team_id: Uuid::nil(),
            team_name: name.to_string(),
            competition_id: Uuid::nil(),
            competition_name: "Liga".into(),
            next_kickoff_at: DateTime::<Utc>::default(),
            next_opponent: "Ellenfél".into(),
            next_is_home: true,
            value: "W".into(),
            label: "Győzelem".into(),
            length,
            known,
            sample: 20,
            hits: length,
            sequence: vec!["W".into()],
        };
        let mut rows = [
            row("B", 3, 20),
            row("A", 3, 20),
            row("C", 4, 10),
            row("D", 3, 19),
        ];
        rows.sort_by(compare_rows);
        let names: Vec<&str> = rows.iter().map(|r| r.team_name.as_str()).collect();
        assert_eq!(names, vec!["C", "A", "B", "D"]);
    }
}
