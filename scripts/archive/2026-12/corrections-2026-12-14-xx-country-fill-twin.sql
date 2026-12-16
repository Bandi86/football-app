-- 2026-12-14 — „XX-pótlás” iker-őr nélkül (S310 folytatás, S315).
--
-- MI VÁLTOZOTT AZ S310-HEZ KÉPEST
-- A `scripts/archive/2026-12/corrections-2026-12-12-xx-country-fill.sql` a névazonos iker
-- miatt kihagyja az 5 klubpárt (Al Ahli Tripoli, La Baule-Le Pouliguen,
-- Mjällby, Sablé FC, Saint-Pierre Milizac). A döntési lista
-- (`docs/superpowers/plans/2026-12-12-xx-twin-merge-decisions.md` és
-- `…/2026-12-14-twin-merge-5-groups.md`) szerint az iker nem tiltó ok: a
-- sorrend **pótlás → merge**, mert a merge-őr azonos országot követel.
-- Ez a script tehát a 33 sorból mind a 31 `javítandó` sort beírja, és az
-- iker adatait az auditba teszi (`twin_merge_targets`), hogy a merge script
-- onnan dolgozhasson.
--
-- VÁLTOZATLAN
--   * a 33 soros lista, a nevek és a forrás-kódok;
--   * a többi őr: aktív ref, élő entitás, `XX` → új kód irány, név-egyezés,
--     forrás review-kontextus kódja; `már jó` / `ütközés` kimarad;
--   * idempotencia: csak `XX` → `új kód`; második futás 0 UPDATE, 0 audit;
--   * hatókör: `core.team.country_id` + `ops.audit_event`. Meccs, verseny,
--     entitás, név, ref nem változik.
--
-- AZ IKER LISTA KORLÁTJA
--   A `twin_merge_targets` a foldolt név egyezését használja (mint az S310),
--   ezért csak a pontos fold-egyezést listázza (pl. Mjällby/Mjallby,
--   Sablé FC/Sable FC). A csak ékezetben vagy írásmódban eltérő testvérek
--   (Mjaellby, Mjällby AIF, Sablé) nincsenek benne; ezek a merge tervben
--   szerepelnek (`docs/superpowers/plans/2026-12-14-twin-merge-5-groups.md`).
--
-- FUTTATÁS
--   Dry-run (alapértelmezett, csak SELECT, a végén ROLLBACK):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--       -f scripts/archive/2026-12/corrections-2026-12-14-xx-country-fill-twin.sql
--   Élesítés (egy tranzakció, jóváhagyás után):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--       -f scripts/archive/2026-12/corrections-2026-12-14-xx-country-fill-twin.sql
--
-- VISSZAÁLLÁS
--   scripts/archive/2026-12/corrections-2026-12-12-xx-country-fill-rollback.sql
--   (a policy-nevet ki kell egészíteni: 'team-country-xx-fill-2026-12-14')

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

-- 1. Pótlási lista (változatlan, 33 sor).
CREATE TEMP TABLE want (
    ref_id      uuid PRIMARY KEY,
    new_cc      text NOT NULL,
    expect_name text NOT NULL
) ON COMMIT DROP;

INSERT INTO want (ref_id, new_cc, expect_name) VALUES
    ('01a1fc05-44b3-7580-8016-c3e36b48b02c','LY','Al Ahli Tripoli'),
    ('01a254f3-6f0f-71eb-8b08-37eb18c64027','ES','Arosa'),
    ('01a1e3d7-661f-74b2-9a4a-ef4837d25a37','BM','Bermuda'),
    ('01a202b5-d98b-7230-bb13-82cb176afdcc','ID','Borneo Samarinda'),
    ('01a1e3ca-18aa-777a-bb4c-368162981b30','CM','Cameroon'),
    ('01a1f823-9476-761d-a786-d7c6e50b49e4','BE','Club Brugge U23'),
    ('01a259d5-536b-73f7-af8b-acf77bc09c37','BY','Dinamo Minsk U19'),
    ('01a1fdc9-2c28-7684-b83a-d1f3b063b0c3','DO','Dominican Republic U17'),
    ('01a1f398-e563-762d-bc80-a88cddc4e2a0','SV','El Salvador'),
    ('01a259d5-4a9a-76af-8115-f63d351c73c1','AD','FC Santa Coloma U19'),
    ('01a1e3d7-6622-726d-88d9-e6fcdb1a4bb7','GP','Guadeloupe'),
    ('01a1e3d7-6623-739d-8740-8186bdee0359','GY','Guyana'),
    ('01a1f398-e561-7646-8471-2a580e9ad40e','HT','Haiti'),
    ('01a1f823-91db-709e-b72a-14c86ba87061','CI','Ivory Coast U17'),
    ('01a1e8a9-88c2-7709-bd84-c23eb0be1713','JM','Jamaica U17'),
    ('01a1fc05-705e-7522-9573-8861c4096eb5','FR','La Baule-Le Pouliguen'),
    ('01a202b5-dad0-779c-bfab-73d95c295062','GI','Lincoln Red Imps FC'),
    ('01a1f398-e562-779b-b766-d20cb6e7ddb4','MX','Mexico'),
    ('01a1fc05-33a9-7489-b431-869a8c3e6cc0','SE','Mjällby'),
    ('01a1f398-e564-7070-897f-98980c220569','MS','Montserrat'),
    ('01a1e3d7-6652-71ef-9913-db64c58ec4de','NA','Namibia'),
    ('01a1f398-e563-762d-bc80-a88f2477df21','NI','Nicaragua'),
    ('01a1e3d7-6620-7230-998f-1377dd67d8b3','PR','Puerto Rico'),
    ('01a20db2-7390-71cc-8aa3-b9b4cba4534b','IE','Republic of Ireland (W)'),
    ('01a1fc05-6db0-73ff-b26c-f3cabe3d8956','FR','Sablé FC'),
    ('01a1fc05-6e7b-7122-ada1-6746b35bae94','FR','Saint-Pierre Milizac'),
    ('01a1f398-e4a9-7733-8a70-9c6fb847452a','SA','Saudi Arabia U17'),
    ('01a1e8a9-8873-763d-9400-3edbfd46f759','SA','Saudi Arabia U23'),
    ('01a1e3ca-18b2-72d9-9688-ae5b1742eb3c','SK','Slovakia'),
    ('01a1e3ca-18b3-736b-91df-7b1b3d5c103e','SI','Slovenia'),
    ('01a1e8a9-8889-7300-8f23-ee6868419bc9','KR','South Korea U21'),
    ('01a25b1f-8f8d-74ed-9fdc-9031dca422cc','GB','FC St. Helens'),
    ('01a1f823-91df-727f-b855-a00dbc4abced','VN','Vietnam U17');

-- 2. Besorolás. Az iker már nem tiltó ok: számoljuk és eltároljuk.
CREATE TEMP TABLE cls ON COMMIT DROP AS
SELECT w.ref_id, w.new_cc, w.expect_name,
       r.id IS NOT NULL                       AS ref_exists,
       coalesce(r.status,'-')                 AS ref_status,
       r.entity_id, e.canonical_name, e.merged_into_id,
       t.id                                   AS team_id,
       t.gender, t.age_group, t.branch,
       coalesce(c.code,'NULL')                AS now_cc,
       s.code                                 AS source,
       (r.id IS NOT NULL
        AND pg_temp.toks(w.expect_name) = pg_temp.toks(e.canonical_name)) AS name_ok,
       EXISTS (SELECT 1 FROM identity.review_queue q
                WHERE q.source_id = r.source_id AND q.entity_kind = 'team'
                  AND q.source_entity_id = r.source_entity_id
                  AND w.new_cc = ANY (string_to_array(upper(coalesce(q.context->>'country_code','')), ','))) AS src_cc_ok,
       (SELECT count(*) FROM core.team t2
          JOIN core.entity e2 ON e2.id = t2.entity_id
          LEFT JOIN core.country c2 ON c2.id = t2.country_id
         WHERE t2.entity_id <> t.entity_id
           AND e2.kind = 'team' AND e2.merged_into_id IS NULL
           AND identity.fold_name(e2.canonical_name) = identity.fold_name(e.canonical_name)
           AND t2.gender = t.gender AND t2.age_group = t.age_group AND t2.branch = t.branch
           AND c2.code IS NOT NULL AND c2.code <> 'XX') AS twins,
       (SELECT coalesce(jsonb_agg(jsonb_build_object(
                   'entity_id', e2.id,
                   'name', e2.canonical_name,
                   'country_code', c2.code,
                   'matches', (SELECT count(*) FROM core.match m2
                                WHERE m2.home_team_id = t2.id OR m2.away_team_id = t2.id))
                 ORDER BY (SELECT count(*) FROM core.match m2
                            WHERE m2.home_team_id = t2.id OR m2.away_team_id = t2.id) DESC), '[]'::jsonb)
          FROM core.team t2
          JOIN core.entity e2 ON e2.id = t2.entity_id
          LEFT JOIN core.country c2 ON c2.id = t2.country_id
         WHERE t2.entity_id <> t.entity_id
           AND e2.kind = 'team' AND e2.merged_into_id IS NULL
           AND identity.fold_name(e2.canonical_name) = identity.fold_name(e.canonical_name)
           AND t2.gender = t.gender AND t2.age_group = t.age_group AND t2.branch = t.branch
           AND c2.code IS NOT NULL AND c2.code <> 'XX') AS twin_targets,
       'x'::text AS status
  FROM want w
  LEFT JOIN identity.source_entity_ref r ON r.id = w.ref_id
  LEFT JOIN core.entity e ON e.id = r.entity_id
  LEFT JOIN core.team t ON t.entity_id = e.id
  LEFT JOIN core.country c ON c.id = t.country_id
  LEFT JOIN ops.source s ON s.id = r.source_id;

UPDATE cls SET status = CASE
    WHEN NOT ref_exists             THEN 'kihagyva: hiányzó ref'
    WHEN ref_status <> 'active'     THEN 'kihagyva: a ref nem aktív'
    WHEN merged_into_id IS NOT NULL THEN 'kihagyva: merge-ölt entitás'
    WHEN team_id IS NULL            THEN 'kihagyva: hiányzó csapat'
    WHEN now_cc = new_cc            THEN 'már jó'
    WHEN now_cc <> 'XX'             THEN 'ütközés (más ország)'
    WHEN NOT name_ok                THEN 'kihagyva: elavult lista (név eltér)'
    WHEN NOT src_cc_ok              THEN 'kihagyva: forrás kód nem egyezik'
    WHEN twins > 0                  THEN 'javítandó (iker él → merge utána)'
    ELSE 'javítandó' END;

-- 3. Őr: számok.
--    Friss listán 31 írható sor lenne (26 iker nélküli + 5 ikeres). A 2026-12-14-i
--    állapotban a 26 már be van írva, ezért a futás 5 írható sort hoz (mind ikeres).
SELECT count(*) AS list_rows,
       count(*) FILTER (WHERE status LIKE 'javítandó%')        AS to_fix,
       count(*) FILTER (WHERE status = 'javítandó (iker él → merge utána)') AS to_fix_with_twin,
       count(*) FILTER (WHERE status = 'már jó')               AS already_fixed,
       count(*) FILTER (WHERE status = 'ütközés (más ország)') AS conflict,
       count(*) FILTER (WHERE status LIKE 'kihagyva%')         AS skipped,
       count(*) FILTER (WHERE twins > 0)                       AS with_twin
  FROM cls;

-- 4. Soronkénti kép, az iker adataival.
SELECT status, new_cc, canonical_name AS team, now_cc, source, twins, twin_targets
  FROM cls
 ORDER BY CASE WHEN status LIKE 'javítandó%' THEN 0 ELSE 1 END, status, team;

-- 5. Élesítés: csak `-v apply=true` esetén. Egy tranzakció, soronként zárolva.
\if :apply
WITH before AS (
    SELECT t.id, t.country_id AS old_country_id, to_jsonb(t) AS old_row
      FROM core.team t
      JOIN cls ON cls.team_id = t.id
     WHERE cls.status LIKE 'javítandó%'
       FOR UPDATE OF t
),
fixed AS (
    UPDATE core.team t
       SET country_id = nc.id
      FROM before b
      JOIN cls ON cls.team_id = b.id
      JOIN core.country nc ON nc.code = cls.new_cc
     WHERE t.id = b.id
    RETURNING t.id, nc.id AS new_country_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction', 'team', fi.id,
       jsonb_build_object(
           'policy', 'team-country-xx-fill-2026-12-14',
           'batch', 'xx-country-fill-twin-2026-12-14',
           'ref_id', cls.ref_id,
           'source', cls.source,
           'group', 'XX-pótlás (iker-őr nélkül)',
           'from_country_id', b.old_country_id,
           'to_country_id', fi.new_country_id,
           'new_cc', cls.new_cc,
           'evidence', 'aktív team-ref, a forrás országkódja ismert, a csapat országa XX; az iker nem tiltó ok, a merge a pótlás után jön',
           'twin_merge_targets', cls.twin_targets,
           'old_row', b.old_row),
       now()
  FROM fixed fi
  JOIN before b ON b.id = fi.id
  JOIN cls ON cls.team_id = fi.id;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

-- 6. Utóellenőrzés (apply után érdemi).
SELECT count(*) FILTER (WHERE c.code = cl.new_cc) AS correct_after,
       count(*) FILTER (WHERE c.code = 'XX')       AS still_xx
  FROM cls cl
  JOIN core.team t    ON t.id = cl.team_id
  JOIN core.country c ON c.id = t.country_id;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
