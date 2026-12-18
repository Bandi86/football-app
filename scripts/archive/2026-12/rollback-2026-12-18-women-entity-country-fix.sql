-- 2026-12-18 — women-entity-country-fix-2026-12-18 visszaállítása.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
WITH a AS (
  SELECT subject_id, detail
    FROM ops.audit_event
   WHERE action = 'team_country_correction'
     AND detail->>'policy' = 'women-entity-country-fix-2026-12-18'
), upd AS (
  UPDATE core.team t
     SET country_id = (a.detail->'old_row'->>'country_id')::uuid
    FROM a
   WHERE t.id = a.subject_id
  RETURNING t.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction_rollback', 'team', u.id,
       jsonb_build_object('policy', 'women-entity-country-fix-2026-12-18'), now()
  FROM upd u;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
