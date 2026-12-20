use chrono::{NaiveDate, TimeZone, Utc};
use football_storage::object_store::StoredArtifact;
use football_storage::repositories::day::{DayFilter, fetch_day, fetch_day_gaps};
use football_storage::repositories::worker::{RawCapture, persist_raw};
use football_storage::test_support::test_pool;
use sqlx::PgPool;
use uuid::Uuid;

struct MatchBase {
    competition_id: Uuid,
    season_id: Uuid,
    home_team_id: Uuid,
    away_team_id: Uuid,
}

#[tokio::test]
async fn default_day_contains_publishable_matches() {
    let pool = test_pool().await;
    let base = seed_match_base(&pool).await;
    let match_id = seed_match(
        &pool,
        &base,
        "verified_publish",
        Utc.with_ymd_and_hms(2026, 11, 9, 18, 0, 0).unwrap(),
    )
    .await;
    let provisional_id = seed_match(
        &pool,
        &base,
        "provisional_publish",
        Utc.with_ymd_and_hms(2026, 11, 9, 19, 0, 0).unwrap(),
    )
    .await;
    let withheld_id = seed_match(
        &pool,
        &base,
        "withheld",
        Utc.with_ymd_and_hms(2026, 11, 9, 20, 0, 0).unwrap(),
    )
    .await;

    let rows = fetch_day(
        &pool,
        &DayFilter {
            date: NaiveDate::from_ymd_opt(2026, 11, 9).unwrap(),
            timezone: "Europe/Budapest".into(),
            include_all: false,
            competition_id: None,
            window_days: 0,
            team_id: None,
        },
    )
    .await
    .unwrap();

    assert_eq!(rows.len(), 2);
    let ids: Vec<_> = rows.iter().map(|row| row.match_id).collect();
    assert!(ids.contains(&match_id));
    assert!(ids.contains(&provisional_id));
    assert!(!ids.contains(&withheld_id));

    let all = fetch_day(
        &pool,
        &DayFilter {
            date: NaiveDate::from_ymd_opt(2026, 11, 9).unwrap(),
            timezone: "Europe/Budapest".into(),
            include_all: true,
            competition_id: None,
            window_days: 0,
            team_id: None,
        },
    )
    .await
    .unwrap();
    assert_eq!(all.len(), 3);
}

#[tokio::test]
async fn day_row_includes_display_fields() {
    let pool = test_pool().await;
    let base = seed_match_base(&pool).await;
    let match_id = seed_match(
        &pool,
        &base,
        "verified_publish",
        Utc.with_ymd_and_hms(2026, 11, 9, 18, 0, 0).unwrap(),
    )
    .await;

    sqlx::query("UPDATE core.competition SET tier=1, priority=6 WHERE id=$1")
        .bind(base.competition_id)
        .execute(&pool)
        .await
        .unwrap();
    sqlx::query(
        "INSERT INTO core.match_result (match_id, home_ft, away_ft, home_ht, away_ht)
         VALUES ($1,2,1,1,0)",
    )
    .bind(match_id)
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query("UPDATE core.match SET status='finished' WHERE id=$1")
        .bind(match_id)
        .execute(&pool)
        .await
        .unwrap();
    let source_id = Uuid::now_v7();
    sqlx::query("INSERT INTO ops.source (id, code, display_name) VALUES ($1,'demo','Demó')")
        .bind(source_id)
        .execute(&pool)
        .await
        .unwrap();
    sqlx::query(
        "INSERT INTO fact.odds_snapshot (match_id, source_id, captured_at, market_count)
         VALUES ($1,$2,now(),18)",
    )
    .bind(match_id)
    .bind(source_id)
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO fact.odds_quote
         (match_id, source_id, bookmaker, market, outcome, line, phase, price)
         VALUES ($1,$2,'default','1x2','home',0,'closing',2.2),
                ($1,$2,'default','1x2','draw',0,'closing',3.3),
                ($1,$2,'default','1x2','away',0,'closing',3.2)",
    )
    .bind(match_id)
    .bind(source_id)
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO core.standing (season_id, team_id, position, source_id, captured_at)
         VALUES ($1,$2,8,$3,now()),($1,$4,6,$3,now())",
    )
    .bind(base.season_id)
    .bind(base.home_team_id)
    .bind(source_id)
    .bind(base.away_team_id)
    .execute(&pool)
    .await
    .unwrap();

    let rows = fetch_day(
        &pool,
        &DayFilter {
            date: NaiveDate::from_ymd_opt(2026, 11, 9).unwrap(),
            timezone: "Europe/Budapest".into(),
            include_all: false,
            competition_id: None,
            window_days: 0,
            team_id: None,
        },
    )
    .await
    .unwrap();

    assert_eq!(rows.len(), 1);
    let row = &rows[0];
    assert_eq!(row.competition_name, "NB I");
    assert_eq!(row.country_code.as_deref(), Some("HU"));
    assert_eq!((row.tier, row.priority), (1, 6));
    assert_eq!((row.home_ht, row.away_ht), (Some(1), Some(0)));
    // A pozíció a lezárt eredményekből számol, nem a core.standing
    // pillanatképből (a teszt 8/6-ot tárol, a helyes érték 1/2).
    assert_eq!((row.home_position, row.away_position), (Some(1), Some(2)));
    assert_eq!(row.market_count, Some(18));
    assert_eq!(row.odds_source.as_deref(), Some("Demó"));
    assert_eq!(row.odds.as_ref().unwrap()["home"], 2.2);
    assert!(row.odds_captured_at.is_some());
    // Friss odds sor alapértelmezett állapota a napi nézetben is látszik.
    assert_eq!(row.odds_trust_state.as_deref(), Some("provisional"));
}

#[tokio::test]
async fn day_picks_verified_odds_row() {
    let pool = test_pool().await;
    let base = seed_match_base(&pool).await;
    let match_id = seed_match(
        &pool,
        &base,
        "verified_publish",
        Utc.with_ymd_and_hms(2026, 11, 9, 18, 0, 0).unwrap(),
    )
    .await;

    // Két odds sor ugyanazon a meccsen (composite PK). A provisional forrás
    // uuid-ja szándékosan kisebb: a verified-előnynek a source_id rendezés
    // ellenére is érvényesülnie kell.
    let provisional_source = Uuid::from_u128(1);
    let verified_source = Uuid::from_u128(2);
    for (source_id, code, name) in [
        (provisional_source, "prov-src", "Provisional forrás"),
        (verified_source, "ver-src", "Verified forrás"),
    ] {
        sqlx::query("INSERT INTO ops.source (id, code, display_name) VALUES ($1,$2,$3)")
            .bind(source_id)
            .bind(code)
            .bind(name)
            .execute(&pool)
            .await
            .unwrap();
    }
    sqlx::query(
        "INSERT INTO fact.odds_snapshot (match_id, source_id, captured_at, market_count, trust_state)
         VALUES ($1,$2,now(),18,'provisional'), ($1,$3,now(),18,'verified')",
    )
    .bind(match_id)
    .bind(provisional_source)
    .bind(verified_source)
    .execute(&pool)
    .await
    .unwrap();
    for (source_id, home) in [(provisional_source, 9.9), (verified_source, 1.5)] {
        sqlx::query(
            "INSERT INTO fact.odds_quote
             (match_id, source_id, bookmaker, market, outcome, line, phase, price)
             VALUES ($1,$2,'default','1x2','home',0,'closing',$3),
                    ($1,$2,'default','1x2','draw',0,'closing',3.3),
                    ($1,$2,'default','1x2','away',0,'closing',3.2)",
        )
        .bind(match_id)
        .bind(source_id)
        .bind(home)
        .execute(&pool)
        .await
        .unwrap();
    }

    let rows = fetch_day(
        &pool,
        &DayFilter {
            date: NaiveDate::from_ymd_opt(2026, 11, 9).unwrap(),
            timezone: "Europe/Budapest".into(),
            include_all: false,
            competition_id: None,
            window_days: 0,
            team_id: None,
        },
    )
    .await
    .unwrap();

    // A LATERAL join miatt a meccs NEM duplikálódik, és a verified sor nyer.
    assert_eq!(rows.len(), 1);
    let row = &rows[0];
    assert_eq!(row.match_id, match_id);
    assert_eq!(row.odds_trust_state.as_deref(), Some("verified"));
    assert_eq!(row.odds_source.as_deref(), Some("Verified forrás"));
    assert_eq!(row.odds.as_ref().unwrap()["home"], 1.5);
}

/// S134: a research `status_minute` eljut a napi lekérdezésig. Valós
/// observation → provenance láncon keresztül, migráció nélkül.
#[tokio::test]
async fn fetch_day_returns_research_live_minute() {
    let pool = test_pool().await;
    let base = seed_match_base(&pool).await;
    let match_id = seed_match(
        &pool,
        &base,
        "verified_publish",
        Utc.with_ymd_and_hms(2026, 11, 9, 18, 0, 0).unwrap(),
    )
    .await;

    let artifact = StoredArtifact {
        sha256: "b".repeat(64),
        storage_key: "00/00/minute-test.json.zst".into(),
        byte_size: 2,
        compression: "zstd",
    };
    let now = Utc::now();
    let capture = RawCapture {
        endpoint_key: "e",
        request_url: "http://example.test/",
        request_key: "minute-test",
        requested_at: now,
        received_at: now,
        http_status: 200,
        adapter_version: "1.0",
        parser_version: "1.0",
    };
    let (source_id, capture_id) = persist_raw(
        &pool,
        "research",
        "Research",
        &artifact,
        &capture,
        "application/json",
    )
    .await
    .unwrap();

    let observation_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO stage.observation
         (id, source_id, capture_id, entity_kind, aspect, natural_key,
          source_record_key, observed_at, normalized_payload, schema_version,
          quality_flags, content_hash)
         VALUES ($1,$2,$3,'match','match_core','k','fm:1',now(),
                 '{\"status_minute\":87}'::jsonb,'1.0','{}',$4)",
    )
    .bind(observation_id)
    .bind(source_id)
    .bind(capture_id)
    .bind("hash-minute")
    .execute(&pool)
    .await
    .unwrap();

    sqlx::query(
        "INSERT INTO fact.provenance
         (subject_kind, subject_id, field_key, observation_id, is_selected,
          policy_version, valid_from)
         VALUES ('match',$1,'status',$2,true,'1.0',now())",
    )
    .bind(match_id)
    .bind(observation_id)
    .execute(&pool)
    .await
    .unwrap();

    let rows = fetch_day(
        &pool,
        &DayFilter {
            date: NaiveDate::from_ymd_opt(2026, 11, 9).unwrap(),
            timezone: "Europe/Budapest".into(),
            include_all: false,
            competition_id: None,
            window_days: 0,
            team_id: None,
        },
    )
    .await
    .unwrap();
    let row = rows.iter().find(|row| row.match_id == match_id).unwrap();
    assert_eq!(row.minute, Some(87));
}

/// 2026-12-18: élő pontszám. A research `live_score` csak ÉLŐ státusznál
/// jelenik meg a napi listában; lezárt/scheduled meccsnél nem (a lezárt
/// eredmény a `core.match_result`-ból jön, nem ebből a payloadból).
#[tokio::test]
async fn fetch_day_returns_research_live_score_only_while_live() {
    let pool = test_pool().await;
    let base = seed_match_base(&pool).await;
    let match_id = seed_match(
        &pool,
        &base,
        "verified_publish",
        Utc.with_ymd_and_hms(2026, 11, 9, 18, 0, 0).unwrap(),
    )
    .await;
    sqlx::query("UPDATE core.match SET status='live' WHERE id=$1")
        .bind(match_id)
        .execute(&pool)
        .await
        .unwrap();

    let artifact = StoredArtifact {
        sha256: "c".repeat(64),
        storage_key: "00/00/livescore-test.json.zst".into(),
        byte_size: 2,
        compression: "zstd",
    };
    let now = Utc::now();
    let capture = RawCapture {
        endpoint_key: "e",
        request_url: "http://example.test/",
        request_key: "livescore-test",
        requested_at: now,
        received_at: now,
        http_status: 200,
        adapter_version: "1.0",
        parser_version: "1.0",
    };
    let (source_id, capture_id) = persist_raw(
        &pool,
        "research",
        "Research",
        &artifact,
        &capture,
        "application/json",
    )
    .await
    .unwrap();

    let observation_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO stage.observation
         (id, source_id, capture_id, entity_kind, aspect, natural_key,
          source_record_key, observed_at, normalized_payload, schema_version,
          quality_flags, content_hash)
         VALUES ($1,$2,$3,'match','match_core','k','fm:2',now(),
                 '{\"status_minute\":67,\"live_score\":{\"home\":2,\"away\":1}}'::jsonb,
                 '1.0','{}',$4)",
    )
    .bind(observation_id)
    .bind(source_id)
    .bind(capture_id)
    .bind("hash-livescore")
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO fact.provenance
         (subject_kind, subject_id, field_key, observation_id, is_selected,
          policy_version, valid_from)
         VALUES ('match',$1,'status',$2,true,'1.0',now())",
    )
    .bind(match_id)
    .bind(observation_id)
    .execute(&pool)
    .await
    .unwrap();

    let filter = DayFilter {
        date: NaiveDate::from_ymd_opt(2026, 11, 9).unwrap(),
        timezone: "Europe/Budapest".into(),
        include_all: false,
        competition_id: None,
        window_days: 0,
        team_id: None,
    };
    let rows = fetch_day(&pool, &filter).await.unwrap();
    let row = rows.iter().find(|row| row.match_id == match_id).unwrap();
    assert_eq!(row.home_score, Some(2), "élő pontszám a payloadból");
    assert_eq!(row.away_score, Some(1));
    assert_eq!(row.minute, Some(67));

    // Ugyanez a payload `finished` státusz mellett: a payload pontszáma NEM
    // szivároghat ki (a lezárt eredmény a core.match_result-ból jön).
    sqlx::query("UPDATE core.match SET status='finished' WHERE id=$1")
        .bind(match_id)
        .execute(&pool)
        .await
        .unwrap();
    let rows = fetch_day(&pool, &filter).await.unwrap();
    let row = rows.iter().find(|row| row.match_id == match_id).unwrap();
    assert_eq!(
        row.home_score, None,
        "lezárt meccsnél a payload pontszáma nem jöhet ki"
    );
}

async fn seed_match_base(pool: &PgPool) -> MatchBase {
    let country_id = Uuid::now_v7();
    let competition_entity_id = Uuid::now_v7();
    let competition_id = Uuid::now_v7();
    let season_id = Uuid::now_v7();
    let home_entity_id = Uuid::now_v7();
    let home_team_id = Uuid::now_v7();
    let away_entity_id = Uuid::now_v7();
    let away_team_id = Uuid::now_v7();

    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,'HU','Hungary')")
        .bind(country_id)
        .execute(pool)
        .await
        .unwrap();
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition','NB I')",
    )
    .bind(competition_entity_id)
    .execute(pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO core.competition (id, entity_id, country_id, name)
         VALUES ($1,$2,$3,'NB I')",
    )
    .bind(competition_id)
    .bind(competition_entity_id)
    .bind(country_id)
    .execute(pool)
    .await
    .unwrap();
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'2026/27')")
        .bind(season_id)
        .bind(competition_id)
        .execute(pool)
        .await
        .unwrap();

    for (entity_id, team_id, name) in [
        (home_entity_id, home_team_id, "Újpest"),
        (away_entity_id, away_team_id, "Győr"),
    ] {
        sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'team',$2)")
            .bind(entity_id)
            .bind(name)
            .execute(pool)
            .await
            .unwrap();
        sqlx::query(
            "INSERT INTO core.team
             (id, entity_id, country_id, name, gender, age_group, branch)
             VALUES ($1,$2,$3,$4,'male','senior','senior')",
        )
        .bind(team_id)
        .bind(entity_id)
        .bind(country_id)
        .bind(name)
        .execute(pool)
        .await
        .unwrap();
    }

    MatchBase {
        competition_id,
        season_id,
        home_team_id,
        away_team_id,
    }
}

async fn seed_match(
    pool: &PgPool,
    base: &MatchBase,
    state: &str,
    kickoff_at: chrono::DateTime<Utc>,
) -> Uuid {
    let match_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
         (id, competition_id, season_id, round_label, home_team_id, away_team_id,
          kickoff_at, competition_timezone, status)
         VALUES ($1,$2,$3,'12',$4,$5,$6,'Europe/Budapest','scheduled')",
    )
    .bind(match_id)
    .bind(base.competition_id)
    .bind(base.season_id)
    .bind(base.home_team_id)
    .bind(base.away_team_id)
    .bind(kickoff_at)
    .execute(pool)
    .await
    .unwrap();

    sqlx::query(
        "INSERT INTO ops.publish_gate
         (id, match_id, publish_date, state, rule_set_version, blockers, evaluated_at)
         VALUES ($1,$2,'2026-11-09',$3,'verification-1.0','[]',now())",
    )
    .bind(Uuid::now_v7())
    .bind(match_id)
    .bind(state)
    .execute(pool)
    .await
    .unwrap();

    match_id
}

#[tokio::test]
async fn day_json_uses_bookmaker_chain() {
    let pool = test_pool().await;
    let base = seed_match_base(&pool).await;
    let match_id = seed_match(
        &pool,
        &base,
        "verified_publish",
        Utc.with_ymd_and_hms(2026, 11, 9, 18, 0, 0).unwrap(),
    )
    .await;
    let source_id = Uuid::now_v7();
    sqlx::query("INSERT INTO ops.source (id, code, display_name) VALUES ($1,'b365','B365')")
        .bind(source_id)
        .execute(&pool)
        .await
        .unwrap();
    sqlx::query(
        "INSERT INTO fact.odds_snapshot (match_id, source_id, captured_at, market_count)
         VALUES ($1,$2,now(),3)",
    )
    .bind(match_id)
    .bind(source_id)
    .execute(&pool)
    .await
    .unwrap();
    // B365 + Avg ugyanarra a kulcsra: a lánc B365-öt választ.
    sqlx::query(
        "INSERT INTO fact.odds_quote
         (match_id, source_id, bookmaker, market, outcome, line, phase, price)
         VALUES ($1,$2,'B365','1x2','home',0,'closing',1.75),
                ($1,$2,'Avg','1x2','home',0,'closing',1.85)",
    )
    .bind(match_id)
    .bind(source_id)
    .execute(&pool)
    .await
    .unwrap();

    let rows = fetch_day(
        &pool,
        &DayFilter {
            date: NaiveDate::from_ymd_opt(2026, 11, 9).unwrap(),
            timezone: "Europe/Budapest".into(),
            include_all: false,
            competition_id: None,
            window_days: 0,
            team_id: None,
        },
    )
    .await
    .unwrap();
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0].odds.as_ref().unwrap()["home"], 1.75);
}

#[tokio::test]
async fn editorial_hold_hides_match_from_day() {
    let pool = test_pool().await;
    let base = seed_match_base(&pool).await;
    let held_id = seed_match(
        &pool,
        &base,
        "verified_publish",
        Utc.with_ymd_and_hms(2026, 11, 9, 18, 0, 0).unwrap(),
    )
    .await;
    let visible_id = seed_match(
        &pool,
        &base,
        "verified_publish",
        Utc.with_ymd_and_hms(2026, 11, 9, 20, 0, 0).unwrap(),
    )
    .await;

    sqlx::query(
        "INSERT INTO ops.editorial_hold (match_id, reason, note)
         VALUES ($1, 'SOURCE_CONTRADICTION', 'S50 teszt')",
    )
    .bind(held_id)
    .execute(&pool)
    .await
    .unwrap();

    let rows = fetch_day(
        &pool,
        &DayFilter {
            date: NaiveDate::from_ymd_opt(2026, 11, 9).unwrap(),
            timezone: "Europe/Budapest".into(),
            include_all: true,
            competition_id: None,
            window_days: 0,
            team_id: None,
        },
    )
    .await
    .unwrap();

    let ids: Vec<_> = rows.iter().map(|row| row.match_id).collect();
    assert_eq!(ids, vec![visible_id]);
    assert!(!ids.contains(&held_id));
}

/// 2026-12-02: a v1 `date_only` placeholder napja éjfélen átcsúszhat a valós
/// meccshez képest (Coventry–Ipswich: placeholder 12-02, a lejátszott meccs
/// 12-01 este). A napi lista a placeholder helyett a lezárt, pontos sort
/// mutatja, és a hiány-mutatók sem számolják a rejtett sort — de csak addig,
/// amíg a helyőrzőnek nincs saját eredménye: azt nem rejthetjük el.
#[tokio::test]
async fn cross_midnight_placeholder_is_hidden_only_without_a_result() {
    let pool = test_pool().await;
    let base = seed_match_base(&pool).await;

    let placeholder_id = seed_match(
        &pool,
        &base,
        "verified_publish",
        Utc.with_ymd_and_hms(2026, 11, 10, 12, 0, 0).unwrap(),
    )
    .await;
    sqlx::query(
        "UPDATE core.match SET kickoff_precision='date_only', status='scheduled' WHERE id=$1",
    )
    .bind(placeholder_id)
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query("UPDATE ops.publish_gate SET publish_date='2026-11-10' WHERE match_id=$1")
        .bind(placeholder_id)
        .execute(&pool)
        .await
        .unwrap();

    let played_id = seed_match(
        &pool,
        &base,
        "verified_publish",
        Utc.with_ymd_and_hms(2026, 11, 9, 20, 0, 0).unwrap(),
    )
    .await;
    sqlx::query("UPDATE core.match SET status='finished' WHERE id=$1")
        .bind(played_id)
        .execute(&pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,2,0)")
        .bind(played_id)
        .execute(&pool)
        .await
        .unwrap();

    let filter_for = |date: NaiveDate| DayFilter {
        date,
        timezone: "Europe/Budapest".into(),
        include_all: false,
        competition_id: None,
        window_days: 0,
        team_id: None,
    };
    let placeholder_day = fetch_day(
        &pool,
        &filter_for(NaiveDate::from_ymd_opt(2026, 11, 10).unwrap()),
    )
    .await
    .unwrap();
    assert!(
        placeholder_day.is_empty(),
        "a lejátszott meccs placeholder sora nem jelenhet meg a következő napon"
    );
    let gap_day = fetch_day_gaps(
        &pool,
        &filter_for(NaiveDate::from_ymd_opt(2026, 11, 10).unwrap()),
    )
    .await
    .unwrap();
    assert_eq!(gap_day.missing_kickoff, 0, "a rejtett sor nem hiány-mutató");

    let played_day = fetch_day(
        &pool,
        &filter_for(NaiveDate::from_ymd_opt(2026, 11, 9).unwrap()),
    )
    .await
    .unwrap();
    assert_eq!(played_day.len(), 1);
    assert_eq!(played_day[0].match_id, played_id);
    assert_eq!(played_day[0].home_score, Some(2));

    // Ha a helyőrző mégis eredményt kap, az adat nem tűnhet el.
    sqlx::query("UPDATE core.match SET status='finished' WHERE id=$1")
        .bind(placeholder_id)
        .execute(&pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,1,0)")
        .bind(placeholder_id)
        .execute(&pool)
        .await
        .unwrap();
    let with_result = fetch_day(
        &pool,
        &filter_for(NaiveDate::from_ymd_opt(2026, 11, 10).unwrap()),
    )
    .await
    .unwrap();
    assert_eq!(with_result.len(), 1);
    assert_eq!(with_result[0].match_id, placeholder_id);
}
