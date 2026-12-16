-- 2026-12-16 — identity-review-closeout-2026-12-16 visszaállítása.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
-- review-sorok vissza pending
WITH a AS (
  SELECT * FROM ops.audit_event
   WHERE action='review_queue_decision' AND detail->>'policy'='identity-review-closeout-2026-12-16'
), upd AS (
  UPDATE identity.review_queue r SET status='pending', decided_by=NULL, decided_at=NULL,
         decision_note = nullif(regexp_replace(coalesce(r.decision_note,''), E'\n2026-12-16: .*$', ''), '')
    FROM a WHERE r.id = a.subject_id
  RETURNING r.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(),'cli','review_queue_decision_rollback','review_queue',u.id,
  jsonb_build_object('policy','identity-review-closeout-2026-12-16'), now() FROM upd u;
-- az általunk létrehozott ref-ek törlése
WITH a AS (
  SELECT * FROM ops.audit_event
   WHERE action='identity_ref_link' AND detail->>'policy'='identity-review-closeout-2026-12-16'
), del AS (
  DELETE FROM identity.source_entity_ref rr USING a WHERE rr.id = a.subject_id
  RETURNING rr.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(),'cli','identity_ref_link_rollback','source_entity_ref',d.id,
  jsonb_build_object('policy','identity-review-closeout-2026-12-16'), now() FROM del d;
-- Sporting San José ország vissza
WITH a AS (
  SELECT * FROM ops.audit_event
   WHERE action IN ('team_country_correction','entity_country_correction')
     AND detail->>'policy'='identity-review-closeout-2026-12-16'
), tu AS (
  UPDATE core.team t SET country_id = (a.detail->'old_row'->>'country_id')::uuid
    FROM a WHERE t.id = a.subject_id AND a.action='team_country_correction' RETURNING t.id
), eu AS (
  UPDATE core.entity e SET country_id = nullif(a.detail->'old_row'->>'country_id','')::uuid
    FROM a WHERE e.id = a.subject_id AND a.action='entity_country_correction' RETURNING e.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(),'cli','country_correction_rollback','team',t.id,
  jsonb_build_object('policy','identity-review-closeout-2026-12-16'), now() FROM tu t;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
