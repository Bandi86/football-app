-- 2026-12-14 — twin-country-fill visszaállítás az audit old_row-jából.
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
     AND a.detail->>'policy' = 'twin-country-fill-2026-12-14'
     AND tm.id = a.subject_id
     AND tm.country_id::text = a.detail->>'to_cc' IS FALSE
  RETURNING tm.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction_rollback', 'team', u.id,
       jsonb_build_object('policy','twin-country-fill-2026-12-14'), now() FROM upd u;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
