-- 2026-12-13 — C-lista: azonos szezonú duplikátum-gyanúk elemzése (READ-ONLY).
--
-- Kérdés: a C-lista csapatainál (Al Ansar, Police United, Villa Dalmine) mely
-- azonos szezonú, azonos párosú sorok valódi import-duplikátumok, és melyek
-- rendes visszavágók / szezon-határ miatt egy szezonba került meccsek.
--
-- Osztályok:
--   import-duplikatum  = azonos nap + azonos eredmény + egyetlen forrás-azonosító
--   szezon-hatar       = a meccs dátuma kívül esik a szezon [starts_on, ends_on]án
--   rendes-visszavago  = minden más (más nap, más eredmény, külön forrás-azonosító)
--
-- Csak olvasás. Futtatás:
--   psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--     -f scripts/archive/2026-12/check-2026-12-13-c-list-same-season-duplicates.sql

\set ON_ERROR_STOP on
\pset pager off
BEGIN;

CREATE TEMP TABLE teams (id uuid PRIMARY KEY) ON COMMIT DROP;
INSERT INTO teams VALUES
  ('01a1fdc9-30f8-7029-8e76-263a538d9501'),
  ('01a259cc-98a2-7777-9a89-bd7ea517d830'),
  ('01a24b7b-7449-73e0-929a-b51afb82bff5'),
  ('01a1fa06-1849-7446-ba7c-d5a5e3d355cf');

-- 1) Azonos szezon + azonos pár + azonos hazai-vendég állás, egynél többször.
CREATE TEMP TABLE grp ON COMMIT DROP AS
SELECT m.season_id, m.competition_id, m.home_team_id, m.away_team_id,
       count(*) AS sorok
  FROM core.match m
 WHERE (m.home_team_id IN (SELECT id FROM teams) OR m.away_team_id IN (SELECT id FROM teams))
 GROUP BY 1,2,3,4
HAVING count(*) > 1;

-- 2) A csoportok sorai, forrás-azonosítóval, eredménnyel, szezon-határral.
CREATE TEMP TABLE rows_ ON COMMIT DROP AS
SELECT g.sorok,
       c.name AS competition,
       s.label AS season,
       s.starts_on, s.ends_on,
       e.canonical_name AS csapat,
       m.id AS match_id,
       m.kickoff_at::date AS nap,
       m.kickoff_at,
       coalesce(r.home_ft||':'||r.away_ft,'-') AS eredmeny,
       (SELECT string_agg(DISTINCT r2.source_entity_id, ',')
          FROM identity.source_entity_ref r2
         WHERE r2.entity_kind='match' AND r2.entity_id=m.id AND r2.status='active') AS forras_id,
       (SELECT count(DISTINCT r3.source_id)
          FROM identity.source_entity_ref r3
         WHERE r3.entity_kind='match' AND r3.entity_id=m.id AND r3.status='active') AS forras_db
  FROM core.match m
  JOIN grp g ON g.season_id=m.season_id AND g.competition_id=m.competition_id
            AND g.home_team_id=m.home_team_id AND g.away_team_id=m.away_team_id
  JOIN core.competition c ON c.id=m.competition_id
  LEFT JOIN core.season s ON s.id=m.season_id
  LEFT JOIN core.match_result r ON r.match_id=m.id
  JOIN core.entity e ON e.id IN (m.home_team_id, m.away_team_id)
                    AND e.id IN (SELECT id FROM teams);

-- 3) Osztályozás.
CREATE TEMP TABLE cls ON COMMIT DROP AS
SELECT *,
       CASE
         -- Egy évszámos szezoncímke (pl. „2015”) és más naptári évű meccs =
         -- szezon-határ gyanú. Több évszámos címkénél (pl. „2020/21”) nem jelzünk.
         WHEN season ~ '^[0-9]{4}$' AND extract(year FROM nap) <> season::int
              THEN 'szezon-hatar-gyanu'
         ELSE 'rendes-visszavago'
       END AS osztaly
  FROM rows_;

-- Azonos nap + azonos eredmény a csoporton belül → valódi duplikátum gyanú.
UPDATE cls c SET osztaly = 'import-duplikatum'
 WHERE EXISTS (
        SELECT 1 FROM rows_ o
         WHERE o.competition = c.competition AND o.season = c.season
           AND o.csapat = c.csapat AND o.match_id <> c.match_id
           AND o.nap = c.nap AND o.eredmeny = c.eredmeny);

\echo '=== 1) csoportok es sorok ==='
SELECT count(DISTINCT (season, competition, csapat)) AS csoportok,
       count(*) AS sorok,
       count(*) FILTER (WHERE osztaly='import-duplikatum') AS import_duplikatum,
       count(*) FILTER (WHERE osztaly='szezon-hatar-gyanu')       AS szezon_hatar,
       count(*) FILTER (WHERE osztaly='rendes-visszavago')  AS rendes_visszavago
  FROM cls;

\echo '=== 2) soronkent ==='
SELECT season, competition, csapat, sorok, nap, eredmeny, forras_id, osztaly
  FROM cls ORDER BY csapat, season, competition, nap;

\echo '=== 3) forras-azonosito egyedisege (elvart: 0 tobbszor szereplo id) ==='
SELECT forras_id, count(*) AS hanyszor
  FROM cls WHERE forras_id IS NOT NULL
 GROUP BY 1 HAVING count(*) > 1;

\echo '=== 4) szezon-hatar reszletek ==='
SELECT season, csapat, nap, starts_on, ends_on, forras_id
  FROM cls WHERE osztaly='szezon-hatar-gyanu' ORDER BY csapat, nap;

ROLLBACK;
