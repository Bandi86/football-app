-- Rollback: 2026-12-22-tokushima-celeste-relink.sql
-- A 2016-08-27 Emperor Cup meccs away_team_id-jét visszaállítja a
-- match_team_relink audit old_row alapján, majd törli a policy audit sorát.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
UPDATE core.match m
   SET away_team_id = (e.detail->'old_row'->>'away_team_id')::uuid,
       updated_at = now()
  FROM ops.audit_event e
 WHERE e.subject_kind = 'match'
   AND e.action = 'match_team_relink'
   AND e.detail->>'policy' = 'tokushima-celeste-relink-2026-12-22'
   AND e.subject_id = m.id;

DELETE FROM ops.audit_event
 WHERE subject_kind = 'match'
   AND action = 'match_team_relink'
   AND detail->>'policy' = 'tokushima-celeste-relink-2026-12-22';
\else
SELECT subject_id, detail->'old_row'->>'away_team_id' AS revert_away_team_id
  FROM ops.audit_event
 WHERE subject_kind = 'match'
   AND action = 'match_team_relink'
   AND detail->>'policy' = 'tokushima-celeste-relink-2026-12-22'
 ORDER BY subject_id;
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
