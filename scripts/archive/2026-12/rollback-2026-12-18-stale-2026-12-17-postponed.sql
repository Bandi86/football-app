-- 2026-12-18 — stale-2026-12-17-postponed-2026-12-18 visszaállítása.
-- A match_status_fix audit old_row-jából visszaállítja a 'scheduled' státuszt.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
WITH a AS (
  SELECT subject_id, detail
    FROM ops.audit_event
   WHERE action = 'match_status_fix'
     AND detail->>'policy' = 'stale-2026-12-17-postponed-2026-12-18'
), upd AS (
  UPDATE core.match m
     SET status = a.detail->'old_row'->>'status', updated_at = now()
    FROM a
   WHERE m.id = a.subject_id
     AND m.status = 'postponed'
  RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_status_fix_rollback', 'match', u.id,
       jsonb_build_object('policy', 'stale-2026-12-17-postponed-2026-12-18'), now()
  FROM upd u;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
