-- Rollback: 2026-12-20-wellington-country-fix.sql
-- Policy: wellington-country-fix-2026-12-20
-- FIGYELEM: a CLI merge-et eloszor vissza kell bontani, majd ez a rollback futhat.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
UPDATE core.team t
   SET country_id=(e.detail->'old_row'->>'country_id')::uuid
  FROM ops.audit_event e
 WHERE t.id=e.subject_id AND e.action='team_country_fix'
   AND e.detail->>'policy'='wellington-country-fix-2026-12-20';
DELETE FROM ops.audit_event WHERE detail->>'policy'='wellington-country-fix-2026-12-20';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
