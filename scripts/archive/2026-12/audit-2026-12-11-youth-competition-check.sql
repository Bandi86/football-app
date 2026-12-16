-- 2026-12-11 — a 234 youth-ra állított csapat verseny-korosztály ellenőrzése.
-- Csak olvasás. Részletek és a lista:
-- docs/superpowers/plans/2026-12-11-youth-competition-check.md
--
-- Futtatás:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/audit-2026-12-11-youth-competition-check.sql

\set ON_ERROR_STOP on
CREATE OR REPLACE FUNCTION pg_temp.mk(n text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT substring(n from '(?i)u[ -]?([0-9]{2})') $$;
CREATE TEMP TABLE y AS
SELECT a.subject_id AS team_id FROM ops.audit_event a
 WHERE a.action='team_attribute_correction' AND a.detail->>'batch'='team-marker-fix-2026-12-10'
   AND a.detail->'old'->>'age_group' <> 'youth' AND a.detail->'new'->>'age_group'='youth';
CREATE TEMP TABLE comp AS
SELECT co.id, co.name, count(DISTINCT t.id) AS teams,
       count(DISTINCT t.id) FILTER (WHERE t.age_group='youth') AS youth
  FROM core.competition co
  JOIN core.match m ON m.competition_id=co.id
  JOIN core.team t ON t.id IN (m.home_team_id, m.away_team_id)
 GROUP BY 1,2;
CREATE TEMP TABLE pairs AS
SELECT t.id AS team_id, e.canonical_name AS team, pg_temp.mk(e.canonical_name) AS tmk,
       coalesce(tc.code,'') AS team_cc, co.id AS comp_id, co.name AS comp,
       coalesce(cc.code,'') AS comp_cc, comp.teams, comp.youth,
       count(*) AS matches, pg_temp.mk(co.name) AS cmk,
       (co.name ~* '(?i)youth|primavera|jugend') AS yword
  FROM y JOIN core.team t ON t.id=y.team_id JOIN core.entity e ON e.id=t.entity_id
  LEFT JOIN core.country tc ON tc.id=t.country_id
  JOIN core.match m ON m.home_team_id=t.id OR m.away_team_id=t.id
  JOIN core.competition co ON co.id=m.competition_id
  JOIN comp ON comp.id=co.id
  LEFT JOIN core.country cc ON cc.id=co.country_id
 GROUP BY 1,2,3,4,5,6,7,8,9,11,12;

\echo '=== A) senior-többségű verseny, marker nélkül (eltérés) ==='
SELECT team, tmk, team_cc, comp, comp_cc, matches,
       round(youth::numeric/nullif(teams,0),2) AS youth_share
  FROM pairs
 WHERE cmk IS NULL AND NOT yword
   AND youth::numeric/nullif(teams,0) < 0.5
 ORDER BY matches DESC, team;

\echo '=== B) más korosztály ==='
SELECT team, tmk, comp, cmk, matches FROM pairs
 WHERE cmk IS NOT NULL AND tmk IS NOT NULL AND cmk <> tmk ORDER BY team;

\echo '=== C) csapat meccs nélkül ==='
SELECT e.canonical_name FROM y JOIN core.team t ON t.id=y.team_id JOIN core.entity e ON e.id=t.entity_id
 WHERE NOT EXISTS (SELECT 1 FROM core.match m WHERE m.home_team_id=t.id OR m.away_team_id=t.id)
 ORDER BY 1;
