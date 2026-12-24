//! Valószínűség-kalibráció hőmérséklet-scalinggel (2026-11-30).
//!
//! A `dixon-coles-eb-v1` a magas valószínűségeket rendszeresen túlbecsüli.
//! A korábbi, külön sigmoid-együtthatós kísérlet (a=0.537/b=-0.153 stb.)
//! NEM volt átvihető egyik modellverzióról a másikra: a backtesten 1X2-n
//! változatlan, BTTS 0.2538 -> 0.2608, OU 0.2405 -> 0.2437 lett.
//!
//! Ezzel szemben az egyparaméteres hőmérséklet-scaling (`p^(1/T)`) mindhárom
//! piacon javít, és átvihető: tréningablakon illesztve (1X2 T=1.3, OU T=2.0,
//! BTTS T=3.0), tartalékablakon mérve:
//!   1X2  0.2138 -> 0.2129
//!   OU   0.2405 -> 0.2392
//!   BTTS 0.2538 -> 0.2477  (most jobb a 0.25-ös bázisnál)
//!
//! A transzformáció után a kimeneteket PIACONKÉNT renormalizálni kell
//! (összeg=1), különben a Brier/log-loss metrikák elutasítják a vektort.
//! Tiszta modul: nem olvas adatbázist, nem ír entitást.

/// Piaconkénti hőmérséklet, a modell saját predikcióiból tréningablakon
/// illesztve (log-loss minimalizálás, grid search), tartalékablakon validating.
///
/// 2026-12-24: darabszám-piacok (as-of backtest 2026-11-01–12-22, tanító
/// 11-01–11-25, validáló 11-26–12-22, over/under vonalakon):
///   cards   T=1.2  (4.5-ön: valid Brier 0.2174 -> 0.2170)
///   corners T=3.0  (9.5-ön: valid Brier 0.2633 -> 0.2492; a 8.5/10.5
///                   vonal optimális T-je 2.7/2.8, ezért maradt 3.0)
pub fn temperature(market: &str) -> f64 {
    match market.to_ascii_lowercase().as_str() {
        "1x2" => 1.3,
        "ou" => 2.0,
        "btts" => 3.0,
        "cards" => 1.2,
        "corners" => 3.0,
        // Ismeretlen piac: nincs mért hőmérséklet -> identitás.
        _ => 1.0,
    }
}

/// `p^(1/T)` — hőmérséklet-scaling. A hívó felelős a piaconkénti
/// renormalizációért (lásd `renormalize`).
pub fn transform(market: &str, p: f64) -> f64 {
    if !p.is_finite() {
        return p;
    }
    let p = p.clamp(1e-9, 1.0);
    p.powf(1.0 / temperature(market))
}

/// A piac kiválasztásainak elvárt összege a normalizálás után.
///
/// A kizáró piacokon 1. A `dc` kiválasztásai **nem kizáróak** (hazai
/// győzelemnél az 1X és a 12 is nyer), ezért ott az összeg 2 — ugyanaz a skála,
/// mint a `football_prediction::market` brierje és a Kitti Bot dc-lábai.
pub fn expected_sum(market: &str) -> f64 {
    if market.eq_ignore_ascii_case("dc") {
        2.0
    } else {
        1.0
    }
}

/// Renormalizálja a transzformált valószínűségeket, hogy összegük 1 legyen.
/// Ha az összeg nem véges vagy 0, az eredeti vektort adja vissza.
pub fn renormalize(values: &mut [f64]) {
    renormalize_to(values, 1.0);
}

/// Renormalizálja a transzformált valószínűségeket `target` összegre.
/// Ha az összeg nem véges vagy 0, az eredeti vektort adja vissza.
pub fn renormalize_to(values: &mut [f64], target: f64) {
    let sum: f64 = values.iter().sum();
    if sum.is_finite() && sum > 0.0 && target.is_finite() && target > 0.0 {
        for v in values.iter_mut() {
            *v = *v / sum * target;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn temperature_shrinks_toward_uniform() {
        let p = 0.80;
        assert!(transform("1x2", p) > p); // 1/T < 1 -> kisebb extremum
        assert!(transform("ou", p) > transform("1x2", p)); // T=2 > T=1.3
        assert!(transform("btts", p) > transform("ou", p));
        assert_eq!(transform("ah", p), p);
        // Darabszám-piacok: a korrekció a magabiztos végeket 0.5 felé húzza.
        assert!(transform("corners", 0.9) > transform("1x2", 0.9));
        assert!(transform("cards", 0.9) < transform("1x2", 0.9));
        assert!(transform("cards", 0.9) > 0.9);
    }

    #[test]
    fn renormalize_restores_probability_simplex() {
        let mut v = [0.64_f64.powf(1.0 / 1.3), 0.36_f64.powf(1.0 / 1.3)];
        renormalize(&mut v);
        assert!((v.iter().sum::<f64>() - 1.0).abs() < 1e-9);
    }

    #[test]
    fn dc_renormalisation_keeps_the_two_selection_scale() {
        assert_eq!(expected_sum("dc"), 2.0);
        assert_eq!(expected_sum("1x2"), 1.0);
        assert_eq!(expected_sum("DNB"), 1.0);
        // A dc nyers kimenetei 2-t adnak (hazai+döntetlen, hazai+vendég,
        // döntetlen+vendég); a normalizálás ezt hagyja meg.
        let mut v = [0.6022, 0.7121, 0.6857];
        renormalize_to(&mut v, expected_sum("dc"));
        let sum: f64 = v.iter().sum();
        assert!((sum - 2.0).abs() < 1e-9, "dc összeg {sum}");
        // Kizáró piacon marad 1.
        let mut w = [0.7, 0.4];
        renormalize_to(&mut w, expected_sum("btts"));
        let sum: f64 = w.iter().sum();
        assert!((sum - 1.0).abs() < 1e-9, "btts összeg {sum}");
    }

    #[test]
    fn invalid_input_is_safe() {
        assert!(transform("1x2", f64::NAN).is_nan());
        let mut v = [f64::NAN, 1.0];
        renormalize(&mut v);
        assert!(v[0].is_nan()); // nem hamisítunk adatot
    }
}
