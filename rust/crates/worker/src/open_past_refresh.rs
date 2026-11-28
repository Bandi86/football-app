//! Lejárt nyitott meccs (`open_past`) felismerés + célzott refresh terv
//! (`S-open-past-refresh`, minimális, auditált, **dry-run** szelet).
//!
//! Cél: ilyen állapot ne forduljon elő, és ha mégis, az automatika azonnal
//! felismerje + jobban kezelje. Tiszta, determinisztikus függvények.
//!
//! `open_past` szemantika (egyezik `football-storage::repositories::day`
//! `gaps` S163 számításával, Kitti 10 perces küszöb kérése szerint):
//! - `kickoff_precision <> 'date_only'`;
//! - `status` nyitott (`scheduled`/`confirmed`/`live`/`halftime`), NEM
//!   `finished`/`postponed`/`canceled`/`abandoned`/`awarded`;
//! - `kickoff_at < now - 10 perc` (küszöb; a repo napi számlálónál
//!   `live`/`halftime` 150 perces, ez a szelet Kitti 10 perces kérése szerint
//!   egységes 10 perces küszöböt használ);
//! - **publishable** (`verified_publish`/`provisional_publish`);
//! - **nem withheld** (nincs `ops.editorial_hold`).
//!
//! Célzott refresh terv (dry-run): azok a meccsek, amelyek `open_past` ÉS
//! `last_observed_at` hiányzik VAGY `kickoff` előtti VAGY `kickoff` utáni de
//! elavult (nincs friss megfigyelés `now - stale_minutes` után). A meccs
//! forrásban jelenlétét a `in_source_feed` hordozza.
//! **`ops.job` NEM íródik** (nincs DB-írás); a meglévő
//! `football_worker::scheduler::generate_jobs` idempotens `ops.job`-kulcsát
//! (source_slug, domain, entity_key, event_type, time_window) követi a
//! `dedupe_key`. Kitalált eredmény/fuzzy egyezés/tömeges írás nincs.
//!
//! **Külön állapotok** (NEM kitöltendők, NEM open_past-refresh): `postponed`
//! (halasztott/új kickoff); `source_not_started` (forrásfeedben NS/scheduled);
//! `source_dropped` (kiesett a forrásfeedből); `duplicate_source` (azonos
//! forrásrekord több core sorhoz rendelve); `tbd_stub` (TBD Home/TBD Away +
//! `canonical_match_id` null + …). `canonical_match_id` null MAGÁBAN NEM elég
//! stub-jelzés (élő forrásoknál mindig null); az azonos forrásrekord több core
//! sorhoz rendelése + TBD név a dedupe/review ok.

use chrono::{DateTime, Duration, Utc};
use football_domain::identity::is_placeholder_team_name;
use std::collections::{BTreeMap, BTreeSet};

/// `open_past` küszöb percben (Kitti: 10).
pub const OPEN_PAST_THRESHOLD_MINUTES: i64 = 10;
/// `kickoff_precision` érték, ami nem számít `open_past`-nak.
pub const KICKOFF_PRECISION_DATE_ONLY: &str = "date_only";
/// Nyitott státuszok (a kanonikus `MatchStatus` stringjei).
pub const OPEN_STATUSES: &[&str] = &["scheduled", "confirmed", "live", "halftime"];
/// Terminális, nem-nyitott státuszok.
pub const CLOSED_STATUSES: &[&str] = &["finished", "postponed", "canceled", "abandoned", "awarded"];
/// Publishable `publish_gate.state` értékek.
pub const PUBLISHABLE_STATES: &[&str] = &["verified_publish", "provisional_publish"];
/// Kickoff utáni "elavult" küszöb percben a célzott refresh tervhez.
pub const STALE_AFTER_KICKOFF_MINUTES: i64 = 30;

/// TBD placeholder nevek (nem valós csapat, nem tölthető ki).
const TBD_NAMES: &[&str] = &[
    "tbd",
    "tbd home",
    "tbd away",
    "tbdhome",
    "tbdaway",
    "to be determined",
];

/// Egy meccs kiindulási állapota a `open_past`/staleness döntéshez.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpenPastCandidate {
    pub match_id: String,
    pub kickoff_at: DateTime<Utc>,
    pub kickoff_precision: String,
    pub status: String,
    pub publishable_state: Option<String>,
    pub withheld: bool,
    /// Legutóbbi forrás-megfigyelés ideje; `None` = nincs megfigyelés.
    pub last_observed_at: Option<DateTime<Utc>>,
    pub has_result: bool,
    pub home_name: Option<String>,
    pub away_name: Option<String>,
    /// `core.match.id` canonical link; `None` = null. MAGÁBAN nem elég stub.
    pub canonical_match_id: Option<String>,
    /// forrás saját match id (`espn:401932669`, `fm:…`, `tipplap:…`, `livescore:…`).
    pub source_match_id: Option<String>,
    pub source_slug: Option<String>,
    /// a meccs jelen van-e a jelenlegi forrásfeedben; `None` = nem mért.
    pub in_source_feed: Option<bool>,
    /// a forrás saját státusza a feedben (`NS`/`scheduled`/`not started`/`postponed`/…); `None` = nem mért.
    pub source_status: Option<String>,
}

/// `open_past`: nyitott, nem date_only, kickoff+küszöb elmúlt, publishable, nem withheld.
pub fn is_open_past(c: &OpenPastCandidate, now: DateTime<Utc>) -> bool {
    // placeholder_team / TBD stub nem valós meccs → nem open_past-refresh.
    if is_placeholder_team(c) || is_tbd_stub(c) {
        return false;
    }
    if c.kickoff_precision == KICKOFF_PRECISION_DATE_ONLY {
        return false;
    }
    let status = c.status.to_ascii_lowercase();
    if !OPEN_STATUSES.contains(&status.as_str()) {
        return false;
    }
    if !c
        .publishable_state
        .as_deref()
        .is_some_and(|s| PUBLISHABLE_STATES.contains(&s))
    {
        return false;
    }
    if c.withheld {
        return false;
    }
    c.kickoff_at < now - Duration::minutes(OPEN_PAST_THRESHOLD_MINUTES)
}

fn is_tbd_name(n: &Option<String>) -> bool {
    n.as_deref()
        .map(|s| s.trim().to_ascii_lowercase())
        .is_some_and(|s| TBD_NAMES.contains(&s.as_str()))
}

/// TBD/stub sor: NEM kezelendő kitöltendőként; dedupe/review.
/// `canonical_match_id` null MAGÁBAN nem elég; TBD csapatnév + null / stub minta kell.
pub fn is_tbd_stub(c: &OpenPastCandidate) -> bool {
    // TBD csapatnév (mindkettő/legalább egy) → stub. `canonical_match_id` null
    // MAGÁBAN NEM elég; az azonos forrásrekord duplikátum külön jelzés.
    is_tbd_name(&c.home_name) || is_tbd_name(&c.away_name)
}

/// placeholder_team: helyettesítő csapatnév (nem valós csapat; nem kitölthető).
pub fn is_placeholder_team(c: &OpenPastCandidate) -> bool {
    c.home_name.as_deref().is_some_and(is_placeholder_team_name)
        || c.away_name.as_deref().is_some_and(is_placeholder_team_name)
}

/// Miért elavult egy `open_past` meccs (kickoff vs utolsó megfigyelés).
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum StaleReason {
    /// Nincs forrás-megfigyelés egyáltalán.
    NoObservation,
    /// Legutóbbi megfigyelés a kickoff ELŐTT.
    LastObservationBeforeKickoff,
    /// Legutóbbi megfigyelés kickoff után, de elavult (nincs frissítés).
    LastObservationStaleAfterKickoff { minutes_since_kickoff: i64 },
}

/// `open_past` + stale osztályozás. `None` = nem open_past / nem stale-refresh.
pub fn classify_open_past_stale(c: &OpenPastCandidate, now: DateTime<Utc>) -> Option<StaleReason> {
    if !is_open_past(c, now) {
        return None;
    }
    match c.last_observed_at {
        None => Some(StaleReason::NoObservation),
        Some(last) if last < c.kickoff_at => Some(StaleReason::LastObservationBeforeKickoff),
        Some(last) => {
            let stale_cutoff = now - Duration::minutes(STALE_AFTER_KICKOFF_MINUTES);
            let minutes_since_kickoff = (now - c.kickoff_at).num_minutes().max(0);
            if last <= stale_cutoff {
                Some(StaleReason::LastObservationStaleAfterKickoff {
                    minutes_since_kickoff,
                })
            } else {
                None
            }
        }
    }
}

/// Külön állapot (NEM kitöltendő, NEM open_past-refresh).
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SeparateState {
    /// `postponed` — halasztott; későbbi kickoff; nem hiányzó eredmény.
    Postponed,
    /// kiesett a forrásfeedből; nem kitalálható eredmény; dátum-helyesbítés/forrás-csere/kivezetés.
    SourceDropped,
    /// a forrásfeedben van, de a forrás `NS`/`scheduled`/not-started; nem kiesett; nem kitalálható eredmény.
    SourceNotStarted,
    /// azonos forrásrekord több core sorhoz rendelve → dedupe/review.
    DuplicateSource { core_match_count: usize },
    /// TBD/stub sor → dedupe/review; nem tölthető ki.
    TbdStub,
    /// placeholder_team: helyettesítő csapatnév (`4th ranked`, `5th ranked`,
    /// `TBD Home/Away`, `winner/loser of ...`); NEM valós csapat, NEM kitölthető
    /// meccs; `canonical_match_id` null önmagában nem elég; dedupe/review.
    PlaceholderTeam,
}

/// Célzott refresh terv-bejegyzés (dry-run; NEM `ops.job` írás).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RefreshPlanEntry {
    pub match_id: String,
    pub source_slug: Option<String>,
    pub event_type: String,
    pub domain: String,
    pub entity_key: String,
    pub time_window: String,
    pub due_at: String,
    pub reason: StaleReason,
    pub dedupe_key: String,
    pub dry_run: bool,
}

/// Jelzés dedupe/review/forrás-csere célra.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ReviewFlag {
    pub match_id: String,
    pub state: SeparateState,
    pub source_match_id: Option<String>,
    pub canonical_match_id: Option<String>,
}

/// Dry-run eredmény.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct RefreshPlan {
    pub now: String,
    pub candidates_seen: usize,
    pub open_past_count: usize,
    pub scheduled_refresh: Vec<RefreshPlanEntry>,
    /// külön állapotok + dedupe/review jelzések (NEM tölthető ki).
    pub separate_states: Vec<ReviewFlag>,
    pub skipped: usize,
    /// `ops.job` írás NEM történik.
    pub jobs_written: usize,
    pub dry_run: bool,
}

/// forrás-NS / not-started jelzők (kis/nagybetű-független).
const SOURCE_NS_TOKENS: &[&str] = &[
    "ns",
    "scheduled",
    "not started",
    "not_started",
    "notstarted",
    "pre",
    "upcoming",
    "to be determined",
];

fn source_is_not_started(c: &OpenPastCandidate) -> bool {
    // forrásfeedben + forrás még not-started/NS; NEM kiesett.
    if c.in_source_feed != Some(true) {
        return false;
    }
    match &c.source_status {
        Some(st) => {
            let st = st.trim().to_ascii_lowercase();
            SOURCE_NS_TOKENS.contains(&st.as_str()) || !CLOSED_STATUSES.contains(&st.as_str())
        }
        // forrásfeedben van + canonical nyitott + nem postponed → not-started evidence.
        None => {
            !c.status.eq_ignore_ascii_case("postponed")
                && OPEN_STATUSES.contains(&c.status.to_ascii_lowercase().as_str())
        }
    }
}

fn source_key(c: &OpenPastCandidate) -> Option<String> {
    let id = c
        .source_match_id
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())?;
    Some(format!("{}|{}", c.source_slug.as_deref().unwrap_or(""), id))
}

/// Teljes dry-run terv. Determinisztikus sorrend. `jobs_written=0`, `dry_run=true`.
pub fn plan_post_kickoff_refresh(
    candidates: &[OpenPastCandidate],
    now: DateTime<Utc>,
    domain: &str,
) -> RefreshPlan {
    let mut plan = RefreshPlan {
        now: now.to_rfc3339_opts(chrono::SecondsFormat::Secs, true),
        candidates_seen: candidates.len(),
        dry_run: true,
        ..Default::default()
    };

    // azonos forrásrekord → distinct core match-ek száma (duplikátum-gyanú).
    let mut source_to_matches: BTreeMap<String, BTreeSet<String>> = BTreeMap::new();
    for c in candidates {
        if let Some(key) = source_key(c) {
            source_to_matches
                .entry(key)
                .or_default()
                .insert(c.match_id.clone());
        }
    }

    for c in candidates {
        let source_key_now = source_key(c);
        let dup_count = source_key_now
            .as_ref()
            .and_then(|k| source_to_matches.get(k))
            .map(|s| s.len())
            .unwrap_or(1);

        // Külön állapotok. halasztva/kiesett/duplikátum/stub NEM kitöltendő +
        // NEM open_past-refresh; `SourceNotStarted` jelzés NEM blokkolja a célzott refresh-tervet.
        let push_flag = |plan: &mut RefreshPlan, state: SeparateState| {
            plan.separate_states.push(ReviewFlag {
                match_id: c.match_id.clone(),
                state,
                source_match_id: c.source_match_id.clone(),
                canonical_match_id: c.canonical_match_id.clone(),
            });
        };

        let mut hard_separate = false;
        if c.status.eq_ignore_ascii_case("postponed") {
            push_flag(&mut plan, SeparateState::Postponed);
            hard_separate = true;
        } else if c.in_source_feed == Some(false) {
            push_flag(&mut plan, SeparateState::SourceDropped);
            hard_separate = true;
        } else if is_tbd_stub(c) {
            push_flag(&mut plan, SeparateState::TbdStub);
            hard_separate = true;
        } else if dup_count > 1 {
            // azonos forrásrekord több core sorhoz rendelve → gyanús; dedupe/review.
            push_flag(
                &mut plan,
                SeparateState::DuplicateSource {
                    core_match_count: dup_count,
                },
            );
            hard_separate = true;
        }

        // placeholder_team külön állapot (nem valós csapat; nem kitölthető);
        // nem valós meccs → hard_separate + NEM open_past-refresh.
        if is_placeholder_team(c) {
            push_flag(&mut plan, SeparateState::PlaceholderTeam);
            hard_separate = true;
        }

        // `source_ns` külön jelzés (NEM kiesett); nem blokkolja.
        if !hard_separate && source_is_not_started(c) {
            push_flag(&mut plan, SeparateState::SourceNotStarted);
        }

        if hard_separate {
            plan.skipped += 1;
            continue;
        }

        if is_open_past(c, now) {
            plan.open_past_count += 1;
        }

        match classify_open_past_stale(c, now) {
            Some(reason) => {
                let source_slug = c.source_slug.clone();
                let time_window = c.kickoff_at.date_naive().to_string();
                let entity_key = c.match_id.clone();
                let event_type = "refresh".to_string();
                let dedupe_key = format!(
                    "{}|{}|{}|{}|{}",
                    source_slug.clone().unwrap_or_default(),
                    domain,
                    entity_key,
                    event_type,
                    time_window
                );
                plan.scheduled_refresh.push(RefreshPlanEntry {
                    match_id: c.match_id.clone(),
                    source_slug,
                    event_type,
                    domain: domain.to_string(),
                    entity_key,
                    time_window,
                    due_at: plan.now.clone(),
                    reason,
                    dedupe_key,
                    dry_run: true,
                });
            }
            None => plan.skipped += 1,
        }
    }

    plan.scheduled_refresh
        .sort_by(|a, b| a.match_id.cmp(&b.match_id));
    plan.separate_states
        .sort_by(|a, b| a.match_id.cmp(&b.match_id));
    plan.jobs_written = 0;
    plan
}
