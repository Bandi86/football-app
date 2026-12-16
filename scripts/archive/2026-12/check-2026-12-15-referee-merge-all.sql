-- 2026-12-15 — a referee-kanonizáló 47 csoport entitás-merge: READ-ONLY záró ellenőrzés.
--
-- A csoportlistát a TSV-ből olvassa (egy forrás az igazságra), mint a
-- check-2026-12-12-referee-canonical.sql. Nem ír semmit.
--
-- Futtatás a repó gyökeréből:
--   psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--     -f scripts/archive/2026-12/check-2026-12-15-referee-merge-all.sql
--
-- Elvárt értékek (terv: docs/superpowers/plans/2026-12-15-referee-merge-47-groups.md):
--   teljes merge előtt (2026-12-15, 45 csoport már merge-elve):
--     csoport 1 entitással: 45 | G05: 2 | G44: 4; aktív entitás 51; alias 96/51;
--     archívum 45; audit referee_merge 45.
--   teljes merge után (G05 + G44 is):
--     csoport 1 entitással: 47, több entitásos csoport: 0;
--     aktív referee entitás a 96 névre: 47; alias: 96 (47 entitáson);
--     archívum 49; audit referee_merge 49; merge-ölt áldozat 49;
--     ref/meccs merge-ölt entitásra: 0; fold-ütközés: 0; pending: 0.

\set ON_ERROR_STOP on

CREATE TEMP TABLE g (
  group_id         text,
  canonical_name   text,
  variant_name     text,
  role             text,
  rule             text,
  review_queue_id  uuid
);

\copy g FROM 'scripts/archive/2026-12/corrections-2026-12-12-referee-canonical-groups.tsv' WITH (FORMAT csv, DELIMITER E'\t', HEADER true, QUOTE E'\b')

CREATE TEMP TABLE grp_entity AS
SELECT g.group_id, g.role, g.variant_name, q.source_id, q.source_entity_id,
       r.entity_id
  FROM g
  JOIN identity.review_queue q ON q.id = g.review_queue_id
  LEFT JOIN identity.source_entity_ref r
         ON r.source_id = q.source_id
        AND r.entity_kind = 'referee'
        AND r.source_entity_id = q.source_entity_id
        AND r.status = 'active';

\echo '=== 1) csoportok entitásszáma (teljes merge után elvárt: mindenhol 1) ==='
SELECT entitas_szam, count(*) AS csoportok
  FROM (
        SELECT group_id, count(DISTINCT entity_id) AS entitas_szam
          FROM grp_entity
         GROUP BY group_id
       ) x
 GROUP BY 1 ORDER BY 1;

\echo '=== 2) több entitásos csoportok (teljes merge után elvárt: 0 sor) ==='
SELECT group_id, count(DISTINCT entity_id) AS entitas_szam,
       string_agg(DISTINCT variant_name, ' | ' ORDER BY variant_name) AS nevek
  FROM grp_entity
 GROUP BY 1
HAVING count(DISTINCT entity_id) > 1
 ORDER BY 1;

\echo '=== 3) aktív referee entitás a 96 névre (elvárt: 51 most, 47 teljes merge után) ==='
SELECT count(DISTINCT e.id) AS entitas,
       count(DISTINCT identity.fold_name(g.variant_name)) AS nevek
  FROM g
  JOIN core.entity e
    ON e.kind = 'referee' AND e.merged_into_id IS NULL
   AND identity.fold_name(e.canonical_name) = identity.fold_name(g.variant_name);

\echo '=== 4) alias a 96 névre (elvárt: 96 alias sor; 51 entitás most, 47 után) ==='
SELECT count(*) AS alias_sorok,
       count(DISTINCT a.entity_id) AS entitas
  FROM g
  JOIN identity.alias a
    ON identity.fold_name(a.alias) = identity.fold_name(g.variant_name)
  JOIN core.entity e ON e.id = a.entity_id AND e.kind = 'referee';

\echo '=== 5) archívum és audit (elvárt: 45 most, 49 teljes merge után) ==='
SELECT (SELECT count(*) FROM ops.entity_merge_archive WHERE payload->>'kind' = 'referee') AS archive,
       (SELECT count(*) FROM ops.audit_event WHERE action = 'referee_merge') AS audit_merge,
       (SELECT count(*) FROM ops.audit_event WHERE action = 'referee_merge_restore') AS audit_restore;

\echo '=== 6) merge-ölt áldozat entitás a 96 névből (elvárt: 45 most, 49 teljes merge után) ==='
SELECT count(*) AS merged_victims
  FROM core.entity e
 WHERE e.kind = 'referee' AND e.merged_into_id IS NOT NULL
   AND identity.fold_name(e.canonical_name) IN (
         SELECT identity.fold_name(variant_name) FROM g);

\echo '=== 7) ref/meccs merge-ölt referee entitásra (elvárt: 0 / 0) ==='
SELECT (SELECT count(*)
          FROM identity.source_entity_ref r
          JOIN core.entity e ON e.id = r.entity_id
         WHERE e.kind = 'referee' AND e.merged_into_id IS NOT NULL) AS ref_merged_entity,
       (SELECT count(*)
          FROM core.match m
          JOIN core.entity e ON e.id = m.referee_entity_id
         WHERE e.kind = 'referee' AND e.merged_into_id IS NOT NULL) AS match_merged_referee;

\echo '=== 8) fold-ütközés az aktív referee entitások között (elvárt: 0 sor) ==='
SELECT identity.fold_name(e.canonical_name) AS fold, count(*) AS entitas
  FROM core.entity e
 WHERE e.kind = 'referee' AND e.merged_into_id IS NULL
   AND identity.fold_name(e.canonical_name) IN (
         SELECT identity.fold_name(variant_name) FROM g)
 GROUP BY 1 HAVING count(*) > 1 ORDER BY 1;

\echo '=== 9) pending review a 96 névből (elvárt: 0) ==='
SELECT count(*) AS pending
  FROM g
  JOIN identity.review_queue q ON q.id = g.review_queue_id
 WHERE q.status = 'pending';
