//! Bíró-újra-linkelés (`referee-relink`, dry-run auditált szelet).
//!
//! Meglévő `core.match` sorok `referee_entity_id`-jének ÚJRA-kiértékelése a
//! `fact.match_official` (role='referee') nevek és a `identity.alias`
//! (`status='reviewed'`, `method='import'`, `kind='referee'`) reviewed aliasok
//! alapján. Tiszta, determinisztikus matcher — NEM ír DB-t; a hívó kapja a
//! döntést és a (visszajátszható) apply-utat.
//!
//! Szabályok (S102 referee-policy + Kitti 2026-11-28 szelet, szigorúan):
//! - **kizárólag bizonyíték-alapú, pontos (foldolt/normált, kis-/nagybetűben
//!   egyező) egyezés EGY entitásra**; `football_domain::identity::fold_name`;
//! - **nincs fuzzy egyezés, nincs kitalált/valószínűsített egyezés**;
//! - **ambiguous** (több jelölt entitás) → [`RelinkOutcome::Ambiguous`] +
//!   `referee_entity_id = NULL` + pending review; **no-match** →
//!   [`RelinkOutcome::NoMatch`] + `referee_entity_id = NULL` + pending review;
//! - a `fact.match_official` és a research megjelenítés ÉRINTETLEN; csak a
//!   `referee_entity_id` mező dönthető; a match_official nyers nevek megmaradnak;
//! - a matching NEM támaszkodik a `match_official.source_id`-re vagy country-ra
//!   további kitalálásra; csak reviewed+import referee alias evidence;
//! - már pontosan ugyanarra az entitásra linkelt sor NEM változik
//!   (`RelinkOutcome::AlreadyLinked`); eltérő link → auditálandó, nem írunk.

use std::collections::{BTreeMap, BTreeSet};

use football_domain::identity::fold_name;
use serde::{Deserialize, Serialize};

/// Reviewed+import referee alias evidence (a hívó csak `status='reviewed'`
/// + `method='import'` + `kind='referee'` sorokat adja át).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ReviewedRefereeAlias {
    pub entity_id: String,
    pub alias: String,
}

/// Foldolt alias → entitások index.
#[derive(Debug, Clone, Default)]
pub struct ReviewedAliasIndex {
    by_folded: BTreeMap<String, BTreeSet<String>>,
}

impl ReviewedAliasIndex {
    pub fn from_aliases<'a, I>(aliases: I) -> Self
    where
        I: IntoIterator<Item = &'a ReviewedRefereeAlias>,
    {
        let mut by_folded: BTreeMap<String, BTreeSet<String>> = BTreeMap::new();
        for a in aliases {
            let folded = fold_name(&a.alias);
            if folded.is_empty() || a.entity_id.trim().is_empty() {
                continue;
            }
            by_folded
                .entry(folded)
                .or_default()
                .insert(a.entity_id.clone());
        }
        Self { by_folded }
    }

    fn lookup(&self, folded: &str) -> &BTreeSet<String> {
        static EMPTY: BTreeSet<String> = BTreeSet::new();
        self.by_folded.get(folded).unwrap_or(&EMPTY)
    }
}

/// Egy meccs re-link bemenete.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MatchRelinkInput {
    pub match_id: String,
    /// `fact.match_official` (role='referee') nyers nevek a meccshez; a matcher
    /// foldolja; üres lista = nincs evidence.
    pub official_names: Vec<String>,
    /// Jelenlegi `core.match.referee_entity_id` (NULL = None).
    pub current_referee_entity_id: Option<String>,
}

/// Re-link döntés.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum RelinkOutcome {
    /// Pontosan egy reviewed entitásra egyezés → link (a jelenlegi NULL-re/üresre).
    Link { entity_id: String },
    /// Több jelölt entitás → `referee_entity_id=NULL` + pending review.
    Ambiguous { candidates: Vec<String> },
    /// Nincs egyezés → `referee_entity_id=NULL` + pending review.
    NoMatch,
    /// Nincs `match_official` referee evidence → nem történik (és nem review-
    /// köteles ez a szelet; külön a meglévő pipeline).
    NoEvidence,
    /// Már pontosan erre az entitásra linkelt; nem változik.
    AlreadyLinked { entity_id: String },
    /// Már linkelt, de a pontos egyezés MÁS entitásra mutatna → auditálandó,
    /// ez a szelet NEM ír; pending review.
    Conflict { current: String, matched: String },
}

impl RelinkOutcome {
    /// Igaz, ha ez a döntés `referee_entity_id` írást jelent (apply esetén).
    pub fn would_write_referee_entity_id(&self) -> bool {
        matches!(self, RelinkOutcome::Link { .. })
    }

    /// Igaz, ha pending review-t kell nyitni.
    pub fn opens_pending_review(&self) -> bool {
        matches!(
            self,
            RelinkOutcome::Ambiguous { .. }
                | RelinkOutcome::NoMatch
                | RelinkOutcome::Conflict { .. }
        )
    }
}

/// Egy meccs re-link döntése. Pontosan egy distinct entitás + ... → Link.
pub fn classify_match(input: &MatchRelinkInput, index: &ReviewedAliasIndex) -> RelinkOutcome {
    // foldolt official nevek → egyedi entitás-halmaz.
    let mut hit: BTreeSet<String> = BTreeSet::new();
    for name in &input.official_names {
        let folded = fold_name(name);
        if folded.is_empty() {
            continue;
        }
        hit.extend(index.lookup(&folded).iter().cloned());
    }

    // Nincs `match_official` referee evidence → nem ez a szelet.
    let has_evidence = input
        .official_names
        .iter()
        .any(|n| !fold_name(n).is_empty());
    if !has_evidence {
        return RelinkOutcome::NoEvidence;
    }

    let current = input
        .current_referee_entity_id
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());

    match hit.len() {
        0 => RelinkOutcome::NoMatch,
        1 => {
            let matched = hit.into_iter().next().unwrap_or_default();
            match current {
                Some(cur) if cur == matched => RelinkOutcome::AlreadyLinked { entity_id: matched },
                Some(cur) => RelinkOutcome::Conflict {
                    current: cur.to_string(),
                    matched,
                },
                None => RelinkOutcome::Link { entity_id: matched },
            }
        }
        _ => RelinkOutcome::Ambiguous {
            candidates: hit.into_iter().collect(),
        },
    }
}

/// Dry-run számlálók.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct RelinkDryRunReport {
    pub candidates_seen: usize,
    pub exactly_one_entity: usize, // jelenleg NULL + pontosan-1 → would-link
    pub already_linked: usize,
    pub ambiguous_multi_entity: usize,
    pub no_match: usize,
    pub no_evidence: usize,
    pub conflict_current_vs_matched: usize,
    pub pending_review_would_open: usize,
    /// Írás NEM történik ezen a szeleten.
    pub changed_referee_entity_id_rows: usize,
}

/// Teljes dry-run. `changed_referee_entity_id_rows` mindig 0.
pub fn dry_run(inputs: &[MatchRelinkInput], index: &ReviewedAliasIndex) -> RelinkDryRunReport {
    let mut r = RelinkDryRunReport {
        candidates_seen: inputs.len(),
        ..Default::default()
    };
    for input in inputs {
        match classify_match(input, index) {
            RelinkOutcome::Link { .. } => r.exactly_one_entity += 1,
            RelinkOutcome::AlreadyLinked { .. } => r.already_linked += 1,
            RelinkOutcome::Ambiguous { .. } => r.ambiguous_multi_entity += 1,
            RelinkOutcome::NoMatch => r.no_match += 1,
            RelinkOutcome::NoEvidence => r.no_evidence += 1,
            RelinkOutcome::Conflict { .. } => r.conflict_current_vs_matched += 1,
        }
    }
    // pending review: ambiguous + no_match + conflict (no_evidence külön, nem itt)
    r.pending_review_would_open =
        r.ambiguous_multi_entity + r.no_match + r.conflict_current_vs_matched;
    r.changed_referee_entity_id_rows = 0;
    r
}
