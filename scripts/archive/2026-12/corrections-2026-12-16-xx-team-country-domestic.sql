-- 2026-12-16 — XX országú csapatok országának pótlása belföldi versenyek alapján (2. kör).
-- Policy: xx-team-country-domestic-2026-12-16
--
-- Az 1. kör (xx-team-country-majority-2026-12-16) minden ellenfélre nézte a
-- többséget, ezért kimaradtak azok a klubok, amelyek hazai bajnokságuk mellett
-- nemzetközi kupában is szerepelnek (pl. Hapoel Beer Sheva: IL 1055 hazai,
-- plusz EL/EC ellenfelek vegyes országokból). Ez a kör csak a belföldi
-- (ismert országú versenyű) meccseket veszi alapul:
--   1) a belföldi meccsek verseny-országa >= 90%-ban egyetlen ország (comp_cc),
--   2) a belföldi meccsek ismert országú ellenfelei >= 95%-ban ugyanaz (opp_cc),
--   3) comp_cc és opp_cc GB-ENG <-> GB azonosítással egyezik.
--
-- HATÓKÖR
--   core.team.country_id + core.entity.country_id + ops.audit_event.
--
-- IDEMPOTENCIA
-- A célhalmaz a XX országú sorokból épül; ismételt futás 0 sort ír.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/corrections-2026-12-16-xx-team-country-domestic.sql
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
  LEFT JOIN core.country cc ON cc.id = cp.country_id
 WHERE coalesce(cc.code, '?') NOT IN ('?', 'XX', 'INT');

CREATE TEMP TABLE dom ON COMMIT DROP AS
SELECT team_id,
       count(*) AS n_dom,
       count(*) FILTER (WHERE occ NOT IN ('?', 'XX')) AS known_opp
  FROM mrows
 GROUP BY team_id;

CREATE TEMP TABLE domc ON COMMIT DROP AS
SELECT DISTINCT ON (team_id) team_id, ccc AS cc, cnt
  FROM (
    SELECT team_id, ccc, count(*) AS cnt FROM mrows GROUP BY 1, 2
  ) x
 ORDER BY team_id, cnt DESC;

CREATE TEMP TABLE domo ON COMMIT DROP AS
SELECT DISTINCT ON (team_id) team_id, occ AS cc, cnt
  FROM (
    SELECT team_id, occ, count(*) AS cnt
      FROM mrows
     WHERE occ NOT IN ('?', 'XX')
     GROUP BY 1, 2
  ) x
 ORDER BY team_id, cnt DESC;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT xx.id AS team_id,
       xx.name,
       dom.n_dom,
       dom.known_opp,
       domc.cc AS comp_cc,
       domo.cc AS to_cc,
       (SELECT c.id FROM core.country c WHERE c.code = domo.cc) AS to_country_id,
       format('belfoldi tobbseg: verseny-orszag %s %s/%s (>=90%%), ellenfel %s/%s azonos orszag (>=95%%)',
              domc.cc, domc.cnt, dom.n_dom, domo.cnt, dom.known_opp) AS evidence
  FROM xx
  JOIN dom ON dom.team_id = xx.id
  JOIN domc ON domc.team_id = xx.id
  JOIN domo ON domo.team_id = xx.id
 WHERE dom.known_opp > 0
   AND domc.cnt::numeric / dom.n_dom >= 0.90
   AND domo.cnt::numeric / dom.known_opp >= 0.95
   AND replace(domc.cc, 'GB-ENG', 'GB') = replace(domo.cc, 'GB-ENG', 'GB');

SELECT to_cc, count(*) AS csapat, sum(n_dom) AS belfoldi_meccs
  FROM target
 GROUP BY 1
 ORDER BY 2 DESC;

WITH old AS (
  SELECT x.id, to_jsonb(x) AS old_row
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
       jsonb_build_object('policy', 'xx-team-country-domestic-2026-12-16',
         'to_cc', t.to_cc, 'evidence', t.evidence, 'old_row', o.old_row), now()
  FROM upd u
  JOIN old o ON o.id = u.id
  JOIN target t ON t.team_id = u.id;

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
       jsonb_build_object('policy', 'xx-team-country-domestic-2026-12-16',
         'to_cc', et.to_cc,
         'evidence', 'csapat-sor orszag-javitasaval azonos (xx-team-country-domestic-2026-12-16)',
         'old_row', o.old_row), now()
  FROM upd u
  JOIN old o ON o.id = u.id
  JOIN ent_target et ON et.entity_id = u.id;

SELECT count(*) AS audit_team_sor
  FROM ops.audit_event
 WHERE action = 'team_country_correction'
   AND detail->>'policy' = 'xx-team-country-domestic-2026-12-16';
SELECT count(*) AS audit_entity_sor
  FROM ops.audit_event
 WHERE action = 'entity_country_correction'
   AND detail->>'policy' = 'xx-team-country-domestic-2026-12-16';

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
