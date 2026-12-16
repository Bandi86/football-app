-- 2026-12-16 — liga-f-2026-27-reassign-2026-12-16 visszaállítása.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
WITH a AS (
  SELECT * FROM ops.audit_event
   WHERE action = 'match_competition_reassign'
     AND detail->>'policy' = 'liga-f-2026-27-reassign-2026-12-16'
), upd AS (
  UPDATE core.match m
     SET competition_id = (a.detail->'old_row'->>'competition_id')::uuid,
         season_id = (a.detail->'old_row'->>'season_id')::uuid,
         updated_at = now()
    FROM a WHERE m.id = a.subject_id
  RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_competition_reassign_rollback', 'match', u.id,
       jsonb_build_object('policy', 'liga-f-2026-27-reassign-2026-12-16'), now() FROM upd u;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
