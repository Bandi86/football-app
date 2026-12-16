-- 2026-12-14 — P1 fázis ország-pótlása a 4 blokkolt youth duplikátumra (S31x).
--
-- HÁTTÉR
-- A `docs/superpowers/plans/2026-12-11-youth-duplicate-merge-order.md` 10. szakasza
-- szerint a P1 kör ma 4 csoport / 8 csapat. A terv 9. szakaszának 6 csoportjából
-- az Egypt U17 és az Uganda U17 ma már merge-ölve van
-- (`01a273f4-af5d-7445-846c-959d3ec3554e`, `01a273f4-b889-7361-97e7-efa888d7306a`).
-- A maradék 4 csoport áldozata `XX` országú vagy ország nélküli, ezért a
-- `identity merge-team` őre `eltérő kontextus` hibát ad.
--
-- SORREND
--   pótlás (ez a script) → merge (`footballctl identity merge-team --apply`).
--
-- HATÓKÖR
--   core.team.country_id (legfeljebb 4 sor) + ops.audit_event.
--   Meccs, verseny, entitás, név, ref nem változik.
--
-- ŐRÖK (futás közben újra ellenőrizve)
--   1. az entitás él (nincs merge-ölve), van team-sora;
--   2. a csapat mostani országa `XX` vagy nincs ország; ha már a cél kód → `már jó`;
--      más ország → `ütközés`;
--   3. a név foldolt alakja egyezik a listával;
--   4. van bizonyíték: él egy azonos nevű, azonos nem/korosztály/ág iker
--      ezzel az országgal (ez lesz a merge túlélője).
--
-- IDEMPOTENCIA
--   Csak `XX`/nincs ország → cél kód irányban ír. Második futás: 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run:   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--                -f scripts/archive/2026-12/corrections-2026-12-14-p1-country-fill.sql
--   Élesítés:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--                -f scripts/archive/2026-12/corrections-2026-12-14-p1-country-fill.sql
--
-- VISSZAÁLLÁS
--   Az audit `old_row` mezőjéből (teljes előtte-állapot), policy:
--   'team-country-p1-fill-2026-12-14'. A minta:
--   scripts/archive/2026-12/corrections-2026-12-12-xx-country-fill-rollback.sql.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE OR REPLACE FUNCTION pg_temp.plain(n text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT translate(lower(coalesce(n,'')),'áàâäãåāăąéèêëēėęěíìîïīįóòôöõøōőúùûüūűůýÿñńçčćžšśğışţțđðłæ','aaaaaaaaaeeeeeeeiiiiiooooooouuuuuuuuyncccczgisttddla') $$;
CREATE OR REPLACE FUNCTION pg_temp.toks(n text) RETURNS text[] LANGUAGE sql IMMUTABLE AS $$
  SELECT coalesce(array_agg(DISTINCT t ORDER BY t), '{}') FROM unnest(regexp_split_to_array(pg_temp.plain(n), '[^a-z0-9]+')) t
   WHERE length(t) > 1 AND t NOT IN ('fc','cf','sc','afc','fk','cd','ac','ca','club','de','of','the','sv','sk','bk','if','ff','bc','nk','hk','us','as','ss','ssc','kf','mfk','pfc','pfk','gks','lks','mks','ok') $$;

CREATE TEMP TABLE want (entity_id uuid PRIMARY KEY, new_cc text NOT NULL, expect_name text NOT NULL) ON COMMIT DROP;
INSERT INTO want VALUES
  ('01a2304d-8df5-7785-9e71-9b075ba035c2','AU','Australia U17'),
  ('01a1f823-9689-75ac-903e-bcc6f8cb8027','GB','Fulham U21'),
  ('01a208e0-6fdf-7262-8fad-64e11f6eace3','RS','Serbia U21'),
  ('01a22b2c-5d43-70ec-b46d-e3c9f36a565a','UY','Uruguay U17');

CREATE TEMP TABLE cls ON COMMIT DROP AS
SELECT w.entity_id, w.new_cc, w.expect_name,
       e.id IS NOT NULL AS entity_exists, e.merged_into_id,
       e.canonical_name, t.id AS team_id, t.gender, t.age_group, t.branch,
       coalesce(c.code,'NULL') AS now_cc,
       (e.id IS NOT NULL AND pg_temp.toks(w.expect_name) = pg_temp.toks(e.canonical_name)) AS name_ok,
       (SELECT count(*) FROM core.team t2
          JOIN core.entity e2 ON e2.id = t2.entity_id
          LEFT JOIN core.country c2 ON c2.id = t2.country_id
         WHERE t2.entity_id <> t.entity_id AND e2.kind='team' AND e2.merged_into_id IS NULL
           AND identity.fold_name(e2.canonical_name) = identity.fold_name(e.canonical_name)
           AND t2.gender = t.gender AND t2.age_group = t.age_group AND t2.branch = t.branch
           AND c2.code = w.new_cc) AS twin_ok,
       (SELECT e2.id FROM core.team t2
          JOIN core.entity e2 ON e2.id = t2.entity_id
          LEFT JOIN core.country c2 ON c2.id = t2.country_id
         WHERE t2.entity_id <> t.entity_id AND e2.kind='team' AND e2.merged_into_id IS NULL
           AND identity.fold_name(e2.canonical_name) = identity.fold_name(e.canonical_name)
           AND t2.gender = t.gender AND t2.age_group = t.age_group AND t2.branch = t.branch
           AND c2.code = w.new_cc
         ORDER BY e2.created_at
         LIMIT 1) AS survivor_entity_id,
       (SELECT count(*) FROM core.match m WHERE m.home_team_id = t.id OR m.away_team_id = t.id) AS matches,
       'x'::text AS status
  FROM want w
  LEFT JOIN core.entity e ON e.id = w.entity_id
  LEFT JOIN core.team t ON t.entity_id = e.id
  LEFT JOIN core.country c ON c.id = t.country_id;

UPDATE cls SET status = CASE
    WHEN NOT entity_exists           THEN 'kihagyva: hiányzó entitás'
    WHEN merged_into_id IS NOT NULL  THEN 'kihagyva: merge-ölt'
    WHEN team_id IS NULL             THEN 'kihagyva: hiányzó csapat'
    WHEN now_cc = new_cc             THEN 'már jó'
    WHEN now_cc NOT IN ('XX','NULL') THEN 'ütközés (más ország)'
    WHEN NOT name_ok                 THEN 'kihagyva: név eltér'
    WHEN twin_ok = 0                 THEN 'kihagyva: nincs iker-bizonyíték'
    ELSE 'javítandó' END;

SELECT count(*) AS list_rows,
       count(*) FILTER (WHERE status='javítandó') AS to_fix,
       count(*) FILTER (WHERE status='már jó') AS already_fixed,
       count(*) FILTER (WHERE status LIKE 'ütközés%') AS conflict,
       count(*) FILTER (WHERE status LIKE 'kihagyva%') AS skipped
  FROM cls;

SELECT status, new_cc, canonical_name AS team, now_cc, matches, twin_ok,
       survivor_entity_id AS tul_elo, gender, branch
  FROM cls ORDER BY CASE WHEN status='javítandó' THEN 0 ELSE 1 END, status, team;

\if :apply
WITH before AS (
    SELECT t.id, t.country_id AS old_country_id, to_jsonb(t) AS old_row
      FROM core.team t JOIN cls ON cls.team_id = t.id
     WHERE cls.status = 'javítandó'
       FOR UPDATE OF t
), fixed AS (
    UPDATE core.team t SET country_id = nc.id
      FROM before b JOIN cls ON cls.team_id = b.id JOIN core.country nc ON nc.code = cls.new_cc
     WHERE t.id = b.id
    RETURNING t.id, nc.id AS new_country_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction', 'team', fi.id,
       jsonb_build_object(
           'policy', 'team-country-p1-fill-2026-12-14',
           'batch', 'youth-p1-blocked-2026-12-14',
           'entity_id', cl.entity_id,
           'group', 'P1 ország-pótlás a merge előtt',
           'from_country_id', b.old_country_id,
           'to_country_id', fi.new_country_id,
           'from_cc', cl.now_cc,
           'to_cc', cl.new_cc,
           'survivor_entity_id', cl.survivor_entity_id,
           'evidence', 'élő azonos nevű, azonos nem/korosztály/ág iker ezzel az országgal; a merge-őr azonos országot követel',
           'twin_ok', cl.twin_ok,
           'old_row', b.old_row),
       now()
  FROM fixed fi JOIN before b ON b.id = fi.id JOIN cls cl ON cl.team_id = fi.id;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

SELECT count(*) FILTER (WHERE c.code = cl.new_cc) AS correct_after,
       count(*) FILTER (WHERE c.code IN ('XX','NULL')) AS still_xx_or_null
  FROM cls cl JOIN core.team t ON t.id = cl.team_id JOIN core.country c ON c.id = t.country_id;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
