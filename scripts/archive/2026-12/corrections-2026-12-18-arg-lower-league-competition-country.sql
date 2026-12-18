-- 2026-12-18 — argentin alsóbb ligás verseny-duplikátumok országának javítása XX -> AR.
-- Policy: arg-lower-league-competition-country-2026-12-18
--
-- PROBLÉMA
--   A research (ESPN) napi fájl `country_code: "INT"` értéket küldött két
--   argentin alsóbb ligás versenyhez, ezért a kanonikus létrehozás XX országú
--   duplikátum-versenyeket hozott létre:
--     * Argentine Nacional B (01a1fc04-8293-7062-9168-cd4a01f5355c),
--       3 meccs (Colón (Santa Fe), Deportivo Madryn, Atlanta, Tristán Suárez)
--     * Argentine Primera B (01a244e8-f3c2-7313-a054-7795cc814054),
--       2 meccs (Talleres/Camioneros, Camioneros–Arsenal Sarandi)
--   Mindkettő argentín csapatokkal játszik; a valódi kanonikus versenyek
--   (`Primera Nacional` AR, illetve `Primera B Metropolitana: Promotion
--   Playoff` AR) országa AR. A verseny-merge guardja azonos országot követel,
--   ezért a country_id javítás a merge-ek előtt kell.
--
-- HATÓKÖR
--   core.competition.country_id (2 sor) XX -> AR
--   ops.audit_event (2 db competition_country_correction, old_row másolattal)
--   Semmi máshoz nem nyúl.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>               (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-18-arg-lower-league-competition-country.sql
--   (a verseny-merge-ek előtt; merge után előbb az ops.entity_merge_archive
--   szerinti visszabontás kell).

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT c.id, c.name
  FROM core.competition c
  JOIN core.country co ON co.id = c.country_id AND co.code = 'XX'
 WHERE c.id IN (
     '01a1fc04-8293-7062-9168-cd4a01f5355c'::uuid,
     '01a244e8-f3c2-7313-a054-7795cc814054'::uuid
 );

DO $$
DECLARE
    n_target int;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM core.country WHERE code = 'AR') THEN
        RAISE EXCEPTION 'előfeltétel: nincs AR ország-sor';
    END IF;
    SELECT count(*) INTO n_target FROM target;
    IF n_target <> 2 THEN
        RAISE EXCEPTION 'előfeltétel: 2 XX országú argentin verseny-sor várt, talált: %', n_target;
    END IF;
END $$;

WITH old AS (
  SELECT c.id, to_jsonb(c) AS old_row FROM core.competition c
   WHERE c.id IN (SELECT id FROM target)
), upd AS (
  UPDATE core.competition c
     SET country_id = (SELECT id FROM core.country WHERE code = 'AR')
    FROM old o WHERE c.id = o.id
   RETURNING c.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'competition_country_correction', 'competition', u.id,
       jsonb_build_object(
           'policy', 'arg-lower-league-competition-country-2026-12-18',
           'old_country', 'XX',
           'new_country', 'AR',
           'evidence', 'argentin alsóbb liga: Colón (Santa Fe), Deportivo Madryn, Atlanta, Tristán Suárez, Talleres Remedios, Camioneros, Arsenal Sarandi csapatok; a kanonikus Primera Nacional / Primera B Metropolitana: Promotion Playoff versenyek országa AR',
           'old_row', o.old_row
       ), now()
  FROM upd u JOIN old o ON o.id = u.id;

SELECT c.id, c.name, co.code AS country FROM core.competition c JOIN core.country co ON co.id = c.country_id
 WHERE c.id IN (SELECT id FROM target);

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
