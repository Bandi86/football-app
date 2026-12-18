-- 2026-12-18 — orphaned-conflict-cleanup-2026-12-18 visszaállítása.
-- A conflict_resolve_orphaned audit old_row-jából visszaállítja az
-- unresolved állapotot (status, winner_observation_id, resolved_at,
-- resolution_reason).
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
WITH a AS (
  SELECT (detail->>'conflict_id')::uuid AS conflict_id, detail
    FROM ops.audit_event
   WHERE action = 'conflict_resolve_orphaned'
     AND detail->>'policy' = 'orphaned-conflict-cleanup-2026-12-18'
), upd AS (
  UPDATE fact.conflict c
     SET status = a.detail->'old_row'->>'status',
         winner_observation_id = (a.detail->'old_row'->>'winner_observation_id')::uuid,
         resolved_at = (a.detail->'old_row'->>'resolved_at')::timestamptz,
         resolution_reason = a.detail->'old_row'->>'resolution_reason'
    FROM a
   WHERE c.id = a.conflict_id
     AND c.status = 'resolved_auto'
  RETURNING c.id, c.subject_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'conflict_resolve_orphaned_rollback', 'match', u.subject_id,
       jsonb_build_object(
           'policy', 'orphaned-conflict-cleanup-2026-12-18',
           'conflict_id', u.id
       ), now()
  FROM upd u;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
