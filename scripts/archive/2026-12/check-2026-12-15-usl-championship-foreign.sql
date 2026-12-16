-- 2026-12-15 — USL Championship: a 23 FOREIGN-blokkolt meccs mérése és a
-- csapat-ország javítás szimulációja.
--
-- Csak olvasás (a végén ROLLBACK). A terv:
-- docs/superpowers/plans/2026-12-15-usl-championship-23-plan.md
--
-- Futtatás:
--   psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--     -f scripts/archive/2026-12/check-2026-12-15-usl-championship-foreign.sql

\set ON_ERROR_STOP on
\pset pager off
BEGIN;

CREATE TEMP TABLE fix_teams (
    team_id uuid PRIMARY KEY,
    name    text NOT NULL,
    old_cc  text NOT NULL,
    new_cc  text NOT NULL
) ON COMMIT DROP;

INSERT INTO fix_teams VALUES
  ('01a2509f-1e19-72bf-8aaf-f4a0cbc02335', 'Penn', 'GB', 'US'),
  ('01a2509f-1a76-7010-a8aa-114a0268e3fd', 'Rio Grande Valley', 'FI', 'US'),
  ('01a2509f-3b7d-7139-bc19-d9e1e4d2f966', 'Reno 1868', 'JM', 'US'),
  ('01a2509f-44bd-72ae-a034-197886d62c6c', 'Birmingham Legion', 'EE', 'US');

\echo '=== 1) FOREIGN_TEAMS_DOMESTIC_COMPETITION blokkolt withheld ==='
SELECT count(*) AS foreign_blokkolt_meccs
  FROM ops.publish_gate g
 WHERE g.state = 'withheld'
   AND g.blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb;

CREATE TEMP TABLE usl_foreign ON COMMIT DROP AS
SELECT DISTINCT g.match_id
  FROM ops.publish_gate g
  JOIN core.match m ON m.id = g.match_id
  JOIN core.competition c ON c.id = m.competition_id
 WHERE g.state = 'withheld'
   AND g.blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb
   AND c.name = 'USL Championship';

\echo '=== 2) USL Championship: FOREIGN-blokkolt meccsek ==='
SELECT count(*) AS usl_foreign_meccs FROM usl_foreign;

\echo '--- 2.1 a 23 meccs ---'
SELECT to_char(m.kickoff_at, 'YYYY-MM-DD') AS nap, s.label AS season,
       he.canonical_name AS home, hc.code AS h_cc,
       ae.canonical_name AS away, ac.code AS a_cc,
       m.id AS match_id
  FROM usl_foreign u
  JOIN core.match m ON m.id = u.match_id
  JOIN core.season s ON s.id = m.season_id
  JOIN core.team ht ON ht.id = m.home_team_id
  JOIN core.entity he ON he.id = ht.entity_id
  LEFT JOIN core.country hc ON hc.id = ht.country_id
  JOIN core.team at ON at.id = m.away_team_id
  JOIN core.entity ae ON ae.id = at.entity_id
  LEFT JOIN core.country ac ON ac.id = at.country_id
 ORDER BY m.kickoff_at;

\echo '--- 2.2 a 23 meccs csapatai országonként ---'
WITH sides AS (
    SELECT m.id AS match_id, ht.id AS team_id, he.canonical_name AS name, hc.code AS cc
      FROM usl_foreign u
      JOIN core.match m ON m.id = u.match_id
      JOIN core.team ht ON ht.id = m.home_team_id
      JOIN core.entity he ON he.id = ht.entity_id
      LEFT JOIN core.country hc ON hc.id = ht.country_id
    UNION ALL
    SELECT m.id, at.id, ae.canonical_name, ac.code
      FROM usl_foreign u
      JOIN core.match m ON m.id = u.match_id
      JOIN core.team at ON at.id = m.away_team_id
      JOIN core.entity ae ON ae.id = at.entity_id
      LEFT JOIN core.country ac ON ac.id = at.country_id
)
SELECT name, cc, team_id, count(*) AS meccs
  FROM sides
 GROUP BY 1, 2, 3
 ORDER BY 2, 1;

\echo '=== 3) a 4 javítandó csapat adatai és bizonyítéka ==='
\echo '--- 3.1 jelenlegi ország, meccsek, US versenyben, FOREIGN withheld ---'
WITH ft AS (SELECT team_id, name, old_cc, new_cc FROM fix_teams)
SELECT ft.name, ft.old_cc AS mostani_cc, ft.new_cc AS uj_cc,
       (SELECT count(*) FROM core.match m
         WHERE ft.team_id IN (m.home_team_id, m.away_team_id)) AS meccsek,
       (SELECT count(*) FROM core.match m
          JOIN core.competition c ON c.id = m.competition_id
          LEFT JOIN core.country cc ON cc.id = c.country_id
         WHERE ft.team_id IN (m.home_team_id, m.away_team_id)
           AND cc.code = 'US') AS us_versenyben,
       (SELECT count(DISTINCT g.match_id)
          FROM core.match m
          JOIN ops.publish_gate g ON g.match_id = m.id
         WHERE ft.team_id IN (m.home_team_id, m.away_team_id)
           AND g.state = 'withheld'
           AND g.blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb) AS foreign_meccs
  FROM ft
 ORDER BY ft.name;

\echo '--- 3.2 forrás-ref és review kontextus (az országkód a v1 forrásból örökölt) ---'
SELECT ft.name, s.code AS source, r.source_entity_id, r.method, r.status,
       q.context->>'country_code' AS review_country
  FROM fix_teams ft
  JOIN core.team tm ON tm.id = ft.team_id
  LEFT JOIN identity.source_entity_ref r ON r.entity_id = tm.entity_id
  LEFT JOIN ops.source s ON s.id = r.source_id
  LEFT JOIN identity.review_queue q ON q.source_id = r.source_id
       AND q.entity_kind = 'team' AND q.source_entity_id = r.source_entity_id
 ORDER BY ft.name, s.code;

\echo '=== 4) szimuláció: mi történik, ha a 4 csapat országa US lesz ==='
WITH f AS (
    SELECT DISTINCT g.match_id
      FROM ops.publish_gate g
     WHERE g.state = 'withheld'
       AND g.blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb
), x AS (
    SELECT f.match_id, c.name AS comp,
           coalesce(cc.code, '') AS comp_cc,
           coalesce(CASE WHEN ht.id IN (SELECT team_id FROM fix_teams) THEN 'US' ELSE hc.code END, '') AS h_after,
           coalesce(CASE WHEN at.id IN (SELECT team_id FROM fix_teams) THEN 'US' ELSE ac.code END, '') AS a_after
      FROM f
      JOIN core.match m ON m.id = f.match_id
      JOIN core.competition c ON c.id = m.competition_id
      LEFT JOIN core.country cc ON cc.id = c.country_id
      JOIN core.team ht ON ht.id = m.home_team_id
      LEFT JOIN core.country hc ON hc.id = ht.country_id
      JOIN core.team at ON at.id = m.away_team_id
      LEFT JOIN core.country ac ON ac.id = at.country_id
), rule_after AS (
    SELECT *,
           (comp_cc NOT IN ('', 'INT', 'XX', 'EUR')
            AND h_after NOT IN ('', 'INT', 'XX', 'UNK', 'ZZ', 'EUR')
            AND a_after NOT IN ('', 'INT', 'XX', 'UNK', 'ZZ', 'EUR')
            AND h_after <> comp_cc
            AND a_after <> comp_cc) AS fires_after
      FROM x
)
SELECT count(*) AS most_foreign,
       count(*) FILTER (WHERE NOT fires_after) AS feloldott,
       count(*) FILTER (WHERE fires_after) AS marad,
       count(*) FILTER (WHERE comp = 'USL Championship' AND NOT fires_after) AS usl_feloldott,
       count(*) FILTER (WHERE comp = 'USL Championship' AND fires_after) AS usl_marad
  FROM rule_after;

\echo '--- 4.1 a 23-ból fel nem oldódó meccs(ek) (cross-border, nem ország-hiba) ---'
WITH f AS (
    SELECT DISTINCT g.match_id
      FROM ops.publish_gate g
     WHERE g.state = 'withheld'
       AND g.blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb
)
SELECT to_char(m.kickoff_at, 'YYYY-MM-DD') AS nap,
       he.canonical_name AS home, hc.code AS h_cc,
       ae.canonical_name AS away, ac.code AS a_cc,
       m.id AS match_id
  FROM usl_foreign u
  JOIN core.match m ON m.id = u.match_id
  JOIN core.team ht ON ht.id = m.home_team_id
  JOIN core.entity he ON he.id = ht.entity_id
  LEFT JOIN core.country hc ON hc.id = ht.country_id
  JOIN core.team at ON at.id = m.away_team_id
  JOIN core.entity ae ON ae.id = at.entity_id
  LEFT JOIN core.country ac ON ac.id = at.country_id
 WHERE NOT EXISTS (SELECT 1 FROM fix_teams ft WHERE ft.team_id IN (m.home_team_id, m.away_team_id))
 ORDER BY m.kickoff_at;

\echo '=== 5) kötelező reverify napok (a 22 érintett meccs, UTC nap) ==='
WITH affected AS (
    SELECT DISTINCT m.id, m.kickoff_at
      FROM core.match m
      JOIN ops.publish_gate g ON g.match_id = m.id
     WHERE EXISTS (SELECT 1 FROM fix_teams ft WHERE ft.team_id IN (m.home_team_id, m.away_team_id))
       AND g.state = 'withheld'
       AND g.blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb
)
SELECT count(*) AS erintett_meccs,
       count(DISTINCT (kickoff_at AT TIME ZONE 'UTC')::date) AS utc_napok,
       min(kickoff_at) AS min_kickoff, max(kickoff_at) AS max_kickoff
  FROM affected;

WITH affected AS (
    SELECT DISTINCT m.id, m.kickoff_at
      FROM core.match m
      JOIN ops.publish_gate g ON g.match_id = m.id
     WHERE EXISTS (SELECT 1 FROM fix_teams ft WHERE ft.team_id IN (m.home_team_id, m.away_team_id))
       AND g.state = 'withheld'
       AND g.blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb
)
SELECT 'footballctl reverify --from ' || nap || ' --to ' || nap AS parancs
  FROM (SELECT DISTINCT to_char((kickoff_at AT TIME ZONE 'UTC')::date, 'YYYY-MM-DD') AS nap
          FROM affected) d
 ORDER BY nap;

ROLLBACK;
