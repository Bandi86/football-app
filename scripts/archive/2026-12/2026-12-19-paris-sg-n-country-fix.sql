-- 2026-12-19 — Paris SG N (női) csapat országának pótlása NULL -> FR.
-- Policy: paris-sg-n-country-2026-12-19
--
-- PROBLÉMA
--   A soccerway 8U7ZUNF2 (Paris SG N) 2026-11-21-i team_identity
--   megfigyelése country_code=FR kontextust küld, a kanonikus entitás
--   (01a1f39f-a3e2-7612-96cb-74409026124f) core.team során viszont
--   country_id NULL. Emiatt a merge-team kontextus-őre elutasítja a
--   Paris Saint-Germain (női) (01a2503d-c6d2-75b4-ab65-19a6fc177820, FR)
--   entitásba olvasztást.
--
-- BIZONYÍTÉK
--   stage.observation soccerway 8U7ZUNF2 (2026-11-21):
--     {"name":"Paris SG N","branch":"women","gender":"female",
--      "age_group":"senior","country_code":"FR"}
--   A cél-entitás Paris Saint-Germain (női) országa FR, ugyanaz a klub.
--
-- HATÓKÖR
--   core.team.country_id (1 sor)
--   ops.audit_event (team_country_correction, old_row másolattal).
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>          (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl>  (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-19-paris-sg-n-country-fix.sql
--   (a merge előtt; merge után előbb az ops.entity_merge_archive alapján a
--   merge visszabontása szükséges)

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT t.id, t.entity_id, to_jsonb(t) AS old_row
  FROM core.team t
  JOIN core.entity e ON e.id = t.entity_id
 WHERE t.entity_id = '01a1f39f-a3e2-7612-96cb-74409026124f'::uuid
   AND e.canonical_name = 'Paris SG N'
   AND t.country_id IS NULL
   AND t.gender = 'female'
   AND t.age_group = 'senior'
   AND t.branch = 'women'
   AND e.merged_into_id IS NULL;

DO $$
DECLARE
    n_team int;
    fr_id  uuid;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM core.team t
         WHERE t.entity_id = '01a2503d-c6d2-75b4-ab65-19a6fc177820'::uuid
           AND t.country_id = (SELECT id FROM core.country WHERE code = 'FR')
           AND t.gender = 'female' AND t.age_group = 'senior' AND t.branch = 'women'
    ) THEN
        RAISE EXCEPTION 'előfeltétel: a Paris Saint-Germain (női) FR/female/senior/women kontextusa nem stimmel';
    END IF;
    SELECT count(*) INTO n_team FROM target;
    IF n_team <> 1 THEN
        RAISE EXCEPTION 'előfeltétel: 1 NULL országú Paris SG N sor várt, talált: %', n_team;
    END IF;
    SELECT id INTO fr_id FROM core.country WHERE code = 'FR';
    IF fr_id IS NULL THEN
        RAISE EXCEPTION 'előfeltétel: nincs FR ország-sor';
    END IF;
END $$;

\if :apply
WITH old AS (
  SELECT id, old_row FROM target
), upd AS (
  UPDATE core.team t
     SET country_id = (SELECT id FROM core.country WHERE code = 'FR')
    FROM old o
   WHERE t.id = o.id
   RETURNING t.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction', 'team', u.id,
       jsonb_build_object(
           'policy', 'paris-sg-n-country-2026-12-19',
           'reason', 'Paris SG N (soccerway 8U7ZUNF2) = Paris Saint-Germain (női); a forrás team_identity country_code=FR, a csapat országa NULL volt',
           'old_country', NULL,
           'new_country', 'FR',
           'old_row', o.old_row
       ), now()
  FROM upd u JOIN old o ON o.id = u.id;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
