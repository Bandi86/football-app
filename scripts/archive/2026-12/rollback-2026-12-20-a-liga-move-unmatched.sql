-- Rollback: 2026-12-20-a-liga-move-unmatched.sql
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
UPDATE core.match m
   SET competition_id=(e.detail->'old_row'->>'competition_id')::uuid,
       season_id=(e.detail->'old_row'->>'season_id')::uuid, updated_at=now()
  FROM ops.audit_event e
 WHERE m.id='01a25586-2a69-76bf-88e3-214591dcfb0f'
   AND e.action='match_competition_move' AND e.subject_id=m.id
   AND e.detail->>'policy'='a-liga-move-unmatched-2026-12-20';
DELETE FROM ops.audit_event WHERE action='match_competition_move' AND subject_id='01a25586-2a69-76bf-88e3-214591dcfb0f'
   AND detail->>'policy'='a-liga-move-unmatched-2026-12-20';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)'
\endif
COMMIT;
