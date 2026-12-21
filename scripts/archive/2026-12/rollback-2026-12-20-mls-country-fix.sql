-- Rollback: 2026-12-20-mls-country-fix.sql
-- Policy: mls-country-fix-2026-12-20
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
UPDATE core.team t
   SET country_id = (e.detail->>'old_country_id')::uuid
  FROM ops.audit_event e
 WHERE e.subject_kind='team' AND e.subject_id=t.id
   AND e.detail->>'policy'='mls-country-fix-2026-12-20';
DELETE FROM ops.audit_event WHERE detail->>'policy'='mls-country-fix-2026-12-20';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
