-- 2026-12-18 — NCAAW Soccer: férfi entitásra linkelt női főiskolás csapatok átkötése.
-- Policy: ncaaw-soccer-gender-relink-2026-12-18
--
-- PROBLÉMA
--   A `NCAAW Soccer` (amerikai női főiskolás bajnokság) 104 meccse 6
--   főiskola férfi entitását használja (2026-08-13..12-06):
--     Bryant, Florida State, Purdue, Southern Illinois, UCF, Virginia.
--   A Bryant / Florida State / Purdue női entitása már létezik (a utóbbi
--   kettő 0 meccsel); a Southern Illinois / UCF / Virginia női entitása
--   hiányzik. A linkelés a korábbi (kontextus-őr előtti) binárisból
--   származik; a forrás (research) a női ágat küldi.
--
-- HATÓKÖR
--   Új női entitás + csapat 3 főiskolának (Southern Illinois, UCF, Virginia):
--     * 01a28880-0001-7000-8000-000000000001 Southern Illinois (US, female/women)
--     * 01a28880-0002-7000-8000-000000000002 UCF (US, female/women)
--     * 01a28880-0003-7000-8000-000000000003 Virginia (US, female/women)
--   A 104 NCAAW Soccer meccs home/away_team_id átkötése a megfelelő női
--   csapatra; ops.audit_event: 3 team_entity_create + 104 match_team_relink
--   (old_row másolattal).
--   Semmi máshoz nem nyúl.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>               (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-18-ncaaw-gender-relink.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

-- 1. A 3 hiányzó női csapat létrehozása.
CREATE TEMP TABLE new_teams ON COMMIT DROP AS
SELECT v.female_id, v.name
  FROM (VALUES
    ('01a28880-0001-7000-8000-000000000001'::uuid, 'Southern Illinois'),
    ('01a28880-0002-7000-8000-000000000002'::uuid, 'UCF'),
    ('01a28880-0003-7000-8000-000000000003'::uuid, 'Virginia')
  ) AS v(female_id, name)
 WHERE NOT EXISTS (SELECT 1 FROM core.entity e WHERE e.id = v.female_id);

DO $$
DECLARE
    us_id uuid;
    n_new int;
BEGIN
    SELECT country_id INTO us_id FROM core.team WHERE id = '01a1f9ee-3068-73f2-9735-9071f9448184';
    IF us_id IS NULL THEN
        RAISE EXCEPTION 'előfeltétel: nincs US ország a Southern Illinois férfi soron';
    END IF;
    SELECT count(*) INTO n_new FROM new_teams;
    IF n_new NOT IN (0, 3) THEN
        RAISE EXCEPTION 'előfeltétel: 0 vagy 3 új női csapat várt, talált: %', n_new;
    END IF;
END $$;

INSERT INTO core.entity (id, kind, canonical_name, country_id)
SELECT female_id, 'team', name, '01a1e3c9-5b53-71d9-adc8-abbc10d0c76d'::uuid
  FROM new_teams
ON CONFLICT (id) DO NOTHING;

INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch, active)
SELECT female_id, female_id, '01a1e3c9-5b53-71d9-adc8-abbc10d0c76d'::uuid, name,
       'female', 'senior', 'women', true
  FROM new_teams
ON CONFLICT (id) DO NOTHING;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_entity_create', 'team', nt.female_id,
       jsonb_build_object(
           'policy', 'ncaaw-soccer-gender-relink-2026-12-18',
           'reason', 'hiányzó NCAAW Soccer női főiskolás csapat entitás (a férfi entitáson voltak a női meccsek)',
           'team_id', nt.female_id,
           'name', nt.name,
           'gender', 'female',
           'branch', 'women',
           'country', 'US'
       ), now()
  FROM new_teams nt
 WHERE NOT EXISTS (
     SELECT 1 FROM ops.audit_event e
      WHERE e.subject_id = nt.female_id
        AND e.action = 'team_entity_create'
        AND e.detail->>'policy' = 'ncaaw-soccer-gender-relink-2026-12-18'
 );

-- 2. A 6 férfi -> női megfeleltetés és az érintett NCAAW meccsek.
CREATE TEMP TABLE team_map ON COMMIT DROP AS
SELECT v.male_id, v.female_id
  FROM (VALUES
    ('01a1f9ee-17f7-7359-8215-662f44de8c32'::uuid, '01a1fa1e-1878-7273-abfa-20941f19edeb'::uuid),
    ('01a1f9ee-3039-73f9-9844-2db8828351c2'::uuid, '01a27ea3-2f0e-70fe-9fd0-a6787af8f911'::uuid),
    ('01a1f9ee-3051-7387-92c7-80ee8e6398f7'::uuid, '01a27ea3-3c61-71df-a158-2eb44787af13'::uuid),
    ('01a1f9ee-3068-73f2-9735-9071f9448184'::uuid, '01a28880-0001-7000-8000-000000000001'::uuid),
    ('01a1f9ee-3023-73d7-8428-733e416cafe4'::uuid, '01a28880-0002-7000-8000-000000000002'::uuid),
    ('01a1f9ee-300c-746f-985d-5671303cf72e'::uuid, '01a28880-0003-7000-8000-000000000003'::uuid)
  ) AS v(male_id, female_id);

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT m.id,
       m.home_team_id AS old_home,
       COALESCE(hm.female_id, m.home_team_id) AS new_home,
       m.away_team_id AS old_away,
       COALESCE(am.female_id, m.away_team_id) AS new_away,
       to_jsonb(m) AS old_row
  FROM core.match m
  JOIN core.competition c ON c.id = m.competition_id AND c.name = 'NCAAW Soccer'
  LEFT JOIN team_map hm ON hm.male_id = m.home_team_id
  LEFT JOIN team_map am ON am.male_id = m.away_team_id
 WHERE hm.male_id IS NOT NULL OR am.male_id IS NOT NULL;

SELECT count(*) AS cel FROM target;

UPDATE core.match m
   SET home_team_id = t.new_home,
       away_team_id = t.new_away,
       updated_at = now()
  FROM target t
 WHERE m.id = t.id
   AND (m.home_team_id IS DISTINCT FROM t.new_home OR m.away_team_id IS DISTINCT FROM t.new_away);

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', t.id,
       jsonb_build_object(
           'policy', 'ncaaw-soccer-gender-relink-2026-12-18',
           'reason', 'NCAAW Soccer női meccs férfi főiskolás entitáson -> női entitás',
           'old_home_team_id', t.old_home,
           'old_away_team_id', t.old_away,
           'new_home_team_id', t.new_home,
           'new_away_team_id', t.new_away,
           'old_row', t.old_row
       ), now()
  FROM target t
 WHERE NOT EXISTS (
     SELECT 1 FROM ops.audit_event e
      WHERE e.subject_id = t.id
        AND e.action = 'match_team_relink'
        AND e.detail->>'policy' = 'ncaaw-soccer-gender-relink-2026-12-18'
 );

DO $$
DECLARE
    n_remaining bigint;
BEGIN
    SELECT count(*) INTO n_remaining
      FROM core.match m JOIN core.competition c ON c.id = m.competition_id
      JOIN core.team ht ON ht.id = m.home_team_id JOIN core.team aw ON aw.id = m.away_team_id
     WHERE c.name = 'NCAAW Soccer' AND (ht.gender = 'male' OR aw.gender = 'male');
    RAISE NOTICE 'POST-CHECK: NCAAW férfi entitású sor maradt = %', n_remaining;
    IF n_remaining <> 0 THEN
        RAISE EXCEPTION 'NCAAW férfi entitású sor maradt: %', n_remaining;
    END IF;
END $$;

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
