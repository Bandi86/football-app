//! Regressziós teszt: lejárt nyitott (`open_past`) felismerés + stale + TBD/
//! duplikátum/postponed/kiesett/NS külön állapotok + dry-run célzott refresh.
//! Nem ír DB-t; `ops.job` NEM íródik; nincs kitalált eredmény/fuzzy.

use chrono::{DateTime, Duration, Utc};
use football_worker::open_past_refresh::*;

fn t(s: &str) -> DateTime<Utc> {
    DateTime::parse_from_rfc3339(s).unwrap().with_timezone(&Utc)
}

fn now() -> DateTime<Utc> {
    t("2026-11-28T10:00:00Z")
}

fn base() -> OpenPastCandidate {
    OpenPastCandidate {
        match_id: "m1".into(),
        kickoff_at: t("2026-11-27T20:00:00Z"),
        kickoff_precision: "exact".into(),
        status: "scheduled".into(),
        publishable_state: Some("provisional_publish".into()),
        withheld: false,
        last_observed_at: Some(t("2026-11-27T19:00:00Z")),
        has_result: false,
        home_name: Some("Home".into()),
        away_name: Some("Away".into()),
        canonical_match_id: None, // élő forrás: null magában nem elég stub
        source_match_id: Some("tipplap-1".into()),
        source_slug: Some("tipplap".into()),
        in_source_feed: Some(true),
        source_status: Some("NS".into()),
    }
}

#[test]
fn open_past_threshold_publishable_not_withheld() {
    let c = base();
    assert!(is_open_past(&c, now())); // kickoff 11-27 20:00 +10 perc, 10h eltelt

    // nem elég kickoff+9 perc
    let mut fresh = c.clone();
    fresh.kickoff_at = now() - Duration::minutes(9);
    assert!(!is_open_past(&fresh, now()));
    // kickoff+10 perc határ: < now-10perc kell
    let mut edge = c.clone();
    edge.kickoff_at = now() - Duration::minutes(10);
    assert!(!is_open_past(&edge, now())); // kickoff < now-10 → false a pontos 10-es határnál
    edge.kickoff_at = now() - Duration::minutes(11);
    assert!(is_open_past(&edge, now()));

    // date_only nem
    let mut d = c.clone();
    d.kickoff_precision = "date_only".into();
    assert!(!is_open_past(&d, now()));
    // nem nyitott státusz
    for closed in ["finished", "postponed", "canceled", "abandoned", "awarded"] {
        let mut x = c.clone();
        x.status = closed.into();
        assert!(!is_open_past(&x, now()), "{closed}");
    }
    // not publishable
    let mut np = c.clone();
    np.publishable_state = Some("withheld".into());
    assert!(!is_open_past(&np, now()));
    let mut none = c.clone();
    none.publishable_state = None;
    assert!(!is_open_past(&none, now()));
    // withheld
    let mut w = c.clone();
    w.withheld = true;
    assert!(!is_open_past(&w, now()));
    // provisional + verified ok
    let mut v = c.clone();
    v.publishable_state = Some("verified_publish".into());
    assert!(is_open_past(&v, now()));
}

#[test]
fn stale_last_observation_before_kickoff_schedules_targeted_refresh_dry_run() {
    let c = base(); // last_obs 19:00 < kickoff 20:00, kickoff+10 passed
    let plan = plan_post_kickoff_refresh(std::slice::from_ref(&c), now(), "day");
    assert!(plan.dry_run);
    assert_eq!(plan.open_past_count, 1);
    assert_eq!(plan.scheduled_refresh.len(), 1);
    let e = &plan.scheduled_refresh[0];
    assert_eq!(e.reason, StaleReason::LastObservationBeforeKickoff);
    assert_eq!(e.event_type, "refresh");
    assert_eq!(e.entity_key, "m1");
    assert_eq!(e.source_slug.as_deref(), Some("tipplap"));
    assert_eq!(e.time_window, "2026-11-27");
    assert!(e.dry_run);
    assert_eq!(plan.jobs_written, 0); // ops.job NEM íródik
    // match nem kitöltve/eredmény nem kitalálva
    assert!(!e.dedupe_key.is_empty());
}

#[test]
fn no_observation_is_no_observation() {
    let mut c = base();
    c.last_observed_at = None;
    let out = classify_open_past_stale(&c, now());
    assert_eq!(out, Some(StaleReason::NoObservation));
}

#[test]
fn last_observation_after_kickoff_but_stale_is_flagged() {
    let mut c = base();
    // kickoff után olvasva, de >30 perce nincs frissítés
    c.last_observed_at = Some(t("2026-11-27T20:05:00Z"));
    let out = classify_open_past_stale(&c, now()); // now 11-28 10:00, kickoff 11-27 20:00
    match out {
        Some(StaleReason::LastObservationStaleAfterKickoff {
            minutes_since_kickoff,
        }) => {
            assert!(minutes_since_kickoff >= 590);
        }
        other => panic!("stale after kickoff expected, got {other:?}"),
    }
}

#[test]
fn recently_reread_after_kickoff_source_still_scheduled_not_refresh_no_invented_result() {
    let mut c = base();
    // kickoff után frissen újraolvasva, forrás még scheduled/NS → nem kitöltendő, nem újra ütemezett
    c.last_observed_at = Some(now() - Duration::minutes(2));
    let plan = plan_post_kickoff_refresh(std::slice::from_ref(&c), now(), "day");
    assert!(plan.scheduled_refresh.is_empty());
    // ...de külön állapotként source_ns jelzés, NEM source_dropped, NEM kitalált eredmény
    assert!(
        plan.separate_states
            .iter()
            .any(|f| f.state == SeparateState::SourceNotStarted)
    );
    assert!(
        !plan
            .separate_states
            .iter()
            .any(|f| f.state == SeparateState::SourceDropped)
    );
}

#[test]
fn postponed_is_separate_not_open_past_not_fillable() {
    let mut c = base();
    c.status = "postponed".into();
    c.source_status = Some("postponed".into());
    let plan = plan_post_kickoff_refresh(std::slice::from_ref(&c), now(), "day");
    assert_eq!(plan.open_past_count, 0);
    assert!(plan.scheduled_refresh.is_empty());
    assert!(
        plan.separate_states
            .iter()
            .any(|f| f.state == SeparateState::Postponed)
    );
}

#[test]
fn rescheduled_new_kickoff_not_past() {
    // halasztva + új kickoff a jövőben → nem open_past
    let mut c = base();
    c.status = "postponed".into();
    c.kickoff_at = now() + Duration::hours(24);
    assert!(!is_open_past(&c, now()));
}

#[test]
fn source_not_started_vs_source_dropped_distinct() {
    // forrásfeedben + NS → source_ns; NEM kiesett
    let mut ns = base();
    ns.in_source_feed = Some(true);
    ns.source_status = Some("NS".into());
    let p_ns = plan_post_kickoff_refresh(std::slice::from_ref(&ns), now(), "day");
    assert!(
        p_ns.separate_states
            .iter()
            .any(|f| f.state == SeparateState::SourceNotStarted)
    );
    assert!(
        !p_ns
            .separate_states
            .iter()
            .any(|f| f.state == SeparateState::SourceDropped)
    );

    // kiesett a forrásból → source_dropped; NEM source_ns; NEM kitöltendő
    let mut drop = base();
    drop.in_source_feed = Some(false);
    let p_drop = plan_post_kickoff_refresh(std::slice::from_ref(&drop), now(), "day");
    assert!(
        p_drop
            .separate_states
            .iter()
            .any(|f| f.state == SeparateState::SourceDropped)
    );
    assert!(
        !p_drop
            .separate_states
            .iter()
            .any(|f| f.state == SeparateState::SourceNotStarted)
    );
    assert!(p_drop.scheduled_refresh.is_empty());
}

#[test]
fn tbd_stub_is_flagged_not_fillable_not_scheduled() {
    let mut c = base();
    c.home_name = Some("TBD Home".into());
    c.away_name = Some("TBD Away".into());
    c.canonical_match_id = None;
    c.source_match_id = Some("espn:401932669".into());
    c.source_slug = Some("espn".into());
    let plan = plan_post_kickoff_refresh(std::slice::from_ref(&c), now(), "day");
    assert!(is_tbd_stub(&c));
    assert!(plan.scheduled_refresh.is_empty());
    assert!(
        plan.separate_states
            .iter()
            .any(|f| f.state == SeparateState::TbdStub)
    );
    // nem ír eredményt, nem kanonikus link
}

#[test]
fn canonical_match_id_null_alone_is_not_stub() {
    let mut c = base();
    c.canonical_match_id = None; // élő forrás; valós csapatnevek; nincs duplikátum
    assert!(!is_tbd_stub(&c));
    // ...és célzott refresh nem blokkolódik emiatt
    let plan = plan_post_kickoff_refresh(std::slice::from_ref(&c), now(), "day");
    assert!(
        !plan
            .separate_states
            .iter()
            .any(|f| f.state == SeparateState::TbdStub)
    );
}

#[test]
fn duplicate_source_record_multiple_core_rows_is_suspicious() {
    // azonos forrásrekord két külön core sorhoz (espn:401932669 duplikátum eset)
    let mut a = base();
    a.match_id = "01a21bb4".into();
    a.source_match_id = Some("espn:401932669".into());
    a.source_slug = Some("espn".into());
    a.home_name = Some("TBD Home".into());
    a.away_name = Some("TBD Away".into());
    let mut b = base();
    b.match_id = "01a220f1".into();
    b.source_match_id = Some("espn:401932669".into());
    b.source_slug = Some("espn".into());
    b.status = "finished".into();
    b.home_name = Some("Wake Forest".into());
    b.away_name = Some("Saint Louis".into());
    let plan = plan_post_kickoff_refresh(&[a, b], now(), "day");
    assert!(plan.separate_states.iter().any(|f| f.state
        == SeparateState::DuplicateSource {
            core_match_count: 2
        }));
    // canonical_match_id null magában nem volt elég; a duplikátum az
    assert!(plan.scheduled_refresh.is_empty());
}

#[test]
fn deterministic_and_no_db_write() {
    let c = base();
    let a = plan_post_kickoff_refresh(std::slice::from_ref(&c), now(), "day");
    let b = plan_post_kickoff_refresh(std::slice::from_ref(&c), now(), "day");
    assert_eq!(a, b);
    assert_eq!(a.jobs_written, 0);
}

#[test]
fn placeholder_team_names_are_separate_not_real_not_fillable() {
    for (home, away) in [
        ("4th ranked", "5th ranked"),
        ("TBD Home", "TBD Away"),
        ("Winner of Group A", "Loser of match 12"),
        ("winner/loser of R1", "Winner / Loser of QF"),
    ] {
        let mut c = base();
        c.home_name = Some(home.into());
        c.away_name = Some(away.into());
        assert!(is_placeholder_team(&c), "{home} / {away}");
        assert!(!is_open_past(&c, now()));
        let plan = plan_post_kickoff_refresh(std::slice::from_ref(&c), now(), "day");
        assert!(plan.scheduled_refresh.is_empty(), "{home}/{away}");
        assert!(
            plan.separate_states
                .iter()
                .any(|f| f.state == SeparateState::PlaceholderTeam),
            "{home}/{away}"
        );
        assert!(!is_tbd_stub(&c) || home.starts_with("TBD") || away.starts_with("TBD"));
    }
}

#[test]
fn placeholder_team_domain_fn() {
    assert!(football_domain::identity::is_placeholder_team_name(
        "4th ranked"
    ));
    assert!(football_domain::identity::is_placeholder_team_name(
        "5th ranked"
    ));
    assert!(football_domain::identity::is_placeholder_team_name(
        "TBD Home"
    ));
    assert!(football_domain::identity::is_placeholder_team_name(
        "TBD Away"
    ));
    assert!(football_domain::identity::is_placeholder_team_name(
        "Winner of Group A"
    ));
    assert!(football_domain::identity::is_placeholder_team_name(
        "loser of match 12"
    ));
    assert!(!football_domain::identity::is_placeholder_team_name(
        "Wake Forest"
    ));
    // canonical_match_id null önmagában nem elég
    let mut c = base();
    c.canonical_match_id = None;
    assert!(!is_placeholder_team(&c));
}
