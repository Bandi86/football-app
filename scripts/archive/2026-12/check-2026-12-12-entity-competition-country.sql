-- 2026-12-12 — Ellenőrzés: van-e olyan entitás, amelynek minden meccse
-- más országú versenyben van.
--
-- SZABÁLY
--   Csapat országa (core.team.country_id) vs. a meccs versenyének országa
--   (core.competition.country_id). Az országkódot gyökérre vágjuk
--   (`split_part(code,'-',1)`), így a GB-ENG / GB-SCT / GB-WLS / GB-NIR
--   alosztás nem számít más országnak. Az `XX`, `UNK`, `ZZ`, `INT`, `EUR`
--   gyűjtőországú versenyeket kihagyjuk (nem valódi ország).
--
--   „Mindent külföldön játszik”: az entitásnak van legalább 1 meccse valódi
--   országú versenyben, és az összes ilyen meccse más országú versenyben van.
--
-- KIMENET
--   1. összesítő számok;
--   2. a találatok listája (ismert országkódú csapat);
--   3. az `XX` országkódú csapatok találatai (külön, mert ott az ország
--      hiányzik, nem rossz);
--   4. a két Al Ansar entitás sora.
--
-- Csak olvas. FUTTATÁS
--   psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/check-2026-12-12-entity-competition-country.sql

\set ON_ERROR_STOP on

CREATE TEMP TABLE sides AS
SELECT m.home_team_id AS team_id, m.competition_id FROM core.match m
UNION ALL
SELECT m.away_team_id, m.competition_id FROM core.match m;

CREATE TEMP TABLE agg AS
SELECT t.entity_id,
       split_part(tc.code,'-',1) AS team_cc,
       count(*) AS all_matches,
       count(*) FILTER (WHERE cn.code IS NOT NULL
                          AND split_part(cn.code,'-',1) NOT IN ('XX','UNK','ZZ','INT','EUR','')) AS real_matches,
       count(*) FILTER (WHERE cn.code IS NOT NULL
                          AND split_part(cn.code,'-',1) NOT IN ('XX','UNK','ZZ','INT','EUR','')
                          AND split_part(cn.code,'-',1) = split_part(tc.code,'-',1)) AS home_matches,
       string_agg(DISTINCT cn.code, ',' ORDER BY cn.code) AS comp_ccs
  FROM sides s
  JOIN core.team t ON t.id = s.team_id
  JOIN core.entity e ON e.id = t.entity_id AND e.merged_into_id IS NULL
  JOIN core.competition co ON co.id = s.competition_id
  LEFT JOIN core.country cn ON cn.id = co.country_id
  LEFT JOIN core.country tc ON tc.id = t.country_id
 GROUP BY 1,2;

-- 1. Összesítő.
SELECT count(*) AS entities_with_matches,
       count(*) FILTER (WHERE real_matches > 0 AND home_matches = 0
                          AND team_cc NOT IN ('XX','UNK','ZZ','INT','EUR','')) AS all_foreign_known_cc,
       count(*) FILTER (WHERE real_matches > 0 AND home_matches = 0
                          AND team_cc IN ('XX','UNK','ZZ','INT','EUR','')) AS all_foreign_unknown_cc,
       count(*) FILTER (WHERE real_matches = 0) AS no_real_competition,
       count(*) FILTER (WHERE real_matches > 0 AND home_matches > 0) AS has_home
  FROM agg;

-- 2. Találatok ismert országkódú csapattal.
SELECT e.canonical_name AS team, a.team_cc, a.all_matches, a.real_matches, a.comp_ccs
  FROM agg a
  JOIN core.entity e ON e.id = a.entity_id
 WHERE a.real_matches > 0 AND a.home_matches = 0
   AND a.team_cc NOT IN ('XX','UNK','ZZ','INT','EUR','')
 ORDER BY a.real_matches DESC, team;

-- 3. Találatok ismeretlen (`XX`) országkóddal — csak darabszám.
SELECT count(*) AS unknown_cc_all_foreign
  FROM agg a
 WHERE a.real_matches > 0 AND a.home_matches = 0
   AND a.team_cc IN ('XX','UNK','ZZ','INT','EUR','');

-- 4. A két Al Ansar entitás.
SELECT e.canonical_name AS team, a.team_cc, a.all_matches, a.real_matches,
       a.home_matches, a.comp_ccs
  FROM agg a
  JOIN core.entity e ON e.id = a.entity_id
 WHERE e.id IN ('01a1fdc9-30f8-7029-8e76-263a538d9501',
                '01a259cc-98a2-7777-9a89-bd7ea517d830')
 ORDER BY a.team_cc;
