-- 2026-12-16 — a Kuwait U23 review-pár javítás visszaállítása az auditból.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
WITH a AS (
  SELECT * FROM ops.audit_event
   WHERE action = 'review_queue_correction' AND detail->>'policy' = 'kuwait-u23-review-2026-12-16'
), upd AS (
  UPDATE identity.review_queue r
     SET proposed_name = a.detail->'old_row'->>'proposed_name',
         context = a.detail->'old_row'->'context'
    FROM a WHERE r.id = a.subject_id
  RETURNING r.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'review_queue_correction_rollback', 'review_queue', u.id,
       jsonb_build_object('policy','kuwait-u23-review-2026-12-16'), now() FROM upd u;

WITH a AS (
  SELECT * FROM ops.audit_event
   WHERE action = 'entity_country_correction' AND detail->>'policy' = 'kuwait-u23-review-2026-12-16'
), upd AS (
  UPDATE core.entity e SET country_id = (a.detail->'old_row'->>'country_id')::uuid
    FROM a WHERE e.id = a.subject_id
  RETURNING e.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'entity_country_correction_rollback', 'entity', u.id,
       jsonb_build_object('policy','kuwait-u23-review-2026-12-16'), now() FROM upd u;

WITH a AS (
  SELECT * FROM ops.audit_event
   WHERE action = 'team_country_correction' AND detail->>'policy' = 'kuwait-u23-review-2026-12-16'
), upd AS (
  UPDATE core.team t SET country_id = (a.detail->'old_row'->>'country_id')::uuid
    FROM a WHERE t.id = a.subject_id
  RETURNING t.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction_rollback', 'team', u.id,
       jsonb_build_object('policy','kuwait-u23-review-2026-12-16'), now() FROM upd u;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
