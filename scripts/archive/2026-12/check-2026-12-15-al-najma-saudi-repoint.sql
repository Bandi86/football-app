-- 2026-12-15 — Al-Najma szaúdi versenyek repoint: READ-ONLY záró ellenőrzés.
--
-- Futtatás a repó gyökeréből:
--   psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--     -f scripts/archive/2026-12/check-2026-12-15-al-najma-saudi-repoint.sql
--
-- Elvárt értékek (terv: docs/superpowers/plans/2026-12-15-al-najma-saudi-repoint.md):
--   Repoint ELŐTT (ma):
--     4 szaúdi verseny BH-oldalú meccse: 165 (FDL 122, Saudi League 32,
--       Saudi First Division 7, King's Cup 4); ebből 2 held duplikátum
--     javítandó: 163
--     a SA Al Najma meccsei a 4 versenyben: 20 (FDL 6, SFL 13, KC 1)
--     audit match_team_repoint: 0
--   Repoint UTÁN:
--     BH-oldal a 4 versenyben: 2 (a 2 held duplikátum, Saudi First Division)
--     SA-oldal a 4 versenyben: 183 (FDL 128, Saudi League 32, SFL 18, KC 5)
--     audit match_team_repoint: 163 (home/away bontás), rollback 0
--     gate a 163 célmeccsen: 162 verified_publish + 1 withheld (MATCH_RESULT_REQUIRED), 0 FOREIGN
--   Teljes rollback UTÁN:
--     BH-oldal: 165, SA-oldal: 20
--     audit match_team_repoint: 163, audit rollback: 163

\set ON_ERROR_STOP on

DROP TABLE IF EXISTS from_list, bh, sa, cel;
CREATE TEMP TABLE from_list (competition_id uuid PRIMARY KEY);
INSERT INTO from_list VALUES
  ('01a26449-fd82-70b3-bf2a-9ad2aae6aca7'),
  ('01a25f4f-564f-75ac-9e7d-ed85470b6a26'),
  ('01a1fa03-af56-74dd-a553-77d03ea1c4f5'),
  ('01a212d6-5a99-7163-a3b8-a8af0f31aa3b');

CREATE TEMP TABLE bh AS
SELECT m.id AS match_id, c.name AS competition, m.competition_id, m.home_team_id, m.away_team_id
  FROM core.match m
  JOIN from_list fl ON fl.competition_id = m.competition_id
  JOIN core.competition c ON c.id = m.competition_id
 WHERE '01a22601-ab38-70af-9fd9-1429e3ade6ba' IN (m.home_team_id, m.away_team_id);

CREATE TEMP TABLE sa AS
SELECT m.id AS match_id, c.name AS competition, m.competition_id, m.home_team_id, m.away_team_id
  FROM core.match m
  JOIN from_list fl ON fl.competition_id = m.competition_id
  JOIN core.competition c ON c.id = m.competition_id
 WHERE '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1' IN (m.home_team_id, m.away_team_id);

CREATE TEMP TABLE cel AS
SELECT match_id FROM bh
 WHERE match_id NOT IN ('01a26453-8021-7112-9e91-682ab6af1686',
                        '01a26453-85ff-77da-901f-247f3a7291b5')
UNION
SELECT a.subject_id FROM ops.audit_event a
 WHERE a.action = 'match_team_repoint'
   AND a.detail->>'policy' = 'al-najma-saudi-repoint-2026-12-15';

\echo '=== 1) a 4 szaúdi verseny: BH-oldal / SA-oldal ==='
SELECT (SELECT count(*) FROM bh) AS bh_oldal,
       (SELECT count(*) FROM sa) AS sa_oldal;

\echo '=== 1b) versenyenkénti bontás ==='
SELECT 'BH' AS oldal, competition, count(*) AS meccsek FROM bh GROUP BY 1, 2
UNION ALL
SELECT 'SA', competition, count(*) FROM sa GROUP BY 1, 2
ORDER BY 2, 1;

\echo '=== 2) audit számok ==='
SELECT (SELECT count(*) FROM ops.audit_event
         WHERE action = 'match_team_repoint'
           AND detail->>'policy' = 'al-najma-saudi-repoint-2026-12-15') AS audit_repoint,
       (SELECT count(*) FILTER (WHERE detail->>'side' = 'home') FROM ops.audit_event
         WHERE action = 'match_team_repoint'
           AND detail->>'policy' = 'al-najma-saudi-repoint-2026-12-15') AS home,
       (SELECT count(*) FILTER (WHERE detail->>'side' = 'away') FROM ops.audit_event
         WHERE action = 'match_team_repoint'
           AND detail->>'policy' = 'al-najma-saudi-repoint-2026-12-15') AS away,
       (SELECT count(*) FROM ops.audit_event
         WHERE action = 'match_team_repoint_rollback'
           AND detail->>'policy' = 'al-najma-saudi-repoint-2026-12-15') AS audit_rollback;

\echo '=== 3) audit konzisztencia (elvárt: 0 / 0 / 0) ==='
WITH a AS (
    SELECT a.id, a.subject_id, a.detail, m.home_team_id, m.away_team_id
      FROM ops.audit_event a
      LEFT JOIN core.match m ON m.id = a.subject_id
     WHERE a.action = 'match_team_repoint'
       AND a.detail->>'policy' = 'al-najma-saudi-repoint-2026-12-15'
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

\echo '=== 4) integritás: azonos csapat mindkét oldalon / SA azonos napi páros / kulcsütközés ==='
SELECT (SELECT count(*) FROM core.match WHERE home_team_id = away_team_id) AS azonos_csapat_meccs,
       (SELECT count(*) FROM (
          SELECT 1 FROM core.match m
           WHERE m.competition_id IN (SELECT competition_id FROM from_list)
             AND (m.home_team_id = '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1'
               OR m.away_team_id = '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1')
           GROUP BY m.home_team_id, m.away_team_id, m.kickoff_at::date
         HAVING count(*) > 1
       ) x) AS sa_azonos_napi_par,
       (SELECT count(*) FROM (
          SELECT 1 FROM core.match m
           WHERE m.competition_id IN (SELECT competition_id FROM from_list)
             AND (m.home_team_id = '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1'
               OR m.away_team_id = '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1')
           GROUP BY m.competition_id, m.season_id, m.round_label, m.home_team_id, m.away_team_id, m.kickoff_at
         HAVING count(*) > 1
       ) y) AS sa_kulcs_utkozes;

\echo '=== 5) a 163 célmeccs gate állapota (elvárt: 162 verified, 1 withheld, 0 FOREIGN) ==='
SELECT coalesce(g.state, 'nincs gate') AS state, count(*) AS meccsek,
       count(*) FILTER (WHERE g.blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb) AS foreign_blokk
  FROM cel c
  LEFT JOIN ops.publish_gate g ON g.match_id = c.match_id
 GROUP BY 1 ORDER BY 1;

\echo '=== 6) a BH Al-Najma maradó meccsei (elvárt: 2 held SFL + 25 bahreini PL) ==='
SELECT c.name AS competition, cc.code AS comp_cc, count(*) AS meccsek
  FROM core.match m
  JOIN core.competition c ON c.id = m.competition_id
  LEFT JOIN core.country cc ON cc.id = c.country_id
 WHERE '01a22601-ab38-70af-9fd9-1429e3ade6ba' IN (m.home_team_id, m.away_team_id)
 GROUP BY 1, 2 ORDER BY 1;

\echo '=== 7) a 2 held duplikátum-gyanús sor (BH oldalon marad) ==='
SELECT m.id, c.name AS competition, m.kickoff_at,
       eh.canonical_name AS home, ea.canonical_name AS away
  FROM core.match m
  JOIN core.competition c ON c.id = m.competition_id
  JOIN core.team th ON th.id = m.home_team_id JOIN core.entity eh ON eh.id = th.entity_id
  JOIN core.team ta ON ta.id = m.away_team_id JOIN core.entity ea ON ea.id = ta.entity_id
 WHERE m.id IN ('01a26453-8021-7112-9e91-682ab6af1686',
                '01a26453-85ff-77da-901f-247f3a7291b5')
 ORDER BY m.kickoff_at;

\echo '=== 8) visszaállított sorok (rollback előtt 0 / 0) ==='
SELECT count(*) AS rollback_audit,
       count(*) FILTER (WHERE m.home_team_id = '01a22601-ab38-70af-9fd9-1429e3ade6ba'
                           OR m.away_team_id = '01a22601-ab38-70af-9fd9-1429e3ade6ba') AS bh_oldal
  FROM ops.audit_event r
  JOIN core.match m ON m.id = r.subject_id
 WHERE r.action = 'match_team_repoint_rollback'
   AND r.detail->>'policy' = 'al-najma-saudi-repoint-2026-12-15';
