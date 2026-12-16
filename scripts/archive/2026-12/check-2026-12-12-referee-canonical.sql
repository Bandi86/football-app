-- 2026-12-12 — játékvezető-duplikátumok kanonikus alakja: READ-ONLY ellenőrzés.
--
-- A csoportlistát a TSV-ből olvassa (egy forrás az igazságra). Nem ír semmit.
-- Futtatás a repó gyökeréből:
--   psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--     -f scripts/archive/2026-12/check-2026-12-12-referee-canonical.sql
--
-- A script a MÉRT ÁLLAPOTOT (2026-12-15) várja: 0 pending, 96 referee
-- entitás (névenként 1), 96 alias (entitásonként 1). A csoportonkénti egy
-- entitás CSAK entitás-merge-dzsel érhető el (a bootstrap approve-create-all
-- után minden review-sor approved, ezért a kanonizáló script SKIP-el).
-- Terv: docs/superpowers/plans/2026-12-12-referee-canonical-duplicates.md
-- Merge-út: docs/superpowers/plans/2026-12-15-referee-entity-merge.md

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

\echo '=== 1) csoportok és szerepek ==='
SELECT count(*) AS nevek,
       count(DISTINCT group_id) AS csoportok,
       count(*) FILTER (WHERE role = 'canonical') AS canonical,
       count(*) FILTER (WHERE role = 'variant')   AS variant,
       count(*) FILTER (WHERE role = 'hold')      AS hold
  FROM g;

\echo '=== 2) review-sorok állapota ==='
SELECT q.status, count(*) AS sorok
  FROM g JOIN identity.review_queue q ON q.id = g.review_queue_id
 GROUP BY q.status ORDER BY 1;

\echo '=== 2b) hiányzó review-sor (elvárt: 0) ==='
SELECT count(*) AS hianyzo
  FROM g LEFT JOIN identity.review_queue q ON q.id = g.review_queue_id
 WHERE q.id IS NULL;

\echo '=== 3) létező referee entitás a 96 névre (mért elvárt: 96 entitás, névenként 1) ==='
SELECT count(DISTINCT e.id) AS erintett_entitas,
       count(DISTINCT identity.fold_name(e.canonical_name)) AS kulonbozo_nev
  FROM g
  JOIN core.entity e
    ON e.kind = 'referee' AND e.merged_into_id IS NULL
   AND identity.fold_name(e.canonical_name) = identity.fold_name(g.variant_name)
 WHERE g.role IN ('canonical','variant');

\echo '=== 4) alias a 96 névre (mért elvárt: 96 alias sor, 96 entitás) ==='
SELECT count(*) AS alias_sorok,
       count(DISTINCT a.entity_id) AS erintett_entitas
  FROM g
  JOIN identity.alias a
    ON identity.fold_name(a.alias) = identity.fold_name(g.variant_name)
  JOIN core.entity e ON e.id = a.entity_id AND e.kind = 'referee'
 WHERE g.role IN ('canonical','variant');

\echo '=== 5) országos kontextus a review-sorokban (ContextConflict kockázat; elvárt: 0) ==='
SELECT count(*) AS orszagos_sor
  FROM g JOIN identity.review_queue q ON q.id = g.review_queue_id
 WHERE q.context ? 'country_code';

\echo '=== 6) csoporton belüli entitás-megoszlás (mért elvárt: 46 csoport 2, G44 4; 1 csak merge-dzsel) ==='
SELECT g.group_id,
       count(DISTINCT r.entity_id) AS cel_entitas,
       string_agg(DISTINCT g.variant_name, ' | ' ORDER BY g.variant_name) AS variansok
  FROM g
  LEFT JOIN identity.review_queue q ON q.id = g.review_queue_id
  LEFT JOIN identity.source_entity_ref r
         ON r.source_id = q.source_id
        AND r.entity_kind = 'referee'
        AND r.source_entity_id = q.source_entity_id
        AND r.status = 'active'
 WHERE g.role IN ('canonical','variant')
 GROUP BY g.group_id
HAVING count(DISTINCT r.entity_id) > 1
 ORDER BY g.group_id;

\echo '=== 7) fold-ütközés a referee entitások között (elvárt: 0 sor) ==='
SELECT identity.fold_name(e.canonical_name) AS fold, count(*) AS entitas
  FROM core.entity e
 WHERE e.kind = 'referee' AND e.merged_into_id IS NULL
   AND identity.fold_name(e.canonical_name) IN (
     SELECT identity.fold_name(canonical_name) FROM g WHERE role IN ('canonical','variant'))
 GROUP BY 1 HAVING count(*) > 1 ORDER BY 1;

\echo '=== 8) audit a referee-canonical-2026-12-12 note-ra (2026-12-15 apply után: 45 referee_merge) ==='
SELECT action, count(*) AS sorok
  FROM ops.audit_event
 WHERE detail->>'note' = 'referee-canonical-2026-12-12'
    OR (action = 'referee_merge' AND detail->>'note' LIKE 'referee-canonical-2026-12-12%')
 GROUP BY action ORDER BY 1;

\echo '=== 9) HOLD sorok (2026-12-13 ota nincs: a G05/G44 dontes utan 0 sor) ==='
SELECT g.group_id, g.variant_name, q.status
  FROM g JOIN identity.review_queue q ON q.id = g.review_queue_id
 WHERE g.role = 'hold' ORDER BY g.group_id, g.variant_name;
