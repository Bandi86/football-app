-- 2026-12-16 — domestic-competition-country-2026-12-16 visszaállítása.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
WITH a AS (
  SELECT * FROM ops.audit_event
   WHERE action = 'competition_country_fix'
     AND detail->>'policy' = 'domestic-competition-country-2026-12-16'
), upd AS (
  UPDATE core.competition c SET country_id = NULL FROM a WHERE c.id = a.subject_id
  RETURNING c.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'competition_country_fix_rollback', 'competition', u.id,
       jsonb_build_object('policy','domestic-competition-country-2026-12-16'), now() FROM upd u;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
