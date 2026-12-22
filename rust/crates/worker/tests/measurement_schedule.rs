//! A napi mérés őrének tesztjei (M3). Tiszta döntés, nincs DB-írás.

use chrono::{DateTime, NaiveDate, NaiveTime, Utc};
use football_worker::measurement::{
    DEFAULT_ALERT_MARGIN, FAILURE_RETRY_MINUTES, FailureThrottle, GUARD_HOURS, MeasureConfig,
    MeasureDecision, MeasureWindow, latest_run, plan,
};

fn t(s: &str) -> DateTime<Utc> {
    DateTime::parse_from_rfc3339(s).unwrap().with_timezone(&Utc)
}

fn day(s: &str) -> NaiveDate {
    NaiveDate::parse_from_str(s, "%Y-%m-%d").unwrap()
}

#[test]
fn before_the_local_time_nothing_runs() {
    // 2026-12-21: Budapest = UTC+1, tehát 07:29Z = 08:29 helyi.
    let cfg = MeasureConfig::default();
    assert_eq!(
        plan(&cfg, t("2026-12-21T07:29:00Z"), None),
        MeasureDecision::BeforeTime
    );
    // 07:30Z = 08:30 helyi: esedékes.
    assert!(matches!(
        plan(&cfg, t("2026-12-21T07:30:00Z"), None),
        MeasureDecision::Due(_)
    ));
}

#[test]
fn summer_time_shifts_the_local_clock() {
    // 2026-07-15: Budapest = UTC+2, tehát 06:29Z = 08:29 helyi.
    let cfg = MeasureConfig::default();
    assert_eq!(
        plan(&cfg, t("2026-07-15T06:29:00Z"), None),
        MeasureDecision::BeforeTime
    );
    assert!(matches!(
        plan(&cfg, t("2026-07-15T06:30:00Z"), None),
        MeasureDecision::Due(_)
    ));
}

#[test]
fn the_window_is_rolling_and_ends_today() {
    let cfg = MeasureConfig::default();
    let MeasureDecision::Due(window) = plan(&cfg, t("2026-12-21T07:30:00Z"), None) else {
        panic!("esedékesnek kell lennie");
    };
    assert_eq!(
        window,
        MeasureWindow {
            from: day("2026-11-22"),
            to: day("2026-12-21"),
        },
        "30 napos gördülő ablak"
    );
    // Egy napos ablak: ugyanaz a nap.
    let one = MeasureConfig {
        window_days: 1,
        ..MeasureConfig::default()
    };
    let MeasureDecision::Due(window) = plan(&one, t("2026-12-21T07:30:00Z"), None) else {
        panic!("esedékesnek kell lennie");
    };
    assert_eq!(window.from, window.to);
}

#[test]
fn a_recent_run_blocks_the_same_day() {
    let cfg = MeasureConfig::default();
    let now = t("2026-12-21T09:00:00Z");
    let last = t("2026-12-21T07:35:00Z");
    assert_eq!(
        plan(&cfg, now, Some(last)),
        MeasureDecision::AlreadyRan { last_run: last }
    );
}

#[test]
fn the_guard_expires_after_the_limit() {
    let cfg = MeasureConfig::default();
    let now = t("2026-12-21T08:00:00Z");
    // 22 óra: a 20 órás őr lejárt.
    let old = now - chrono::Duration::hours(GUARD_HOURS + 2);
    assert!(matches!(
        plan(&cfg, now, Some(old)),
        MeasureDecision::Due(_)
    ));
    // 19 óra: még blokkol.
    let young = now - chrono::Duration::hours(GUARD_HOURS - 1);
    assert!(matches!(
        plan(&cfg, now, Some(young)),
        MeasureDecision::AlreadyRan { .. }
    ));
}

#[test]
fn a_failure_throttles_the_retry() {
    let mut throttle = FailureThrottle::new();
    let failed_at = t("2026-12-21T07:30:00Z");
    assert!(throttle.allows(failed_at), "első próba engedett");
    throttle.record_failure(failed_at);
    // 59 perc: még tart a várakozás.
    assert!(!throttle.allows(failed_at + chrono::Duration::minutes(FAILURE_RETRY_MINUTES - 1)));
    // Pontosan ennyi idő után újra lehet.
    assert!(throttle.allows(failed_at + chrono::Duration::minutes(FAILURE_RETRY_MINUTES)));
}

#[test]
fn a_success_clears_the_throttle() {
    let mut throttle = FailureThrottle::new();
    let failed_at = t("2026-12-21T07:30:00Z");
    throttle.record_failure(failed_at);
    assert!(!throttle.allows(failed_at));
    throttle.clear();
    assert!(throttle.allows(failed_at), "siker után azonnal újra lehet");
}

/// Egy kulcs-kereső a `from_lookup` tesztjeihez: a kapott kulccsal néz fel.
fn lookup<'a>(pairs: &'a [(&'a str, &'a str)]) -> impl Fn(&str) -> Option<String> + 'a {
    move |key| {
        pairs
            .iter()
            .find(|(k, _)| *k == key)
            .map(|(_, v)| (*v).to_owned())
    }
}

#[test]
fn an_empty_run_counts_as_ran() {
    let cfg = MeasureConfig::default();
    let now = t("2026-12-21T09:00:00Z");
    let db_last = t("2026-12-20T09:00:00Z");
    let memory_last = t("2026-12-21T08:31:00Z");
    // Csak a DB száma: 24 óra eltelt, esedékes lenne.
    assert!(matches!(
        plan(&cfg, now, latest_run(Some(db_last), None)),
        MeasureDecision::Due(_)
    ));
    // A memóriabeli üres futás lefutottnak számít.
    assert_eq!(
        plan(&cfg, now, latest_run(Some(db_last), Some(memory_last))),
        MeasureDecision::AlreadyRan {
            last_run: memory_last
        }
    );
    // A későbbi nyer, akármelyik oldalon van.
    assert_eq!(
        latest_run(Some(memory_last), Some(db_last)),
        Some(memory_last)
    );
    assert_eq!(latest_run(None, None), None);
    assert_eq!(latest_run(None, Some(memory_last)), Some(memory_last));
}

#[test]
fn config_defaults_without_env() {
    let (cfg, warnings) = MeasureConfig::from_lookup(lookup(&[]));
    assert_eq!(cfg, MeasureConfig::default());
    assert!(cfg.enabled);
    assert_eq!(cfg.window_days, 30);
    assert!(cfg.model_version.is_none());
    assert_eq!(cfg.alert_margin, DEFAULT_ALERT_MARGIN);
    assert_eq!(DEFAULT_ALERT_MARGIN, 0.02);
    assert!(warnings.is_empty());
}

#[test]
fn alert_margin_parses_and_rejects_bad_values() {
    let (cfg, warnings) = MeasureConfig::from_lookup(lookup(&[("MEASURE_ALERT_MARGIN", "0.05")]));
    assert_eq!(cfg.alert_margin, 0.05);
    assert!(warnings.is_empty());
    // 0 = szigorú összehasonlítás, érvényes érték.
    let (cfg, warnings) = MeasureConfig::from_lookup(lookup(&[("MEASURE_ALERT_MARGIN", "0")]));
    assert_eq!(cfg.alert_margin, 0.0);
    assert!(warnings.is_empty());
    // 1 alatti legnagyobb érték érvényes.
    let (cfg, warnings) = MeasureConfig::from_lookup(lookup(&[("MEASURE_ALERT_MARGIN", "0.99")]));
    assert_eq!(cfg.alert_margin, 0.99);
    assert!(warnings.is_empty());
    // Negatív, nem szám, 1 (határ) és 1 feletti, üres: alapérték + figyelmeztetés.
    for value in ["-0.1", "abc", "1", "1.0", "1.5", ""] {
        let (cfg, warnings) =
            MeasureConfig::from_lookup(lookup(&[("MEASURE_ALERT_MARGIN", value)]));
        assert_eq!(cfg.alert_margin, DEFAULT_ALERT_MARGIN, "{value}");
        assert_eq!(warnings.len(), 1, "{value}");
        assert!(warnings[0].contains("MEASURE_ALERT_MARGIN"));
    }
}

#[test]
fn enabled_is_case_insensitive() {
    for value in ["false", "FALSE", "False", "0", "no", "NO", "off", "OfF"] {
        let (cfg, warnings) = MeasureConfig::from_lookup(lookup(&[("MEASURE_ENABLED", value)]));
        assert!(!cfg.enabled, "{value} kikapcsol");
        assert!(warnings.is_empty(), "{value} nem hiba");
    }
    for value in ["true", "TRUE", "1", "yes", "igen"] {
        let (cfg, _) = MeasureConfig::from_lookup(lookup(&[("MEASURE_ENABLED", value)]));
        assert!(cfg.enabled, "{value} bekapcsol");
    }
}

#[test]
fn invalid_time_and_window_fall_back_with_one_warning() {
    let (cfg, warnings) = MeasureConfig::from_lookup(lookup(&[
        ("MEASURE_AT", "25:00"),
        ("MEASURE_WINDOW_DAYS", "0"),
    ]));
    assert_eq!(cfg.at, MeasureConfig::default().at);
    assert_eq!(cfg.window_days, 30);
    assert_eq!(warnings.len(), 2, "egy figyelmeztetés mezőnként");
    assert!(warnings[0].contains("MEASURE_AT"));
    assert!(warnings[1].contains("MEASURE_WINDOW_DAYS"));

    // Negatív és nem szám ablak is hiba.
    for value in ["-5", "abc", ""] {
        let (cfg, warnings) = MeasureConfig::from_lookup(lookup(&[("MEASURE_WINDOW_DAYS", value)]));
        assert_eq!(cfg.window_days, 30, "{value}");
        assert_eq!(warnings.len(), 1, "{value}");
    }
}

#[test]
fn valid_values_are_used() {
    let (cfg, warnings) = MeasureConfig::from_lookup(lookup(&[
        ("MEASURE_AT", " 20:15 "),
        ("MEASURE_WINDOW_DAYS", " 45 "),
        ("MEASURE_MODEL_VERSION", "  teszt-verzio  "),
    ]));
    assert_eq!(cfg.at, NaiveTime::from_hms_opt(20, 15, 0).unwrap());
    assert_eq!(cfg.window_days, 45);
    assert_eq!(cfg.model_version.as_deref(), Some("teszt-verzio"));
    assert!(warnings.is_empty());
    // Csak szóköz: nincs felülírás.
    let (cfg, _) = MeasureConfig::from_lookup(lookup(&[("MEASURE_MODEL_VERSION", "   ")]));
    assert!(cfg.model_version.is_none());
}

#[test]
fn disabled_never_runs() {
    let cfg = MeasureConfig {
        enabled: false,
        ..MeasureConfig::default()
    };
    assert_eq!(
        plan(&cfg, t("2026-12-21T23:00:00Z"), None),
        MeasureDecision::Disabled
    );
}

#[test]
fn a_custom_local_time_is_respected() {
    let cfg = MeasureConfig {
        at: NaiveTime::from_hms_opt(20, 0, 0).unwrap(),
        ..MeasureConfig::default()
    };
    // 12:00Z = 13:00 helyi: még korai.
    assert_eq!(
        plan(&cfg, t("2026-12-21T12:00:00Z"), None),
        MeasureDecision::BeforeTime
    );
    // 19:00Z = 20:00 helyi: esedékes.
    assert!(matches!(
        plan(&cfg, t("2026-12-21T19:00:00Z"), None),
        MeasureDecision::Due(_)
    ));
}
