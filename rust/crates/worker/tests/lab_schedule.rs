//! A napi Kitti Labor őrének tesztjei (2026-12-23). Tiszta döntés, nincs DB-írás.

use chrono::{DateTime, NaiveDate, NaiveTime, Utc};
use football_worker::lab::{DEFAULT_WINDOW_DAYS, LabConfig, LabDecision, plan};

fn t(s: &str) -> DateTime<Utc> {
    DateTime::parse_from_rfc3339(s).unwrap().with_timezone(&Utc)
}

fn day(s: &str) -> NaiveDate {
    NaiveDate::parse_from_str(s, "%Y-%m-%d").unwrap()
}

#[test]
fn before_the_local_time_nothing_runs() {
    // 2026-12-23: Budapest = UTC+1, tehát 07:59Z = 08:59 helyi.
    let cfg = LabConfig::default();
    assert_eq!(
        plan(&cfg, t("2026-12-23T07:59:00Z"), false),
        LabDecision::BeforeTime
    );
    // 08:00Z = 09:00 helyi: esedékes.
    assert!(matches!(
        plan(&cfg, t("2026-12-23T08:00:00Z"), false),
        LabDecision::Due { .. }
    ));
}

#[test]
fn summer_time_shifts_the_local_clock() {
    // 2026-07-15: Budapest = UTC+2, tehát 06:59Z = 08:59 helyi.
    let cfg = LabConfig::default();
    assert_eq!(
        plan(&cfg, t("2026-07-15T06:59:00Z"), false),
        LabDecision::BeforeTime
    );
    assert!(matches!(
        plan(&cfg, t("2026-07-15T07:00:00Z"), false),
        LabDecision::Due { .. }
    ));
}

#[test]
fn the_window_ends_yesterday_and_is_rolling() {
    let cfg = LabConfig::default();
    let LabDecision::Due { run_date, from, to } = plan(&cfg, t("2026-12-23T08:00:00Z"), false)
    else {
        panic!("esedékesnek kell lennie");
    };
    assert_eq!(run_date, day("2026-12-23"));
    assert_eq!(to, day("2026-12-22"), "a mai meccsek még nincsenek lezárva");
    assert_eq!(from, day("2026-11-23"), "30 napos gördülő ablak");

    let one = LabConfig {
        window_days: 1,
        ..LabConfig::default()
    };
    let LabDecision::Due { from, to, .. } = plan(&one, t("2026-12-23T08:00:00Z"), false) else {
        panic!("esedékesnek kell lennie");
    };
    assert_eq!(from, to);
    assert_eq!(to, day("2026-12-22"));
}

#[test]
fn a_run_today_blocks_the_same_day_only() {
    let cfg = LabConfig::default();
    assert_eq!(
        plan(&cfg, t("2026-12-23T09:00:00Z"), true),
        LabDecision::AlreadyRan
    );
    // Másnap, ha még nincs mai sor, újra esedékes.
    assert!(matches!(
        plan(&cfg, t("2026-12-24T08:00:00Z"), false),
        LabDecision::Due { .. }
    ));
}

#[test]
fn disabled_never_runs() {
    let cfg = LabConfig {
        enabled: false,
        ..LabConfig::default()
    };
    assert_eq!(
        plan(&cfg, t("2026-12-23T23:00:00Z"), false),
        LabDecision::Disabled
    );
}

fn lookup<'a>(pairs: &'a [(&'a str, &'a str)]) -> impl Fn(&str) -> Option<String> + 'a {
    move |key| {
        pairs
            .iter()
            .find(|(k, _)| *k == key)
            .map(|(_, v)| (*v).to_owned())
    }
}

#[test]
fn config_defaults_and_env_parsing() {
    let (cfg, warnings) = LabConfig::from_lookup(lookup(&[]));
    assert_eq!(cfg, LabConfig::default());
    assert!(cfg.enabled);
    assert_eq!(cfg.at, NaiveTime::from_hms_opt(9, 0, 0).unwrap());
    assert_eq!(cfg.window_days, DEFAULT_WINDOW_DAYS);
    assert_eq!(cfg.window_days, 30);
    assert!(cfg.model_version.is_none());
    assert!(warnings.is_empty());

    let (cfg, warnings) = LabConfig::from_lookup(lookup(&[
        ("LAB_ENABLED", "off"),
        ("LAB_AT", " 18:45 "),
        ("LAB_WINDOW_DAYS", " 14 "),
        ("LAB_MODEL_VERSION", "  teszt-verzio "),
    ]));
    assert!(!cfg.enabled);
    assert_eq!(cfg.at, NaiveTime::from_hms_opt(18, 45, 0).unwrap());
    assert_eq!(cfg.window_days, 14);
    assert_eq!(cfg.model_version.as_deref(), Some("teszt-verzio"));
    assert!(warnings.is_empty());

    let (cfg, warnings) =
        LabConfig::from_lookup(lookup(&[("LAB_AT", "25:00"), ("LAB_WINDOW_DAYS", "0")]));
    assert_eq!(cfg.at, LabConfig::default().at);
    assert_eq!(cfg.window_days, 30);
    assert_eq!(warnings.len(), 2);
}
