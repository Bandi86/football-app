-- Rollback: 2026-12-22-belgian-bleed-revert.sql
-- A 3 auditált match_competition_reassign sort visszaállítja az old_row
-- competition_id/season_id értékeire, majd törli a policy audit sorait.
-- Megjegyzés: a kapcsolódó 3 dedupe pair (v1 date_only áldozatok) visszaállítása
-- nem része ennek a scriptnek; azok payloadja az ops.dedupe_archive-ban van.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
UPDATE core.match m
   SET competition_id = (e.detail->'old_row'->>'competition_id')::uuid,
       season_id = (e.detail->'old_row'->>'season_id')::uuid,
       updated_at = now()
  FROM ops.audit_event e
 WHERE e.subject_kind = 'match'
   AND e.action = 'match_competition_reassign'
   AND e.detail->>'policy' = 'belgian-bleed-revert-2026-12-22'
   AND e.subject_id = m.id;

DELETE FROM ops.audit_event
 WHERE subject_kind = 'match'
   AND action = 'match_competition_reassign'
   AND detail->>'policy' = 'belgian-bleed-revert-2026-12-22';
\else
SELECT subject_id, detail->'old_row'->>'competition_id' AS revert_competition_id,
       detail->'old_row'->>'season_id' AS revert_season_id
  FROM ops.audit_event
 WHERE subject_kind = 'match'
   AND action = 'match_competition_reassign'
   AND detail->>'policy' = 'belgian-bleed-revert-2026-12-22'
 ORDER BY subject_id;
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
