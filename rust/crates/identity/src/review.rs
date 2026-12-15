//! Review-életciklus: kézi jóváhagyás és elutasítás, tranzakcióban, auditálva.
//!
//! `approve`: a pending review-sort egy kanonikus entitáshoz köti — egy
//! tranzakcióban aktív `manual_review` ref-et ír, a jóváhagyott nevet reviewed
//! aliasként rögzíti (mint `approve_create`), a sort `approved`-ra zárja és
//! append-only audit-eseményt rögzít. `reject`: a sort `rejected`-re zárja
//! (végleges), jegyzettel és audit-tal. Mindkét döntés csak `pending` soron
//! lehetséges; a döntés után ugyanarra a párra új resolve új pending sort nyit.
//!
//! Dokumentált korlát: forrás nélküli (source_id = NULL) review-sor nem
//! hagyható jóvá, mert a kézi ref kulcsához kell a forrás — ilyenkor
//! `InvalidInput` (fail-closed). A jegyzet nélküli elutasítás szintén
//! `InvalidInput` („A jegyzet nem lehet üres.”).

use football_domain::identity::{IdentityContext, alias_country_code, context_matches, fold_name};
use football_storage::repositories::identity as repo;
use serde_json::json;
use sqlx::PgPool;
use uuid::Uuid;

use crate::error::IdentityError;

fn db_err(e: anyhow::Error) -> IdentityError {
    // A `{:#}` alternate form megőrzi a sqlx gyökérokot is a hibaláncban.
    IdentityError::Db(format!("{e:#}"))
}

/// A queue-sor jsonb kontextusa domain kontextus-típussá (a linker ugyanazt
/// a mezőkészletet írja); hiányzó/null mező → None.
fn context_from_json(v: &serde_json::Value) -> IdentityContext {
    let field = |k: &str| v.get(k).and_then(|x| x.as_str()).map(String::from);
    IdentityContext {
        country_code: field("country_code"),
        gender: field("gender"),
        age_group: field("age_group"),
        branch: field("branch"),
    }
}

/// Személyfajta országának azonosítója a review-sor kontextusából (S2xx).
///
/// A kód kanonikalizálódik (`ENG` → `GB-ENG`, `SCO` → `GB-SCT`, ISO3 → ISO2),
/// a semleges kód (XX/INT/UNK/ZZ/üres) ország nélkül marad. Ismeretlen kódnál
/// nincs új `core.country` sor: a hiány NULL (AGENTS.md: nincs találgatás).
async fn person_country_id<'e, E>(
    executor: E,
    ctx: &IdentityContext,
) -> Result<Option<Uuid>, IdentityError>
where
    E: sqlx::Executor<'e, Database = sqlx::Postgres>,
{
    let Some(code) = alias_country_code(ctx.country_code.as_deref()) else {
        return Ok(None);
    };
    sqlx::query_scalar::<_, Uuid>("SELECT id FROM core.country WHERE code = $1")
        .bind(&code)
        .fetch_optional(executor)
        .await
        .map_err(|e| IdentityError::Db(e.to_string()))
}

/// A review-sor kontextusa a csapatnévből levezethető jelölőkkel (S266).
///
/// Ugyanaz a levezetés, mint a linkerben és az approve-create-ban: a név
/// `U17/U19/U20/U21` jelölője `age_group=youth` (és `branch=youth`), a női
/// jelölő `women` branch. Enélkül egy régi, senior kontextussal tárolt sor nem
/// tudna ifjúsági entitáshoz kapcsolódni (`ContextConflict`).
fn name_derived_context(
    entity_kind: &str,
    proposed_name: &str,
    base: &IdentityContext,
) -> IdentityContext {
    if entity_kind == "team" {
        football_domain::identity::merge_name_markers(proposed_name, base).0
    } else {
        base.clone()
    }
}

/// A jóváhagyott név rögzítése reviewed aliasként (`identity.alias`).
///
/// Ugyanaz a szabály, mint az approve-create-nál: semleges `und` nyelv, a
/// kontextus országa kanonikus ISO2-kód (semleges kódnál NULL), a többi
/// kontextus-mező a sorból. Ütközésnél nincs változás (idempotens), ezért a
/// parancs ismételt futása nem hoz létre második aliast.
///
/// Visszatérés: `(alias_id, inserted)`. `inserted = false` esetén a sor már
/// létezett (`ON CONFLICT DO NOTHING`), és a meglévő sor id-ját adjuk vissza —
/// így az audit mindig a tényleges alias-sorra mutat.
async fn insert_reviewed_alias(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    entity_id: Uuid,
    name: &str,
    ctx: &IdentityContext,
    decided_by: &str,
) -> Result<(Uuid, bool), IdentityError> {
    let country_code = alias_country_code(ctx.country_code.as_deref());
    let inserted: Option<Uuid> = sqlx::query_scalar(
        "INSERT INTO identity.alias
         (id, entity_id, alias, lang, country_code, gender, age_group, branch,
          status, method, reviewed_by, reviewed_at)
         VALUES ($1,$2,$3,'und',$4,$5,$6,$7,'reviewed','manual_review',$8,now())
         ON CONFLICT (entity_id, alias, lang, country_code, gender, age_group, branch)
         DO NOTHING
         RETURNING id",
    )
    .bind(Uuid::now_v7())
    .bind(entity_id)
    .bind(name)
    .bind(&country_code)
    .bind(&ctx.gender)
    .bind(&ctx.age_group)
    .bind(&ctx.branch)
    .bind(decided_by)
    .fetch_optional(&mut **tx)
    .await
    .map_err(|e| IdentityError::Db(e.to_string()))?;
    if let Some(id) = inserted {
        return Ok((id, true));
    }
    // Ütközés: a meglévő sor id-ját adjuk vissza (a kulcs NULLS NOT DISTINCT).
    let existing: Option<Uuid> = sqlx::query_scalar(
        "SELECT id FROM identity.alias
          WHERE entity_id = $1 AND alias = $2 AND lang = 'und'
            AND country_code IS NOT DISTINCT FROM $3
            AND gender IS NOT DISTINCT FROM $4
            AND age_group IS NOT DISTINCT FROM $5
            AND branch IS NOT DISTINCT FROM $6",
    )
    .bind(entity_id)
    .bind(name)
    .bind(&country_code)
    .bind(&ctx.gender)
    .bind(&ctx.age_group)
    .bind(&ctx.branch)
    .fetch_optional(&mut **tx)
    .await
    .map_err(|e| IdentityError::Db(e.to_string()))?;
    existing
        .map(|id| (id, false))
        .ok_or_else(|| IdentityError::Db("az alias-sor ütközött, de nem található".into()))
}

/// Review-sor betöltése döntéshez: nincs → NotFound, nem pending →
/// AlreadyDecided.
async fn load_pending(pool: &PgPool, queue_id: Uuid) -> Result<repo::ReviewRow, IdentityError> {
    let row = repo::get_review(pool, queue_id)
        .await
        .map_err(db_err)?
        .ok_or(IdentityError::NotFound)?;
    if row.status != "pending" {
        return Err(IdentityError::AlreadyDecided);
    }
    Ok(row)
}

/// Pending review-sor jóváhagyása: a forrás-entitás a megadott kanonikus
/// entitáshoz kötődik. Ellenőrzések: létező entitás (InvalidEntity), egyező
/// kontextus (ContextConflict, csak mindkét oldalon jelen lévő mezőnél).
/// Egy tranzakció: kézi ref + approved döntés + audit; ha a döntés 0 sort
/// érint (közben eldőlt), AlreadyDecided és rollback.
pub async fn approve(
    pool: &PgPool,
    queue_id: Uuid,
    entity_id: Uuid,
    decided_by: &str,
    note: Option<&str>,
) -> Result<(), IdentityError> {
    let row = load_pending(pool, queue_id).await?;

    if !repo::entity_exists(pool, entity_id).await.map_err(db_err)? {
        return Err(IdentityError::InvalidEntity);
    }
    let kind = repo::entity_kind(pool, entity_id)
        .await
        .map_err(db_err)?
        .ok_or(IdentityError::InvalidEntity)?;
    if kind != row.entity_kind {
        return Err(IdentityError::KindMismatch(format!(
            "a választott entitás kind-ja '{kind}', a review-sor elvárt kind-ja '{expected}'",
            expected = row.entity_kind
        )));
    }
    // A névből levezetett kontextus (U17 → youth, „W” → female) mind a
    // kontextus-ellenőrzéshez, mind az alias-sorhoz kell.
    let queue_ctx = name_derived_context(
        &row.entity_kind,
        &row.proposed_name,
        &context_from_json(&row.context),
    );
    let entity_ctx = repo::entity_context(pool, entity_id)
        .await
        .map_err(db_err)?;
    if entity_ctx.is_some_and(|ctx| !context_matches(&ctx, &queue_ctx)) {
        return Err(IdentityError::ContextConflict);
    }
    // Forrás nélküli sorhoz nincs kézi ref kulcs (lásd a modul dokumentációt).
    let source_id = row.source_id.ok_or(IdentityError::InvalidInput(
        "A review-sorhoz nem tartozik forrás, kézi döntés nem lehetséges.".into(),
    ))?;

    let mut tx = pool
        .begin()
        .await
        .map_err(|e| IdentityError::Db(e.to_string()))?;
    repo::insert_manual_ref(
        &mut *tx,
        source_id,
        &row.entity_kind,
        &row.source_entity_id,
        entity_id,
    )
    .await
    .map_err(db_err)?;
    // A jóváhagyott név reviewed aliasként is rögzül (mint az approve-create):
    // így a későbbi írásmód-variáns („Epinal” / „Épinal”) exact feloldást kap,
    // és nem kell külön segéd-SQL-lel pótolni a hiányzó alias-sort.
    let (alias_id, alias_inserted) = insert_reviewed_alias(
        &mut tx,
        entity_id,
        &row.proposed_name,
        &queue_ctx,
        decided_by,
    )
    .await?;
    let decided = repo::decide_review(&mut *tx, queue_id, "approved", decided_by, note)
        .await
        .map_err(db_err)?;
    if decided == 0 {
        // Közben eldőlt: a tx dropja rollbackel, a ref és az alias sem marad meg.
        return Err(IdentityError::AlreadyDecided);
    }
    repo::record_identity_decision(
        &mut *tx,
        decided_by,
        "identity_approve",
        queue_id,
        json!({
            "queue_id": queue_id,
            "entity_id": entity_id,
            "ok": row.reason,
            "note": note,
            // Az approve reviewed aliast is ír; az audit az alias tényét és a
            // tényleges alias-sor id-ját is rögzíti (visszakövetés).
            "alias_id": alias_id,
            "alias": row.proposed_name,
            "alias_status": "reviewed",
            "alias_inserted": alias_inserted,
            "alias_context": {
                "country_code": alias_country_code(queue_ctx.country_code.as_deref()),
                "gender": queue_ctx.gender,
                "age_group": queue_ctx.age_group,
                "branch": queue_ctx.branch,
            },
        }),
    )
    .await
    .map_err(db_err)?;
    tx.commit()
        .await
        .map_err(|e| IdentityError::Db(e.to_string()))?;
    Ok(())
}

/// Pending review-sor jóváhagyása ÚJ kanonikus entitással (élő forrás
/// bootstrap): kind-tudatos létrehozás — `team` → `core.entity` +
/// `core.team` (ország a sor kontextusából), más kind → csak `core.entity`
/// —, majd a meglévő approve-lánc (kézi ref + döntés + audit) egy
/// tranzakcióban. Visszaadja az új entitás azonosítóját.
pub async fn approve_create(
    pool: &PgPool,
    queue_id: Uuid,
    decided_by: &str,
    note: Option<&str>,
) -> Result<Uuid, IdentityError> {
    approve_create_with(pool, queue_id, decided_by, note, false).await
}

/// Mint `approve_create`, de `allow_missing_country` esetén az ország nélküli
/// kontextusú csapat **NULL országgal** jön létre (őszinte hiány, nem találgatás).
pub async fn approve_create_with(
    pool: &PgPool,
    queue_id: Uuid,
    decided_by: &str,
    note: Option<&str>,
    allow_missing_country: bool,
) -> Result<Uuid, IdentityError> {
    let row = load_pending(pool, queue_id).await?;
    let source_id = row.source_id.ok_or(IdentityError::InvalidInput(
        "A review-sorhoz nem tartozik forrás, kézi döntés nem lehetséges.".into(),
    ))?;
    let mut tx = pool
        .begin()
        .await
        .map_err(|e| IdentityError::Db(e.to_string()))?;

    // Ha már létezik pontosan egy azonos normalizált nevű, kontextus-egyező
    // csapat-entitás, azt használjuk új entitás létrehozása helyett. Enélkül
    // a párhuzamos v1 review-sorok (két v1 team id, ugyanaz a név) duplikált
    // entitásokat hoznának létre (Hansa Rostock, Magdeburg stb.).
    //
    // S41: a kontextust a csapatnév jelölőivel egészítjük ki (U17 → youth,
    // „W”/„Women” → female). A névből levezetett érték nyer a payload
    // kontextusával szemben, mert a forrás neve hordozza a jelölőt; enélkül
    // egy hiányos kontextusú review-sor a senior csapatot hasznosítaná újra
    // egy U17-es válogatott kódjára. Az ellentmondásokat auditáljuk.
    // S2xx: a kontextus MINDEN fajtánál felépül. A személyfajták (referee,
    // player, manager) országa ebből kerül a `core.entity.country_id`-re; a
    // korábbi csapat-only ág miatt ezek mindig NULL országot kaptak. A
    // névjelölő-kiegészítés (U17/W → youth/female) csak csapatnál értelmezett.
    let base = context_from_json(&row.context);
    let mut context_adjustments: Vec<String> = Vec::new();
    let ctx = if row.entity_kind == "team" {
        let (ctx, adjustments) =
            football_domain::identity::merge_name_markers(&row.proposed_name, &base);
        context_adjustments = adjustments;
        ctx
    } else {
        base
    };
    // Meglévő entitás hasznosítása: a csapat-ág változatlan (context_matches).
    // A személyfajtáknál (referee, player, manager) szigorú a kontextus: csak
    // akkor van hasznosítás, ha a review-sor és a meglévő entitás országa is
    // valódi (kanonikus, nem semleges) kód, és a kettő egyezik. Ország nélküli
    // (NULL) vagy semleges (XX/INT/UNK/ZZ) országú sor/entitás nem jelölt,
    // így nem von össze két külön embert.
    let mut existing_entity: Option<Uuid> = None;
    if row.entity_kind == "team" {
        let folded = fold_name(&row.proposed_name);
        let entities = repo::team_entities_by_normalized_name(pool, &folded)
            .await
            .map_err(db_err)?;
        let hits: Vec<_> = entities
            .iter()
            .filter(|e| context_matches(&ctx, &e.context()))
            .collect();
        if hits.len() == 1 {
            existing_entity = Some(hits[0].entity_id);
        }
    } else if matches!(row.entity_kind.as_str(), "referee" | "player" | "manager")
        && let Some(ctx_country) = alias_country_code(ctx.country_code.as_deref())
    {
        let folded = fold_name(&row.proposed_name);
        let entities = repo::entities_by_normalized_name(pool, &row.entity_kind, &folded)
            .await
            .map_err(db_err)?;
        let hits: Vec<_> = entities
            .iter()
            .filter(|e| {
                alias_country_code(e.country_code.as_deref()).as_deref()
                    == Some(ctx_country.as_str())
                    && context_matches(&ctx, &e.context())
            })
            .collect();
        if hits.len() == 1 {
            existing_entity = Some(hits[0].entity_id);
        }
    }
    let entity_id = existing_entity.unwrap_or_else(Uuid::now_v7);

    if existing_entity.is_none() {
        // S102/S2xx: személyfajtáknál a review kontextusában lévő, ismert
        // országot rögzítjük. Ismeretlen kódnál nem találunk ki új országot:
        // NULL. (A csapat-ág country-ja továbbra is a core.team soron él.)
        let entity_country_id: Option<Uuid> = if row.entity_kind == "team" {
            None
        } else {
            person_country_id(&mut *tx, &ctx).await?
        };
        sqlx::query(
            "INSERT INTO core.entity (id, kind, canonical_name, country_id)
             VALUES ($1,$2,$3,$4)",
        )
        .bind(entity_id)
        .bind(&row.entity_kind)
        .bind(&row.proposed_name)
        .bind(entity_country_id)
        .execute(&mut *tx)
        .await
        .map_err(|e| IdentityError::Db(e.to_string()))?;
    }

    if row.entity_kind == "team" {
        // S119: a core.team sort MINDIG biztosítani kell — akkor is, ha az
        // entitás már létezik (csonka entitás: van core.entity, nincs core.team).
        // Régen csak `existing_entity.is_none()` esetén jött létre, ezért a
        // meccs FK-ja (match_home_team_id_fkey) lógva maradt és a job bukott.
        let country_id: Option<Uuid> = match ctx.country_code.as_deref() {
            Some(country_code) => {
                // Ismeretlen országkódnál az entitás-létrehozás pótolja a
                // kanonikus sort (a megjelenítési név később finomítható).
                match sqlx::query_scalar("SELECT id FROM core.country WHERE code=$1")
                    .bind(country_code)
                    .fetch_optional(&mut *tx)
                    .await
                    .map_err(|e| IdentityError::Db(e.to_string()))?
                {
                    Some(id) => Some(id),
                    None => Some(
                        sqlx::query_scalar(
                            "INSERT INTO core.country (id, code, name)
                             VALUES ($1,$2,$2) RETURNING id",
                        )
                        .bind(Uuid::now_v7())
                        .bind(country_code)
                        .fetch_one(&mut *tx)
                        .await
                        .map_err(|e| IdentityError::Db(e.to_string()))?,
                    ),
                }
            }
            None if allow_missing_country => None,
            None => {
                return Err(IdentityError::InvalidInput(
                    "a review-sor kontextusában nincs ország; a csapat nem hozható létre".into(),
                ));
            }
        };
        sqlx::query(
            "INSERT INTO core.team
             (id, entity_id, country_id, name, gender, age_group, branch)
             VALUES ($1,$1,$2,$3,$4,$5,$6)
             -- S119: az entity_id UNIQUE (team_entity_id_key); az entitás
             -- már létezhet egy másik forrásnapból, ezért az approve-nak
             -- idempotensnek kell lennie (create-on-miss újrapróbálás).
             ON CONFLICT (entity_id) DO UPDATE SET
               name = EXCLUDED.name,
               country_id = COALESCE(EXCLUDED.country_id, core.team.country_id)",
        )
        .bind(entity_id)
        .bind(country_id)
        .bind(&row.proposed_name)
        .bind(ctx.gender.as_deref().unwrap_or("male"))
        .bind(ctx.age_group.as_deref().unwrap_or("senior"))
        .bind(ctx.branch.as_deref().unwrap_or("senior"))
        .execute(&mut *tx)
        .await
        .map_err(|e| IdentityError::Db(e.to_string()))?;
    }

    // S1.7: a jóváhagyás a javasolt nevet reviewed aliasként is rögzíti, hogy
    // a későbbi írásmód-variáns ("Epinal" vs "Épinal") exact feloldást kapjon.
    // A `lang` semleges 'und' (a korábbi hamis 'hu' helyett), az ország a
    // kanonikus ISO2-kód, semleges kódnál (XX/INT/UNK/ZZ/üres) NULL. A
    // kontextust minden fajtánál az itt felépített `ctx` adja (csapatnál a
    // névjelölőkkel kiegészítve). Ütközésnél nincs változás (idempotens).
    insert_reviewed_alias(&mut tx, entity_id, &row.proposed_name, &ctx, decided_by).await?;

    repo::insert_manual_ref(
        &mut *tx,
        source_id,
        &row.entity_kind,
        &row.source_entity_id,
        entity_id,
    )
    .await
    .map_err(db_err)?;
    let decided = repo::decide_review(&mut *tx, queue_id, "approved", decided_by, note)
        .await
        .map_err(db_err)?;
    if decided == 0 {
        return Err(IdentityError::AlreadyDecided);
    }
    repo::record_identity_decision(
        &mut *tx,
        decided_by,
        "identity_approve_create",
        queue_id,
        json!({
            "queue_id": queue_id,
            "entity_id": entity_id,
            "ok": row.reason,
            "note": note,
            // S41: a névből levezetett kontextus-javítások (magyar indoklás).
            // Üres tömb, ha a név nem hordozott jelölőt / nem volt ellentmondás.
            "context_adjustments": context_adjustments,
        }),
    )
    .await
    .map_err(db_err)?;
    tx.commit()
        .await
        .map_err(|e| IdentityError::Db(e.to_string()))?;
    Ok(entity_id)
}

/// Az összes pending review-sor jóváhagyása új entitással (élő bootstrap
/// batch). Soronként a `approve_create` fut (külön tranzakció); a hibás sorok
/// kimaradnak és a végén hibalistában térnek vissza.
pub async fn approve_create_pending(
    pool: &PgPool,
    decided_by: &str,
) -> Result<(Vec<(Uuid, Uuid)>, Vec<(Uuid, String)>), IdentityError> {
    approve_create_pending_with(pool, decided_by, false, ApproveCreateFilters::default()).await
}

/// A batch approve-create szűrői. Üres mező = nincs szűrés.
#[derive(Debug, Clone, Copy, Default)]
pub struct ApproveCreateFilters<'a> {
    pub reason: Option<&'a str>,
    pub entity_kind: Option<&'a str>,
    /// Csak a felsorolt review-queue ID-k (opcionális, pontos batch).
    pub ids: Option<&'a [Uuid]>,
}

pub async fn approve_create_pending_with(
    pool: &PgPool,
    decided_by: &str,
    allow_missing_country: bool,
    filters: ApproveCreateFilters<'_>,
) -> Result<(Vec<(Uuid, Uuid)>, Vec<(Uuid, String)>), IdentityError> {
    let rows = repo::list_reviews(pool, Some("pending"))
        .await
        .map_err(db_err)?;
    let rows: Vec<_> = rows
        .into_iter()
        .filter(|row| {
            filters.reason.is_none_or(|value| row.reason == value)
                && filters
                    .entity_kind
                    .is_none_or(|value| row.entity_kind == value)
                && filters.ids.is_none_or(|ids| ids.contains(&row.id))
        })
        .collect();
    let mut approved = Vec::new();
    let mut failed = Vec::new();
    for row in rows {
        match approve_create_with(
            pool,
            row.id,
            decided_by,
            Some("bootstrap batch"),
            allow_missing_country,
        )
        .await
        {
            Ok(entity_id) => approved.push((row.id, entity_id)),
            Err(err) => failed.push((row.id, err.to_string())),
        }
    }
    Ok((approved, failed))
}

/// Pending review-sor elutasítása, kötelező jegyzettel (üres → InvalidInput).
/// Végleges: a rejected sor megmarad, újra nem dönthető (AlreadyDecided).
/// Egy tranzakció: rejected döntés + audit; 0 érintett sor → AlreadyDecided.
pub async fn reject(
    pool: &PgPool,
    queue_id: Uuid,
    decided_by: &str,
    note: &str,
) -> Result<(), IdentityError> {
    if note.trim().is_empty() {
        return Err(IdentityError::InvalidInput(
            "A jegyzet nem lehet üres.".into(),
        ));
    }
    let row = load_pending(pool, queue_id).await?;

    let mut tx = pool
        .begin()
        .await
        .map_err(|e| IdentityError::Db(e.to_string()))?;
    let decided = repo::decide_review(&mut *tx, queue_id, "rejected", decided_by, Some(note))
        .await
        .map_err(db_err)?;
    if decided == 0 {
        return Err(IdentityError::AlreadyDecided);
    }
    repo::record_identity_decision(
        &mut *tx,
        decided_by,
        "identity_reject",
        queue_id,
        json!({"queue_id": queue_id, "ok": row.reason, "note": note}),
    )
    .await
    .map_err(db_err)?;
    tx.commit()
        .await
        .map_err(|e| IdentityError::Db(e.to_string()))?;
    Ok(())
}
