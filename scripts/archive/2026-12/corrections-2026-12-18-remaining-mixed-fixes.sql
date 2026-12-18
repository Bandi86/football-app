-- 2026-12-18 — maradék vegyes nemű sorok javítása (NSW NPL, Lye Town,
-- Husqvarna, Western Sydney W. II).
-- Policy: remaining-mixed-fixes-2026-12-18
--
-- 1) Western Sydney W. II (01a250a5-c15e-70c3-a986-f895e16d1817): a férfi
--    NSW NPL / State Leagues csapat (153/154 meccse férfi ellenfél ellen)
--    tévesen female/women -> male/senior; a female kontextusú aliasát is.
-- 2) 2026-07-25 NWS Spirit (női)-Western Sydney W. II: a hazai csapat a
--    férfi NWS Spirit (01a250a5-b8b2-74b3-b7c2-bc40997dff4e) -> relink.
-- 3) 2026-08-27 Svenska Cupen Husqvarna FF (W)-GAIS: a hazai csapat a férfi
--    Husqvarna (01a25bff-9d6e-7035-a868-53cfd1c566ad) -> relink.
-- 4) Lye Town W (01a201f5-23ec-74c2-abe8-d9d787e14b2c): a 14 férfi ellenfél
--    elleni FA Cup / English FA Cup Qualifying meccs a férfi Lye Town
--    entitásra kerül (új entitás: 01a28880-0006-7000-8000-000000000006);
--    a női Lye Town W entitás a 4 női ellenfél elleni meccsel marad.
--
-- FUTTATÁS: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 [-v apply=true] -f <ez>
-- VISSZAÁLLÍTÁS: scripts/archive/2026-12/rollback-2026-12-18-remaining-mixed-fixes.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

-- 1) Western Sydney W. II nem-javítás + alias kontextus
CREATE TEMP TABLE ws_old ON COMMIT DROP AS
SELECT t.id, to_jsonb(t) AS old_row
  FROM core.team t
 WHERE t.id = '01a250a5-c15e-70c3-a986-f895e16d1817'::uuid
   AND t.gender = 'female';

SELECT count(*) AS ws_cel FROM ws_old;

UPDATE core.team t SET gender = 'male', branch = 'senior' FROM ws_old o WHERE t.id = o.id;

UPDATE identity.alias a
   SET gender = 'male', branch = 'senior'
 WHERE a.entity_id = '01a250a5-c15e-70c3-a986-f895e16d1817'::uuid
   AND a.gender = 'female';

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_gender_correction', 'team', o.id,
       jsonb_build_object(
           'policy', 'remaining-mixed-fixes-2026-12-18',
           'reason', 'Western Sydney W. II férfi NSW NPL / State Leagues csapat; female/women -> male/senior (alias kontextussal)',
           'old_row', o.old_row
       ), now()
  FROM ws_old o
 WHERE NOT EXISTS (
     SELECT 1 FROM ops.audit_event e WHERE e.subject_id = o.id
        AND e.action = 'team_gender_correction' AND e.detail->>'policy' = 'remaining-mixed-fixes-2026-12-18'
 );

-- 2) NWS Spirit 2026-07-25 hazai relink
CREATE TEMP TABLE nws_target ON COMMIT DROP AS
SELECT m.id, m.home_team_id AS old_home, m.away_team_id AS old_away, to_jsonb(m) AS old_row
  FROM core.match m
 WHERE m.id = '01a250a6-ef2d-7261-83db-40e6b13f9d11'::uuid
   AND m.home_team_id = '01a255e7-3756-735d-8797-98180d1933c1'::uuid;

UPDATE core.match m SET home_team_id = '01a250a5-b8b2-74b3-b7c2-bc40997dff4e'::uuid, updated_at = now()
  FROM nws_target t WHERE m.id = t.id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', t.id,
       jsonb_build_object(
           'policy', 'remaining-mixed-fixes-2026-12-18',
           'reason', 'NSW NPL 2026-07-25: NWS Spirit (női) -> férfi NWS Spirit',
           'old_home_team_id', t.old_home, 'old_away_team_id', t.old_away,
           'new_home_team_id', '01a250a5-b8b2-74b3-b7c2-bc40997dff4e', 'new_away_team_id', t.old_away,
           'old_row', t.old_row
       ), now()
  FROM nws_target t
 WHERE NOT EXISTS (
     SELECT 1 FROM ops.audit_event e WHERE e.subject_id = t.id
        AND e.action = 'match_team_relink' AND e.detail->>'policy' = 'remaining-mixed-fixes-2026-12-18'
 );

-- 3) Husqvarna 2026-08-27 hazai relink
CREATE TEMP TABLE husq_target ON COMMIT DROP AS
SELECT m.id, m.home_team_id AS old_home, m.away_team_id AS old_away, to_jsonb(m) AS old_row
  FROM core.match m
 WHERE m.id = '01a212ab-b93b-77d6-a52e-2ea5359521ce'::uuid
   AND m.home_team_id = '01a20c90-6d37-71fd-aa2a-f34544dbee2b'::uuid;

UPDATE core.match m SET home_team_id = '01a25bff-9d6e-7035-a868-53cfd1c566ad'::uuid, updated_at = now()
  FROM husq_target t WHERE m.id = t.id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', t.id,
       jsonb_build_object(
           'policy', 'remaining-mixed-fixes-2026-12-18',
           'reason', 'Svenska Cupen 2026-08-27: Husqvarna FF (W) -> férfi Husqvarna',
           'old_home_team_id', t.old_home, 'old_away_team_id', t.old_away,
           'new_home_team_id', '01a25bff-9d6e-7035-a868-53cfd1c566ad', 'new_away_team_id', t.old_away,
           'old_row', t.old_row
       ), now()
  FROM husq_target t
 WHERE NOT EXISTS (
     SELECT 1 FROM ops.audit_event e WHERE e.subject_id = t.id
        AND e.action = 'match_team_relink' AND e.detail->>'policy' = 'remaining-mixed-fixes-2026-12-18'
 );

-- 4) Lye Town férfi entitás + 14 férfi ellenfél elleni meccs átkötése
INSERT INTO core.entity (id, kind, canonical_name, country_id)
SELECT '01a28880-0006-7000-8000-000000000006'::uuid, 'team', 'Lye Town', country_id
  FROM core.team WHERE id = '01a201f5-23ec-74c2-abe8-d9d787e14b2c'::uuid
ON CONFLICT (id) DO NOTHING;

INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch, active)
SELECT '01a28880-0006-7000-8000-000000000006'::uuid, '01a28880-0006-7000-8000-000000000006'::uuid, country_id,
       'Lye Town', 'male', 'senior', 'senior', true
  FROM core.team WHERE id = '01a201f5-23ec-74c2-abe8-d9d787e14b2c'::uuid
ON CONFLICT (id) DO NOTHING;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_entity_create', 'team', '01a28880-0006-7000-8000-000000000006'::uuid,
       jsonb_build_object(
           'policy', 'remaining-mixed-fixes-2026-12-18',
           'reason', 'Lye Town férfi csapat szétválasztása a női Lye Town W entitástól (FA Cup Qualifying férfi meccsek)',
           'team_id', '01a28880-0006-7000-8000-000000000006', 'name', 'Lye Town',
           'gender', 'male', 'branch', 'senior'
       ), now()
 WHERE NOT EXISTS (
     SELECT 1 FROM ops.audit_event e WHERE e.subject_id = '01a28880-0006-7000-8000-000000000006'::uuid
        AND e.action = 'team_entity_create' AND e.detail->>'policy' = 'remaining-mixed-fixes-2026-12-18'
 );

-- férfi kontextusú aliasok átmozgatása
UPDATE identity.alias a
   SET entity_id = '01a28880-0006-7000-8000-000000000006'::uuid
 WHERE a.entity_id = '01a201f5-23ec-74c2-abe8-d9d787e14b2c'::uuid
   AND a.gender = 'male';

-- férfi ellenfél elleni meccsek átkötése (Lye Town W oldal -> új férfi Lye Town)
CREATE TEMP TABLE lye_target ON COMMIT DROP AS
SELECT m.id, m.home_team_id AS old_home, m.away_team_id AS old_away, to_jsonb(m) AS old_row
  FROM core.match m
  JOIN core.team opp ON opp.id = CASE
      WHEN m.home_team_id = '01a201f5-23ec-74c2-abe8-d9d787e14b2c'::uuid THEN m.away_team_id
      ELSE m.home_team_id END
 WHERE (m.home_team_id = '01a201f5-23ec-74c2-abe8-d9d787e14b2c'::uuid
        OR m.away_team_id = '01a201f5-23ec-74c2-abe8-d9d787e14b2c'::uuid)
   AND opp.gender = 'male';

SELECT count(*) AS lye_cel FROM lye_target;

UPDATE core.match m
   SET home_team_id = CASE WHEN m.home_team_id = '01a201f5-23ec-74c2-abe8-d9d787e14b2c'::uuid
                           THEN '01a28880-0006-7000-8000-000000000006'::uuid ELSE m.home_team_id END,
       away_team_id = CASE WHEN m.away_team_id = '01a201f5-23ec-74c2-abe8-d9d787e14b2c'::uuid
                           THEN '01a28880-0006-7000-8000-000000000006'::uuid ELSE m.away_team_id END,
       updated_at = now()
  FROM lye_target t WHERE m.id = t.id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', t.id,
       jsonb_build_object(
           'policy', 'remaining-mixed-fixes-2026-12-18',
           'reason', 'Lye Town férfi/női szétválasztás: férfi ellenfél elleni FA Cup meccs -> új férfi Lye Town entitás',
           'old_home_team_id', t.old_home, 'old_away_team_id', t.old_away,
           'new_home_team_id', CASE WHEN t.old_home = '01a201f5-23ec-74c2-abe8-d9d787e14b2c'::uuid THEN '01a28880-0006-7000-8000-000000000006'::uuid ELSE t.old_home END,
           'new_away_team_id', CASE WHEN t.old_away = '01a201f5-23ec-74c2-abe8-d9d787e14b2c'::uuid THEN '01a28880-0006-7000-8000-000000000006'::uuid ELSE t.old_away END,
           'old_row', t.old_row
       ), now()
  FROM lye_target t
 WHERE NOT EXISTS (
     SELECT 1 FROM ops.audit_event e WHERE e.subject_id = t.id
        AND e.action = 'match_team_relink' AND e.detail->>'policy' = 'remaining-mixed-fixes-2026-12-18'
 );

SELECT 'Lye Town noi meccsek' AS check, count(*) FROM core.match m JOIN core.team opp ON opp.id = CASE WHEN m.home_team_id='01a201f5-23ec-74c2-abe8-d9d787e14b2c' THEN m.away_team_id ELSE m.home_team_id END WHERE (m.home_team_id='01a201f5-23ec-74c2-abe8-d9d787e14b2c' OR m.away_team_id='01a201f5-23ec-74c2-abe8-d9d787e14b2c') AND opp.gender='female'
UNION ALL SELECT 'Lye Town ferfi meccsek', count(*) FROM core.match WHERE home_team_id='01a28880-0006-7000-8000-000000000006' OR away_team_id='01a28880-0006-7000-8000-000000000006';

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
