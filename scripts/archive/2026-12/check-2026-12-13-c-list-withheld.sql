-- 2026-12-13 — C-lista: a 6 withheld meccs mérése és a terv szimulációja.
--
-- Csak olvasás. A végén ROLLBACK, írás nem történik.
-- A terv: docs/superpowers/plans/2026-12-13-c-list-match-rewrite.md
--
-- Futtatás:
--   psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--     -f scripts/archive/2026-12/check-2026-12-13-c-list-withheld.sql

\set ON_ERROR_STOP on
\pset pager off
BEGIN;

-- 1) Kiinduló állapot.
\echo '=== 1) withheld meccsek ==='
SELECT count(*) FILTER (WHERE true) AS withheld_osszesen,
       count(*) FILTER (WHERE blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb)
         AS foreign_blokkoloval
  FROM ops.publish_gate
 WHERE state = 'withheld';

-- 2) A C-lista 7 entitása (csapat-ország a core.team soron él).
\echo '=== 2) C-lista entitasok ==='
SELECT e.canonical_name, e.id,
       coalesce(tc.code,'NULL') AS team_cc,
       coalesce(ec.code,'NULL') AS entity_cc
  FROM core.entity e
  LEFT JOIN core.team t     ON t.entity_id = e.id
  LEFT JOIN core.country tc ON tc.id = t.country_id
  LEFT JOIN core.country ec ON ec.id = e.country_id
 WHERE e.id IN ('01a1fdc9-30f8-7029-8e76-263a538d9501',
                '01a259cc-98a2-7777-9a89-bd7ea517d830',
                '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1',
                '01a22601-ab38-70af-9fd9-1429e3ade6ba',
                '01a1f823-93a4-76d8-9c0f-c794807c84c8',
                '01a24b7b-7449-73e0-929a-b51afb82bff5',
                '01a1fa06-1849-7446-ba7c-d5a5e3d355cf')
 ORDER BY 1, 2;

-- 3) A C-listát érintő withheld meccsek, a terv szerinti hatással.
--    Terv: az Al-Najma (BH) oldal átkerül a szaúdi Al Najma entitásra
--    (01a1fc04-fc3b-…), és az Al Taraji csapat országa PS -> SA.
\echo '=== 3) a 6 meccs: most blokkolt / terv utan blokkolt ==='
WITH cl AS (
  SELECT unnest(ARRAY['01a1fdc9-30f8-7029-8e76-263a538d9501',
                      '01a259cc-98a2-7777-9a89-bd7ea517d830',
                      '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1',
                      '01a22601-ab38-70af-9fd9-1429e3ade6ba',
                      '01a1f823-93a4-76d8-9c0f-c794807c84c8',
                      '01a24b7b-7449-73e0-929a-b51afb82bff5',
                      '01a1fa06-1849-7446-ba7c-d5a5e3d355cf']::uuid[]) AS id
),
base AS (
  SELECT m.id AS match_id, m.kickoff_at::date AS nap, c.name AS competition,
         coalesce(cc.code,'XX') AS comp_cc,
         h.entity_id AS home_entity, coalesce(hc.code,'XX') AS home_cc,
         a.entity_id AS away_entity, coalesce(ac.code,'XX') AS away_cc,
         g.state
    FROM core.match m
    JOIN ops.publish_gate g ON g.match_id = m.id AND g.state = 'withheld'
     AND g.blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb
    JOIN core.competition c ON c.id = m.competition_id
    LEFT JOIN core.country cc ON cc.id = c.country_id
    JOIN core.team h ON h.id = m.home_team_id
    LEFT JOIN core.country hc ON hc.id = h.country_id
    JOIN core.team a ON a.id = m.away_team_id
    LEFT JOIN core.country ac ON ac.id = a.country_id
   WHERE h.entity_id IN (SELECT id FROM cl) OR a.entity_id IN (SELECT id FROM cl)
),
plan AS (
  -- a terv utáni állapot: Al-Najma (BH) -> Al Najma (SA); Al Taraji PS -> SA
  SELECT match_id, nap, competition, comp_cc,
         CASE WHEN home_entity = '01a22601-ab38-70af-9fd9-1429e3ade6ba'
              THEN 'SA' ELSE CASE WHEN home_cc = 'PS' THEN 'SA' ELSE home_cc END END AS home_after,
         CASE WHEN away_entity = '01a22601-ab38-70af-9fd9-1429e3ade6ba'
              THEN 'SA' ELSE CASE WHEN away_cc = 'PS' THEN 'SA' ELSE away_cc END END AS away_after,
         home_cc, away_cc
    FROM base
)
SELECT nap, competition, comp_cc,
       home_cc || ' - ' || away_cc AS most,
       home_after || ' - ' || away_after AS terv_utan,
       (comp_cc NOT IN ('XX','UNK','ZZ','INT')
        AND home_cc NOT IN ('XX','UNK','ZZ','INT')
        AND away_cc NOT IN ('XX','UNK','ZZ','INT')
        AND (home_cc <> comp_cc OR away_cc <> comp_cc)) AS blokkolt_most,
       (comp_cc NOT IN ('XX','UNK','ZZ','INT')
        AND home_after NOT IN ('XX','UNK','ZZ','INT')
        AND away_after NOT IN ('XX','UNK','ZZ','INT')
        AND (home_after <> comp_cc OR away_after <> comp_cc)) AS blokkolt_terv_utan
  FROM plan
 ORDER BY nap;

-- 4) Összegzés: mennyi maradna blokkolva.
\echo '=== 4) osszegzes ==='
WITH cl AS (
  SELECT unnest(ARRAY['01a1fdc9-30f8-7029-8e76-263a538d9501',
                      '01a259cc-98a2-7777-9a89-bd7ea517d830',
                      '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1',
                      '01a22601-ab38-70af-9fd9-1429e3ade6ba',
                      '01a1f823-93a4-76d8-9c0f-c794807c84c8',
                      '01a24b7b-7449-73e0-929a-b51afb82bff5',
                      '01a1fa06-1849-7446-ba7c-d5a5e3d355cf']::uuid[]) AS id
),
base AS (
  SELECT m.id AS match_id,
         coalesce(cc.code,'XX') AS comp_cc,
         h.entity_id AS home_entity, coalesce(hc.code,'XX') AS home_cc,
         a.entity_id AS away_entity, coalesce(ac.code,'XX') AS away_cc
    FROM core.match m
    JOIN ops.publish_gate g ON g.match_id = m.id AND g.state = 'withheld'
     AND g.blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb
    JOIN core.competition c ON c.id = m.competition_id
    LEFT JOIN core.country cc ON cc.id = c.country_id
    JOIN core.team h ON h.id = m.home_team_id
    LEFT JOIN core.country hc ON hc.id = h.country_id
    JOIN core.team a ON a.id = m.away_team_id
    LEFT JOIN core.country ac ON ac.id = a.country_id
   WHERE h.entity_id IN (SELECT id FROM cl) OR a.entity_id IN (SELECT id FROM cl)
),
plan AS (
  SELECT comp_cc, home_cc, away_cc,
         CASE WHEN home_entity = '01a22601-ab38-70af-9fd9-1429e3ade6ba' THEN 'SA'
              ELSE CASE WHEN home_cc = 'PS' THEN 'SA' ELSE home_cc END END AS home_after,
         CASE WHEN away_entity = '01a22601-ab38-70af-9fd9-1429e3ade6ba' THEN 'SA'
              ELSE CASE WHEN away_cc = 'PS' THEN 'SA' ELSE away_cc END END AS away_after
    FROM base
)
SELECT count(*) AS meccs,
       count(*) FILTER (WHERE comp_cc NOT IN ('XX','UNK','ZZ','INT')
                          AND home_cc NOT IN ('XX','UNK','ZZ','INT')
                          AND away_cc NOT IN ('XX','UNK','ZZ','INT')
                          AND (home_cc <> comp_cc OR away_cc <> comp_cc)) AS blokkolt_most,
       count(*) FILTER (WHERE comp_cc NOT IN ('XX','UNK','ZZ','INT')
                          AND home_after NOT IN ('XX','UNK','ZZ','INT')
                          AND away_after NOT IN ('XX','UNK','ZZ','INT')
                          AND (home_after <> comp_cc OR away_after <> comp_cc)) AS blokkolt_terv_utan
  FROM plan;

ROLLBACK;
