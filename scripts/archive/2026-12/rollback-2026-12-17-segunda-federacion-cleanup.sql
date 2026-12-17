-- Visszaállás: 2026-12-17 Segunda Federación cleanup (kézi relink/új csapatok)
-- Megjegyzés: a CLI-vel végzett team-merge-ek (Valladolid Promesas, Reus,
-- Pena Deportiva, Calvo Sotelo, Salamanca Uds B, Linares, Guadalajara W, MX női
-- párok) visszaállítása az ops.entity_merge_archive payloadból történik.
BEGIN;
UPDATE core.match m
   SET home_team_id = a.old_home_team_id,
       away_team_id = a.old_away_team_id,
       competition_id = a.old_competition_id,
       season_id = a.old_season_id,
       updated_at = now()
  FROM ops.audit_20261217_segunda_cleanup_matches a
 WHERE m.id = a.match_id;

UPDATE identity.alias a
   SET entity_id = (o.old_row->>'entity_id')::uuid
  FROM ops.audit_20261217_segunda_cleanup_objects o
 WHERE o.kind = 'alias_move' AND o.object_id = a.id;

UPDATE identity.source_entity_ref r
   SET entity_id = (o.old_row->>'entity_id')::uuid
  FROM ops.audit_20261217_segunda_cleanup_objects o
 WHERE o.kind = 'source_ref_move' AND o.object_id = r.id;

UPDATE core.entity e
   SET canonical_name = o.old_row->>'canonical_name'
  FROM ops.audit_20261217_segunda_cleanup_objects o
 WHERE o.kind = 'entity_rename' AND o.object_id = e.id;

UPDATE core.team t
   SET name = o.old_row->>'name'
  FROM ops.audit_20261217_segunda_cleanup_objects o
 WHERE o.kind = 'entity_rename' AND o.object_id = t.id;

DELETE FROM identity.source_entity_ref r
 WHERE (r.source_entity_id = 'fm:7859' AND r.entity_id = '01a2a000-0000-7000-8000-000000000001')
    OR (r.source_entity_id = 'espn:22416' AND r.entity_id = '01a2554e-c3b6-72f3-99bb-f1bde65e88b7');

DELETE FROM core.team WHERE id IN ('01a2a000-0000-7000-8000-000000000001','01a2a000-0000-7000-8000-000000000002');
DELETE FROM core.entity WHERE id IN ('01a2a000-0000-7000-8000-000000000001','01a2a000-0000-7000-8000-000000000002');
COMMIT;
