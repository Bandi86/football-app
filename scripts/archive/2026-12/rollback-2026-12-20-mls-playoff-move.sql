-- Rollback: 2026-12-20-mls-playoff-move.sql
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
UPDATE core.match m
   SET competition_id=(e.detail->'old_row'->>'competition_id')::uuid,
       season_id=(e.detail->'old_row'->>'season_id')::uuid,
       updated_at=now()
  FROM ops.audit_event e
 WHERE e.action='match_move_competition'
   AND e.detail->>'policy'='mls-playoff-move-2026-12-20'
   AND e.subject_id=m.id;
DELETE FROM ops.audit_event
 WHERE action='match_move_competition' AND detail->>'policy'='mls-playoff-move-2026-12-20';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
