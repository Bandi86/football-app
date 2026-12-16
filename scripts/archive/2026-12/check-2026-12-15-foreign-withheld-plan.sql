-- 2026-12-15 — a FOREIGN_TEAMS_DOMESTIC_COMPETITION blokkolóval withheld
-- meccsek hibaosztályozása és feloldás-szimuláció. READ-ONLY (ROLLBACK).
--
-- TERV: docs/superpowers/plans/2026-12-15-foreign-withheld-82-plan.md
-- Futtatás:
--   psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--     -f scripts/archive/2026-12/check-2026-12-15-foreign-withheld-plan.sql
--
-- Elvárt (2026-12-15):
--   FOREIGN blokkolt withheld: 82 (a 2026-12-13-i 84-ből 2 azóta megszűnt)
--   ismeretlen országú csapat (XX/UNK/ZZ/INT/EUR) az érintett meccseken: 0
--   A) szándékos határon átnyúló (cross-border): 26
--   B) rossz csapat-országkód (B1/B3): 54 meccs / 16 entitás
--   C) rossz csapat-hivatkozás (B4-gyanú): 2
--   B fix után maradó FOREIGN blokkolt: 28 (26 A + 2 C)
--   B fix + cross-border allowlist után maradó: 2 (C)

\set ON_ERROR_STOP on
\pset pager off
BEGIN;

-- A 16 entitás ország-javítása a 2026-12-14-i cross-border audit B1/B3 listája
-- szerint (core.team.country_id, nem core.entity).
CREATE TEMP TABLE fix (
    entity_id uuid PRIMARY KEY,
    old_cc    text NOT NULL,
    new_cc    text NOT NULL,
    class     text NOT NULL,
    nap       text NOT NULL
) ON COMMIT DROP;

INSERT INTO fix VALUES
  ('01a2509f-1e19-72bf-8aaf-f4a0cbc02335','GB','US','B1','USL Championship / US Open Cup'),
  ('01a2509f-1a76-7010-a8aa-114a0268e3fd','FI','US','B1','USL Championship / US Open Cup'),
  ('01a2509f-3b7d-7139-bc19-d9e1e4d2f966','JM','US','B1','USL Championship / US Open Cup'),
  ('01a2509f-44bd-72ae-a034-197886d62c6c','EE','US','B1','USL Championship / US Open Cup'),
  ('01a255a5-8220-76bd-857a-de2478527dac','PA','US','B1','NASL / US Open Cup'),
  ('01a255a5-6864-755f-9e27-2cbaa774c155','IT','US','B1','NISA / US Open Cup'),
  ('01a255a5-b1f9-7527-9e49-9ee5862d0fac','JM','US','B1','NISA / US Open Cup'),
  ('01a264a3-3d5d-7750-9524-dd878682f218','AU','VG','B3','BVIFA National League [VG]'),
  ('01a264a3-3a9d-7791-8d2a-509c1c2d8bdb','ES','VG','B3','BVIFA National League [VG]'),
  ('01a264a3-3c81-7724-b93f-5da2bf5fce96','GU','VG','B3','BVIFA National League [VG]'),
  ('01a25a37-5c26-7355-b92a-18b6fc2611a6','TR','SV','B3','El Salvador Primera Division Apertura'),
  ('01a2649c-d6d2-7746-b9d1-5ddc531ed58f','GT','SV','B3','El Salvador Primera Division Apertura'),
  ('01a26486-b554-72dd-a0dd-f42e88a3807a','AT','GD','B3','Premier Division [GD]'),
  ('01a26486-b232-76ca-bcb8-3da82f47cb2f','GB-SCT','GD','B3','Premier Division [GD]'),
  ('01a26470-3445-71f0-8781-df5afc31eb17','AE','YE','B3','Yemeni League [YE]'),
  ('01a26470-3529-777c-bf7f-98235a95e6e9','AE','YE','B3','Yemeni League [YE]');

CREATE TEMP VIEW blk AS
SELECT g.match_id,
       m.kickoff_at::date AS nap,
       c.name AS competition,
       coalesce(cc.code,'XX') AS comp_cc,
       eh.id AS home_entity, eh.canonical_name AS home,
       coalesce(hc.code,'XX') AS home_cc,
       ea.id AS away_entity, ea.canonical_name AS away,
       coalesce(ac.code,'XX') AS away_cc,
       jsonb_array_length(g.blockers) AS blocker_db
  FROM ops.publish_gate g
  JOIN core.match m ON m.id = g.match_id
  JOIN core.competition c ON c.id = m.competition_id
  LEFT JOIN core.country cc ON cc.id = c.country_id
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.entity eh ON eh.id = h.entity_id
  LEFT JOIN core.country hc ON hc.id = h.country_id
  JOIN core.team a ON a.id = m.away_team_id
  JOIN core.entity ea ON ea.id = a.entity_id
  LEFT JOIN core.country ac ON ac.id = a.country_id
 WHERE g.state = 'withheld'
   AND g.blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb;

\echo '=== 1) alap számok ==='
SELECT (SELECT count(*) FROM blk) AS foreign_blokkolt_withheld,
       (SELECT count(*) FROM blk
         WHERE home_cc IN ('XX','UNK','ZZ','INT','EUR')
            OR away_cc IN ('XX','UNK','ZZ','INT','EUR')) AS ismeretlen_orszagu_csapat,
       (SELECT count(*) FROM blk WHERE blocker_db > 1) AS tobb_blokkere,
       (SELECT count(*) FROM ops.publish_gate WHERE state = 'withheld') AS withheld_osszesen;

-- B csoport: ahol valamelyik csapat a fix táblában van.
-- A csoport: szándékos cross-border (a verseny országától eltérő, de legitim).
-- C csoport: rossz csapat-hivatkozás (Liga AUF / Primera B).
CREATE TEMP TABLE sim ON COMMIT DROP AS
SELECT b.*,
       fh.entity_id IS NOT NULL OR fa.entity_id IS NOT NULL AS fix_hat,
       coalesce(fh.new_cc, b.home_cc) AS home_after,
       coalesce(fa.new_cc, b.away_cc) AS away_after,
       CASE
         WHEN (b.competition = 'Liga AUF' OR b.competition = 'Primera B')
              AND NOT (fh.entity_id IS NOT NULL OR fa.entity_id IS NOT NULL)
           THEN 'C rossz csapat-hivatkozás'
         WHEN (b.competition = '1. Liga Classic' AND b.home_cc = 'LI' AND b.away_cc = 'LI')
           OR (b.competition = 'Premier League' AND b.comp_cc = 'SG'
               AND ((b.home_cc = 'MY' AND b.away_cc = 'JP')
                 OR (b.home_cc = 'JP' AND b.away_cc = 'MY')))
           OR (b.competition = 'USL Championship' AND b.home_cc = 'CA' AND b.away_cc = 'CA')
           THEN 'A szándékos cross-border'
         ELSE 'B rossz csapat-országkód'
       END AS csoport
  FROM blk b
  LEFT JOIN fix fh ON fh.entity_id = b.home_entity
  LEFT JOIN fix fa ON fa.entity_id = b.away_entity;

\echo '=== 2) csoportok és feloldás-szimuláció ==='
SELECT csoport, count(*) AS meccs,
       count(DISTINCT nap) AS napok,
       min(nap) AS tol, max(nap) AS ig
  FROM sim
 GROUP BY 1 ORDER BY 2 DESC;

\echo '=== 3) mi mit old fel (szimuláció) ==='
WITH after AS (
    SELECT s.*,
           -- FOREIGN szabály B-fix után (még nincs cross-border allowlist).
           (NOT (home_after IN ('XX','UNK','ZZ','INT','EUR')
                 OR away_after IN ('XX','UNK','ZZ','INT','EUR'))
            AND home_after <> comp_cc
            AND away_after <> comp_cc) AS blokkolt_b_fix_utan,
           -- FOREIGN szabály B-fix + a 3 verseny cross-border allowlistje után.
           (NOT (home_after IN ('XX','UNK','ZZ','INT','EUR')
                 OR away_after IN ('XX','UNK','ZZ','INT','EUR'))
            AND home_after <> comp_cc
            AND away_after <> comp_cc
            AND NOT (
                 (competition = '1. Liga Classic' AND comp_cc = 'CH'
                  AND home_after IN ('CH','LI') AND away_after IN ('CH','LI'))
              OR (competition = 'USL Championship' AND comp_cc = 'US'
                  AND home_after IN ('US','CA') AND away_after IN ('US','CA'))
              OR (competition = 'Premier League' AND comp_cc = 'SG'
                  AND home_after IN ('SG','JP','MY') AND away_after IN ('SG','JP','MY'))
            )) AS blokkolt_allowlist_utan
      FROM sim s)
SELECT count(*) AS most_blokkolt,
       count(*) FILTER (WHERE csoport = 'B rossz csapat-országkód') AS b_fix_felold,
       count(*) FILTER (WHERE blokkolt_b_fix_utan) AS b_fix_utan_marad,
       count(*) FILTER (WHERE blokkolt_b_fix_utan AND csoport = 'A szándékos cross-border') AS a_crossborder,
       count(*) FILTER (WHERE blokkolt_b_fix_utan AND csoport = 'C rossz csapat-hivatkozás') AS c_rossz_link,
       count(*) FILTER (WHERE blokkolt_allowlist_utan) AS allowlist_utan_marad
  FROM after;

\echo '=== 4) B csoport: entitás-szintű országjavítás (16 entitás / 54 meccs) ==='
SELECT e.canonical_name, f.class, f.old_cc, f.new_cc, f.nap,
       coalesce(tc.code,'XX') AS mostani_cc,
       (SELECT count(*) FROM sim s
         WHERE s.home_entity = f.entity_id OR s.away_entity = f.entity_id) AS foreign_blokkolt,
       (SELECT count(*) FROM core.match m2 JOIN core.team t2 ON t2.entity_id = f.entity_id
         WHERE m2.home_team_id = t2.id OR m2.away_team_id = t2.id) AS osszes_meccs
  FROM fix f
  JOIN core.entity e ON e.id = f.entity_id
  LEFT JOIN core.team t ON t.entity_id = f.entity_id
  LEFT JOIN core.country tc ON tc.id = t.country_id
 ORDER BY f.class, e.canonical_name;

\echo '=== 4b) B csoport: meccsek versenyenként ==='
SELECT competition, comp_cc, count(*) AS meccs
  FROM sim
 WHERE csoport = 'B rossz csapat-országkód'
 GROUP BY 1, 2 ORDER BY 3 DESC, 1;

\echo '=== 4c) B csoport: jelenlegi ország-ellenőrzés (elvárt: mind 0 eltér) ==='
SELECT count(*) AS old_cc_eltér
  FROM fix f
  JOIN core.team t ON t.entity_id = f.entity_id
  LEFT JOIN core.country c ON c.id = t.country_id
 WHERE coalesce(c.code,'XX') <> f.old_cc;

\echo '=== 5) A csoport: szándékos cross-border (26 meccs) ==='
SELECT competition, comp_cc, count(*) AS meccs,
       string_agg(DISTINCT home || ' (' || home_cc || ') – ' || away || ' (' || away_cc || ')', ' | ') AS parok
  FROM sim
 WHERE csoport = 'A szándékos cross-border'
 GROUP BY 1, 2 ORDER BY 3 DESC;

\echo '=== 5b) A csoport: milyen verseny-tagországokat kellene engedélyezni ==='
SELECT competition, comp_cc,
       string_agg(DISTINCT c, ',' ORDER BY c) AS csapatok_orszagai
  FROM (
    SELECT competition, comp_cc, home_cc AS c FROM sim WHERE csoport = 'A szándékos cross-border'
    UNION ALL
    SELECT competition, comp_cc, away_cc FROM sim WHERE csoport = 'A szándékos cross-border'
  ) x GROUP BY 1, 2 ORDER BY 1;

\echo '=== 6) C csoport: rossz csapat-hivatkozás (2 meccs) ==='
SELECT s.match_id, s.nap, s.competition, s.comp_cc,
       s.home || ' (' || s.home_cc || ')' AS home, s.away || ' (' || s.away_cc || ')' AS away,
       (SELECT count(*) FROM fact.match_link l WHERE l.match_id = s.match_id) AS forraslink
  FROM sim s
 WHERE s.csoport = 'C rossz csapat-hivatkozás'
 ORDER BY s.nap;

\echo '=== 7) mellékhatás-terjedelem ==='
SELECT (SELECT count(DISTINCT nap) FROM sim WHERE csoport = 'B rossz csapat-országkód') AS b_napok,
       (SELECT count(*)
          FROM core.match m
         WHERE m.kickoff_at::date IN (SELECT nap FROM sim WHERE csoport = 'B rossz csapat-országkód')
       ) AS b_napok_osszes_meccse,
       (SELECT count(DISTINCT m.id)
          FROM core.match m
          JOIN core.team t ON t.id IN (m.home_team_id, m.away_team_id)
          JOIN fix f ON f.entity_id = t.entity_id
          JOIN ops.publish_gate g ON g.match_id = m.id
         WHERE g.state = 'withheld') AS fix_entitas_meccsek_withheld;

\echo '=== 7b) a 16 fix-entitás összes meccsének gate-állapota ==='
WITH fm AS (
    SELECT DISTINCT m.id, g.state
      FROM core.match m
      JOIN core.team t ON t.id IN (m.home_team_id, m.away_team_id)
      JOIN fix f ON f.entity_id = t.entity_id
      LEFT JOIN ops.publish_gate g ON g.match_id = m.id)
SELECT coalesce(state, 'nincs gate') AS state, count(*)
  FROM fm GROUP BY 1 ORDER BY 2 DESC;

ROLLBACK;
