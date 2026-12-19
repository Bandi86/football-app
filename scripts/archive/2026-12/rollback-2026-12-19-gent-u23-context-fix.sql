-- Visszaállás: 2026-12-19 gent-u23-context-2026-12-19
-- (a merge visszabontása után futtatandó; a törölt team sor visszaállítása a
--  ops.entity_merge_archive payloadjából történik)
BEGIN;
SET LOCAL search_path = public, core, ops, identity;

UPDATE core.team t
   SET age_group = a.old_row->>'age_group',
       branch = a.old_row->>'branch'
  FROM ops.audit_20261219_team_context_fix a
 WHERE t.id = a.team_id;

DELETE FROM ops.audit_event e
 WHERE e.action = 'team_attribute_correction'
   AND e.detail->>'policy' = 'gent-u23-context-2026-12-19';

COMMIT;
