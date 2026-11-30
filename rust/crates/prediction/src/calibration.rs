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
pub fn temperature(market: &str) -> f64 {
    match market.to_ascii_lowercase().as_str() {
        "1x2" => 1.3,
        "ou" => 2.0,
        "btts" => 3.0,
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

/// Renormalizálja a transzformált valószínűségeket, hogy összegük 1 legyen.
/// Ha az összeg nem véges vagy 0, az eredeti vektort adja vissza.
pub fn renormalize(values: &mut [f64]) {
    let sum: f64 = values.iter().sum();
    if sum.is_finite() && sum > 0.0 {
        for v in values.iter_mut() {
            *v /= sum;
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
    }

    #[test]
    fn renormalize_restores_probability_simplex() {
        let mut v = [0.64_f64.powf(1.0 / 1.3), 0.36_f64.powf(1.0 / 1.3)];
        renormalize(&mut v);
        assert!((v.iter().sum::<f64>() - 1.0).abs() < 1e-9);
    }

    #[test]
    fn invalid_input_is_safe() {
        assert!(transform("1x2", f64::NAN).is_nan());
        let mut v = [f64::NAN, 1.0];
        renormalize(&mut v);
        assert!(v[0].is_nan()); // nem hamisítunk adatot
    }
}
