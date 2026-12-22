//! S2b-1 Task 4 — a fail-closed linker integrációs tesztjei.
//!
//! Mind a 6 feloldási út + garanciák: egzakt ref (manual_review mapping,
//! superseded kizárás), crosswalk strong/medium → Exact / weak → nem Exact,
//! reviewed alias kontextus-szűrővel, egzakt név egyértelmű vs. többértelmű,
//! fuzzy soha nem Exact + kontextus-szűrő + küszöb, NotFound queue + pending
//! dedup, DB-hiba fail-closed. A magyar nyelvű szövegeket visszaolvassuk.

use football_domain::identity::{IdentityContext, Resolution, ResolveMethod};
use football_identity::{IdentityError, ResolveOptions, resolve, resolve_with_options};
use football_storage::repositories::identity as repo;
use football_storage::test_support::test_pool;
use serde_json::json;
use sqlx::PgPool;
use uuid::Uuid;

// ---------------------------------------------------------------------------
// Seed segédek (az identity_repos.rs mintáján)
// ---------------------------------------------------------------------------

async fn seed_source(pool: &PgPool, code: &str) -> Uuid {
    let id = Uuid::now_v7();
    sqlx::query("INSERT INTO ops.source (id, code, display_name) VALUES ($1,$2,'Demó')")
        .bind(id)
        .bind(code)
        .execute(pool)
        .await
        .unwrap();
    id
}

async fn seed_country(pool: &PgPool, code: &str, name: &str) -> Uuid {
    let id = Uuid::now_v7();
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,$2,$3)")
        .bind(id)
        .bind(code)
        .bind(name)
        .execute(pool)
        .await
        .unwrap();
    id
}

async fn seed_team(
    pool: &PgPool,
    name: &str,
    country_id: Option<Uuid>,
    gender: &str,
    age_group: &str,
    branch: &str,
) -> Uuid {
    let entity_id = Uuid::now_v7();
    sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'team',$2)")
        .bind(entity_id)
        .bind(name)
        .execute(pool)
        .await
        .unwrap();
    sqlx::query(
        "INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch)
         VALUES ($1,$2,$3,$4,$5,$6,$7)",
    )
    .bind(Uuid::now_v7())
    .bind(entity_id)
    .bind(country_id)
    .bind(name)
    .bind(gender)
    .bind(age_group)
    .bind(branch)
    .execute(pool)
    .await
    .unwrap();
    entity_id
}

#[allow(clippy::too_many_arguments)]
async fn seed_ref(
    pool: &PgPool,
    source_id: Uuid,
    source_entity_id: &str,
    entity_id: Uuid,
    method: &str,
    status: &str,
) {
    sqlx::query(
        "INSERT INTO identity.source_entity_ref
         (id, source_id, entity_kind, source_entity_id, entity_id, method, status)
         VALUES ($1,$2,'team',$3,$4,$5,$6)",
    )
    .bind(Uuid::now_v7())
    .bind(source_id)
    .bind(source_entity_id)
    .bind(entity_id)
    .bind(method)
    .bind(status)
    .execute(pool)
    .await
    .unwrap();
}

#[allow(clippy::too_many_arguments)]
async fn seed_alias(
    pool: &PgPool,
    entity_id: Uuid,
    alias: &str,
    lang: &str,
    country_code: Option<&str>,
    status: &str,
) {
    sqlx::query(
        "INSERT INTO identity.alias
         (id, entity_id, alias, lang, country_code, status, method)
         VALUES ($1,$2,$3,$4,$5,$6,'fixture_seed')",
    )
    .bind(Uuid::now_v7())
    .bind(entity_id)
    .bind(alias)
    .bind(lang)
    .bind(country_code)
    .bind(status)
    .execute(pool)
    .await
    .unwrap();
}

async fn seed_crosswalk(
    pool: &PgPool,
    left_source: &str,
    left_external_id: &str,
    right_source: &str,
    right_external_id: &str,
    rung: &str,
) {
    sqlx::query(
        "INSERT INTO identity.crosswalk
         (id, left_source, left_external_id, right_source, right_external_id,
          rung, method, status, evidence)
         VALUES ($1,$2,$3,$4,$5,$6,'import','active','teszt')",
    )
    .bind(Uuid::now_v7())
    .bind(left_source)
    .bind(left_external_id)
    .bind(right_source)
    .bind(right_external_id)
    .bind(rung)
    .execute(pool)
    .await
    .unwrap();
}

fn ctx_hu() -> IdentityContext {
    IdentityContext {
        country_code: Some("HU".into()),
        ..Default::default()
    }
}

fn ctx_en() -> IdentityContext {
    IdentityContext {
        country_code: Some("EN".into()),
        ..Default::default()
    }
}

async fn queue_count(pool: &PgPool) -> i64 {
    sqlx::query_scalar("SELECT count(*) FROM identity.review_queue")
        .fetch_one(pool)
        .await
        .unwrap()
}

// ---------------------------------------------------------------------------
// 1. út: egzakt külső ID
// ---------------------------------------------------------------------------

#[tokio::test]
async fn exact_external_id_resolves() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let entity_id = seed_team(&pool, "Demó FC", None, "male", "senior", "senior").await;
    seed_ref(
        &pool,
        source_id,
        "ext-1",
        entity_id,
        "fixture_seed",
        "active",
    )
    .await;

    // A ref a névtől függetlenül felold (a proposed_name szándékosan eltér).
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "ext-1",
        "Eltérő Név",
        &ctx_hu(),
    )
    .await
    .unwrap();
    match res {
        Resolution::Exact {
            entity_id: e,
            method,
        } => {
            assert_eq!(e, entity_id);
            assert_eq!(method, ResolveMethod::ExactExternalId);
        }
        other => panic!("Exact(ExactExternalId) helyett: {other:?}"),
    }

    // manual_review ref → ManualReview módszer.
    seed_ref(
        &pool,
        source_id,
        "ext-2",
        entity_id,
        "manual_review",
        "active",
    )
    .await;
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "ext-2",
        "Demó FC",
        &ctx_hu(),
    )
    .await
    .unwrap();
    match res {
        Resolution::Exact {
            entity_id: e,
            method,
        } => {
            assert_eq!(e, entity_id);
            assert_eq!(method, ResolveMethod::ManualReview);
        }
        other => panic!("Exact(ManualReview) helyett: {other:?}"),
    }

    // Egzakt feloldás nem nyit review-sort.
    assert_eq!(queue_count(&pool).await, 0);

    // Superseded ref nem old fel: ismeretlen névvel NotFound + queue.
    seed_ref(
        &pool,
        source_id,
        "ext-sup",
        entity_id,
        "fixture_seed",
        "superseded",
    )
    .await;
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "ext-sup",
        "Ismeretlen Név",
        &ctx_hu(),
    )
    .await
    .unwrap();
    assert!(matches!(res, Resolution::NotFound { .. }));
    assert_eq!(queue_count(&pool).await, 1);
}

// ---------------------------------------------------------------------------
// 2. út: crosswalk-lánc (strong/medium → Exact; weak → nem Exact)
// ---------------------------------------------------------------------------

#[tokio::test]
async fn crosswalk_strong_chain_resolves_weak_only_candidates() {
    let pool = test_pool().await;
    let demo_id = seed_source(&pool, "demo-synthetic").await;
    let other_id = seed_source(&pool, "other-synthetic").await;
    let entity_id = seed_team(&pool, "Demó FC", None, "male", "senior", "senior").await;

    // strong: demo cw-strong ↔ other o-1, other-ref aktív → Exact(CrosswalkChain).
    seed_crosswalk(
        &pool,
        "demo-synthetic",
        "cw-strong",
        "other-synthetic",
        "o-1",
        "strong",
    )
    .await;
    seed_ref(&pool, other_id, "o-1", entity_id, "fixture_seed", "active").await;
    let res = resolve(
        &pool,
        demo_id,
        "demo-synthetic",
        "team",
        "cw-strong",
        "Ismeretlen Név",
        &ctx_hu(),
    )
    .await
    .unwrap();
    match res {
        Resolution::Exact {
            entity_id: e,
            method,
        } => {
            assert_eq!(e, entity_id);
            assert_eq!(method, ResolveMethod::CrosswalkChain);
        }
        other => panic!("Exact(CrosswalkChain) helyett: {other:?}"),
    }

    // medium: szintén Exact(CrosswalkChain).
    seed_crosswalk(
        &pool,
        "demo-synthetic",
        "cw-medium",
        "other-synthetic",
        "o-2",
        "medium",
    )
    .await;
    seed_ref(&pool, other_id, "o-2", entity_id, "fixture_seed", "active").await;
    let res = resolve(
        &pool,
        demo_id,
        "demo-synthetic",
        "team",
        "cw-medium",
        "Ismeretlen Név",
        &ctx_hu(),
    )
    .await
    .unwrap();
    match res {
        Resolution::Exact {
            entity_id: e,
            method,
        } => {
            assert_eq!(e, entity_id);
            assert_eq!(method, ResolveMethod::CrosswalkChain);
        }
        other => panic!("Exact(CrosswalkChain) medium helyett: {other:?}"),
    }

    // weak: a lánc nem ad Exact-et, a jelölt-listába sem kerül → NotFound,
    // a queue reason no_exact_match.
    seed_crosswalk(
        &pool,
        "demo-synthetic",
        "cw-weak",
        "other-synthetic",
        "o-3",
        "weak",
    )
    .await;
    seed_ref(&pool, other_id, "o-3", entity_id, "fixture_seed", "active").await;
    let res = resolve(
        &pool,
        demo_id,
        "demo-synthetic",
        "team",
        "cw-weak",
        "Ismeretlen Név",
        &ctx_hu(),
    )
    .await
    .unwrap();
    match res {
        Resolution::NotFound { queue_id } => {
            let row = repo::get_review(&pool, queue_id).await.unwrap().unwrap();
            assert_eq!(row.reason, "no_exact_match");
            assert_eq!(row.status, "pending");
            assert_eq!(row.candidate_entity_ids, json!([]));
        }
        other => panic!("weak crosswalk nem lehet Exact/jelölt: {other:?}"),
    }
}

// ---------------------------------------------------------------------------
// 3. út: reviewed alias + kontextus
// ---------------------------------------------------------------------------

#[tokio::test]
async fn reviewed_alias_with_context_resolves() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let hu_id = seed_country(&pool, "HU", "Magyarország").await;
    // A kanonikus név szándékosan más: csak az alias oldhat fel.
    let entity_id = seed_team(
        &pool,
        "Demó Sportklub",
        Some(hu_id),
        "male",
        "senior",
        "senior",
    )
    .await;
    seed_alias(&pool, entity_id, "Demó FC", "hu", Some("HU"), "reviewed").await;

    // HU kontextus → Exact(ReviewedAlias).
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "alias-1",
        "Demó FC",
        &ctx_hu(),
    )
    .await
    .unwrap();
    match res {
        Resolution::Exact {
            entity_id: e,
            method,
        } => {
            assert_eq!(e, entity_id);
            assert_eq!(method, ResolveMethod::ReviewedAlias);
        }
        other => panic!("Exact(ReviewedAlias) helyett: {other:?}"),
    }

    // EN kontextus: a HU alias kiszűrődik → nem Exact.
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "alias-2",
        "Demó FC",
        &ctx_en(),
    )
    .await
    .unwrap();
    assert!(
        matches!(res, Resolution::NotFound { .. }),
        "EN kontextusban nem lehet Exact: {res:?}"
    );

    // Pending alias EN kontextussal sem old fel (csak reviewed számít).
    let other_entity = seed_team(&pool, "Második FC", None, "male", "senior", "senior").await;
    seed_alias(&pool, other_entity, "Demó FC", "en", Some("EN"), "pending").await;
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "alias-3",
        "Demó FC",
        &ctx_en(),
    )
    .await
    .unwrap();
    assert!(
        matches!(res, Resolution::NotFound { .. }),
        "pending alias nem oldhat fel: {res:?}"
    );
}

// ---------------------------------------------------------------------------
// 4. út: egzakt normalizált név (egyértelmű vs. többértelmű)
// ---------------------------------------------------------------------------

#[tokio::test]
async fn exact_name_unique_vs_ambiguous() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let hu_id = seed_country(&pool, "HU", "Magyarország").await;
    let en_id = seed_country(&pool, "EN", "Anglia").await;
    let a = seed_team(&pool, "Demó FC", Some(hu_id), "male", "senior", "senior").await;

    // Egyetlen egyező entitás → Exact(ExactName); a normalizálás a dupla
    // szóközt is kezeli.
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "name-1",
        "Demó  FC",
        &ctx_hu(),
    )
    .await
    .unwrap();
    match res {
        Resolution::Exact {
            entity_id: e,
            method,
        } => {
            assert_eq!(e, a);
            assert_eq!(method, ResolveMethod::ExactName);
        }
        other => panic!("Exact(ExactName) helyett: {other:?}"),
    }
    assert_eq!(queue_count(&pool).await, 0);

    // Második azonos normalizált nevű HU entitás → Candidates + queue.
    let b = seed_team(&pool, "Demó FC", Some(hu_id), "male", "senior", "senior").await;
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "name-2",
        "Demó FC",
        &ctx_hu(),
    )
    .await
    .unwrap();
    match res {
        Resolution::Candidates {
            candidates,
            queue_id,
        } => {
            assert_eq!(candidates.len(), 2);
            let ids: Vec<Uuid> = candidates.iter().map(|c| c.entity_id).collect();
            assert!(ids.contains(&a) && ids.contains(&b));
            assert!(candidates.iter().all(|c| c.reason == "multiple_candidates"));
            assert!(candidates.iter().all(|c| c.score == 1.0));
            let row = repo::get_review(&pool, queue_id).await.unwrap().unwrap();
            assert_eq!(row.reason, "multiple_candidates");
            assert_eq!(row.status, "pending");
            assert_eq!(row.proposed_name, "Demó FC"); // magyar szöveg visszaolvasva
            let stored: Vec<Uuid> = serde_json::from_value(row.candidate_entity_ids).unwrap();
            assert_eq!(stored.len(), 2);
            assert!(stored.contains(&a) && stored.contains(&b));
        }
        other => panic!("Candidates(multiple_candidates) helyett: {other:?}"),
    }

    // A kontextus-szűrő egyértelműsít: EN kontextusban csak az EN entitás marad.
    let c = seed_team(&pool, "Demó FC", Some(en_id), "male", "senior", "senior").await;
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "name-3",
        "Demó FC",
        &ctx_en(),
    )
    .await
    .unwrap();
    match res {
        Resolution::Exact {
            entity_id: e,
            method,
        } => {
            assert_eq!(e, c);
            assert_eq!(method, ResolveMethod::ExactName);
        }
        other => panic!("kontextus-szűrt Exact(ExactName) helyett: {other:?}"),
    }
}

// ---------------------------------------------------------------------------
// 5. út: fuzzy jelöltek (soha Exact) + kontextus-szűrő + küszöb
// ---------------------------------------------------------------------------

#[tokio::test]
async fn fuzzy_never_exact_and_queues() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let hu_id = seed_country(&pool, "HU", "Magyarország").await;
    let en_id = seed_country(&pool, "EN", "Anglia").await;
    let hu_team = seed_team(&pool, "Demó FC", Some(hu_id), "male", "senior", "senior").await;
    // Azonos nevű EN entitás: a kontextus-szűrőnek ki kell zárnia.
    let _en_team = seed_team(&pool, "Demó FC", Some(en_id), "male", "senior", "senior").await;

    // 'Demó FC II' vs 'Demó FC': token-átfedés 2/3 ≥ 0.6 → Candidates,
    // soha nem Exact. (S266: U-korosztály-jelölővel a név ifjúsági kontextust
    // kap, ezért a senior entitás már nem jelölt — ezt külön teszt fedi.)
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "fuzzy-1",
        "Demó FC II",
        &ctx_hu(),
    )
    .await
    .unwrap();
    match res {
        Resolution::Candidates {
            candidates,
            queue_id,
        } => {
            assert_eq!(candidates.len(), 1, "EN jelölt nem kerülhet a listába");
            assert_eq!(candidates[0].entity_id, hu_team);
            assert_eq!(candidates[0].reason, "fuzzy_candidate");
            assert!((candidates[0].score - 2.0 / 3.0).abs() < 1e-9);
            let row = repo::get_review(&pool, queue_id).await.unwrap().unwrap();
            assert_eq!(row.reason, "fuzzy_candidate");
            assert_eq!(row.status, "pending");
            assert_eq!(row.proposed_name, "Demó FC II");
            assert_eq!(row.candidate_entity_ids, json!([hu_team]));
        }
        other => panic!("fuzzy soha nem lehet Exact: {other:?}"),
    }

    // Küszöb alatt (2/4 = 0.5 < 0.6) nincs jelölt → NotFound.
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "fuzzy-2",
        "Demó FC II III",
        &ctx_hu(),
    )
    .await
    .unwrap();
    assert!(
        matches!(res, Resolution::NotFound { .. }),
        "küszöb alatt nem lehet jelölt: {res:?}"
    );
}

#[tokio::test]
async fn youth_name_does_not_offer_a_senior_team() {
    // S266: az U19-es név ifjúsági kontextust kap, ezért a senior 'Demó FC'
    // nem lehet jelölt, és a sor kontextusa sem marad senior.
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let hu_id = seed_country(&pool, "HU", "Magyarország").await;
    let senior = seed_team(&pool, "Demó FC", Some(hu_id), "male", "senior", "senior").await;

    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "youth-1",
        "Demó FC U19",
        &ctx_hu(),
    )
    .await
    .unwrap();
    let queue_id = match res {
        Resolution::NotFound { queue_id } => queue_id,
        other => panic!("NotFound helyett: {other:?} (senior jelölt nem jöhet: {senior})"),
    };
    let row = repo::get_review(&pool, queue_id).await.unwrap().unwrap();
    assert_eq!(row.candidate_entity_ids, json!([]));
    let ctx = row.context.as_object().expect("kontextus objektum");
    assert_eq!(ctx["age_group"], "youth");
    assert_eq!(ctx["branch"], "youth");
}

// ---------------------------------------------------------------------------
// 6. út: NotFound → queue + pending dedup
// ---------------------------------------------------------------------------

#[tokio::test]
async fn not_found_queues_and_pending_dedup() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    // Nem egyező nevű entitás: a fuzzy átfedés 0.
    let _other = seed_team(&pool, "Távoli FC", None, "male", "senior", "senior").await;

    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "nf-1",
        "Ismeretlen Klub",
        &ctx_hu(),
    )
    .await
    .unwrap();
    let queue_id = match res {
        Resolution::NotFound { queue_id } => queue_id,
        other => panic!("NotFound helyett: {other:?}"),
    };
    let row = repo::get_review(&pool, queue_id).await.unwrap().unwrap();
    assert_eq!(row.status, "pending");
    assert_eq!(row.reason, "no_exact_match");
    assert_eq!(row.proposed_name, "Ismeretlen Klub"); // magyar szöveg visszaolvasva
    assert_eq!(row.candidate_entity_ids, json!([]));
    assert_eq!(
        row.context,
        json!({"country_code": "HU", "gender": null, "age_group": null, "branch": null})
    );
    assert_eq!(row.source_id, Some(source_id));

    // Második resolve ugyanarra a kulcsra: ugyanaz a pending queue_id.
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "nf-1",
        "Ismeretlen Klub",
        &ctx_hu(),
    )
    .await
    .unwrap();
    match res {
        Resolution::NotFound { queue_id: q2 } => assert_eq!(q2, queue_id),
        other => panic!("NotFound helyett: {other:?}"),
    }
    assert_eq!(queue_count(&pool).await, 1);
}

#[tokio::test]
async fn display_only_resolution_does_not_open_a_review_row() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "research").await;
    let _other = seed_team(&pool, "Távoli FC", None, "male", "senior", "senior").await;

    // Megjelenítés-only mód: nincs review-sor, a queue_id semleges.
    let res = resolve_with_options(
        &pool,
        source_id,
        "research",
        "referee",
        "jv-1",
        "Ismeretlen Bíró",
        &IdentityContext::default(),
        ResolveOptions { open_review: false },
    )
    .await
    .unwrap();
    match res {
        Resolution::NotFound { queue_id } => assert_eq!(queue_id, Uuid::nil()),
        other => panic!("NotFound helyett: {other:?}"),
    }
    assert_eq!(queue_count(&pool).await, 0);

    // Ugyanaz a forrás review-nyitó módban: létrejön a sor.
    let res = resolve_with_options(
        &pool,
        source_id,
        "research",
        "referee",
        "jv-1",
        "Ismeretlen Bíró",
        &IdentityContext::default(),
        ResolveOptions::default(),
    )
    .await
    .unwrap();
    match res {
        Resolution::NotFound { queue_id } => assert_ne!(queue_id, Uuid::nil()),
        other => panic!("NotFound helyett: {other:?}"),
    }
    assert_eq!(queue_count(&pool).await, 1);
}

// ---------------------------------------------------------------------------
// Garanciák: DB-hiba fail-closed + magyar hibaüzenetek
// ---------------------------------------------------------------------------

#[tokio::test]
async fn db_error_is_fail_closed() {
    let pool = test_pool().await;
    let source_id = Uuid::now_v7();
    pool.close().await;

    let err = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "x",
        "Demó FC",
        &ctx_hu(),
    )
    .await
    .expect_err("zárt pool esetén DB-hiba kell");
    match &err {
        IdentityError::Db(msg) => assert!(!msg.is_empty()),
        other => panic!("IdentityError::Db helyett: {other:?}"),
    }
    // A megjelenített hibaüzenet magyar nyelvű (visszaolvasva).
    assert!(
        err.to_string()
            .starts_with("Adatbázis-hiba az identitás-feloldás közben:"),
        "magyar üzenet: {err}"
    );
}

#[test]
fn hungarian_error_messages() {
    assert_eq!(
        IdentityError::Db("kapcsolat megszakadt".into()).to_string(),
        "Adatbázis-hiba az identitás-feloldás közben: kapcsolat megszakadt"
    );
    assert_eq!(
        IdentityError::NotFound.to_string(),
        "A kért review-sor nem található."
    );
    assert_eq!(
        IdentityError::AmbiguousDecision.to_string(),
        "Több lehetséges egyezés; kézi döntés szükséges."
    );
    assert_eq!(
        IdentityError::ContextConflict.to_string(),
        "A kontextus nem egyezik a jelölt entitás kontextusával."
    );
    assert_eq!(
        IdentityError::AlreadyDecided.to_string(),
        "A felülvizsgálati sor már el lett döntve."
    );
    assert_eq!(
        IdentityError::InvalidEntity.to_string(),
        "Érvénytelen entitásazonosító."
    );
}

// ---------------------------------------------------------------------------
// S1/S2: fold-alapú exact lookup, semleges ország, merged védelem
// ---------------------------------------------------------------------------

#[tokio::test]
async fn folded_exact_name_resolves_across_accent_and_neutral_country() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let fr_id = seed_country(&pool, "FR", "Franciaország").await;
    let entity_id = seed_team(&pool, "Épinal", Some(fr_id), "male", "senior", "senior").await;

    // „Epinal" (ékezet nélkül) + a research semleges ország-kódjai (INT/XX/
    // UNK/ZZ): a fold megtalálja az „Épinal" entitást, a semleges ország
    // wildcardként viselkedik → Exact(ExactName) ugyanarra az entitásra.
    for (ext, country) in [
        ("int-1", "INT"),
        ("xx-1", "XX"),
        ("unk-1", "UNK"),
        ("zz-1", "ZZ"),
        ("unknown-1", ""),
    ] {
        let ctx = IdentityContext {
            country_code: Some(country.into()),
            ..ctx_hu()
        };
        let res = resolve(
            &pool,
            source_id,
            "demo-synthetic",
            "team",
            ext,
            "Epinal",
            &ctx,
        )
        .await
        .unwrap();
        match res {
            Resolution::Exact {
                entity_id: e,
                method,
            } => {
                assert_eq!(e, entity_id, "semleges ország: {country:?}");
                assert_eq!(method, ResolveMethod::ExactName);
            }
            other => panic!("Exact(ExactName) helyett semleges országgal: {other:?}"),
        }
    }

    // Valódi ország-kontextussal is ugyanaz az entitás.
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "fr-1",
        "Epinal",
        &IdentityContext {
            country_code: Some("FR".into()),
            ..ctx_hu()
        },
    )
    .await
    .unwrap();
    assert!(matches!(
        res,
        Resolution::Exact {
            entity_id: e,
            method: ResolveMethod::ExactName
        } if e == entity_id
    ));

    // Az összevont entitás aliasa sem oldhat fel (S1.3 + S2.10).
    let survivor = seed_team(&pool, "Épinal FC", Some(fr_id), "male", "senior", "senior").await;
    let merged = seed_team(
        &pool,
        "Epinal Régi",
        Some(fr_id),
        "male",
        "senior",
        "senior",
    )
    .await;
    sqlx::query("UPDATE core.entity SET merged_into_id=$1 WHERE id=$2")
        .bind(survivor)
        .bind(merged)
        .execute(&pool)
        .await
        .unwrap();
    seed_alias(&pool, merged, "Epinal Régi", "hu", Some("FR"), "reviewed").await;
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "merged-1",
        "Epinal Régi",
        &ctx_hu(),
    )
    .await
    .unwrap();
    match res {
        Resolution::NotFound { queue_id } => {
            let row = repo::get_review(&pool, queue_id).await.unwrap().unwrap();
            assert_eq!(row.reason, "no_exact_match");
        }
        other => panic!("merged entitás nem oldható fel: {other:?}"),
    }
}

#[tokio::test]
async fn same_folded_name_in_two_real_countries_is_not_exact() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let fr_id = seed_country(&pool, "FR", "Franciaország").await;
    let pt_id = seed_country(&pool, "PT", "Portugália").await;
    let fr = seed_team(&pool, "Sporting", Some(fr_id), "male", "senior", "senior").await;
    let pt = seed_team(&pool, "Sporting", Some(pt_id), "male", "senior", "senior").await;

    // Semleges forrás-ország: mindkét valódi ország jelölt → nem Exact,
    // hanem Candidates + review (nem automatikus fuzzy merge).
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "two-country-1",
        "Sporting",
        &IdentityContext {
            country_code: Some("XX".into()),
            ..ctx_hu()
        },
    )
    .await
    .unwrap();
    match res {
        Resolution::Candidates {
            candidates,
            queue_id,
        } => {
            assert_eq!(candidates.len(), 2);
            let row = repo::get_review(&pool, queue_id).await.unwrap().unwrap();
            assert_eq!(row.reason, "multiple_candidates");
        }
        other => panic!("két valódi ország esetén Candidates kell: {other:?}"),
    }

    // Valódi ország-kontextus egyértelműsít.
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "two-country-2",
        "Sporting",
        &IdentityContext {
            country_code: Some("PT".into()),
            ..ctx_hu()
        },
    )
    .await
    .unwrap();
    assert!(matches!(
        res,
        Resolution::Exact {
            entity_id: e,
            method: ResolveMethod::ExactName
        } if e == pt
    ));
    assert_ne!(fr, pt);
}

#[tokio::test]
async fn merged_entity_is_never_resolved() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let other_source = seed_source(&pool, "demo-other").await;
    let fr = seed_country(&pool, "FR", "Franciaország").await;

    // Az összevont entitás lenyomat: core.team sora és reviewed aliasa is
    // megmaradt, de a canonical survivor már más entitás.
    let survivor = seed_team(
        &pool,
        "Épinal Survivor",
        Some(fr),
        "male",
        "senior",
        "senior",
    )
    .await;
    let merged = seed_team(&pool, "Épinal", Some(fr), "male", "senior", "senior").await;
    sqlx::query("UPDATE core.entity SET merged_into_id = $1 WHERE id = $2")
        .bind(survivor)
        .bind(merged)
        .execute(&pool)
        .await
        .unwrap();
    seed_alias(&pool, merged, "Épinal", "und", Some("FR"), "reviewed").await;
    seed_ref(
        &pool,
        source_id,
        "merged-ref",
        merged,
        "manual_review",
        "active",
    )
    .await;
    seed_ref(
        &pool,
        other_source,
        "cw-target",
        merged,
        "manual_review",
        "active",
    )
    .await;
    seed_crosswalk(
        &pool,
        "demo-synthetic",
        "merged-cw",
        "demo-other",
        "cw-target",
        "strong",
    )
    .await;

    let ctx = IdentityContext {
        country_code: Some("FR".into()),
        ..Default::default()
    };

    // 1. aktív ref a merged entitásra: nem Exact.
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "merged-ref",
        "Épinal",
        &ctx,
    )
    .await
    .unwrap();
    assert!(
        matches!(res, Resolution::NotFound { .. }),
        "merged ref: {res:?}"
    );

    // 2. crosswalk-lánc a merged entitásra: nem Exact.
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "merged-cw",
        "Épinal",
        &ctx,
    )
    .await
    .unwrap();
    assert!(
        matches!(res, Resolution::NotFound { .. }),
        "merged crosswalk: {res:?}"
    );

    // 3. reviewed alias és pontos név a merged entitáson: nem Exact.
    let res = resolve(
        &pool,
        other_source,
        "demo-other",
        "team",
        "merged-name",
        "Epinal",
        &ctx,
    )
    .await
    .unwrap();
    assert!(
        matches!(res, Resolution::NotFound { .. }),
        "merged alias/name: {res:?}"
    );
}

/// 2026-12-12: a források a klub-szót (FC/CF/AFC/…) hol kiírják, hol nem.
/// Ez determinisztikus exact kulcs, nem fuzzy merge: csak azonos kontextusban
/// és pontosan egy entitásnál linkel. Enélkül a "Perth Glory FC" típusú
/// forrásnevek review-ba esnek, és a meccs eredménye soha nem érkezik meg.
#[tokio::test]
async fn unique_club_token_suffix_resolves_as_exact_name() {
    let pool = test_pool().await;
    let source = seed_source(&pool, "demo-synthetic").await;
    let au = seed_country(&pool, "AU", "Australia").await;
    let es = seed_country(&pool, "ES", "Spain").await;
    seed_team(&pool, "Perth Glory", Some(au), "male", "senior", "senior").await;
    seed_team(&pool, "Barcelona", Some(es), "male", "senior", "senior").await;

    let ctx = IdentityContext {
        country_code: Some("AU".into()),
        gender: Some("male".into()),
        age_group: Some("senior".into()),
        branch: Some("senior".into()),
    };
    let res = resolve(
        &pool,
        source,
        "demo-synthetic",
        "team",
        "perth-fc",
        "Perth Glory FC",
        &ctx,
    )
    .await
    .unwrap();
    assert!(
        matches!(
            res,
            Resolution::Exact {
                method: ResolveMethod::ExactName,
                ..
            }
        ),
        "a klub-szuffixes név egyértelmű: {res:?}"
    );

    // Prefix alak ugyanígy működik (FC Barcelona → Barcelona).
    let res = resolve(
        &pool,
        source,
        "demo-synthetic",
        "team",
        "barcelona-fc",
        "FC Barcelona",
        &IdentityContext {
            country_code: Some("ES".into()),
            ..ctx.clone()
        },
    )
    .await
    .unwrap();
    assert!(
        matches!(
            res,
            Resolution::Exact {
                method: ResolveMethod::ExactName,
                ..
            }
        ),
        "a prefix klub-szó is exact kulcs: {res:?}"
    );

    // Nem egyértelmű: két azonos bázisnevű csapat ugyanabban a kontextusban
    // → review-jelölt, nem Exact (nincs vak összevonás).
    seed_team(&pool, "Perth Glory", Some(au), "male", "senior", "senior").await;
    let res = resolve(
        &pool,
        source,
        "demo-synthetic",
        "team",
        "perth-fc-2",
        "Perth Glory FC",
        &ctx,
    )
    .await
    .unwrap();
    assert!(
        !matches!(res, Resolution::Exact { .. }),
        "két jelöltnél nem linkelünk: {res:?}"
    );
}

/// S318: a férfi csapatra mutató aktív forrás-ref nem linkelhet női
/// kontextusban; a női, azonos nevű entitást kell választani.
#[tokio::test]
async fn male_ref_is_not_used_in_women_context() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let male = seed_team(&pool, "Granada", None, "male", "senior", "senior").await;
    let female = seed_team(&pool, "Granada (női)", None, "female", "senior", "women").await;
    seed_ref(&pool, source_id, "granada", male, "fixture_seed", "active").await;

    let ctx = IdentityContext {
        country_code: None,
        gender: Some("female".into()),
        age_group: Some("senior".into()),
        branch: Some("women".into()),
    };
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "granada",
        "Granada",
        &ctx,
    )
    .await
    .unwrap();
    match res {
        Resolution::Exact { entity_id, .. } => assert_eq!(entity_id, female),
        other => panic!("a női entitást várnánk, kapott: {other:?}"),
    }
}

/// S318 + S259: ha az aktív ref egy másik országú csapatra mutat, ÉS a
/// kért (hazai) országban nincs azonos nevű entitás, a ref-et kell elfogadni.
/// A stabil forrás-ID ugyanarra a csapatra mutat (pl. sudani klub ruandai
/// versenysorban); a country-eltérés miatti ref-kihagyás minden catchupnál
/// új duplikált csapatot hozna létre.
#[tokio::test]
async fn foreign_country_active_ref_is_trusted_without_domestic_namesake() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    seed_country(&pool, "RW", "Rwanda").await;
    let sd = seed_country(&pool, "SD", "Sudan").await;
    let sudanese = seed_team(
        &pool,
        "Al Hilal Al Sudani",
        Some(sd),
        "male",
        "senior",
        "senior",
    )
    .await;
    seed_ref(
        &pool,
        source_id,
        "forebet:7533",
        sudanese,
        "fixture_seed",
        "active",
    )
    .await;

    let ctx = IdentityContext {
        country_code: Some("RW".into()),
        gender: Some("male".into()),
        age_group: Some("senior".into()),
        branch: Some("senior".into()),
    };
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "forebet:7533",
        "Al Hilal Al Sudani",
        &ctx,
    )
    .await
    .unwrap();
    match res {
        Resolution::Exact { entity_id, .. } => assert_eq!(entity_id, sudanese),
        other => panic!("az aktív ref entitását várnánk, kapott: {other:?}"),
    }
}

/// S259: ha az aktív ref idegen országú entitásra mutat, de a kért
/// országban létezik azonos nevű entitás, továbbra sem linkelünk csendben
/// a külföldire — review nyílik, a hazai entitás jelölttel.
#[tokio::test]
async fn foreign_country_ref_opens_review_when_domestic_namesake_exists() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let rw = seed_country(&pool, "RW", "Rwanda").await;
    let sd = seed_country(&pool, "SD", "Sudan").await;
    let sudanese = seed_team(
        &pool,
        "Al Hilal Al Sudani",
        Some(sd),
        "male",
        "senior",
        "senior",
    )
    .await;
    let rwandan = seed_team(
        &pool,
        "Al Hilal Al Sudani",
        Some(rw),
        "male",
        "senior",
        "senior",
    )
    .await;
    seed_ref(
        &pool,
        source_id,
        "forebet:7533",
        sudanese,
        "fixture_seed",
        "active",
    )
    .await;

    let ctx = IdentityContext {
        country_code: Some("RW".into()),
        gender: Some("male".into()),
        age_group: Some("senior".into()),
        branch: Some("senior".into()),
    };
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "forebet:7533",
        "Al Hilal Al Sudani",
        &ctx,
    )
    .await
    .unwrap();
    match res {
        Resolution::Candidates { candidates, .. } => {
            assert_eq!(candidates.len(), 1);
            assert_eq!(candidates[0].entity_id, rwandan);
        }
        other => panic!("review-t várnánk a hazai jelölttel, kapott: {other:?}"),
    }
}

/// S328: ugyanaz a védelem a manual_review módszerű aktív refre is. A tipplap
/// slugjai férfi és női csapatra is ugyanazok (pl. `napoli`, `tenerife`), és
/// a korábban létrehozott manual_review ref férfi entitásra mutat; női
/// kontextusban ez nem linkelhet a férfi csapatra.
#[tokio::test]
async fn manual_review_male_ref_is_not_used_in_women_context() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let male = seed_team(&pool, "Tenerife", None, "male", "senior", "senior").await;
    let female = seed_team(&pool, "Tenerife (női)", None, "female", "senior", "women").await;
    seed_ref(
        &pool,
        source_id,
        "tenerife",
        male,
        "manual_review",
        "active",
    )
    .await;

    let ctx = IdentityContext {
        country_code: None,
        gender: Some("female".into()),
        age_group: Some("senior".into()),
        branch: Some("women".into()),
    };
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "tenerife",
        "Tenerife",
        &ctx,
    )
    .await
    .unwrap();
    match res {
        Resolution::Exact { entity_id, .. } => assert_eq!(entity_id, female),
        other => panic!("a női entitást várnánk, kapott: {other:?}"),
    }
}

#[allow(clippy::too_many_arguments)]
async fn seed_alias_ctx(
    pool: &PgPool,
    entity_id: Uuid,
    alias: &str,
    country_code: Option<&str>,
    gender: Option<&str>,
    age_group: Option<&str>,
    branch: Option<&str>,
) {
    sqlx::query(
        "INSERT INTO identity.alias
         (id, entity_id, alias, lang, country_code, gender, age_group, branch, status, method)
         VALUES ($1,$2,$3,'hu',$4,$5,$6,$7,'reviewed','fixture_seed')",
    )
    .bind(Uuid::now_v7())
    .bind(entity_id)
    .bind(alias)
    .bind(country_code)
    .bind(gender)
    .bind(age_group)
    .bind(branch)
    .execute(pool)
    .await
    .unwrap();
}

/// S2 regresszió — `tipplap:ftc` (NB I): a forrás `ftc` slugja férfi és női
/// csapatra is él; a felülvizsgált női FTC-re mutató aktív ref nem linkelheti
/// a férfi NB I meccset a női csapatra, hanem a férfi Ferencvárosra kell
/// jutni; női kontextusban a ref a női FTC-t adja.
#[tokio::test]
async fn tipplap_ftc_ref_is_context_scoped() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let hu = seed_country(&pool, "HU", "Magyarország").await;
    let ferencvaros = seed_team(&pool, "Ferencváros", Some(hu), "male", "senior", "senior").await;
    let ftc_w = seed_team(&pool, "FTC", Some(hu), "female", "senior", "women").await;
    seed_alias_ctx(
        &pool,
        ferencvaros,
        "FTC",
        Some("HU"),
        Some("male"),
        Some("senior"),
        Some("senior"),
    )
    .await;
    seed_alias_ctx(
        &pool,
        ftc_w,
        "FTC",
        Some("HU"),
        Some("female"),
        Some("senior"),
        Some("women"),
    )
    .await;
    seed_ref(&pool, source_id, "ftc", ftc_w, "manual_review", "active").await;

    let men_ctx = IdentityContext {
        country_code: Some("HU".into()),
        gender: Some("male".into()),
        age_group: Some("senior".into()),
        branch: Some("senior".into()),
    };
    let men = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "ftc",
        "FTC",
        &men_ctx,
    )
    .await
    .unwrap();
    match men {
        Resolution::Exact { entity_id, .. } => {
            assert_eq!(entity_id, ferencvaros, "férfi NB I: Ferencváros");
        }
        other => panic!("férfi FTC: Exact helyett {other:?}"),
    }

    let women_ctx = IdentityContext {
        country_code: Some("HU".into()),
        gender: Some("female".into()),
        age_group: Some("senior".into()),
        branch: Some("women".into()),
    };
    let women = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "ftc",
        "FTC",
        &women_ctx,
    )
    .await
    .unwrap();
    match women {
        Resolution::Exact { entity_id, .. } => {
            assert_eq!(entity_id, ftc_w, "női kontextus: a női FTC");
        }
        other => panic!("női FTC: Exact helyett {other:?}"),
    }
}

/// S2 regresszió — `research:livescore:409951`: a LiveScore-ID a férfi és a
/// női Como 1907-re is él; a férfi `Como 1907`-re mutató aktív ref nem
/// linkelheti a női Serie A-t a férfi csapatra, hanem a női `Calcio Como
/// 1907 (W)` entitást kell adni.
#[tokio::test]
async fn research_livescore_409951_ref_is_context_scoped() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let it = seed_country(&pool, "IT", "Olaszország").await;
    let como = seed_team(&pool, "Como 1907", Some(it), "male", "senior", "senior").await;
    let como_w = seed_team(
        &pool,
        "Calcio Como 1907 (W)",
        Some(it),
        "female",
        "senior",
        "women",
    )
    .await;
    seed_ref(
        &pool,
        source_id,
        "livescore:409951",
        como,
        "manual_review",
        "active",
    )
    .await;

    let women_ctx = IdentityContext {
        country_code: Some("IT".into()),
        gender: Some("female".into()),
        age_group: Some("senior".into()),
        branch: Some("women".into()),
    };
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "livescore:409951",
        "Calcio Como 1907",
        &women_ctx,
    )
    .await
    .unwrap();
    match res {
        Resolution::Exact { entity_id, .. } => {
            assert_eq!(entity_id, como_w, "női Serie A: a női Como");
        }
        other => panic!("női Como: Exact helyett {other:?}"),
    }

    let men_ctx = IdentityContext {
        country_code: Some("IT".into()),
        gender: Some("male".into()),
        age_group: Some("senior".into()),
        branch: Some("senior".into()),
    };
    let men = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "livescore:409951",
        "Calcio Como 1907",
        &men_ctx,
    )
    .await
    .unwrap();
    match men {
        Resolution::Exact { entity_id, .. } => assert_eq!(entity_id, como, "férfi Como 1907"),
        other => panic!("férfi Como: Exact helyett {other:?}"),
    }
}

/// S2 regresszió — `tipplap:napoli` és a név nélküli kontextusú slugok
/// (`crystal-palace`): a férfi csapatra mutató aktív ref női kontextusban
/// nem linkelhet a férfi csapatra; a név+kontextus a női entitást adja.
#[tokio::test]
async fn tipplap_napoli_and_crystal_palace_refs_are_context_scoped() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let it = seed_country(&pool, "IT", "Olaszország").await;
    let gb = seed_country(&pool, "GB", "Anglia").await;
    let napoli = seed_team(&pool, "Napoli", Some(it), "male", "senior", "senior").await;
    let napoli_w = seed_team(&pool, "Napoli Women", Some(it), "female", "senior", "women").await;
    seed_ref(
        &pool,
        source_id,
        "napoli",
        napoli,
        "manual_review",
        "active",
    )
    .await;

    let palace = seed_team(
        &pool,
        "Crystal Palace",
        Some(gb),
        "male",
        "senior",
        "senior",
    )
    .await;
    let palace_w = seed_team(
        &pool,
        "Crystal Palace (női)",
        Some(gb),
        "female",
        "senior",
        "women",
    )
    .await;
    seed_alias_ctx(
        &pool,
        palace,
        "Crystal Palace",
        Some("GB"),
        Some("male"),
        Some("senior"),
        Some("senior"),
    )
    .await;
    seed_alias_ctx(
        &pool,
        palace_w,
        "Crystal Palace",
        Some("GB"),
        Some("female"),
        Some("senior"),
        Some("women"),
    )
    .await;
    seed_ref(
        &pool,
        source_id,
        "crystal-palace",
        palace,
        "manual_review",
        "active",
    )
    .await;

    let women_it = IdentityContext {
        country_code: Some("IT".into()),
        gender: Some("female".into()),
        age_group: Some("senior".into()),
        branch: Some("women".into()),
    };
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "napoli",
        "Napoli",
        &women_it,
    )
    .await
    .unwrap();
    match res {
        Resolution::Exact { entity_id, .. } => assert_eq!(entity_id, napoli_w),
        other => panic!("női Napoli: Exact helyett {other:?}"),
    }

    let women_gb = IdentityContext {
        country_code: Some("GB".into()),
        gender: Some("female".into()),
        age_group: Some("senior".into()),
        branch: Some("women".into()),
    };
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "crystal-palace",
        "Crystal Palace",
        &women_gb,
    )
    .await
    .unwrap();
    match res {
        Resolution::Exact { entity_id, .. } => assert_eq!(entity_id, palace_w),
        other => panic!("női Crystal Palace: Exact helyett {other:?}"),
    }

    let men_it = IdentityContext {
        country_code: Some("IT".into()),
        gender: Some("male".into()),
        age_group: Some("senior".into()),
        branch: Some("senior".into()),
    };
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "napoli",
        "Napoli",
        &men_it,
    )
    .await
    .unwrap();
    match res {
        Resolution::Exact { entity_id, .. } => assert_eq!(entity_id, napoli),
        other => panic!("férfi Napoli: Exact helyett {other:?}"),
    }
}

/// 2026-12-15: a stored kanonikus név és a forrásnév klub-szóban/markerben
/// eltérő iránya is egzaktul linkel (nem fuzzy): "Pyramids FC" <- "Pyramids",
/// "FK Sileks" <- "Sileks", "Benfica II" <- "Benfica B".
#[tokio::test]
async fn aszimmetrikus_klub_szo_es_tartalek_jelolo_egyezik() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let hu = seed_country(&pool, "HU", "Magyarország").await;

    let pyramids = seed_team(&pool, "Pyramids FC", None, "male", "senior", "senior").await;
    let sileks = seed_team(&pool, "Sileks", None, "male", "senior", "senior").await;
    let benfica_ii = seed_team(&pool, "Benfica II", None, "male", "senior", "senior").await;
    let kolding_w = seed_team(&pool, "Kolding IF W", None, "female", "senior", "women").await;

    let male_ctx = IdentityContext {
        country_code: Some("HU".into()),
        gender: Some("male".into()),
        age_group: Some("senior".into()),
        branch: Some("senior".into()),
    };
    let cases = [
        ("pyramids-new", "Pyramids", pyramids),
        ("sileks-new", "FK Sileks", sileks),
        ("benfica-b-new", "Benfica B", benfica_ii),
    ];
    for (source_entity, name, expected) in cases {
        let res = resolve(
            &pool,
            source_id,
            "demo-synthetic",
            "team",
            source_entity,
            name,
            &male_ctx,
        )
        .await
        .unwrap();
        match res {
            Resolution::Exact { entity_id, .. } => assert_eq!(entity_id, expected, "{name}"),
            other => panic!("{name}: ExactName helyett {other:?}"),
        }
    }
    let women_ctx = IdentityContext {
        country_code: None,
        gender: Some("female".into()),
        age_group: Some("senior".into()),
        branch: Some("women".into()),
    };
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "kolding-new",
        "Kolding (női)",
        &women_ctx,
    )
    .await
    .unwrap();
    match res {
        Resolution::Exact { entity_id, .. } => assert_eq!(entity_id, kolding_w),
        other => panic!("Kolding (női): ExactName helyett {other:?}"),
    }
    // Az érintetlen más városú csapatnak nem kell a HU kontextushoz kötődnie XI-nek.
    let _ = hu;
}

/// Nemzeti válogatott (pl. "Oman") egzakt neve ne váljon többértelművé attól,
/// hogy létezik "Oman Club" / "Oman FC" klub is: a pontos teljes fold-találat
/// nyer, a klub-szó nélküli variánst csak 0 találat esetén használjuk.
#[tokio::test]
async fn national_team_exact_name_is_not_ambiguous_with_club_suffix() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let oman = seed_team(&pool, "Oman", None, "male", "senior", "senior").await;
    seed_team(&pool, "Oman Club", None, "male", "senior", "senior").await;
    seed_team(&pool, "Oman FC", None, "male", "senior", "senior").await;
    let ctx = IdentityContext {
        country_code: None,
        gender: Some("male".into()),
        age_group: Some("senior".into()),
        branch: Some("senior".into()),
    };
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "oman-national",
        "Oman",
        &ctx,
    )
    .await
    .unwrap();
    match res {
        Resolution::Exact { entity_id, .. } => assert_eq!(entity_id, oman),
        other => panic!("Oman: ExactName helyett {other:?}"),
    }
}
