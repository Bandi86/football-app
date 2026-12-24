//! A napi Kitti Labor őrének tesztjei (2026-12-23). Tiszta döntés, nincs DB-írás.

use chrono::{DateTime, NaiveDate, NaiveTime, Utc};
use football_worker::best_of::versions_to_run;
use football_worker::lab::{
    DEFAULT_WINDOW_DAYS, LabConfig, LabDecision, day_complete, expected_scopes, plan,
};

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

#[test]
fn best_of_versions_skip_already_stored_and_keep_order() {
    let versions = vec!["v1".to_string(), "v2".to_string(), "v3".to_string()];
    let present = vec!["v2".to_string()];
    assert_eq!(versions_to_run(&versions, &present), vec!["v1", "v3"]);
    // Ha minden verzió kész, nincs mit futtatni.
    assert!(versions_to_run(&versions, &versions).is_empty());
    // Üres verziólista: nincs predikció, nincs futás.
    assert!(versions_to_run(&[], &present).is_empty());
    // Idegen verzió nem számít elkészültnek.
    let foreign = vec!["v9".to_string()];
    assert_eq!(versions_to_run(&versions, &foreign), versions);
}

#[test]
fn day_is_complete_only_when_every_version_and_scope_is_present() {
    let versions = vec!["v1".to_string(), "v2".to_string()];
    let scopes = expected_scopes(&["dc", "dnb"]);
    assert_eq!(scopes, vec!["all", "market:dc", "market:dnb"]);
    let pair = |v: &str, s: &str| (v.to_string(), s.to_string());

    // v1 teljes, v2 csak az all: a nap NEM kész → a következő tick pótol.
    let partial = vec![
        pair("v1", "all"),
        pair("v1", "market:dc"),
        pair("v1", "market:dnb"),
        pair("v2", "all"),
    ];
    assert!(!day_complete(&versions, &scopes, &partial));

    // v2-ből hiányzik egy piac: még mindig nem kész.
    let mut almost = partial.clone();
    almost.push(pair("v2", "market:dc"));
    assert!(!day_complete(&versions, &scopes, &almost));

    // Minden verzió × scope megvan: kész.
    let mut full = almost;
    full.push(pair("v2", "market:dnb"));
    assert!(day_complete(&versions, &scopes, &full));

    // Üres lista (nincs predikció): nincs értelmes hiány, késznek számít.
    assert!(day_complete(&[], &scopes, &[]));
    // Idegen verzió sora nem számít pótlásnak.
    let mut foreign = full.clone();
    foreign.push(pair("v3", "all"));
    assert!(day_complete(&versions, &scopes, &foreign));
    assert!(!day_complete(
        &["v1".to_string(), "v3".to_string()],
        &scopes,
        &foreign
    ));
}
