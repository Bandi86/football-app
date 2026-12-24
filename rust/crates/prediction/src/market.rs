//! A mért piacok kanonikus kimenetei és elszámolása (2026-12-21, E1).
//!
//! Egy helyen tartja, milyen sorrendben kell a valószínűségeket mérni, és mit
//! jelent egy kimenetel a 90 perces állásból. A Kitti Bot `settle_leg`
//! szabályával egyezik (`rust/crates/kittybot/src/math.rs`), hogy a mérés és a
//! szelvény ne mondjon ellentétet.
//!
//! Tiszta modul: nem olvas adatbázist és nem ír entitást.

/// A mérésben szereplő piacok: a Kitti Bot piac-készlete, a sárgalap és a
/// szöglet (2026-12-23), valamint a pontos eredmény (dinamikus
/// kimenetel-készlet: top 10 + other, ezért külön címkés mérési út).
pub const MEASURED_MARKETS: &[&str] = &[
    "1x2",
    "ou",
    "btts",
    "dc",
    "dnb",
    "odd_even",
    "home_clean_sheet",
    "away_clean_sheet",
    "cards",
    "corners",
    "exact_score",
];

/// A piac kimenetelei kanonikus sorrendben. `None`: nem mért piac.
pub fn canonical_outcomes(market: &str) -> Option<&'static [&'static str]> {
    Some(match market {
        "1x2" => &["home", "draw", "away"],
        "ou" => &["over", "under"],
        "btts" => &["yes", "no"],
        "dc" => &["home_draw", "home_away", "draw_away"],
        "dnb" => &["home", "away"],
        "odd_even" => &["odd", "even"],
        "home_clean_sheet" | "away_clean_sheet" => &["yes", "no"],
        "cards" | "corners" => &["over", "under"],
        _ => return None,
    })
}

/// Teljesült-e a kimenetel a 90 perces állásból.
///
/// `None`: ismeretlen piac/kimenetel, vagy a gólszám-vonal pont egyenlő a
/// végösszeggel (ilyenkor a tét visszajár, nincs mérhető kimenetel).
pub fn settled(market: &str, outcome: &str, line: f64, home_ft: i16, away_ft: i16) -> Option<bool> {
    let total = home_ft.wrapping_add(away_ft);
    Some(match market {
        "1x2" => match outcome {
            "home" => home_ft > away_ft,
            "draw" => home_ft == away_ft,
            "away" => home_ft < away_ft,
            _ => return None,
        },
        "ou" => {
            if f64::from(total) == line {
                return None;
            }
            match outcome {
                "over" => f64::from(total) > line,
                "under" => f64::from(total) < line,
                _ => return None,
            }
        }
        "btts" => match outcome {
            "yes" => home_ft > 0 && away_ft > 0,
            "no" => home_ft == 0 || away_ft == 0,
            _ => return None,
        },
        "dc" => match outcome {
            "home_draw" => home_ft >= away_ft,
            "draw_away" => home_ft <= away_ft,
            "home_away" => home_ft != away_ft,
            _ => return None,
        },
        // DNB (draw no bet): döntetlen esetén a tét visszajár, nincs
        // győztes kimenetel — `None` (void), nem mindkét oldal vesztesége.
        "dnb" => {
            if home_ft == away_ft {
                return None;
            }
            match outcome {
                "home" => home_ft > away_ft,
                "away" => home_ft < away_ft,
                _ => return None,
            }
        }
        "home_clean_sheet" => match outcome {
            "yes" => away_ft == 0,
            "no" => away_ft > 0,
            _ => return None,
        },
        "away_clean_sheet" => match outcome {
            "yes" => home_ft == 0,
            "no" => home_ft > 0,
            _ => return None,
        },
        "odd_even" => match outcome {
            "odd" => total % 2 != 0,
            "even" => total % 2 == 0,
            _ => return None,
        },
        _ => return None,
    })
}

/// Darabszám-piac (sárgalap, szöglet) kimenetele a teljes darabszámból.
/// `None`: ismeretlen piac/kimenetel, negatív darabszám, vagy a vonal pont
/// egyenlő a végösszeggel (fél egész vonalnál ez nem fordul elő).
pub fn settled_count(market: &str, outcome: &str, line: f64, total: i32) -> Option<bool> {
    if !matches!(market, "cards" | "corners") || !line.is_finite() || total < 0 {
        return None;
    }
    let total = f64::from(total);
    if (total - line).abs() < 1e-9 {
        return None;
    }
    match outcome {
        "over" => Some(total > line),
        "under" => Some(total < line),
        _ => None,
    }
}

/// Címkés (dinamikus kimenetel-készletű) piac Brier-pontszáma, például a
/// pontos eredmény (top 10 + other): a kimenetelek átlagos négyzetes hibája.
/// `None`: hiányos vagy érvénytelen vektor, vagy a valódi címke nincs a
/// kimenetelek között.
pub fn labeled_brier(probabilities: &[f64], labels: &[String], actual: &str) -> Option<f64> {
    if probabilities.len() != labels.len() || probabilities.is_empty() {
        return None;
    }
    if !labels.iter().any(|label| label == actual) {
        return None;
    }
    if probabilities
        .iter()
        .any(|p| !p.is_finite() || *p < 0.0 || *p > 1.0)
    {
        return None;
    }
    let sum: f64 = labels
        .iter()
        .zip(probabilities)
        .map(|(label, p)| {
            let y = if label == actual { 1.0 } else { 0.0 };
            (p - y) * (p - y)
        })
        .sum();
    Some(sum / probabilities.len() as f64)
}

/// Címkés piac log-loss-a: `-ln(p_actual)`.
pub fn labeled_log_loss(probabilities: &[f64], labels: &[String], actual: &str) -> Option<f64> {
    if probabilities.len() != labels.len() || probabilities.is_empty() {
        return None;
    }
    let index = labels.iter().position(|label| label == actual)?;
    let p = probabilities[index];
    if !p.is_finite() || p <= 0.0 || p >= 1.0 {
        return None;
    }
    Some(-p.ln())
}

/// A címkés piac „nincs információ” bázis-Brierje `outcomes` kimenetelre
/// (egyenletes 1/k valószínűségek).
pub fn labeled_baseline_brier(outcomes: usize) -> Option<f64> {
    if outcomes == 0 {
        return None;
    }
    let k = outcomes as f64;
    let p = 1.0 / k;
    let sum = (p - 1.0) * (p - 1.0) + (k - 1.0) * p * p;
    Some(sum / k)
}

/// A lejátszott kimenetel indexe a kanonikus sorrendben.
pub fn settled_index(market: &str, line: f64, home_ft: i16, away_ft: i16) -> Option<usize> {
    let outcomes = canonical_outcomes(market)?;
    outcomes
        .iter()
        .position(|outcome| settled(market, outcome, line, home_ft, away_ft) == Some(true))
}

/// Mely kiválasztások teljesültek a 90 perces állásból, kanonikus sorrendben.
///
/// A kizáró piacokon pontosan egy igaz elem van. A `dc` kiválasztásai nem
/// kizáróak: minden meccsen **kettő** teljesül (hazai győzelemnél 1X és 12).
/// Ezért a mérés nem indexszel, hanem ezzel a vektorral pontoz, különben a dc
/// Brier nem a Kitti Bot lábainak pontosságát mérné.
pub fn outcomes_true(market: &str, line: f64, home_ft: i16, away_ft: i16) -> Option<Vec<bool>> {
    let outcomes = canonical_outcomes(market)?;
    let flags: Vec<bool> = outcomes
        .iter()
        .map(|outcome| settled(market, outcome, line, home_ft, away_ft))
        .collect::<Option<Vec<bool>>>()?;
    flags.iter().any(|t| *t).then_some(flags)
}

/// Egy megfigyelés Brier-pontszáma a piac kimeneteleire.
///
/// A kizáró piacokon a többosztályos Brier (`metrics::brier`, osztva a
/// kimenetelek számával). A `dc` kimenetelei **nem kizáróak** (a három
/// kiválasztás valószínűsége 2-t ad), ezért ott a három kiválasztás bináris
/// Brier-jének átlaga számít — ez a Kitti Bot dc-lábainak pontossága.
///
/// `truth`: a `outcomes_true` vektora. A `dc`-nél két elem igaz, ezért index
/// helyett vektor kell — különben a második nyertes kiválasztást nullának
/// hinné a pontszám (2026-12-21: emiatt lett 0.32 a piac dc Brierje).
pub fn brier(market: &str, probabilities: &[f64], truth: &[bool]) -> Option<f64> {
    let outcomes = canonical_outcomes(market)?;
    if probabilities.len() != outcomes.len()
        || truth.len() != probabilities.len()
        || probabilities
            .iter()
            .any(|p| !p.is_finite() || *p < 0.0 || *p > 1.0)
    {
        return None;
    }
    if market == "dc" {
        let sum: f64 = probabilities
            .iter()
            .zip(truth)
            .map(|(p, t)| {
                let y = if *t { 1.0 } else { 0.0 };
                (p - y) * (p - y)
            })
            .sum();
        return Some(sum / probabilities.len() as f64);
    }
    let actual = truth.iter().position(|t| *t)?;
    crate::metrics::brier(probabilities, actual, Some(probabilities.len() as f64))
}

/// Egy megfigyelés log-loss pontszáma a piac kimeneteleire.
///
/// A kizáró piacokon a szokásos `metrics::log_loss` (a valószínűségek összege
/// 1). A `dc` kiválasztásainak összege 2, ezért ott a három kiválasztás
/// **bináris** log-lossának átlaga számít (mint a Brier), különben a nyers
/// `-ln(p)` félrevezetően kicsi lenne.
pub fn log_loss(market: &str, probabilities: &[f64], truth: &[bool]) -> Option<f64> {
    let expected = canonical_outcomes(market)?.len();
    if probabilities.len() != expected || truth.len() != expected {
        return None;
    }
    if market != "dc" {
        let actual = truth.iter().position(|t| *t)?;
        return crate::metrics::log_loss(probabilities, actual);
    }
    let mut sum = 0.0;
    for (p, t) in probabilities.iter().zip(truth) {
        if !p.is_finite() || *p <= 0.0 || *p >= 1.0 {
            return None;
        }
        sum += if *t { -p.ln() } else { -(1.0 - p).ln() };
    }
    Some(sum / probabilities.len() as f64)
}

/// Találat-e a legvalószínűbb kiválasztás.
///
/// A kizáró piacokon a szokásos top-1: a legvalószínűbb kimenetel jött be.
/// A `dc`-nél a legvalószínűbb **kiválasztás** nyer-e — ez a tipp találata,
/// nem az egyetlen igaz kiválasztás indexe (a dc-nél ketten nyernek).
pub fn top1_hit(market: &str, probabilities: &[f64], truth: &[bool]) -> bool {
    if probabilities.len() != truth.len() || probabilities.is_empty() {
        return false;
    }
    let mut best = 0usize;
    for (i, p) in probabilities.iter().enumerate() {
        if *p > probabilities[best] {
            best = i;
        }
    }
    if market == "dc" {
        return truth[best];
    }
    match truth.iter().position(|t| *t) {
        Some(actual) => probabilities[actual] == probabilities[best],
        None => false,
    }
}

/// A piaci ár fair valószínűségei a méréshez, a piac kimeneteli sorrendjében.
///
/// A kizáró piacokon Shin-devig (`crate::margin`). A `dc` kiválasztásai nem
/// kizáróak: a három implied esély összege ~2, ezért a félösszeg a normáló.
/// Így a `dc` valószínűségei 2-t adnak — ugyanazon a skálán, mint a modell
/// `dc` sorai és a `brier("dc", ..)` kiválasztásonkénti bináris pontszáma.
/// Ha a kimenet-csoport nem teljes vagy az ár értelmezhetetlen, `None`
/// (nincs kitalált valószínűség).
pub fn fair_probabilities(market: &str, prices: &[f64]) -> Option<Vec<f64>> {
    if prices.len() != canonical_outcomes(market)?.len() {
        return None;
    }
    if market != "dc" {
        return crate::margin::shin_probabilities(prices);
    }
    if prices.iter().any(|p| !p.is_finite() || *p <= 1.0) {
        return None;
    }
    let implied: Vec<f64> = prices.iter().map(|p| 1.0 / p).collect();
    let denom = implied.iter().sum::<f64>() / 2.0;
    if !denom.is_finite() || denom <= 0.0 {
        return None;
    }
    let probabilities: Vec<f64> = implied.iter().map(|i| i / denom).collect();
    if probabilities
        .iter()
        .any(|p| !p.is_finite() || *p <= 0.0 || *p > 1.0)
    {
        return None;
    }
    Some(probabilities)
}

/// Log-lineáris keverés: a modell és a piac valószínűségeinek geometriai
/// átlaga `model_weight` súllyal (`0` = csak piac, `1` = csak modell), majd a
/// piac skálájára normálva (kizáró piacon összeg 1, a dc-nél összeg 2).
/// `None`: hiányos vagy érvénytelen vektor.
pub fn blend_log_linear(
    market: &str,
    model: &[f64],
    market_probs: &[f64],
    model_weight: f64,
) -> Option<Vec<f64>> {
    let expected = canonical_outcomes(market)?.len();
    if model.len() != expected
        || market_probs.len() != expected
        || !model_weight.is_finite()
        || !(0.0..=1.0).contains(&model_weight)
    {
        return None;
    }
    let valid = |p: f64| p.is_finite() && p > 0.0 && p <= 1.0;
    if !model.iter().all(|p| valid(*p)) || !market_probs.iter().all(|p| valid(*p)) {
        return None;
    }
    let model_sum: f64 = model.iter().sum();
    let market_sum: f64 = market_probs.iter().sum();
    if model_sum <= 0.0 || market_sum <= 0.0 {
        return None;
    }
    let mut blended: Vec<f64> = model
        .iter()
        .zip(market_probs)
        .map(|(m, k)| {
            let pm = (m / model_sum).clamp(1e-9, 1.0);
            let pk = (k / market_sum).clamp(1e-9, 1.0);
            (model_weight * pm.ln() + (1.0 - model_weight) * pk.ln()).exp()
        })
        .collect();
    let sum: f64 = blended.iter().sum();
    if !sum.is_finite() || sum <= 0.0 {
        return None;
    }
    let target = crate::calibration::expected_sum(market);
    for p in &mut blended {
        *p = (*p / sum * target).clamp(1e-9, 1.0);
    }
    Some(blended)
}

/// Bázis („nincs információ”) valószínűségek a piachoz.
///
/// Kizáró piacokon egyenletes eloszlás; a `dc`-nél kiválasztásonként 0.5,
/// mert a bináris Brier bázisa így 0.25.
pub fn baseline_probabilities(market: &str, outcomes: usize) -> Option<Vec<f64>> {
    if outcomes == 0 || canonical_outcomes(market)?.len() != outcomes {
        return None;
    }
    let p = if market == "dc" {
        0.5
    } else {
        1.0 / outcomes as f64
    };
    Some(vec![p; outcomes])
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn blend_moves_toward_the_market_and_keeps_the_scale() {
        let model = [0.7, 0.2, 0.1];
        let market = [0.5, 0.3, 0.2];
        let mixed = blend_log_linear("1x2", &model, &market, 0.5).unwrap();
        let sum: f64 = mixed.iter().sum();
        assert!((sum - 1.0).abs() < 1e-12);
        assert!(mixed[0] < model[0] && mixed[0] > market[0]);
        // Súly 1: a modell, súly 0: a piac.
        let only_model = blend_log_linear("1x2", &model, &market, 1.0).unwrap();
        for (a, b) in only_model.iter().zip(&model) {
            assert!((a - b).abs() < 1e-9);
        }
        let only_market = blend_log_linear("1x2", &model, &market, 0.0).unwrap();
        for (a, b) in only_market.iter().zip(&market) {
            assert!((a - b).abs() < 1e-9);
        }
        // A dc skálája 2 marad.
        let dc = blend_log_linear("dc", &[0.7, 0.8, 0.5], &[0.6, 0.7, 0.6], 0.5).unwrap();
        let dc_sum: f64 = dc.iter().sum();
        assert!((dc_sum - 2.0).abs() < 1e-9, "dc összeg {dc_sum}");
        assert!(blend_log_linear("1x2", &model, &market, 1.5).is_none());
        assert!(blend_log_linear("1x2", &[0.7, 0.3], &market, 0.5).is_none());
    }

    #[test]
    fn measured_markets_have_canonical_outcomes() {
        assert_eq!(MEASURED_MARKETS.len(), 11);
        for market in MEASURED_MARKETS {
            if *market == "exact_score" {
                // Dinamikus kimenetel-készlet: címkés mérési út.
                assert!(canonical_outcomes(market).is_none());
                continue;
            }
            let outcomes = canonical_outcomes(market).expect("mért piac kimenetelei");
            assert!(!outcomes.is_empty(), "{market}");
            assert!(baseline_probabilities(market, outcomes.len()).is_some());
        }
        assert!(canonical_outcomes("ismeretlen").is_none());
    }

    #[test]
    fn count_markets_settle_on_the_line_and_brier_works() {
        assert_eq!(settled_count("cards", "over", 4.5, 5), Some(true));
        assert_eq!(settled_count("cards", "under", 4.5, 5), Some(false));
        assert_eq!(settled_count("corners", "under", 9.5, 9), Some(true));
        assert_eq!(settled_count("cards", "over", 4.0, 4), None);
        assert_eq!(settled_count("1x2", "over", 4.5, 5), None);
        let p = [0.7, 0.3];
        let expected = ((0.7_f64 - 1.0).powi(2) + 0.3_f64.powi(2)) / 2.0;
        assert!((brier("cards", &p, &[true, false]).unwrap() - expected).abs() < 1e-12);
    }

    #[test]
    fn labeled_metrics_score_the_exact_score_distribution() {
        let labels = vec!["1-0".to_owned(), "2-1".to_owned(), "other".to_owned()];
        let probs = [0.2, 0.1, 0.7];
        let b = labeled_brier(&probs, &labels, "1-0").unwrap();
        let expected = ((0.2_f64 - 1.0).powi(2) + 0.1_f64.powi(2) + 0.7_f64.powi(2)) / 3.0;
        assert!((b - expected).abs() < 1e-12);
        assert!((labeled_log_loss(&probs, &labels, "other").unwrap() + 0.7_f64.ln()).abs() < 1e-12);
        // A valódi eredmény nincs a kimenetelek között: nincs pontszám.
        assert!(labeled_brier(&probs, &labels, "3-3").is_none());
        // A bázis egyenletes: 3 kimenetelre (1/3 - 1)^2 + 2/9 osztva 3-mal = 2/9.
        assert!((labeled_baseline_brier(3).unwrap() - 2.0 / 9.0).abs() < 1e-12);
    }

    #[test]
    fn dc_settles_like_the_kitty_bot() {
        // 1:1 — hazai vagy döntetlen, illetve döntetlen vagy vendég.
        assert_eq!(settled("dc", "home_draw", 0.0, 1, 1), Some(true));
        assert_eq!(settled("dc", "draw_away", 0.0, 1, 1), Some(true));
        assert_eq!(settled("dc", "home_away", 0.0, 1, 1), Some(false));
        // 2:0 — hazai győzelem.
        assert_eq!(settled("dc", "home_draw", 0.0, 2, 0), Some(true));
        assert_eq!(settled("dc", "home_away", 0.0, 2, 0), Some(true));
        assert_eq!(settled("dc", "draw_away", 0.0, 2, 0), Some(false));
        // 0:3 — vendég győzelem.
        assert_eq!(settled("dc", "draw_away", 0.0, 0, 3), Some(true));
        assert_eq!(settled("dc", "home_away", 0.0, 0, 3), Some(true));
        assert_eq!(settled("dc", "home_draw", 0.0, 0, 3), Some(false));
    }

    #[test]
    fn dnb_and_clean_sheets_settle_like_the_kitty_bot() {
        assert_eq!(settled("dnb", "home", 0.0, 2, 1), Some(true));
        assert_eq!(settled("dnb", "away", 0.0, 2, 1), Some(false));
        // DNB döntetlen: void (tét vissza), nem vesztes mindkét oldalon.
        assert_eq!(settled("dnb", "home", 0.0, 1, 1), None);
        assert_eq!(settled("dnb", "away", 0.0, 1, 1), None);
        assert_eq!(outcomes_true("dnb", 0.0, 1, 1), None);

        assert_eq!(settled("home_clean_sheet", "yes", 0.0, 1, 0), Some(true));
        assert_eq!(settled("home_clean_sheet", "no", 0.0, 1, 1), Some(true));
        assert_eq!(settled("away_clean_sheet", "yes", 0.0, 0, 0), Some(true));
        assert_eq!(settled("away_clean_sheet", "no", 0.0, 2, 1), Some(true));
        assert_eq!(settled("away_clean_sheet", "yes", 0.0, 2, 1), Some(false));
    }

    #[test]
    fn odd_even_counts_the_total() {
        assert_eq!(settled("odd_even", "odd", 0.0, 1, 0), Some(true));
        assert_eq!(settled("odd_even", "even", 0.0, 1, 0), Some(false));
        assert_eq!(settled("odd_even", "even", 0.0, 2, 0), Some(true));
        assert_eq!(settled("odd_even", "even", 0.0, 0, 0), Some(true));
    }

    #[test]
    fn ou_push_has_no_settled_outcome() {
        assert_eq!(settled("ou", "over", 2.0, 1, 1), None);
        assert_eq!(settled("ou", "over", 2.5, 1, 1), Some(false));
        assert_eq!(settled("ou", "under", 2.5, 1, 1), Some(true));
        assert_eq!(settled_index("ou", 2.0, 1, 1), None);
    }

    #[test]
    fn unknown_outcome_is_not_silently_false() {
        assert_eq!(settled("dc", "ismeretlen", 0.0, 1, 1), None);
        assert_eq!(settled("odd_even", "mind", 0.0, 1, 1), None);
        assert_eq!(settled_index("1x2", 0.0, 2, 1), Some(0));
        assert_eq!(settled_index("1x2", 0.0, 1, 1), Some(1));
        assert_eq!(settled_index("1x2", 0.0, 0, 1), Some(2));
    }

    #[test]
    fn dc_log_loss_is_the_mean_of_binary_scores() {
        let p = [0.6, 0.7, 0.5];
        let expected = ((-0.6_f64.ln()) + (-0.7_f64.ln()) + (-0.5_f64.ln())) / 3.0;
        let ll = log_loss("dc", &p, &[true, true, false]).expect("dc log-loss");
        assert!((ll - expected).abs() < 1e-12, "{ll} != {expected}");
        // Kizáró piac: a szokásos log-loss (összeg 1).
        let btts = log_loss("btts", &[0.6, 0.4], &[true, false]).expect("btts log-loss");
        assert!((btts - (-0.6_f64.ln())).abs() < 1e-12);
        // Hiányos vagy érvénytelen vektor: nincs érték.
        assert!(log_loss("dc", &[0.6, 0.7], &[true, true]).is_none());
        assert!(log_loss("dc", &[0.6, 0.7, 1.0], &[true, true, true]).is_none());
    }

    #[test]
    fn top1_hit_counts_the_most_likely_selection() {
        // 1x2: a hazai a legvalószínűbb, hazai győzelem → találat.
        assert!(top1_hit("1x2", &[0.5, 0.3, 0.2], &[true, false, false]));
        assert!(!top1_hit("1x2", &[0.5, 0.3, 0.2], &[false, true, false]));
        // dc: hazai győzelemnél az 1X és a 12 is nyer, a legvalószínűbb
        // kiválasztás találata számít.
        assert!(top1_hit("dc", &[0.5, 0.7, 0.3], &[true, true, false]));
        assert!(!top1_hit("dc", &[0.7, 0.5, 0.3], &[false, true, true]));
    }

    #[test]
    fn dc_brier_is_the_mean_of_binary_scores() {
        // A dc kiválasztások összege 2, ezért nem a többosztályos Brier.
        // Hazai győzelemnél az 1X és a 12 is nyer: két igaz kiválasztás.
        let p = [0.7, 0.55, 0.45];
        let expected = (0.3_f64.powi(2) + 0.45_f64.powi(2) + 0.45_f64.powi(2)) / 3.0;
        let b = brier("dc", &p, &[true, true, false]).expect("dc brier");
        assert!((b - expected).abs() < 1e-12, "{b} != {expected}");
        // A bázis 0.5 kiválasztásonként: minden megfigyelésre pontosan 0.25,
        // akár két kiválasztás nyer.
        let base = baseline_probabilities("dc", 3).expect("dc bázis");
        for truth in [
            [true, false, false],
            [true, true, false],
            [true, false, true],
            [false, true, true],
        ] {
            assert!((brier("dc", &base, &truth).unwrap() - 0.25).abs() < 1e-12);
        }
    }

    #[test]
    fn dc_truth_marks_the_two_winning_selections() {
        // 2:0 — hazai győzelem: 1X és 12.
        assert_eq!(
            outcomes_true("dc", 0.0, 2, 0),
            Some(vec![true, true, false])
        );
        // 1:1 — döntetlen: 1X és 2X.
        assert_eq!(
            outcomes_true("dc", 0.0, 1, 1),
            Some(vec![true, false, true])
        );
        // 0:3 — vendég győzelem: 12 és 2X.
        assert_eq!(
            outcomes_true("dc", 0.0, 0, 3),
            Some(vec![false, true, true])
        );
        // A kizáró piacon pontosan egy igaz.
        assert_eq!(
            outcomes_true("1x2", 0.0, 0, 3),
            Some(vec![false, false, true])
        );
        // Tolódás: nincs mérhető kimenetel.
        assert_eq!(outcomes_true("ou", 2.0, 1, 1), None);
    }

    #[test]
    fn dc_market_prices_are_normalised_to_two_selections() {
        // 1.32 / 1.30 / 1.35 → a három kiválasztás fair esélye 2-t ad, mert a
        // dc kiválasztásai nem kizáróak (mint a modell dc sorai).
        let p = fair_probabilities("dc", &[1.32, 1.30, 1.35]).expect("dc fair");
        assert_eq!(p.len(), 3);
        let sum: f64 = p.iter().sum();
        assert!((sum - 2.0).abs() < 1e-12, "dc összeg {sum}");
        // A legkisebb szorzó a legvalószínűbb kiválasztás.
        assert!(p[1] > p[0] && p[0] > p[2]);
        // Ugyanaz a három ár fordított sorrendben ugyanazt adja.
        let reordered = fair_probabilities("dc", &[1.30, 1.32, 1.35]).expect("dc fair");
        let total: f64 = reordered.iter().sum();
        assert!((total - 2.0).abs() < 1e-12, "dc összeg {total}");
    }

    #[test]
    fn incomplete_or_unpriced_group_has_no_fair_probability() {
        // Két ár a dc-hez nem elég, a 1x2-höz kettő kevés.
        assert!(fair_probabilities("dc", &[1.32, 1.30]).is_none());
        assert!(fair_probabilities("1x2", &[2.1, 3.4]).is_none());
        // Érvénytelen szorzó (1.0 alatt) nem ad valószínűséget.
        assert!(fair_probabilities("dc", &[0.9, 1.3, 1.35]).is_none());
        assert!(fair_probabilities("ou", &[0.0, 2.1]).is_none());
        // Ismeretlen piac.
        assert!(fair_probabilities("ismeretlen", &[1.9, 1.9]).is_none());
        // Teljes kizáró csoport: Shin, összeg 1.
        let p = fair_probabilities("btts", &[1.53, 2.19]).expect("btts fair");
        let sum: f64 = p.iter().sum();
        assert!((sum - 1.0).abs() < 1e-12, "btts összeg {sum}");
    }

    #[test]
    fn exclusive_markets_keep_the_multiclass_brier() {
        let p = [0.5, 0.3, 0.2];
        let expected = crate::metrics::brier(&p, 0, Some(3.0)).unwrap();
        assert_eq!(brier("1x2", &p, &[true, false, false]), Some(expected));
        // A dc-re épített vektor (összeg 2) a többosztályos metrikán elbukna.
        assert!(brier("dc", &[0.7, 0.55, 0.45], &[true, true, false]).is_some());
        assert!(crate::metrics::brier(&[0.7, 0.55, 0.45], 0, Some(3.0)).is_none());
    }
}
