-- 2026-12-11 — F1 ifjúsági team-ref relink: DRY-RUN (csak olvasás)
--
-- Kontextus: docs/superpowers/plans/2026-12-10-team-ref-repair.md (10.3 F1) és
-- docs/decisions/2026-12-11-f1-relink-incident.md (incidens, nyitott döntés).
-- Ez a fájl NEM ír. Nincs BEGIN/COMMIT, minden lekérdezés SELECT.
--
-- Futtatás:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/corrections-2026-12-11-f1-relink-dryrun.sql

\set ON_ERROR_STOP on

\echo '=== 1) F1 hatókör a terv szabálya szerint (U-markeres ref, senior cél) ==='
WITH base AS (
  SELECT DISTINCT r.id AS ref_id
    FROM identity.review_queue q
    JOIN identity.source_entity_ref r
      ON r.source_id = q.source_id AND r.entity_kind = 'team'
     AND r.source_entity_id = q.source_entity_id AND r.status = 'active'
    JOIN core.entity e ON e.id = r.entity_id AND e.kind = 'team' AND e.merged_into_id IS NULL
    JOIN core.team t ON t.id = e.id AND t.age_group = 'senior'
   WHERE q.entity_kind = 'team'
     AND q.proposed_name ~* '(^|\s|\()u[-\s]?[0-9]{2}(\s|\)|$)'
)
SELECT count(*) AS f1_pending_refs FROM base;

\echo '=== 2) U-markeres aktív team-refek célja korosztály szerint ==='
WITH u AS (
  SELECT DISTINCT r.id AS ref_id, t.age_group
    FROM identity.review_queue q
    JOIN identity.source_entity_ref r
      ON r.source_id = q.source_id AND r.entity_kind = 'team'
     AND r.source_entity_id = q.source_entity_id AND r.status = 'active'
    JOIN core.entity e ON e.id = r.entity_id AND e.kind = 'team'
    JOIN core.team t ON t.id = e.id
   WHERE q.entity_kind = 'team'
     AND q.proposed_name ~* '(^|\s|\()u[-\s]?[0-9]{2}(\s|\)|$)'
)
SELECT age_group, count(*) AS refs FROM u GROUP BY 1 ORDER BY 1;

\echo '=== 3) F1 idempotencia: a terv szabálya hány sort írna ma? ==='
WITH jelolt AS (
  SELECT r.id AS ref_id, e2.id AS new_entity
    FROM identity.review_queue q
    JOIN identity.source_entity_ref r
      ON r.source_id = q.source_id AND r.entity_kind = 'team'
     AND r.source_entity_id = q.source_entity_id AND r.status = 'active'
    JOIN core.entity e ON e.id = r.entity_id AND e.kind = 'team'
    JOIN core.team t ON t.id = e.id AND t.age_group = 'senior'
    JOIN core.entity e2 ON e2.kind = 'team' AND e2.merged_into_id IS NULL
     AND e2.canonical_name = e.canonical_name || ' U'
         || substring(q.proposed_name from '(?i)u[-\s]?([0-9]{2})')
    JOIN core.team t2 ON t2.id = e2.id AND t2.age_group = 'youth'
   WHERE q.entity_kind = 'team'
     AND q.proposed_name ~* '(^|\s|\()u[-\s]?[0-9]{2}(\s|\)|$)'
)
SELECT count(DISTINCT ref_id) AS refs, count(DISTINCT new_entity) AS new_entities FROM jelolt;

\echo '=== 4) Az incidens halmaza: a 2026-12-11-i batchben átírt refek (xmin) ==='
WITH moved AS (
  SELECT r.id, r.source_id, r.source_entity_id, r.entity_id,
         e.canonical_name, t.age_group
    FROM identity.source_entity_ref r
    JOIN core.entity e ON e.id = r.entity_id
    JOIN core.team t ON t.id = e.id
   WHERE r.xmin = 48971630
)
SELECT count(*) AS moved_refs,
       count(*) FILTER (WHERE age_group = 'youth') AS on_youth,
       count(*) FILTER (WHERE age_group <> 'youth') AS not_youth
  FROM moved;

\echo '=== 5) Audit állapot ehhez a batchhez ==='
SELECT action, count(*) AS rows
  FROM ops.audit_event
 WHERE detail->>'batch' = 'u-ref-relink-2026-12-10'
 GROUP BY 1 ORDER BY 1;

\echo '=== 6) A mozgatott refek forrás-oldalai: hány név van ugyanarra az oldalra? ==='
WITH moved AS (
  SELECT r.id, r.source_id, r.source_entity_id, r.entity_id
    FROM identity.source_entity_ref r
   WHERE r.xmin = 48971630
),
names AS (
  SELECT m.id AS ref_id, m.source_entity_id,
         count(DISTINCT q.proposed_name) FILTER (WHERE q.status = 'approved') AS approved_names
    FROM moved m
    LEFT JOIN identity.review_queue q
      ON q.entity_kind = 'team' AND q.source_id = m.source_id
     AND q.source_entity_id = m.source_entity_id
   GROUP BY 1, 2
)
SELECT CASE WHEN approved_names IS NULL THEN 'nincs approved sor'
            WHEN approved_names = 0 THEN 'nincs approved sor'
            WHEN approved_names = 1 THEN 'egy approved név'
            ELSE 'több approved név (keresztezett)' END AS osztaly,
       count(*) AS refs
  FROM names GROUP BY 1 ORDER BY 2 DESC;

\echo '=== 7) Aktív ref merge-ölt entitásra ==='
SELECT count(*) AS merged_targets
  FROM identity.source_entity_ref r
  JOIN core.entity e ON e.id = r.entity_id
 WHERE r.status = 'active' AND e.merged_into_id IS NOT NULL;

\echo '=== 8) A mozgatott 126 ref és a jóváhagyott review-sor egyezése ==='
WITH moved AS (
  SELECT r.id AS ref_id, r.source_id, r.source_entity_id, r.entity_id
    FROM identity.source_entity_ref r
   WHERE r.xmin = 48971630
),
j AS (
  SELECT m.ref_id, q.proposed_name, q.context->>'country_code' AS ctx_cc,
         c.code AS cur_cc, e.canonical_name AS cur_name
    FROM moved m
    LEFT JOIN LATERAL (
      SELECT proposed_name, context FROM identity.review_queue q
       WHERE q.entity_kind = 'team' AND q.source_id = m.source_id
         AND q.source_entity_id = m.source_entity_id AND q.status = 'approved'
       LIMIT 1) q ON true
    JOIN core.entity e ON e.id = m.entity_id
    LEFT JOIN core.team t ON t.id = e.id
    LEFT JOIN core.country c ON c.id = t.country_id
)
SELECT count(*) AS refs,
       count(*) FILTER (WHERE ctx_cc IS NULL OR ctx_cc IN ('XX','')) AS ctx_unknown,
       count(*) FILTER (WHERE ctx_cc NOT IN ('XX','') AND cur_cc IS DISTINCT FROM ctx_cc) AS cc_mismatch,
       count(*) FILTER (WHERE proposed_name IS DISTINCT FROM cur_name) AS name_mismatch
  FROM j;

\echo '=== 9) Megjegyzés ==='
\echo 'A 6. és 8. pont azt méri, hogy a ref egyezik-e a review-sor nevével és országával.'
\echo 'A keresztezett eset (a review-név az ELLENFÉL) SQL-ből nem látszik: azt a forrás'
\echo 'csapatoldalának ellenőrzése dönti el (A opció, 126 oldal).'

