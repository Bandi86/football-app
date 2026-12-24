//! As-of paraméterillesztés a gólmodellhez (S198 / P1b).
//!
//! Empirikus-Bayes zsugorítás a ligaátlaghoz (`K = 4`), hazai/vendég bontással
//! és 365 napos ablakban 180 napos felezési idővel — a v1 aktív v4 modellje
//! szerint, de szigorúan a becslési időpont (`cutoff`) ELŐTTi meccsekből.
//!
//! Tiszta modul: nem olvas adatbázist, nem ír entitást. A bemenetet a hívó
//! (CLI/storage) as-of lekérdezéssel állítja elő.

use chrono::{DateTime, Utc};
use std::collections::HashMap;
use uuid::Uuid;

/// Egy lezárt meccs a becsléshez. A `kickoff_at` a look-ahead őrhöz kell.
/// Az `home_xg`/`away_xg` opcionális: ahol van (team_stats `expected_goals`),
/// az xG-alapú IPF a gól helyett ezt használja; ahol nincs, a gól marad.
#[derive(Debug, Clone)]
pub struct ScoredMatch {
    pub kickoff_at: DateTime<Utc>,
    pub home: Uuid,
    pub away: Uuid,
    pub home_goals: f64,
    pub away_goals: f64,
    pub home_xg: Option<f64>,
    pub away_xg: Option<f64>,
}

/// Egy meccs egy tetszőleges darabszámú statisztikához (szöglet, sárga lap,
/// lövés stb.). Ugyanazzal az as-of empirical-Bayes módszerrel illeszthető,
/// mint a gólok — csak a mező neve más.
#[derive(Debug, Clone)]
pub struct CountMatch {
    pub kickoff_at: DateTime<Utc>,
    pub home: Uuid,
    pub away: Uuid,
    pub home_count: f64,
    pub away_count: f64,
}

#[derive(Debug, Clone, Copy, Default)]
struct RateBucket {
    goals_for: f64,
    goals_against: f64,
    games: f64,
}

impl RateBucket {
    fn add(&mut self, gf: f64, ga: f64, weight: f64) {
        self.goals_for += gf * weight;
        self.goals_against += ga * weight;
        self.games += weight;
    }

    /// `(GF + K·bázis) / (játszott + K)` — a bázis felé zsugorítás.
    fn shrunk(&self, baseline: f64, k: f64) -> f64 {
        if self.games + k <= 0.0 {
            return baseline.max(0.05);
        }
        ((self.goals_for + k * baseline) / (self.games + k)).max(0.05)
    }

    /// Ugyanez a kapott gólokra — a védekező erősség alapja.
    fn shrunk_against(&self, baseline: f64, k: f64) -> f64 {
        if self.games + k <= 0.0 {
            return baseline.max(0.05);
        }
        ((self.goals_against + k * baseline) / (self.games + k)).max(0.05)
    }
}

#[derive(Debug, Clone, Copy, Default)]
struct TeamBuckets {
    home: RateBucket,
    away: RateBucket,
}

/// Egy csapat támadási és védelmi erőssége a ligaátlaghoz képest (1.0 = átlag).
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct TeamStrength {
    pub attack_home: f64,
    pub attack_away: f64,
    pub defense_home: f64,
    pub defense_away: f64,
}

/// A becsléshez használt liga- és csapatstatisztika.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct FitParams {
    pub league_home_goals: f64,
    pub league_away_goals: f64,
    /// `lambda_home = league_home · attack_home(home) · defense_away(away)`.
    pub lambda_home: f64,
    pub lambda_away: f64,
}

fn weight(kickoff: DateTime<Utc>, cutoff: DateTime<Utc>, half_life_days: f64) -> f64 {
    if kickoff >= cutoff || half_life_days <= 0.0 {
        return 0.0;
    }
    let age_days = (cutoff - kickoff).num_seconds() as f64 / 86_400.0;
    0.5_f64.powf(age_days / half_life_days)
}

/// Illesztés két csapatra egy adott `cutoff` időpontra.
/// A `matches` **csak** olyan lezárt meccseket tartalmazhat, amelyeknek a
/// kickoffja a `cutoff` előtt van (a hívó ezt SQL-ben is biztosítja; itt újra
/// ellenőrizzük, fail-closed).
pub fn fit_lambdas(
    home: Uuid,
    away: Uuid,
    cutoff: DateTime<Utc>,
    matches: &[ScoredMatch],
    half_life_days: f64,
    k: f64,
) -> Option<FitParams> {
    let counts: Vec<CountMatch> = matches
        .iter()
        .map(|m| CountMatch {
            kickoff_at: m.kickoff_at,
            home: m.home,
            away: m.away,
            home_count: m.home_goals,
            away_count: m.away_goals,
        })
        .collect();
    fit_count_lambdas(home, away, cutoff, &counts, half_life_days, k)
}

/// Általánosított illesztés: gólok helyett bármelyik hazai/vendég
/// darabszám-statisztika (szöglet, sárga lap, lövés) ugyanazzal az
/// as-of empirical-Bayes módszerrel.
pub fn fit_count_lambdas(
    home: Uuid,
    away: Uuid,
    cutoff: DateTime<Utc>,
    matches: &[CountMatch],
    half_life_days: f64,
    k: f64,
) -> Option<FitParams> {
    if k < 0.0 || !k.is_finite() || !half_life_days.is_finite() {
        return None;
    }
    let mut league_home = RateBucket::default();
    let mut league_away = RateBucket::default();
    let mut teams: std::collections::HashMap<Uuid, TeamBuckets> = std::collections::HashMap::new();

    for m in matches {
        let w = weight(m.kickoff_at, cutoff, half_life_days);
        if w <= 0.0 || !m.home_count.is_finite() || !m.away_count.is_finite() {
            continue;
        }
        league_home.add(m.home_count, m.away_count, w);
        league_away.add(m.away_count, m.home_count, w);
        teams
            .entry(m.home)
            .or_default()
            .home
            .add(m.home_count, m.away_count, w);
        teams
            .entry(m.away)
            .or_default()
            .away
            .add(m.away_count, m.home_count, w);
    }
    if league_home.games <= 0.0 || league_away.games <= 0.0 {
        return None;
    }
    let base_home = (league_home.goals_for / league_home.games).max(0.05);
    let base_away = (league_away.goals_for / league_away.games).max(0.05);
    let empty = TeamBuckets::default();

    let h = &teams.get(&home).unwrap_or(&empty);
    let a = &teams.get(&away).unwrap_or(&empty);
    // A védelmi oldal a KAPOTT gólokból jön: minél kevesebb, annál erősebb.
    let strength = TeamStrength {
        attack_home: h.home.shrunk(base_home, k) / base_home,
        attack_away: h.away.shrunk(base_away, k) / base_away,
        // Védelem: a saját kapottgól-arány / ligaátlag — kevesebb kapott gól
        // → kisebb szorzó → az ellenfél kevesebb gólt vár.
        defense_home: h.home.shrunk_against(base_away, k) / base_away,
        defense_away: a.away.shrunk_against(base_home, k) / base_home,
    };
    let lambda_home = (base_home * strength.attack_home * strength.defense_away).clamp(0.05, 10.0);
    let lambda_away = (base_away * strength.attack_away * strength.defense_home).clamp(0.05, 10.0);
    if !lambda_home.is_finite() || !lambda_away.is_finite() {
        return None;
    }
    Some(FitParams {
        league_home_goals: base_home,
        league_away_goals: base_away,
        lambda_home,
        lambda_away,
    })
}

/// Darabszám-meccsek (szöglet, sárgalap) átemelése az ellenfél-korrigált
/// (IPF) illesztéshez: ugyanaz az erőbecslés, csak a „gólok” helyén a
/// darabszámok állnak.
pub fn count_matches_to_scored(matches: &[CountMatch]) -> Vec<ScoredMatch> {
    matches
        .iter()
        .map(|m| ScoredMatch {
            kickoff_at: m.kickoff_at,
            home: m.home,
            away: m.away,
            home_goals: m.home_count,
            away_goals: m.away_count,
            home_xg: None,
            away_xg: None,
        })
        .collect()
}

/// Ellenfél-korrigált erőbecslés (IPF) — 2026-12-16 kísérlet.
///
/// A `fit_lambdas` csak a csapat SAJÁT góljait számolja, ezért a modell
/// ligaátlagba zsugorítja mind a 20 csapatot (a mérés: a logit meredeksége
/// 0.10-0.30 a kellő 1.0 helyett; a piaci fair SD 0.2276, a modellé 0.0935).
/// Ez az erőbecslés az ellenfél erejével is súlyoz (IPF: felváltva javítja
/// a támadás- és védelem-erősséget úgy, hogy a várható gól = liga * atk * def
/// illeszkedjen a megfigyelt gólokhoz). Mérve 3637 meccsen (15 nap,
/// naponkénti as-of fit): Brier 0.2266 (EB) -> 0.2074 (IPF), a piac 0.1927.
///
/// FONTOS: a drága rész (a 365 napos erőtérkép) cutoffonként EGYSZER
/// számolódik (`OpponentAdjustedModel::new`), a `lambdas()` csak két
/// HashMap-lookup. Korábbi per-match változat 579 meccsnél 10+ perc volt.
pub struct OpponentAdjustedModel {
    base_home: f64,
    base_away: f64,
    atk_home: HashMap<Uuid, f64>,
    atk_away: HashMap<Uuid, f64>,
    def_home: HashMap<Uuid, f64>,
    def_away: HashMap<Uuid, f64>,
}

/// A becslés célértéke: xG-módban a kitöltött, érvényes xG, különben a gól.
fn target(goals: f64, xg: Option<f64>, use_xg: bool) -> f64 {
    if use_xg
        && let Some(x) = xg
        && x.is_finite()
        && x >= 0.0
    {
        return x;
    }
    goals
}

impl OpponentAdjustedModel {
    pub fn new(
        cutoff: DateTime<Utc>,
        matches: &[ScoredMatch],
        half_life_days: f64,
        k: f64,
    ) -> Option<Self> {
        Self::build(cutoff, matches, half_life_days, k, false)
    }

    /// xG-alapú változat: a fedett meccsen (`home_xg`/`away_xg` kitöltve) az
    /// xG a célérték, a nem fedett meccsen a gól marad.
    pub fn new_xg(
        cutoff: DateTime<Utc>,
        matches: &[ScoredMatch],
        half_life_days: f64,
        k: f64,
    ) -> Option<Self> {
        Self::build(cutoff, matches, half_life_days, k, true)
    }

    fn build(
        cutoff: DateTime<Utc>,
        matches: &[ScoredMatch],
        half_life_days: f64,
        k: f64,
        use_xg: bool,
    ) -> Option<Self> {
        if k < 0.0 || !k.is_finite() || !half_life_days.is_finite() {
            return None;
        }
        let home_target = |m: &ScoredMatch| target(m.home_goals, m.home_xg, use_xg);
        let away_target = |m: &ScoredMatch| target(m.away_goals, m.away_xg, use_xg);
        let mut w_sum = 0.0;
        let mut g_home = 0.0;
        let mut g_away = 0.0;
        for m in matches {
            let w = weight(m.kickoff_at, cutoff, half_life_days);
            let (hg, ag) = (home_target(m), away_target(m));
            if w <= 0.0 || !hg.is_finite() || !ag.is_finite() {
                continue;
            }
            w_sum += w;
            g_home += w * hg;
            g_away += w * ag;
        }
        if w_sum <= 0.0 {
            return None;
        }
        let base_home = (g_home / w_sum).max(0.05);
        let base_away = (g_away / w_sum).max(0.05);
        let mut model = OpponentAdjustedModel {
            base_home,
            base_away,
            atk_home: HashMap::new(),
            atk_away: HashMap::new(),
            def_home: HashMap::new(),
            def_away: HashMap::new(),
        };
        for _ in 0..8 {
            let mut num: HashMap<Uuid, f64> = HashMap::new();
            let mut den: HashMap<Uuid, f64> = HashMap::new();
            for m in matches {
                let w = weight(m.kickoff_at, cutoff, half_life_days);
                if w <= 0.0 {
                    continue;
                }
                *num.entry(m.home).or_insert(0.0) += w * home_target(m);
                *den.entry(m.home).or_insert(0.0) +=
                    w * base_home * model.def_away.get(&m.away).copied().unwrap_or(1.0);
            }
            model.atk_home = num
                .iter()
                .map(|(id, n)| (*id, (n + k) / (den.get(id).copied().unwrap_or(0.0) + k)))
                .collect();

            let mut num: HashMap<Uuid, f64> = HashMap::new();
            let mut den: HashMap<Uuid, f64> = HashMap::new();
            for m in matches {
                let w = weight(m.kickoff_at, cutoff, half_life_days);
                if w <= 0.0 {
                    continue;
                }
                *num.entry(m.away).or_insert(0.0) += w * home_target(m);
                *den.entry(m.away).or_insert(0.0) +=
                    w * base_home * model.atk_home.get(&m.home).copied().unwrap_or(1.0);
            }
            model.def_away = num
                .iter()
                .map(|(id, n)| (*id, (n + k) / (den.get(id).copied().unwrap_or(0.0) + k)))
                .collect();

            let mut num: HashMap<Uuid, f64> = HashMap::new();
            let mut den: HashMap<Uuid, f64> = HashMap::new();
            for m in matches {
                let w = weight(m.kickoff_at, cutoff, half_life_days);
                if w <= 0.0 {
                    continue;
                }
                *num.entry(m.away).or_insert(0.0) += w * away_target(m);
                *den.entry(m.away).or_insert(0.0) +=
                    w * base_away * model.def_home.get(&m.home).copied().unwrap_or(1.0);
            }
            model.atk_away = num
                .iter()
                .map(|(id, n)| (*id, (n + k) / (den.get(id).copied().unwrap_or(0.0) + k)))
                .collect();

            let mut num: HashMap<Uuid, f64> = HashMap::new();
            let mut den: HashMap<Uuid, f64> = HashMap::new();
            for m in matches {
                let w = weight(m.kickoff_at, cutoff, half_life_days);
                if w <= 0.0 {
                    continue;
                }
                *num.entry(m.home).or_insert(0.0) += w * away_target(m);
                *den.entry(m.home).or_insert(0.0) +=
                    w * base_away * model.atk_away.get(&m.away).copied().unwrap_or(1.0);
            }
            model.def_home = num
                .iter()
                .map(|(id, n)| (*id, (n + k) / (den.get(id).copied().unwrap_or(0.0) + k)))
                .collect();
        }
        Some(model)
    }

    pub fn lambdas(&self, home: Uuid, away: Uuid) -> Option<FitParams> {
        let get = |m: &HashMap<Uuid, f64>, id: &Uuid| *m.get(id).unwrap_or(&1.0);
        let lambda_home =
            (self.base_home * get(&self.atk_home, &home) * get(&self.def_away, &away))
                .clamp(0.05, 10.0);
        let lambda_away =
            (self.base_away * get(&self.atk_away, &away) * get(&self.def_home, &home))
                .clamp(0.05, 10.0);
        if !lambda_home.is_finite() || !lambda_away.is_finite() {
            return None;
        }
        Some(FitParams {
            league_home_goals: self.base_home,
            league_away_goals: self.base_away,
            lambda_home,
            lambda_away,
        })
    }
}

/// Egy meccsre: az IPF modell (cutoffonként egyszer építve) lambdái.
pub fn fit_lambdas_opponent_adjusted(
    home: Uuid,
    away: Uuid,
    cutoff: DateTime<Utc>,
    matches: &[ScoredMatch],
    half_life_days: f64,
    k: f64,
) -> Option<FitParams> {
    OpponentAdjustedModel::new(cutoff, matches, half_life_days, k)?.lambdas(home, away)
}

/// A v1 konvenció: K=4, 365 napos ablak, 180 napos felezési idő.
pub const V1_K: f64 = 4.0;
pub const V1_HALF_LIFE_DAYS: f64 = 180.0;

/// A Dixon–Coles korrekció biztonságos tartománya és a korábbi fix érték.
pub const V1_RHO_CLAMP: f64 = 0.20;
pub const V1_RHO_FALLBACK: f64 = -0.05;
pub const V1_MIN_RHO_SAMPLES: usize = 200;

/// S232: `rho` illesztése momentum-módszerrel, kizárólag a becslési
/// ablakból. A két legérzékenyebb cella (0:0 és 1:1) megfigyelt gyakoriságát
/// hasonlítja a Poisson-várhatóhoz, majd a két becslés átlagát adja vissza.
/// Fail-closed: kevés minta, nem pozitív lambda vagy nem véges eredmény
/// esetén `None` — ilyenkor a hívó a dokumentált `-0.05` fallbacket használja.
pub fn fit_rho(
    matches: &[ScoredMatch],
    lambda_home: f64,
    lambda_away: f64,
    min_samples: usize,
) -> Option<f64> {
    if matches.len() < min_samples
        || !lambda_home.is_finite()
        || lambda_home <= 0.0
        || !lambda_away.is_finite()
        || lambda_away <= 0.0
    {
        return None;
    }
    let p_h0 = crate::goals::poisson_pmf(lambda_home, 0)?;
    let p_h1 = crate::goals::poisson_pmf(lambda_home, 1)?;
    let p_a0 = crate::goals::poisson_pmf(lambda_away, 0)?;
    let p_a1 = crate::goals::poisson_pmf(lambda_away, 1)?;
    let exp00 = p_h0 * p_a0;
    let exp11 = p_h1 * p_a1;
    let n = matches.len() as f64;
    let obs00 = matches
        .iter()
        .filter(|m| m.home_goals == 0.0 && m.away_goals == 0.0)
        .count() as f64
        / n;
    let obs11 = matches
        .iter()
        .filter(|m| m.home_goals == 1.0 && m.away_goals == 1.0)
        .count() as f64
        / n;
    let rho00 = -(obs00 - exp00) / (exp00 * lambda_home * lambda_away);
    let rho11 = (exp11 - obs11) / exp11;
    let rho = (rho00 + rho11) / 2.0;
    if !rho.is_finite() {
        return None;
    }
    Some(rho.clamp(-V1_RHO_CLAMP, V1_RHO_CLAMP))
}

#[cfg(test)]
mod tests {
    use super::*;
    use chrono::TimeZone;

    fn at(day: u32) -> DateTime<Utc> {
        Utc.with_ymd_and_hms(2026, 11, day, 18, 0, 0).unwrap()
    }

    fn match_at(day: u32, home: Uuid, away: Uuid, hg: f64, ag: f64) -> ScoredMatch {
        ScoredMatch {
            kickoff_at: at(day),
            home,
            away,
            home_goals: hg,
            away_goals: ag,
            home_xg: None,
            away_xg: None,
        }
    }

    #[test]
    fn estimates_both_lambdas_from_weighted_history() {
        let home = Uuid::now_v7();
        let away = Uuid::now_v7();
        let other = Uuid::now_v7();
        let matches = vec![
            match_at(1, home, other, 2.0, 1.0),
            match_at(5, other, home, 0.0, 2.0),
            match_at(3, away, other, 1.0, 1.0),
            match_at(4, other, away, 1.0, 2.0),
            match_at(6, home, away, 1.0, 0.0),
        ];
        let fit = fit_lambdas(home, away, at(10), &matches, V1_HALF_LIFE_DAYS, V1_K).unwrap();
        assert!(fit.lambda_home > fit.lambda_away, "otthon erősebb: {fit:?}");
        assert!((fit.lambda_home - 1.0).abs() < 2.0);
        assert!(fit.league_home_goals > 0.0 && fit.league_away_goals > 0.0);
    }

    #[test]
    fn count_fit_works_for_corners_and_yellow_cards() {
        // Ugyanaz a módszer nem gólokra, hanem szögletre / sárga lapra.
        let home = Uuid::now_v7();
        let away = Uuid::now_v7();
        let other = Uuid::now_v7();
        let counts: Vec<CountMatch> = (1..=8)
            .flat_map(|day| {
                vec![
                    CountMatch {
                        kickoff_at: at(day),
                        home,
                        away: other,
                        home_count: 8.0,
                        away_count: 1.0, // szöglet
                    },
                    CountMatch {
                        kickoff_at: at(day),
                        home: other,
                        away,
                        home_count: 1.0,
                        away_count: 2.0,
                    },
                ]
            })
            .collect();
        let fit = fit_count_lambdas(home, away, at(10), &counts, V1_HALF_LIFE_DAYS, V1_K).unwrap();
        assert!(
            fit.lambda_home > fit.lambda_away,
            "hazai több szögletet szerez: {fit:?}"
        );
        assert!(fit.lambda_home > 0.0 && fit.lambda_away > 0.0);
    }

    #[test]
    fn count_matches_feed_the_opponent_adjusted_model() {
        let strong = Uuid::now_v7();
        let weak = Uuid::now_v7();
        let other = Uuid::now_v7();
        let mut counts = Vec::new();
        for day in 1..=8 {
            counts.push(CountMatch {
                kickoff_at: at(day),
                home: strong,
                away: weak,
                home_count: 9.0,
                away_count: 2.0,
            });
            counts.push(CountMatch {
                kickoff_at: at(day),
                home: weak,
                away: strong,
                home_count: 2.0,
                away_count: 6.0,
            });
            counts.push(CountMatch {
                kickoff_at: at(day),
                home: strong,
                away: other,
                home_count: 8.0,
                away_count: 4.0,
            });
        }
        let scored = count_matches_to_scored(&counts);
        let model = OpponentAdjustedModel::new(at(10), &scored, V1_HALF_LIFE_DAYS, 8.0).unwrap();
        let fit = model.lambdas(strong, weak).unwrap();
        assert!(fit.lambda_home > fit.lambda_away, "fit={fit:?}");
        assert!(fit.lambda_home > 0.0 && fit.lambda_away > 0.0);
    }

    #[test]
    fn no_data_fails_closed() {
        let home = Uuid::now_v7();
        let away = Uuid::now_v7();
        assert!(fit_lambdas(home, away, at(10), &[], V1_HALF_LIFE_DAYS, V1_K).is_none());
    }

    #[test]
    fn future_and_invalid_matches_are_ignored() {
        let home = Uuid::now_v7();
        let away = Uuid::now_v7();
        let third = Uuid::now_v7();
        let matches = vec![
            match_at(11, home, third, 9.0, 0.0), // jövő: kimarad
            ScoredMatch {
                kickoff_at: at(1),
                home,
                away: third,
                home_goals: f64::NAN,
                away_goals: 0.0,
                home_xg: None,
                away_xg: None,
            },
            match_at(2, home, third, 1.0, 1.0),
            match_at(2, away, third, 1.0, 1.0),
        ];
        let fit = fit_lambdas(home, away, at(10), &matches, V1_HALF_LIFE_DAYS, V1_K).unwrap();
        assert!(fit.lambda_home > 0.0 && fit.lambda_away > 0.0);
    }

    #[test]
    fn shrinkage_limits_extreme_rates() {
        let home = Uuid::now_v7();
        let away = Uuid::now_v7();
        let third = Uuid::now_v7();
        let mut matches = Vec::new();
        for day in 1..=8 {
            matches.push(match_at(day, home, third, 6.0, 0.0));
            matches.push(match_at(day, third, away, 0.0, 6.0));
        }
        let fit = fit_lambdas(home, away, at(10), &matches, V1_HALF_LIFE_DAYS, V1_K).unwrap();
        assert!(fit.lambda_home <= 10.0 && fit.lambda_home >= 0.05);
        assert!(fit.lambda_away <= 10.0 && fit.lambda_away >= 0.05);
    }

    #[test]
    fn invalid_parameters_fail_closed() {
        let home = Uuid::now_v7();
        let away = Uuid::now_v7();
        assert!(fit_lambdas(home, away, at(10), &[], 0.0, V1_K).is_none());
        assert!(fit_lambdas(home, away, at(10), &[], V1_HALF_LIFE_DAYS, -1.0).is_none());
    }

    fn rho_sample(n: usize, boost00: f64, boost11: f64) -> Vec<ScoredMatch> {
        let home = Uuid::now_v7();
        let away = Uuid::now_v7();
        let lh = 1.4;
        let la = 1.1;
        let exp00 =
            crate::goals::poisson_pmf(lh, 0).unwrap() * crate::goals::poisson_pmf(la, 0).unwrap();
        let exp11 =
            crate::goals::poisson_pmf(lh, 1).unwrap() * crate::goals::poisson_pmf(la, 1).unwrap();
        let n00 = ((n as f64) * exp00 * boost00).round() as usize;
        let n11 = ((n as f64) * exp11 * boost11).round() as usize;
        (0..n)
            .map(|i| {
                let goals = if i < n00 {
                    (0.0, 0.0)
                } else if i < n00 + n11 {
                    (1.0, 1.0)
                } else {
                    (3.0, 2.0)
                };
                match_at((i % 28 + 1) as u32, home, away, goals.0, goals.1)
            })
            .collect()
    }

    #[test]
    fn rho_fit_recovers_zero_from_independent_cells() {
        let matches = rho_sample(2000, 1.0, 1.0);
        let rho = fit_rho(&matches, 1.4, 1.1, V1_MIN_RHO_SAMPLES).unwrap();
        assert!(rho.abs() < 0.02, "rho={rho}");
    }

    #[test]
    fn rho_fit_detects_extra_draws_and_zero_zero() {
        // Több 0:0 ÉS több 1:1 → mindkét momentum-becslés negatív.
        let matches = rho_sample(2000, 1.6, 1.4);
        let rho = fit_rho(&matches, 1.4, 1.1, V1_MIN_RHO_SAMPLES).unwrap();
        assert!(rho < -0.02, "rho={rho}");
        assert!(rho >= -V1_RHO_CLAMP);
    }

    #[test]
    fn rho_fit_is_fail_closed_on_small_or_invalid_input() {
        let matches = rho_sample(2000, 1.0, 1.0);
        assert!(fit_rho(&matches[..10], 1.4, 1.1, V1_MIN_RHO_SAMPLES).is_none());
        assert!(fit_rho(&matches, -1.0, 1.1, V1_MIN_RHO_SAMPLES).is_none());
        // Extrém cellák: a korlátozás miatt nem robban ki.
        let extreme = rho_sample(2000, 6.0, 0.01);
        let rho = fit_rho(&extreme, 1.4, 1.1, V1_MIN_RHO_SAMPLES).unwrap();
        assert!(rho.abs() <= V1_RHO_CLAMP + f64::EPSILON);
    }

    #[test]
    fn opponent_adjusted_orders_teams_and_differs_from_eb() {
        // 2026-12-16: az ellenfél-korrigált IPF más becslés, mint az EB, és
        // ugyanazt a sorrendet adja: az erős csapat otthon nagyobb lambdát kap.
        let strong = Uuid::now_v7();
        let weak = Uuid::now_v7();
        let other = Uuid::now_v7();
        let mut matches = Vec::new();
        for day in 1..=8 {
            matches.push(match_at(day, strong, weak, 4.0, 0.0));
            matches.push(match_at(day, weak, strong, 0.0, 3.0));
            matches.push(match_at(day, strong, other, 3.0, 1.0));
            matches.push(match_at(day, other, weak, 2.0, 0.0));
        }
        let cutoff = at(10);
        let eb = fit_lambdas(strong, weak, cutoff, &matches, V1_HALF_LIFE_DAYS, V1_K).unwrap();
        let opp =
            fit_lambdas_opponent_adjusted(strong, weak, cutoff, &matches, V1_HALF_LIFE_DAYS, 8.0)
                .unwrap();
        assert!(opp.lambda_home > opp.lambda_away, "opp={:?}", opp);
        assert!(
            (opp.lambda_home - eb.lambda_home).abs() > 1e-6,
            "opp es EB azonos: {:?}",
            opp
        );
        assert!(opp.lambda_home.is_finite() && opp.lambda_away.is_finite());
        assert!(opp.lambda_home > 0.0 && opp.lambda_away > 0.0);
    }

    #[test]
    fn opponent_adjusted_fails_closed_on_empty_history() {
        let home = Uuid::now_v7();
        let away = Uuid::now_v7();
        assert!(
            fit_lambdas_opponent_adjusted(home, away, at(10), &[], V1_HALF_LIFE_DAYS, 8.0)
                .is_none()
        );
    }

    #[test]
    fn xg_model_uses_xg_only_for_covered_matches() {
        let home = Uuid::now_v7();
        let away = Uuid::now_v7();
        let other = Uuid::now_v7();
        // Fedetlen meccsek (nincs xG): a két modell ugyanazt adja.
        let plain = vec![
            match_at(1, home, other, 2.0, 1.0),
            match_at(2, away, other, 1.0, 1.0),
            match_at(3, home, away, 1.0, 0.0),
        ];
        let goals_model = OpponentAdjustedModel::new(at(10), &plain, 180.0, 8.0).unwrap();
        let xg_model = OpponentAdjustedModel::new_xg(at(10), &plain, 180.0, 8.0).unwrap();
        let a = goals_model.lambdas(home, away).unwrap();
        let b = xg_model.lambdas(home, away).unwrap();
        assert_eq!(a.lambda_home, b.lambda_home);
        assert_eq!(a.lambda_away, b.lambda_away);

        // Fedett meccsek: minden gól 1-1, de a hazai xG 3.0, az idegen 0.2 ->
        // az xG-modell több hazai és kevesebb idegen gólt vár.
        let mut covered = Vec::new();
        for day in 1..=8 {
            covered.push(ScoredMatch {
                kickoff_at: at(day),
                home,
                away,
                home_goals: 1.0,
                away_goals: 1.0,
                home_xg: Some(3.0),
                away_xg: Some(0.2),
            });
            covered.push(ScoredMatch {
                kickoff_at: at(day),
                home: other,
                away,
                home_goals: 1.0,
                away_goals: 1.0,
                home_xg: Some(1.0),
                away_xg: Some(1.0),
            });
        }
        let goals_model = OpponentAdjustedModel::new(at(10), &covered, 180.0, 8.0).unwrap();
        let xg_model = OpponentAdjustedModel::new_xg(at(10), &covered, 180.0, 8.0).unwrap();
        let c = goals_model.lambdas(home, away).unwrap();
        let d = xg_model.lambdas(home, away).unwrap();
        assert!(c.lambda_home > 0.0 && c.lambda_away > 0.0);
        assert!(d.lambda_home > c.lambda_home, "xg={d:?} goals={c:?}");
        assert!(d.lambda_away < c.lambda_away, "xg={d:?} goals={c:?}");
    }
}
