//! A napi előrejelzés őrének tesztjei (2026-12-23). Tiszta döntés, nincs DB-írás.

use chrono::{DateTime, Duration, NaiveTime, Utc};
use football_worker::forecast::{
    DEFAULT_WINDOW_HOURS, ForecastConfig, ForecastDecision, GUARD_HOURS, plan,
};

fn t(s: &str) -> DateTime<Utc> {
    DateTime::parse_from_rfc3339(s).unwrap().with_timezone(&Utc)
}

#[test]
fn before_the_local_time_nothing_runs() {
    // 2026-12-23: Budapest = UTC+1, tehát 07:14Z = 08:14 helyi.
    let cfg = ForecastConfig::default();
    assert_eq!(
        plan(&cfg, t("2026-12-23T07:14:00Z"), None),
        ForecastDecision::BeforeTime
    );
    assert!(matches!(
        plan(&cfg, t("2026-12-23T07:15:00Z"), None),
        ForecastDecision::Due { .. }
    ));
}

#[test]
fn summer_time_shifts_the_local_clock() {
    // 2026-07-15: Budapest = UTC+2, tehát 06:14Z = 08:14 helyi.
    let cfg = ForecastConfig::default();
    assert_eq!(
        plan(&cfg, t("2026-07-15T06:14:00Z"), None),
        ForecastDecision::BeforeTime
    );
    assert!(matches!(
        plan(&cfg, t("2026-07-15T06:15:00Z"), None),
        ForecastDecision::Due { .. }
    ));
}

#[test]
fn the_window_is_48_hours_from_now() {
    let cfg = ForecastConfig::default();
    let ForecastDecision::Due { cutoff, until } = plan(&cfg, t("2026-12-23T07:15:00Z"), None)
    else {
        panic!("esedékesnek kell lennie");
    };
    assert_eq!(cutoff, t("2026-12-23T07:15:00Z"));
    assert_eq!(until - cutoff, Duration::hours(DEFAULT_WINDOW_HOURS));
    let custom = ForecastConfig {
        window_hours: 12,
        ..ForecastConfig::default()
    };
    let ForecastDecision::Due { cutoff, until } = plan(&custom, t("2026-12-23T07:15:00Z"), None)
    else {
        panic!("esedékesnek kell lennie");
    };
    assert_eq!(until - cutoff, Duration::hours(12));
}

#[test]
fn a_recent_run_blocks_again_until_the_guard_expires() {
    let cfg = ForecastConfig::default();
    // 13:00Z = 14:00 helyi; +19h = 08:00Z = 09:00 helyi (már 08:15 után).
    let last = t("2026-12-23T13:00:00Z");
    assert_eq!(
        plan(&cfg, last + Duration::hours(GUARD_HOURS - 1), Some(last)),
        ForecastDecision::AlreadyRan { last_run: last }
    );
    assert!(matches!(
        plan(&cfg, last + Duration::hours(GUARD_HOURS), Some(last)),
        ForecastDecision::Due { .. }
    ));
}

#[test]
fn disabled_never_runs() {
    let cfg = ForecastConfig {
        enabled: false,
        ..ForecastConfig::default()
    };
    assert_eq!(
        plan(&cfg, t("2026-12-23T23:00:00Z"), None),
        ForecastDecision::Disabled
    );
}

#[test]
fn config_defaults_and_env_parsing() {
    let (cfg, warnings) = ForecastConfig::from_lookup(|_| None);
    assert_eq!(cfg, ForecastConfig::default());
    assert_eq!(cfg.at, NaiveTime::from_hms_opt(8, 15, 0).unwrap());
    assert_eq!(cfg.window_hours, 72);
    assert!(warnings.is_empty());

    let (cfg, warnings) = ForecastConfig::from_lookup(|key| match key {
        "FORECAST_ENABLED" => Some("off".to_owned()),
        "FORECAST_AT" => Some(" 05:15 ".to_owned()),
        "FORECAST_WINDOW_HOURS" => Some(" 72 ".to_owned()),
        _ => None,
    });
    assert!(!cfg.enabled);
    assert_eq!(cfg.at, NaiveTime::from_hms_opt(5, 15, 0).unwrap());
    assert_eq!(cfg.window_hours, 72);
    assert!(warnings.is_empty());

    let (cfg, warnings) = ForecastConfig::from_lookup(|key| match key {
        "FORECAST_AT" => Some("25:00".to_owned()),
        "FORECAST_WINDOW_HOURS" => Some("0".to_owned()),
        _ => None,
    });
    assert_eq!(cfg.at, ForecastConfig::default().at);
    assert_eq!(cfg.window_hours, 72);
    assert_eq!(warnings.len(), 2);
}
