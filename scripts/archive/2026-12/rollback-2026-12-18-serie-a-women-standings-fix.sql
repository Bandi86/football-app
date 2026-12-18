-- 2026-12-18 — serie-a-women-standings-fix-2026-12-18 visszaállítása.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;
\if :apply
WITH a AS (
    SELECT subject_id AS team_id, detail
      FROM ops.audit_event
     WHERE action = 'standing_team_cleanup'
       AND detail->>'policy' = 'serie-a-women-standings-fix-2026-12-18'
       AND detail->>'op' = 'delete_wrong_gender'
     ORDER BY created_at DESC
     LIMIT 1
), restored AS (
    INSERT INTO core.standing (season_id, team_id, position, source_id, captured_at)
    SELECT (a.detail->'old_row'->>'season_id')::uuid,
           (a.detail->'old_row'->>'team_id')::uuid,
           (a.detail->'old_row'->>'position')::smallint,
           (a.detail->'old_row'->>'source_id')::uuid,
           (a.detail->'old_row'->>'captured_at')::timestamptz
      FROM a
    ON CONFLICT (season_id, team_id) DO NOTHING
    RETURNING team_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'standing_team_cleanup_rollback', 'season_team', r.team_id,
       jsonb_build_object('policy', 'serie-a-women-standings-fix-2026-12-18', 'op', 'restore'), now()
  FROM restored r;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
