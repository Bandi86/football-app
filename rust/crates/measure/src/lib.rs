//! S196/S199/S203: offline mérési snapshot — piaci oddsra vagy rögzített
//! shadow predikciókra (a `market::MEASURED_MARKETS` piacaira). Csak olvasott
//! kanonikus adat; `apply` nélkül nem ír.
//!
//! Mérési szerződés: Wilson-intervallum a találati arányra és klaszterezett
//! bootstrap a páros Brier-különbséghez (versenyenként, 2000 iteráció).
//!
//! 2026-12-21: a logika a CLI-binből ide került, hogy a daemon (worker) is
//! hívhassa. A crate nem ír a kimenetre; a hívó kapja a `MeasureOutcome`
//! listát és ő dönt a megjelenítésről.

use anyhow::{Context, Result};
use chrono::NaiveDate;
use football_prediction::{as_of, margin, market, metrics};
use football_storage::repositories::analytics::{self, NewMeasurement};
use sha2::{Digest, Sha256};
use sqlx::PgPool;
use std::collections::{BTreeMap, HashMap};
use std::time::Instant;
use uuid::Uuid;

/// A piaci referencia verzió: ilyenkor a parancs a piaci oddsot önmagával
/// méri, nem a modellt.
pub const MARKET_MODEL: &str = "market-shin-v1";

/// (meccs, verseny, [(kimenetel, valószínűség)], vonal, hazai gólok, vendég gólok)
type MarketSample = (uuid::Uuid, uuid::Uuid, Vec<(String, f64)>, f64, i16, i16);

/// Egy piac mérésének eredménye. A mezők szándékosan a kimenet rendjét követik.
#[derive(Debug, Clone)]
pub struct MeasureReport {
    pub model_version: String,
    pub market: String,
    pub date_from: NaiveDate,
    pub date_to: NaiveDate,
    pub sample_size: usize,
    pub excluded: usize,
    pub brier: f64,
    pub brier_baseline: f64,
    pub brier_market: Option<f64>,
    pub difference: f64,
    pub ci_low: f64,
    pub ci_high: f64,
    pub log_loss: f64,
    pub top1_hits: usize,
    pub wilson_low: f64,
    pub wilson_high: f64,
    pub inputs_hash: String,
    /// Csak `apply` esetén: az `analytics.measurement` sor azonosítója.
    pub measurement_id: Option<Uuid>,
}

/// Riasztáshoz szükséges legkisebb minta; alatta a különbség zaj.
pub const MIN_ALERT_SAMPLE: usize = 100;
/// Alap ráhagyás a piaci Brierrel szembeni riasztáshoz: a modell kicsit
/// rosszabb a piacnál, ezért csak ekkora különbség felett szól a riasztás.
pub const DEFAULT_ALERT_MARGIN: f64 = 0.02;

/// Mihez mérten rosszabb a piac.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AlertReference {
    /// A „nincs információ” bázis (`brier_baseline`).
    Baseline,
    /// A kickoff előtti de-vigelt piaci ár (`brier_market`).
    Market,
}

impl AlertReference {
    pub fn as_str(self) -> &'static str {
        match self {
            AlertReference::Baseline => "baseline",
            AlertReference::Market => "market",
        }
    }
}

/// Egy riasztás: a piac Brierje nagyobb (rosszabb), mint a referencia Brierje.
#[derive(Debug, Clone, PartialEq)]
pub struct MarketAlert {
    pub market: String,
    pub reference: AlertReference,
    pub brier: f64,
    pub reference_brier: f64,
    pub sample_size: usize,
}

/// Riasztások egy piac jelentésére: rosszabb a bázisnál (szigorúan), vagy
/// rosszabb a piaci Brierrel szemben `market_margin` ráhagyással
/// (`brier - brier_market > market_margin`). `MIN_ALERT_SAMPLE` alatt nincs
/// riasztás. Negatív ráhagyást nullázunk.
pub fn alerts(report: &MeasureReport, market_margin: f64) -> Vec<MarketAlert> {
    if report.sample_size < MIN_ALERT_SAMPLE {
        return Vec::new();
    }
    let margin = if market_margin.is_finite() {
        market_margin.max(0.0)
    } else {
        0.0
    };
    let mut out = Vec::new();
    if report.brier > report.brier_baseline {
        out.push(MarketAlert {
            market: report.market.clone(),
            reference: AlertReference::Baseline,
            brier: report.brier,
            reference_brier: report.brier_baseline,
            sample_size: report.sample_size,
        });
    }
    if let Some(market_brier) = report.brier_market
        && report.brier - market_brier > margin
    {
        out.push(MarketAlert {
            market: report.market.clone(),
            reference: AlertReference::Market,
            brier: report.brier,
            reference_brier: market_brier,
            sample_size: report.sample_size,
        });
    }
    out
}

/// Egy piac kimenete: vagy van mérhető minta, vagy nincs.
#[derive(Debug, Clone)]
pub enum MeasureOutcome {
    /// Az ablakban nincs mérhető minta; nem írunk sort.
    Empty {
        model_version: String,
        market: String,
        date_from: NaiveDate,
        date_to: NaiveDate,
    },
    Report(Box<MeasureReport>),
}

#[derive(Default)]
struct Accumulator {
    paired: Vec<metrics::PairedSample>,
    brier_sum: f64,
    baseline_sum: f64,
    market_sum: f64,
    market_count: usize,
    log_loss_sum: f64,
    hits: usize,
    excluded: usize,
}

impl Accumulator {
    fn add(
        &mut self,
        market: &str,
        probabilities: &[f64],
        market_probs: Option<&[f64]>,
        truth: &[bool],
        cluster: u64,
    ) {
        // A Brier a piac szabályát követi: a dc kiválasztásai nem kizáróak,
        // ezért ott a bináris Brier-ek átlaga (prediction::market::brier).
        let Some(brier) = market::brier(market, probabilities, truth) else {
            self.excluded += 1;
            return;
        };
        // A dc-nél kiválasztásonkénti bináris log-loss-átlag (összeg 2).
        let Some(ll) = market::log_loss(market, probabilities, truth) else {
            self.excluded += 1;
            return;
        };
        let Some(baseline) = market::baseline_probabilities(market, probabilities.len()) else {
            self.excluded += 1;
            return;
        };
        let Some(baseline_brier) = market::brier(market, &baseline, truth) else {
            self.excluded += 1;
            return;
        };
        if let Some(mp) = market_probs
            && let Some(mb) = market::brier(market, mp, truth)
        {
            self.market_sum += mb;
            self.market_count += 1;
        }
        // A dc-nél a legvalószínűbb kiválasztás találata számít.
        if market::top1_hit(market, probabilities, truth) {
            self.hits += 1;
        }
        self.paired.push(metrics::PairedSample {
            cluster,
            brier_a: brier,
            brier_b: baseline_brier,
        });
        self.brier_sum += brier;
        self.baseline_sum += baseline_brier;
        self.log_loss_sum += ll;
    }

    /// Előre kiszámolt (címkés vagy darabszám-piaci) pontszám rögzítése.
    fn add_labeled(
        &mut self,
        brier: f64,
        baseline_brier: f64,
        log_loss: f64,
        hit: bool,
        cluster: u64,
    ) {
        self.paired.push(metrics::PairedSample {
            cluster,
            brier_a: brier,
            brier_b: baseline_brier,
        });
        self.brier_sum += brier;
        self.baseline_sum += baseline_brier;
        self.log_loss_sum += log_loss;
        if hit {
            self.hits += 1;
        }
    }

    /// A minta nélküli eset kivételével kiszámolja a jelentést, és `apply`
    /// esetén rögzíti. `None` = nincs mérhető minta.
    fn finish(
        self,
        model_version: &str,
        market: &str,
        from: NaiveDate,
        to: NaiveDate,
    ) -> Result<Option<MeasureReport>> {
        if self.paired.is_empty() {
            return Ok(None);
        }
        let n = self.paired.len();
        let brier = self.brier_sum / n as f64;
        let baseline = self.baseline_sum / n as f64;
        // A piac-Brier csak akkor értelmes, ha van piaci minta. Ha nincs (OU/BTTS
        // záró odds hiányában), NULL marad — a modell saját Brier-jével kitölteni
        // hamis adat (2026-12-15: 157/235 sor bitre azonos volt).
        let market_brier = if self.market_count > 0 {
            Some(self.market_sum / self.market_count as f64)
        } else {
            None
        };
        let log_loss = self.log_loss_sum / n as f64;
        let bootstrap = metrics::cluster_bootstrap_difference(&self.paired, 2000, 42)
            .context("klaszterezett bootstrap")?;
        let (wilson_low, wilson_high) =
            metrics::wilson_interval(self.hits, n, 1.96).context("Wilson-intervallum")?;

        let report_json = serde_json::json!({
            "model_version": model_version, "market": market,
            "from": from, "to": to, "sample_size": n, "excluded": self.excluded,
            "brier_per_outcome": brier, "brier_baseline": baseline,
            "brier_market": market_brier, "difference": brier - baseline,
            "ci_low": bootstrap.ci_low, "ci_high": bootstrap.ci_high,
            "log_loss": log_loss, "top1_hits": self.hits,
            "wilson_low": wilson_low, "wilson_high": wilson_high,
        });
        let inputs_hash = hex::encode(Sha256::digest(serde_json::to_vec(&report_json)?));
        Ok(Some(MeasureReport {
            model_version: model_version.to_owned(),
            market: market.to_owned(),
            date_from: from,
            date_to: to,
            sample_size: n,
            excluded: self.excluded,
            brier,
            brier_baseline: baseline,
            brier_market: market_brier,
            difference: brier - baseline,
            ci_low: bootstrap.ci_low,
            ci_high: bootstrap.ci_high,
            log_loss,
            top1_hits: self.hits,
            wilson_low,
            wilson_high,
            inputs_hash,
            measurement_id: None,
        }))
    }
}

fn outcome_1x2(home: i16, away: i16) -> usize {
    if home > away {
        0
    } else if home == away {
        1
    } else {
        2
    }
}

fn cluster_of(id: uuid::Uuid) -> u64 {
    (id.as_u128() % (u64::MAX as u128)) as u64
}

async fn store(pool: &PgPool, report: &mut MeasureReport, apply: bool) -> Result<()> {
    if !apply {
        return Ok(());
    }
    let id = analytics::upsert_measurement(
        pool,
        &NewMeasurement {
            model_version: report.model_version.clone(),
            date_from: report.date_from,
            date_to: report.date_to,
            market: report.market.clone(),
            sample_size: report.sample_size as i32,
            brier: report.brier,
            brier_baseline: report.brier_baseline,
            brier_market: report.brier_market,
            difference: report.difference,
            ci_low: report.ci_low,
            ci_high: report.ci_high,
            log_loss: report.log_loss,
            wilson_low: report.wilson_low,
            wilson_high: report.wilson_high,
            inputs_hash: report.inputs_hash.clone(),
        },
    )
    .await?;
    report.measurement_id = Some(id);
    Ok(())
}

/// A jelentés naplózása: piaconként `debug`, a futás végén egy `info` sor.
/// A crate nem ír a kimenetre; a napló a hívó subscriberébe megy.
fn log_report(report: &MeasureReport) {
    tracing::debug!(
        market = %report.market,
        sample_size = report.sample_size,
        excluded = report.excluded,
        brier = report.brier,
        brier_baseline = report.brier_baseline,
        brier_market = ?report.brier_market,
        log_loss = report.log_loss,
        top1_hits = report.top1_hits,
        "predikció-mérés piaconként kész"
    );
}

/// A minta nélküli piacok naplózása (`debug`, mert a CLI-ben ez normál eset).
fn log_empty(model_version: &str, market: &str, from: NaiveDate, to: NaiveDate) {
    tracing::debug!(
        %model_version,
        market,
        date_from = %from,
        date_to = %to,
        "predikció-mérés: nincs mérhető minta"
    );
}

/// Lefuttatja a mérést a `from`–`to` ablakra, a `MEASURED_MARKETS` piacokra.
/// `apply` nélkül csak olvas. Piaconként egy `MeasureOutcome` elemet ad vissza.
pub async fn run(
    pool: &PgPool,
    from: NaiveDate,
    to: NaiveDate,
    model_version: Option<&str>,
    apply: bool,
) -> Result<Vec<MeasureOutcome>> {
    let started = Instant::now();
    let model_version = model_version.unwrap_or(MARKET_MODEL).to_owned();
    tracing::info!(
        %model_version,
        date_from = %from,
        date_to = %to,
        apply,
        "predikció-mérés indul"
    );
    let mut out = Vec::new();

    if model_version == MARKET_MODEL {
        let mut acc = Accumulator::default();
        for sample in &analytics::market_odds_samples(pool, from, to).await? {
            if !as_of::is_as_of(sample.captured_at, sample.kickoff_at) {
                acc.excluded += 1;
                continue;
            }
            let Some(p) =
                margin::shin_probabilities(&[sample.home_odds, sample.draw_odds, sample.away_odds])
            else {
                acc.excluded += 1;
                continue;
            };
            let probs = [p[0], p[1], p[2]];
            let mut truth = vec![false; 3];
            truth[outcome_1x2(sample.home_ft, sample.away_ft)] = true;
            acc.add(
                "1x2",
                &probs,
                Some(&probs),
                &truth,
                cluster_of(sample.competition_id),
            );
        }
        out.push(match acc.finish(&model_version, "1x2", from, to)? {
            Some(mut report) => {
                store(pool, &mut report, apply).await?;
                log_report(&report);
                MeasureOutcome::Report(Box::new(report))
            }
            None => {
                log_empty(&model_version, "1x2", from, to);
                MeasureOutcome::Empty {
                    model_version: model_version.clone(),
                    market: "1x2".to_owned(),
                    date_from: from,
                    date_to: to,
                }
            }
        });
        tracing::info!(
            %model_version,
            markets = out.len(),
            elapsed_ms = started.elapsed().as_millis() as u64,
            "predikció-mérés kész"
        );
        return Ok(out);
    }

    // Rögzített shadow predikciók: minden piac külön mérést kap.
    //
    // 2026-12-15: a piaci minta forrása a `stage.observation`
    // (`aspect='match_odds'`, időbélyeges sorozat) mindhárom piacra. A
    // `fact.odds_snapshot` egy sor (match, source), a záró quote-ok
    // `captured_at`-ja kickoff UTÁN van, ezért a `captured_at < kickoff_at`
    // szűrés csak ~9.4%-ot fedett (9791-ből 922) és a nagy ligákra torzított.
    // Most piaconként a legkésőbbi kickoff előtti match_odds payloadból
    // devigelünk; a piaci Brier így minden piacon valódi.
    let rows_all = analytics::prediction_market_samples(
        pool,
        &model_version,
        from,
        to,
        market::MEASURED_MARKETS,
    )
    .await?;
    // A szükséges piacok: amikhez van modell-sor a mintában.
    let mut wanted: BTreeMap<String, ()> = BTreeMap::new();
    for r in &rows_all {
        wanted.insert(r.market.clone(), ());
    }
    let mut market_by_market: HashMap<String, HashMap<uuid::Uuid, Vec<f64>>> = HashMap::new();
    for market in wanted.keys() {
        let mut by_match: HashMap<uuid::Uuid, Vec<f64>> = HashMap::new();
        for sample in analytics::observation_market_samples(pool, from, to, market).await? {
            // A harmadik szorzó csak a három kimenetelű piacokon (1x2, dc) jön.
            let mut prices = vec![sample.odds_a, sample.odds_b];
            if let Some(c) = sample.odds_c {
                prices.push(c);
            }
            // A dc-t a félösszegre normalizálja (`market::fair_probabilities`),
            // mert a kiválasztásai nem kizáróak.
            if let Some(p) = market::fair_probabilities(market.as_str(), &prices) {
                by_match.insert(sample.match_id, p);
            }
        }
        market_by_market.insert(market.clone(), by_match);
    }
    // A darabszám-piacok ténye a meccs statisztikájából jön (hiányzó érték
    // `None` → a minta kimarad, nem nulla).
    let mut count_totals: HashMap<uuid::Uuid, (Option<i32>, Option<i32>)> = HashMap::new();
    for row in &rows_all {
        let yellow = row.home_yellow.zip(row.away_yellow).map(|(h, a)| h + a);
        let corners = row.home_corners.zip(row.away_corners).map(|(h, a)| h + a);
        count_totals.insert(row.match_id, (yellow, corners));
    }
    let mut markets: BTreeMap<String, Vec<MarketSample>> = BTreeMap::new();
    for row in rows_all {
        markets.entry(row.market).or_default().push((
            row.match_id,
            row.competition_id,
            vec![(row.outcome, row.probability)],
            row.line,
            row.home_ft,
            row.away_ft,
        ));
    }
    // Ugyanazon meccs több kimenetelét összevonjuk.
    for samples in markets.values_mut() {
        let mut merged: Vec<MarketSample> = Vec::new();
        for (mid, cid, outcome, line, hg, ag) in samples.drain(..) {
            if let Some(existing) = merged.iter_mut().find(|m| m.0 == mid) {
                existing.2.extend(outcome);
            } else {
                merged.push((mid, cid, outcome, line, hg, ag));
            }
        }
        *samples = merged;
    }
    for (market_name, samples) in markets {
        // Pontos eredmény: dinamikus kimenetel-készlet (top 10 + other), a
        // valódi eredmény címkéje alapján mérve.
        if market_name == "exact_score" {
            let mut acc = Accumulator::default();
            for (mid, cid, outcomes, _line, hg, ag) in samples {
                let _ = mid;
                if outcomes.len() < 2 {
                    acc.excluded += 1;
                    continue;
                }
                let labels: Vec<String> = outcomes.iter().map(|(o, _)| o.clone()).collect();
                let probs: Vec<f64> = outcomes.iter().map(|(_, p)| *p).collect();
                let score = format!("{hg}-{ag}");
                let actual = if labels.iter().any(|label| label == &score) {
                    score
                } else {
                    "other".to_owned()
                };
                let (Some(brier), Some(ll), Some(base)) = (
                    market::labeled_brier(&probs, &labels, &actual),
                    market::labeled_log_loss(&probs, &labels, &actual),
                    market::labeled_baseline_brier(labels.len()),
                ) else {
                    acc.excluded += 1;
                    continue;
                };
                let best = probs
                    .iter()
                    .enumerate()
                    .max_by(|a, b| a.1.total_cmp(b.1))
                    .map(|(i, _)| labels[i].as_str());
                acc.add_labeled(
                    brier,
                    base,
                    ll,
                    best == Some(actual.as_str()),
                    cluster_of(cid),
                );
            }
            out.push(match acc.finish(&model_version, &market_name, from, to)? {
                Some(mut report) => {
                    store(pool, &mut report, apply).await?;
                    log_report(&report);
                    MeasureOutcome::Report(Box::new(report))
                }
                None => {
                    log_empty(&model_version, &market_name, from, to);
                    MeasureOutcome::Empty {
                        model_version: model_version.clone(),
                        market: market_name.clone(),
                        date_from: from,
                        date_to: to,
                    }
                }
            });
            continue;
        }
        let Some(names) = market::canonical_outcomes(&market_name) else {
            continue;
        };
        let mut acc = Accumulator::default();
        for (mid, cid, outcomes, line, hg, ag) in samples {
            let mut probs = Vec::with_capacity(names.len());
            let mut complete = true;
            for name in names {
                match outcomes.iter().find(|(outcome, _)| outcome == name) {
                    Some((_, p)) => probs.push(*p),
                    None => {
                        complete = false;
                        break;
                    }
                }
            }
            if !complete {
                acc.excluded += 1;
                continue;
            }
            // A lejátszott kimenetelek a 90 perces állásból, a Kitti Bot
            // elszámolásával egyezően (prediction::market::outcomes_true).
            // A dc-nél két kiválasztás is nyer, ezért vektor, nem index.
            // A sárgalap/szöglet ténye a meccs statisztikájából jön.
            let truth = if matches!(market_name.as_str(), "cards" | "corners") {
                let total = count_totals
                    .get(&mid)
                    .copied()
                    .and_then(|(yellow, corners)| {
                        if market_name == "cards" {
                            yellow
                        } else {
                            corners
                        }
                    });
                let Some(total) = total else {
                    acc.excluded += 1;
                    continue;
                };
                let Some(over) = market::settled_count(&market_name, "over", line, total) else {
                    acc.excluded += 1;
                    continue;
                };
                vec![over, !over]
            } else {
                let Some(truth) = market::outcomes_true(&market_name, line, hg, ag) else {
                    acc.excluded += 1;
                    continue;
                };
                truth
            };

            // A piaci összehasonlítás a kickoff előtti match_odds sorokból
            // származó de-vigelt valószínűségekkel történik (lásd a fenti
            // `observation_market_samples`-t); ha nincs ilyen, NULL marad.
            let market_probs = market_by_market
                .get(&market_name)
                .and_then(|by_match| by_match.get(&mid));
            acc.add(
                &market_name,
                &probs,
                market_probs.map(Vec::as_slice),
                &truth,
                cluster_of(cid),
            );
        }
        out.push(match acc.finish(&model_version, &market_name, from, to)? {
            Some(mut report) => {
                store(pool, &mut report, apply).await?;
                log_report(&report);
                MeasureOutcome::Report(Box::new(report))
            }
            None => {
                log_empty(&model_version, &market_name, from, to);
                MeasureOutcome::Empty {
                    model_version: model_version.clone(),
                    market: market_name.clone(),
                    date_from: from,
                    date_to: to,
                }
            }
        });
    }
    tracing::info!(
        %model_version,
        markets = out.len(),
        elapsed_ms = started.elapsed().as_millis() as u64,
        "predikció-mérés kész"
    );
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn day() -> NaiveDate {
        NaiveDate::from_ymd_opt(2026, 12, 18).unwrap()
    }

    #[test]
    fn empty_accumulator_gives_no_report() {
        let acc = Accumulator::default();
        let report = acc.finish("m", "1x2", day(), day()).unwrap();
        assert!(report.is_none(), "üres minta nem ad jelentést");
    }

    #[test]
    fn report_hash_is_stable_for_the_same_inputs() {
        let build = || {
            let mut acc = Accumulator::default();
            acc.add(
                "1x2",
                &[0.5, 0.3, 0.2],
                Some(&[0.45, 0.3, 0.25]),
                &[true, false, false],
                1,
            );
            acc.finish("m", "1x2", day(), day()).unwrap().unwrap()
        };
        let first = build();
        let second = build();
        assert_eq!(first.inputs_hash, second.inputs_hash);
        // (0.5−1)² + 0.3² + 0.2² = 0.38, osztva 3 kimenetellel.
        assert!((first.brier - 0.38 / 3.0).abs() < 1e-12);
        assert_eq!(first.sample_size, 1);
        assert_eq!(first.top1_hits, 1);
        assert!(first.measurement_id.is_none(), "apply nélkül nincs id");
    }

    fn report(brier: f64, baseline: f64, market: Option<f64>, sample: usize) -> MeasureReport {
        MeasureReport {
            model_version: "m".to_owned(),
            market: "1x2".to_owned(),
            date_from: day(),
            date_to: day(),
            sample_size: sample,
            excluded: 0,
            brier,
            brier_baseline: baseline,
            brier_market: market,
            difference: brier - baseline,
            ci_low: 0.0,
            ci_high: 0.0,
            log_loss: 0.0,
            top1_hits: 0,
            wilson_low: 0.0,
            wilson_high: 0.0,
            inputs_hash: String::new(),
            measurement_id: None,
        }
    }

    #[test]
    fn alerts_fire_when_worse_than_baseline_or_market() {
        // Jobb mindkettőnél: nincs riasztás.
        assert!(alerts(&report(0.20, 0.25, Some(0.22), 500), 0.0).is_empty());
        // Rosszabb a bázisnál, jobb a piacnál: egy bázis-riasztás.
        let only_baseline = alerts(&report(0.26, 0.25, Some(0.28), 500), 0.0);
        assert_eq!(only_baseline.len(), 1);
        assert_eq!(only_baseline[0].reference, AlertReference::Baseline);
        assert_eq!(only_baseline[0].reference_brier, 0.25);
        // Rosszabb a piacnál, jobb a bázisnál: egy piac-riasztás.
        let only_market = alerts(&report(0.23, 0.25, Some(0.22), 500), 0.0);
        assert_eq!(only_market.len(), 1);
        assert_eq!(only_market[0].reference, AlertReference::Market);
        // Rosszabb mindkettőnél: két riasztás.
        assert_eq!(alerts(&report(0.30, 0.25, Some(0.28), 500), 0.0).len(), 2);
    }

    #[test]
    fn alerts_need_a_margin_a_market_reference_and_a_sample() {
        // Egyenlőség nem riaszt (szigorú összehasonlítás).
        assert!(alerts(&report(0.25, 0.25, Some(0.25), 500), 0.0).is_empty());
        // Nincs piaci minta: csak a bázis-összehasonlítás marad.
        let no_market = alerts(&report(0.26, 0.25, None, 500), 0.0);
        assert_eq!(no_market.len(), 1);
        assert_eq!(no_market[0].reference, AlertReference::Baseline);
        // Kicsi minta: nincs riasztás, még ha rosszabb is.
        assert!(alerts(&report(0.40, 0.25, Some(0.30), MIN_ALERT_SAMPLE - 1), 0.0).is_empty());
        assert!(!alerts(&report(0.40, 0.25, Some(0.30), MIN_ALERT_SAMPLE), 0.0).is_empty());
    }

    #[test]
    fn market_alert_respects_the_margin() {
        // 0.005-tel rosszabb a piacnál: 0.02 ráhagyás mellett nincs riasztás.
        let small_gap = report(0.245, 0.6, Some(0.24), 500);
        assert!(alerts(&small_gap, DEFAULT_ALERT_MARGIN).is_empty());
        // 0.0 ráhagyás: szigorú, riaszt.
        assert_eq!(alerts(&small_gap, 0.0).len(), 1);
        // Pontosan 0.25 (binárisan pontos érték): egyenlőség, nem riaszt.
        let exact = report(0.5, 0.6, Some(0.25), 500);
        assert!(alerts(&exact, 0.25).is_empty());
        // 0.26 > 0.25: már riaszt.
        let above = report(0.5, 0.6, Some(0.24), 500);
        assert_eq!(alerts(&above, 0.25).len(), 1);
        // A ráhagyás a bázis-összehasonlítást nem érinti.
        let worse_than_baseline = report(0.26, 0.25, Some(0.5), 500);
        let result = alerts(&worse_than_baseline, DEFAULT_ALERT_MARGIN);
        assert_eq!(result.len(), 1);
        assert_eq!(result[0].reference, AlertReference::Baseline);
        // Negatív vagy nem véges ráhagyás: 0-ként viselkedik.
        assert_eq!(alerts(&small_gap, -1.0).len(), 1);
        assert_eq!(alerts(&small_gap, f64::NAN).len(), 1);
    }

    #[test]
    fn dc_uses_the_two_selection_scale() {
        // Nem kizáró kiválasztások: összeg 2, minden meccsen két találat.
        let mut acc = Accumulator::default();
        acc.add("dc", &[0.7, 0.8, 0.5], None, &[true, true, false], 1);
        let report = acc.finish("m", "dc", day(), day()).unwrap().unwrap();
        // ((0.7−1)² + (0.8−1)² + 0.5²) / 3 = (0.09 + 0.04 + 0.25) / 3.
        assert!((report.brier - 0.38 / 3.0).abs() < 1e-12);
        assert_eq!(report.top1_hits, 1, "a legvalószínűbb kiválasztás nyert");
        assert!(report.brier_market.is_none(), "nincs piaci minta");
    }
}
