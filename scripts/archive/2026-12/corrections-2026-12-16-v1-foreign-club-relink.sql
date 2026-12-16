-- 2026-12-16 — v1-import idegen klub-hivatkozások átkötése (rossz csapat-entitás hazai versenyben).
-- Policy: v1-foreign-club-relink-2026-12-16
--
-- PROBLÉMA
-- A v1-import crosswalk több azonos nevű külföldi klubot kötött a magyar/uruguayi/
-- kolumbiai/ecuadori/luxemburgi klubok helyére (pl. uruguayi Liverpool -> angol
-- Liverpool; ecuadori Barcelona SC -> spanyol Barcelona; kolumbiai Tigres ->
-- mexikói Tigres UANL; kolumbiai Leones -> mexikói Leones Negros; uruguayi
-- Racing/Cerro -> Racing de Santander / Cerro Porteño). A rossz hivatkozás miatt
-- a FOREIGN_TEAMS_DOMESTIC_COMPETITION blokkolta a két érintett meccset, és a
-- történelmi sorok rossz entitás alatt jelentek meg.
--
-- BIZONYÍTÉK
-- - A cél verseny hazai csapatai és az eredmények egyeznek a helyes entitás
--   meccseivel (pl. Racing LU 2026/27: 12 azonos napi forduló azonos eredménnyel;
--   Leones/Barcelona/Liverpool sorok azonos fordulók; CONMEBOL Libertadores:
--   Barcelona ES ellenfelei ecquadori/dél-amerikai klubok).
-- - A helyes entitás meccsei és a rossz entitás meccsei közt nincs átfedés
--   (kivéve 1 Barcelona sor, amit utána a dedupe fixtures merge-el).
--
-- HATÓKÖR
--   core.match.home_team_id / away_team_id a felsorolt (rossz entitás -> helyes
--   entitás, verseny) párosokra + ops.audit_event (match_team_relink).
--   Más mező nem változik.
--
-- IDEMPOTENCIA
--   A forrás a rossz entitás team-id-je a megadott versenyben; ismételt futás
--   0 sort ír.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/corrections-2026-12-16-v1-foreign-club-relink.sql
--   Íráshoz: ugyanez -v apply=true

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE mp (
  from_entity uuid NOT NULL,
  to_entity uuid NOT NULL,
  comp_name text NOT NULL,
  comp_cc text NOT NULL,
  label text NOT NULL
) ON COMMIT DROP;

INSERT INTO mp VALUES
 ('01a1da40-aac5-7020-949a-01d3a4d972d0','01a1f823-9540-7235-b95a-038fb69749ff','Liga AUF','UY','Liverpool GB -> Liverpool FC UY'),
 ('01a1da40-aac5-7020-949a-01d3a4d972d0','01a1f823-9540-7235-b95a-038fb69749ff','CONMEBOL Libertadores','XX','Liverpool GB -> Liverpool FC UY (Libertadores)'),
 ('01a1da40-aab6-7509-9eb1-1e054434905b','01a1fa06-2cbc-770c-b754-75be7e135670','Liga Pro','EC','Barcelona ES -> Barcelona SC EC'),
 ('01a1da40-aab6-7509-9eb1-1e054434905b','01a1fa06-2cbc-770c-b754-75be7e135670','CONMEBOL Libertadores','XX','Barcelona ES -> Barcelona SC EC (Libertadores)'),
 ('01a1fc04-f45e-7445-bb7e-d859f798e046','01a1f398-e4b1-743a-a82b-a1ce42935f2d','Liga AUF','UY','Nacional PY -> Nacional UY'),
 ('01a1fc04-f4b5-70a3-9969-0e247d587c40','01a1f823-9543-77ad-b0f8-bb665a774def','Liga AUF','UY','Cerro Porteño PY -> Cerro UY'),
 ('01a1da40-aa99-737e-a5b9-4321cb1aabcf','01a1f823-953b-71d5-91e1-115395413811','Liga AUF','UY','Santander ES -> Racing UY'),
 ('01a1da40-aa99-737e-a5b9-4321cb1aabcf','01a25afb-f66b-77ec-8f66-491783c5fb76','National Division','LU','Santander ES -> Racing LU'),
 ('01a20d7f-19de-72a4-b2cc-a7e75b98d85a','01a25a70-dc27-75b4-af28-9a086cff2274','Primera B','CO','Tigres UANL MX -> Tigres CO'),
 ('01a20d7f-19de-72a4-b2cc-a7e75b98d85a','01a25a70-dc27-75b4-af28-9a086cff2274','Copa Colombia','CO','Tigres UANL MX -> Tigres CO'),
 ('01a1fb4c-9d43-73e5-8343-3841129de98f','01a20d49-fc89-745b-9e7f-6635d5968726','Primera B','CO','Leones Negros MX -> Leones CO'),
 ('01a1fb4c-9d43-73e5-8343-3841129de98f','01a20d49-fc89-745b-9e7f-6635d5968726','Copa Colombia','CO','Leones Negros MX -> Leones CO'),
 ('01a1fb4c-9d43-73e5-8343-3841129de98f','01a24a32-5bdc-7086-8f17-4c3c516d72d1','Liga Pro','EC','Leones Negros MX -> Leones EC'),
 ('01a24a32-4b52-726b-af33-364e04c8ee78','01a20d49-fac3-700e-942e-764194f217b7','Primera B','CO','Atlético Mineiro BR -> Atlético FC CO'),
 ('01a24a32-4b52-726b-af33-364e04c8ee78','01a24a32-45c9-7475-8b90-ad3b0a2d4d66','Liga Pro Serie B','EC','Atlético Mineiro BR -> Atlético FC EC'),
 ('01a25bfe-3eca-76b5-be72-5d5786b7603f','01a1f9ee-1bc1-75b6-bc54-a37c77cbef03','Primera B','CO','Dep. Quindio GB -> Deportes Quindío CO');

CREATE TEMP TABLE resolved ON COMMIT DROP AS
SELECT mp.label, mp.comp_name, mp.comp_cc, tf.id AS from_team, tt.id AS to_team,
       c.id AS comp_id, tf.entity_id AS from_entity, tt.entity_id AS to_entity
  FROM mp
  JOIN core.team tf ON tf.entity_id = mp.from_entity
  JOIN core.team tt ON tt.entity_id = mp.to_entity
  JOIN core.competition c ON c.name = mp.comp_name
  JOIN core.country cc ON cc.id = c.country_id AND cc.code = mp.comp_cc;

SELECT count(*) AS feloldott_par FROM resolved;

CREATE TEMP TABLE sides ON COMMIT DROP AS
SELECT m.id AS match_id, r.from_team, r.to_team, r.label, r.comp_name, 'home' AS side
  FROM core.match m JOIN resolved r ON r.comp_id = m.competition_id AND r.from_team = m.home_team_id
UNION ALL
SELECT m.id, r.from_team, r.to_team, r.label, r.comp_name, 'away'
  FROM core.match m JOIN resolved r ON r.comp_id = m.competition_id AND r.from_team = m.away_team_id;

SELECT label, count(*) AS oldalak FROM sides GROUP BY 1 ORDER BY 2 DESC;

-- 1) home oldal
CREATE TEMP TABLE home_sides ON COMMIT DROP AS SELECT * FROM sides WHERE side = 'home';
CREATE TEMP TABLE old_home ON COMMIT DROP AS
SELECT m.id, to_jsonb(m) AS old_row FROM core.match m WHERE m.id IN (SELECT match_id FROM home_sides);
WITH upd AS (
  UPDATE core.match m SET home_team_id = s.to_team, updated_at = now()
    FROM home_sides s JOIN old_home o ON o.id = s.match_id
   WHERE m.id = s.match_id AND m.home_team_id = s.from_team
   RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', u.id,
       jsonb_build_object('policy', 'v1-foreign-club-relink-2026-12-16',
         'side', 'home', 'label', s.label, 'competition', s.comp_name,
         'from_team_id', s.from_team, 'to_team_id', s.to_team,
         'old_row', o.old_row), now()
  FROM upd u JOIN home_sides s ON s.match_id = u.id JOIN old_home o ON o.id = u.id;

-- 2) away oldal
CREATE TEMP TABLE away_sides ON COMMIT DROP AS SELECT * FROM sides WHERE side = 'away';
CREATE TEMP TABLE old_away ON COMMIT DROP AS
SELECT m.id, to_jsonb(m) AS old_row FROM core.match m WHERE m.id IN (SELECT match_id FROM away_sides);
WITH upd AS (
  UPDATE core.match m SET away_team_id = s.to_team, updated_at = now()
    FROM away_sides s JOIN old_away o ON o.id = s.match_id
   WHERE m.id = s.match_id AND m.away_team_id = s.from_team
   RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', u.id,
       jsonb_build_object('policy', 'v1-foreign-club-relink-2026-12-16',
         'side', 'away', 'label', s.label, 'competition', s.comp_name,
         'from_team_id', s.from_team, 'to_team_id', s.to_team,
         'old_row', o.old_row), now()
  FROM upd u JOIN away_sides s ON s.match_id = u.id JOIN old_away o ON o.id = u.id;

SELECT count(*) AS audit_sor FROM ops.audit_event
 WHERE action = 'match_team_relink' AND detail->>'policy' = 'v1-foreign-club-relink-2026-12-16';

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
