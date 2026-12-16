-- 2026-12-16 — review-stub-country-2026-12-16 visszaállítása.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
WITH a AS (
  SELECT * FROM ops.audit_event
   WHERE action='team_country_correction' AND detail->>'policy'='review-stub-country-2026-12-16'
), tu AS (
  UPDATE core.team t SET country_id=(a.detail->'old_row'->>'country_id')::uuid
    FROM a WHERE t.id=a.subject_id RETURNING t.id
), b AS (
  SELECT * FROM ops.audit_event
   WHERE action='entity_country_correction' AND detail->>'policy'='review-stub-country-2026-12-16'
), eu AS (
  UPDATE core.entity e SET country_id=nullif(b.detail->'old_row'->>'country_id','')::uuid
    FROM b WHERE e.id=b.subject_id RETURNING e.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(),'cli','country_correction_rollback','team',t.id,
  jsonb_build_object('policy','review-stub-country-2026-12-16'), now() FROM tu t;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
