-- Rollback: 2026-12-20-season-label-consolidation.sql
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
UPDATE core.match m
   SET season_id = e.detail->>'old_season_id', updated_at=now()
  FROM ops.audit_event e, jsonb_array_elements_text(e.detail->'moved_match_ids') mid
 WHERE e.action='match_season_move' AND e.subject_kind='competition'
   AND e.detail->>'policy'='season-label-consolidation-2026-12-20'
   AND m.id = mid::uuid;
DELETE FROM ops.audit_event
 WHERE action='match_season_move'
   AND detail->>'policy'='season-label-consolidation-2026-12-20';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)'
\endif
COMMIT;
