-- 2026-12-16 — v1-foreign-club-relink-2026-12-16 visszaállítása.
-- A legkorábbi match_team_relink audit old_row-jából állítja vissza a meccs
-- mindkét csapat-hivatkozását (az első esemény még a teljes eredeti sort tartja).
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
WITH a AS (
  SELECT DISTINCT ON (subject_id) subject_id, detail
    FROM ops.audit_event
   WHERE action = 'match_team_relink'
     AND detail->>'policy' = 'v1-foreign-club-relink-2026-12-16'
   ORDER BY subject_id, created_at ASC
), upd AS (
  UPDATE core.match m
     SET home_team_id = (a.detail->'old_row'->>'home_team_id')::uuid,
         away_team_id = (a.detail->'old_row'->>'away_team_id')::uuid,
         updated_at = now()
    FROM a WHERE m.id = a.subject_id
  RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink_rollback', 'match', u.id,
       jsonb_build_object('policy', 'v1-foreign-club-relink-2026-12-16'), now() FROM upd u;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
