-- Visszaállás: 2026-12-17 nullid competition fix (4 ritka meccs)
BEGIN;
UPDATE core.match m
   SET competition_id = a.old_competition_id,
       season_id = a.old_season_id,
       updated_at = now()
  FROM ops.audit_20261217_nullid_comp_fix a
 WHERE m.id = a.match_id;
COMMIT;
