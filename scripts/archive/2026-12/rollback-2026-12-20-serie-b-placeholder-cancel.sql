-- Rollback: 2026-12-20-serie-b-placeholder-cancel.sql
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
UPDATE core.match m
   SET status=(e.detail->'old_row'->>'status'),
       duplicate_placeholder=(e.detail->'old_row'->>'duplicate_placeholder')::boolean,
       updated_at=now()
  FROM ops.audit_event e
 WHERE m.id='01a220da-e276-7135-8e1b-246d9ccddf21'
   AND e.action='duplicate_fixture_cancel' AND e.subject_id=m.id
   AND e.detail->>'policy'='serie-b-placeholder-cancel-2026-12-20';
DELETE FROM ops.audit_event WHERE action='duplicate_fixture_cancel'
   AND subject_id='01a220da-e276-7135-8e1b-246d9ccddf21'
   AND detail->>'policy'='serie-b-placeholder-cancel-2026-12-20';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)'
\endif
COMMIT;
