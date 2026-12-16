-- 2026-12-16 — Kuwait U23 review-sor javításának visszaállítása.
-- Policy: kuwait-u23-review-2026-12-16
--
-- Az audit old_row-jából visszaírja a review-sort (proposed_name, context,
-- decision_note), ha a mostani érték a javított. Rollback-audit:
-- review_queue_correction_rollback.

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

CREATE TEMP TABLE last AS
SELECT DISTINCT ON (a.subject_id)
       a.subject_id AS review_id,
       a.detail->'old_row' AS old_row
  FROM ops.audit_event a
 WHERE a.action = 'review_queue_correction'
   AND a.detail->>'policy' = 'kuwait-u23-review-2026-12-16'
 ORDER BY a.subject_id, a.created_at DESC;

SELECT l.review_id, q.proposed_name, q.context->>'country_code' AS country_code,
       l.old_row->>'proposed_name' AS old_name,
       l.old_row->'context'->>'country_code' AS old_cc
  FROM last l LEFT JOIN identity.review_queue q ON q.id = l.review_id;

\if :apply
WITH upd AS (
    UPDATE identity.review_queue q
       SET proposed_name = l.old_row->>'proposed_name',
           context = l.old_row->'context',
           decision_note = l.old_row->>'decision_note'
      FROM last l
     WHERE q.id = l.review_id
       AND q.proposed_name = 'Kuwait U23'
       AND q.context->>'country_code' = 'KW'
    RETURNING q.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'review_queue_correction_rollback', 'review_queue', u.id,
       jsonb_build_object('policy', 'kuwait-u23-review-2026-12-16'), now()
  FROM upd u;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
