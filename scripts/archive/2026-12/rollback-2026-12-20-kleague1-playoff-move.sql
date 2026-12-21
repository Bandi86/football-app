-- Rollback: 2026-12-20-kleague1-playoff-move.sql
-- Policy: kleague1-playoff-move-2026-12-20
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
UPDATE core.match m
   SET competition_id='01a1fb68-1a68-76fa-be04-78673cbeea1a',
       season_id='01a1fb68-1a68-76fa-be04-7868a3a7a8f9', updated_at=now()
 WHERE m.id IN ('01a25980-7544-763f-9664-e2ee7f7c638a',
                '01a268f5-f3c5-71d0-ad5a-61fc2eb6dd81');
DELETE FROM ops.audit_event
 WHERE action='match_move_competition'
   AND detail->>'policy'='kleague1-playoff-move-2026-12-20';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
