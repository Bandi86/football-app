-- Visszaállás: 2026-12-17 Liga MX Femenil XX relink + Apertura meccs-mozgatás
-- A dedupe pair és team-merge műveletek az ops.dedupe_archive, illetve
-- ops.entity_merge_archive payloadból állíthatók vissza.
BEGIN;
UPDATE core.match m
   SET home_team_id = a.old_home_team_id,
       away_team_id = a.old_away_team_id,
       updated_at = now()
  FROM ops.audit_20261217_ligamx_relink a
 WHERE m.id = a.match_id;

UPDATE core.match m
   SET competition_id = a.old_competition_id,
       season_id = a.old_season_id,
       updated_at = now()
  FROM ops.audit_20261217_ligamx_comp_move a
 WHERE m.id = a.match_id;
COMMIT;
