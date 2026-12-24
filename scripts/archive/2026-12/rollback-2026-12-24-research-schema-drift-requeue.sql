-- Rollback: corrections-2026-12-24-research-schema-drift-requeue.sql
-- A 2 research jobot visszaállítja failed állapotba az audit old_row alapján,
-- majd törli a policy audit sorokat.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
SET LOCAL search_path = public, ops;

\if :apply
UPDATE ops.job j
   SET status = (e.detail->'old_row'->>'status'),
       last_error = e.detail->'old_row'->>'last_error'
  FROM ops.audit_event e
 WHERE e.action = 'job_requeue'
   AND e.detail->>'policy' = 'research-schema-drift-requeue-2026-12-24'
   AND e.subject_id = j.id;

DELETE FROM ops.audit_event
 WHERE detail->>'policy' = 'research-schema-drift-requeue-2026-12-24';
\else
SELECT subject_id, detail->'old_row'->>'status' AS revert_status,
       detail->'old_row'->>'last_error' AS revert_error
  FROM ops.audit_event
 WHERE detail->>'policy' = 'research-schema-drift-requeue-2026-12-24';
\echo 'DRY-RUN: nincs írás (add -v apply=true)';
\endif

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
