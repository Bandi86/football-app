//! S2b-1 Task 5 — a review-életciklus integrációs tesztjei.
//!
//! approve: kézi manual_review ref + approved queue + audit egy tranzakcióban,
//! utána a linker Exact(ManualReview)-t ad. Hibaágak: NotFound, AlreadyDecided,
//! InvalidEntity, InvalidInput, ContextConflict — hiba esetén nem íródik ref/audit.
//! reject: végleges + auditált, újra reject → AlreadyDecided, a rejected sor
//! megmarad, új evidence nélkül is új pending sor nyílik ugyanarra a párra.
//! A magyar nyelvű szövegeket visszaolvassuk.

use football_domain::identity::{IdentityContext, Resolution, ResolveMethod};
use football_identity::{IdentityError, resolve, review};
use football_storage::repositories::identity as repo;
use football_storage::test_support::test_pool;
use serde_json::json;
use sqlx::PgPool;
use uuid::Uuid;

// ---------------------------------------------------------------------------
// Seed segédek (a linker.rs teszt mintáján)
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

/// Pending review-sort nyit a linkerrel (no_exact_match): a név szándékosan
/// nem egyezik egyetlen seedelt entitással sem.
async fn pending_queue(pool: &PgPool, source_id: Uuid, ext: &str, ctx: &IdentityContext) -> Uuid {
    match resolve(
        pool,
        source_id,
        "demo-synthetic",
        "team",
        ext,
        "Ismeretlen Klub",
        ctx,
    )
    .await
    .unwrap()
    {
        Resolution::NotFound { queue_id } => queue_id,
        other => panic!("NotFound helyett: {other:?}"),
    }
}

async fn queue_count(pool: &PgPool) -> i64 {
    sqlx::query_scalar("SELECT count(*) FROM identity.review_queue")
        .fetch_one(pool)
        .await
        .unwrap()
}

async fn audit_count(pool: &PgPool, queue_id: Uuid) -> i64 {
    sqlx::query_scalar("SELECT count(*) FROM ops.audit_event WHERE subject_id = $1")
        .bind(queue_id)
        .fetch_one(pool)
        .await
        .unwrap()
}

async fn ref_count(pool: &PgPool, source_id: Uuid, ext: &str) -> i64 {
    sqlx::query_scalar(
        "SELECT count(*) FROM identity.source_entity_ref
         WHERE source_id = $1 AND entity_kind = 'team' AND source_entity_id = $2",
    )
    .bind(source_id)
    .bind(ext)
    .fetch_one(pool)
    .await
    .unwrap()
}

// ---------------------------------------------------------------------------
// approve: ref + queue + audit, majd Exact(ManualReview)
// ---------------------------------------------------------------------------

#[tokio::test]
async fn approve_writes_ref_and_audit_then_resolves_exact() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let entity_id = seed_team(&pool, "Demó FC", None, "male", "senior", "senior").await;
    let queue_id = pending_queue(&pool, source_id, "rev-1", &ctx_hu()).await;

    review::approve(
        &pool,
        queue_id,
        entity_id,
        "cli",
        Some("Kézi egyezés megerősítve"),
    )
    .await
    .unwrap();

    // Aktív manual_review ref íródott.
    let (ref_entity, method, status): (Uuid, String, String) = sqlx::query_as(
        "SELECT entity_id, method, status FROM identity.source_entity_ref
         WHERE source_id = $1 AND entity_kind = 'team' AND source_entity_id = 'rev-1'",
    )
    .bind(source_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(ref_entity, entity_id);
    assert_eq!(method, "manual_review");
    assert_eq!(status, "active");

    // A queue-sor approved, a döntő és a magyar jegyzet visszaolvasva.
    let row = repo::get_review(&pool, queue_id).await.unwrap().unwrap();
    assert_eq!(row.status, "approved");
    let (decided_by, decision_note): (Option<String>, Option<String>) =
        sqlx::query_as("SELECT decided_by, decision_note FROM identity.review_queue WHERE id = $1")
            .bind(queue_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(decided_by.as_deref(), Some("cli"));
    assert_eq!(decision_note.as_deref(), Some("Kézi egyezés megerősítve"));

    // Pontosan 1 audit sor, a döntés körülményeivel.
    assert_eq!(audit_count(&pool, queue_id).await, 1);
    let (actor, action, subject_kind, detail): (String, String, String, serde_json::Value) =
        sqlx::query_as(
            "SELECT actor, action, subject_kind, detail FROM ops.audit_event
             WHERE subject_id = $1",
        )
        .bind(queue_id)
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(actor, "cli");
    assert_eq!(action, "identity_approve");
    assert_eq!(subject_kind, "review_queue");
    assert_eq!(detail["queue_id"], json!(queue_id));
    assert_eq!(detail["entity_id"], json!(entity_id));
    assert_eq!(detail["ok"], json!("no_exact_match")); // a queue reason-je (spec §3.2)
    assert_eq!(detail["note"], json!("Kézi egyezés megerősítve"));

    // Az audit az approve által írt alias tényét is rögzíti, és az alias_id a
    // tényleges identity.alias sorra mutat.
    let alias_id = detail["alias_id"].as_str().expect("alias_id az auditban");
    assert_eq!(detail["alias"], json!("Ismeretlen Klub"));
    assert_eq!(detail["alias_status"], json!("reviewed"));
    assert_eq!(detail["alias_inserted"], json!(true));
    assert_eq!(detail["alias_context"]["country_code"], json!("HU"));
    let db_alias: (Uuid, String, String, String, Option<String>, Option<String>) = sqlx::query_as(
        "SELECT id, alias, status, method, country_code, reviewed_by
         FROM identity.alias WHERE id = $1",
    )
    .bind(Uuid::parse_str(alias_id).unwrap())
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(db_alias.0.to_string(), alias_id);
    assert_eq!(db_alias.1, "Ismeretlen Klub");
    assert_eq!(db_alias.2, "reviewed");
    assert_eq!(db_alias.3, "manual_review");
    assert_eq!(db_alias.4.as_deref(), Some("HU"));
    assert_eq!(db_alias.5.as_deref(), Some("cli"));

    // A linker most már Exact(ManualReview)-t ad, új pending sor nélkül.
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "rev-1",
        "Ismeretlen Klub",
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
    assert_eq!(queue_count(&pool).await, 1);
}

/// A meglévő entitásra jóváhagyott sor is reviewed aliast ír a jóváhagyott
/// névre (mint az approve-create), ezért a korábbi külső segéd-SQL (a
/// kanonizáló script C lépése) feleslegessé válik.
#[tokio::test]
async fn approve_writes_reviewed_alias_for_proposed_name() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let other_source = seed_source(&pool, "demo-alias").await;
    let hu = seed_country(&pool, "HU", "Magyarország").await;
    let entity_id = seed_team(
        &pool,
        "Kaposvári Rákóczi SE",
        Some(hu),
        "male",
        "senior",
        "senior",
    )
    .await;
    let ctx = IdentityContext {
        country_code: Some("HU".into()),
        ..Default::default()
    };

    // A forrásnév ékezet nélküli: a linker először nem talál pontos egyezést.
    let queue_id = match resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "rev-alias-approve-1",
        "KARC",
        &ctx,
    )
    .await
    .unwrap()
    {
        Resolution::NotFound { queue_id } => queue_id,
        other => panic!("NotFound helyett: {other:?}"),
    };

    review::approve(&pool, queue_id, entity_id, "cli", Some("kézi egyezés"))
        .await
        .unwrap();

    let alias_count: i64 =
        sqlx::query_scalar("SELECT count(*) FROM identity.alias WHERE entity_id = $1")
            .bind(entity_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(alias_count, 1, "a jóváhagyás pontosan egy alias-sort ír");
    let (alias, lang, country): (String, String, Option<String>) =
        sqlx::query_as("SELECT alias, lang, country_code FROM identity.alias WHERE entity_id = $1")
            .bind(entity_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    let (status, method, reviewed_by): (String, String, Option<String>) = sqlx::query_as(
        "SELECT status, method, reviewed_by FROM identity.alias WHERE entity_id = $1",
    )
    .bind(entity_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(alias, "KARC");
    assert_eq!(lang, "und", "semleges nyelv a hamis 'hu' helyett");
    assert_eq!(country.as_deref(), Some("HU"));
    assert_eq!(status, "reviewed");
    assert_eq!(method, "manual_review");
    assert_eq!(reviewed_by.as_deref(), Some("cli"));

    // A másik forrás ugyanezt a nevet más ékezettel hozza: az alias feloldja.
    let res = resolve(
        &pool,
        other_source,
        "demo-alias",
        "team",
        "rev-alias-approve-2",
        "Karc",
        &ctx,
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

    // Ismételt approve nem dönt újra és nem ír második aliast.
    let err = review::approve(&pool, queue_id, entity_id, "cli", None)
        .await
        .expect_err("a már eldöntött sor nem hagyható jóvá újra");
    assert!(matches!(err, IdentityError::AlreadyDecided));
    let aliases: i64 =
        sqlx::query_scalar("SELECT count(*) FROM identity.alias WHERE entity_id = $1")
            .bind(entity_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(aliases, 1);
}

/// Ha az alias-sor már létezik (ütközés), az approve nem ír új sort, és az
/// audit a meglévő sor id-ját rögzíti `alias_inserted=false` mellett.
#[tokio::test]
async fn approve_audit_links_existing_alias_on_conflict() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let hu = seed_country(&pool, "HU", "Magyarország").await;
    let entity_id = seed_team(&pool, "Demó FC", Some(hu), "male", "senior", "senior").await;
    let queue_id = pending_queue(&pool, source_id, "rev-alias-conflict", &ctx_hu()).await;

    // Előre létező alias ugyanarra a névre és kontextusra (country HU, többi NULL).
    let pre_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO identity.alias
         (id, entity_id, alias, lang, country_code, status, method, reviewed_by, reviewed_at)
         VALUES ($1,$2,'Ismeretlen Klub','und','HU','reviewed','manual_review','cli',now())",
    )
    .bind(pre_id)
    .bind(entity_id)
    .execute(&pool)
    .await
    .unwrap();

    review::approve(&pool, queue_id, entity_id, "cli", None)
        .await
        .unwrap();

    let detail: serde_json::Value = sqlx::query_scalar(
        "SELECT detail FROM ops.audit_event WHERE subject_id = $1 AND action = 'identity_approve'",
    )
    .bind(queue_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(detail["alias_id"], json!(pre_id));
    assert_eq!(detail["alias_inserted"], json!(false));
    assert_eq!(detail["alias_status"], json!("reviewed"));
    let aliases: i64 =
        sqlx::query_scalar("SELECT count(*) FROM identity.alias WHERE entity_id = $1")
            .bind(entity_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(aliases, 1, "ütközésnél nem jön létre második alias-sor");
}

// ---------------------------------------------------------------------------
// approve hibaágak: NotFound / AlreadyDecided / InvalidEntity / InvalidInput /
// ContextConflict
// ---------------------------------------------------------------------------

#[tokio::test]
async fn approve_errors() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let hu_id = seed_country(&pool, "HU", "Magyarország").await;
    let entity_id = seed_team(&pool, "Demó FC", Some(hu_id), "male", "senior", "senior").await;

    // Nem létező queue → NotFound (magyar üzenet visszaolvasva).
    let err = review::approve(&pool, Uuid::now_v7(), entity_id, "cli", None)
        .await
        .expect_err("nem létező queue nem hagyható jóvá");
    assert!(matches!(err, IdentityError::NotFound));
    assert_eq!(err.to_string(), "A kért review-sor nem található.");

    // Nem létező entitás → InvalidEntity; ref/audit nem íródik.
    let q1 = pending_queue(&pool, source_id, "err-1", &ctx_hu()).await;
    let err = review::approve(&pool, q1, Uuid::now_v7(), "cli", None)
        .await
        .expect_err("nem létező entitás nem köthető össze");
    assert!(matches!(err, IdentityError::InvalidEntity));
    assert_eq!(err.to_string(), "Érvénytelen entitásazonosító.");
    assert_eq!(ref_count(&pool, source_id, "err-1").await, 0);
    assert_eq!(audit_count(&pool, q1).await, 0);
    let row = repo::get_review(&pool, q1).await.unwrap().unwrap();
    assert_eq!(row.status, "pending");

    // Kontextus-ütközés: HU entitás vs EN queue-kontextus → ContextConflict.
    let q2 = pending_queue(&pool, source_id, "err-2", &ctx_en()).await;
    let err = review::approve(&pool, q2, entity_id, "cli", None)
        .await
        .expect_err("eltérő kontextus nem hagyható jóvá");
    assert!(matches!(err, IdentityError::ContextConflict));
    assert_eq!(
        err.to_string(),
        "A kontextus nem egyezik a jelölt entitás kontextusával."
    );
    assert_eq!(ref_count(&pool, source_id, "err-2").await, 0);
    assert_eq!(audit_count(&pool, q2).await, 0);

    // Már döntött sor → AlreadyDecided; második approve nem ír új auditot.
    let q3 = pending_queue(&pool, source_id, "err-3", &ctx_hu()).await;
    review::approve(&pool, q3, entity_id, "cli", None)
        .await
        .unwrap();
    let err = review::approve(&pool, q3, entity_id, "cli", None)
        .await
        .expect_err("már döntött sor nem dönthető újra");
    assert!(matches!(err, IdentityError::AlreadyDecided));
    assert_eq!(err.to_string(), "A felülvizsgálati sor már el lett döntve.");
    assert_eq!(audit_count(&pool, q3).await, 1);

    // Forrás nélküli queue: kézi ref nem írható (nincs source_id kulcs) →
    // InvalidInput, dokumentált fail-closed korlát.
    let q4 = repo::upsert_pending_review(
        &pool,
        &repo::NewReview {
            source_id: None,
            entity_kind: "team".into(),
            source_entity_id: "err-4".into(),
            candidate_entity_ids: json!([]),
            reason: "no_exact_match".into(),
            proposed_name: "Ismeretlen Klub".into(),
            context: json!({"country_code": null, "gender": null,
                "age_group": null, "branch": null}),
        },
    )
    .await
    .unwrap();
    let err = review::approve(&pool, q4, entity_id, "cli", None)
        .await
        .expect_err("forrás nélküli sorhoz nem írható kézi ref");
    assert!(matches!(err, IdentityError::InvalidInput(_)));
    assert_eq!(
        err.to_string(),
        "A review-sorhoz nem tartozik forrás, kézi döntés nem lehetséges."
    );
    assert_eq!(audit_count(&pool, q4).await, 0);
}

// ---------------------------------------------------------------------------
// reject: végleges + auditált; új resolve új pending sort nyit
// ---------------------------------------------------------------------------

#[tokio::test]
async fn reject_is_final_and_audited() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let _other = seed_team(&pool, "Távoli FC", None, "male", "senior", "senior").await;
    let queue_id = pending_queue(&pool, source_id, "rej-1", &ctx_hu()).await;

    // Üres (vagy csak whitespace) jegyzet → InvalidInput, a sor pending marad.
    for note in ["", "   "] {
        let err = review::reject(&pool, queue_id, "cli", note)
            .await
            .expect_err("jegyzet nélkül nem utasítható el");
        assert!(matches!(err, IdentityError::InvalidInput(_)));
        assert_eq!(err.to_string(), "A jegyzet nem lehet üres.");
    }
    let row = repo::get_review(&pool, queue_id).await.unwrap().unwrap();
    assert_eq!(row.status, "pending");
    assert_eq!(audit_count(&pool, queue_id).await, 0);

    // Elutasítás jegyzettel → rejected + 1 audit sor, magyar jegyzet visszaolvasva.
    review::reject(&pool, queue_id, "cli", "Nem egyező klub")
        .await
        .unwrap();
    let row = repo::get_review(&pool, queue_id).await.unwrap().unwrap();
    assert_eq!(row.status, "rejected");
    let (decided_by, decision_note): (Option<String>, Option<String>) =
        sqlx::query_as("SELECT decided_by, decision_note FROM identity.review_queue WHERE id = $1")
            .bind(queue_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(decided_by.as_deref(), Some("cli"));
    assert_eq!(decision_note.as_deref(), Some("Nem egyező klub"));
    assert_eq!(audit_count(&pool, queue_id).await, 1);
    let (action, detail): (String, serde_json::Value) =
        sqlx::query_as("SELECT action, detail FROM ops.audit_event WHERE subject_id = $1")
            .bind(queue_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(action, "identity_reject");
    assert_eq!(detail["queue_id"], json!(queue_id));
    assert_eq!(detail["ok"], json!("no_exact_match")); // a queue reason-je (spec §3.2)
    assert_eq!(detail["note"], json!("Nem egyező klub"));

    // Újra reject → AlreadyDecided, nem ír második auditot.
    let err = review::reject(&pool, queue_id, "cli", "Újabb jegyzet")
        .await
        .expect_err("végleges döntés nem ismételhető");
    assert!(matches!(err, IdentityError::AlreadyDecided));
    assert_eq!(err.to_string(), "A felülvizsgálati sor már el lett döntve.");
    assert_eq!(audit_count(&pool, queue_id).await, 1);

    // Nem létező queue → NotFound.
    let err = review::reject(&pool, Uuid::now_v7(), "cli", "jegyzet")
        .await
        .expect_err("nem létező queue nem utasítható el");
    assert!(matches!(err, IdentityError::NotFound));

    // Ugyanarra a párra új resolve: a rejected sor megmarad, ÚJ pending nyílik.
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "rej-1",
        "Ismeretlen Klub",
        &ctx_hu(),
    )
    .await
    .unwrap();
    match res {
        Resolution::NotFound { queue_id: q2 } => {
            assert_ne!(q2, queue_id, "új pending sornak új id kell");
            let old = repo::get_review(&pool, queue_id).await.unwrap().unwrap();
            assert_eq!(old.status, "rejected");
            let new = repo::get_review(&pool, q2).await.unwrap().unwrap();
            assert_eq!(new.status, "pending");
        }
        other => panic!("NotFound helyett: {other:?}"),
    }
    assert_eq!(queue_count(&pool).await, 2);
}

#[tokio::test]
async fn approve_with_mismatched_entity_kind_is_rejected() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let queue_id = pending_queue(&pool, source_id, "rev-kind", &ctx_hu()).await;
    // A queue-sor team kind; a választott entitás player kind.
    let player_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'player','Teszt Játékos')",
    )
    .bind(player_id)
    .execute(&pool)
    .await
    .unwrap();

    let err = review::approve(&pool, queue_id, player_id, "cli", None)
        .await
        .expect_err("kind-eltérés hibát kell adjon");
    assert!(
        matches!(err, IdentityError::KindMismatch(_)),
        "ehelyett: {err:?}"
    );
    // A queue-sor pending marad, ref nem íródik.
    let status: String = sqlx::query_scalar("SELECT status FROM identity.review_queue WHERE id=$1")
        .bind(queue_id)
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(status, "pending", "az elutasított approve nem dönt");
    assert_eq!(ref_count(&pool, source_id, "rev-kind").await, 0);
}

#[tokio::test]
async fn approve_create_makes_entity_and_links() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let _country_id = seed_country(&pool, "HU", "Hungary").await;
    let queue_id = pending_queue(&pool, source_id, "rev-new", &ctx_hu()).await;
    let entity_id = review::approve_create(&pool, queue_id, "cli", Some("új klub"))
        .await
        .unwrap();
    let (kind, name): (String, String) =
        sqlx::query_as("SELECT kind, canonical_name FROM core.entity WHERE id=$1")
            .bind(entity_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(kind, "team");
    assert_eq!(name, "Ismeretlen Klub");
    let team_name: String = sqlx::query_scalar("SELECT name FROM core.team WHERE id=$1")
        .bind(entity_id)
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(team_name, "Ismeretlen Klub");
    let status: String = sqlx::query_scalar("SELECT status FROM identity.review_queue WHERE id=$1")
        .bind(queue_id)
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(status, "approved");
    assert_eq!(ref_count(&pool, source_id, "rev-new").await, 1);
}

/// S1.7: az új entitás jóváhagyása reviewed aliast is ír a javasolt névre,
/// kanonikus országgal és `manual_review` módszerrel; a linker a későbbi
/// írásmód-variánst ("Epinal") ugyanarra az entitásra oldja fel.
#[tokio::test]
async fn approve_create_writes_reviewed_alias_and_linker_finds_variant() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let _fr = seed_country(&pool, "FR", "Franciaország").await;
    let ctx = IdentityContext {
        country_code: Some("FR".into()),
        ..Default::default()
    };
    let queue_id = match resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "rev-alias-1",
        "Épinal",
        &ctx,
    )
    .await
    .unwrap()
    {
        Resolution::NotFound { queue_id } => queue_id,
        other => panic!("NotFound helyett: {other:?}"),
    };
    let entity_id = review::approve_create(&pool, queue_id, "cli", Some("új klub"))
        .await
        .unwrap();

    let (alias, lang, country, status, method): (String, String, Option<String>, String, String) =
        sqlx::query_as(
            "SELECT alias, lang, country_code, status, method FROM identity.alias
             WHERE entity_id = $1",
        )
        .bind(entity_id)
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(alias, "Épinal");
    // A hamis 'hu' helyett semleges nyelv, az ország kanonikus ISO2.
    assert_eq!(lang, "und");
    assert_eq!(country.as_deref(), Some("FR"));
    assert_eq!(status, "reviewed");
    assert_eq!(method, "manual_review");

    // A linker az ékezet nélküli variánst ugyanarra az entitásra oldja.
    let res = resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "rev-alias-2",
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
            assert_eq!(e, entity_id);
            assert_eq!(method, ResolveMethod::ReviewedAlias);
        }
        other => panic!("Exact(ReviewedAlias) helyett: {other:?}"),
    }
}

/// Személyfajta review-sor pending sora (a linker nélkül, közvetlen beszúrás).
async fn pending_review(
    pool: &PgPool,
    source_id: Uuid,
    kind: &str,
    ext: &str,
    name: &str,
    context: serde_json::Value,
) -> Uuid {
    let id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO identity.review_queue
         (id, source_id, entity_kind, source_entity_id, candidate_entity_ids,
          reason, proposed_name, context)
         VALUES ($1,$2,$3,$4,'[]'::jsonb,'no_exact_match',$5,$6)",
    )
    .bind(id)
    .bind(source_id)
    .bind(kind)
    .bind(ext)
    .bind(name)
    .bind(context)
    .execute(pool)
    .await
    .unwrap();
    id
}

/// Személyfajta: meglévő entitás újrahasznosítása csak valódi országkód-
/// egyezésnél történik; ország nélküli és semleges kódú sor nem jelölt.
#[tokio::test]
async fn approve_create_reuses_person_entity_only_with_real_country_match() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let _ar = ensure_country(&pool, "AR", "Argentina").await;
    let _uy = ensure_country(&pool, "UY", "Uruguay").await;
    let ar = json!({"country_code": "AR", "gender": null, "age_group": null, "branch": null});
    let uy = json!({"country_code": "UY", "gender": null, "age_group": null, "branch": null});
    let empty = json!({"country_code": null, "gender": null, "age_group": null, "branch": null});

    // Ugyanaz a név + valódi AR ország: ugyanaz az entitás.
    let q1 = pending_review(
        &pool,
        source_id,
        "referee",
        "pr-1",
        "Luis Medina",
        ar.clone(),
    )
    .await;
    let e1 = review::approve_create(&pool, q1, "cli", None)
        .await
        .unwrap();
    let q2 = pending_review(
        &pool,
        source_id,
        "referee",
        "pr-2",
        "Luis Medina",
        ar.clone(),
    )
    .await;
    let e2 = review::approve_create(&pool, q2, "cli", None)
        .await
        .unwrap();
    assert_eq!(
        e1, e2,
        "azonos név + azonos valódi ország → ugyanaz az entitás"
    );
    let ar_entities: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM core.entity WHERE kind='referee' AND canonical_name='Luis Medina'",
    )
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(ar_entities, 1);
    let refs: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM identity.source_entity_ref
          WHERE source_id=$1 AND entity_kind='referee'
            AND source_entity_id IN ('pr-1','pr-2') AND entity_id=$2",
    )
    .bind(source_id)
    .bind(e1)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(refs, 2, "mindkét forrás-ref a közös entitásra mutat");

    // Másik valódi ország: új entitás (nem vonja össze).
    let q3 = pending_review(&pool, source_id, "referee", "pr-3", "Luis Medina", uy).await;
    let e3 = review::approve_create(&pool, q3, "cli", None)
        .await
        .unwrap();
    assert_ne!(e3, e1, "eltérő ország → külön entitás");
    let country_of = |entity: Uuid| {
        let pool = pool.clone();
        async move {
            sqlx::query_scalar::<_, Option<Uuid>>("SELECT country_id FROM core.entity WHERE id=$1")
                .bind(entity)
                .fetch_one(&pool)
                .await
                .unwrap()
        }
    };
    let ar_id = sqlx::query_scalar::<_, Uuid>("SELECT id FROM core.country WHERE code='AR'")
        .fetch_one(&pool)
        .await
        .unwrap();
    let uy_id = sqlx::query_scalar::<_, Uuid>("SELECT id FROM core.country WHERE code='UY'")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(country_of(e1).await, Some(ar_id));
    assert_eq!(country_of(e3).await, Some(uy_id));

    // Ország nélküli sor: új, ország nélküli entitás; nem hasznosítja egyik
    // országos entitást sem, és nem teszi bizonytalanná a későbbi AR sorf.
    let q4 = pending_review(&pool, source_id, "referee", "pr-4", "Luis Medina", empty).await;
    let e4 = review::approve_create(&pool, q4, "cli", None)
        .await
        .unwrap();
    assert_ne!(e4, e1);
    assert_ne!(e4, e3);
    assert_eq!(country_of(e4).await, None, "ország nélkül NULL marad");
    let q5 = pending_review(&pool, source_id, "referee", "pr-5", "Luis Medina", ar).await;
    let e5 = review::approve_create(&pool, q5, "cli", None)
        .await
        .unwrap();
    assert_eq!(e5, e1, "az országos entitás továbbra is egyértelmű");
}

/// Személyfajta: a semleges kód (XX) nem valódi ország, és az ország nélküli
/// meglévő entitás nem fogad be országos sorf (fordítva sem).
#[tokio::test]
async fn approve_create_does_not_reuse_person_with_missing_or_neutral_country() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let _ar = ensure_country(&pool, "AR", "Argentina").await;
    let xx = json!({"country_code": "XX", "gender": null, "age_group": null, "branch": null});
    let empty = json!({"country_code": null, "gender": null, "age_group": null, "branch": null});
    let ar = json!({"country_code": "AR", "gender": null, "age_group": null, "branch": null});

    // Semleges XX: nem valódi ország, ezért két külön entitás.
    let q1 = pending_review(
        &pool,
        source_id,
        "player",
        "pn-1",
        "Névtelen Játékos",
        xx.clone(),
    )
    .await;
    let e1 = review::approve_create(&pool, q1, "cli", None)
        .await
        .unwrap();
    let q2 = pending_review(&pool, source_id, "player", "pn-2", "Névtelen Játékos", xx).await;
    let e2 = review::approve_create(&pool, q2, "cli", None)
        .await
        .unwrap();
    assert_ne!(e1, e2, "a semleges kód nem ország → nincs újrahasznosítás");

    // Ország nélküli sorok: sem egymással, sem országossal nem vonódnak össze.
    let q3 = pending_review(
        &pool,
        source_id,
        "manager",
        "pm-1",
        "Edző Mester",
        empty.clone(),
    )
    .await;
    let e3 = review::approve_create(&pool, q3, "cli", None)
        .await
        .unwrap();
    let q4 = pending_review(&pool, source_id, "manager", "pm-2", "Edző Mester", empty).await;
    let e4 = review::approve_create(&pool, q4, "cli", None)
        .await
        .unwrap();
    assert_ne!(e3, e4, "ország nélküli entitás nem von össze két embert");
    let q5 = pending_review(
        &pool,
        source_id,
        "manager",
        "pm-3",
        "Edző Mester",
        ar.clone(),
    )
    .await;
    let e5 = review::approve_create(&pool, q5, "cli", None)
        .await
        .unwrap();
    assert_ne!(e5, e3);
    assert_ne!(e5, e4);

    // Fordítva: ország nélküli meglévő entitás (e3) nem hasznosul AR sorfnál.
    let q6 = pending_review(&pool, source_id, "manager", "pm-4", "Edző Mester", ar).await;
    let e6 = review::approve_create(&pool, q6, "cli", None)
        .await
        .unwrap();
    assert_eq!(
        e6, e5,
        "az AR sorf az AR entitást hasznosítja, nem a NULL-t"
    );
    let manager_entities: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM core.entity WHERE kind='manager' AND canonical_name='Edző Mester'",
    )
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(manager_entities, 3, "két ország nélküli és egy AR entitás");
}

#[tokio::test]
async fn approve_create_pending_batches_all_pending_rows() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let _country = seed_country(&pool, "HU", "Hungary").await;
    let q1 = pending_queue(&pool, source_id, "rev-b1", &ctx_hu()).await;
    let q2 = pending_queue(&pool, source_id, "rev-b2", &ctx_hu()).await;

    let (approved, failed) = review::approve_create_pending(&pool, "cli").await.unwrap();
    assert_eq!(failed.len(), 0, "nincs hibás sor: {failed:?}");
    assert_eq!(approved.len(), 2);
    assert!(approved.iter().any(|(id, _)| *id == q1));
    assert!(approved.iter().any(|(id, _)| *id == q2));
    let pending: i64 =
        sqlx::query_scalar("SELECT count(*) FROM identity.review_queue WHERE status='pending'")
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(pending, 0, "minden pending sor lezárva");
}

/// Ország nélküli kontextus: szigorúan hiba, explicit engedéllyel NULL
/// országú csapat jön létre (őszinte hiány, nincs találgatás).
#[tokio::test]
async fn approve_create_with_allows_missing_country() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let queue_id = pending_queue(
        &pool,
        source_id,
        "rev-nocountry",
        &IdentityContext::default(),
    )
    .await;

    let strict = review::approve_create(&pool, queue_id, "cli", None).await;
    assert!(strict.is_err(), "ország nélkül szigorúan hiba");

    let entity_id =
        review::approve_create_with(&pool, queue_id, "cli", Some("ország nélkül"), true)
            .await
            .unwrap();
    let country: Option<Uuid> = sqlx::query_scalar("SELECT country_id FROM core.team WHERE id=$1")
        .bind(entity_id)
        .fetch_one(&pool)
        .await
        .unwrap();
    assert!(country.is_none(), "NULL ország");
    let status: String = sqlx::query_scalar("SELECT status FROM identity.review_queue WHERE id=$1")
        .bind(queue_id)
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(status, "approved");
}

#[tokio::test]
async fn approve_create_reuses_an_identical_existing_team() {
    // A v1-ben két team id is viselheti ugyanazt a nevet; a review-k
    // jóváhagyása nem hozhat létre második azonos entitást.
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let de = seed_country(&pool, "DE", "Germany").await;
    let existing = seed_team(&pool, "Hansa Rostock", Some(de), "male", "senior", "senior").await;
    let queue_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO identity.review_queue
         (id, source_id, entity_kind, source_entity_id, candidate_entity_ids,
          reason, proposed_name, context)
         VALUES ($1,$2,'team','v1t-dup',$3,'no_exact_match','Hansa Rostock',$4)",
    )
    .bind(queue_id)
    .bind(source_id)
    .bind(serde_json::json!([]))
    .bind(serde_json::json!({
        "country_code": "DE",
        "gender": "male",
        "age_group": "senior",
        "branch": "senior"
    }))
    .execute(&pool)
    .await
    .unwrap();

    let entity_id = review::approve_create(&pool, queue_id, "cli", Some("duplikátum"))
        .await
        .unwrap();
    assert_eq!(entity_id, existing, "a meglévő entitást kell használni");
    let teams: i64 = sqlx::query_scalar("SELECT count(*) FROM core.team WHERE name=$1")
        .bind("Hansa Rostock")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(teams, 1, "nem jöhet létre második csapat");
    assert_eq!(ref_count(&pool, source_id, "v1t-dup").await, 1);
}

#[tokio::test]
async fn resolve_derives_youth_age_group_from_the_team_name() {
    // S266: a review-sor kontextusa a javasolt névből kapja a korosztályt,
    // különben egy U17-es csapat senior flaggel kerülne a DB-be.
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let senior = IdentityContext {
        country_code: Some("BH".into()),
        gender: Some("male".into()),
        age_group: Some("senior".into()),
        branch: Some("senior".into()),
    };

    let queue_id = match resolve(
        &pool,
        source_id,
        "demo-synthetic",
        "team",
        "bh-u17",
        "Bahrain U17",
        &senior,
    )
    .await
    .unwrap()
    {
        Resolution::NotFound { queue_id } => queue_id,
        other => panic!("NotFound helyett: {other:?}"),
    };

    let context: serde_json::Value =
        sqlx::query_scalar("SELECT context FROM identity.review_queue WHERE id=$1")
            .bind(queue_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(context["age_group"], "youth", "a név U17 → youth");
    assert_eq!(context["branch"], "youth", "a név U17 → youth branch");
    assert_eq!(context["country_code"], "BH");
}

#[tokio::test]
async fn approve_links_a_youth_team_when_only_the_name_carries_the_age() {
    // S266: régi, senior kontextussal tárolt review-sor is kapcsolható a
    // létező ifjúsági entitáshoz, mert a döntéskor a nevet is figyelembe vesszük.
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let bh = seed_country(&pool, "BH", "Bahrain").await;
    let youth = seed_team(&pool, "Bahrain U17", Some(bh), "male", "youth", "youth").await;
    let queue_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO identity.review_queue
         (id, source_id, entity_kind, source_entity_id, candidate_entity_ids,
          reason, proposed_name, context)
         VALUES ($1,$2,'team','bh-u17-src',$3,'fuzzy_candidate','Bahrain U17',$4)",
    )
    .bind(queue_id)
    .bind(source_id)
    .bind(serde_json::json!([youth]))
    .bind(json!({
        "country_code": "BH",
        "gender": "male",
        "age_group": "senior",
        "branch": "senior"
    }))
    .execute(&pool)
    .await
    .unwrap();

    review::approve(&pool, queue_id, youth, "cli", Some("ifjúsági entitás"))
        .await
        .unwrap();

    assert_eq!(ref_count(&pool, source_id, "bh-u17-src").await, 1);
    let status: String = sqlx::query_scalar("SELECT status FROM identity.review_queue WHERE id=$1")
        .bind(queue_id)
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(status, "approved");
}

// ---------------------------------------------------------------------------
// S2xx: személyfajták országa az approve_create-ban
// ---------------------------------------------------------------------------

/// Ország-sor biztosítása (a teszt-adatbázisban nem minden kód létezik).
async fn ensure_country(pool: &PgPool, code: &str, name: &str) -> Uuid {
    sqlx::query(
        "INSERT INTO core.country (id, code, name) VALUES ($1,$2,$3)
         ON CONFLICT (code) DO NOTHING",
    )
    .bind(Uuid::now_v7())
    .bind(code)
    .bind(name)
    .execute(pool)
    .await
    .unwrap();
    sqlx::query_scalar("SELECT id FROM core.country WHERE code=$1")
        .bind(code)
        .fetch_one(pool)
        .await
        .unwrap()
}

async fn pending_person(
    pool: &PgPool,
    source_id: Uuid,
    kind: &str,
    ext: &str,
    name: &str,
    ctx: &IdentityContext,
) -> Uuid {
    match resolve(pool, source_id, "demo-synthetic", kind, ext, name, ctx)
        .await
        .unwrap()
    {
        Resolution::NotFound { queue_id } => queue_id,
        other => panic!("NotFound helyett: {other:?}"),
    }
}

/// A review-sor kontextusának országa a személy-entitásra kerül (korábban a
/// csapat-only `ctx` miatt mindig NULL volt), az aliasban is kanonikus kóddal.
#[tokio::test]
async fn approve_create_sets_referee_country_from_review_context() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let sct = ensure_country(&pool, "GB-SCT", "Skócia").await;
    let ctx = IdentityContext {
        country_code: Some("GB-SCT".into()),
        ..Default::default()
    };
    let queue_id = pending_person(
        &pool,
        source_id,
        "referee",
        "rev-ref-sct",
        "Alistair Simmonds",
        &ctx,
    )
    .await;

    let entity_id = review::approve_create(&pool, queue_id, "cli", Some("bíró ország"))
        .await
        .unwrap();

    let (kind, country): (String, Option<Uuid>) =
        sqlx::query_as("SELECT kind, country_id FROM core.entity WHERE id=$1")
            .bind(entity_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(kind, "referee");
    assert_eq!(
        country,
        Some(sct),
        "a bíró országa a review-sor kontextusából jön"
    );
    let alias_country: Option<String> =
        sqlx::query_scalar("SELECT country_code FROM identity.alias WHERE entity_id=$1")
            .bind(entity_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(alias_country.as_deref(), Some("GB-SCT"));
}

/// A hazai nemzet hárombetűs kódja (`SCO`) a kanonikus `GB-SCT` alrégióra
/// oldódik, a semleges `XX` viszont nem valódi ország: NULL marad.
#[tokio::test]
async fn approve_create_normalises_person_country_and_skips_neutral_code() {
    let pool = test_pool().await;
    let source_id = seed_source(&pool, "demo-synthetic").await;
    let sct = ensure_country(&pool, "GB-SCT", "Skócia").await;

    let sco = IdentityContext {
        country_code: Some("SCO".into()),
        ..Default::default()
    };
    let q1 = pending_person(&pool, source_id, "player", "rev-sco", "Craig Spence", &sco).await;
    let e1 = review::approve_create(&pool, q1, "cli", None)
        .await
        .unwrap();
    let c1: Option<Uuid> = sqlx::query_scalar("SELECT country_id FROM core.entity WHERE id=$1")
        .bind(e1)
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(c1, Some(sct), "SCO -> GB-SCT");

    let neutral = IdentityContext {
        country_code: Some("XX".into()),
        ..Default::default()
    };
    let q2 = pending_person(
        &pool,
        source_id,
        "manager",
        "rev-xx",
        "Ross Donaldson",
        &neutral,
    )
    .await;
    let e2 = review::approve_create(&pool, q2, "cli", None)
        .await
        .unwrap();
    let c2: Option<Uuid> = sqlx::query_scalar("SELECT country_id FROM core.entity WHERE id=$1")
        .bind(e2)
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(c2, None, "a semleges kód nem ország");
}
