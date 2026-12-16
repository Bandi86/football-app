-- 2026-12-12 — C-lista csapatok: valódi fixture-duplikátumok keresése (READ-ONLY).
--
-- Kérdés: melyik csapatpár szerepel többször UGYANABBAN a szezonban, UGYANAZZAL
-- a hazai-vendég állással? Az azonos pár különböző szezonban NEM duplikátum.
--
-- Futtatás:
--   psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--     -f scripts/archive/2026-12/check-2026-12-12-c-list-fixture-duplicates.sql

\set ON_ERROR_STOP on

\echo '=== 1) valódi duplikátum-gyanú: azonos szezon + azonos pár + azonos állás ==='
WITH teams AS (
    SELECT unnest(ARRAY[
        '01a1fdc9-30f8-7029-8e76-263a538d9501',  -- Al Ansar (SA)
        '01a259cc-98a2-7777-9a89-bd7ea517d830',  -- Al Ansar (LB)
        '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1',  -- Al Najma
        '01a22601-ab38-70af-9fd9-1429e3ade6ba',  -- Al-Najma
        '01a1f823-93a4-76d8-9c0f-c794807c84c8',  -- Al Shorta
        '01a24b7b-7449-73e0-929a-b51afb82bff5',  -- Police United
        '01a1fa06-1849-7446-ba7c-d5a5e3d355cf'   -- Villa Dalmine
    ]::uuid[]) AS id
)
SELECT e.canonical_name AS csapat,
       s.label AS season,
       c.name AS competition,
       h.name || ' - ' || a.name AS par,
       count(*) AS sorok,
       string_agg(to_char(m.kickoff_at, 'YYYY-MM-DD'), ', ' ORDER BY m.kickoff_at) AS napok,
       string_agg(m.id::text, ', ' ORDER BY m.kickoff_at) AS match_ids
  FROM core.match m
  JOIN core.competition c ON c.id = m.competition_id
  LEFT JOIN core.season s ON s.id = m.season_id
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.team a ON a.id = m.away_team_id
  JOIN core.entity e ON e.id IN (m.home_team_id, m.away_team_id)
                    AND e.id IN (SELECT id FROM teams)
 GROUP BY 1, 2, 3, 4, m.home_team_id, m.away_team_id, s.id
HAVING count(*) > 1
 ORDER BY 5 DESC, 1, 2;

\echo '=== 2) ellenpélda: az Al Ansar - Salam Zgharta pár szezononként ==='
SELECT s.label AS season,
       to_char(m.kickoff_at, 'YYYY-MM-DD') AS nap,
       h.name || ' - ' || a.name AS par,
       r.home_ft || ':' || r.away_ft AS eredmeny
  FROM core.match m
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.team a ON a.id = m.away_team_id
  LEFT JOIN core.season s ON s.id = m.season_id
  LEFT JOIN core.match_result r ON r.match_id = m.id
 WHERE (h.name ILIKE 'Al Ansar%' AND a.name ILIKE 'Salam Zgharta%')
    OR (h.name ILIKE 'Salam Zgharta%' AND a.name ILIKE 'Al Ansar%')
 ORDER BY m.kickoff_at;

\echo '=== 3) hány különböző szezonban szerepel ugyanaz a pár (elvárt: 5+5) ==='
SELECT count(*) AS sorok,
       count(DISTINCT s.label) AS szezonok,
       count(DISTINCT (m.home_team_id, m.away_team_id)) AS parok
  FROM core.match m
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.team a ON a.id = m.away_team_id
  LEFT JOIN core.season s ON s.id = m.season_id
 WHERE (h.name ILIKE 'Al Ansar%' AND a.name ILIKE 'Salam Zgharta%')
    OR (h.name ILIKE 'Salam Zgharta%' AND a.name ILIKE 'Al Ansar%');
