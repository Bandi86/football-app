use chrono::{TimeZone, Utc};
use football_domain::{MatchResultSnapshot, MatchSnapshot, MatchStatus, Severity};
use football_verification::engine::{VerificationContext, VerificationEngine};
use football_verification::rules::default_rules;
use uuid::Uuid;

fn valid_snapshot() -> MatchSnapshot {
    MatchSnapshot {
        id: Uuid::now_v7(),
        home_team_id: Uuid::now_v7(),
        away_team_id: Uuid::now_v7(),
        kickoff_at: Utc.with_ymd_and_hms(2026, 11, 9, 18, 0, 0).unwrap(),
        status: MatchStatus::Finished,
        result: Some(MatchResultSnapshot {
            home_ft: Some(2),
            away_ft: Some(1),
            home_ht: Some(1),
            away_ht: Some(0),
            home_et: None,
            away_et: None,
            home_pens: None,
            away_pens: None,
            validity: football_domain::StoredResultValidity::Valid,
        }),
    }
}

#[test]
fn valid_match_has_no_blockers() {
    let snapshot = valid_snapshot();
    let context = VerificationContext {
        snapshot: &snapshot,
        home_identity_exact: true,
        away_identity_exact: true,
        duplicate_match_count: 0,
        home_team_name: None,
        away_team_name: None,
        home_team_country: None,
        away_team_country: None,
        competition_country: None,
        competition_member_countries: None,
        source_values: &[],
        source_trust: &[],
        odds_values: &[],
        odds_tolerance: 0.0,
        resolved_fields: &[],
    };
    let report = VerificationEngine::run(&default_rules(), &context);
    assert!(report.findings.is_empty());
}

#[test]
fn unresolved_team_identity_is_blocker() {
    let snapshot = valid_snapshot();
    let context = VerificationContext {
        snapshot: &snapshot,
        home_identity_exact: false,
        away_identity_exact: true,
        duplicate_match_count: 0,
        home_team_name: None,
        away_team_name: None,
        home_team_country: None,
        away_team_country: None,
        competition_country: None,
        competition_member_countries: None,
        source_values: &[],
        source_trust: &[],
        odds_values: &[],
        odds_tolerance: 0.0,
        resolved_fields: &[],
    };
    let report = VerificationEngine::run(&default_rules(), &context);
    assert!(
        report
            .findings
            .iter()
            .any(|f| { f.rule_key == "EXACT_IDENTITY" && f.severity == Severity::Blocker })
    );
}

#[test]
fn default_rules_use_trust_level_not_single_source() {
    let keys: Vec<&str> = default_rules().iter().map(|r| r.key()).collect();
    assert!(keys.contains(&"TRUST_LEVEL"));
    assert!(!keys.contains(&"SINGLE_SOURCE"));
}

#[test]
fn duplicate_natural_key_is_blocker() {
    let snapshot = valid_snapshot();
    let context = VerificationContext {
        snapshot: &snapshot,
        home_identity_exact: true,
        away_identity_exact: true,
        duplicate_match_count: 1,
        home_team_name: None,
        away_team_name: None,
        home_team_country: None,
        away_team_country: None,
        competition_country: None,
        competition_member_countries: None,
        source_values: &[],
        source_trust: &[],
        odds_values: &[],
        odds_tolerance: 0.0,
        resolved_fields: &[],
    };
    let report = VerificationEngine::run(&default_rules(), &context);
    assert!(
        report
            .findings
            .iter()
            .any(|f| f.rule_key == "DUPLICATE_NATURAL_KEY")
    );
}

fn invariant_context(snapshot: &MatchSnapshot) -> VerificationContext<'_> {
    VerificationContext {
        snapshot,
        home_identity_exact: true,
        away_identity_exact: true,
        duplicate_match_count: 0,
        home_team_name: None,
        away_team_name: None,
        home_team_country: None,
        away_team_country: None,
        competition_country: None,
        competition_member_countries: None,
        source_values: &[],
        source_trust: &[],
        odds_values: &[],
        odds_tolerance: 0.0,
        resolved_fields: &[],
    }
}

fn invariant_findings(snapshot: &MatchSnapshot) -> Vec<(String, String)> {
    let report = VerificationEngine::run(&default_rules(), &invariant_context(snapshot));
    report
        .findings
        .into_iter()
        .filter(|f| f.rule_key == "RESULT_STATUS_INVARIANT")
        .map(|f| (f.field.to_string(), f.message))
        .collect()
}

#[test]
fn final_status_with_future_kickoff_is_blocked() {
    let mut snapshot = valid_snapshot();
    snapshot.status = MatchStatus::Finished;
    snapshot.kickoff_at = Utc::now() + chrono::Duration::hours(6);
    let findings = invariant_findings(&snapshot);
    assert_eq!(findings.len(), 1);
    assert_eq!(findings[0].0, "kickoff_at");
    assert!(findings[0].1.contains("jövőben"));
}

#[test]
fn result_on_canceled_match_is_blocked() {
    let mut snapshot = valid_snapshot();
    snapshot.status = MatchStatus::Canceled;
    let findings = invariant_findings(&snapshot);
    assert_eq!(findings.len(), 1);
    assert_eq!(findings[0].0, "status");
    assert!(findings[0].1.contains("canceled"));
}

#[test]
fn live_and_resultless_matches_pass_the_invariant() {
    let mut live = valid_snapshot();
    live.status = MatchStatus::Live;
    live.kickoff_at = Utc::now() - chrono::Duration::minutes(40);
    assert!(invariant_findings(&live).is_empty());

    let mut canceled = valid_snapshot();
    canceled.status = MatchStatus::Canceled;
    canceled.result = None;
    assert!(invariant_findings(&canceled).is_empty());

    let mut postponed = valid_snapshot();
    postponed.status = MatchStatus::Postponed;
    postponed.result = None;
    assert!(invariant_findings(&postponed).is_empty());
}
