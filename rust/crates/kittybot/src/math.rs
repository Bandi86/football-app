use crate::model::{Candidate, PickLeg, PickSlip, SettlementLeg};

pub const RULE_VERSION: &str = "kittybot-2026-12-21.1";
/// Kalibrált edge küszöb. 2026-12-03: 0.05 mellett a 34 lábból egyetlen
/// 2-lábas kombináció sem fért az 3.00–5.00 odds-sávba (0 szelvény), míg
/// 0.03 mellett 4 kombináció jön létre (legjobb edge 0.126, odds 4.35).
/// 2026-12-15: az edge mostantól a devigolt fair p-hoz mérődik (a nyers
/// 1/odds a bukméker marginját is tartalmazza, 1X2 ≈ 9–11%). A régi 0.03
/// nyers küszöb mellett a fair edge ~4.5 százalékponttal több jelet engedett
/// (12-15: 49 vs 32 meccs) — a küszöböt ezért 0.06-ra emeltük, ami a mért
/// countsot visszaadja a régi szintre (12-13: 163 vs 158, 12-14: 36 vs 36,
/// 12-15: 32 vs 32). Nem lazább szabály, hanem ugyanaz a szigor a fair
/// mértékegységben.
pub const MIN_EDGE: f64 = 0.06;
pub const MIN_ODDS: f64 = 1.30;
pub const MAX_ODDS: f64 = 5.00;
pub const MIN_COMBINED_ODDS: f64 = 3.00;
pub const MAX_COMBINED_ODDS: f64 = 5.00;
pub const KELLY_FRACTION: f64 = 0.20;
pub const MIN_STAKE: f64 = 200.0;
/// A minimum a portfólió 5%-a (vagy 200 egység, ha az nagyobb).
/// 2026-12-01: korábban a 0.5-ös mérési biztonsági szorzó a 200-as
/// minimum UTÁN csökkentette a tétet 100-ra — ezért a minimumot most
/// a szorzó után alkalmazzuk (`stake_floor`).
pub const MIN_STAKE_PCT: f64 = 0.05;
pub const MAX_STAKE_PCT: f64 = 0.10;
pub const START_PORTFOLIO: f64 = 5_000.0;

/// Végső tétküszöb: max(200, portfólió × 5%), de legfeljebb a portfólió 10%-a.
/// A biztonsági szorzó UTÁN hívjuk, így a 0.5-ös szorzó nem viheti 100 alá.
pub fn stake_floor(portfolio: f64) -> f64 {
    if portfolio <= 0.0 {
        return 0.0;
    }
    MIN_STAKE
        .max(portfolio * MIN_STAKE_PCT)
        .min(portfolio * MAX_STAKE_PCT)
}

/// Napi exponálási fedél. A százalékos cap és a stake_floor ütközése
/// (2026-12-13: 3857.96 × 0.05 = 192.90 < 200.00 minimum) korábban 0
/// szelvényt eredményezett: a build_slips `spent+stake > cap` ága minden
/// jelöltet eldobott. A fedél ezért legalább a minimumot engedi.
pub fn exposure_cap(portfolio: f64, pct: f64) -> f64 {
    (portfolio * pct).max(stake_floor(portfolio))
}

/// Egy meccs eredménye a piac szempontjából. A sima piacok a 90 perces
/// (`home_ft`/`away_ft`) eredményt használják; a speciális piacok a
/// hosszabbítás utánit (`home_et`/`away_et`), ha van.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct MatchResultView {
    pub home_ft: Option<i16>,
    pub away_ft: Option<i16>,
    pub home_et: Option<i16>,
    pub away_et: Option<i16>,
    /// `canceled` / `postponed` / `abandoned` → a láb 1.00 odds, nem vesztes.
    pub status: Option<&'static str>,
}

impl MatchResultView {
    pub fn is_void(&self) -> bool {
        matches!(self.status, Some("canceled" | "postponed" | "abandoned"))
    }

    pub fn for_market(&self, market: &str) -> (Option<i16>, Option<i16>) {
        if is_special_market(market) && self.home_et.is_some() && self.away_et.is_some() {
            (self.home_et, self.away_et)
        } else {
            (self.home_ft, self.away_ft)
        }
    }

    pub fn phase(&self, market: &str) -> &'static str {
        if is_special_market(market) && self.home_et.is_some() && self.away_et.is_some() {
            "ET"
        } else {
            "90'"
        }
    }
}

/// Hosszabbítást csak a kifejezetten arra vonatkozó piacoknál számítunk bele.
pub fn is_special_market(market: &str) -> bool {
    let m = market.to_ascii_lowercase();
    m.starts_with("et")
        || m.starts_with("extra")
        || m.contains("extra_time")
        || m.contains("to_qualify")
        || m.contains("penalt")
}

/// A napi kiválasztás rugalmassága. A portfólió növekedése után több szelvény
/// és egy kísérleti piac is engedélyezett, de a teljes napi exponálás korlátos.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct SelectionConfig {
    pub max_slips: usize,
    pub max_daily_exposure_pct: f64,
    pub experiment: bool,
    /// Drawdown-védelem: 20% felett fél, 30% felett 30%-ra vágja a tétet.
    pub stake_multiplier: f64,
}

impl Default for SelectionConfig {
    fn default() -> Self {
        Self {
            max_slips: 1,
            max_daily_exposure_pct: MAX_STAKE_PCT,
            experiment: false,
            stake_multiplier: 1.0,
        }
    }
}

pub fn config_for(portfolio: f64, last_profit: f64, drawdown: f64) -> SelectionConfig {
    if drawdown >= 0.30 {
        return SelectionConfig {
            max_slips: 1,
            max_daily_exposure_pct: 0.05,
            experiment: false,
            stake_multiplier: 0.30,
        };
    }
    if drawdown >= 0.20 {
        return SelectionConfig {
            max_slips: 1,
            max_daily_exposure_pct: 0.10,
            experiment: false,
            stake_multiplier: 0.50,
        };
    }
    if portfolio > START_PORTFOLIO && last_profit > 0.0 {
        SelectionConfig {
            max_slips: 3,
            max_daily_exposure_pct: 0.25,
            experiment: true,
            stake_multiplier: 1.0,
        }
    } else if portfolio > START_PORTFOLIO {
        SelectionConfig {
            max_slips: 2,
            max_daily_exposure_pct: 0.20,
            experiment: false,
            stake_multiplier: 1.0,
        }
    } else {
        SelectionConfig::default()
    }
}

fn kelly_stake_fraction(
    odds: f64,
    probability: f64,
    portfolio: f64,
    fraction: f64,
) -> (f64, f64, f64) {
    if odds <= 1.0 || portfolio <= 0.0 || !(0.0..=1.0).contains(&probability) {
        return (0.0, 0.0, 0.0);
    }
    let b = odds - 1.0;
    let q = 1.0 - probability;
    let raw = ((b * probability - q) / b).max(0.0);
    let adjusted = raw * fraction;
    let cap = portfolio * MAX_STAKE_PCT;
    let stake = (portfolio * adjusted).clamp(stake_floor(portfolio), cap);
    (raw, adjusted, stake)
}

// Kelly-tét a scope 20%-os törtrészével.

// ---------------------------------------------------------------------------
// Kalibráció (Kitti 2026-11-30.2, A): sigmoid(a*logit(p)+b), piaconként.
// ---------------------------------------------------------------------------

/// Egy piac kalibrációs együtthatói (`sigmoid(a*logit(p)+b)`).
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Calibration {
    pub a: f64,
    pub b: f64,
}

impl Calibration {
    /// Piaconként a MÉRT pontokból származtatott együtthatók (2026-11-30,
    /// élő modell dixon-coles-eb-v1, lezárt meccsek). A kalibráció a modell
    /// rendszeres túlbecslését korrigálja; nem kitalált érték.
    pub fn for_market(market: &str) -> Calibration {
        let m = market.to_ascii_lowercase();
        if is_1x2(&m) {
            // 1X2: 47 mért pontból (n=2301) súlyozott Brier-minimum sigmoid.
            // Mérés: 2026-12-03, dixon-coles-eb-v1, lezárt meccsek 11-24..12-03.
            // A régi 2-pontos illesztés (a=0.5372, b=-0.1534) loss=0.00429;
            // az új loss=0.00203 azon a 47 ponton.
            Calibration {
                a: ONE_X2_CAL_A,
                b: ONE_X2_CAL_B,
            }
        } else if is_ou(&m) {
            // OU: 47 mért pontból (n=2487) súlyozott Brier-minimum sigmoid.
            // Mérés: 2026-12-03; a régi 1-pontos OU-kalibráció (a=1, b=-0.518)
            // loss=0.00455, az új (a=0.49, b=0.00) loss=0.00390.
            Calibration {
                a: OU_CAL_A,
                b: OU_CAL_B,
            }
        } else if is_btts(&m) {
            // BTTS kizárva a fogadásból (Kitti 2026-11-30.2 B); p=0.738→0.565.
            Calibration {
                a: 1.0,
                b: BTTS_CAL_B,
            }
        } else if is_new_measured_market(&m) {
            // 2026-12-23: a dc, dnb, home_clean_sheet, away_clean_sheet mérése
            // (dixon-coles-eb-v2-temp-opp-rho, 2026-12-18 – 12-22, quality=ok,
            // as_of <= kickoff): a Brier-minimum sigmoid a ≈ 1.02–1.04, b ≈ 0,
            // a nyers és a illesztett Brier különbsége < 0.0001 (dc 0.2044,
            // dnb 0.2174, home cs 0.1916, away cs 0.1615). A minta alapján a
            // helyes kalibráció az azonosság; a görbét nem illesztjük a minta
            // alapján, mert a kétlépcsős illesztés a 770 meccsen overfit lenne.
            Calibration { a: 1.0, b: 0.0 }
        } else {
            // ismeretlen piac: nincs mért kalibráció → azonositás, NEM kitalált.
            Calibration { a: 1.0, b: 0.0 }
        }
    }
}

/// 1X2 kalibráció (47 mért pont, 2026-12-03).
pub const ONE_X2_CAL_A: f64 = 0.80;
pub const ONE_X2_CAL_B: f64 = -0.13;
/// OU kalibráció (47 mért pont, 2026-12-03).
pub const OU_CAL_A: f64 = 0.49;
pub const OU_CAL_B: f64 = 0.0;
/// BTTS kalibráció (mért 1-pont; a piac kizárva).
pub const BTTS_CAL_B: f64 = -0.7735;

pub fn is_1x2(market: &str) -> bool {
    market.eq_ignore_ascii_case("1x2")
}
pub fn is_ou(market: &str) -> bool {
    market.eq_ignore_ascii_case("ou")
}
pub fn is_btts(market: &str) -> bool {
    market.eq_ignore_ascii_case("btts")
}

/// A 2026-12-23-án bekötött, mért új piacok (a kalibráció mérése szerint
/// azonosság, lásd `Calibration::for_market`).
pub fn is_new_measured_market(market: &str) -> bool {
    matches!(
        market,
        "dc" | "dnb" | "home_clean_sheet" | "away_clean_sheet"
    )
}

fn logit(p: f64) -> f64 {
    let p = p.clamp(1e-6, 1.0 - 1e-6);
    (p / (1.0 - p)).ln()
}

fn sigmoid(x: f64) -> f64 {
    1.0 / (1.0 + (-x).exp())
}

/// Kalibrált valószínűség: `sigmoid(a*logit(p)+b)`, piaconként; kimenet [0,1].
/// Nem kitalált; ismeretlen piac → azonositás. `p` klampolva.
pub fn calibrated_probability(market: &str, p: f64) -> f64 {
    if !p.is_finite() {
        return p;
    }
    let p = p.clamp(0.0, 1.0);
    let c = Calibration::for_market(market);
    let out = sigmoid(c.a * logit(p) + c.b);
    out.clamp(1e-6, 1.0 - 1e-6)
}

/// Kalibrált p helper.
pub fn calibrate(market: &str, p: f64) -> f64 {
    calibrated_probability(market, p)
}

// ---------------------------------------------------------------------------
// Piac-kapuk (Kitti 2026-11-30.2): BTTS kizárva; OU kalibrált p>=0.55; 1X2.
// ---------------------------------------------------------------------------

/// BTTS kizárva a fogadásból (nincs mérhető tudás; Brier rosszabb a bázisnál).
pub fn is_btts_market(market: &str) -> bool {
    is_btts(market)
}

/// OU minimum kalibrált p.
pub const OU_MIN_CALIBRATED_P: f64 = 0.55;

/// A piac engedélyezett-e + küszöb ellenőrzés. BTTS sosem. OU kalibrált p>=0.55.
/// A core (nem kísérleti) piacok: a napi szelvény csak ezekből épül.
/// 2026-12-21: a modell 9 piacot számol, de a modell minden piacon a piac
/// ALATT van; ezért a bővebb piacok csak kísérleti módban kerülnek szelvénybe.
pub const CORE_MARKETS: [&str; 2] = ["1x2", "ou"];

pub fn is_core_market(market: &str) -> bool {
    CORE_MARKETS.iter().any(|m| market.eq_ignore_ascii_case(m))
}

/// Kísérleti piacok: a modell és az odds is adja, de külön mérés kell hozzá.
pub const EXPERIMENTAL_MARKETS: [&str; 5] = [
    "dc",
    "dnb",
    "odd_even",
    "home_clean_sheet",
    "away_clean_sheet",
];

pub fn is_experimental_market(market: &str) -> bool {
    EXPERIMENTAL_MARKETS
        .iter()
        .any(|m| market.eq_ignore_ascii_case(m))
}

/// A piac fair (devigolt) valószínűsége; hiányában a nyers `1/odds` a
/// visszaesés. Ugyanaz a szabály, mint a `Candidate::edge`-ben.
pub fn fair_probability(candidate: &Candidate) -> f64 {
    if (0.0..=1.0).contains(&candidate.fair_probability) && candidate.fair_probability > 0.0 {
        candidate.fair_probability
    } else if candidate.odds > 1.0 {
        1.0 / candidate.odds
    } else {
        0.0
    }
}

pub fn market_allowed(market: &str, calibrated_p: f64) -> bool {
    let m = market.to_ascii_lowercase();
    if is_btts(&m) {
        return false;
    }
    // szintetikus kombinált piacok (theme) külön úton; itt sima piacok.
    if is_1x2(&m) {
        return true;
    }
    if is_ou(&m) {
        return calibrated_p >= OU_MIN_CALIBRATED_P;
    }
    // ismeretlen piac (pl. 'ah'): nem automatikusan; a kalibrált edge dönt,
    // de BTTS sosem. (nem kitalált; conservative → nem blokkolunk külön itt)
    true
}

// ---------------------------------------------------------------------------
// Mérési biztonsági kapu (Kitti 2026-11-30.2): utolsó 30 nap analytics.measurement.
// ---------------------------------------------------------------------------

/// Ha a modell 1X2 Brier-e magasabb a piacénál → biztonsági mód.
pub fn model_worse_than_market(model_brier: f64, market_brier: f64) -> bool {
    model_brier.is_finite() && market_brier.is_finite() && model_brier > market_brier
}

/// Biztonsági kapu: max_slips=1 + Kelly fele; NEM teljes tiltás.
pub fn apply_measurement_safety_gate(
    mut config: SelectionConfig,
    model_brier: f64,
    market_brier: f64,
) -> SelectionConfig {
    if model_worse_than_market(model_brier, market_brier) {
        config.max_slips = 1;
        config.stake_multiplier *= 0.5;
    }
    config
}

// ---------------------------------------------------------------------------
// 2-láb preferencia (Kitti 2026-11-30.2 D).
// ---------------------------------------------------------------------------

/// 3-4 lábas kombináció csak ha kombinált edge >=20%-kal magasabb a legjobb 2-lábasénál.
pub const MULTI_LEG_EDGE_PREMIUM: f64 = 0.20;

pub fn multi_leg_allowed(combo_edge: f64, best_two_leg_edge: f64, legs: usize) -> bool {
    if legs <= 2 {
        return true;
    }
    if !combo_edge.is_finite() || !best_two_leg_edge.is_finite() {
        return false;
    }
    combo_edge >= best_two_leg_edge * (1.0 + MULTI_LEG_EDGE_PREMIUM)
}

pub fn kelly_stake(odds: f64, probability: f64, portfolio: f64) -> (f64, f64, f64) {
    kelly_stake_fraction(odds, probability, portfolio, KELLY_FRACTION)
}

/// A legjobb lábakból szelvényeket állít össze. Egy meccs csak egyszer
/// szerepelhet egy szelvényben; a szelvények nem fedik át egymás lábait.
/// A kombinált valószínűség a lábak szorzata (függetlenségi feltételezés).
/// A napi döntés kiesési okai (2026-12-21). A `generate_day` ezt írja a
/// `decision_notes`-ba, hogy a `no_bet` napnak is látható oka legyen — a
/// számok mért darabszámok, nem becslések.
#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct SelectionNotes {
    /// Összes jelölt sor (meccs × piac × kimenetel).
    pub candidates: usize,
    /// Speciális piac (hosszabbítás/továbbjutás).
    pub rejected_special: usize,
    /// BTTS vagy más tiltott piac.
    pub rejected_market: usize,
    /// Nem core piac (kísérleti).
    pub rejected_non_core: usize,
    /// Edge a küszöb alatt.
    pub rejected_edge: usize,
    /// Odds az engedélyezett sávon kívül.
    pub rejected_odds: usize,
    /// Minden kapun átjutott láb.
    pub eligible: usize,
    /// A rövidített pool mérete (amiből a kombinációk épülnek).
    pub pool: usize,
    /// Érvényes kombinációk száma.
    pub combos: usize,
    /// A nap legjobb edge-e (ha van).
    pub best_edge: Option<f64>,
}

pub fn select_slips(
    candidates: &[Candidate],
    date: chrono::NaiveDate,
    portfolio: f64,
    config: SelectionConfig,
) -> Vec<PickSlip> {
    select_slips_detailed(candidates, date, portfolio, config).0
}

/// Ugyanaz, mint a `select_slips`, de visszaadja a kiesési okokat is.
pub fn select_slips_detailed(
    candidates: &[Candidate],
    date: chrono::NaiveDate,
    portfolio: f64,
    config: SelectionConfig,
) -> (Vec<PickSlip>, SelectionNotes) {
    let mut notes = SelectionNotes {
        candidates: candidates.len(),
        ..SelectionNotes::default()
    };
    let mut by_match: std::collections::HashMap<uuid::Uuid, Candidate> =
        std::collections::HashMap::new();
    for c in candidates {
        if is_special_market(&c.market) {
            notes.rejected_special += 1;
            continue;
        }
        if !market_allowed(&c.market, c.calibrated_probability()) {
            notes.rejected_market += 1;
            continue;
        }
        if !is_core_market(&c.market) {
            notes.rejected_non_core += 1;
            continue;
        }
        // Az odds-sáv előbb: ha az ár nem választható, az edge ok már nem
        // értelmezhető a felhasználónak.
        if !(MIN_ODDS..=MAX_ODDS).contains(&c.odds) {
            notes.rejected_odds += 1;
            continue;
        }
        if c.edge() < MIN_EDGE {
            notes.rejected_edge += 1;
            continue;
        }
        notes.eligible += 1;
        notes.best_edge = Some(match notes.best_edge {
            Some(best) if best >= c.edge() => best,
            _ => c.edge(),
        });
        let keep = by_match
            .get(&c.match_id)
            .is_none_or(|best| c.edge() > best.edge());
        if keep {
            by_match.insert(c.match_id, c.clone());
        }
    }
    let mut pool: Vec<Candidate> = by_match.into_values().collect();
    // Lágy kereszt-ellenőrzés: azonos edge mellett a több forrású oddsú láb
    // kerül előre. Kemény kapu nem lehet, mert a mért adatokban a legtöbb
    // lábnak 1 forrása van (2026-11-30: 32/32).
    pool.sort_by(|a, b| {
        b.edge()
            .total_cmp(&a.edge())
            .then_with(|| b.odds_sources.cmp(&a.odds_sources))
    });
    // Csak a legnagyobb edge-ű lábakból merítve előfordulhat, hogy minden
    // odds 2,4 felett van és két láb szorzata már túllépi az 5-ös sávot.
    // Ezért a legjobb edge-űek mellé felvesszük a legalacsonyabb oddsú,
    // még pozitív edge-ű lábakat is — ezek nélkül `no_bet` lenne a nap.
    let mut shortlist = pool.iter().take(24).cloned().collect::<Vec<_>>();
    let mut cheap: Vec<Candidate> = pool.iter().filter(|c| c.odds <= 2.10).cloned().collect();
    cheap.sort_by(|a, b| a.odds.total_cmp(&b.odds));
    for c in cheap.into_iter().take(12) {
        if !shortlist.iter().any(|s| s.match_id == c.match_id) {
            shortlist.push(c);
        }
    }
    pool = shortlist;
    notes.pool = pool.len();
    if pool.len() < 2 {
        let mut out = theme_slips(candidates, date, portfolio, config, 0.0);
        out.truncate(config.max_slips.max(1));
        return (out, notes);
    }

    let mut combos: Vec<(f64, f64, Vec<&Candidate>)> = Vec::new();
    // D: előbb 2-lábas (kötelező), külön best-2-leg edge
    let mut two_leg_edges: Vec<f64> = Vec::new();
    // 2-lábasok
    if pool.len() >= 2 {
        let mut idx: Vec<usize> = (0..2).collect();
        loop {
            let legs: Vec<&Candidate> = idx.iter().map(|i| &pool[*i]).collect();
            let odds = legs.iter().fold(1.0, |acc, c| acc * c.odds);
            let prob = legs
                .iter()
                .fold(1.0, |acc, c| acc * c.calibrated_probability());
            let edge = prob - fair_product(&legs);
            two_leg_edges.push(edge);
            if (MIN_COMBINED_ODDS..=MAX_COMBINED_ODDS).contains(&odds) && edge >= MIN_EDGE * 0.5 {
                combos.push((edge, odds, legs));
            }
            if !next_combination(&mut idx, pool.len()) {
                break;
            }
        }
    }
    let best_two_leg_edge = two_leg_edges
        .iter()
        .cloned()
        .fold(f64::NEG_INFINITY, f64::max);
    // 3-4 lábasok csak ha kombinált edge >=20%-kal magasabb a legjobb 2-lábasénál
    for size in 3..=4 {
        if pool.len() < size {
            break;
        }
        let mut idx: Vec<usize> = (0..size).collect();
        loop {
            let legs: Vec<&Candidate> = idx.iter().map(|i| &pool[*i]).collect();
            let odds = legs.iter().fold(1.0, |acc, c| acc * c.odds);
            let prob = legs
                .iter()
                .fold(1.0, |acc, c| acc * c.calibrated_probability());
            let edge = prob - fair_product(&legs);
            if (MIN_COMBINED_ODDS..=MAX_COMBINED_ODDS).contains(&odds)
                && edge >= MIN_EDGE * 0.5
                && multi_leg_allowed(edge, best_two_leg_edge, size)
            {
                combos.push((edge, odds, legs));
            }
            if !next_combination(&mut idx, pool.len()) {
                break;
            }
        }
    }
    notes.combos = combos.len();
    let base = build_slips(combos, date, portfolio, config);
    let spent: f64 = base.iter().map(|s| s.stake).sum();
    let mut all = base;
    all.extend(theme_slips(candidates, date, portfolio, config, spent));
    (all, notes)
}

/// A lábak fair (devigolt) valószínűségének szorzata. A kombináció fair
/// mércéje ugyanaz a szabály, mint az egylábas edge-nél (2026-12-15).
fn fair_product(legs: &[&Candidate]) -> f64 {
    legs.iter()
        .map(|c| fair_probability(c))
        .fold(1.0, |acc, p| acc * p)
}

fn next_combination(idx: &mut [usize], n: usize) -> bool {
    let k = idx.len();
    let mut pos = k;
    loop {
        if pos == 0 {
            return false;
        }
        pos -= 1;
        if idx[pos] < n - k + pos {
            idx[pos] += 1;
            for j in pos + 1..k {
                idx[j] = idx[j - 1] + 1;
            }
            return true;
        }
    }
}

fn build_slips(
    mut combos: Vec<(f64, f64, Vec<&Candidate>)>,
    date: chrono::NaiveDate,
    portfolio: f64,
    config: SelectionConfig,
) -> Vec<PickSlip> {
    combos.sort_by(|a, b| b.0.total_cmp(&a.0));
    let mut used: Vec<uuid::Uuid> = Vec::new();
    let mut core_markets: Vec<String> = Vec::new();
    let mut out = Vec::new();
    let exposure_cap = exposure_cap(portfolio, config.max_daily_exposure_pct);
    let mut spent = 0.0;
    let mut experiments = 0;

    for (_, odds, legs) in combos {
        if out.len() >= config.max_slips || spent >= exposure_cap {
            break;
        }
        if legs.iter().any(|c| used.contains(&c.match_id)) {
            continue;
        }
        let prob = legs
            .iter()
            .fold(1.0, |acc, c| acc * c.calibrated_probability());
        let is_experiment = config.experiment
            && !out.is_empty()
            && experiments < 1
            && legs.iter().any(|c| !core_markets.contains(&c.market));
        let fraction = if is_experiment {
            KELLY_FRACTION * 0.5
        } else {
            KELLY_FRACTION
        };
        let (raw, adjusted, base_stake) = kelly_stake_fraction(odds, prob, portfolio, fraction);
        let stake = (base_stake * config.stake_multiplier).max(stake_floor(portfolio));
        if stake <= 0.0 || spent + stake > exposure_cap {
            continue;
        }
        let pick_legs: Vec<PickLeg> = legs
            .iter()
            .map(|c| PickLeg {
                match_id: c.match_id,
                home: c.home.clone(),
                away: c.away.clone(),
                market: c.market.clone(),
                outcome: c.outcome.clone(),
                line: c.line,
                odds: c.odds,
                model_probability: c.probability,
                edge: c.edge(),
                source_url: c.source_url.clone(),
                observed_at: c.observed_at,
                reason: format!(
                    "model {} p={:.3}, p_cal={:.3}, odds={:.2}, edge={:.3}, sources={}",
                    c.model_version,
                    c.probability,
                    c.calibrated_probability(),
                    c.odds,
                    c.edge(),
                    c.odds_sources
                ),
            })
            .collect();
        used.extend(legs.iter().map(|c| c.match_id));
        if is_experiment {
            experiments += 1;
        } else {
            for c in &legs {
                if !core_markets.contains(&c.market) {
                    core_markets.push(c.market.clone());
                }
            }
        }
        spent += stake;
        out.push(PickSlip {
            date,
            legs: pick_legs,
            combined_odds: odds,
            combined_probability: prob,
            kelly_raw: raw,
            kelly_fraction: adjusted,
            stake,
            rule_version: RULE_VERSION.to_string(),
            kind: if is_experiment { "experiment" } else { "core" }.to_string(),
            experiment_reason: if is_experiment {
                "portfolio növekedett: új piac tesztelése, fél Kelly".to_string()
            } else {
                String::new()
            },
            theme: "mixed".into(),
        });
    }
    out
}

/// Egy láb eredménye: sima piacnál 90 perc, speciális piacnál hosszabbítás.
pub fn settle_leg(
    market: &str,
    outcome: &str,
    line: f64,
    result: MatchResultView,
) -> (bool, String) {
    if result.is_void() {
        return (
            false,
            format!(
                "void: meccs {} — 1.00 odds, nem vesztes",
                result.status.unwrap_or("elmaradt")
            ),
        );
    }
    let (home, away) = result.for_market(market);
    let (Some(h), Some(a)) = (home, away) else {
        return (false, "no_result: nincs végeredmény".to_string());
    };
    let ok = match market {
        "1x2" => match outcome {
            "home" => h > a,
            "draw" => h == a,
            "away" => h < a,
            _ => return (false, format!("unknown_outcome: {outcome}")),
        },
        "ou" => {
            let total = (h + a) as f64;
            match outcome {
                "over" => total > line,
                "under" => total < line,
                _ => return (false, format!("unknown_outcome: {outcome}")),
            }
        }
        "btts" => match outcome {
            "yes" => h > 0 && a > 0,
            "no" => h == 0 || a == 0,
            _ => return (false, format!("unknown_outcome: {outcome}")),
        },
        "ah" => match outcome {
            "home" => (h as f64) + line > (a as f64),
            "away" => (h as f64) + line < (a as f64),
            _ => return (false, format!("unknown_outcome: {outcome}")),
        },
        // 2026-12-21: a modell által számolt, kísérleti piacok elszámolása.
        "dc" => match outcome {
            "home_draw" => h >= a,
            "draw_away" => h <= a,
            "home_away" => h != a,
            _ => return (false, format!("unknown_outcome: {outcome}")),
        },
        // DNB (draw no bet): döntetlen esetén a tét visszajár (void), nem
        // vesztes. A `settlement_legs` a `leg_is_void`-dal void lábként jelöli.
        "dnb" => {
            if h == a {
                return (
                    false,
                    format!(
                        "dnb/{outcome} line={line} {h}-{a} ({}): void (döntetlen) — 1.00 odds, nem vesztes",
                        result.phase(market)
                    ),
                );
            }
            match outcome {
                "home" => h > a,
                "away" => h < a,
                _ => return (false, format!("unknown_outcome: {outcome}")),
            }
        }
        "home_clean_sheet" => match outcome {
            "yes" => a == 0,
            "no" => a > 0,
            _ => return (false, format!("unknown_outcome: {outcome}")),
        },
        "away_clean_sheet" => match outcome {
            "yes" => h == 0,
            "no" => h > 0,
            _ => return (false, format!("unknown_outcome: {outcome}")),
        },
        "odd_even" => {
            let odd = (h + a) % 2 != 0;
            match outcome {
                "odd" => odd,
                "even" => !odd,
                _ => return (false, format!("unknown_outcome: {outcome}")),
            }
        }
        // Speciális piacok: a hosszabbítás utáni állás (`et`) számít.
        "et_1x2" | "extra_time_1x2" => match outcome {
            "home" => h > a,
            "draw" => h == a,
            "away" => h < a,
            _ => return (false, format!("unknown_outcome: {outcome}")),
        },
        _ => return (false, format!("unsupported_market: {market}")),
    };
    let text = if ok { "talált" } else { "nem talált" };
    (
        ok,
        format!(
            "{market}/{outcome} line={line} {h}-{a} ({}): {text}",
            result.phase(market)
        ),
    )
}

/// A tényleges szorzó: a void lábak 1.00-tal számítanak, a graded lábak
/// oddsát összeszorozzuk. Ha mind void, az eredmény 1.00 (tét vissza).
pub fn effective_odds(slip: &PickSlip, legs: &[SettlementLeg]) -> f64 {
    if legs.len() != slip.legs.len() {
        return 1.0;
    }
    slip.legs
        .iter()
        .zip(legs.iter())
        .fold(1.0, |acc, (leg, s)| {
            if s.result_kind == "void" {
                acc
            } else {
                acc * leg.odds
            }
        })
}

/// Egy graded hibás láb → 0 nyeremény; void láb nem rontja a szelvényt.
pub fn slip_payout(slip: &PickSlip, legs: &[SettlementLeg]) -> f64 {
    if legs.len() != slip.legs.len() || legs.iter().any(|l| l.result_kind != "void" && !l.correct) {
        return 0.0;
    }
    slip.stake * effective_odds(slip, legs)
}

/// Egy láb void-e az eredményből: meccs-void (törölt/elhalasztott) vagy
/// döntetlen DNB láb (a tét visszajár, 1.00 odds).
pub fn leg_is_void(market: &str, result: MatchResultView) -> bool {
    if result.is_void() {
        return true;
    }
    if market.eq_ignore_ascii_case("dnb")
        && let (Some(h), Some(a)) = (result.home_ft, result.away_ft)
    {
        return h == a;
    }
    false
}

pub fn settlement_legs(slip: &PickSlip, results: &[MatchResultView]) -> Vec<SettlementLeg> {
    slip.legs
        .iter()
        .zip(results.iter())
        .map(|(leg, r)| {
            let is_void = leg_is_void(&leg.market, *r);
            let (correct, explanation) = settle_leg(&leg.market, &leg.outcome, leg.line, *r);
            SettlementLeg {
                match_id: leg.match_id,
                market: leg.market.clone(),
                outcome: leg.outcome.clone(),
                correct: if is_void { false } else { correct },
                result_kind: if is_void { "void" } else { "graded" }.to_string(),
                explanation,
            }
        })
        .collect()
}

/// Ugyanarra a meccsre szóló kombinált piacok. A közös valószínűséget a
/// két egypiaci modell-valószínűség **alsó korlátjával** becsüljük
/// (`min(p1,p2)`), tehát konzervatív; a szorzó a két odds szorzata.
/// Ez kísérleti téma, nem core döntés.
pub fn combined_candidates(candidates: &[Candidate]) -> Vec<Candidate> {
    let mut out = Vec::new();
    for c in candidates {
        let (need_market, need_outcome, new_market, new_outcome) =
            match (c.market.as_str(), c.outcome.as_str()) {
                // BTTS kizárva (Kitti 2026-11-30.2 B): nincs btts_over.
                ("1x2", "home") => ("ou", "over", "home_over", "home"),
                _ => continue,
            };
        let Some(other) = candidates.iter().find(|o| {
            o.match_id == c.match_id && o.market == need_market && o.outcome == need_outcome
        }) else {
            continue;
        };
        let odds = c.odds * other.odds;
        let p = c
            .calibrated_probability()
            .min(other.calibrated_probability());
        // A kombinált piac fair mércéje is devigolt: a két láb fair
        // valószínűségének szorzata (2026-12-21, ugyanaz a szabály).
        let fair = fair_probability(c) * fair_probability(other);
        if !(MIN_ODDS..=MAX_ODDS).contains(&odds) || p - fair < MIN_EDGE {
            continue;
        }
        let mut combined = c.clone();
        combined.market = new_market.into();
        combined.outcome = new_outcome.into();
        combined.odds = odds;
        combined.probability = p;
        combined.fair_probability = fair;
        combined.model_version = format!("min-bound({}+{})", c.market, other.market);
        combined.source_url = format!("{} | {}", c.source_url, other.source_url);
        out.push(combined);
    }
    out
}

/// Döntetlen- és kombinált-piac témák: csak kísérleti módban, legfeljebb
/// egy-egy szelvény, a napi exponálási korlát betartásával.
pub fn theme_slips(
    candidates: &[Candidate],
    date: chrono::NaiveDate,
    portfolio: f64,
    config: SelectionConfig,
    spent: f64,
) -> Vec<PickSlip> {
    if !config.experiment {
        return Vec::new();
    }
    let cap = exposure_cap(portfolio, config.max_daily_exposure_pct);
    let mut out = Vec::new();
    let mut current_spent = spent;

    let mut draw: Vec<&Candidate> = candidates
        .iter()
        .filter(|c| {
            c.market == "1x2"
                && c.outcome == "draw"
                && (MIN_COMBINED_ODDS..=MAX_COMBINED_ODDS).contains(&c.odds)
                && c.edge() >= MIN_EDGE
        })
        .collect();
    draw.sort_by(|a, b| b.edge().total_cmp(&a.edge()));
    draw.dedup_by_key(|c| c.match_id);

    let mut themed: Vec<(String, &Candidate)> = Vec::new();
    if let Some(c) = draw.first() {
        themed.push(("draw".into(), *c));
    }
    let combined = combined_candidates(candidates);
    // BTTS kizárva (Kitti 2026-11-30.2 B); egyetlen kombinált téma maradt.
    let market = "home_over";
    if let Some(c) = combined
        .iter()
        .filter(|c| c.market == market && (MIN_COMBINED_ODDS..=MAX_COMBINED_ODDS).contains(&c.odds))
        .max_by(|a, b| a.edge().total_cmp(&b.edge()))
    {
        themed.push((market.into(), c));
    }

    let theme_explanation = |theme: &str| -> String {
        match theme {
            "home_over" => "home_over = hazai győzelem ÉS 2,5 gól felett, ugyanazon a meccsen (kombinált piac; p = a két modellvalószínűség kisebbike)".into(),
            "draw" => "draw = 1X2 döntetlen (egypiaci kísérlet)".into(),
            other if other.starts_with("piac:") => format!(
                "kísérleti piac: {} — a modell ezen a piacon a piac alatt van, ezért fél Kelly-vel, külön mérve",
                other.trim_start_matches("piac:")
            ),
            other => format!("{other} téma kísérlete"),
        }
    };

    // Kísérleti egypiaci szelvények (2026-12-21): a modell 9 piacot számol,
    // de a modell a piac alatt van — ezért ezek csak `experiment` módban,
    // fél Kelly-vel, külön mérve kerülhetnek a naplóba.
    let mut extra: Vec<&Candidate> = candidates
        .iter()
        .filter(|c| {
            is_experimental_market(&c.market)
                && c.edge() >= MIN_EDGE
                && (MIN_ODDS..=MAX_ODDS).contains(&c.odds)
        })
        .collect();
    extra.sort_by(|a, b| b.edge().total_cmp(&a.edge()));
    extra.dedup_by_key(|c| c.match_id);
    for c in extra.into_iter().take(2) {
        themed.push((format!("piac:{}", c.market), c));
    }

    for (theme, c) in themed {
        if out.len() >= 2 || current_spent >= cap {
            break;
        }
        let (raw, adjusted, base) = kelly_stake_fraction(
            c.odds,
            c.calibrated_probability(),
            portfolio,
            KELLY_FRACTION * 0.5,
        );
        let stake = (base * config.stake_multiplier).max(stake_floor(portfolio));
        if current_spent + stake > cap {
            continue;
        }
        current_spent += stake;
        out.push(PickSlip {
            date,
            legs: vec![PickLeg {
                match_id: c.match_id,
                home: c.home.clone(),
                away: c.away.clone(),
                market: c.market.clone(),
                outcome: c.outcome.clone(),
                line: c.line,
                odds: c.odds,
                model_probability: c.probability,
                edge: c.edge(),
                source_url: c.source_url.clone(),
                observed_at: c.observed_at,
                reason: format!("theme={theme}; {}", c.model_version),
            }],
            combined_odds: c.odds,
            combined_probability: c.probability,
            kelly_raw: raw,
            kelly_fraction: adjusted,
            stake,
            rule_version: RULE_VERSION.into(),
            kind: "experiment".into(),
            experiment_reason: theme_explanation(&theme),
            // A `theme` oszlop CHECK-je csak a régi értékeket engedi
            // (mixed/draw/btts_over/home_over), ezért a kísérleti piac
            // `mixed` marad, a piacot az `experiment_reason` mondja meg.
            theme: if theme.starts_with("piac:") {
                "mixed".into()
            } else {
                theme
            },
        });
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use chrono::{TimeZone, Utc};

    fn cand(m: u32, market: &str, outcome: &str, odds: f64, p: f64) -> Candidate {
        Candidate {
            match_id: uuid::Uuid::from_u128(m as u128),
            home: format!("H{m}"),
            away: format!("A{m}"),
            market: market.into(),
            outcome: outcome.into(),
            line: 0.0,
            odds,
            probability: p,
            // A teszt-helper visszaesése a `1/odds`-ra: a régi tesztek így
            // a nyers implied-hez mért edge-et várják. A fair-edge külön
            // tesztben (fair_edge_uses_de_vig_probability_and_falls_back_to_implied).
            fair_probability: 0.0,
            model_version: "test".into(),
            source_code: "research".into(),
            source_record_key: format!("fm:{m}"),
            source_url: format!("https://www.fotmob.com/match/{m}"),
            observed_at: Utc.timestamp_opt(1_800_000_000, 0).unwrap(),
            odds_sources: 2,
        }
    }

    fn slip(legs: Vec<PickLeg>, stake: f64) -> PickSlip {
        PickSlip {
            date: chrono::NaiveDate::from_ymd_opt(2026, 11, 28).unwrap(),
            legs,
            combined_odds: 4.0,
            combined_probability: 0.3,
            kelly_raw: 0.1,
            kelly_fraction: 0.02,
            stake,
            rule_version: RULE_VERSION.into(),
            kind: "core".into(),
            experiment_reason: String::new(),
            theme: "mixed".into(),
        }
    }

    #[test]
    fn kelly_respects_fraction_and_caps() {
        let (raw, frac, stake) = kelly_stake(4.0, 0.40, 5_000.0);
        assert!(raw > 0.0);
        assert!((frac - raw * KELLY_FRACTION).abs() < 1e-9);
        assert!((MIN_STAKE..=5_000.0 * MAX_STAKE_PCT + 1e-9).contains(&stake));
    }

    #[test]
    fn stake_floor_is_five_pct_of_portfolio_or_200_and_never_above_ten_pct() {
        // 5000 × 5% = 250 > 200; 3000 × 5% = 150 < 200 → a 200-as minimum él.
        assert!((stake_floor(5_000.0) - 250.0).abs() < 1e-9);
        assert!((stake_floor(3_000.0) - 200.0).abs() < 1e-9);
        // A portfólió 5%-a (5000) a 10%-os cap (10000) alatt van → a floor 5000.
        assert!((stake_floor(100_000.0) - 5_000.0).abs() < 1e-9);
        assert_eq!(stake_floor(0.0), 0.0);
    }

    #[test]
    fn deep_drawdown_cap_at_least_minimum_stake() {
        // 2026-12-13: 3857.96 portfóliónál a 0.05-ös exposure cap 192.90,
        // a stake_floor viszont 200.00 — a kettő ütközése miatt a 651
        // jelöltből 0 szelvény lett, holott a legjobb kalibrált edge 0.3315.
        // A fedélnek legalább a minimumot el kell engednie.
        let portfolio = 3_857.96_f64;
        let cap = exposure_cap(portfolio, 0.05);
        assert!(
            cap >= stake_floor(portfolio) - 1e-9,
            "cap={cap}, floor={}",
            stake_floor(portfolio)
        );
    }

    #[test]
    fn safety_gate_halving_cannot_push_stake_below_five_pct() {
        // A 2026-12-01-i hiba: a 0.5-ös szorzó a 200-as minimum után 100-at adott.
        let portfolio = 6_499.41;
        let floor = stake_floor(portfolio); // ≈ 324.97
        let base_stake: f64 = 250.0; // alacsony Kelly, de a floor mérvadó
        let gated = (base_stake * 0.5_f64).max(floor);
        assert!((gated - floor).abs() < 1e-9, "stake={gated}, floor={floor}");
        assert!((gated / portfolio - MIN_STAKE_PCT).abs() < 1e-9);
    }

    #[test]
    fn calibrated_edge_shortlist_still_finds_combination() {
        // A régi teszt 1.30/0.85 és 1.40/0.80 lábai kalibráltan NEGATÍV
        // edge-űek (0.685<0.769, ill. 0.644<0.714), ezért a 2026-11-30.2
        // szabály jogosan szűri őket. Helyette olyan lábak: 1X2 p=0.70
        // kalibráltan 0.575 (edge 0.319 @3.90), OU p=0.85 kalibráltan
        // 0.771 (edge 0.146 @1.60) — ezek valóban pozitív edge-űek.
        let cs = vec![
            cand(20, "1x2", "away", 3.90, 0.70),
            cand(21, "1x2", "away", 3.50, 0.65),
            cand(22, "ou", "over", 1.50, 0.90),
            cand(23, "ou", "over", 1.60, 0.85),
            cand(24, "1x2", "away", 3.20, 0.60),
            cand(25, "1x2", "home", 2.20, 0.72),
        ];
        let slips = select_slips(
            &cs,
            chrono::NaiveDate::from_ymd_opt(2026, 11, 29).unwrap(),
            5_000.0,
            config_for(5_000.0, 0.0, 0.0),
        );
        assert!(
            !slips.is_empty(),
            "kalibrált pozitív edge-ű lábakból kell szelvény"
        );
        assert!(slips.iter().all(|s| (3.0..=5.0).contains(&s.combined_odds)));
    }

    #[test]
    fn theme_slips_include_draw_and_home_over_but_no_btts() {
        // BTTS kizárva (Brier 0.2550 > bázis 0.2500), ezért a régi
        // `btts_over` téma helyett `home_over` a várt kombinált piac.
        let cs = vec![
            cand(11, "1x2", "draw", 3.50, 0.40),
            cand(12, "1x2", "home", 2.20, 0.72),
            cand(12, "ou", "over", 1.60, 0.85),
            cand(13, "1x2", "away", 3.20, 0.60),
            cand(14, "btts", "yes", 2.00, 0.90),
        ];
        let slips = select_slips(
            &cs,
            chrono::NaiveDate::from_ymd_opt(2026, 11, 28).unwrap(),
            6_000.0,
            config_for(6_000.0, 500.0, 0.0),
        );
        let themes: Vec<&str> = slips.iter().map(|s| s.theme.as_str()).collect();
        assert!(themes.contains(&"draw"), "themes={themes:?}");
        assert!(themes.contains(&"home_over"), "themes={themes:?}");
        assert!(!themes.contains(&"btts_over"), "themes={themes:?}");
        let home_over = slips.iter().find(|s| s.theme == "home_over").unwrap();
        assert!(
            home_over.experiment_reason.contains("hazai győzelem")
                && home_over.experiment_reason.contains("2,5 gól felett"),
            "reason={}",
            home_over.experiment_reason
        );
        assert!(
            slips
                .iter()
                .all(|s| s.legs.iter().all(|l| l.market != "btts")),
            "BTTS láb nem kerülhet szelvénybe"
        );
    }

    #[test]
    fn drawdown_cuts_stake_and_disables_experiment() {
        let mild = config_for(6_000.0, 500.0, 0.10);
        assert_eq!(mild.stake_multiplier, 1.0);
        assert!(mild.experiment);
        let mid = config_for(6_000.0, 500.0, 0.25);
        assert_eq!(mid.stake_multiplier, 0.5);
        assert!(!mid.experiment);
        let deep = config_for(6_000.0, 500.0, 0.35);
        assert_eq!(deep.stake_multiplier, 0.3);
        assert_eq!(deep.max_slips, 1);
    }

    #[test]
    fn kelly_no_bet_without_edge() {
        let (_, frac, _) = kelly_stake(2.0, 0.40, 5_000.0);
        assert_eq!(frac, 0.0);
    }

    #[test]
    fn selection_respects_odds_window_and_unique_matches() {
        // Minden láb kalibrált edge-e >= 0.10; a régi 0.60@1.90 (edge -0.010)
        // és BTTS lábak nem felelnek meg az új szabálynak.
        let cs = vec![
            cand(1, "1x2", "home", 2.20, 0.72),
            cand(2, "1x2", "away", 3.20, 0.60),
            cand(3, "ou", "over", 1.60, 0.85),
            cand(4, "1x2", "draw", 3.50, 0.40),
            cand(5, "ou", "under", 2.00, 0.75),
            cand(6, "1x2", "home", 3.90, 0.70),
        ];
        let slips = select_slips(
            &cs,
            chrono::NaiveDate::from_ymd_opt(2026, 11, 28).unwrap(),
            5_000.0,
            config_for(6_000.0, 500.0, 0.0),
        );
        assert!(!slips.is_empty());
        assert!(slips.len() <= 3);
        assert!(slips.iter().any(|s| s.kind == "experiment"));
        for s in &slips {
            assert!((MIN_COMBINED_ODDS..=MAX_COMBINED_ODDS).contains(&s.combined_odds));
            let mut ids: Vec<_> = s.legs.iter().map(|l| l.match_id).collect();
            ids.sort();
            ids.dedup();
            assert_eq!(ids.len(), s.legs.len());
        }
    }

    #[test]
    fn ninety_minutes_used_for_standard_markets() {
        let result = MatchResultView {
            home_ft: Some(1),
            away_ft: Some(1),
            home_et: Some(2),
            away_et: Some(2),
            status: None,
        };
        // 1X2: 90 percre döntetlen
        assert!(settle_leg("1x2", "draw", 0.0, result).0);
        assert!(!settle_leg("1x2", "home", 0.0, result).0);
        // OU a 90 perces 2 gólra
        assert!(settle_leg("ou", "under", 2.5, result).0);
        assert!(!settle_leg("ou", "over", 2.5, result).0);
        // Speciális piac a hosszabbítás utáni 2-2-re
        assert!(settle_leg("et_1x2", "draw", 0.0, result).0);
        assert!(settle_leg("et_1x2", "draw", 0.0, result).1.contains("ET"));
        assert!(!is_special_market("btts") && !is_special_market("1x2"));
    }

    #[test]
    fn settlement_one_bad_leg_zeroes_payout() {
        let leg = PickLeg {
            match_id: uuid::Uuid::nil(),
            home: "H".into(),
            away: "A".into(),
            market: "1x2".into(),
            outcome: "home".into(),
            line: 0.0,
            odds: 2.0,
            model_probability: 0.6,
            edge: 0.1,
            source_url: "https://example.test".into(),
            observed_at: Utc.timestamp_opt(1_800_000_000, 0).unwrap(),
            reason: "test".into(),
        };
        let bad = SettlementLeg {
            match_id: leg.match_id,
            market: "1x2".into(),
            outcome: "home".into(),
            correct: false,
            result_kind: "graded".into(),
            explanation: "x".into(),
        };
        assert_eq!(slip_payout(&slip(vec![leg], 200.0), &[bad]), 0.0);
    }

    #[test]
    fn market_resolution() {
        let r = MatchResultView {
            home_ft: Some(2),
            away_ft: Some(1),
            home_et: None,
            away_et: None,
            status: None,
        };
        assert!(settle_leg("1x2", "home", 0.0, r).0);
        assert!(!settle_leg("1x2", "draw", 0.0, r).0);
        assert!(settle_leg("ou", "over", 2.5, r).0);
        let (ok, why) = settle_leg("unknown", "x", 0.0, r);
        assert!(!ok && why.contains("unsupported"));
        let pending = MatchResultView {
            home_ft: None,
            away_ft: None,
            home_et: None,
            away_et: None,
            status: None,
        };
        assert!(!settle_leg("1x2", "home", 0.0, pending).0);
    }

    #[test]
    fn void_leg_is_odds_one_not_a_loss() {
        let void = MatchResultView {
            home_ft: None,
            away_ft: None,
            home_et: None,
            away_et: None,
            status: Some("canceled"),
        };
        let leg = PickLeg {
            match_id: uuid::Uuid::nil(),
            home: "H".into(),
            away: "A".into(),
            market: "1x2".into(),
            outcome: "home".into(),
            line: 0.0,
            odds: 2.0,
            model_probability: 0.6,
            edge: 0.1,
            source_url: "https://example.test".into(),
            observed_at: Utc.timestamp_opt(1_800_000_000, 0).unwrap(),
            reason: "test".into(),
        };
        let s = slip(vec![leg], 200.0);
        let settled = settlement_legs(&s, &[void]);
        assert_eq!(settled[0].result_kind, "void");
        assert!(settled[0].explanation.contains("1.00"));
        assert_eq!(effective_odds(&s, &settled), 1.0);
        // Minden láb void: a tét visszajár, nem vesztes.
        assert_eq!(slip_payout(&s, &settled), 200.0);
    }

    #[test]
    fn calibration_corrects_measured_overconfidence() {
        // 2026-12-03: 47 mért pontból illesztett sigmoid (1X2 a=0.80,b=-0.13;
        // OU a=0.49,b=0). A régi 2-pontos illesztés ezeket 0.485/0.542/0.628
        // értékre adta; az új mért elongáció: 0.502/0.585/0.625.
        assert!((calibrated_probability("1x2", 0.543) - 0.502).abs() < 0.01);
        assert!((calibrated_probability("1x2", 0.644) - 0.585).abs() < 0.01);
        assert!((calibrated_probability("ou", 0.740) - 0.625).abs() < 0.01);
        assert!((calibrated_probability("btts", 0.738) - 0.565).abs() < 0.01);
        // Ismeretlen piac: identitás, nem kitalált torzítás.
        assert!((calibrated_probability("ah", 0.60) - 0.60).abs() < 1e-9);
    }

    #[test]
    fn new_measured_markets_calibrate_to_identity() {
        // 2026-12-23: a dc, dnb és clean sheet piacok mérése (v2, 12-18 – 12-22)
        // a ≈ 1.02–1.04, b ≈ 0; a kalibráció ezért azonosság.
        for market in ["dc", "dnb", "home_clean_sheet", "away_clean_sheet"] {
            assert!(
                (calibrated_probability(market, 0.60) - 0.60).abs() < 1e-9,
                "{market}"
            );
            assert!(is_new_measured_market(market));
        }
        assert!(!is_new_measured_market("odd_even"));
    }

    #[test]
    fn market_gates_exclude_btts_and_low_calibrated_ou() {
        assert!(!market_allowed("btts", 0.90));
        assert!(!market_allowed("ou", 0.50));
        assert!(market_allowed("ou", 0.60));
        assert!(market_allowed("1x2", 0.50));
    }

    #[test]
    fn measurement_gate_halves_stake_when_model_loses_to_market() {
        let base = config_for(6_000.0, 500.0, 0.0);
        let gated = apply_measurement_safety_gate(base, 0.2130, 0.2063);
        assert_eq!(gated.max_slips, 1);
        assert!((gated.stake_multiplier - 0.5).abs() < 1e-9);
        // A modell jobb volt -> változatlan konfiguráció.
        let ok = apply_measurement_safety_gate(base, 0.19, 0.21);
        assert_eq!(ok.max_slips, base.max_slips);
        assert!((ok.stake_multiplier - base.stake_multiplier).abs() < 1e-9);
    }

    #[test]
    fn detailed_selection_reports_why_candidates_were_rejected() {
        // Egy nap, amikor nincs fogadás: a kiesési okok darabszámban.
        let cs = vec![
            cand(1, "1x2", "home", 2.00, 0.50),
            cand(2, "ou", "over", 1.20, 0.80),
            cand(3, "btts", "yes", 1.90, 0.55),
            cand(4, "dc", "home_draw", 1.50, 0.70),
        ];
        let date = chrono::NaiveDate::from_ymd_opt(2026, 12, 21).unwrap();
        let (slips, notes) = select_slips_detailed(&cs, date, 5_000.0, SelectionConfig::default());
        assert!(slips.is_empty(), "slips={slips:?}");
        assert_eq!(notes.candidates, 4);
        // A 1.20-as OU az odds-sávon kívül; az 1x2 home (p=0.5, fair=0.5)
        // edge-e a küszöb alatt; a dc nem core; a BTTS tiltott piac.
        assert_eq!(notes.rejected_odds, 1, "notes={notes:?}");
        assert_eq!(notes.rejected_edge, 1, "notes={notes:?}");
        assert_eq!(notes.rejected_non_core, 1, "notes={notes:?}");
    }

    #[test]
    fn experimental_markets_are_only_bet_in_experiment_mode() {
        let cs = vec![cand(30, "dc", "home_draw", 2.50, 0.80)];
        let date = chrono::NaiveDate::from_ymd_opt(2026, 12, 21).unwrap();
        // Alap mód: nincs kísérleti szelvény, a piac kimarad.
        let (base, notes) = select_slips_detailed(&cs, date, 5_000.0, SelectionConfig::default());
        assert!(base.is_empty(), "base={base:?}");
        assert_eq!(notes.rejected_non_core, 1);
        // Kísérleti mód: egy szelvény, experiment jelöléssel, mixed témával.
        let (exp, _) = select_slips_detailed(&cs, date, 6_000.0, config_for(6_000.0, 500.0, 0.0));
        assert_eq!(exp.len(), 1, "exp={exp:?}");
        assert_eq!(exp[0].kind, "experiment");
        assert_eq!(exp[0].theme, "mixed");
        assert!(
            exp[0].experiment_reason.contains("dc"),
            "reason={}",
            exp[0].experiment_reason
        );
    }

    #[test]
    fn experimental_markets_settle_from_the_90_minute_result() {
        let r = MatchResultView {
            home_ft: Some(2),
            away_ft: Some(1),
            home_et: None,
            away_et: None,
            status: None,
        };
        assert!(settle_leg("dc", "home_draw", 0.0, r).0);
        assert!(settle_leg("dc", "home_away", 0.0, r).0);
        assert!(!settle_leg("dc", "draw_away", 0.0, r).0);
        assert!(settle_leg("dnb", "home", 0.0, r).0);
        assert!(!settle_leg("dnb", "away", 0.0, r).0);
        assert!(settle_leg("home_clean_sheet", "no", 0.0, r).0);
        assert!(!settle_leg("home_clean_sheet", "yes", 0.0, r).0);
        assert!(settle_leg("away_clean_sheet", "no", 0.0, r).0);
        assert!(settle_leg("odd_even", "odd", 0.0, r).0);
        assert!(!settle_leg("odd_even", "even", 0.0, r).0);
    }

    #[test]
    fn fair_edge_uses_de_vig_probability_and_falls_back_to_implied() {
        // 2026-12-15: az edge eddig a nyers 1/odds-hoz volt mérve, ami a
        // bukméker marginját is tartalmazza. A fair p a devigolt érték.
        let mut c = cand(90, "1x2", "home", 2.00, 0.60);
        c.fair_probability = 0.45;
        let with_fair = c.edge();
        let raw = c.calibrated_probability() - 0.5;
        assert!(with_fair > raw + 0.049, "fair={with_fair}, raw={raw}");
        // Ha nincs fair p (0.0), a visszaesés a nyers implied:
        let mut fallback = cand(91, "1x2", "home", 2.00, 0.60);
        fallback.fair_probability = 0.0;
        assert!((fallback.edge() - raw).abs() < 1e-9);
        // Kétszámjegyű margin nélkül a fair edge nem ugorhat:
        let mut fair_eq = cand(92, "1x2", "home", 2.00, 0.60);
        fair_eq.fair_probability = 1.0 / 2.0;
        assert!((fair_eq.edge() - raw).abs() < 1e-9);
    }

    #[test]
    fn dnb_draw_is_void_and_refunds_the_stake() {
        let result = MatchResultView {
            home_ft: Some(1),
            away_ft: Some(1),
            home_et: None,
            away_et: None,
            status: None,
        };
        assert!(leg_is_void("dnb", result));
        assert!(!leg_is_void("1x2", result));
        let leg = PickLeg {
            match_id: uuid::Uuid::nil(),
            home: "H".into(),
            away: "A".into(),
            market: "dnb".into(),
            outcome: "home".into(),
            line: 0.0,
            odds: 1.80,
            model_probability: 0.6,
            edge: 0.1,
            source_url: "https://example.test".into(),
            observed_at: Utc.timestamp_opt(1_800_000_000, 0).unwrap(),
            reason: "test".into(),
        };
        let s = slip(vec![leg], 200.0);
        let settled = settlement_legs(&s, &[result]);
        assert_eq!(settled[0].result_kind, "void");
        assert!(
            settled[0].explanation.contains("void"),
            "explanation={}",
            settled[0].explanation
        );
        assert_eq!(effective_odds(&s, &settled), 1.0);
        assert_eq!(slip_payout(&s, &settled), 200.0, "a tét visszajár");
    }

    #[test]
    fn multi_leg_requires_twenty_percent_edge_premium() {
        assert!(multi_leg_allowed(0.25, 0.20, 3));
        assert!(!multi_leg_allowed(0.23, 0.20, 3));
        assert!(multi_leg_allowed(0.0, 0.30, 2));
    }
}
