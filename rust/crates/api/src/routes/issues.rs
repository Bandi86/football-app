//! `GET /v1/issues` — tartós hiányjelek szűrhető, lapozható listája
//! emberi tárgy-névvel, facet-számokkal és cursorral.

use axum::{
    Json,
    extract::{Query, State},
    http::HeaderMap,
};
use chrono::{DateTime, NaiveDate, Utc};
use football_domain::ops::{IssueCode, IssueSeverity};
use football_storage::repositories::issue::{
    IssueFilter, IssueRow, IssueScope, IssueSort, list as list_issues,
};
use serde::{Deserialize, Serialize};
use utoipa::ToSchema;
use uuid::Uuid;

use crate::{
    AppState,
    auth::{Scope, authorize},
    error::{ApiError, AppError},
};

#[derive(Debug, Deserialize)]
pub struct IssuesQuery {
    /// `day` (meccsnap szerint, Europe/Budapest) vagy `all`.
    #[serde(default = "default_scope")]
    pub scope: String,
    pub date: Option<String>,
    pub code: Option<String>,
    pub severity: Option<String>,
    #[serde(default)]
    pub open_only: bool,
    /// Maximum number of issues in the response (1..=2000); omitted = all.
    pub limit: Option<usize>,
    /// Number of issues to skip before the returned page.
    pub offset: Option<usize>,
    /// Szöveges keresés (csapat, verseny, kód).
    pub q: Option<String>,
    /// recent | oldest | severity (alap: recent).
    pub sort: Option<String>,
    /// match | team | competition.
    pub subject_kind: Option<String>,
    pub competition_id: Option<Uuid>,
    /// Előző oldal `next_cursor` értéke.
    pub cursor: Option<String>,
}

fn default_scope() -> String {
    "all".to_owned()
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema, PartialEq, Eq)]
pub struct FacetCount {
    pub key: String,
    pub count: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize, ToSchema, PartialEq, Eq, Default)]
pub struct IssueFacets {
    pub by_code: Vec<FacetCount>,
    pub by_severity: Vec<FacetCount>,
    pub by_source: Vec<FacetCount>,
}

#[derive(Debug, Serialize, Deserialize, ToSchema)]
pub struct IssuesResponse {
    pub issues: Vec<IssueRow>,
    /// Number of issues in this response (the page length).
    pub count: usize,
    /// Total number of issues matching the filter before limit/offset/cursor.
    pub total: usize,
    pub next_cursor: Option<String>,
    pub has_more: bool,
    pub as_of: DateTime<Utc>,
    pub facets: IssueFacets,
}

#[utoipa::path(
    get,
    path = "/v1/issues",
    tag = "hiány",
    summary = "Hiányjelek listája első/utolsó láttatási idővel",
    params(
        ("scope" = Option<String>, Query, description = "day vagy all (alap: all)"),
        ("date" = Option<String>, Query, description = "YYYY-MM-DD, scope=day esetén kötelező"),
        ("code" = Option<String>, Query, description = "Hiány-kód szűrő"),
        ("severity" = Option<String>, Query, description = "info|warning|hard"),
        ("open_only" = Option<bool>, Query, description = "Csak megoldatlan jelek"),
        ("limit" = Option<usize>, Query, description = "Lapméret (1..=2000); elhagyva: minden találat"),
        ("offset" = Option<usize>, Query, description = "Lapkezdő eltolás (alap: 0)"),
        ("q" = Option<String>, Query, description = "Keresés csapat/verseny/kód szerint"),
        ("sort" = Option<String>, Query, description = "recent|oldest|severity"),
        ("subject_kind" = Option<String>, Query, description = "match|team|competition"),
        ("competition_id" = Option<Uuid>, Query, description = "Verseny UUID szűrő"),
        ("cursor" = Option<String>, Query, description = "Előző oldal next_cursor értéke")
    ),
    responses(
        (status = 200, body = IssuesResponse),
        (status = 400, body = ApiError),
        (status = 401, body = ApiError),
        (status = 500, body = ApiError)
    ),
    security(("bearer" = []))
)]
pub async fn issues(
    State(state): State<AppState>,
    headers: HeaderMap,
    Query(query): Query<IssuesQuery>,
) -> Result<Json<IssuesResponse>, AppError> {
    authorize(&headers, Scope::Read, &state.read_token, &state.ops_token)?;

    let scope = match query.scope.as_str() {
        "day" => {
            let raw = query.date.as_deref().ok_or_else(|| {
                AppError::bad_request("A scope=day használathoz date (YYYY-MM-DD) szükséges.")
            })?;
            let date = NaiveDate::parse_from_str(raw, "%Y-%m-%d")
                .map_err(|_| AppError::bad_request("A dátum formátuma YYYY-MM-DD legyen."))?;
            IssueScope::Day(date)
        }
        "all" => IssueScope::All,
        other => {
            return Err(AppError::bad_request(format!(
                "A scope csak 'day' vagy 'all' lehet: {other}."
            )));
        }
    };

    let code = query
        .code
        .as_deref()
        .map(|raw| {
            IssueCode::parse(raw)
                .ok_or_else(|| AppError::bad_request(format!("Ismeretlen hiány-kód: {raw}.")))
        })
        .transpose()?;
    let severity = query
        .severity
        .as_deref()
        .map(|raw| {
            IssueSeverity::parse(raw)
                .ok_or_else(|| AppError::bad_request(format!("Ismeretlen súlyosság: {raw}.")))
        })
        .transpose()?;
    let sort = match query.sort.as_deref() {
        None | Some("recent") => IssueSort::Recent,
        Some("oldest") => IssueSort::Oldest,
        Some("severity") => IssueSort::Severity,
        Some(other) => {
            return Err(AppError::bad_request(format!(
                "A sort csak recent, oldest vagy severity lehet: {other}."
            )));
        }
    };
    let subject_kind = match query.subject_kind.as_deref() {
        None => None,
        Some(kind @ ("match" | "team" | "competition")) => Some(kind.to_owned()),
        Some(other) => {
            return Err(AppError::bad_request(format!(
                "A subject_kind csak match, team vagy competition lehet: {other}."
            )));
        }
    };

    let base_filter = IssueFilter {
        scope,
        timezone: "Europe/Budapest".to_owned(),
        code: None,
        severity: None,
        open_only: query.open_only,
        q: query
            .q
            .as_deref()
            .map(str::trim)
            .filter(|q| !q.is_empty())
            .map(str::to_owned),
        subject_kind,
        competition_id: query.competition_id,
        sort,
    };
    let filter = IssueFilter {
        code,
        severity,
        ..base_filter.clone()
    };

    let (rows_result, facet_result) = tokio::join!(
        list_issues(&state.pool, &filter),
        list_issues(&state.pool, &base_filter),
    );
    let rows = rows_result.map_err(|err| {
        tracing::error!(error = %err, "hiányjelek lekérdezése");
        AppError::internal("A hiányjelek lekérdezése sikertelen.")
    })?;
    let facet_rows = facet_result.map_err(|err| {
        tracing::error!(error = %err, "hiányjel facet-ek lekérdezése");
        AppError::internal("A hiányjelek lekérdezése sikertelen.")
    })?;

    let facets = IssueFacets {
        by_code: facet_counts(&facet_rows, |row| row.code.clone()),
        by_severity: facet_counts(&facet_rows, |row| row.severity.clone()),
        by_source: facet_counts(&facet_rows, |row| row.source.clone()),
    };

    // `total` a teljes szűrt találatszám, a cursor/offset előtt (spec 7.1).
    let total = rows.len();
    let rows = match query.cursor.as_deref() {
        Some(cursor) => apply_cursor(rows, cursor, sort)?,
        None => rows,
    };
    let offset = query.offset.unwrap_or(0).min(rows.len());
    let limit = query.limit.map(|l| l.clamp(1, 2000)).unwrap_or(usize::MAX);
    // A válasz mérete szerződés szerint <= 128 KB; a keretből 16 KB a
    // metaadatoknak és a faceteknek marad.
    const ISSUES_PAYLOAD_BUDGET: usize = 128 * 1024 - 16 * 1024;
    let mut issues: Vec<IssueRow> = Vec::new();
    let mut payload_bytes = 2usize; // "[]"
    let mut has_more = false;
    for row in rows.into_iter().skip(offset) {
        if issues.len() >= limit {
            has_more = true;
            break;
        }
        let row_bytes = serde_json::to_vec(&row)
            .map_err(|err| {
                tracing::error!(error = %err, "hiányjel szerializálása");
                AppError::internal("A hiányjelek lekérdezése sikertelen.")
            })?
            .len()
            + 1;
        if !issues.is_empty() && payload_bytes + row_bytes > ISSUES_PAYLOAD_BUDGET {
            has_more = true;
            break;
        }
        payload_bytes += row_bytes;
        issues.push(row);
    }
    let count = issues.len();
    let next_cursor = if has_more {
        issues.last().map(|row| encode_cursor(row, sort))
    } else {
        None
    };

    Ok(Json(IssuesResponse {
        issues,
        count,
        total,
        next_cursor,
        has_more,
        as_of: Utc::now(),
        facets,
    }))
}

fn facet_counts(rows: &[IssueRow], key: impl Fn(&IssueRow) -> String) -> Vec<FacetCount> {
    let mut map: std::collections::BTreeMap<String, usize> = std::collections::BTreeMap::new();
    for row in rows {
        *map.entry(key(row)).or_insert(0) += 1;
    }
    let mut counts: Vec<FacetCount> = map
        .into_iter()
        .map(|(key, count)| FacetCount { key, count })
        .collect();
    counts.sort_by(|a, b| b.count.cmp(&a.count).then_with(|| a.key.cmp(&b.key)));
    counts
}

fn severity_rank(severity: &str) -> i32 {
    match severity {
        "hard" => 0,
        "warning" => 1,
        "info" => 2,
        _ => 3,
    }
}

fn encode_cursor(row: &IssueRow, sort: IssueSort) -> String {
    match sort {
        IssueSort::Recent => format!(
            "v1:recent:{}:{}",
            row.last_seen_at.timestamp_micros(),
            row.id
        ),
        IssueSort::Oldest => format!(
            "v1:oldest:{}:{}",
            row.first_seen_at.timestamp_micros(),
            row.id
        ),
        IssueSort::Severity => format!(
            "v1:severity:{}:{}:{}",
            severity_rank(&row.severity),
            row.last_seen_at.timestamp_micros(),
            row.id
        ),
    }
}

fn apply_cursor(
    rows: Vec<IssueRow>,
    cursor: &str,
    sort: IssueSort,
) -> Result<Vec<IssueRow>, AppError> {
    let parts: Vec<&str> = cursor.split(':').collect();
    let bad = || AppError::bad_request("Érvénytelen cursor.");
    match sort {
        IssueSort::Recent => {
            if parts.len() != 4 || parts[0] != "v1" || parts[1] != "recent" {
                return Err(bad());
            }
            let ts: i64 = parts[2].parse().map_err(|_| bad())?;
            let id: Uuid = parts[3].parse().map_err(|_| bad())?;
            Ok(rows
                .into_iter()
                .filter(|row| (row.last_seen_at.timestamp_micros(), row.id) < (ts, id))
                .collect())
        }
        IssueSort::Oldest => {
            if parts.len() != 4 || parts[0] != "v1" || parts[1] != "oldest" {
                return Err(bad());
            }
            let ts: i64 = parts[2].parse().map_err(|_| bad())?;
            let id: Uuid = parts[3].parse().map_err(|_| bad())?;
            Ok(rows
                .into_iter()
                .filter(|row| (row.first_seen_at.timestamp_micros(), row.id) > (ts, id))
                .collect())
        }
        IssueSort::Severity => {
            if parts.len() != 5 || parts[0] != "v1" || parts[1] != "severity" {
                return Err(bad());
            }
            let rank: i32 = parts[2].parse().map_err(|_| bad())?;
            let ts: i64 = parts[3].parse().map_err(|_| bad())?;
            let id: Uuid = parts[4].parse().map_err(|_| bad())?;
            Ok(rows
                .into_iter()
                .filter(|row| {
                    let row_rank = severity_rank(&row.severity);
                    row_rank > rank
                        || (row_rank == rank
                            && (row.last_seen_at.timestamp_micros(), row.id) < (ts, id))
                })
                .collect())
        }
    }
}
