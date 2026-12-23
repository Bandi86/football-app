//! S196: analytics.metric upsert/idempotencia és lista.
//! 2026-12-21 (E2): a piaconkénti predikciós minta a 8 mért piacot adja vissza.

use chrono::NaiveDate;
use football_storage::repositories::analytics::{self, NewMeasurement};
use football_storage::test_support::{seed_min_match, test_pool};
use uuid::Uuid;

fn measurement(hash: &str) -> NewMeasurement {
    NewMeasurement {
        model_version: "test-v1".to_owned(),
        date_from: NaiveDate::from_ymd_opt(2026, 11, 1).unwrap(),
        date_to: NaiveDate::from_ymd_opt(2026, 11, 27).unwrap(),
        market: "1x2".to_owned(),
        sample_size: 10,
        brier: 0.20,
        brier_baseline: 0.22,
        brier_market: Some(0.20),
        difference: -0.02,
        ci_low: -0.04,
        ci_high: 0.01,
        log_loss: 0.65,
        wilson_low: 0.40,
        wilson_high: 0.80,
        inputs_hash: hash.to_owned(),
    }
}

/// A mérésnek a dc, dnb, odd_even és clean sheet piacokra is kapnia kell
/// predikciós sort; az `exact_score` marad kívül.
#[tokio::test]
async fn prediction_samples_cover_the_eight_measured_markets() {
    let pool = test_pool().await;
    let (match_id, _source_id) = seed_min_match(&pool).await;
    sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,1,1)")
        .bind(match_id)
        .execute(&pool)
        .await
        .expect("eredmény");

    let markets: [(&str, f64, &[&str]); 9] = [
        ("1x2", 0.0, &["home", "draw", "away"]),
        ("ou", 2.5, &["over", "under"]),
        ("btts", 0.0, &["yes", "no"]),
        ("dc", 0.0, &["home_draw", "home_away", "draw_away"]),
        ("dnb", 0.0, &["home", "away"]),
        ("odd_even", 0.0, &["odd", "even"]),
        ("home_clean_sheet", 0.0, &["yes", "no"]),
        ("away_clean_sheet", 0.0, &["yes", "no"]),
        ("exact_score", 0.0, &["11"]),
    ];
    for (market, line, outcomes) in markets {
        for (index, outcome) in outcomes.iter().enumerate() {
            let probability = 0.4 + 0.1 * index as f64;
            sqlx::query(
                "INSERT INTO analytics.prediction
                 (id, match_id, model_version, market, outcome, line, probability,
                  fair_odds, edge, quality, inputs_hash, as_of)
                 VALUES ($1,$2,'measure-test',$3,$4,$5,$6,2.0,0,'ok','h','2026-11-14T12:00:00Z')",
            )
            .bind(uuid::Uuid::now_v7())
            .bind(match_id)
            .bind(market)
            .bind(*outcome)
            .bind(line)
            .bind(probability)
            .execute(&pool)
            .await
            .expect("predikció");
        }
    }

    // Egy másik gólszám-vonal nem kerülhet a mintába: az over és under
    // különböző vonalról vett értéke nem összegezhető 1-re.
    for outcome in ["over", "under"] {
        sqlx::query(
            "INSERT INTO analytics.prediction
             (id, match_id, model_version, market, outcome, line, probability,
              fair_odds, edge, quality, inputs_hash, as_of)
             VALUES ($1,$2,'measure-test','ou',$3,3.5,0.5,2.0,0,'ok','h','2026-11-14T12:00:00Z')",
        )
        .bind(uuid::Uuid::now_v7())
        .bind(match_id)
        .bind(outcome)
        .execute(&pool)
        .await
        .expect("más vonalú predikció");
    }

    let measured: [&str; 8] = [
        "1x2",
        "ou",
        "btts",
        "dc",
        "dnb",
        "odd_even",
        "home_clean_sheet",
        "away_clean_sheet",
    ];
    let from = NaiveDate::from_ymd_opt(2026, 11, 14).unwrap();
    let rows = analytics::prediction_market_samples(&pool, "measure-test", from, from, &measured)
        .await
        .unwrap();

    assert_eq!(rows.len(), 18, "8 piac 18 kimenetele, exact_score nélkül");
    let mut seen: Vec<&str> = rows.iter().map(|row| row.market.as_str()).collect();
    seen.sort_unstable();
    seen.dedup();
    assert_eq!(seen.len(), 8);
    assert!(!seen.contains(&"exact_score"));
    let ou: Vec<_> = rows.iter().filter(|row| row.market == "ou").collect();
    assert_eq!(ou.len(), 2, "csak a 2,5 vonal két kimenetele");
    for row in ou {
        assert!(
            (row.line - 2.5).abs() < 1e-9,
            "az ou vonala megjön: {}",
            row.line
        );
    }
    let home = rows
        .iter()
        .find(|row| row.market == "1x2" && row.outcome == "home")
        .expect("1x2 home sor");
    assert_eq!((home.home_ft, home.away_ft), (1, 1));
}

/// A piaci minta a dc, dnb, clean sheet és odd_even piacokra is jön, és a
/// Tippmix `double_chance` (`1x`/`12`/`2x`) a kanonikus `dc` nevekre képződik.
async fn seed_market_odds(pool: &sqlx::PgPool, match_id: Uuid, observed_at: &str) {
    let source_id: Uuid = sqlx::query_scalar(
        "INSERT INTO ops.source (id, code, display_name) VALUES ($1,'research','Research')
         ON CONFLICT (code) DO UPDATE SET display_name=EXCLUDED.display_name RETURNING id",
    )
    .bind(Uuid::now_v7())
    .fetch_one(pool)
    .await
    .expect("source");

    let artifact_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO raw.artifact
         (id, content_sha256, compression, byte_size, storage_key, media_type)
         VALUES ($1,$2,'none',0,$3,'application/json')",
    )
    .bind(artifact_id)
    .bind(format!("sha-{artifact_id}"))
    .bind(format!("key-{artifact_id}"))
    .execute(pool)
    .await
    .expect("artifact");
    let capture_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO raw.capture
         (id, source_id, artifact_id, endpoint_key, request_url, requested_at,
          received_at, http_status, adapter_version, parser_version, request_key)
         VALUES ($1,$2,$3,'day','https://example.test/day',now(),now(),200,'t','p',$4)",
    )
    .bind(capture_id)
    .bind(source_id)
    .bind(artifact_id)
    .bind(format!("req-{capture_id}"))
    .execute(pool)
    .await
    .expect("capture");

    // A kétesély a régi Tippmix-nevekkel jön (alias), a dnb kanonikus nevekkel.
    let payload = serde_json::json!({
        "canonical_match_id": null,
        "quotes": [
            {"market":"double_chance","outcome":"1x","line":0,"price":1.32,"bookmaker":"Tippmix","phase":"opening"},
            {"market":"double_chance","outcome":"12","line":0,"price":1.30,"bookmaker":"Tippmix","phase":"opening"},
            {"market":"double_chance","outcome":"2x","line":0,"price":1.35,"bookmaker":"Tippmix","phase":"opening"},
            {"market":"dnb","outcome":"home","line":0,"price":1.55,"bookmaker":"Tippmix","phase":"opening"},
            {"market":"dnb","outcome":"away","line":0,"price":2.60,"bookmaker":"Tippmix","phase":"opening"},
        ],
        "market_count": 2,
    });
    let natural_key = format!("fm:test-{match_id}");
    sqlx::query(
        "INSERT INTO stage.observation
         (id, source_id, capture_id, entity_kind, aspect, natural_key,
          source_record_key, observed_at, normalized_payload,
          schema_version, quality_flags, content_hash)
         VALUES ($1,$2,$3,'match','match_odds',$4,$4,$5,$6,'1.0','{}',$7)",
    )
    .bind(Uuid::now_v7())
    .bind(source_id)
    .bind(capture_id)
    .bind(&natural_key)
    .bind(
        chrono::DateTime::parse_from_rfc3339(observed_at)
            .expect("observed_at")
            .with_timezone(&chrono::Utc),
    )
    .bind(&payload)
    .bind(format!("hash-{match_id}"))
    .execute(pool)
    .await
    .expect("observation");

    sqlx::query(
        "INSERT INTO identity.source_entity_ref
         (id, source_id, entity_kind, source_entity_id, entity_id, method)
         VALUES ($1,$2,'match',$3,$4,'fixture_seed')",
    )
    .bind(Uuid::now_v7())
    .bind(source_id)
    .bind(&natural_key)
    .bind(match_id)
    .execute(pool)
    .await
    .expect("ref");
}

#[tokio::test]
async fn market_samples_cover_dc_dnb_and_alias() {
    let pool = test_pool().await;
    let (match_id, _source_id) = seed_min_match(&pool).await;
    sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,1,1)")
        .bind(match_id)
        .execute(&pool)
        .await
        .expect("eredmény");
    seed_market_odds(&pool, match_id, "2026-11-14T10:00:00Z").await;

    let from = NaiveDate::from_ymd_opt(2026, 11, 14).unwrap();
    let dc = analytics::observation_market_samples(&pool, from, from, "dc")
        .await
        .unwrap();
    assert_eq!(dc.len(), 1, "egy meccs, egy pillanat");
    // 1x → home_draw, 12 → home_away, 2x → draw_away.
    assert!((dc[0].odds_a - 1.32).abs() < 1e-9, "1x = home_draw");
    assert!((dc[0].odds_b - 1.30).abs() < 1e-9, "12 = home_away");
    assert!(
        (dc[0].odds_c.expect("harmadik szorzó") - 1.35).abs() < 1e-9,
        "2x = draw_away"
    );

    let dnb = analytics::observation_market_samples(&pool, from, from, "dnb")
        .await
        .unwrap();
    assert_eq!(dnb.len(), 1);
    assert!((dnb[0].odds_a - 1.55).abs() < 1e-9);
    assert!((dnb[0].odds_b - 2.60).abs() < 1e-9);
    assert!(dnb[0].odds_c.is_none(), "a dnb-nek nincs harmadik szorzója");

    // Nincs ár a clean sheetre és az odd_evenre ebben a payloadban.
    for market in ["home_clean_sheet", "away_clean_sheet", "odd_even"] {
        assert!(
            analytics::observation_market_samples(&pool, from, from, market)
                .await
                .unwrap()
                .is_empty(),
            "{market}: nincs ár, üres lista"
        );
    }
}

/// 2026-12-23: a piaci minta a legkésőbbi olyan megfigyelést veszi, amelyik
/// TARTALMAZZA a kért piacot. Egy későbbi, csak 1x2-t tartalmazó megfigyelés
/// nem takarhatja el a korábbi dnb árat.
#[tokio::test]
async fn later_observation_without_the_market_does_not_hide_an_earlier_price() {
    let pool = test_pool().await;
    let (match_id, _source_id) = seed_min_match(&pool).await;
    sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,1,1)")
        .bind(match_id)
        .execute(&pool)
        .await
        .expect("eredmény");

    let source_id: Uuid = sqlx::query_scalar(
        "INSERT INTO ops.source (id, code, display_name) VALUES ($1,'research','Research')
         ON CONFLICT (code) DO UPDATE SET display_name=EXCLUDED.display_name RETURNING id",
    )
    .bind(Uuid::now_v7())
    .fetch_one(&pool)
    .await
    .expect("source");
    let artifact_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO raw.artifact
         (id, content_sha256, compression, byte_size, storage_key, media_type)
         VALUES ($1,$2,'none',0,$3,'application/json')",
    )
    .bind(artifact_id)
    .bind(format!("sha-{artifact_id}"))
    .bind(format!("key-{artifact_id}"))
    .execute(&pool)
    .await
    .expect("artifact");
    let capture_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO raw.capture
         (id, source_id, artifact_id, endpoint_key, request_url, requested_at,
          received_at, http_status, adapter_version, parser_version, request_key)
         VALUES ($1,$2,$3,'day','https://example.test/day',now(),now(),200,'t','p',$4)",
    )
    .bind(capture_id)
    .bind(source_id)
    .bind(artifact_id)
    .bind(format!("req-{capture_id}"))
    .execute(&pool)
    .await
    .expect("capture");

    let key = format!("fm:multi-{match_id}");
    sqlx::query(
        "INSERT INTO identity.source_entity_ref
         (id, source_id, entity_kind, source_entity_id, entity_id, method)
         VALUES ($1,$2,'match',$3,$4,'fixture_seed')",
    )
    .bind(Uuid::now_v7())
    .bind(source_id)
    .bind(&key)
    .bind(match_id)
    .execute(&pool)
    .await
    .expect("ref");

    let earlier = serde_json::json!({
        "quotes": [
            {"market":"dnb","outcome":"home","line":0,"price":1.55,"bookmaker":"Tippmix","phase":"opening"},
            {"market":"dnb","outcome":"away","line":0,"price":2.60,"bookmaker":"Tippmix","phase":"opening"},
        ],
        "market_count": 1,
    });
    let later = serde_json::json!({
        "quotes": [
            {"market":"1x2","outcome":"home","line":0,"price":2.00,"bookmaker":"Research","phase":"opening"},
            {"market":"1x2","outcome":"draw","line":0,"price":3.40,"bookmaker":"Research","phase":"opening"},
            {"market":"1x2","outcome":"away","line":0,"price":3.80,"bookmaker":"Research","phase":"opening"},
        ],
        "market_count": 1,
    });
    for (observed_at, payload, tag) in [
        ("2026-11-14T08:00:00Z", earlier, "earlier"),
        ("2026-11-14T10:00:00Z", later, "later"),
    ] {
        sqlx::query(
            "INSERT INTO stage.observation
             (id, source_id, capture_id, entity_kind, aspect, natural_key,
              source_record_key, observed_at, normalized_payload,
              schema_version, quality_flags, content_hash)
             VALUES ($1,$2,$3,'match','match_odds',$4,$5,$6,$7,'1.0','{}',$8)",
        )
        .bind(Uuid::now_v7())
        .bind(source_id)
        .bind(capture_id)
        .bind(format!("{key}-{tag}"))
        .bind(&key)
        .bind(
            chrono::DateTime::parse_from_rfc3339(observed_at)
                .expect("observed_at")
                .with_timezone(&chrono::Utc),
        )
        .bind(&payload)
        .bind(format!("hash-{tag}-{match_id}"))
        .execute(&pool)
        .await
        .expect("observation");
    }

    let from = NaiveDate::from_ymd_opt(2026, 11, 14).unwrap();
    let dnb = analytics::observation_market_samples(&pool, from, from, "dnb")
        .await
        .unwrap();
    assert_eq!(dnb.len(), 1, "a dnb ára a korábbi megfigyelésből jön");
    assert!((dnb[0].odds_a - 1.55).abs() < 1e-9);
    assert!((dnb[0].odds_b - 2.60).abs() < 1e-9);
    let one = analytics::observation_market_samples(&pool, from, from, "1x2")
        .await
        .unwrap();
    assert_eq!(one.len(), 1, "az 1x2 ára a későbbi megfigyelésből jön");
    assert!((one[0].odds_a - 2.00).abs() < 1e-9);
}

/// A minta egyetlen `as_of`-pillanatból jön: két futás sorai nem keverednek.
#[tokio::test]
async fn prediction_samples_do_not_mix_as_of() {
    let pool = test_pool().await;
    let (match_id, _source_id) = seed_min_match(&pool).await;
    sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,1,1)")
        .bind(match_id)
        .execute(&pool)
        .await
        .expect("eredmény");

    // 1x2: a home/draw a 09:00-s futásból, az away a 10:00-sból. A teljesebb
    // (két kimenetelt adó) pillanatot kell venni, nem a legfrissebb egy sort.
    let rows: [(&str, &str, &str); 5] = [
        ("1x2", "home", "2026-11-14T09:00:00Z"),
        ("1x2", "draw", "2026-11-14T09:00:00Z"),
        ("1x2", "away", "2026-11-14T10:00:00Z"),
        ("btts", "yes", "2026-11-14T11:00:00Z"),
        ("btts", "no", "2026-11-14T11:00:00Z"),
    ];
    for (market, outcome, as_of) in rows {
        sqlx::query(
            "INSERT INTO analytics.prediction
             (id, match_id, model_version, market, outcome, line, probability,
              fair_odds, edge, quality, inputs_hash, as_of)
             VALUES ($1,$2,'measure-asof',$3,$4,0,0.5,2.0,0,'ok','h',$5)",
        )
        .bind(uuid::Uuid::now_v7())
        .bind(match_id)
        .bind(market)
        .bind(outcome)
        .bind(
            chrono::DateTime::parse_from_rfc3339(as_of)
                .expect("as_of")
                .with_timezone(&chrono::Utc),
        )
        .execute(&pool)
        .await
        .expect("predikció");
    }

    let markets: [&str; 2] = ["1x2", "btts"];
    let from = NaiveDate::from_ymd_opt(2026, 11, 14).unwrap();
    let rows = analytics::prediction_market_samples(&pool, "measure-asof", from, from, &markets)
        .await
        .unwrap();

    let mut outcomes: Vec<(String, String)> = rows
        .into_iter()
        .map(|row| (row.market, row.outcome))
        .collect();
    outcomes.sort();
    assert_eq!(
        outcomes,
        vec![
            ("1x2".to_owned(), "draw".to_owned()),
            ("1x2".to_owned(), "home".to_owned()),
            ("btts".to_owned(), "no".to_owned()),
            ("btts".to_owned(), "yes".to_owned()),
        ],
        "a 10:00-s away sor nem keveredhet a 09:00-s pillanatba"
    );
}

#[tokio::test]
async fn measurement_upsert_is_idempotent_and_keeps_provenance() {
    let pool = test_pool().await;
    let first = analytics::upsert_measurement(&pool, &measurement("hash-1"))
        .await
        .unwrap();
    let mut updated = measurement("hash-2");
    updated.brier = 0.18;
    let second = analytics::upsert_measurement(&pool, &updated)
        .await
        .unwrap();
    assert_eq!(
        first, second,
        "ugyanaz a (verzió, ablak, piac) egy sor marad"
    );

    let rows = analytics::list_measurements(&pool, 10).await.unwrap();
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0].inputs_hash, "hash-2");
    assert!((rows[0].brier - 0.18).abs() < 1e-9);
    assert_eq!(rows[0].sample_size, 10);
}
