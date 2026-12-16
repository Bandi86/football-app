-- 2026-12-16 — Cross-competition season-hivatkozások mérése.
--
-- Cél: azok a meccsek, amelyeknek a season_id-je egy MÁS verseny szezonjára
-- mutat (season.competition_id <> match.competition_id). Minta + javítási
-- lehetőség (saját verseny azonos címkéjű szezonja) mérése.
--
-- CSAK OLVAS: minden írás a végén ROLLBACK.
-- Futtatás:  psql "$DATABASE_URL" -X -P pager=off -v ON_ERROR_STOP=1 \
--              -f scripts/archive/2026-12/check-2026-12-16-cross-competition-season-refs.sql

BEGIN;

CREATE TEMP TABLE x ON COMMIT DROP AS
SELECT m.id, m.competition_id AS mc, m.season_id AS ms, m.kickoff_at, m.status,
       m.home_team_id, m.away_team_id,
       s.label,
       s.competition_id AS sc
  FROM core.match m
  JOIN core.season s ON s.id = m.season_id
 WHERE s.competition_id <> m.competition_id;

-- 0) Összesítő
SELECT '0_osszesito' AS szakasz,
       count(*) AS cross_sor,
       count(DISTINCT mc) AS meccs_verseny,
       count(DISTINCT (mc, sc)) AS verseny_par,
       count(DISTINCT ms) AS erintett_season
  FROM x;

-- 1) Verseny-pár szerinti összesítő + saját azonos címkéjű szezon megléte
WITH per_label AS (
  SELECT x.mc, x.sc, x.label,
         count(*) AS sorok,
         (SELECT count(*) FROM core.season s2
           WHERE s2.competition_id = x.mc AND btrim(upper(s2.label)) = btrim(upper(x.label))) AS sajat_cimke,
         (SELECT count(*) FROM core.match m2 JOIN core.season s2 ON s2.id = m2.season_id
           WHERE s2.competition_id = x.mc AND btrim(upper(s2.label)) = btrim(upper(x.label))) AS sajat_meccs
    FROM x
   GROUP BY x.mc, x.sc, x.label
)
SELECT c1.name AS meccs_verseny, cc1.code AS cc1, c2.name AS season_verseny, cc2.code AS cc2,
       sum(p.sorok) AS sorok,
       count(*) AS cimkek,
       count(*) FILTER (WHERE p.sajat_cimke = 0) AS cimke_sajat_szezon_nelkul,
       sum(p.sajat_meccs) AS sajat_meccs_osszesen,
       min(p.label) AS elso_cimke, max(p.label) AS utolso_cimke
  FROM per_label p
  JOIN core.competition c1 ON c1.id = p.mc LEFT JOIN core.country cc1 ON cc1.id = c1.country_id
  JOIN core.competition c2 ON c2.id = p.sc LEFT JOIN core.country cc2 ON cc2.id = c2.country_id
 GROUP BY 1,2,3,4
 ORDER BY sorok DESC;

-- 2) Ahol a saját versenyben NINCS azonos címkéjű szezon
WITH per_label AS (
  SELECT x.mc, x.sc, x.label, count(*) AS sorok,
         (SELECT count(*) FROM core.season s2
           WHERE s2.competition_id = x.mc AND btrim(upper(s2.label)) = btrim(upper(x.label))) AS sajat_cimke
    FROM x GROUP BY x.mc, x.sc, x.label
)
SELECT c1.name AS meccs_verseny, c2.name AS season_verseny, p.label, p.sorok
  FROM per_label p
  JOIN core.competition c1 ON c1.id = p.mc
  JOIN core.competition c2 ON c2.id = p.sc
 WHERE p.sajat_cimke = 0
 ORDER BY p.sorok DESC, 1, 3;

-- 3) Saját verseny összes szezonja (címkék) a fő csoportokhoz
SELECT c.name AS verseny, s.label, count(m.id) AS meccs,
       min(m.kickoff_at)::date AS tol, max(m.kickoff_at)::date AS ig
  FROM core.competition c JOIN core.season s ON s.competition_id = c.id
  LEFT JOIN core.match m ON m.season_id = s.id
 WHERE c.name IN ('Serie A', 'Serie B', '1. Liga Classic', '1st Division', '3rd Division',
                  'Super League', 'FA Women''s Super League', 'Premier League International Cup',
                  'Serie C', 'Primera Nacional', 'Primera B', 'Segunda División', 'Challenge League')
   AND c.id IN (SELECT mc FROM x UNION SELECT sc FROM x)
 GROUP BY 1,2
 ORDER BY 1,2;

-- 4) Duplikáció-kockázat: az átkötés után hány sor ütközne a saját verseny
--    azonos címkéjű szezonjában lévő meccsel (azonos csapatpár, <= 1 nap).
WITH target AS (
  SELECT x.id, x.mc, x.ms, x.label, x.kickoff_at, x.home_team_id, x.away_team_id,
         (SELECT s2.id FROM core.season s2
           WHERE s2.competition_id = x.mc AND btrim(upper(s2.label)) = btrim(upper(x.label))
           ORDER BY s2.id LIMIT 1) AS own_season_id
    FROM x
)
SELECT c1.name AS meccs_verseny, c2.name AS season_verseny,
       count(*) AS sorok,
       count(*) FILTER (WHERE t.own_season_id IS NULL) AS nincs_sajat_szezon,
       count(*) FILTER (WHERE t.own_season_id IS NOT NULL AND EXISTS (
           SELECT 1 FROM core.match p
            WHERE p.season_id = t.own_season_id
              AND p.id <> t.id
              AND least(p.home_team_id, p.away_team_id) = least(t.home_team_id, t.away_team_id)
              AND greatest(p.home_team_id, p.away_team_id) = greatest(t.home_team_id, t.away_team_id)
              AND abs(extract(epoch FROM (p.kickoff_at - t.kickoff_at))) <= 86400)) AS utkozo_sor
  FROM target t
  JOIN core.competition c1 ON c1.id = t.mc
  JOIN core.season s ON s.id = t.ms
  JOIN core.competition c2 ON c2.id = s.competition_id
 GROUP BY 1,2
 ORDER BY sorok DESC;

-- 5) Csapat-országok a cross sorokon (a hazai csapat országa szerint)
SELECT c1.name AS meccs_verseny, coalesce(hc.code, 'NULL') AS haza_cc, count(*)
  FROM x
  JOIN core.match m ON m.id = x.id
  JOIN core.team ht ON ht.id = m.home_team_id
  LEFT JOIN core.country hc ON hc.id = ht.country_id
  JOIN core.competition c1 ON c1.id = x.mc
 GROUP BY 1,2 ORDER BY 1, 3 DESC;

-- 6) A kis létszámú (nem CH/BR) esetek listája a saját cél-szezonnal
SELECT c1.name AS meccs_verseny, x.label, x.status,
       to_char(x.kickoff_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI') AS ko_utc,
       eh.canonical_name AS haza, ea.canonical_name AS vendeg,
       s2.id AS sajat_szezon_id,
       (SELECT count(*) FROM core.match m2 WHERE m2.season_id = s2.id) AS sajat_szezon_meccs
  FROM x
  JOIN core.match m ON m.id = x.id
  JOIN core.team th ON th.id = m.home_team_id JOIN core.entity eh ON eh.id = th.entity_id
  JOIN core.team ta ON ta.id = m.away_team_id JOIN core.entity ea ON ea.id = ta.entity_id
  JOIN core.competition c1 ON c1.id = x.mc
  LEFT JOIN core.season s2 ON s2.competition_id = x.mc AND btrim(upper(s2.label)) = btrim(upper(x.label))
 WHERE NOT (c1.name IN ('1. Liga Classic', 'Serie A', 'Serie B') AND x.sc IN (
        SELECT id FROM core.competition WHERE name IN ('Challenge League', 'Serie A', 'Serie B')))
 ORDER BY c1.name, x.kickoff_at;

ROLLBACK;
