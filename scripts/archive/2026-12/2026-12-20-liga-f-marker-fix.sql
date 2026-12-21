-- 2026-12-20 — A research „Liga F" részstring marker okozta női kontextusú
-- csapatok visszaállítása férfi/senior/senior kontextusra a CR Primera División
-- (Liga FPD) és VE Liga FUTVE csapatainál, a férfi entitásokba merge előtt.
-- Policy: liga-f-marker-fix-2026-12-20
--
-- HÁTTÉR
--   A research adapter team_context() női markerlistájában a „liga f" puszta
--   részstringként szerepelt, ezért a férfi „Liga FPD" (Costa Rica) és
--   „Liga FUTVE" (Venezuela) versenyekre is female/women kontextust adott.
--   Az ESPN forrású csapatok így női entitásként jöttek létre, majd a
--   mérkőzések ezekre oldódtak. A kódjavítás (research.rs) után a férfi
--   entitásokba merge-eljük őket; ehhez a CLI merge-team azonos kontextust
--   vár, ezért ez a script előbb visszaállítja a férfi kontextust.
--
-- HATÓKÖR
--   24 áldozat csapat-entitás core.team sora + identity.alias sorai;
--   ops.audit_event (action team_context_fix, old_row másolattal).
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-liga-f-marker-fix.sql
--   (a merge-ek előtt; merge után előbb az entity_merge_archive alapján kell
--    visszabontani a csapat-merge-eket).

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE victim(entity_id uuid PRIMARY KEY) ON COMMIT DROP;
INSERT INTO victim(entity_id) VALUES
    ('01a1fd96-0a4d-7437-900f-80fe14d6ba6a'::uuid),
    ('01a208f6-1cf4-7308-b3c5-3968f75ac84b'::uuid),
    ('01a20dcf-88bf-75d1-acfe-aa8fff1d8321'::uuid),
    ('01a1fd96-0a1f-714f-8c14-e9386f8134d5'::uuid),
    ('01a20cd4-a0c7-70a7-ba7f-99ec7e648cf3'::uuid),
    ('01a1fc04-dae6-7782-8183-e837bf91c205'::uuid),
    ('01a20cc5-69bc-77d9-b394-bdc4532e828d'::uuid),
    ('01a21322-7bfe-7791-ade7-3d8d03b5fa37'::uuid),
    ('01a20da8-4ab7-75c6-8669-54d825ef0621'::uuid),
    ('01a1fc04-db14-74b1-9234-cc70bea8bb3f'::uuid),
    ('01a2125b-2f1a-7537-b73c-1ce88b14c64c'::uuid),
    ('01a21234-e4a7-7312-a044-0dd22c2e8797'::uuid),
    ('01a2121e-cbca-7372-9f9b-89c6924b333c'::uuid),
    ('01a20d57-8838-7395-8eeb-542055e6a124'::uuid),
    ('01a2124d-c6f2-768d-a0aa-b057f2ab2b27'::uuid),
    ('01a20dc4-f2a0-715b-8733-ba04f83155b4'::uuid),
    ('01a2127c-7f95-71ea-8aeb-f2ccc99485ae'::uuid),
    ('01a21302-db7b-7029-aee8-50210d04132f'::uuid),
    ('01a2131a-e3c0-7419-8164-eea304ed51ae'::uuid),
    ('01a20d7f-9956-75f6-b6f7-bf69b395979b'::uuid),
    ('01a21285-9beb-7499-9798-2e2377a7e32b'::uuid),
    ('01a21327-5e34-773e-9ba6-fa4a708f878e'::uuid),
    ('01a20d7f-9812-76c8-a18a-0cf7ed8247fc'::uuid),
    ('01a212c9-9ad2-7636-acf5-b0b290613bcb'::uuid);

\echo '== ÉRINTETT CSAPATOK =='
SELECT t.entity_id, t.id AS team_id, t.name, t.gender, t.branch,
       (SELECT count(*) FROM core.match m WHERE m.home_team_id = t.id OR m.away_team_id = t.id) AS matches
  FROM core.team t JOIN victim v ON v.entity_id = t.entity_id
 ORDER BY t.name;

DO $$
DECLARE
  n integer;
BEGIN
  SELECT count(*) INTO n FROM core.team t JOIN victim v ON v.entity_id = t.entity_id
   WHERE t.gender = 'female' AND t.branch = 'women' AND t.age_group = 'senior';
  IF n <> 24 THEN
    RAISE EXCEPTION 'előfeltétel: 24 női áldozat helyett % található', n;
  END IF;
  IF EXISTS (SELECT 1 FROM core.team t JOIN victim v ON v.entity_id = t.entity_id
              WHERE t.country_id IS NULL) THEN
    RAISE EXCEPTION 'előfeltétel: ország nélküli áldozat';
  END IF;
END $$;

\if :apply
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_context_fix', 'team', t.entity_id,
       jsonb_build_object('policy', 'liga-f-marker-fix-2026-12-20',
                          'note', 'Liga FPD/Liga FUTVE férfi versenyek téves női kontextusa (research „liga f" marker)',
                          'old_team', to_jsonb(t),
                          'old_aliases', (SELECT COALESCE(jsonb_agg(to_jsonb(a)), '[]'::jsonb)
                                            FROM identity.alias a WHERE a.entity_id = t.entity_id)),
       now()
  FROM core.team t JOIN victim v ON v.entity_id = t.entity_id;

UPDATE core.team t
   SET gender = 'male', branch = 'senior', age_group = 'senior'
  FROM victim v
 WHERE t.entity_id = v.entity_id;

UPDATE identity.alias a
   SET gender = 'male', branch = 'senior', age_group = 'senior'
  FROM victim v
 WHERE a.entity_id = v.entity_id;
\else
\echo 'dry-run: nem történt írás (add -v apply=true)'
\endif

COMMIT;
