-- Rollback: corrections-2026-12-24-stale-week-status-fix.sql
-- A 3 sor státuszát és duplicate_placeholder mezőjét az audit old_row
-- alapján visszaállítja, majd törli a policy audit sorokat.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
SET LOCAL search_path = public, core, ops;

\if :apply
UPDATE core.match m
   SET status = (e.detail->'old_row'->>'status'),
       duplicate_placeholder = (e.detail->'old_row'->>'duplicate_placeholder')::boolean,
       updated_at = now()
  FROM ops.audit_event e
 WHERE e.detail->>'policy' = 'stale-week-2026-12-24-status-fix'
   AND e.subject_kind = 'match'
   AND e.subject_id = m.id
   AND e.action IN ('match_status_fix', 'duplicate_fixture_cancel');

DELETE FROM ops.audit_event
 WHERE detail->>'policy' = 'stale-week-2026-12-24-status-fix'
   AND action IN ('match_status_fix', 'duplicate_fixture_cancel');
\else
SELECT subject_id, detail->'old_row'->>'status' AS revert_status
  FROM ops.audit_event
 WHERE detail->>'policy' = 'stale-week-2026-12-24-status-fix'
   AND action IN ('match_status_fix', 'duplicate_fixture_cancel');
\echo 'DRY-RUN: nincs írás (add -v apply=true)';
\endif

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
