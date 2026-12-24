//! Gólpiacok modellje (S197 / Phase 1): Poisson + Dixon–Coles alacsony
//! gólszám-korrekció, tiszta Rust. Nincs adatbázis, nincs illesztés, nincs
//! kanonikus írás — a modell paramétereit kívülről kapja.
//!
//! A sima Poisson feltételezi a hazai és vendég gólok függetlenségét; a
//! valóságban az alacsony eredmények (0-0, 1-0, 0-1, 1-1) gyakrabban és
//! másképp fordulnak elő. A Dixon–Coles `tau` ezt korrigálja `rho` paraméterrel.

use crate::calibration;
use crate::margin::fair_odds;

/// Poisson valószínűségi tömegfüggvény: P(X = k), `lambda > 0`.
pub fn poisson_pmf(lambda: f64, k: u32) -> Option<f64> {
    if !lambda.is_finite() || lambda <= 0.0 {
        return None;
    }
    let mut term = (-lambda).exp();
    for i in 1..=k {
        term *= lambda / i as f64;
    }
    let value = term.max(0.0);
    value.is_finite().then_some(value)
}

/// Dixon–Coles korrekció az alacsony gólszámú cellákra. A négy érintett
/// cella szorzója; `rho = 0` esetén minden cella 1.0 (sima Poisson).
pub fn dixon_coles_tau(x: u32, y: u32, lambda: f64, mu: f64, rho: f64) -> f64 {
    if rho == 0.0 {
        return 1.0;
    }
    match (x, y) {
        (0, 0) => 1.0 - lambda * mu * rho,
        (0, 1) => 1.0 + lambda * rho,
        (1, 0) => 1.0 + mu * rho,
        (1, 1) => 1.0 - rho,
        _ => 1.0,
    }
}

/// Közös góleloszlás (`matrix[home][away]`) legfeljebb `max_goals` gólig.
/// A `tau`-val korrigált mátrixot a végén normalizáljuk (a csonkolt farok
/// miatt az összeg így is pontosan 1).
pub fn goal_matrix(
    lambda_home: f64,
    lambda_away: f64,
    rho: f64,
    max_goals: usize,
) -> Option<Vec<Vec<f64>>> {
    if max_goals < 4 {
        return None;
    }
    let mut matrix = Vec::with_capacity(max_goals + 1);
    for x in 0..=max_goals {
        let mut row = Vec::with_capacity(max_goals + 1);
        for y in 0..=max_goals {
            let base = poisson_pmf(lambda_home, x as u32)? * poisson_pmf(lambda_away, y as u32)?;
            let adjusted =
                base * dixon_coles_tau(x as u32, y as u32, lambda_home, lambda_away, rho);
            row.push(adjusted.max(0.0));
        }
        matrix.push(row);
    }
    let total: f64 = matrix.iter().flat_map(|row| row.iter()).sum();
    if !total.is_finite() || total <= 0.0 {
        return None;
    }
    for row in &mut matrix {
        for value in row {
            *value /= total;
        }
    }
    Some(matrix)
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct GoalMarketProbabilities {
    pub home: f64,
    pub draw: f64,
    pub away: f64,
    pub over25: f64,
    pub under25: f64,
    pub btts_yes: f64,
    pub btts_no: f64,
}

/// A gólmátrixból származtatott piacok — minden valószínűség ugyanabból
/// az as-of eloszlásból jön (nincs külön heurisztika).
pub fn market_probabilities(matrix: &[Vec<f64>]) -> Option<GoalMarketProbabilities> {
    if matrix.is_empty() || matrix.iter().any(|row| row.len() != matrix.len()) {
        return None;
    }
    let mut home = 0.0;
    let mut draw = 0.0;
    let mut away = 0.0;
    let mut over = 0.0;
    let mut btts = 0.0;
    for (x, row) in matrix.iter().enumerate() {
        for (y, p) in row.iter().enumerate() {
            if x > y {
                home += p;
            } else if x == y {
                draw += p;
            } else {
                away += p;
            }
            if x + y >= 3 {
                over += p;
            }
            if x > 0 && y > 0 {
                btts += p;
            }
        }
    }
    let total: f64 = matrix.iter().flat_map(|row| row.iter()).sum();
    if (total - 1.0).abs() > 1e-6 {
        return None;
    }
    Some(GoalMarketProbabilities {
        home,
        draw,
        away,
        over25: over,
        under25: 1.0 - over,
        btts_yes: btts,
        btts_no: 1.0 - btts,
    })
}

/// Egy modell-piac kimenetele a gólmátrixból (2026-12-16, app-reform 2a).
/// A `market`/`outcome` kulcsok a kanonikus API/DB nyelve; a magyar címkét
/// a kliens képezi le.
#[derive(Debug, Clone, PartialEq)]
pub struct GoalMarketQuote {
    pub market: &'static str,
    pub outcome: String,
    pub line: f64,
    pub probability: f64,
}

/// A gólmátrixból determinisztikusan számolható összes piac (nem becslés:
/// ugyanaz az eloszlás, csak más kimenetelekre aggregálva).
///
/// Piacok: 1x2, dc (home_draw/home_away/draw_away), dnb (home/away),
/// btts, ou (0.5/1.5/2.5/3.5/4.5), home_clean_sheet, away_clean_sheet,
/// exact_score (top 10 + other), odd_even.
pub fn all_market_probabilities(matrix: &[Vec<f64>]) -> Option<Vec<GoalMarketQuote>> {
    let base = market_probabilities(matrix)?;
    let n = matrix.len();
    let total: f64 = matrix.iter().flat_map(|row| row.iter()).sum();
    if !total.is_finite() || (total - 1.0).abs() > 1e-6 {
        return None;
    }
    let mut out = Vec::new();
    let mut push = |market: &'static str, outcome: &str, line: f64, p: f64| {
        out.push(GoalMarketQuote {
            market,
            outcome: outcome.to_string(),
            line,
            probability: p.clamp(0.0, 1.0),
        });
    };
    push("1x2", "home", 0.0, base.home);
    push("1x2", "draw", 0.0, base.draw);
    push("1x2", "away", 0.0, base.away);
    push("dc", "home_draw", 0.0, base.home + base.draw);
    push("dc", "home_away", 0.0, base.home + base.away);
    push("dc", "draw_away", 0.0, base.draw + base.away);
    let not_draw = base.home + base.away;
    if not_draw > 1e-12 {
        push("dnb", "home", 0.0, base.home / not_draw);
        push("dnb", "away", 0.0, base.away / not_draw);
    }
    push("btts", "yes", 0.0, base.btts_yes);
    push("btts", "no", 0.0, base.btts_no);

    // Gólszám-vonalak: fél egész vonalak, nincs döntetlen (push).
    for line in [0.5_f64, 1.5, 2.5, 3.5, 4.5] {
        let mut over = 0.0;
        for (x, row) in matrix.iter().enumerate() {
            for (y, p) in row.iter().enumerate() {
                if (x + y) as f64 > line {
                    over += p;
                }
            }
        }
        push("ou", "over", line, over);
        push("ou", "under", line, 1.0 - over);
    }

    let home_clean_sheet: f64 = (0..n).map(|x| matrix[x][0]).sum();
    let away_clean_sheet: f64 = (0..n).map(|y| matrix[0][y]).sum();
    push("home_clean_sheet", "yes", 0.0, home_clean_sheet);
    push("home_clean_sheet", "no", 0.0, 1.0 - home_clean_sheet);
    push("away_clean_sheet", "yes", 0.0, away_clean_sheet);
    push("away_clean_sheet", "no", 0.0, 1.0 - away_clean_sheet);

    let mut odd = 0.0;
    let mut even = 0.0;
    for (x, row) in matrix.iter().enumerate() {
        for (y, p) in row.iter().enumerate() {
            if (x + y) % 2 == 1 {
                odd += p;
            } else {
                even += p;
            }
        }
    }
    push("odd_even", "odd", 0.0, odd);
    push("odd_even", "even", 0.0, even);

    // Pontos eredmény: top 10 + minden más (a top 10 lefedi a legvalószínűbb
    // cellákat, az "other" a farok, így a piac összege pontosan 1).
    let mut cells: Vec<(usize, usize, f64)> = Vec::with_capacity(n * n);
    for (x, row) in matrix.iter().enumerate() {
        for (y, p) in row.iter().enumerate() {
            cells.push((x, y, *p));
        }
    }
    cells.sort_by(|a, b| b.2.partial_cmp(&a.2).unwrap_or(std::cmp::Ordering::Equal));
    let top: Vec<(usize, usize, f64)> = cells.iter().take(10).copied().collect();
    let covered: f64 = top.iter().map(|c| c.2).sum();
    for (x, y, p) in &top {
        let label = format!("{x}-{y}");
        push("exact_score", &label, 0.0, *p);
    }
    push("exact_score", "other", 0.0, (1.0 - covered).max(0.0));

    Some(out)
}

/// Poisson-eloszlású darabszám over/under valószínűsége egy fél egész vonalra
/// (`lambda` a teljes darabszám várható értéke). Visszaad: `(over, under)`.
/// A vonal fél egész, ezért nincs tolódás (push).
pub fn poisson_over_under(lambda: f64, line: f64) -> Option<(f64, f64)> {
    if !lambda.is_finite() || lambda <= 0.0 || !line.is_finite() || line <= 0.0 {
        return None;
    }
    let k_max = line.floor() as u32;
    let mut under = 0.0;
    for k in 0..=k_max {
        under += poisson_pmf(lambda, k)?;
    }
    let under = under.clamp(0.0, 1.0);
    Some(((1.0 - under).clamp(0.0, 1.0), under))
}

/// Darabszám-piac (sárgalap, szöglet) over/under ajánlatai a Poisson
/// eloszlásból, a megadott vonalakra, hőmérséklet-kalibrálással. A
/// túlszóródás (negatív binomiális) kísérlet 2026-12-24-én nem hozott
/// érdemi javulást a 9,5-es vonalon, ezért a Poisson marad. A `market`
/// kanonikus név (`cards`, `corners`); a kimenetelek `over`/`under`.
pub fn count_market_quotes(
    market: &'static str,
    lambda_total: f64,
    lines: &[f64],
) -> Option<Vec<GoalMarketQuote>> {
    if lines.is_empty() {
        return None;
    }
    let mut out = Vec::with_capacity(lines.len() * 2);
    for &line in lines {
        let (over, under) = poisson_over_under(lambda_total, line)?;
        let mut probs = [
            calibration::transform(market, over),
            calibration::transform(market, under),
        ];
        calibration::renormalize_to(&mut probs, calibration::expected_sum(market));
        out.push(GoalMarketQuote {
            market,
            outcome: "over".to_string(),
            line,
            probability: probs[0],
        });
        out.push(GoalMarketQuote {
            market,
            outcome: "under".to_string(),
            line,
            probability: probs[1],
        });
    }
    Some(out)
}

/// A piacokhoz tartozó tisztességes szorzók (fair odds), azonos sorrendben:
/// 1X2, O/U 2.5, BTTS.
pub fn fair_odds_for_markets(p: &GoalMarketProbabilities) -> Option<[f64; 7]> {
    let values = [
        p.home, p.draw, p.away, p.over25, p.under25, p.btts_yes, p.btts_no,
    ];
    values
        .iter()
        .map(|v| fair_odds(*v))
        .collect::<Option<Vec<_>>>()?
        .try_into()
        .ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn poisson_matches_known_values() {
        let p = poisson_pmf(1.0, 0).unwrap();
        assert!((p - (-1.0_f64).exp()).abs() < 1e-12);
        let p1 = poisson_pmf(2.0, 1).unwrap();
        assert!((p1 - 2.0 * (-2.0_f64).exp()).abs() < 1e-12);
        assert!(poisson_pmf(0.0, 1).is_none());
    }

    #[test]
    fn rho_zero_reproduces_independent_poisson() {
        let matrix = goal_matrix(1.4, 1.1, 0.0, 12).unwrap();
        let total: f64 = matrix.iter().flat_map(|r| r.iter()).sum();
        assert!((total - 1.0).abs() < 1e-9);
        let cell = matrix[1][1];
        let expected = poisson_pmf(1.4, 1).unwrap() * poisson_pmf(1.1, 1).unwrap();
        // A csonkolás miatt a normalize kis korrekciót ad — 1%-nál kisebb kell legyen.
        assert!((cell - expected).abs() / expected < 0.01);
    }

    #[test]
    fn dixon_coles_adjusts_only_low_score_cells() {
        assert_eq!(dixon_coles_tau(2, 2, 1.4, 1.1, -0.1), 1.0);
        assert!(dixon_coles_tau(0, 0, 1.4, 1.1, -0.1) > 1.0);
        assert!(dixon_coles_tau(1, 1, 1.4, 1.1, 0.1) < 1.0);
    }

    #[test]
    fn markets_sum_to_one_and_are_mutually_consistent() {
        let matrix = goal_matrix(1.5, 1.2, -0.08, 14).unwrap();
        let p = market_probabilities(&matrix).unwrap();
        assert!((p.home + p.draw + p.away - 1.0).abs() < 1e-9);
        assert!((p.over25 + p.under25 - 1.0).abs() < 1e-9);
        assert!((p.btts_yes + p.btts_no - 1.0).abs() < 1e-9);
        assert!(p.home > p.draw && p.home > p.away, "hazai favorit: {p:?}");
        let odds = fair_odds_for_markets(&p).unwrap();
        assert!(odds.iter().all(|v| *v > 1.0));
        assert!((odds[0] - 1.0 / p.home).abs() < 1e-9);
    }

    #[test]
    fn invalid_inputs_fail_closed() {
        assert!(goal_matrix(1.0, 1.0, 0.0, 2).is_none());
        assert!(goal_matrix(-1.0, 1.0, 0.0, 10).is_none());
        assert!(market_probabilities(&[]).is_none());
    }

    #[test]
    fn all_markets_sum_to_one_and_are_consistent() {
        let matrix = goal_matrix(1.5, 1.2, -0.08, 14).unwrap();
        let all = all_market_probabilities(&matrix).unwrap();
        let base = market_probabilities(&matrix).unwrap();

        // piaconként (és OU vonalanként) összeg = 1
        let mut groups: std::collections::HashMap<(String, u64), f64> =
            std::collections::HashMap::new();
        for q in &all {
            *groups
                .entry((q.market.to_string(), q.line.to_bits()))
                .or_default() += q.probability;
        }
        for ((market, line), sum) in &groups {
            // A kétesély három kombinációja nem particionál (minden kimenetel
            // két kombinációban szerepel), ezért ott az összeg 2.
            let expected = if market == "dc" { 2.0 } else { 1.0 };
            assert!((sum - expected).abs() < 1e-9, "{market} line={line}: {sum}");
        }

        let get = |market: &str, outcome: &str, line: f64| -> f64 {
            all.iter()
                .find(|q| {
                    q.market == market && q.outcome == outcome && (q.line - line).abs() < 1e-9
                })
                .unwrap_or_else(|| panic!("hiányzó {market}/{outcome}/{line}"))
                .probability
        };
        assert!((get("1x2", "home", 0.0) - base.home).abs() < 1e-12);
        assert!((get("btts", "yes", 0.0) - base.btts_yes).abs() < 1e-12);
        assert!((get("ou", "over", 2.5) - base.over25).abs() < 1e-12);
        assert!((get("dc", "home_draw", 0.0) - (base.home + base.draw)).abs() < 1e-12);
        assert!(
            (get("dc", "home_away", 0.0)
                + get("dc", "draw_away", 0.0)
                + get("dc", "home_draw", 0.0)
                - 2.0)
                .abs()
                < 1e-9
        );
        assert!((get("dnb", "home", 0.0) + get("dnb", "away", 0.0) - 1.0).abs() < 1e-9);
        assert!(
            (get("home_clean_sheet", "yes", 0.0) + get("home_clean_sheet", "no", 0.0) - 1.0).abs()
                < 1e-9
        );
        assert!(
            (get("away_clean_sheet", "yes", 0.0) + get("away_clean_sheet", "no", 0.0) - 1.0).abs()
                < 1e-9
        );
        assert!((get("odd_even", "odd", 0.0) + get("odd_even", "even", 0.0) - 1.0).abs() < 1e-9);
        // a nagyobb vonal kevesebb "over" esélyt ad
        assert!(get("ou", "over", 0.5) >= get("ou", "over", 1.5));
        assert!(get("ou", "over", 1.5) >= get("ou", "over", 2.5));
        assert!(get("ou", "over", 2.5) >= get("ou", "over", 3.5));
        assert!(get("ou", "over", 3.5) >= get("ou", "over", 4.5));
        // pontos eredmény: 10 cella + other, összeg 1
        assert_eq!(all.iter().filter(|q| q.market == "exact_score").count(), 11);
        let scores: Vec<_> = all.iter().filter(|q| q.market == "exact_score").collect();
        let other = scores
            .iter()
            .find(|q| q.outcome == "other")
            .unwrap()
            .probability;
        let covered: f64 = scores
            .iter()
            .filter(|q| q.outcome != "other")
            .map(|q| q.probability)
            .sum();
        assert!((covered + other - 1.0).abs() < 1e-9);
        assert!(covered > 0.0);
        let mut unique = std::collections::HashSet::new();
        for q in &scores {
            assert!(
                unique.insert(q.outcome.clone()),
                "duplikált kimenetel: {}",
                q.outcome
            );
            assert!(q.probability >= 0.0);
        }
    }

    #[test]
    fn poisson_over_under_sums_to_one_and_decreases_with_line() {
        let (over, under) = poisson_over_under(2.6, 2.5).unwrap();
        assert!((over + under - 1.0).abs() < 1e-12);
        assert!(over > 0.0 && over < 1.0);
        let (over_low, _) = poisson_over_under(2.6, 1.5).unwrap();
        let (over_high, _) = poisson_over_under(2.6, 3.5).unwrap();
        assert!(over_low > over && over > over_high);
        assert!(poisson_over_under(0.0, 2.5).is_none());
        assert!(poisson_over_under(2.0, 0.0).is_none());
    }

    #[test]
    fn count_market_quotes_cover_all_lines_and_sum_to_one() {
        let quotes = count_market_quotes("cards", 4.2, &[3.5, 4.5, 5.5]).unwrap();
        assert_eq!(quotes.len(), 6);
        for line in [3.5, 4.5, 5.5] {
            let over = quotes
                .iter()
                .find(|q| q.outcome == "over" && (q.line - line).abs() < 1e-9)
                .unwrap();
            let under = quotes
                .iter()
                .find(|q| q.outcome == "under" && (q.line - line).abs() < 1e-9)
                .unwrap();
            assert!((over.probability + under.probability - 1.0).abs() < 1e-12);
            assert!(over.probability > 0.0 && under.probability > 0.0);
        }
        assert!(count_market_quotes("corners", 9.5, &[]).is_none());
    }

    #[test]
    fn all_markets_reject_invalid_matrix() {
        assert!(all_market_probabilities(&[]).is_none());
        assert!(all_market_probabilities(&[vec![0.5], vec![0.5]]).is_none());
    }
}
