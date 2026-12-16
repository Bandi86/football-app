-- 2026-12-15 — referee_entity_id backfill: READ-ONLY záró ellenőrzés.
--
-- Futtatás a repó gyökeréből:
--   psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--     -f scripts/archive/2026-12/check-2026-12-15-referee-null-backfill.sql
--
-- Elvárt értékek (terv: docs/superpowers/plans/2026-12-15-referee-null-backfill.md):
--   Backfill ELŐTT (ma):
--     referee NULL + official referee sor: 11 989 meccs
--     ebből egyértelműen feloldható (backfill cél): 11 985 meccs / 2 800 entitás
--     kihagyott: 4 (3 több entitásra oldódó két-forrásos + 1 kétjelöltes)
--     audit referee_null_backfill: 0
--   Backfill UTÁN:
--     referee NULL + official sor: 4 (a 4 kihagyott)
--     ebből backfill cél: 0
--     audit referee_null_backfill: 11 985
--     audit referee_null_backfill_rollback: 0
--     referee_entity_id merge-ölt / nem referee entitásra: 0 / 0
--   Teljes rollback UTÁN:
--     referee NULL + official sor: 11 989
--     ebből backfill cél: 11 985
--     audit referee_null_backfill: 11 985 (megmarad, append-only)
--     audit referee_null_backfill_rollback: 11 985

\set ON_ERROR_STOP on

CREATE TEMP TABLE mo AS
SELECT o.match_id, o.source_id, o.name
  FROM fact.match_official o
 WHERE o.role = 'referee';

CREATE TEMP TABLE names AS
SELECT DISTINCT name FROM mo;

CREATE TEMP TABLE cand AS
SELECT fn, array_agg(DISTINCT entity_id ORDER BY entity_id) AS ents
  FROM (
        SELECT identity.fold_name(n.name) AS fn, e.id AS entity_id
          FROM names n
          JOIN core.entity e
            ON e.kind = 'referee'
           AND e.merged_into_id IS NULL
           AND identity.fold_name(e.canonical_name) = identity.fold_name(n.name)
        UNION
        SELECT identity.fold_name(n.name) AS fn, a.entity_id
          FROM names n
          JOIN identity.alias a
            ON identity.fold_name(a.alias) = identity.fold_name(n.name)
           AND a.status = 'reviewed'
          JOIN core.entity e
            ON e.id = a.entity_id
           AND e.kind = 'referee'
           AND e.merged_into_id IS NULL
       ) u
 GROUP BY fn;

CREATE TEMP TABLE res AS
SELECT m.id AS match_id, mo.name, mo.source_id, s.code AS source_code, cand.ents,
       (cand.ents IS NOT NULL AND cardinality(cand.ents) = 1) AS egyertelmu
  FROM core.match m
  JOIN mo ON mo.match_id = m.id
  JOIN ops.source s ON s.id = mo.source_id
  LEFT JOIN cand ON cand.fn = identity.fold_name(mo.name)
 WHERE m.referee_entity_id IS NULL;

CREATE TEMP TABLE cls AS
WITH mc AS (
    SELECT match_id,
           count(*) AS official_rows,
           count(*) FILTER (WHERE egyertelmu) AS resolved_rows,
           count(*) FILTER (WHERE NOT egyertelmu AND cardinality(ents) > 1) AS ambiguous_rows,
           count(*) FILTER (WHERE NOT egyertelmu AND COALESCE(cardinality(ents), 0) = 0) AS unmatched_rows,
           (array_agg(DISTINCT ents[1]) FILTER (WHERE egyertelmu)) AS jeloltek
      FROM res
     GROUP BY match_id
)
SELECT match_id, official_rows, resolved_rows, ambiguous_rows, unmatched_rows, jeloltek,
       CASE
         WHEN official_rows = resolved_rows AND ambiguous_rows = 0 AND unmatched_rows = 0
          AND cardinality(jeloltek) = 1
          AND EXISTS (SELECT 1 FROM core.entity e
                       WHERE e.id = mc.jeloltek[1] AND e.kind = 'referee' AND e.merged_into_id IS NULL)
           THEN 'javítandó'
         ELSE 'kihagyott'
       END AS verdict
  FROM mc;

\echo '=== 1) referee NULL + official referee sor (backfill után elvárt: összes 4, cél 0) ==='
SELECT count(*) AS osszes,
       count(*) FILTER (WHERE verdict = 'javítandó') AS backfill_cel_maradt,
       count(*) FILTER (WHERE verdict <> 'javítandó') AS kihagyott
  FROM cls;

\echo '=== 2) audit számok ==='
SELECT (SELECT count(*) FROM ops.audit_event
         WHERE action = 'referee_null_backfill'
           AND detail->>'policy' = 'referee-null-backfill-2026-12-15') AS audit_backfill,
       (SELECT count(DISTINCT subject_id) FROM ops.audit_event
         WHERE action = 'referee_null_backfill'
           AND detail->>'policy' = 'referee-null-backfill-2026-12-15') AS audit_backfill_meccs,
       (SELECT count(*) FROM ops.audit_event
         WHERE action = 'referee_null_backfill_rollback'
           AND detail->>'policy' = 'referee-null-backfill-2026-12-15') AS audit_rollback;

\echo '=== 3) audit old_row és új érték konzisztencia (elvárt: 0 / 0 / 0) ==='
WITH b AS (
    SELECT a.id AS audit_id,
           a.subject_id AS match_id,
           a.detail,
           m.referee_entity_id AS current_referee
      FROM ops.audit_event a
      LEFT JOIN core.match m ON m.id = a.subject_id
     WHERE a.action = 'referee_null_backfill'
       AND a.detail->>'policy' = 'referee-null-backfill-2026-12-15'
)
SELECT count(*) FILTER (WHERE detail->'old_row' IS NULL) AS nincs_old_row,
       count(*) FILTER (WHERE detail->'old_row'->>'referee_entity_id' IS NOT NULL
                          OR detail->>'old_referee_entity_id' IS NOT NULL) AS old_referee_nem_null,
       count(*) FILTER (
           WHERE current_referee IS NOT NULL
             AND current_referee <> (detail->>'new_referee_entity_id')::uuid
             AND NOT EXISTS (
                 SELECT 1 FROM ops.audit_event r
                  WHERE r.action = 'referee_null_backfill_rollback'
                    AND r.detail->>'backfill_audit_id' = b.audit_id::text
             )
       ) AS aktualis_elter
  FROM b;

\echo '=== 4) integritás: referee_entity_id merge-ölt / nem referee entitásra (elvárt: 0 / 0) ==='
SELECT (SELECT count(*)
          FROM core.match m JOIN core.entity e ON e.id = m.referee_entity_id
         WHERE e.kind = 'referee' AND e.merged_into_id IS NOT NULL) AS match_merged_entity,
       (SELECT count(*)
          FROM core.match m JOIN core.entity e ON e.id = m.referee_entity_id
         WHERE e.kind <> 'referee') AS match_nem_referee;

\echo '=== 5) a maradék kihagyott meccsek (backfill után elvárt: 4) ==='
SELECT c.match_id, c.official_rows, c.ambiguous_rows, c.unmatched_rows,
       (SELECT string_agg(x.code || ':' || x.name, ' | ')
          FROM (SELECT mo2.match_id, s2.code, mo2.name
                  FROM fact.match_official mo2 JOIN ops.source s2 ON s2.id = mo2.source_id
                 WHERE mo2.role = 'referee' AND mo2.match_id = c.match_id) x) AS official_nevek
  FROM cls c
 WHERE c.verdict <> 'javítandó'
 ORDER BY c.match_id;

\echo '=== 6) visszaállított sorok: backfill audit megvan, van rollback audit (rollback előtt 0 / 0) ==='
SELECT count(*) AS rollback_audit_parban,
       count(*) FILTER (WHERE m.referee_entity_id IS NULL) AS referee_ujra_null
  FROM ops.audit_event r
  JOIN core.match m ON m.id = r.subject_id
 WHERE r.action = 'referee_null_backfill_rollback'
   AND r.detail->>'policy' = 'referee-null-backfill-2026-12-15';
