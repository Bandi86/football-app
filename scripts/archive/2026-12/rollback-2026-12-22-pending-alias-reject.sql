-- Rollback: 2026-12-22-pending-alias-reject.sql
-- A 4 alias statusát visszaállítja 'pending'-re az alias_reject audit
-- old_row alapján, majd törli a policy audit sorait.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
UPDATE identity.alias a
   SET status = e.detail->'old_row'->>'status',
       reviewed_by = NULL,
       reviewed_at = NULL
  FROM ops.audit_event e
 WHERE e.subject_kind = 'alias'
   AND e.action = 'alias_reject'
   AND e.detail->>'policy' = 'pending-alias-reject-2026-12-22'
   AND e.subject_id = a.id;

DELETE FROM ops.audit_event
 WHERE subject_kind = 'alias'
   AND action = 'alias_reject'
   AND detail->>'policy' = 'pending-alias-reject-2026-12-22';
\else
SELECT subject_id, detail->>'alias' AS alias, detail->'old_row'->>'status' AS revert_status
  FROM ops.audit_event
 WHERE subject_kind = 'alias'
   AND action = 'alias_reject'
   AND detail->>'policy' = 'pending-alias-reject-2026-12-22'
 ORDER BY alias;
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
