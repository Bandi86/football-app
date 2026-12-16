-- 2026-12-16 — Primera División Femenina [ES] 2026/27 meccseinek átírása a Liga F [ES] 2026/27 szezonba.
-- Policy: liga-f-2026-27-reassign-2026-12-16
--
-- HÁTTÉR
-- A spanyol női élvonal 2026/27 szezonja két verseny-entitás alatt élt: a
-- research forrás "Liga F" néven, a v1-import "Primera División Femenina"
-- néven (ugyanaz a liga; a Liga F a hivatalos 2022 óta használt név, a
-- research csapatnevei is több variánst használnak: Levante Badalona W / FC
-- Badalona / Badalona (női), Logroño United (W) / Logroño (női), UD Tenerife (W)
-- / UDG Tenerife W / Tenerife (női), Madrid CFF W / Madrid CF W / Madrid (női),
-- Alaves N, Ath. Bilbao, Deportivo A Coruna). A csapatvariánsok S31-ben
-- merge-elve; ez a script a maradék v1-sorokat a Liga F 2026/27 szezonba
-- teszi, ahol a duplikátumokat a szokásos `dedupe fixtures` rendezi.
--
-- HATÓKÖR
--   core.match.competition_id + season_id (csak a Primera División Femenina
--   2026/27 szezon sorai) + ops.audit_event. Más mező nem változik.
--
-- IDEMPOTENCIA
--   A forrás a Primera División Femenina 2026/27 szezon; ismételt futás 0 sort ír.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/corrections-2026-12-16-liga-f-2026-27-reassign.sql
--   Íráshoz: ugyanez -v apply=true

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE src ON COMMIT DROP AS
SELECT c.id AS competition_id, s.id AS season_id
  FROM core.competition c
  JOIN core.country cc ON cc.id = c.country_id AND cc.code = 'ES'
  JOIN core.season s ON s.competition_id = c.id AND s.label = '2026/27'
 WHERE c.name = 'Primera División Femenina';

CREATE TEMP TABLE tgt ON COMMIT DROP AS
SELECT c.id AS competition_id, s.id AS season_id
  FROM core.competition c
  JOIN core.country cc ON cc.id = c.country_id AND cc.code = 'ES'
  JOIN core.season s ON s.competition_id = c.id AND s.label = '2026/27'
 WHERE c.name = 'Liga F';

SELECT (SELECT count(*) FROM src) AS forras_verseny_szezon, (SELECT count(*) FROM tgt) AS cel_verseny_szezon;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT m.id, m.competition_id AS old_competition_id, m.season_id AS old_season_id,
       to_jsonb(m) AS old_row
  FROM core.match m
  JOIN src ON src.competition_id = m.competition_id AND src.season_id = m.season_id
 WHERE EXISTS (SELECT 1 FROM tgt);

SELECT count(*) AS atirando_meccs FROM target;

WITH upd AS (
  UPDATE core.match m
     SET competition_id = tgt.competition_id, season_id = tgt.season_id, updated_at = now()
    FROM target t
    CROSS JOIN tgt
   WHERE m.id = t.id
   RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_competition_reassign', 'match', u.id,
       jsonb_build_object(
         'policy', 'liga-f-2026-27-reassign-2026-12-16',
         'from_competition_id', t.old_competition_id,
         'to_competition_id', (SELECT competition_id FROM tgt),
         'from_season_id', t.old_season_id,
         'to_season_id', (SELECT season_id FROM tgt),
         'evidence', 'Primera División Femenina [ES] 2026/27 = Liga F [ES] 2026/27 (spanyol női élvonal); a v1-import régi néven, a research Liga F néven tárolta ugyanazt a szezont',
         'old_row', t.old_row), now()
  FROM upd u JOIN target t ON t.id = u.id;

-- Ellenőrzés: maradt-e sor a régi szezonban
SELECT count(*) AS maradt_primera_femenina_2026_27
  FROM core.match m JOIN src ON src.competition_id = m.competition_id AND src.season_id = m.season_id;
SELECT count(*) AS liga_f_2026_27_után
  FROM core.match m JOIN tgt ON tgt.competition_id = m.competition_id AND tgt.season_id = m.season_id;

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
