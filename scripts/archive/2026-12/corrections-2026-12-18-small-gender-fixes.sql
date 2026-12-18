-- 2026-12-18 — kisebb nemi/entitás-javítások: Luxembourg U19 (női) relink,
-- H&W Welders nem-javítás, Sandvikens IF férfi/női szétválasztás.
-- Policy: small-gender-fixes-2026-12-18
--
-- 1) Qualification Round 1 League B, 2026-11-29: Luxembourg U19 (férfi)
--    -> Luxembourg U19 (női) (01a26994-56e6-735e-ac28-27d27209012f) a
--    01a22601-da07-71fc-b12f-e2abf2ff64ed meccsen.
--    (A 2026-12-02-i Hungary Women U19–Luxembourg U19 férfi sor külön
--    dedupe pair-ral a női Hungary U19 (női)–Luxembourg U19 (női) sorba
--    kerül; ott nem relink kell.)
-- 2) H&W Welders (01a207b9-0cce-77c7-a146-60393cec5d0a): a női ágú
--    csapat-entitás valójában a férfi NIFL Championship / League Cup
--    csapat -> gender female->male, branch women->senior.
-- 3) Sandvikens IF (01a1fb4c-c625-7789-b628-e3c887e81d8b, female/women):
--    egy entitás alatt volt 371 férfi meccs (Ettan 2012–2023, Superettan
--    2024–2026, Svenska Cupen, 1 barátságos) és 14 női Elitettan meccs.
--    Új férfi entitás: 01a28880-0005-7000-8000-000000000005
--    (Sandvikens IF, SE, male/senior/senior); a férfi kontextusú aliasok,
--    a nem-Elitettan meccsek, a Superettan-tabella (2026/27) és a nem-
--    Elitettan szezon-statisztikák (11 sor) átkerülnek az új férfi
--    entitásra; a régi entitás a női Elitettan csapat marad.
--
-- FUTTATÁS: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 [-v apply=true] -f <ez>
-- VISSZAÁLLÍTÁS: scripts/archive/2026-12/rollback-2026-12-18-small-gender-fixes.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

-- ---------------------------------------------------------------------------
-- 1) Luxembourg U19 (női) relink (2026-11-29)
-- ---------------------------------------------------------------------------
CREATE TEMP TABLE lux_target ON COMMIT DROP AS
SELECT m.id, m.home_team_id AS old_home, m.away_team_id AS old_away, to_jsonb(m) AS old_row
  FROM core.match m
 WHERE m.id = '01a22601-da07-71fc-b12f-e2abf2ff64ed'::uuid
   AND m.home_team_id = '01a22601-d9f6-7525-ae73-8b63ed387cdc'::uuid
   AND EXISTS (SELECT 1 FROM core.team t
                WHERE t.id = '01a26994-56e6-735e-ac28-27d27209012f'::uuid
                  AND t.gender = 'female');

SELECT count(*) AS lux_cel FROM lux_target;

UPDATE core.match m
   SET home_team_id = '01a26994-56e6-735e-ac28-27d27209012f'::uuid,
       updated_at = now()
  FROM lux_target t
 WHERE m.id = t.id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', t.id,
       jsonb_build_object(
           'policy', 'small-gender-fixes-2026-12-18',
           'reason', 'Qualification Round 1 League B 2026-11-29: Luxembourg U19 (ferfi) -> Luxembourg U19 (noi), a noei U19-es valogatott',
           'old_home_team_id', t.old_home,
           'old_away_team_id', t.old_away,
           'new_home_team_id', '01a26994-56e6-735e-ac28-27d27209012f',
           'new_away_team_id', t.old_away,
           'old_row', t.old_row
       ), now()
  FROM lux_target t
 WHERE NOT EXISTS (
     SELECT 1 FROM ops.audit_event e
      WHERE e.subject_id = t.id
        AND e.action = 'match_team_relink'
        AND e.detail->>'policy' = 'small-gender-fixes-2026-12-18'
 );

-- ---------------------------------------------------------------------------
-- 2) H&W Welders gender correction
-- ---------------------------------------------------------------------------
CREATE TEMP TABLE hw_old ON COMMIT DROP AS
SELECT t.id, to_jsonb(t) AS old_row
  FROM core.team t
 WHERE t.id = '01a207b9-0cce-77c7-a146-60393cec5d0a'::uuid
   AND t.gender = 'female';

SELECT count(*) AS hw_cel FROM hw_old;

UPDATE core.team t
   SET gender = 'male', branch = 'senior'
  FROM hw_old o
 WHERE t.id = o.id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_gender_correction', 'team', o.id,
       jsonb_build_object(
           'policy', 'small-gender-fixes-2026-12-18',
           'reason', 'H&W Welders férfi NIFL Championship / League Cup csapat; female/women -> male/senior',
           'old_row', o.old_row
       ), now()
  FROM hw_old o
 WHERE NOT EXISTS (
     SELECT 1 FROM ops.audit_event e
      WHERE e.subject_id = o.id
        AND e.action = 'team_gender_correction'
        AND e.detail->>'policy' = 'small-gender-fixes-2026-12-18'
 );

-- ---------------------------------------------------------------------------
-- 3) Sandvikens IF férfi/női szétválasztás
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    n_new int;
BEGIN
    IF EXISTS (SELECT 1 FROM core.entity WHERE id = '01a28880-0005-7000-8000-000000000005'::uuid) THEN
        RAISE NOTICE 'Sandvikens férfi entitás már létezik — kihagyva a létrehozás';
    END IF;
END $$;

INSERT INTO core.entity (id, kind, canonical_name, country_id)
SELECT '01a28880-0005-7000-8000-000000000005'::uuid, 'team', 'Sandvikens IF',
       '01a1e88b-cccc-7643-b4ef-b919b563a3a4'::uuid
 WHERE NOT EXISTS (SELECT 1 FROM core.entity WHERE id = '01a28880-0005-7000-8000-000000000005'::uuid);

INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch, active)
SELECT '01a28880-0005-7000-8000-000000000005'::uuid, '01a28880-0005-7000-8000-000000000005'::uuid,
       '01a1e88b-cccc-7643-b4ef-b919b563a3a4'::uuid, 'Sandvikens IF', 'male', 'senior', 'senior', true
 WHERE NOT EXISTS (SELECT 1 FROM core.team WHERE id = '01a28880-0005-7000-8000-000000000005'::uuid);

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_entity_create', 'team', '01a28880-0005-7000-8000-000000000005'::uuid,
       jsonb_build_object(
           'policy', 'small-gender-fixes-2026-12-18',
           'reason', 'Sandvikens IF férfi csapat entitás szétválasztása a női Elitettan entitástól',
           'team_id', '01a28880-0005-7000-8000-000000000005',
           'name', 'Sandvikens IF',
           'gender', 'male',
           'branch', 'senior',
           'country', 'SE'
       ), now()
 WHERE NOT EXISTS (
     SELECT 1 FROM ops.audit_event e
      WHERE e.subject_id = '01a28880-0005-7000-8000-000000000005'::uuid
        AND e.action = 'team_entity_create'
        AND e.detail->>'policy' = 'small-gender-fixes-2026-12-18'
 );

-- 3a) férfi kontextusú aliasok átmozgatása az új entitásra
UPDATE identity.alias a
   SET entity_id = '01a28880-0005-7000-8000-000000000005'::uuid
 WHERE a.entity_id = '01a1fb4c-c625-7789-b628-e3c887e81d8b'::uuid
   AND a.gender = 'male';

-- 3b) nem-Elitettan meccsek átkötése
CREATE TEMP TABLE sand_matches ON COMMIT DROP AS
SELECT m.id, m.home_team_id AS old_home, m.away_team_id AS old_away, to_jsonb(m) AS old_row
  FROM core.match m
  JOIN core.competition c ON c.id = m.competition_id
 WHERE (m.home_team_id = '01a1fb4c-c625-7789-b628-e3c887e81d8b'::uuid
        OR m.away_team_id = '01a1fb4c-c625-7789-b628-e3c887e81d8b'::uuid)
   AND c.name <> 'Elitettan';

SELECT count(*) AS sand_cel FROM sand_matches;

UPDATE core.match m
   SET home_team_id = CASE WHEN m.home_team_id = '01a1fb4c-c625-7789-b628-e3c887e81d8b'::uuid
                           THEN '01a28880-0005-7000-8000-000000000005'::uuid ELSE m.home_team_id END,
       away_team_id = CASE WHEN m.away_team_id = '01a1fb4c-c625-7789-b628-e3c887e81d8b'::uuid
                           THEN '01a28880-0005-7000-8000-000000000005'::uuid ELSE m.away_team_id END,
       updated_at = now()
  FROM sand_matches t
 WHERE m.id = t.id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', t.id,
       jsonb_build_object(
           'policy', 'small-gender-fixes-2026-12-18',
           'reason', 'Sandvikens IF férfi/női szétválasztás: nem-Elitettan meccs -> új férfi entitás',
           'old_home_team_id', t.old_home,
           'old_away_team_id', t.old_away,
           'new_home_team_id', CASE WHEN t.old_home = '01a1fb4c-c625-7789-b628-e3c887e81d8b'::uuid THEN '01a28880-0005-7000-8000-000000000005'::uuid ELSE t.old_home END,
           'new_away_team_id', CASE WHEN t.old_away = '01a1fb4c-c625-7789-b628-e3c887e81d8b'::uuid THEN '01a28880-0005-7000-8000-000000000005'::uuid ELSE t.old_away END,
           'old_row', t.old_row
       ), now()
  FROM sand_matches t
 WHERE NOT EXISTS (
     SELECT 1 FROM ops.audit_event e
      WHERE e.subject_id = t.id
        AND e.action = 'match_team_relink'
        AND e.detail->>'policy' = 'small-gender-fixes-2026-12-18'
 );

-- 3c) tabella és szezon-statisztika átmozgatása a nem-Elitettan szezonokból
UPDATE core.standing st
   SET team_id = '01a28880-0005-7000-8000-000000000005'::uuid
  FROM core.season s JOIN core.competition c ON c.id = s.competition_id
 WHERE st.season_id = s.id
   AND st.team_id = '01a1fb4c-c625-7789-b628-e3c887e81d8b'::uuid
   AND c.name <> 'Elitettan';

UPDATE fact.season_team_stats st
   SET team_id = '01a28880-0005-7000-8000-000000000005'::uuid
  FROM core.season s JOIN core.competition c ON c.id = s.competition_id
 WHERE st.season_id = s.id
   AND st.team_id = '01a1fb4c-c625-7789-b628-e3c887e81d8b'::uuid
   AND c.name <> 'Elitettan';

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_entity_split', 'team', '01a1fb4c-c625-7789-b628-e3c887e81d8b'::uuid,
       jsonb_build_object(
           'policy', 'small-gender-fixes-2026-12-18',
           'reason', 'Sandvikens IF: férfi aliasok + nem-Elitettan meccsek/tabella/stats az új férfi entitásra; a női Elitettan entitás marad',
           'female_team_id', '01a1fb4c-c625-7789-b628-e3c887e81d8b',
           'male_team_id', '01a28880-0005-7000-8000-000000000005'
       ), now()
 WHERE NOT EXISTS (
     SELECT 1 FROM ops.audit_event e
      WHERE e.subject_id = '01a1fb4c-c625-7789-b628-e3c887e81d8b'::uuid
        AND e.action = 'team_entity_split'
        AND e.detail->>'policy' = 'small-gender-fixes-2026-12-18'
 );

SELECT 'Luxembourg U19 noi meccsek' AS check, count(*) FROM core.match WHERE home_team_id='01a26994-56e6-735e-ac28-27d27209012f' OR away_team_id='01a26994-56e6-735e-ac28-27d27209012f'
UNION ALL SELECT 'Sandvikens noi meccsek', count(*) FROM core.match m JOIN core.competition c ON c.id=m.competition_id WHERE (m.home_team_id='01a1fb4c-c625-7789-b628-e3c887e81d8b' OR m.away_team_id='01a1fb4c-c625-7789-b628-e3c887e81d8b') AND c.name='Elitettan'
UNION ALL SELECT 'Sandvikens ferfi meccsek', count(*) FROM core.match WHERE home_team_id='01a28880-0005-7000-8000-000000000005' OR away_team_id='01a28880-0005-7000-8000-000000000005';

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
