-- 2026-12-18 — wwc-concacaf-history-gender-relink-2026-12-18 visszaállítása.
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
     AND detail->>'policy' = 'wwc-concacaf-history-gender-relink-2026-12-18'
), upd AS (
  UPDATE core.match m
     SET home_team_id = (a.detail->'old_row'->>'home_team_id')::uuid,
         away_team_id = (a.detail->'old_row'->>'away_team_id')::uuid,
         updated_at = now()
    FROM a
   WHERE m.id = a.subject_id
  RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink_rollback', 'match', u.id,
       jsonb_build_object('policy', 'wwc-concacaf-history-gender-relink-2026-12-18'), now()
  FROM upd u;

CREATE TEMP TABLE created AS
SELECT DISTINCT (detail->>'team_id')::uuid AS team_id
  FROM ops.audit_event
 WHERE action = 'team_entity_create'
   AND detail->>'policy' = 'wwc-concacaf-history-gender-relink-2026-12-18';

DELETE FROM core.team t
 USING created c
 WHERE t.id = c.team_id
   AND NOT EXISTS (SELECT 1 FROM core.match m WHERE m.home_team_id = t.id OR m.away_team_id = t.id);

DELETE FROM core.entity e
 USING created c
 WHERE e.id = c.team_id
   AND NOT EXISTS (SELECT 1 FROM core.team t WHERE t.entity_id = e.id);

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_entity_create_rollback', 'team', c.team_id,
       jsonb_build_object('policy', 'wwc-concacaf-history-gender-relink-2026-12-18'), now()
  FROM created c
 WHERE NOT EXISTS (SELECT 1 FROM core.entity e WHERE e.id = c.team_id)
   AND NOT EXISTS (
       SELECT 1 FROM ops.audit_event x
        WHERE x.subject_id = c.team_id
          AND x.action = 'team_entity_create_rollback'
          AND x.detail->>'policy' = 'wwc-concacaf-history-gender-relink-2026-12-18'
   );
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
