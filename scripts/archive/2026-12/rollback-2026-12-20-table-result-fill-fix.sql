-- Rollback: 2026-12-20-table-result-fill-fix.sql
-- Policy: table-result-fill-fix-2026-12-20
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
-- 2) pótolt meccsek visszabontása
DELETE FROM fact.match_link
 WHERE match_id IN ('7b7b71d5-0495-440d-9108-0d5a02e78ee5'::uuid, '133244d9-442e-4482-840c-4422b2175836'::uuid);
DELETE FROM core.match_result
 WHERE match_id IN ('7b7b71d5-0495-440d-9108-0d5a02e78ee5'::uuid, '133244d9-442e-4482-840c-4422b2175836'::uuid);
DELETE FROM core.match
 WHERE id IN ('7b7b71d5-0495-440d-9108-0d5a02e78ee5'::uuid, '133244d9-442e-4482-840c-4422b2175836'::uuid);

-- 1) eredményjavítások visszaállítása az auditban rögzített old_row alapján
UPDATE core.match_result mr
   SET home_ft=(e.detail->'old_row'->>'home_ft')::int,
       away_ft=(e.detail->'old_row'->>'away_ft')::int,
       home_ht=(e.detail->'old_row'->>'home_ht')::int,
       away_ht=(e.detail->'old_row'->>'away_ht')::int,
       reason=e.detail->'old_row'->>'reason',
       decided_at=(e.detail->'old_row'->>'decided_at')::timestamptz
  FROM ops.audit_event e
 WHERE mr.match_id=e.subject_id
   AND e.action='match_result_fix' AND e.subject_kind='match'
   AND e.detail->>'policy'='table-result-fill-fix-2026-12-20';

DELETE FROM ops.audit_event WHERE detail->>'policy'='table-result-fill-fix-2026-12-20';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
