-- Rollback: 2026-12-20-serbia-missing-matches-fill.sql
-- Policy: serbia-missing-fill-2026-12-20
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
DELETE FROM fact.match_link
 WHERE match_id IN ('8f1d2c3a-6b4e-4d2a-9a71-1c0e5b7d2a11'::uuid, 'b4e8a7f0-5c2d-4f31-8d6a-2e9b7c1f4d22'::uuid);
DELETE FROM core.match_result
 WHERE match_id IN ('8f1d2c3a-6b4e-4d2a-9a71-1c0e5b7d2a11'::uuid, 'b4e8a7f0-5c2d-4f31-8d6a-2e9b7c1f4d22'::uuid);
DELETE FROM core.match
 WHERE id IN ('8f1d2c3a-6b4e-4d2a-9a71-1c0e5b7d2a11'::uuid, 'b4e8a7f0-5c2d-4f31-8d6a-2e9b7c1f4d22'::uuid);
DELETE FROM ops.audit_event WHERE detail->>'policy'='serbia-missing-fill-2026-12-20';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
