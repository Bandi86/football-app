-- 2026-12-16 — XX országú csapatok országának pótlása hazai-bajnokság-többség alapján.
-- Policy: xx-team-country-majority-2026-12-16
--
-- PROBLÉMA
-- 1 681 csapat országa 'XX'. Közülük sok klub hazai ligában játszik, de a
-- csapat-sor országa XX maradt (a forrás országkódja nem oldódott fel).
--
-- SZABÁLY (konzervatív)
-- Egy XX csapat országa akkor javítható, ha
--   1) az ellenfelei közül az ismert országúak >= 95%-a egyetlen ország (opp_cc),
--   2) az ismert országú versenyei közül >= 90% ugyanabban az országban van
--      (GB-ENG <-> GB azonos csoport), VAGY a versenyeinek nincs ismert országa.
-- A kétoldalú egyezés kizárja a nemzetközi/vegyes tornák és a több klubot
-- összefogó névazonos entitások (pl. Universitario: PE 808 / PA 670) téves
-- besorolását. Nemzeti válogatottak (nincs ismert országú ellenfél) maradnak.
--
-- HATÓKÖR
--   core.team.country_id + core.entity.country_id (ugyanazokra az entitásokra)
--   + ops.audit_event. Semmi máshoz nem nyúl.
--
-- IDEMPOTENCIA
-- A célhalmaz a XX országú sorokból épül; ismételt futás 0 sort ír.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/corrections-2026-12-16-xx-team-country-majority.sql
-- Íráshoz: ugyanez -v apply=true

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE xx ON COMMIT DROP AS
SELECT t.id, t.name
  FROM core.team t
  JOIN core.country c ON c.id = t.country_id
 WHERE c.code = 'XX';

CREATE TEMP TABLE mrows ON COMMIT DROP AS
SELECT t.id AS team_id,
       coalesce(oc.code, '?') AS occ,
       coalesce(cc.code, '?') AS ccc
  FROM core.match m
  JOIN xx t ON t.id IN (m.home_team_id, m.away_team_id)
  JOIN core.team o ON o.id = CASE WHEN m.home_team_id = t.id THEN m.away_team_id ELSE m.home_team_id END
  LEFT JOIN core.country oc ON oc.id = o.country_id
  JOIN core.competition cp ON cp.id = m.competition_id
  LEFT JOIN core.country cc ON cc.id = cp.country_id;

CREATE TEMP TABLE agg ON COMMIT DROP AS
SELECT team_id,
       count(*) AS n,
       count(*) FILTER (WHERE occ NOT IN ('?', 'XX')) AS known_opp,
       count(*) FILTER (WHERE ccc NOT IN ('?', 'XX', 'INT')) AS known_comp
  FROM mrows
 GROUP BY team_id;

CREATE TEMP TABLE dom ON COMMIT DROP AS
SELECT DISTINCT ON (team_id) team_id, occ AS cc, cnt
  FROM (
    SELECT team_id, occ, count(*) AS cnt
      FROM mrows
     WHERE occ NOT IN ('?', 'XX')
     GROUP BY 1, 2
  ) x
 ORDER BY team_id, cnt DESC;

CREATE TEMP TABLE domc ON COMMIT DROP AS
SELECT DISTINCT ON (team_id) team_id, ccc AS cc, cnt
  FROM (
    SELECT team_id, ccc, count(*) AS cnt
      FROM mrows
     WHERE ccc NOT IN ('?', 'XX', 'INT')
     GROUP BY 1, 2
  ) x
 ORDER BY team_id, cnt DESC;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT agg.team_id,
       xx.name,
       agg.n,
       dom.cc AS to_cc,
       agg.known_opp,
       agg.known_comp,
       domc.cc AS comp_cc,
       (SELECT c.id FROM core.country c WHERE c.code = dom.cc) AS to_country_id,
       format('hazai tobbseg: ellenfel %s/%s azonos orszag (>=95%%), verseny-orszag %s (%s/%s ismert, >=90%%)',
              dom.cnt, agg.known_opp, coalesce(domc.cc, 'nincs ismert'), coalesce(domc.cnt, 0),
              agg.known_comp) AS evidence
  FROM agg
  JOIN xx ON xx.id = agg.team_id
  JOIN dom ON dom.team_id = agg.team_id
  LEFT JOIN domc ON domc.team_id = agg.team_id
 WHERE agg.known_opp > 0
   AND dom.cnt::numeric / agg.known_opp >= 0.95
   AND (
         agg.known_comp = 0
         OR (domc.cnt::numeric / agg.known_comp >= 0.90
             AND replace(domc.cc, 'GB-ENG', 'GB') = replace(dom.cc, 'GB-ENG', 'GB'))
       );

SELECT to_cc, count(*) AS csapat, sum(n) AS meccs
  FROM target
 GROUP BY 1
 ORDER BY 2 DESC;

-- csapat-sor országának javítása
WITH old AS (
  SELECT x.id, x.entity_id, to_jsonb(x) AS old_row
    FROM core.team x
   WHERE x.id IN (SELECT team_id FROM target)
),
upd AS (
  UPDATE core.team x
     SET country_id = t.to_country_id
    FROM old o
    JOIN target t ON t.team_id = o.id
   WHERE x.id = o.id
   RETURNING x.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction', 'team', u.id,
       jsonb_build_object('policy', 'xx-team-country-majority-2026-12-16',
         'to_cc', t.to_cc, 'evidence', t.evidence, 'old_row', o.old_row), now()
  FROM upd u
  JOIN old o ON o.id = u.id
  JOIN target t ON t.team_id = u.id;

-- entitás-sor országának javítása (ugyanazok az entitások)
CREATE TEMP TABLE ent_target ON COMMIT DROP AS
SELECT DISTINCT x.entity_id, t.to_country_id, t.to_cc
  FROM core.team x
  JOIN target t ON t.team_id = x.id;

WITH old AS (
  SELECT e.id, to_jsonb(e) AS old_row
    FROM core.entity e
   WHERE e.id IN (SELECT entity_id FROM ent_target)
),
upd AS (
  UPDATE core.entity e
     SET country_id = et.to_country_id
    FROM old o
    JOIN ent_target et ON et.entity_id = o.id
   WHERE e.id = o.id
   RETURNING e.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'entity_country_correction', 'entity', u.id,
       jsonb_build_object('policy', 'xx-team-country-majority-2026-12-16',
         'to_cc', et.to_cc,
         'evidence', 'csapat-sor orszag-javitasaval azonos (xx-team-country-majority-2026-12-16)',
         'old_row', o.old_row), now()
  FROM upd u
  JOIN old o ON o.id = u.id
  JOIN ent_target et ON et.entity_id = u.id;

SELECT count(*) AS audit_team_sor
  FROM ops.audit_event
 WHERE action = 'team_country_correction'
   AND detail->>'policy' = 'xx-team-country-majority-2026-12-16';
SELECT count(*) AS audit_entity_sor
  FROM ops.audit_event
 WHERE action = 'entity_country_correction'
   AND detail->>'policy' = 'xx-team-country-majority-2026-12-16';

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
