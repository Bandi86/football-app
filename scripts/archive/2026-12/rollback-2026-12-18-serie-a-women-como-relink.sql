-- 2026-12-18 — serie-a-women-como-relink-2026-12-18 visszaállítása.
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
   WHERE action = 'match_team_relink'
     AND detail->>'policy' = 'serie-a-women-como-relink-2026-12-18'
), upd AS (
  UPDATE core.match m
     SET home_team_id = (a.detail->'old_row'->>'home_team_id')::uuid,
         updated_at = now()
    FROM a
   WHERE m.id = a.subject_id
     AND m.home_team_id = (a.detail->>'new_home_team_id')::uuid
  RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink_rollback', 'match', u.id,
       jsonb_build_object('policy', 'serie-a-women-como-relink-2026-12-18'), now()
  FROM upd u;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
