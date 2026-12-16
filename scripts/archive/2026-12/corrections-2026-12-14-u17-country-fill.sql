-- 2026-12-14 — Az iker-soros (17) XX-pótlás ország-lépése (S316).
--
-- HÁTTÉR
-- A döntési lista (`docs/superpowers/plans/2026-12-12-xx-twin-merge-decisions.md`)
-- sorrendje: **pótlás → merge**, mert a merge-őr azonos országot követel.
-- A 2026-12-12-i S310 script az iker-őr miatt kihagyta ezeket a sorokat.
-- Ez a script csak az országot írja; merge-et nem végez.
--
-- HATÓKÖR
--   core.team.country_id (legfeljebb 10 sor) + ops.audit_event.
--   Meccs, verseny, entitás, név, ref nem változik.
--
-- ŐRÖK (futás közben újra ellenőrizve)
--   1. az entitás él (nincs merge-ölve), van team-sora;
--   2. a csapat mostani országa `XX`; ha már a cél kód → `már jó`;
--      más ország → `ütközés`;
--   3. a név foldolt alakja egyezik a listával;
--   4. van bizonyíték a kódra: vagy a review-kontextus tartalmazza, vagy él
--      egy azonos nevű, azonos nem/korosztály/ág iker ezzel az országgal.
--
-- IDEMPOTENCIA
--   Csak `XX` → `új kód` irányban ír. Második futás: 0 UPDATE, 0 audit.
--
-- KIHAGYVA SZÁNDÉKOSAN
--   Luxembourg U19 `01a22601-d9f6-7525-ae73-8b63ed387cdc`: az egyetlen meccse
--   női kvalifikációs verseny (`Estonia U19 W` ellenfél), a LU entitás viszont
--   férfi. Az ország-beírás és a merge itt nem biztonságos, külön döntés kell.
--
-- FUTTATÁS
--   Dry-run:   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--                -f scripts/archive/2026-12/corrections-2026-12-14-u17-country-fill.sql
--   Élesítés:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--                -f scripts/archive/2026-12/corrections-2026-12-14-u17-country-fill.sql
--
-- VISSZAÁLLÁS
--   Az audit `old_row` mezőjéből; a minta:
--   scripts/archive/2026-12/corrections-2026-12-12-xx-country-fill-rollback.sql, a policy-nevet
--   'team-country-u17-fill-2026-12-14'-re cserélve.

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
  ('01a22b2c-583a-76ee-9fd8-7870dd48a7c7','BE','Belgium U17'),
  ('01a1f9ee-2524-704a-91bc-10864608dba5','CN','China U17'),
  ('01a22b2c-56cf-7340-9c24-2536c4a6655d','HR','Croatia U17'),
  ('01a23b23-9b75-7165-b021-33edafb75602','EG','Egypt U17'),
  ('01a2304d-8c82-755c-8ba9-bebc375b362b','FR','France U17'),
  ('01a22b2c-63e4-7697-8a16-b321318b8e14','IT','Italy U17'),
  ('01a2545c-6787-76ff-80e5-f4584a0f0401','IT','Roma U19'),
  ('01a1f9ee-23d0-717f-8274-4bab33608155','TJ','Tajikistan U17'),
  ('01a23b23-9c29-7149-8108-dff396ccea68','UG','Uganda U17'),
  ('01a1f9ee-2668-716b-9293-598df94def66','UZ','Uzbekistan U17');

CREATE TEMP TABLE cls ON COMMIT DROP AS
SELECT w.entity_id, w.new_cc, w.expect_name,
       e.id IS NOT NULL AS entity_exists, e.merged_into_id,
       e.canonical_name, t.id AS team_id, t.gender, t.age_group, t.branch,
       coalesce(c.code,'NULL') AS now_cc,
       (e.id IS NOT NULL AND pg_temp.toks(w.expect_name) = pg_temp.toks(e.canonical_name)) AS name_ok,
       EXISTS (SELECT 1 FROM identity.source_entity_ref r
                 JOIN identity.review_queue q ON q.source_id = r.source_id AND q.entity_kind='team'
                                              AND q.source_entity_id = r.source_entity_id
                WHERE r.entity_id = e.id
                  AND w.new_cc = ANY (string_to_array(upper(coalesce(q.context->>'country_code','')), ','))) AS ctx_ok,
       (SELECT count(*) FROM core.team t2
          JOIN core.entity e2 ON e2.id = t2.entity_id
          LEFT JOIN core.country c2 ON c2.id = t2.country_id
         WHERE t2.entity_id <> t.entity_id AND e2.kind='team' AND e2.merged_into_id IS NULL
           AND identity.fold_name(e2.canonical_name) = identity.fold_name(e.canonical_name)
           AND t2.gender = t.gender AND t2.age_group = t.age_group AND t2.branch = t.branch
           AND c2.code = w.new_cc) AS twin_ok,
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
    WHEN now_cc <> 'XX'              THEN 'ütközés (más ország)'
    WHEN NOT name_ok                 THEN 'kihagyva: név eltér'
    WHEN NOT (ctx_ok OR twin_ok > 0) THEN 'kihagyva: nincs bizonyíték a kódra'
    ELSE 'javítandó' END;

SELECT count(*) AS list_rows,
       count(*) FILTER (WHERE status='javítandó') AS to_fix,
       count(*) FILTER (WHERE status='már jó') AS already_fixed,
       count(*) FILTER (WHERE status LIKE 'ütközés%') AS conflict,
       count(*) FILTER (WHERE status LIKE 'kihagyva%') AS skipped
  FROM cls;

SELECT status, new_cc, canonical_name AS team, now_cc, matches, ctx_ok, twin_ok, gender, branch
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
           'policy', 'team-country-u17-fill-2026-12-14',
           'batch', 'xx-twin-merge-17-2026-12-14',
           'entity_id', cl.entity_id,
           'group', 'XX-pótlás (17 iker-soros)',
           'from_country_id', b.old_country_id,
           'to_country_id', fi.new_country_id,
           'from_cc', cl.now_cc,
           'to_cc', cl.new_cc,
           'evidence', 'a döntési lista szerint a pótlás előbb jön, a merge utána; bizonyíték: review-kontextus vagy élő azonos nevű iker ezzel az országgal',
           'ctx_ok', cl.ctx_ok, 'twin_ok', cl.twin_ok,
           'old_row', b.old_row),
       now()
  FROM fixed fi JOIN before b ON b.id = fi.id JOIN cls cl ON cl.team_id = fi.id;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

SELECT count(*) FILTER (WHERE c.code = cl.new_cc) AS correct_after,
       count(*) FILTER (WHERE c.code = 'XX') AS still_xx
  FROM cls cl JOIN core.team t ON t.id = cl.team_id JOIN core.country c ON c.id = t.country_id;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
