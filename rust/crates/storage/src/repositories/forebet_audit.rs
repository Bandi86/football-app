//! Forebet-adatok illeszkedésének napi ellenőrzése és naplózása (2026-12-25).
//!
//! A Forebet napi csomagja a `research` napi envelope-ban `forebet:<id>` UID-kkel
//! érkezik; a kanonikus meccshez `identity.source_entity_ref` (match), a
//! csapatokhoz `forebet:<team_id>` team-refek és `fact.match_insight.forebet`
//! blokk kötik. Ez a modul naponta ellenőrzi, hogy a napi forebet-batch
//! minden eleme illeszkedik-e:
//!   * van-e aktív match-ref (`unlinked`),
//!   * a ref nem lemondott / placeholder sorra mutat-e (`canceled_match`),
//!   * nem `date_only`-e a kezdés (`date_only_kickoff`),
//!   * nincs-e függő forebet csapat-review (`pending_team_review`),
//!   * megvan-e a `fact.match_insight.forebet` blokk (`missing_forebet_insight`).
//!
//! Az eredmény naponta egyszer bekerül az `ops.forebet_alignment_log` táblába
//! (teljes nyomvonal nap/forrás-rekord bontásban), a problémás meccsekre
//! `ops.issue` (`forebet_alignment` kód), a függő forebet review-kra
//! `identity_review` issue jön létre, és minden futás `ops.audit_event`-et ír.
//! A kanonikus adatot nem módosítja; a naplózás idempotens.

use anyhow::{Context, Result};
use chrono::{DateTime, Duration, NaiveDate, Utc};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sqlx::{FromRow, PgPool};
use uuid::Uuid;

use football_domain::ops::{IssueCode, IssueSeverity, IssueSource, IssueSubjectKind};

use crate::repositories::issue::{self, NewIssue};

#[derive(Debug, Clone, Serialize, Deserialize, FromRow, utoipa::ToSchema)]
pub struct AlignmentRow {
    pub source_entity_id: String,
    pub canonical_match_id: Option<Uuid>,
    pub kickoff_at: Option<DateTime<Utc>>,
    pub kickoff_precision: Option<String>,
    pub match_status: Option<String>,
    pub insight_present: bool,
    pub pending_team_reviews: i32,
    pub problems: Vec<String>,
    pub detail: Value,
}

#[derive(Debug, Clone, Serialize, Deserialize, FromRow, utoipa::ToSchema)]
pub struct PendingForebetReview {
    pub id: Uuid,
    pub source_entity_id: String,
    pub proposed_name: String,
    pub reason: String,
    pub candidate_entity_id: Option<Uuid>,
    pub created_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Serialize, Deserialize, utoipa::ToSchema)]
pub struct ForebetAuditSummary {
    pub date: NaiveDate,
    pub total: i64,
    pub linked: i64,
    pub unlinked: i64,
    pub missing_insight: i64,
    pub pending_team_reviews: i64,
    pub canceled: i64,
    pub date_only_kickoff: i64,
    pub problem_rows: i64,
    pub pending_reviews: Vec<PendingForebetReview>,
    pub problems: Vec<AlignmentRow>,
    pub applied: bool,
    pub logged_rows: usize,
}

#[derive(Debug, FromRow)]
struct RawRow {
    source_entity_id: String,
    canonical_match_id: Option<Uuid>,
    kickoff_at: Option<DateTime<Utc>>,
    kickoff_precision: Option<String>,
    match_status: Option<String>,
    duplicate_placeholder: Option<bool>,
    insight_present: bool,
    pending_team_reviews: i32,
    reviews: Value,
}

const ALIGN_SQL: &str = r#"WITH latest AS (
       SELECT DISTINCT ON (o.source_record_key)
              o.source_record_key AS uid,
              o.normalized_payload AS payload
         FROM stage.observation o
        WHERE o.source_id = (SELECT id FROM ops.source WHERE code = 'research')
          AND o.entity_kind = 'match'
          AND o.aspect = 'match_core'
          AND o.source_record_key LIKE 'forebet:%'
          AND o.observed_at >= $1 AND o.observed_at < $2
        ORDER BY o.source_record_key, o.observed_at DESC
   )
   SELECT l.uid AS source_entity_id,
          r.entity_id AS canonical_match_id,
          COALESCE((l.payload->>'kickoff_at')::timestamptz, m.kickoff_at) AS kickoff_at,
          m.kickoff_precision,
          m.status AS match_status,
          m.duplicate_placeholder,
          COALESCE((SELECT i.forebet IS NOT NULL
                      FROM fact.match_insight i
                     WHERE i.match_id = r.entity_id
                     ORDER BY i.captured_at DESC LIMIT 1), false) AS insight_present,
          (SELECT count(*)::int FROM identity.review_queue q
            WHERE q.status = 'pending'
              AND q.source_entity_id IN (l.payload->>'source_home_id',
                                         l.payload->>'source_away_id')) AS pending_team_reviews,
          (SELECT COALESCE(jsonb_agg(jsonb_build_object(
                      'id', q.id, 'source_entity_id', q.source_entity_id,
                      'proposed_name', q.proposed_name, 'reason', q.reason)
                      ORDER BY q.created_at), '[]'::jsonb)
             FROM identity.review_queue q
            WHERE q.status = 'pending'
              AND q.source_entity_id IN (l.payload->>'source_home_id',
                                         l.payload->>'source_away_id')) AS reviews
     FROM latest l
     LEFT JOIN identity.source_entity_ref r
       ON r.entity_kind = 'match' AND r.source_entity_id = l.uid
      AND r.status = 'active'
      AND r.source_id = (SELECT id FROM ops.source WHERE code = 'research')
     LEFT JOIN core.match m ON m.id = r.entity_id
    ORDER BY l.uid"#;

async fn collect_rows(pool: &PgPool, date: NaiveDate) -> Result<Vec<AlignmentRow>> {
    let from = DateTime::<Utc>::from_naive_utc_and_offset(
        date.and_hms_opt(0, 0, 0).context("dátum")?,
        Utc,
    );
    let to = from + Duration::days(1);
    let raw: Vec<RawRow> = sqlx::query_as(ALIGN_SQL)
        .bind(from)
        .bind(to)
        .fetch_all(pool)
        .await
        .context("forebet illeszkedés lekérdezése")?;
    let mut rows = Vec::with_capacity(raw.len());
    for r in raw {
        let mut probs: Vec<String> = Vec::new();
        match r.canonical_match_id {
            None => probs.push("unlinked".into()),
            Some(_) => {
                if r.match_status.as_deref() == Some("canceled")
                    || r.duplicate_placeholder == Some(true)
                {
                    probs.push("canceled_match".into());
                }
                if r.kickoff_precision.as_deref() == Some("date_only") {
                    probs.push("date_only_kickoff".into());
                }
                if !r.insight_present {
                    probs.push("missing_forebet_insight".into());
                }
            }
        }
        if r.pending_team_reviews > 0 {
            probs.push("pending_team_review".into());
        }
        let detail = json!({
            "kickoff_at": r.kickoff_at,
            "kickoff_precision": r.kickoff_precision,
            "match_status": r.match_status,
            "insight_present": r.insight_present,
            "pending_team_reviews": r.pending_team_reviews,
            "reviews": r.reviews,
            "date": date,
        });
        rows.push(AlignmentRow {
            source_entity_id: r.source_entity_id,
            canonical_match_id: r.canonical_match_id,
            kickoff_at: r.kickoff_at,
            kickoff_precision: r.kickoff_precision,
            match_status: r.match_status,
            insight_present: r.insight_present,
            pending_team_reviews: r.pending_team_reviews,
            problems: probs,
            detail,
        });
    }
    Ok(rows)
}

async fn pending_reviews(pool: &PgPool) -> Result<Vec<PendingForebetReview>> {
    sqlx::query_as(
        "SELECT q.id, q.source_entity_id, q.proposed_name, q.reason,
                (q.candidate_entity_ids->>0)::uuid AS candidate_entity_id, q.created_at
           FROM identity.review_queue q
          WHERE q.status = 'pending' AND q.source_entity_id LIKE 'forebet:%'
          ORDER BY q.created_at DESC",
    )
    .fetch_all(pool)
    .await
    .context("forebet függő review-k")
}

fn summarize(
    date: NaiveDate,
    rows: Vec<AlignmentRow>,
    pending_reviews: Vec<PendingForebetReview>,
) -> ForebetAuditSummary {
    let mut linked = 0i64;
    let mut unlinked = 0i64;
    let mut missing_insight = 0i64;
    let mut canceled = 0i64;
    let mut date_only = 0i64;
    let mut pending_team_reviews = 0i64;
    let mut problems = Vec::new();
    for row in &rows {
        if row.canonical_match_id.is_none() {
            unlinked += 1;
        } else {
            linked += 1;
            if row.problems.iter().any(|p| p == "canceled_match") {
                canceled += 1;
            }
            if row.problems.iter().any(|p| p == "date_only_kickoff") {
                date_only += 1;
            }
            if row.problems.iter().any(|p| p == "missing_forebet_insight") {
                missing_insight += 1;
            }
        }
        pending_team_reviews += i64::from(row.pending_team_reviews);
        if !row.problems.is_empty() {
            problems.push(row.clone());
        }
    }
    ForebetAuditSummary {
        date,
        total: rows.len() as i64,
        linked,
        unlinked,
        missing_insight,
        pending_team_reviews,
        canceled,
        date_only_kickoff: date_only,
        problem_rows: problems.len() as i64,
        pending_reviews,
        problems,
        applied: false,
        logged_rows: 0,
    }
}

/// A megadott nap (UTC) forebet batch-ének illeszkedési képe (read-only).
pub async fn audit_day(pool: &PgPool, date: NaiveDate) -> Result<ForebetAuditSummary> {
    let rows = collect_rows(pool, date).await?;
    let pending = pending_reviews(pool).await?;
    Ok(summarize(date, rows, pending))
}

/// A napi audit futtatása és `apply=true` esetén naplózása:
/// `ops.forebet_alignment_log` upsert, `ops.issue` upsert/lezárás (meccs-szintű
/// `forebet_alignment` és team-szintű `identity_review`), `ops.audit_event`
/// összegzés. `apply=false` csak számol (dry-run).
pub async fn run_day(pool: &PgPool, date: NaiveDate, apply: bool) -> Result<ForebetAuditSummary> {
    let rows = collect_rows(pool, date).await?;
    let pending = pending_reviews(pool).await?;
    let mut summary = summarize(date, rows.clone(), pending);
    if !apply {
        return Ok(summary);
    }

    let mut logged = 0usize;
    let mut healthy_match_ids: Vec<Uuid> = Vec::new();
    for row in &rows {
        sqlx::query(
            "INSERT INTO ops.forebet_alignment_log
               (captured_day, source_entity_id, canonical_match_id, kickoff_at,
                kickoff_precision, match_status, insight_present, pending_team_reviews,
                problems, detail, first_seen_at, last_seen_at)
             VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10, now(), now())
             ON CONFLICT (captured_day, source_entity_id) DO UPDATE SET
               canonical_match_id = EXCLUDED.canonical_match_id,
               kickoff_at = EXCLUDED.kickoff_at,
               kickoff_precision = EXCLUDED.kickoff_precision,
               match_status = EXCLUDED.match_status,
               insight_present = EXCLUDED.insight_present,
               pending_team_reviews = EXCLUDED.pending_team_reviews,
               problems = EXCLUDED.problems,
               detail = EXCLUDED.detail,
               last_seen_at = now()",
        )
        .bind(date)
        .bind(&row.source_entity_id)
        .bind(row.canonical_match_id)
        .bind(row.kickoff_at)
        .bind(&row.kickoff_precision)
        .bind(&row.match_status)
        .bind(row.insight_present)
        .bind(row.pending_team_reviews)
        .bind(&row.problems)
        .bind(&row.detail)
        .execute(pool)
        .await
        .context("forebet illeszkedés naplózása")?;
        logged += 1;

        match row.canonical_match_id {
            Some(match_id) if row.problems.is_empty() => healthy_match_ids.push(match_id),
            Some(match_id) => {
                issue::upsert_seen(
                    pool,
                    &NewIssue {
                        subject_kind: IssueSubjectKind::Match,
                        subject_id: match_id,
                        code: IssueCode::ForebetAlignment,
                        severity: IssueSeverity::Warning,
                        source: IssueSource::Integrity,
                        detail: json!({
                            "origin": "forebet_audit",
                            "source_entity_id": row.source_entity_id,
                            "problems": row.problems,
                            "insight_present": row.insight_present,
                            "pending_team_reviews": row.pending_team_reviews,
                            "date": date,
                        }),
                    },
                )
                .await?;
            }
            None => {}
        }
    }

    // A korábban jelzett, most már rendben lévő forebet meccsek jele lezárul.
    if !healthy_match_ids.is_empty() {
        let open_ids: Vec<Uuid> = sqlx::query_scalar(
            "SELECT id FROM ops.issue
              WHERE subject_kind = 'match' AND code = 'forebet_alignment'
                AND source = 'integrity' AND resolved_at IS NULL
                AND subject_id = ANY($1)
                AND detail->>'origin' = 'forebet_audit'",
        )
        .bind(&healthy_match_ids)
        .fetch_all(pool)
        .await
        .context("nyitott forebet issue-k")?;
        for id in open_ids {
            let _ = issue::resolve(pool, id).await;
        }
    }

    // Függő forebet review-k → identity_review issue a jelölt csapat-entitásra;
    // a már nem függő forebet review-k jelzése lezárul.
    for review in &summary.pending_reviews {
        if let Some(candidate) = review.candidate_entity_id {
            issue::upsert_seen(
                pool,
                &NewIssue {
                    subject_kind: IssueSubjectKind::Team,
                    subject_id: candidate,
                    code: IssueCode::IdentityReview,
                    severity: IssueSeverity::Warning,
                    source: IssueSource::Integrity,
                    detail: json!({
                        "origin": "forebet_audit",
                        "source_entity_id": review.source_entity_id,
                        "proposed_name": review.proposed_name,
                        "reason": review.reason,
                        "review_id": review.id,
                        "date": date,
                    }),
                },
            )
            .await?;
        }
    }
    let open_review_issues: Vec<Uuid> = sqlx::query_scalar(
        "SELECT id FROM ops.issue
          WHERE subject_kind = 'team' AND code = 'identity_review'
            AND source = 'integrity' AND resolved_at IS NULL
            AND detail->>'origin' = 'forebet_audit'",
    )
    .fetch_all(pool)
    .await
    .context("nyitott forebet review issue-k")?;
    for id in open_review_issues {
        let still_pending: bool = sqlx::query_scalar(
            "SELECT EXISTS(
                 SELECT 1 FROM identity.review_queue q
                  WHERE q.status = 'pending' AND q.source_entity_id LIKE 'forebet:%'
                    AND q.id::text = (SELECT detail->>'review_id' FROM ops.issue WHERE id = $1)
             )",
        )
        .bind(id)
        .fetch_one(pool)
        .await
        .unwrap_or(false);
        if !still_pending {
            let _ = issue::resolve(pool, id).await;
        }
    }

    sqlx::query(
        "INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
         VALUES (gen_random_uuid(), 'worker', 'forebet_alignment_audit', 'day', NULL, $1, now())",
    )
    .bind(json!({
        "policy": "forebet-alignment-audit-2026-12-25",
        "date": date,
        "total": summary.total,
        "linked": summary.linked,
        "unlinked": summary.unlinked,
        "missing_insight": summary.missing_insight,
        "pending_team_reviews": summary.pending_team_reviews,
        "canceled": summary.canceled,
        "date_only_kickoff": summary.date_only_kickoff,
        "problem_rows": summary.problem_rows,
        "pending_forebet_reviews": summary.pending_reviews.len(),
    }))
    .execute(pool)
    .await
    .context("forebet audit esemény")?;

    summary.applied = true;
    summary.logged_rows = logged;
    Ok(summary)
}

/// A mentett napi napló lekérése (API-hoz): a megadott nap forebet sorai és
/// a nyitott függő forebet review-k.
pub async fn stored_day(
    pool: &PgPool,
    date: NaiveDate,
) -> Result<(Vec<AlignmentRow>, Vec<PendingForebetReview>)> {
    let rows: Vec<AlignmentRow> = sqlx::query_as(
        "SELECT source_entity_id, canonical_match_id, kickoff_at,
                kickoff_precision, match_status, insight_present,
                pending_team_reviews, problems, detail
           FROM ops.forebet_alignment_log
          WHERE captured_day = $1
          ORDER BY (cardinality(problems) = 0), source_entity_id",
    )
    .bind(date)
    .fetch_all(pool)
    .await
    .context("forebet illeszkedés napló")?;
    let pending = pending_reviews(pool).await?;
    Ok((rows, pending))
}
