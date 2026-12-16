-- 2026-12-15 — Al-Najma First Division repoint: READ-ONLY záró ellenőrzés.
--
-- Futtatás a repó gyökeréből:
--   psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--     -f scripts/archive/2026-12/check-2026-12-15-al-najma-first-division-repoint.sql
--
-- Elvárt értékek (terv: docs/superpowers/plans/2026-12-15-al-najma-first-division-repoint.md):
--   Repoint ELŐTT (ma):
--     a 4 szezon First Division League [SA] meccsei a BH Al-Najmával: 122
--     ebből repoint cél (a BH oldal a szaúdi Al Najmára írandó): 122
--     a SA Al Najma meccsei a 4 szezonban: 6
--     audit match_team_repoint (policy): 0
--   Repoint UTÁN:
--     a 4 szezonban BH-oldalú meccs: 0
--     a 4 szezonban SA Al Najma-oldalú meccs: 128 (6 + 122)
--     audit match_team_repoint: 122 (home 61 / away 61)
--     audit rollback: 0
--     gate: 121 verified_publish + 1 withheld (MATCH_RESULT_REQUIRED), változatlan
--   Teljes rollback UTÁN:
--     a 4 szezonban BH-oldalú meccs: 122
--     a 4 szezonban SA Al Najma-oldalú meccs: 6
--     audit match_team_repoint: 122 (megmarad)
--     audit match_team_repoint_rollback: 122

\set ON_ERROR_STOP on

CREATE TEMP TABLE targets AS
SELECT m.id AS match_id, s.label AS season,
       m.home_team_id, m.away_team_id, m.kickoff_at
  FROM core.match m
  JOIN core.competition c
    ON c.id = m.competition_id
   AND c.id = '01a26449-fd82-70b3-bf2a-9ad2aae6aca7'
   AND c.name = 'First Division League'
  JOIN core.season s ON s.id = m.season_id
 WHERE s.label IN ('2010/11', '2012/13', '2023/24', '2024/25')
   AND '01a22601-ab38-70af-9fd9-1429e3ade6ba'
       IN (m.home_team_id, m.away_team_id);

 -- A 122 célmeccs: most a BH-oldalúak, repoint után az auditból.
CREATE TEMP TABLE cel AS
SELECT match_id FROM targets
UNION
SELECT a.subject_id FROM ops.audit_event a
 WHERE a.action = 'match_team_repoint'
   AND a.detail->>'policy' = 'al-najma-first-division-repoint-2026-12-15';

CREATE TEMP TABLE sa4 AS
SELECT m.id AS match_id, s.label AS season, m.home_team_id, m.away_team_id
  FROM core.match m
  JOIN core.competition c
    ON c.id = m.competition_id
   AND c.id = '01a26449-fd82-70b3-bf2a-9ad2aae6aca7'
  JOIN core.season s ON s.id = m.season_id
 WHERE s.label IN ('2010/11', '2012/13', '2023/24', '2024/25')
   AND '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1'
       IN (m.home_team_id, m.away_team_id);

\echo '=== 1) a 4 szezon First Division League [SA]: BH-oldal / SA-oldal ==='
SELECT (SELECT count(*) FROM targets) AS bh_oldal,
       (SELECT count(*) FROM sa4) AS sa_oldal;

\echo '=== 2) audit számok ==='
SELECT (SELECT count(*) FROM ops.audit_event
         WHERE action = 'match_team_repoint'
           AND detail->>'policy' = 'al-najma-first-division-repoint-2026-12-15') AS audit_repoint,
       (SELECT count(*) FILTER (WHERE detail->>'side' = 'home') FROM ops.audit_event
         WHERE action = 'match_team_repoint'
           AND detail->>'policy' = 'al-najma-first-division-repoint-2026-12-15') AS home,
       (SELECT count(*) FILTER (WHERE detail->>'side' = 'away') FROM ops.audit_event
         WHERE action = 'match_team_repoint'
           AND detail->>'policy' = 'al-najma-first-division-repoint-2026-12-15') AS away,
       (SELECT count(*) FROM ops.audit_event
         WHERE action = 'match_team_repoint_rollback'
           AND detail->>'policy' = 'al-najma-first-division-repoint-2026-12-15') AS audit_rollback;

\echo '=== 3) audit konzisztencia (elvárt: 0 / 0 / 0) ==='
WITH a AS (
    SELECT a.id, a.subject_id, a.detail, m.home_team_id, m.away_team_id
      FROM ops.audit_event a
      LEFT JOIN core.match m ON m.id = a.subject_id
     WHERE a.action = 'match_team_repoint'
       AND a.detail->>'policy' = 'al-najma-first-division-repoint-2026-12-15'
)
SELECT count(*) FILTER (WHERE detail->'old_row' IS NULL) AS nincs_old_row,
       count(*) FILTER (WHERE detail->'old_row'->>'home_team_id' IS NULL
                          OR detail->'old_row'->>'away_team_id' IS NULL) AS old_row_hianyos,
       count(*) FILTER (
         WHERE NOT EXISTS (
             SELECT 1 FROM ops.audit_event r
              WHERE r.action = 'match_team_repoint_rollback'
                AND r.detail->>'repoint_audit_id' = a.id::text)
           AND a.subject_id IS NOT NULL
           AND CASE a.detail->>'side'
                 WHEN 'home' THEN a.home_team_id
                 ELSE a.away_team_id
               END <> (a.detail->>'to_team_id')::uuid
       ) AS aktualis_elter
  FROM a;

\echo '=== 4) integritás: azonos csapat mindkét oldalon / SA-Al Najma azonos napi páros ==='
SELECT (SELECT count(*) FROM core.match WHERE home_team_id = away_team_id) AS azonos_csapat_meccs,
       (SELECT count(*) FROM (
          SELECT 1 FROM core.match m
           WHERE m.competition_id = '01a26449-fd82-70b3-bf2a-9ad2aae6aca7'
             AND (m.home_team_id = '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1'
               OR m.away_team_id = '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1')
           GROUP BY m.home_team_id, m.away_team_id, m.kickoff_at::date
         HAVING count(*) > 1
       ) x) AS sa_azonos_napi_par;

\echo '=== 5) a 122 célmeccs gate állapota (elvárt: 121 verified, 1 withheld, 0 FOREIGN) ==='
SELECT coalesce(g.state, 'nincs gate') AS state, count(*) AS meccsek,
       count(*) FILTER (WHERE g.blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb) AS foreign_blokk
  FROM cel c
  LEFT JOIN ops.publish_gate g ON g.match_id = c.match_id
 GROUP BY 1 ORDER BY 1;

\echo '=== 6) a BH Al-Najma maradó meccsei más szaúdi versenyekben (nem része ennek a szeletnek) ==='
SELECT c.name, cc.code AS comp_cc, count(*) AS meccsek
  FROM core.match m
  JOIN core.competition c ON c.id = m.competition_id
  LEFT JOIN core.country cc ON cc.id = c.country_id
 WHERE '01a22601-ab38-70af-9fd9-1429e3ade6ba' IN (m.home_team_id, m.away_team_id)
   AND c.name IN ('Saudi League', 'Saudi First Division', 'King''s Cup')
 GROUP BY 1, 2 ORDER BY 1;

\echo '=== 7) visszaállított sorok (rollback előtt 0 / 0) ==='
SELECT count(*) AS rollback_audit,
       count(*) FILTER (WHERE m.home_team_id = '01a22601-ab38-70af-9fd9-1429e3ade6ba'
                           OR m.away_team_id = '01a22601-ab38-70af-9fd9-1429e3ade6ba') AS bh_oldal
  FROM ops.audit_event r
  JOIN core.match m ON m.id = r.subject_id
 WHERE r.action = 'match_team_repoint_rollback'
   AND r.detail->>'policy' = 'al-najma-first-division-repoint-2026-12-15';
