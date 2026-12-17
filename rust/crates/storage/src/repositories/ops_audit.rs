//! Globális `ops.audit_event` feed (S3, U3). A meccs-szintű változat a `history`.
//!
//! A lista cursor-alapú (keyset) lapozást, actor/action/tárgy/időszűrést és
//! allowlistelt `detail`-t ad: a nyers bizonyíték-részletek (befagyasztott
//! sorok, statisztika-blobok, payloadok) nem kerülnek a válaszba.

use chrono::{DateTime, Utc};
use serde::Serialize;
use serde_json::{Map, Value};
use sqlx::{FromRow, PgPool, Postgres, query_builder::QueryBuilder};
use uuid::Uuid;

/// Az audit-válaszban megjeleníthető `detail` kulcsok. Minden más kulcs
/// (nyers sorok, statisztika-blobok, bizonyíték-tömbök) kimarad.
pub const DETAIL_ALLOWLIST: &[&str] = &[
    "reason",
    "note",
    "policy",
    "rule",
    "rule_key",
    "source",
    "source_ref",
    "file",
    "batch",
    "rows",
    "official_rows",
    "uid",
    "ok",
    "entity_id",
    "queue_id",
    "duplicate_id",
    "duplicate_entity_id",
    "survivor_name",
    "duplicate_name",
    "home",
    "away",
    "competition",
    "winner",
    "winner_id",
    "from_team_id",
    "to_team_id",
    "label",
    "date",
    "side",
    "bytes",
    "key",
    "matches_moved",
    "seasons_moved",
    "seasons_merged",
    "slice",
    "old_competition_id",
    "new_competition_id",
    "old_season_id",
    "new_season_id",
    "old_referee_entity_id",
    "new_referee_entity_id",
    "canonical_kickoff_precision",
    "canonical_kickoff_utc",
    "research_kickoff_utc",
    "reverify_day",
    "severity",
    "code",
    "issue_id",
    "match_id",
    "field_key",
    "action",
];

const DETAIL_STRING_MAX_CHARS: usize = 200;

/// Egy audit-részlet allowlistelt, rövidített másolata. Csak skalár értékek
/// maradnak meg; a beágyazott objektumok/tömbök nem kerülnek ki.
pub fn sanitize_detail(detail: &Value) -> Value {
    let Some(source) = detail.as_object() else {
        return Value::Object(Map::new());
    };
    let mut out = Map::new();
    for key in DETAIL_ALLOWLIST {
        let Some(value) = source.get(*key) else {
            continue;
        };
        let kept = match value {
            Value::String(text) => {
                let truncated: String = text.chars().take(DETAIL_STRING_MAX_CHARS).collect();
                Some(Value::String(truncated))
            }
            Value::Number(_) | Value::Bool(_) => Some(value.clone()),
            Value::Null | Value::Array(_) | Value::Object(_) => None,
        };
        if let Some(kept) = kept {
            out.insert((*key).to_owned(), kept);
        }
    }
    Value::Object(out)
}

#[derive(Debug, Clone, FromRow, Serialize, utoipa::ToSchema)]
pub struct AuditEntryRow {
    pub id: Uuid,
    pub actor: String,
    pub action: String,
    pub subject_kind: String,
    pub subject_id: Option<Uuid>,
    pub detail: Value,
    pub created_at: DateTime<Utc>,
}

/// Determinista keyset cursor: `v1:<created_at micros>:<id>`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct AuditCursor {
    pub created_at: DateTime<Utc>,
    pub id: Uuid,
}

impl AuditCursor {
    pub fn encode(&self) -> String {
        format!("v1:{}:{}", self.created_at.timestamp_micros(), self.id)
    }

    /// Hibás/idegen cursor `None`; a HTTP-réteg ebből 400-at képez.
    pub fn parse(raw: &str) -> Option<Self> {
        let rest = raw.strip_prefix("v1:")?;
        let (micros, id) = rest.split_once(':')?;
        let micros: i64 = micros.parse().ok()?;
        let created_at = DateTime::from_timestamp_micros(micros)?;
        let id = Uuid::parse_str(id).ok()?;
        Some(Self { created_at, id })
    }
}

#[derive(Debug, Clone, Default)]
pub struct AuditFilter {
    pub limit: i64,
    pub subject_kind: Option<String>,
    pub subject_id: Option<Uuid>,
    pub actor: Option<String>,
    pub action: Option<String>,
    pub from: Option<DateTime<Utc>>,
    pub to: Option<DateTime<Utc>>,
    pub cursor: Option<AuditCursor>,
}

#[derive(Debug, Clone)]
pub struct AuditPage {
    pub entries: Vec<AuditEntryRow>,
    pub total: i64,
    pub has_more: bool,
    pub next_cursor: Option<String>,
}

fn push_filters<'a>(query: &mut QueryBuilder<'a, Postgres>, filter: &'a AuditFilter) {
    if let Some(kind) = &filter.subject_kind {
        query.push(" AND subject_kind = ").push_bind(kind);
    }
    if let Some(id) = filter.subject_id {
        query.push(" AND subject_id = ").push_bind(id);
    }
    if let Some(actor) = &filter.actor {
        query.push(" AND actor = ").push_bind(actor);
    }
    if let Some(action) = &filter.action {
        query.push(" AND action = ").push_bind(action);
    }
    if let Some(from) = filter.from {
        query.push(" AND created_at >= ").push_bind(from);
    }
    if let Some(to) = filter.to {
        query.push(" AND created_at <= ").push_bind(to);
    }
}

/// Cursor-lapozott, szűrt audit-oldal a teljes találatszámmal.
pub async fn list_page(pool: &PgPool, filter: &AuditFilter) -> Result<AuditPage, sqlx::Error> {
    let limit = filter.limit.clamp(1, 200);

    let mut count_query =
        QueryBuilder::<Postgres>::new("SELECT count(*) FROM ops.audit_event WHERE true");
    push_filters(&mut count_query, filter);
    let total: i64 = count_query.build_query_scalar().fetch_one(pool).await?;

    let mut query = QueryBuilder::<Postgres>::new(
        "SELECT id, actor, action, subject_kind, subject_id, detail, created_at
           FROM ops.audit_event WHERE true",
    );
    push_filters(&mut query, filter);
    if let Some(cursor) = filter.cursor {
        query
            .push(" AND (created_at < ")
            .push_bind(cursor.created_at)
            .push(" OR (created_at = ")
            .push_bind(cursor.created_at)
            .push(" AND id > ")
            .push_bind(cursor.id)
            .push("))");
    }
    query
        .push(" ORDER BY created_at DESC, id ASC LIMIT ")
        .push_bind(limit + 1);

    let mut entries = query
        .build_query_as::<AuditEntryRow>()
        .fetch_all(pool)
        .await?;
    let has_more = entries.len() as i64 > limit;
    if has_more {
        entries.truncate(limit as usize);
    }
    let next_cursor = if has_more {
        entries.last().map(|entry| {
            AuditCursor {
                created_at: entry.created_at,
                id: entry.id,
            }
            .encode()
        })
    } else {
        None
    };
    for entry in &mut entries {
        entry.detail = sanitize_detail(&entry.detail);
    }

    Ok(AuditPage {
        entries,
        total,
        has_more,
        next_cursor,
    })
}

/// Visszafelé kompatibilis wrapper a régi, cursor nélküli hívókhoz.
pub async fn list(pool: &PgPool, filter: &AuditFilter) -> Result<Vec<AuditEntryRow>, sqlx::Error> {
    Ok(list_page(pool, filter).await?.entries)
}
