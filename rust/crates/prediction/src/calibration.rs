//! Valószínűség-kalibráció a mért modell-viselkedéshez (2026-11-30).
//!
//! A `dixon-coles-eb-v1` a magas valószínűségeket rendszeresen túlbecsüli
//! (1X2: p=0.543 -> tény 0.485, p=0.644 -> 0.542; OU: p=0.740 -> 0.628;
//! BTTS: p=0.738 -> 0.565). A javítás `sigmoid(a*logit(p)+b)` alakú,
//! piaconkénti, a MÉRT pontokból illesztett (képtelen+egy pointos) transzformáció.
//!
//! Tiszta modul: nem olvas adatbázist, nem ír entitást. Ismeretlen piacra
//! identitást ad (nem talál ki torzítást). A bemenet klampolva, a kimenet [0,1].

/// Piaconkénti kalibrációs együtthatók: `sigmoid(a*logit(p)+b)`.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Calibration {
    pub a: f64,
    pub b: f64,
}

/// Mért együtthatók (2026-11-30, dixon-coles-eb-v1, n=993 lezárt meccs).
pub const ONE_X2_A: f64 = 0.5372;
pub const ONE_X2_B: f64 = -0.1534;
pub const OU_A: f64 = 1.0;
pub const OU_B: f64 = -0.518;
pub const BTTS_A: f64 = 1.0;
pub const BTTS_B: f64 = -0.7735;

pub fn for_market(market: &str) -> Calibration {
    let m = market.to_ascii_lowercase();
    match m.as_str() {
        "1x2" => Calibration {
            a: ONE_X2_A,
            b: ONE_X2_B,
        },
        "ou" => Calibration { a: OU_A, b: OU_B },
        "btts" => Calibration {
            a: BTTS_A,
            b: BTTS_B,
        },
        // Ismeretlen piac: nincs mért kalibráció -> identitás.
        _ => Calibration { a: 1.0, b: 0.0 },
    }
}

fn logit(p: f64) -> f64 {
    let p = p.clamp(1e-6, 1.0 - 1e-6);
    (p / (1.0 - p)).ln()
}

fn sigmoid(x: f64) -> f64 {
    1.0 / (1.0 + (-x).exp())
}

/// Kalibrált valószínűség. Nem véges bemenet -> változatlan; egyébként [1e-6, 1-1e-6].
pub fn calibrate(market: &str, p: f64) -> f64 {
    if !p.is_finite() {
        return p;
    }
    let p = p.clamp(0.0, 1.0);
    let c = for_market(market);
    sigmoid(c.a * logit(p) + c.b).clamp(1e-6, 1.0 - 1e-6)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn corrects_measured_overconfidence() {
        // A mérési pontok (2026-11-30): josolt -> tenyleges.
        assert!((calibrate("1x2", 0.543) - 0.485).abs() < 0.01);
        assert!((calibrate("1x2", 0.644) - 0.542).abs() < 0.01);
        assert!((calibrate("ou", 0.740) - 0.628).abs() < 0.01);
        assert!((calibrate("btts", 0.738) - 0.565).abs() < 0.01);
    }

    #[test]
    fn unknown_market_is_identity() {
        assert!((calibrate("ah", 0.60) - 0.60).abs() < 1e-9);
    }

    #[test]
    fn output_stays_in_unit_interval() {
        for p in [0.0, 0.01, 0.25, 0.5, 0.75, 0.99, 1.0] {
            for m in ["1x2", "ou", "btts", "ah"] {
                let out = calibrate(m, p);
                assert!(out > 0.0 && out < 1.0, "{m} {p} -> {out}");
            }
        }
        assert!(calibrate("1x2", f64::NAN).is_nan());
    }
}
