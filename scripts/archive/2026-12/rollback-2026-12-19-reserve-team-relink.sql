-- Visszaállás: 2026-12-19 reserve-team-relink-2026-12-19
BEGIN;
SET LOCAL search_path = public, core, ops, identity;

UPDATE core.match m
   SET home_team_id = a.old_home_team_id,
       away_team_id = a.old_away_team_id,
       updated_at = now()
  FROM ops.audit_20261219_reserve_cleanup_matches a
 WHERE m.id = a.match_id;

UPDATE identity.alias a
   SET entity_id = (o.old_row->>'entity_id')::uuid
  FROM ops.audit_20261219_reserve_cleanup_objects o
 WHERE o.kind = 'alias_move' AND o.object_id = a.id;

DELETE FROM ops.audit_event e
 WHERE e.action IN ('match_team_relink', 'alias_entity_move')
   AND e.detail->>'policy' = 'reserve-team-relink-2026-12-19';

COMMIT;
