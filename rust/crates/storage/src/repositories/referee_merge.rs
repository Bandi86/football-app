//! Játékvezető-entitás merge: azonos kontextusú (ország) duplikált
//! `referee` entitások összevonása a túlélőbe.
//!
//! A csapat-merge (`identity_merge`) ellentéte: nincs `core.team` sor és nincs
//! meccs-oldali home/away hivatkozás; a játékvezető gyermekei:
//! `identity.alias`, `identity.source_entity_ref` és
//! `core.match.referee_entity_id`.
//!
//! A merge tranzakciós: archívum (`ops.entity_merge_archive`, teljes
//! előtte-állapot JSONB-ben) → aliasok átmozgatása (ütköző alias eldobva) →
//! (ha kell) az áldozat kanonikus neve reviewed aliasként a túlélőn →
//! refek és meccsek átmozgatása → az áldozat entitás `merged_into_id`
//! megjelölése → `ops.audit_event` (`referee_merge`).
//!
//! Őrök: azonos kind (`referee`), egyik entitás sem merge-ölt (kivéve: az
//! áldozat már pontosan a túlélőbe merge-ölt → idempotens `AlreadyMerged`,
//! nulla írás), azonos ország-kontextus, és eltérő név csak bizonyítékkal
//! (`--via-alias`, pl. webes ellenőrzés) mehet.

use anyhow::{Context, Result, bail};
use sqlx::PgPool;
use uuid::Uuid;

#[derive(Debug, Clone)]
pub struct RefereeMergePreview {
    pub survivor_entity_id: Uuid,
    pub duplicate_entity_id: Uuid,
    pub survivor_name: String,
    pub duplicate_name: String,
    pub already_merged: bool,
    pub matches_moved: i64,
    pub aliases: i64,
    pub aliases_conflict: i64,
    pub refs: i64,
    /// Igaz, ha a merge után a túlélőn lesz reviewed alias az áldozat
    /// kanonikus nevére (vagy átmozgatott alias adja, vagy új sor készül).
    pub alias_covered: bool,
    /// Igaz, ha a merge új alias-sort ír a túlélőn (az áldozat nevére).
    pub alias_to_create: bool,
    pub alias_evidence_required: bool,
    pub survivor_country_code: Option<String>,
    pub duplicate_country_code: Option<String>,
}

#[derive(Debug, Clone)]
pub struct RefereeMergeReport {
    pub matches_moved: u64,
    pub aliases_moved: u64,
    pub aliases_dropped: u64,
    pub alias_created: bool,
    pub alias_created_id: Option<Uuid>,
    pub refs_moved: u64,
    pub archive_id: Uuid,
}

#[derive(Debug, Clone)]
pub enum RefereeMergeOutcome {
    Merged(RefereeMergeReport),
    AlreadyMerged,
}

struct EntityRow {
    id: Uuid,
    canonical_name: String,
    kind: String,
    merged_into_id: Option<Uuid>,
    country_id: Option<Uuid>,
    country_code: Option<String>,
}

struct Pair {
    survivor: EntityRow,
    duplicate: EntityRow,
    already_merged: bool,
    /// A DB `identity.fold_name` szerinti név-egyezés (ugyanaz a szabály,
    /// mint az alias-indexé és a referee-canonical csoportosításé).
    same_folded_name: bool,
}

async fn load_entity(conn: &mut sqlx::PgConnection, entity_id: Uuid) -> Result<EntityRow> {
    let row: (
        Uuid,
        String,
        String,
        Option<Uuid>,
        Option<Uuid>,
        Option<String>,
    ) = sqlx::query_as(
        "SELECT e.id, e.canonical_name, e.kind, e.merged_into_id, e.country_id, c.code
         FROM core.entity e
         LEFT JOIN core.country c ON c.id = e.country_id
         WHERE e.id = $1",
    )
    .bind(entity_id)
    .fetch_optional(&mut *conn)
    .await
    .context("referee entitás lekérés")?
    .with_context(|| format!("nincs entitás: {entity_id}"))?;
    Ok(EntityRow {
        id: row.0,
        canonical_name: row.1,
        kind: row.2,
        merged_into_id: row.3,
        country_id: row.4,
        country_code: row.5,
    })
}

/// Páros betöltése és őrök: azonos kind, nem merge-ölt (kivéve az idempotens
/// „már a túlélőbe merge-ölt” esetet), azonos ország-kontextus.
async fn load_pair(
    conn: &mut sqlx::PgConnection,
    survivor_entity: Uuid,
    duplicate_entity: Uuid,
) -> Result<Pair> {
    if survivor_entity == duplicate_entity {
        bail!("a túlélő és az áldozat entitás azonos");
    }
    let survivor = load_entity(&mut *conn, survivor_entity).await?;
    let duplicate = load_entity(&mut *conn, duplicate_entity).await?;

    if survivor.kind != "referee" || duplicate.kind != "referee" {
        bail!(
            "a merge csak referee kind-ra megy (túlélő: {}, áldozat: {})",
            survivor.kind,
            duplicate.kind
        );
    }
    if survivor.merged_into_id.is_some() {
        bail!("a túlélő entitás már merge-ölt: {survivor_entity}");
    }
    let same_folded_name: bool =
        sqlx::query_scalar("SELECT identity.fold_name($1) = identity.fold_name($2)")
            .bind(&survivor.canonical_name)
            .bind(&duplicate.canonical_name)
            .fetch_one(&mut *conn)
            .await
            .context("név-egyezés ellenőrzése")?;
    if duplicate.merged_into_id.is_some() {
        if duplicate.merged_into_id == Some(survivor_entity) {
            return Ok(Pair {
                survivor,
                duplicate,
                already_merged: true,
                same_folded_name,
            });
        }
        bail!("a beolvadó entitás már más entitásba merge-ölt: {duplicate_entity}");
    }
    if survivor.country_id != duplicate.country_id {
        bail!(
            "eltérő kontextus (ország): {:?} vs {:?}",
            survivor.country_code,
            duplicate.country_code
        );
    }
    Ok(Pair {
        survivor,
        duplicate,
        already_merged: false,
        same_folded_name,
    })
}

/// A név-szabály: fold-olva azonos név bizonyíték nélkül merge-elhető;
/// eltérő névhez kötelező a bizonyíték (az áldozat neve reviewed alias
/// lesz a túlélőn). Visszaadja, kell-e alias-sor.
fn check_names(
    same_folded_name: bool,
    survivor_name: &str,
    duplicate_name: &str,
    evidence: Option<&str>,
) -> Result<bool> {
    match evidence {
        Some(e) if e.trim().is_empty() => {
            bail!("alias-variáns merge-hez kötelező a bizonyíték (pl. webes ellenőrzés)")
        }
        None if !same_folded_name => bail!(
            "eltérő név ({} vs {}): a merge csak azonos nevű duplikátumra megy, \
             vagy --via-alias bizonyítékkal (az áldozat neve reviewed alias lesz)",
            survivor_name,
            duplicate_name
        ),
        Some(_) => Ok(true),
        None => Ok(false),
    }
}

async fn count_aliases_conflict(
    conn: &mut sqlx::PgConnection,
    survivor_entity: Uuid,
    duplicate_entity: Uuid,
) -> Result<i64> {
    sqlx::query_scalar(
        "SELECT count(*) FROM identity.alias a
          WHERE a.entity_id = $2
            AND EXISTS (SELECT 1 FROM identity.alias s
                         WHERE s.entity_id = $1 AND s.alias = a.alias AND s.lang = a.lang
                           AND s.country_code IS NOT DISTINCT FROM a.country_code
                           AND s.gender IS NOT DISTINCT FROM a.gender
                           AND s.age_group IS NOT DISTINCT FROM a.age_group
                           AND s.branch IS NOT DISTINCT FROM a.branch)",
    )
    .bind(survivor_entity)
    .bind(duplicate_entity)
    .fetch_one(&mut *conn)
    .await
    .context("ütköző aliasok számlálása")
}

/// Létezik-e a megadott kulcson reviewed alias (a túlélőn vagy – átmozgatás
/// után – az áldozat aliasai között).
async fn alias_covered(conn: &mut sqlx::PgConnection, pair: &Pair) -> Result<bool> {
    let covered: bool = sqlx::query_scalar(
        "SELECT EXISTS (
            SELECT 1 FROM identity.alias a
             WHERE a.entity_id IN ($1, $2)
               AND a.alias = $3 AND a.lang = 'und'
               AND a.country_code IS NOT DISTINCT FROM $4
               AND a.gender IS NULL AND a.age_group IS NULL AND a.branch IS NULL
         )",
    )
    .bind(pair.survivor.id)
    .bind(pair.duplicate.id)
    .bind(&pair.duplicate.canonical_name)
    .bind(&pair.survivor.country_code)
    .fetch_one(&mut *conn)
    .await
    .context("alias-lefedettség ellenőrzése")?;
    Ok(covered)
}

/// Száraz előnézet (írás nélkül); a guardok itt is lefutnak, hogy a dry-run
/// őszinte legyen.
pub async fn referee_merge_preview(
    pool: &PgPool,
    survivor_entity: Uuid,
    duplicate_entity: Uuid,
    alias_evidence: Option<&str>,
) -> Result<RefereeMergePreview> {
    let mut conn = pool.acquire().await.context("adatbázis-kapcsolat")?;
    let pair = load_pair(&mut conn, survivor_entity, duplicate_entity).await?;
    if pair.already_merged {
        return Ok(RefereeMergePreview {
            survivor_entity_id: survivor_entity,
            duplicate_entity_id: duplicate_entity,
            survivor_name: pair.survivor.canonical_name,
            duplicate_name: pair.duplicate.canonical_name,
            already_merged: true,
            matches_moved: 0,
            aliases: 0,
            aliases_conflict: 0,
            refs: 0,
            alias_covered: true,
            alias_to_create: false,
            alias_evidence_required: false,
            survivor_country_code: pair.survivor.country_code,
            duplicate_country_code: pair.duplicate.country_code,
        });
    }

    let same_name = pair.same_folded_name;
    let need_alias = check_names(
        pair.same_folded_name,
        &pair.survivor.canonical_name,
        &pair.duplicate.canonical_name,
        alias_evidence,
    )?;
    let matches_moved: i64 =
        sqlx::query_scalar("SELECT count(*) FROM core.match WHERE referee_entity_id = $1")
            .bind(duplicate_entity)
            .fetch_one(&mut *conn)
            .await
            .context("áldozat meccseinek számlálása")?;
    let aliases: i64 =
        sqlx::query_scalar("SELECT count(*) FROM identity.alias WHERE entity_id = $1")
            .bind(duplicate_entity)
            .fetch_one(&mut *conn)
            .await
            .context("áldozat aliasainak számlálása")?;
    let aliases_conflict =
        count_aliases_conflict(&mut conn, survivor_entity, duplicate_entity).await?;
    let refs: i64 =
        sqlx::query_scalar("SELECT count(*) FROM identity.source_entity_ref WHERE entity_id = $1")
            .bind(duplicate_entity)
            .fetch_one(&mut *conn)
            .await
            .context("áldozat refjeinek számlálása")?;
    let covered = alias_covered(&mut conn, &pair).await?;

    Ok(RefereeMergePreview {
        survivor_entity_id: survivor_entity,
        duplicate_entity_id: duplicate_entity,
        survivor_name: pair.survivor.canonical_name,
        duplicate_name: pair.duplicate.canonical_name,
        already_merged: false,
        matches_moved,
        aliases,
        aliases_conflict,
        refs,
        alias_covered: covered,
        alias_to_create: need_alias && !covered,
        alias_evidence_required: !same_name,
        survivor_country_code: pair.survivor.country_code,
        duplicate_country_code: pair.duplicate.country_code,
    })
}

/// A duplikált játékvezető-entitás összevonása a túlélőbe (tranzakció).
pub async fn merge_referee(
    pool: &PgPool,
    survivor_entity: Uuid,
    duplicate_entity: Uuid,
    note: &str,
    alias_evidence: Option<&str>,
) -> Result<RefereeMergeOutcome> {
    let mut tx = pool.begin().await.context("tranzakció indítása")?;
    let pair = load_pair(&mut tx, survivor_entity, duplicate_entity).await?;
    if pair.already_merged {
        return Ok(RefereeMergeOutcome::AlreadyMerged);
    }
    let need_alias = check_names(
        pair.same_folded_name,
        &pair.survivor.canonical_name,
        &pair.duplicate.canonical_name,
        alias_evidence,
    )?;
    let archive_note = match alias_evidence {
        Some(evidence) => format!("{note} — bizonyíték: {evidence}"),
        None => note.to_string(),
    };

    // 1. Archívum: a teljes előtte-állapot (visszaállítási út).
    let archive_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO ops.entity_merge_archive
         (id, merged_at, survivor_entity_id, duplicate_entity_id, note, payload)
         VALUES ($1, now(), $2, $3, $4, jsonb_build_object(
            'kind', 'referee',
            'entity',          (SELECT to_jsonb(e) FROM core.entity e WHERE e.id = $3),
            'aliases',         (SELECT COALESCE(jsonb_agg(to_jsonb(a)), '[]'::jsonb)
                                  FROM identity.alias a WHERE a.entity_id = $3),
            'refs',            (SELECT COALESCE(jsonb_agg(to_jsonb(r)), '[]'::jsonb)
                                  FROM identity.source_entity_ref r WHERE r.entity_id = $3),
            'match_ids',       (SELECT COALESCE(jsonb_agg(m.id ORDER BY m.id), '[]'::jsonb)
                                  FROM core.match m WHERE m.referee_entity_id = $3),
            'survivor_entity', (SELECT to_jsonb(e) FROM core.entity e WHERE e.id = $2)
         ))",
    )
    .bind(archive_id)
    .bind(survivor_entity)
    .bind(duplicate_entity)
    .bind(&archive_note)
    .execute(&mut *tx)
    .await
    .context("entitás-merge archívum")?;

    // 2. Aliasok: ütköző (azonos kulcsú) alias eldobása, a többi átmozgatása.
    let aliases_dropped = sqlx::query(
        "DELETE FROM identity.alias a
          WHERE a.entity_id = $2
            AND EXISTS (SELECT 1 FROM identity.alias s
                         WHERE s.entity_id = $1 AND s.alias = a.alias AND s.lang = a.lang
                           AND s.country_code IS NOT DISTINCT FROM a.country_code
                           AND s.gender IS NOT DISTINCT FROM a.gender
                           AND s.age_group IS NOT DISTINCT FROM a.age_group
                           AND s.branch IS NOT DISTINCT FROM a.branch)",
    )
    .bind(survivor_entity)
    .bind(duplicate_entity)
    .execute(&mut *tx)
    .await?
    .rows_affected();
    let aliases_moved =
        sqlx::query("UPDATE identity.alias SET entity_id = $1 WHERE entity_id = $2")
            .bind(survivor_entity)
            .bind(duplicate_entity)
            .execute(&mut *tx)
            .await?
            .rows_affected();

    // 3. Ha az áldozat kanonikus nevére még nincs alias a túlélőn, reviewed
    //    aliasként rögzítjük (a linker a későbbi beírás-variánst ugyanerre az
    //    entitásra oldja).
    let mut alias_created_id: Option<Uuid> = None;
    if need_alias {
        alias_created_id = sqlx::query_scalar(
            "INSERT INTO identity.alias
             (id, entity_id, alias, lang, country_code, status, method, reviewed_by, reviewed_at)
             VALUES ($1, $2, $3, 'und', $4, 'reviewed', 'manual_review', 'cli', now())
             ON CONFLICT (entity_id, alias, lang, country_code, gender, age_group, branch)
             DO NOTHING
             RETURNING id",
        )
        .bind(Uuid::now_v7())
        .bind(survivor_entity)
        .bind(&pair.duplicate.canonical_name)
        .bind(&pair.survivor.country_code)
        .fetch_optional(&mut *tx)
        .await
        .context("reviewed alias rögzítése (referee merge)")?;
    }

    // 4. Forrás-refek átmozgatása (nincs FK; a linker kulcsa).
    let refs_moved =
        sqlx::query("UPDATE identity.source_entity_ref SET entity_id = $1 WHERE entity_id = $2")
            .bind(survivor_entity)
            .bind(duplicate_entity)
            .execute(&mut *tx)
            .await?
            .rows_affected();

    // 5. Meccsek átmozgatása (a játékvezető hivatkozás a core.match-en él).
    let matches_moved =
        sqlx::query("UPDATE core.match SET referee_entity_id = $1 WHERE referee_entity_id = $2")
            .bind(survivor_entity)
            .bind(duplicate_entity)
            .execute(&mut *tx)
            .await?
            .rows_affected();

    // 6. Az áldozat entitás lenyomat-megjelölése.
    sqlx::query("UPDATE core.entity SET merged_into_id = $1 WHERE id = $2")
        .bind(survivor_entity)
        .bind(duplicate_entity)
        .execute(&mut *tx)
        .await?;

    // 7. Audit.
    sqlx::query(
        "INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
         VALUES ($1, 'cli', 'referee_merge', 'referee', $2, $3)",
    )
    .bind(Uuid::now_v7())
    .bind(survivor_entity)
    .bind(serde_json::json!({
        "duplicate_entity_id": duplicate_entity,
        "duplicate_name": pair.duplicate.canonical_name,
        "survivor_name": pair.survivor.canonical_name,
        "note": note,
        "alias_evidence": alias_evidence,
        "archive_id": archive_id,
        "matches_moved": matches_moved,
        "aliases_moved": aliases_moved,
        "aliases_dropped": aliases_dropped,
        "alias_created_id": alias_created_id,
        "refs_moved": refs_moved,
    }))
    .execute(&mut *tx)
    .await?;

    tx.commit().await.context("tranzakció commit")?;
    let _ = crate::repositories::integrity::mark_integrity_cache_stale(pool).await;

    Ok(RefereeMergeOutcome::Merged(RefereeMergeReport {
        matches_moved,
        aliases_moved,
        aliases_dropped,
        alias_created: alias_created_id.is_some(),
        alias_created_id,
        refs_moved,
        archive_id,
    }))
}
