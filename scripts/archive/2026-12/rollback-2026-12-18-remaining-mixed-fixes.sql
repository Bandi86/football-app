-- 2026-12-18 — remaining-mixed-fixes-2026-12-18 visszaállítása.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
-- 1) match_team_relink visszaállítás
WITH a AS (
  SELECT subject_id, detail FROM ops.audit_event
   WHERE action = 'match_team_relink' AND detail->>'policy' = 'remaining-mixed-fixes-2026-12-18'
), upd AS (
  UPDATE core.match m SET home_team_id = (a.detail->'old_row'->>'home_team_id')::uuid,
                         away_team_id = (a.detail->'old_row'->>'away_team_id')::uuid, updated_at = now()
    FROM a WHERE m.id = a.subject_id RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink_rollback', 'match', u.id,
       jsonb_build_object('policy', 'remaining-mixed-fixes-2026-12-18'), now() FROM upd u;

-- 2) Western Sydney W. II + alias visszaállítás
WITH a AS (
  SELECT subject_id, detail FROM ops.audit_event
   WHERE action = 'team_gender_correction' AND detail->>'policy' = 'remaining-mixed-fixes-2026-12-18'
), upd AS (
  UPDATE core.team t SET gender = a.detail->'old_row'->>'gender', branch = a.detail->'old_row'->>'branch'
    FROM a WHERE t.id = a.subject_id RETURNING t.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_gender_correction_rollback', 'team', u.id,
       jsonb_build_object('policy', 'remaining-mixed-fixes-2026-12-18'), now() FROM upd u;

UPDATE identity.alias a
   SET gender = 'female', branch = 'women'
 WHERE a.entity_id = '01a250a5-c15e-70c3-a986-f895e16d1817'::uuid
   AND a.alias = 'Western Sydney W. II'
   AND a.gender = 'male';

-- 3) Lye Town: aliasok vissza, új entitás törlése
UPDATE identity.alias a
   SET entity_id = '01a201f5-23ec-74c2-abe8-d9d787e14b2c'::uuid
 WHERE a.entity_id = '01a28880-0006-7000-8000-000000000006'::uuid
   AND a.gender = 'male';

DELETE FROM core.team t
 WHERE t.id = '01a28880-0006-7000-8000-000000000006'::uuid
   AND NOT EXISTS (SELECT 1 FROM core.match m WHERE m.home_team_id = t.id OR m.away_team_id = t.id);

DELETE FROM core.entity e
 WHERE e.id = '01a28880-0006-7000-8000-000000000006'::uuid
   AND NOT EXISTS (SELECT 1 FROM core.team t WHERE t.entity_id = e.id);

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_entity_create_rollback', 'team', '01a28880-0006-7000-8000-000000000006'::uuid,
       jsonb_build_object('policy', 'remaining-mixed-fixes-2026-12-18'), now()
 WHERE NOT EXISTS (
     SELECT 1 FROM ops.audit_event e WHERE e.subject_id = '01a28880-0006-7000-8000-000000000006'::uuid
        AND e.action = 'team_entity_create_rollback' AND e.detail->>'policy' = 'remaining-mixed-fixes-2026-12-18'
 );
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
