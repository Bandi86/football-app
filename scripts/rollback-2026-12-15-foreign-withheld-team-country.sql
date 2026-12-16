-- 2026-12-15 — a foreign-withheld B csoport visszaállítása az audit old_row-jából.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
WITH upd AS (
  UPDATE core.team tm SET country_id = (a.detail->'old_row'->>'country_id')::uuid
    FROM ops.audit_event a
   WHERE a.action = 'team_country_correction'
     AND a.detail->>'policy' = 'foreign-withheld-team-country-2026-12-15'
     AND tm.id = a.subject_id
     AND tm.country_id::text = (SELECT id::text FROM core.country WHERE code = a.detail->>'to_cc')
  RETURNING tm.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction_rollback', 'team', u.id,
       jsonb_build_object('policy','foreign-withheld-team-country-2026-12-15'), now() FROM upd u;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
