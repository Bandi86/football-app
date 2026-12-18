-- 2026-12-18 — ncaaw-soccer-gender-relink-2026-12-18 visszaállítása.
-- Visszaállítja a meccsek régi home/away_team_id-jét az audit old_row-jából,
-- majd törli a script által létrehozott 3 női csapatot/entitást.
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
     AND detail->>'policy' = 'ncaaw-soccer-gender-relink-2026-12-18'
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
       jsonb_build_object('policy', 'ncaaw-soccer-gender-relink-2026-12-18'), now()
  FROM upd u;

DELETE FROM core.team t
 WHERE t.id IN (
     '01a28880-0001-7000-8000-000000000001'::uuid,
     '01a28880-0002-7000-8000-000000000002'::uuid,
     '01a28880-0003-7000-8000-000000000003'::uuid)
   AND NOT EXISTS (SELECT 1 FROM core.match m WHERE m.home_team_id = t.id OR m.away_team_id = t.id);

DELETE FROM core.entity e
 WHERE e.id IN (
     '01a28880-0001-7000-8000-000000000001'::uuid,
     '01a28880-0002-7000-8000-000000000002'::uuid,
     '01a28880-0003-7000-8000-000000000003'::uuid)
   AND NOT EXISTS (SELECT 1 FROM core.team t WHERE t.entity_id = e.id);

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_entity_create_rollback', 'team', v.id,
       jsonb_build_object('policy', 'ncaaw-soccer-gender-relink-2026-12-18'), now()
  FROM (VALUES
    ('01a28880-0001-7000-8000-000000000001'::uuid),
    ('01a28880-0002-7000-8000-000000000002'::uuid),
    ('01a28880-0003-7000-8000-000000000003'::uuid)
  ) AS v(id)
 WHERE NOT EXISTS (SELECT 1 FROM core.entity e WHERE e.id = v.id)
   AND NOT EXISTS (
       SELECT 1 FROM ops.audit_event x
        WHERE x.subject_id = v.id
          AND x.action = 'team_entity_create_rollback'
          AND x.detail->>'policy' = 'ncaaw-soccer-gender-relink-2026-12-18'
   );
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
