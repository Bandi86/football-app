//! Saját előrejelzés és Forebet összehasonlítása (2026-12-23).
//!
//! Csak olvas: a rögzített `analytics.prediction` sorokat és a
//! `fact.match_insight.forebet` blokkot veti össze azokon a meccseken,
//! amelyeken mindkettő van. Piacok: 1x2, btts, ou 2.5, pontos eredmény,
//! sárgalap 4.5, szöglet 9.5. A lezárt meccseken mindkét rendszer Brierjét
//! és top-1 találati arányát a kanonikus eredményből (gólok, sárgalap,
//! szöglet) számolja — a Forebet saját `hits` jelölése nem számít bele.
//!
//! A napi worker-futás az utolsó 3 napot az előző 3 nappal veti össze
//! (`log_trend`, csak napló), így a trend a daemon naplójában látszik.

use std::collections::HashMap;

use anyhow::{Context, Result};
use chrono::{Duration, NaiveDate};
use serde_json::Value;
use sqlx::{FromRow, PgPool};
use uuid::Uuid;

use crate::forecast::MODEL_VERSION;

/// A sárgalap és a szöglet összehasonlított vonala (a Forebet fő vonalai).
const CARD_LINE: f64 = 4.5;
const CORNER_LINE: f64 = 9.5;

#[derive(Debug, FromRow)]
struct Row {
    match_id: Uuid,
    market: String,
    outcome: String,
    probability: f64,
    home_ft: Option<i16>,
    away_ft: Option<i16>,
    home_yellow: Option<i32>,
    away_yellow: Option<i32>,
    home_corners: Option<i32>,
    away_corners: Option<i32>,
    forebet: Value,
}

struct MatchInfo {
    home_ft: Option<i16>,
    away_ft: Option<i16>,
    yellow: Option<(i32, i32)>,
    corners: Option<(i32, i32)>,
    forebet: Value,
}

#[derive(Debug, Default, Clone)]
struct MarketStats {
    common: usize,
    pick_agree: usize,
    abs_diff_sum: f64,
    abs_diff_n: usize,
    closed: usize,
    brier_n: usize,
    own_brier_sum: f64,
    fb_brier_sum: f64,
    own_hits: usize,
    fb_hits: usize,
}

/// Egy piac összesített összehasonlítása.
#[derive(Debug, Clone)]
pub struct MarketSummary {
    pub market: &'static str,
    pub common: usize,
    pub pick_agree: usize,
    /// Átlagos abszolút valószínűség-eltérés (csak ahol mindkét oldalon van
    /// valószínűség-sáv; a pontos eredménynél `None`).
    pub mean_abs_diff: Option<f64>,
    pub closed: usize,
    pub own_brier: Option<f64>,
    pub fb_brier: Option<f64>,
    pub own_top1: Option<f64>,
    pub fb_top1: Option<f64>,
}

/// A teljes összehasonlítási riport.
#[derive(Debug, Clone)]
pub struct CompareReport {
    pub from: NaiveDate,
    pub to: NaiveDate,
    pub label: String,
    pub common_matches: usize,
    pub markets: Vec<MarketSummary>,
    pub details: Vec<String>,
}

impl MarketStats {
    fn add_pair(
        &mut self,
        own: &[f64],
        fb: &[f64],
        truth: Option<usize>,
        details: &mut Vec<String>,
        label: &str,
    ) {
        self.common += 1;
        let own_pick = argmax(own);
        let fb_pick = argmax(fb);
        if own_pick == fb_pick {
            self.pick_agree += 1;
        }
        let diff: f64 =
            own.iter().zip(fb).map(|(a, b)| (a - b).abs()).sum::<f64>() / own.len() as f64;
        self.abs_diff_sum += diff;
        self.abs_diff_n += 1;
        if let Some(truth) = truth {
            self.closed += 1;
            self.brier_n += 1;
            self.own_brier_sum += brier(own, truth);
            self.fb_brier_sum += brier(fb, truth);
            if own_pick == truth {
                self.own_hits += 1;
            }
            if fb_pick == truth {
                self.fb_hits += 1;
            }
        }
        details.push(format!(
            "  {label} saját={}({:.2}%) forebet={}({:.2}%) {}",
            pct(own[own_pick]),
            pct(own[own_pick]),
            pct(fb[fb_pick]),
            pct(fb[fb_pick]),
            if own_pick == fb_pick {
                "egyezik"
            } else {
                "eltér"
            }
        ));
    }

    fn summary(&self, market: &'static str) -> MarketSummary {
        let ratio =
            |num: usize, den: usize| -> Option<f64> { (den > 0).then(|| num as f64 / den as f64) };
        MarketSummary {
            market,
            common: self.common,
            pick_agree: self.pick_agree,
            mean_abs_diff: (self.abs_diff_n > 0)
                .then(|| self.abs_diff_sum / self.abs_diff_n as f64),
            closed: self.closed,
            own_brier: (self.brier_n > 0).then(|| self.own_brier_sum / self.brier_n as f64),
            fb_brier: (self.brier_n > 0).then(|| self.fb_brier_sum / self.brier_n as f64),
            own_top1: ratio(self.own_hits, self.closed),
            fb_top1: ratio(self.fb_hits, self.closed),
        }
    }
}

fn pct(p: f64) -> f64 {
    p * 100.0
}

fn argmax(probs: &[f64]) -> usize {
    let mut best = 0usize;
    for (i, p) in probs.iter().enumerate() {
        if *p > probs[best] {
            best = i;
        }
    }
    best
}

/// Többosztályos Brier: `sum((p - y)^2) / k`.
fn brier(probs: &[f64], truth: usize) -> f64 {
    probs
        .iter()
        .enumerate()
        .map(|(i, p)| {
            let y = if i == truth { 1.0 } else { 0.0 };
            (p - y) * (p - y)
        })
        .sum::<f64>()
        / probs.len() as f64
}

fn forebet_market<'a>(forebet: &'a Value, key: &str) -> Option<&'a Value> {
    forebet
        .get("markets")?
        .as_array()?
        .iter()
        .find(|m| m.get("market").and_then(Value::as_str) == Some(key))
}

fn forebet_pick_outcome(market: &str, pick: &str) -> Option<&'static str> {
    match (market, pick.trim().to_ascii_lowercase().as_str()) {
        ("1x2", "1") => Some("home"),
        ("1x2", "x") => Some("draw"),
        ("1x2", "2") => Some("away"),
        ("btts", "yes") => Some("yes"),
        ("btts", "no") => Some("no"),
        ("ou25", "over") | ("cards", "over") | ("corners", "over") => Some("over"),
        ("ou25", "under") | ("cards", "under") | ("corners", "under") => Some("under"),
        _ => None,
    }
}

/// A Forebet piac valószínűségei a kanonikus kimenetel-sorrendben és a tipp
/// indexe. A Forebet `prob_split` sorrendje piaconként eltér:
/// 1x2: [1, X, 2]; BTTS: [No, Yes]; OU/Cards/Corners: [Under, Over].
/// A `split_for_outcome` megadja, melyik kanonikus kimenetel melyik sávot kapja.
fn forebet_categorical(
    entry: &Value,
    market: &str,
    order: &[&str],
    split_for_outcome: &[usize],
) -> Option<(Vec<f64>, usize)> {
    let split = entry.get("prob_split")?.as_array()?;
    if split.len() != order.len() || split_for_outcome.len() != order.len() {
        return None;
    }
    let raw: Vec<f64> = split
        .iter()
        .map(|v| v.as_f64())
        .collect::<Option<Vec<f64>>>()?;
    let sum: f64 = raw.iter().sum();
    if !sum.is_finite() || sum <= 0.0 {
        return None;
    }
    let probs: Vec<f64> = split_for_outcome.iter().map(|&i| raw[i] / sum).collect();
    let pick = entry.get("pick")?.as_str()?;
    let pick_outcome = forebet_pick_outcome(market, pick)?;
    let pick_idx = order.iter().position(|o| *o == pick_outcome)?;
    Some((probs, pick_idx))
}

fn normalize_score_label(label: &str) -> Option<String> {
    let parts: Vec<&str> = label
        .split('-')
        .map(str::trim)
        .filter(|p| !p.is_empty())
        .collect();
    if parts.len() != 2 {
        return None;
    }
    let home: u32 = parts[0].parse().ok()?;
    let away: u32 = parts[1].parse().ok()?;
    Some(format!("{home}-{away}"))
}

fn forebet_score(entry: &Value) -> Option<String> {
    entry
        .get("pick")
        .and_then(Value::as_str)
        .or_else(|| entry.get("predicted_score").and_then(Value::as_str))
        .and_then(normalize_score_label)
}

/// Egy kategorikus piac összehasonlítása: a saját és a Forebet
/// valószínűségek ugyanabban a kimenetel-sorrendben.
#[allow(clippy::too_many_arguments)]
fn compare_market(
    stats: &mut MarketStats,
    own: &HashMap<String, f64>,
    order: &[&str],
    forebet_key: &str,
    split_for_outcome: &[usize],
    truth: Option<usize>,
    match_id: Uuid,
    forebet: &Value,
    details: &mut Vec<String>,
) {
    let own_vec: Option<Vec<f64>> = order.iter().map(|o| own.get(*o).copied()).collect();
    let Some(own_vec) = own_vec else {
        return;
    };
    let Some(entry) = forebet_market(forebet, forebet_key) else {
        return;
    };
    let Some((fb_vec, _fb_pick)) =
        forebet_categorical(entry, forebet_key, order, split_for_outcome)
    else {
        return;
    };
    let label = format!("{match_id} {forebet_key}");
    stats.add_pair(&own_vec, &fb_vec, truth, details, &label);
}

type Loaded = (
    HashMap<Uuid, MatchInfo>,
    HashMap<(Uuid, String), HashMap<String, f64>>,
);

async fn load_stored(
    pool: &PgPool,
    from: NaiveDate,
    to: NaiveDate,
    model_version: &str,
) -> Result<Loaded> {
    let rows: Vec<Row> = sqlx::query_as(
        r#"WITH latest_forebet AS (
             SELECT DISTINCT ON (match_id) match_id, forebet
               FROM fact.match_insight
              WHERE forebet IS NOT NULL
              ORDER BY match_id, captured_at DESC
           )
           SELECT p.match_id, p.market, p.outcome, p.probability,
                  r.home_ft, r.away_ft,
                  s.home_yellow, s.away_yellow, s.home_corners, s.away_corners,
                  f.forebet
             FROM analytics.prediction p
             JOIN core.match m ON m.id = p.match_id
             JOIN latest_forebet f ON f.match_id = p.match_id
             LEFT JOIN core.match_result r ON r.match_id = p.match_id
             LEFT JOIN LATERAL (
                 SELECT home_yellow, away_yellow, home_corners, away_corners
                   FROM fact.match_stats st
                  WHERE st.match_id = p.match_id
                  ORDER BY st.captured_at DESC
                  LIMIT 1
             ) s ON true
            WHERE p.model_version = $1
              AND (m.kickoff_at AT TIME ZONE 'UTC')::date BETWEEN $2 AND $3
              AND p.quality = 'ok'
              AND p.as_of <= m.kickoff_at
              AND p.market IN ('1x2','btts','ou','exact_score','cards','corners')
              AND (p.market NOT IN ('ou','cards','corners')
                   OR (p.market = 'ou' AND p.line = 2.5)
                   OR (p.market = 'cards' AND p.line = 4.5)
                   OR (p.market = 'corners' AND p.line = 9.5))
            ORDER BY p.match_id, p.market, p.outcome"#,
    )
    .bind(model_version)
    .bind(from)
    .bind(to)
    .fetch_all(pool)
    .await
    .context("saját predikciók és Forebet lekérése")?;

    let mut matches: HashMap<Uuid, MatchInfo> = HashMap::new();
    let mut own: HashMap<(Uuid, String), HashMap<String, f64>> = HashMap::new();
    for row in rows {
        matches.entry(row.match_id).or_insert_with(|| MatchInfo {
            home_ft: row.home_ft,
            away_ft: row.away_ft,
            yellow: row.home_yellow.zip(row.away_yellow),
            corners: row.home_corners.zip(row.away_corners),
            forebet: row.forebet,
        });
        own.entry((row.match_id, row.market))
            .or_default()
            .insert(row.outcome, row.probability);
    }
    Ok((matches, own))
}

#[derive(Debug, FromRow)]
struct BacktestMatchRow {
    id: Uuid,
    home: Uuid,
    away: Uuid,
    home_ft: i16,
    away_ft: i16,
    home_yellow: Option<i32>,
    away_yellow: Option<i32>,
    home_corners: Option<i32>,
    away_corners: Option<i32>,
    forebet: Value,
}

/// As-of backtest: naponta a napi 00:00 UTC cutofftal illesztett modell
/// előrejelzése a nap lezárt meccseire (kickoff > cutoff), összevetve a
/// Forebettel. Nem ír semmit, és nem használ tárolt predikciót.
async fn load_asof(pool: &PgPool, from: NaiveDate, to: NaiveDate) -> Result<Loaded> {
    use chrono::{TimeZone, Utc};
    use football_prediction::fit;
    use football_storage::repositories::analytics::{self, CountStat};

    use crate::forecast::{
        BLEND_MARKETS, CARD_LINES, CORNER_LINES, CountModel, GOALS_HISTORY_DAYS, GoalsModel,
        USE_XG_STRENGTH, blend_quotes, load_closed_market_probs,
    };

    let market_probs = load_closed_market_probs(pool, from, to).await?;
    let mut matches: HashMap<Uuid, MatchInfo> = HashMap::new();
    let mut own: HashMap<(Uuid, String), HashMap<String, f64>> = HashMap::new();
    let mut day = from;
    while day <= to {
        let cutoff = Utc
            .from_local_datetime(&day.and_hms_opt(0, 0, 0).context("nap")?)
            .single()
            .context("nap cutoff")?;
        let rows: Vec<BacktestMatchRow> = sqlx::query_as(
            r#"WITH latest_forebet AS (
                 SELECT DISTINCT ON (match_id) match_id, forebet
                   FROM fact.match_insight
                  WHERE forebet IS NOT NULL
                  ORDER BY match_id, captured_at DESC
               )
               SELECT m.id, m.home_team_id AS home, m.away_team_id AS away,
                      r.home_ft, r.away_ft,
                      s.home_yellow, s.away_yellow, s.home_corners, s.away_corners,
                      f.forebet
                 FROM core.match m
                 JOIN core.match_result r ON r.match_id = m.id
                 JOIN latest_forebet f ON f.match_id = m.id
                 LEFT JOIN LATERAL (
                     SELECT home_yellow, away_yellow, home_corners, away_corners
                       FROM fact.match_stats st
                      WHERE st.match_id = m.id
                      ORDER BY st.captured_at DESC
                      LIMIT 1
                 ) s ON true
                WHERE m.status = 'finished'
                  AND (m.kickoff_at AT TIME ZONE 'UTC')::date = $1
                  AND m.kickoff_at > $2
                  AND r.home_ft IS NOT NULL AND r.away_ft IS NOT NULL"#,
        )
        .bind(day)
        .bind(cutoff)
        .fetch_all(pool)
        .await
        .context("as-of backtest meccsek lekérése")?;
        if rows.is_empty() {
            day += Duration::days(1);
            continue;
        }
        let history = analytics::scored_matches_before(pool, cutoff, GOALS_HISTORY_DAYS).await?;
        let scored: Vec<fit::ScoredMatch> = history
            .iter()
            .map(|m| fit::ScoredMatch {
                kickoff_at: m.kickoff_at,
                home: m.home,
                away: m.away,
                home_goals: m.home_goals,
                away_goals: m.away_goals,
                home_xg: m.home_xg,
                away_xg: m.away_xg,
            })
            .collect();
        let goals_model = GoalsModel::from_history(cutoff, scored, true, true, USE_XG_STRENGTH)?;
        let count_model = |stat: CountStat, market: &'static str, lines: &'static [f64]| async move {
            let rows = analytics::count_matches_before(pool, cutoff, 365, stat).await?;
            let counts: Vec<fit::CountMatch> = rows
                .iter()
                .map(|m| fit::CountMatch {
                    kickoff_at: m.kickoff_at,
                    home: m.home,
                    away: m.away,
                    home_count: m.home_count,
                    away_count: m.away_count,
                })
                .collect();
            Ok::<_, anyhow::Error>(CountModel::from_history(cutoff, &counts, market, lines))
        };
        let cards_model = count_model(CountStat::Cards, "cards", CARD_LINES).await?;
        let corners_model = count_model(CountStat::Corners, "corners", CORNER_LINES).await?;
        for row in rows {
            let mut push = |market: &'static str, outcome: &str, _line: f64, p: f64| {
                own.entry((row.id, market.to_owned()))
                    .or_default()
                    .insert(outcome.to_owned(), p);
            };
            if let Some(pred) = goals_model.predict(row.home, row.away, true) {
                let mut quotes = pred.quotes;
                let match_market: HashMap<String, Vec<f64>> = BLEND_MARKETS
                    .iter()
                    .filter_map(|m| {
                        market_probs
                            .get(&(row.id, (*m).to_owned()))
                            .map(|p| ((*m).to_owned(), p.clone()))
                    })
                    .collect();
                blend_quotes(&mut quotes, &match_market);
                for q in &quotes {
                    if q.market == "ou" && (q.line - 2.5).abs() > 1e-9 {
                        continue;
                    }
                    if q.market == "exact_score" || matches!(q.market, "1x2" | "btts" | "ou") {
                        push(q.market, &q.outcome, q.line, q.probability);
                    }
                }
            }
            if let Some(model) = &cards_model
                && let Some(quotes) = model.predict(row.home, row.away)
            {
                for q in quotes.iter().filter(|q| (q.line - CARD_LINE).abs() < 1e-9) {
                    push("cards", &q.outcome, q.line, q.probability);
                }
            }
            if let Some(model) = &corners_model
                && let Some(quotes) = model.predict(row.home, row.away)
            {
                for q in quotes
                    .iter()
                    .filter(|q| (q.line - CORNER_LINE).abs() < 1e-9)
                {
                    push("corners", &q.outcome, q.line, q.probability);
                }
            }
            matches.insert(
                row.id,
                MatchInfo {
                    home_ft: Some(row.home_ft),
                    away_ft: Some(row.away_ft),
                    yellow: row.home_yellow.zip(row.away_yellow),
                    corners: row.home_corners.zip(row.away_corners),
                    forebet: row.forebet,
                },
            );
        }
        day += Duration::days(1);
    }
    Ok((matches, own))
}

/// A betöltött adatok piaconkénti összehasonlítása.
fn evaluate(
    matches: &HashMap<Uuid, MatchInfo>,
    own: &LoadedOwn,
) -> (Vec<MarketSummary>, Vec<String>) {
    let mut stats: HashMap<&'static str, MarketStats> = HashMap::new();
    let mut details_lines: Vec<String> = Vec::new();
    let mut match_ids: Vec<Uuid> = matches.keys().copied().collect();
    match_ids.sort();

    for match_id in &match_ids {
        let Some(info) = matches.get(match_id) else {
            continue;
        };
        let goals = info.home_ft.zip(info.away_ft);

        // 1x2: [home, draw, away] — Forebet split [1, X, 2].
        if let Some(own_probs) = own.get(&(*match_id, "1x2".to_owned())) {
            let order = ["home", "draw", "away"];
            let truth = goals.map(|(h, a)| {
                if h > a {
                    0
                } else if h == a {
                    1
                } else {
                    2
                }
            });
            compare_market(
                stats.entry("1x2").or_default(),
                own_probs,
                &order,
                "1x2",
                &[0, 1, 2],
                truth,
                *match_id,
                &info.forebet,
                &mut details_lines,
            );
        }

        // BTTS: [yes, no] — Forebet split [No, Yes].
        if let Some(own_probs) = own.get(&(*match_id, "btts".to_owned())) {
            let order = ["yes", "no"];
            let truth = goals.map(|(h, a)| usize::from(!(h > 0 && a > 0)));
            compare_market(
                stats.entry("btts").or_default(),
                own_probs,
                &order,
                "btts",
                &[1, 0],
                truth,
                *match_id,
                &info.forebet,
                &mut details_lines,
            );
        }

        // OU 2.5: [over, under] — Forebet split [Under, Over].
        if let Some(own_probs) = own.get(&(*match_id, "ou".to_owned())) {
            let order = ["over", "under"];
            let truth = goals.map(|(h, a)| usize::from(h + a <= 2));
            compare_market(
                stats.entry("ou25").or_default(),
                own_probs,
                &order,
                "ou25",
                &[1, 0],
                truth,
                *match_id,
                &info.forebet,
                &mut details_lines,
            );
        }

        // Sárgalap 4.5: [under, over] — Forebet split [Under, Over].
        if let Some(own_probs) = own.get(&(*match_id, "cards".to_owned())) {
            let order = ["under", "over"];
            let truth = info
                .yellow
                .map(|(h, a)| usize::from(f64::from(h + a) > CARD_LINE));
            compare_market(
                stats.entry("cards").or_default(),
                own_probs,
                &order,
                "cards",
                &[0, 1],
                truth,
                *match_id,
                &info.forebet,
                &mut details_lines,
            );
        }

        // Szöglet 9.5: [under, over] — Forebet split [Under, Over].
        if let Some(own_probs) = own.get(&(*match_id, "corners".to_owned())) {
            let order = ["under", "over"];
            let truth = info
                .corners
                .map(|(h, a)| usize::from(f64::from(h + a) > CORNER_LINE));
            compare_market(
                stats.entry("corners").or_default(),
                own_probs,
                &order,
                "corners",
                &[0, 1],
                truth,
                *match_id,
                &info.forebet,
                &mut details_lines,
            );
        }

        // Pontos eredmény: csak a legvalószínűbb tipp és a találat (a Forebet
        // itt nem ad valószínűség-sávot).
        if let Some(own_probs) = own.get(&(*match_id, "exact_score".to_owned())) {
            let own_best = own_probs
                .iter()
                .filter(|(outcome, _)| outcome.as_str() != "other")
                .max_by(|a, b| a.1.total_cmp(b.1));
            let fb_best = forebet_market(&info.forebet, "score").and_then(forebet_score);
            if let (Some((own_label, own_p)), Some(fb_label)) = (own_best, fb_best) {
                let entry = stats.entry("exact_score").or_default();
                entry.common += 1;
                if *own_label == fb_label {
                    entry.pick_agree += 1;
                }
                if let Some((h, a)) = goals {
                    let actual = format!("{h}-{a}");
                    entry.closed += 1;
                    if *own_label == actual {
                        entry.own_hits += 1;
                    }
                    if fb_label == actual {
                        entry.fb_hits += 1;
                    }
                }
                details_lines.push(format!(
                    "  {match_id} score saját={own_label}({:.2}%) forebet={fb_label} {}",
                    pct(*own_p),
                    if *own_label == fb_label {
                        "egyezik"
                    } else {
                        "eltér"
                    }
                ));
            }
        }
    }

    let mut markets = Vec::new();
    for name in ["1x2", "btts", "ou25", "exact_score", "cards", "corners"] {
        if let Some(s) = stats.get(name) {
            markets.push(s.summary(name));
        }
    }
    (markets, details_lines)
}

type LoadedOwn = HashMap<(Uuid, String), HashMap<String, f64>>;

fn build_report(from: NaiveDate, to: NaiveDate, label: String, loaded: Loaded) -> CompareReport {
    let (matches, own) = loaded;
    let common_matches = matches.len();
    let (markets, details) = evaluate(&matches, &own);
    CompareReport {
        from,
        to,
        label,
        common_matches,
        markets,
        details,
    }
}

/// Tárolt predikciók összehasonlítása a Forebettel. Csak olvas.
pub async fn run_stored(
    pool: &PgPool,
    from: NaiveDate,
    to: NaiveDate,
    model_version: Option<&str>,
) -> Result<CompareReport> {
    let version = model_version.unwrap_or(MODEL_VERSION);
    let loaded = load_stored(pool, from, to, version).await?;
    Ok(build_report(from, to, version.to_owned(), loaded))
}

/// As-of backtest összehasonlítás (naponta újraszámolt modell, írás nélkül).
pub async fn run_asof(pool: &PgPool, from: NaiveDate, to: NaiveDate) -> Result<CompareReport> {
    let loaded = load_asof(pool, from, to).await?;
    Ok(build_report(
        from,
        to,
        format!("{MODEL_VERSION} (as-of backtest)"),
        loaded,
    ))
}

/// A piac összegzője szöveges formában (naplóhoz és riporthoz).
pub fn format_summary(s: &MarketSummary) -> String {
    let agree = if s.common > 0 {
        format!("{:.1}%", pct(s.pick_agree as f64 / s.common as f64))
    } else {
        "—".to_owned()
    };
    let diff = s
        .mean_abs_diff
        .map(|d| format!("{d:.3}"))
        .unwrap_or_else(|| "—".to_owned());
    let brier = |v: Option<f64>| {
        v.map(|x| format!("{x:.4}"))
            .unwrap_or_else(|| "—".to_owned())
    };
    let hit = |v: Option<f64>| {
        v.map(|x| format!("{:.1}%", pct(x)))
            .unwrap_or_else(|| "—".to_owned())
    };
    format!(
        "{:<12} közös={:<5} egyezés={:<6} átlag|Δp|={:<6} lezárt={:<5} saját={} forebet={} top1={} / {}",
        s.market,
        s.common,
        agree,
        diff,
        s.closed,
        brier(s.own_brier),
        brier(s.fb_brier),
        hit(s.own_top1),
        hit(s.fb_top1),
    )
}

/// Napi trend-napló: az utolsó `days` nap as-of összehasonlítása az azt
/// megelőző `days` nappal. Csak naplóz (`info`), nem ír adatbázist.
pub async fn log_trend(pool: &PgPool, today: NaiveDate, days: i64) -> Result<()> {
    let current_to = today - Duration::days(1);
    let current_from = current_to - Duration::days(days - 1);
    let previous_to = current_from - Duration::days(1);
    let previous_from = previous_to - Duration::days(days - 1);
    let current = run_asof(pool, current_from, current_to).await?;
    let previous = run_asof(pool, previous_from, previous_to).await?;
    for market in &current.markets {
        let prev = previous.markets.iter().find(|p| p.market == market.market);
        tracing::info!(
            market = market.market,
            window_from = %current.from,
            window_to = %current.to,
            common = market.common,
            closed = market.closed,
            own_brier = market.own_brier,
            forebet_brier = market.fb_brier,
            prev_own_brier = prev.and_then(|p| p.own_brier),
            prev_forebet_brier = prev.and_then(|p| p.fb_brier),
            "Forebet-összehasonlítás napi trend"
        );
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn forebet_split_orders_map_to_canonical_outcomes() {
        let entry = serde_json::json!({
            "market": "btts",
            "pick": "Yes",
            "prob_split": [20, 80]
        });
        let (probs, pick) = forebet_categorical(&entry, "btts", &["yes", "no"], &[1, 0]).unwrap();
        assert!((probs[0] - 0.8).abs() < 1e-12);
        assert!((probs[1] - 0.2).abs() < 1e-12);
        assert_eq!(pick, 0);

        let entry = serde_json::json!({
            "market": "ou25",
            "pick": "Under",
            "prob_split": [87, 13]
        });
        let (probs, pick) =
            forebet_categorical(&entry, "ou25", &["over", "under"], &[1, 0]).unwrap();
        assert!((probs[0] - 0.13).abs() < 1e-12);
        assert_eq!(pick, 1);

        let entry = serde_json::json!({
            "market": "cards",
            "pick": "Under",
            "prob_split": [70, 30]
        });
        let (probs, pick) =
            forebet_categorical(&entry, "cards", &["under", "over"], &[0, 1]).unwrap();
        assert!((probs[0] - 0.7).abs() < 1e-12);
        assert_eq!(pick, 0);
    }

    #[test]
    fn brier_and_score_labels_are_stable() {
        let p = [0.5, 0.3, 0.2];
        let expected = ((0.5_f64 - 1.0).powi(2) + 0.3_f64.powi(2) + 0.2_f64.powi(2)) / 3.0;
        assert!((brier(&p, 0) - expected).abs() < 1e-12);
        assert_eq!(argmax(&p), 0);
        assert_eq!(normalize_score_label("1 - 0").as_deref(), Some("1-0"));
        assert_eq!(normalize_score_label("2-2").as_deref(), Some("2-2"));
        assert!(normalize_score_label("nincs").is_none());
    }

    #[test]
    fn pair_stats_track_agreement_and_closed_scores() {
        let mut stats = MarketStats::default();
        let mut details = Vec::new();
        stats.add_pair(&[0.6, 0.4], &[0.5, 0.5], Some(0), &mut details, "m");
        assert_eq!(stats.common, 1);
        assert_eq!(stats.pick_agree, 1);
        assert_eq!(stats.closed, 1);
        assert_eq!(stats.own_hits, 1);
        let summary = stats.summary("1x2");
        assert!((summary.mean_abs_diff.unwrap() - 0.1).abs() < 1e-12);
        assert_eq!(summary.own_top1, Some(1.0));
    }

    #[test]
    fn summary_format_contains_the_market_and_counts() {
        let s = MarketSummary {
            market: "cards",
            common: 10,
            pick_agree: 8,
            mean_abs_diff: Some(0.12),
            closed: 4,
            own_brier: Some(0.2),
            fb_brier: Some(0.25),
            own_top1: Some(0.75),
            fb_top1: Some(0.5),
        };
        let text = format_summary(&s);
        assert!(text.contains("cards"));
        assert!(text.contains("80.0%"));
        assert!(text.contains("0.2000"));
    }
}
