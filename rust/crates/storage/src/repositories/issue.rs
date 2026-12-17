//! Tartós üzemeltetési hiányjelek. A `validation_finding` nyers szabályeredmény,
//! az `issue` futásokon átívelő életciklus: mióta látszik, mikor látták utoljára,
//! megoldva-e. A detector csak `upsert_seen`-tel ír.

use anyhow::{Context, Result, anyhow};
use chrono::{DateTime, NaiveDate, Utc};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use sqlx::{FromRow, PgPool, Postgres, query_builder::QueryBuilder};
use uuid::Uuid;

use football_domain::ops::{IssueCode, IssueSeverity, IssueSource, IssueSubjectKind};

#[derive(Debug, Clone, FromRow, Serialize, Deserialize, utoipa::ToSchema)]
pub struct IssueRow {
    pub id: Uuid,
    pub subject_kind: String,
    pub subject_id: Uuid,
    pub code: String,
    pub severity: String,
    pub detail: Value,
    pub first_seen_at: DateTime<Utc>,
    pub last_seen_at: DateTime<Utc>,
    pub resolved_at: Option<DateTime<Utc>>,
    pub source: String,
    /// Emberi tárgy-név: meccsnél hazai–vendég · verseny · kezdés · státusz,
    /// csapatnál/versenynél a név. Orphan tárgy esetén null.
    pub subject_label: Option<String>,
}

#[derive(Debug, Clone)]
pub enum IssueScope {
    /// A napi lista napja (Europe/Budapest szerint), csak meccs-tárgyú jelek.
    Day(NaiveDate),
    All,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum IssueSort {
    /// Legutóbb látott elöl (alap).
    Recent,
    /// Legrégebben látott elöl.
    Oldest,
    /// Súlyosság szerint (hard → warning → info), azon belül legutóbbi.
    Severity,
}

#[derive(Debug, Clone)]
pub struct IssueFilter {
    pub scope: IssueScope,
    pub timezone: String,
    pub code: Option<IssueCode>,
    pub severity: Option<IssueSeverity>,
    pub open_only: bool,
    /// Szöveges keresés a tárgy nevében (csapat, verseny) és a kódban.
    pub q: Option<String>,
    pub subject_kind: Option<String>,
    pub competition_id: Option<Uuid>,
    pub sort: IssueSort,
}

impl Default for IssueFilter {
    fn default() -> Self {
        Self {
            scope: IssueScope::All,
            timezone: "Europe/Budapest".to_owned(),
            code: None,
            severity: None,
            open_only: false,
            q: None,
            subject_kind: None,
            competition_id: None,
            sort: IssueSort::Recent,
        }
    }
}

const SELECT_AND_JOINS: &str = "SELECT i.id, i.subject_kind, i.subject_id, i.code, i.severity, i.detail,
        i.first_seen_at, i.last_seen_at, i.resolved_at, i.source,
        CASE
          WHEN i.subject_kind = 'match' AND m.id IS NOT NULL THEN
            COALESCE(ht.name, hte.canonical_name, '?')
              || ' – ' || COALESCE(at.name, ate.canonical_name, '?')
              || COALESCE(' · ' || c.name, '')
              || COALESCE(' · ' || to_char(m.kickoff_at AT TIME ZONE 'Europe/Budapest', 'YYYY-MM-DD HH24:MI'), '')
              || COALESCE(' · ' || m.status, '')
          WHEN i.subject_kind = 'team' THEN
            (SELECT COALESCE(t.name, e.canonical_name)
               FROM core.team t JOIN core.entity e ON e.id = t.entity_id
              WHERE t.entity_id = i.subject_id LIMIT 1)
          WHEN i.subject_kind = 'competition' THEN
            COALESCE(
              (SELECT c.name FROM core.competition c WHERE c.entity_id = i.subject_id LIMIT 1),
              (SELECT e.canonical_name FROM core.entity e WHERE e.id = i.subject_id LIMIT 1)
            )
          ELSE NULL
        END AS subject_label
   FROM ops.issue i
   LEFT JOIN core.match m ON i.subject_kind = 'match' AND m.id = i.subject_id
   LEFT JOIN core.team ht ON ht.id = m.home_team_id
   LEFT JOIN core.entity hte ON hte.id = ht.entity_id
   LEFT JOIN core.team at ON at.id = m.away_team_id
   LEFT JOIN core.entity ate ON ate.id = at.entity_id
   LEFT JOIN core.competition c ON c.id = m.competition_id";

pub async fn list(pool: &PgPool, filter: &IssueFilter) -> Result<Vec<IssueRow>> {
    let mut query = QueryBuilder::<Postgres>::new(SELECT_AND_JOINS);
    query.push(" WHERE true");
    if let IssueScope::Day(date) = &filter.scope {
        query.push(" AND i.subject_kind = 'match' AND (m.kickoff_at AT TIME ZONE ");
        query.push_bind(&filter.timezone);
        query.push(")::date = ");
        query.push_bind(date);
    }
    push_common_filters(&mut query, filter);
    if let Some(code) = filter.code {
        query.push(" AND i.code = ").push_bind(code.as_db_str());
    }
    if let Some(severity) = filter.severity {
        query
            .push(" AND i.severity = ")
            .push_bind(severity.as_db_str());
    }
    push_order(&mut query, filter.sort);
    Ok(query.build_query_as::<IssueRow>().fetch_all(pool).await?)
}

/// A közös (kód és súlyosság nélküli) szűrők: a facet-számok is ezekre épülnek.
fn push_common_filters(query: &mut QueryBuilder<'_, Postgres>, filter: &IssueFilter) {
    if filter.open_only {
        query.push(" AND i.resolved_at IS NULL");
    }
    if let Some(kind) = &filter.subject_kind {
        query.push(" AND i.subject_kind = ").push_bind(kind.clone());
    }
    if let Some(competition_id) = filter.competition_id {
        query
            .push(" AND i.subject_kind = 'match' AND m.competition_id = ")
            .push_bind(competition_id);
    }
    if let Some(q) = filter.q.as_deref().map(str::trim).filter(|q| !q.is_empty()) {
        let pattern = format!("%{}%", escape_like(q));
        query.push(
            " AND (COALESCE(ht.name,'') || ' ' || COALESCE(hte.canonical_name,'') || ' ' || COALESCE(at.name,'') || ' ' || COALESCE(ate.canonical_name,'') || ' ' || COALESCE(c.name,'') || ' ' || i.code || ' ' || i.severity) ILIKE ",
        );
        query.push_bind(pattern);
        query.push(" ESCAPE '\\'");
    }
}

fn escape_like(input: &str) -> String {
    input
        .replace('\\', "\\\\")
        .replace('%', "\\%")
        .replace('_', "\\_")
}

fn push_order(query: &mut QueryBuilder<'_, Postgres>, sort: IssueSort) {
    match sort {
        IssueSort::Recent => query.push(" ORDER BY i.last_seen_at DESC, i.id DESC"),
        IssueSort::Oldest => query.push(" ORDER BY i.first_seen_at ASC, i.id ASC"),
        IssueSort::Severity => query.push(
            " ORDER BY CASE i.severity WHEN 'hard' THEN 0 WHEN 'warning' THEN 1 WHEN 'info' THEN 2 ELSE 3 END ASC, i.last_seen_at DESC, i.id DESC",
        ),
    };
}

pub async fn get(pool: &PgPool, id: Uuid) -> Result<Option<IssueRow>> {
    Ok(sqlx::query_as::<_, IssueRow>(
        "SELECT id, subject_kind, subject_id, code, severity, detail,
                first_seen_at, last_seen_at, resolved_at, source,
                NULL::text AS subject_label
           FROM ops.issue WHERE id = $1",
    )
    .bind(id)
    .fetch_optional(pool)
    .await?)
}

#[derive(Debug, Clone)]
pub struct NewIssue {
    pub subject_kind: IssueSubjectKind,
    pub subject_id: Uuid,
    pub code: IssueCode,
    pub severity: IssueSeverity,
    pub source: IssueSource,
    pub detail: Value,
}

/// Ugyanaz a nyitott jel nem duplikálódik: a részleges unique index miatt
/// `first_seen_at` megmarad, a `last_seen_at` és a részlet frissül.
pub async fn upsert_seen(pool: &PgPool, issue: &NewIssue) -> Result<Uuid> {
    let id = Uuid::now_v7();
    let row: Uuid = sqlx::query_scalar(
        "INSERT INTO ops.issue
            (id, subject_kind, subject_id, code, severity, detail, source,
             first_seen_at, last_seen_at)
         VALUES ($1, $2, $3, $4, $5, $6, $7, now(), now())
         ON CONFLICT (subject_kind, subject_id, code, source) WHERE resolved_at IS NULL
         DO UPDATE SET severity = EXCLUDED.severity,
                       detail = EXCLUDED.detail,
                       last_seen_at = now()
         RETURNING id",
    )
    .bind(id)
    .bind(issue.subject_kind.as_db_str())
    .bind(issue.subject_id)
    .bind(issue.code.as_db_str())
    .bind(issue.severity.as_db_str())
    .bind(&issue.detail)
    .bind(issue.source.as_db_str())
    .fetch_one(pool)
    .await?;
    crate::repositories::integrity::mark_integrity_cache_stale(pool).await?;
    Ok(row)
}

/// A jel lezárása; a megoldott sor megmarad az idővonal kedvéért.
/// A hiányjel lezárásának tipizált hibái: a HTTP-réteg ezekből képez státuszt.
#[derive(Debug, thiserror::Error)]
pub enum ResolveIssueError {
    #[error("nincs ilyen hiányjel: {0}")]
    NotFound(Uuid),
    /// Ugyanaz az idempotencia-kulcs más payloadhash-sel vagy másik jelre érkezett.
    #[error("az idempotencia-kulcs más kéréssel volt használva")]
    IdempotencyConflict,
    #[error(transparent)]
    Other(#[from] anyhow::Error),
}

/// Egy hiányjel megoldottnak jelölése: a változás, az audit-esemény és az
/// integritás-cache érvénytelenítése egyetlen tranzakcióban commitol.
pub struct ResolveIssueInput<'a> {
    pub issue_id: Uuid,
    /// Hitelesített tokenből származó actor (soha nem a kliens payloadjából).
    pub actor: &'a str,
    pub reason: &'a str,
    pub idempotency_key: &'a str,
}

#[derive(Debug, Clone)]
pub struct ResolveIssueOutcome {
    pub issue_id: Uuid,
    pub subject_kind: String,
    pub subject_id: Uuid,
    pub code: String,
    pub resolved: bool,
    /// Igaz, ha ez a hívás ténylegesen lezárta a jelet.
    pub changed: bool,
    /// Igaz, ha a jel korábbi lezárás/kérés eredménye, nem történt új írás.
    pub reused: bool,
    pub audit_id: Option<Uuid>,
    pub resolved_at: DateTime<Utc>,
}

fn resolve_payload_hash(issue_id: Uuid, reason: &str) -> String {
    let mut hasher = Sha256::new();
    hasher.update(b"issue_resolve:v1:");
    hasher.update(issue_id.as_bytes());
    hasher.update(b":");
    hasher.update(reason.as_bytes());
    hex::encode(hasher.finalize())
}

#[derive(Debug, FromRow)]
struct PreviousResolveAudit {
    id: Uuid,
    detail: Value,
    created_at: DateTime<Utc>,
}

/// Hiányjel lezárása kötelező indoklással, tranzakcionális audittal és
/// idempotencia-védelemmel. Ugyanaz a kulcs és payload `reused=true`-t ad;
/// ugyanaz a kulcs más payloadhash-sel `IdempotencyConflict` (409).
pub async fn resolve_with_audit(
    pool: &PgPool,
    input: ResolveIssueInput<'_>,
) -> std::result::Result<ResolveIssueOutcome, ResolveIssueError> {
    resolve_with_audit_inner(pool, input)
        .await
        .map_err(|error| match error.downcast::<ResolveIssueError>() {
            Ok(error) => error,
            Err(error) => ResolveIssueError::Other(error),
        })
}

async fn resolve_with_audit_inner(
    pool: &PgPool,
    input: ResolveIssueInput<'_>,
) -> Result<ResolveIssueOutcome> {
    let reason = input.reason.trim();
    let payload_hash = resolve_payload_hash(input.issue_id, reason);
    let issue_id_text = input.issue_id.to_string();

    let mut tx = pool.begin().await.context("tranzakció indítása")?;

    // Az azonos idempotencia-kulcsú kéréseket sorosítja (másik jelre is),
    // így a kulcs-ellenőrzés és a beszúrás között nem csúszhat be párhuzamos írás.
    sqlx::query("SELECT pg_advisory_xact_lock(hashtextextended($1, 0::bigint))")
        .bind(format!("issue_resolve:{}", input.idempotency_key))
        .execute(&mut *tx)
        .await
        .context("idempotencia-zár lekérése")?;

    let previous = sqlx::query_as::<_, PreviousResolveAudit>(
        "SELECT id, detail, created_at
           FROM ops.audit_event
          WHERE action = 'issue_resolved' AND detail->>'idempotency_key' = $1
          ORDER BY created_at DESC, id DESC
          LIMIT 1",
    )
    .bind(input.idempotency_key)
    .fetch_optional(&mut *tx)
    .await
    .context("korábbi idempotens művelet lekérdezése")?;

    if let Some(previous) = previous {
        let stored_hash = previous
            .detail
            .get("payload_hash")
            .and_then(Value::as_str)
            .unwrap_or_default();
        let stored_issue = previous
            .detail
            .get("issue_id")
            .and_then(Value::as_str)
            .unwrap_or_default();
        if stored_hash != payload_hash || stored_issue != issue_id_text {
            return Err(anyhow::Error::new(ResolveIssueError::IdempotencyConflict));
        }
        let row = fetch_issue_for_update(&mut tx, input.issue_id)
            .await?
            .ok_or_else(|| anyhow::Error::new(ResolveIssueError::NotFound(input.issue_id)))?;
        let resolved_at = row.resolved_at.unwrap_or(previous.created_at);
        tx.commit().await.context("idempotens tranzakció zárása")?;
        return Ok(ResolveIssueOutcome {
            issue_id: row.id,
            subject_kind: row.subject_kind,
            subject_id: row.subject_id,
            code: row.code,
            resolved: true,
            changed: false,
            reused: true,
            audit_id: Some(previous.id),
            resolved_at,
        });
    }

    let row = fetch_issue_for_update(&mut tx, input.issue_id)
        .await?
        .ok_or_else(|| anyhow::Error::new(ResolveIssueError::NotFound(input.issue_id)))?;

    // Már megoldott jel: nincs újabb írás és audit, csak a meglévő eredmény.
    if let Some(resolved_at) = row.resolved_at {
        let existing_audit: Option<Uuid> = sqlx::query_scalar(
            "SELECT id FROM ops.audit_event
              WHERE action = 'issue_resolved' AND detail->>'issue_id' = $1
              ORDER BY created_at DESC, id DESC
              LIMIT 1",
        )
        .bind(&issue_id_text)
        .fetch_optional(&mut *tx)
        .await
        .context("korábbi lezárás-audit lekérdezése")?;
        tx.commit().await.context("tranzakció zárása")?;
        return Ok(ResolveIssueOutcome {
            issue_id: row.id,
            subject_kind: row.subject_kind,
            subject_id: row.subject_id,
            code: row.code,
            resolved: true,
            changed: false,
            reused: true,
            audit_id: existing_audit,
            resolved_at,
        });
    }

    let resolved_at: DateTime<Utc> = sqlx::query_scalar(
        "UPDATE ops.issue SET resolved_at = now()
          WHERE id = $1 AND resolved_at IS NULL
         RETURNING resolved_at",
    )
    .bind(input.issue_id)
    .fetch_one(&mut *tx)
    .await
    .context("hiányjel lezárása")?;

    let audit_id = Uuid::now_v7();
    let detail = json!({
        "issue_id": input.issue_id,
        "code": row.code,
        "reason": reason,
        "idempotency_key": input.idempotency_key,
        "payload_hash": payload_hash,
        "resolved_at": resolved_at,
    });
    sqlx::query(
        "INSERT INTO ops.audit_event
          (id, actor, action, subject_kind, subject_id, detail)
         VALUES ($1, $2, 'issue_resolved', $3, $4, $5)",
    )
    .bind(audit_id)
    .bind(input.actor)
    .bind(&row.subject_kind)
    .bind(row.subject_id)
    .bind(&detail)
    .execute(&mut *tx)
    .await
    .context("hiányjel-audit írása")?;

    crate::repositories::integrity::mark_integrity_cache_stale_tx(&mut tx)
        .await
        .context("integritás-cache érvénytelenítése")?;
    tx.commit().await.context("tranzakció commitolása")?;

    Ok(ResolveIssueOutcome {
        issue_id: row.id,
        subject_kind: row.subject_kind,
        subject_id: row.subject_id,
        code: row.code,
        resolved: true,
        changed: true,
        reused: false,
        audit_id: Some(audit_id),
        resolved_at,
    })
}

async fn fetch_issue_for_update(
    tx: &mut sqlx::Transaction<'_, Postgres>,
    id: Uuid,
) -> Result<Option<IssueRow>> {
    sqlx::query_as::<_, IssueRow>(
        "SELECT id, subject_kind, subject_id, code, severity, detail,
                first_seen_at, last_seen_at, resolved_at, source,
                NULL::text AS subject_label
           FROM ops.issue WHERE id = $1 FOR UPDATE",
    )
    .bind(id)
    .fetch_optional(&mut **tx)
    .await
    .context("hiányjel zárolása")
}

/// A DB CHECK ellenére is tipizált hiba, ha egy sor mégis ismeretlen kóddal jön.
pub fn parse_row(
    row: &IssueRow,
) -> Result<(IssueSubjectKind, IssueCode, IssueSeverity, IssueSource)> {
    Ok((
        IssueSubjectKind::parse(&row.subject_kind)
            .ok_or_else(|| anyhow!("ismeretlen issue subject: {}", row.subject_kind))?,
        IssueCode::parse(&row.code).ok_or_else(|| anyhow!("ismeretlen issue kód: {}", row.code))?,
        IssueSeverity::parse(&row.severity)
            .ok_or_else(|| anyhow!("ismeretlen issue severity: {}", row.severity))?,
        IssueSource::parse(&row.source)
            .ok_or_else(|| anyhow!("ismeretlen issue forrás: {}", row.source))?,
    ))
}

/// Visszafelé kompatibilis wrapper a detektor-lezáráshoz: a változás auditált
/// tranzakcióban történik, a `detect` actorral és determinisztikus kulccsal.
pub async fn resolve(pool: &PgPool, id: Uuid) -> Result<bool> {
    let key = format!("cli-detect-resolve:{id}");
    match resolve_with_audit(
        pool,
        ResolveIssueInput {
            issue_id: id,
            actor: "detect",
            reason: "a napi újradetektálás szerint a jel már nem áll fenn",
            idempotency_key: &key,
        },
    )
    .await
    {
        Ok(outcome) => Ok(outcome.changed),
        Err(ResolveIssueError::NotFound(_)) => Ok(false),
        Err(ResolveIssueError::IdempotencyConflict) => Ok(false),
        Err(ResolveIssueError::Other(error)) => Err(error),
    }
}
