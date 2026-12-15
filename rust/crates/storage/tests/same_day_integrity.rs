//! S274: az integrity a foldolt/prefix csapatnév-eltérést és a verseny-független
//! azonos-nap-egyezést is látja — az automatikus merge nélkül.
//!
//! A teszt a `integrity::report` végrehajtása során hívja a detektort
//! (`same_day_pair_groups`), a `same_pair_same_day_groups` mutatón keresztül
//! látszik, hogy a rekordok jelen vannak; a `has_hard_failures` miatt ez
//! review-jelzés, nem FAIL.
//!
//! A mai 4 BL-eset (Barcelona–Man City, Napoli–Club Brugge, Viking–Feyenoord,
//! Bayern–Slavia Praha/Prague) mintája két külön verseny-entitás alatt, a
//! 4. eset fordított városnevevel („Slavia Praha” vs „Slavia Prague”).

use chrono::{TimeZone, Utc};
use football_storage::repositories::dedupe::PairConfidence;
use football_storage::repositories::integrity::report as integrity_report;
use football_storage::test_support::test_pool;
use sqlx::PgPool;
use uuid::Uuid;

async fn seed_team(pool: &PgPool, name: &str) -> Uuid {
    // Az ország kódja egyedi: a teszt-DB több folyamat is használhatja, és a
    // test_pool TRUNCATE-tal kezeli; a unique country_code-t kell kerülni.
    let country = Uuid::now_v7();
    let code = format!(
        "T{}",
        Uuid::new_v4().simple().to_string()[..4].to_uppercase()
    );
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,$2,$3)")
        .bind(country)
        .bind(&code)
        .bind("Testland")
        .execute(pool)
        .await
        .unwrap();
    let entity = Uuid::now_v7();
    sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'team',$2)")
        .bind(entity)
        .bind(name)
        .execute(pool)
        .await
        .unwrap();
    let id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.team
           (id, entity_id, country_id, name, gender, age_group, branch)
         VALUES ($1,$2,$3,$4,'male','senior','senior')",
    )
    .bind(id)
    .bind(entity)
    .bind(country)
    .bind(name)
    .execute(pool)
    .await
    .unwrap();
    id
}

async fn seed_competition(pool: &PgPool, name: &str, priority: i32) -> Uuid {
    let country = Uuid::now_v7();
    let code = format!(
        "C{}",
        Uuid::new_v4().simple().to_string()[..6].to_uppercase()
    );
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,$2,$3)")
        .bind(country)
        .bind(&code)
        .bind("Testcomp")
        .execute(pool)
        .await
        .unwrap();
    let entity = Uuid::now_v7();
    sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition',$2)")
        .bind(entity)
        .bind(name)
        .execute(pool)
        .await
        .unwrap();
    let id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.competition (id, entity_id, country_id, name, tier, priority)
         VALUES ($1,$2,$3,$4,1,$5)",
    )
    .bind(id)
    .bind(entity)
    .bind(country)
    .bind(name)
    .bind(priority)
    .execute(pool)
    .await
    .unwrap();
    id
}

async fn seed_match(
    pool: &PgPool,
    comp: Uuid,
    season: Uuid,
    home: Uuid,
    away: Uuid,
    kickoff: chrono::DateTime<Utc>,
) -> Uuid {
    let id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
           (id, competition_id, season_id, home_team_id, away_team_id, kickoff_at,
            competition_timezone, status, kickoff_precision)
         VALUES ($1,$2,$3,$4,$5,$6,'Europe/Budapest','scheduled','exact')",
    )
    .bind(id)
    .bind(comp)
    .bind(season)
    .bind(home)
    .bind(away)
    .bind(kickoff)
    .execute(pool)
    .await
    .unwrap();
    id
}

async fn season_for(pool: &PgPool, comp: Uuid) -> Uuid {
    let id = Uuid::now_v7();
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'2026/27')")
        .bind(id)
        .bind(comp)
        .execute(pool)
        .await
        .unwrap();
    id
}

#[tokio::test]
async fn integrity_sees_prefix_and_flipped_city_name_duplicates_without_merge() {
    let pool = test_pool().await;
    let cl = seed_competition(&pool, "Champions League", 5).await;
    let uefa = seed_competition(&pool, "UEFA Champions League", 30).await;
    let season = season_for(&pool, cl).await;
    let season_uefa = season_for(&pool, uefa).await;

    let day = Utc.with_ymd_and_hms(2026, 12, 8, 19, 0, 0).unwrap();

    // 1. Prefix-variáns: „Feyenoord” vs „Feyenoord Rotterdam” (Strong).
    let viking_a = seed_team(&pool, "Viking").await;
    let fey_a = seed_team(&pool, "Feyenoord").await;
    let fey_b = seed_team(&pool, "Feyenoord Rotterdam").await;
    let a = seed_match(&pool, cl, season, viking_a, fey_a, day).await;
    let b = seed_match(&pool, uefa, season_uefa, viking_a, fey_b, day).await;
    assert_ne!(a, b);

    // 2. Fordított városnév: „Slavia Praha” vs „Slavia Prague” (Weak).
    let bayern = seed_team(&pool, "Bayern Munich").await;
    let praha = seed_team(&pool, "Slavia Praha").await;
    let prague = seed_team(&pool, "Slavia Prague").await;
    let c = seed_match(
        &pool,
        cl,
        season,
        bayern,
        praha,
        day + chrono::Duration::hours(1),
    )
    .await;
    let d = seed_match(
        &pool,
        uefa,
        season,
        bayern,
        prague,
        day + chrono::Duration::hours(1),
    )
    .await;
    assert_ne!(c, d);

    let report = integrity_report(&pool, Some(day.date_naive()), Some(day.date_naive()))
        .await
        .unwrap();

    // 3. A detektor mindkét párat látja, verseny-entitástól függetlenül.
    let groups = football_storage::repositories::dedupe::same_day_pair_groups(
        &pool,
        day.date_naive(),
        day.date_naive(),
    )
    .await
    .unwrap();

    let bayern_pair = groups
        .iter()
        .find(|g| {
            g.matches.iter().any(|m| m.home_name == "Bayern Munich")
                && g.matches.iter().any(|m| m.away_name.contains("Slavia"))
        })
        .expect("a Bayern–Slavia pár látszik a detektornál");
    assert_eq!(
        bayern_pair.confidence,
        PairConfidence::Weak,
        "a fordított városnév gyenge jelzés, nem merge"
    );

    let fey_pair = groups
        .iter()
        .find(|g| {
            g.matches
                .iter()
                .any(|m| m.home_name == "Viking" && m.away_name == "Feyenoord")
        })
        .expect("a Viking–Feyenoord pár látszik a detektornál");
    assert_eq!(fey_pair.confidence, PairConfidence::Strong);

    // 4. Az integritás a napos mutatón keresztül is érzékeli a párokat, de
    //    ez review-jelzés, nem kemény hiba (merge nélkül).
    assert_eq!(
        report.same_pair_same_day_groups, 2,
        "a korai 18/8-es detektor 2 csoportot lát (Feyenoord-prefíz + Slavia/further)"
    );
}

#[tokio::test]
async fn integrity_does_not_merge_across_days_or_contexts() {
    let pool = test_pool().await;
    let cl = seed_competition(&pool, "Champions League", 5).await;
    let season = season_for(&pool, cl).await;

    let (a_day, b_day) = (
        Utc.with_ymd_and_hms(2026, 12, 8, 19, 0, 0).unwrap(),
        Utc.with_ymd_and_hms(2026, 12, 9, 19, 0, 0).unwrap(),
    );
    let home = seed_team(&pool, "Viking").await;
    let away = seed_team(&pool, "Feyenoord").await;
    let away_u21 = seed_team(&pool, "Feyenoord U21").await;
    seed_match(&pool, cl, season, home, away, a_day).await;
    seed_match(&pool, cl, season, home, away, b_day).await;
    seed_match(&pool, cl, season, home, away_u21, a_day).await;

    let groups = football_storage::repositories::dedupe::same_day_pair_groups(
        &pool,
        Utc.with_ymd_and_hms(2026, 12, 8, 0, 0, 0)
            .unwrap()
            .date_naive(),
        Utc.with_ymd_and_hms(2026, 12, 9, 0, 0, 0)
            .unwrap()
            .date_naive(),
    )
    .await
    .unwrap();

    assert_eq!(
        groups.len(),
        0,
        "más napok és a U21 nem a same-day jelöltek közé tartoznak"
    );
}
