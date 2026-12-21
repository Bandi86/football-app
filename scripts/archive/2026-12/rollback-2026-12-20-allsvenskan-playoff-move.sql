-- Rollback: 2026-12-20-allsvenskan-playoff-move.sql
-- Policy: allsvenskan-playoff-move-2026-12-20
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
UPDATE core.match m
   SET competition_id='01a1fa06-0be7-7731-9f55-bd008595d9ea'::uuid,
       season_id='01a245ad-707f-751c-bc31-e1c5dc2b7185'::uuid,
       updated_at=now()
 WHERE m.id='01a1fd96-1811-7311-a869-c56db0ea13be'::uuid;
DELETE FROM ops.audit_event WHERE detail->>'policy'='allsvenskan-playoff-move-2026-12-20';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
