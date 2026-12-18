-- 2026-12-18 — small-gender-fixes-2026-12-18 visszaállítása.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
-- 1) match_team_relink visszaállítása (Luxembourg + Sandvikens meccsek)
WITH a AS (
  SELECT subject_id, detail
    FROM ops.audit_event
   WHERE action = 'match_team_relink'
     AND detail->>'policy' = 'small-gender-fixes-2026-12-18'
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
       jsonb_build_object('policy', 'small-gender-fixes-2026-12-18'), now()
  FROM upd u;

-- 2) H&W Welders
WITH a AS (
  SELECT subject_id, detail
    FROM ops.audit_event
   WHERE action = 'team_gender_correction'
     AND detail->>'policy' = 'small-gender-fixes-2026-12-18'
), upd AS (
  UPDATE core.team t
     SET gender = a.detail->'old_row'->>'gender',
         branch = a.detail->'old_row'->>'branch'
    FROM a
   WHERE t.id = a.subject_id
  RETURNING t.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_gender_correction_rollback', 'team', u.id,
       jsonb_build_object('policy', 'small-gender-fixes-2026-12-18'), now()
  FROM upd u;

-- 3) Sandvikens aux visszaállítás (aliasok, tabella, statisztika)
UPDATE identity.alias a
   SET entity_id = '01a1fb4c-c625-7789-b628-e3c887e81d8b'::uuid
 WHERE a.entity_id = '01a28880-0005-7000-8000-000000000005'::uuid
   AND a.gender = 'male';

UPDATE core.standing st
   SET team_id = '01a1fb4c-c625-7789-b628-e3c887e81d8b'::uuid
  FROM core.season s JOIN core.competition c ON c.id = s.competition_id
 WHERE st.season_id = s.id
   AND st.team_id = '01a28880-0005-7000-8000-000000000005'::uuid
   AND c.name <> 'Elitettan';

UPDATE fact.season_team_stats st
   SET team_id = '01a1fb4c-c625-7789-b628-e3c887e81d8b'::uuid
  FROM core.season s JOIN core.competition c ON c.id = s.competition_id
 WHERE st.season_id = s.id
   AND st.team_id = '01a28880-0005-7000-8000-000000000005'::uuid
   AND c.name <> 'Elitettan';

-- 4) a létrehozott Sandvikens férfi entitás törlése
DELETE FROM core.team t
 WHERE t.id = '01a28880-0005-7000-8000-000000000005'::uuid
   AND NOT EXISTS (SELECT 1 FROM core.match m WHERE m.home_team_id = t.id OR m.away_team_id = t.id);

DELETE FROM core.entity e
 WHERE e.id = '01a28880-0005-7000-8000-000000000005'::uuid
   AND NOT EXISTS (SELECT 1 FROM core.team t WHERE t.entity_id = e.id);

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_entity_create_rollback', 'team', '01a28880-0005-7000-8000-000000000005'::uuid,
       jsonb_build_object('policy', 'small-gender-fixes-2026-12-18'), now()
 WHERE NOT EXISTS (
     SELECT 1 FROM ops.audit_event e
      WHERE e.subject_id = '01a28880-0005-7000-8000-000000000005'::uuid
        AND e.action = 'team_entity_create_rollback'
        AND e.detail->>'policy' = 'small-gender-fixes-2026-12-18'
 );
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
