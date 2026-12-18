-- 2026-12-18 — arg-lower-league-competition-country-2026-12-18 visszaállítása.
-- A competition_country_correction audit old_row-jából visszaállítja az XX országot.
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
   WHERE action = 'competition_country_correction'
     AND detail->>'policy' = 'arg-lower-league-competition-country-2026-12-18'
), upd AS (
  UPDATE core.competition c
     SET country_id = (a.detail->'old_row'->>'country_id')::uuid
    FROM a
   WHERE c.id = a.subject_id
     AND c.country_id = (SELECT id FROM core.country WHERE code = 'AR')
  RETURNING c.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'competition_country_correction_rollback', 'competition', u.id,
       jsonb_build_object('policy', 'arg-lower-league-competition-country-2026-12-18'), now()
  FROM upd u;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
