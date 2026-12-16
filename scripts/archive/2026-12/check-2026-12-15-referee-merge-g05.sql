-- 2026-12-15 — G05 referee-entitás merge: READ-ONLY ellenőrzés.
--
-- G05 csoport (Carlos Andrés Gariano):
--   túlélő:  01a26999-9188-764d-aaf0-90855bffad64  (Carlos Andrés Gariano)
--   áldozat: 01a26999-9189-7011-b555-a893c07b19a2  (Andrés Carlos Gariano)
-- A script nem ír semmit; merge előtt és után is futtatható.
--
-- Futtatás a repó gyökeréből:
--   psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--     -f scripts/archive/2026-12/check-2026-12-15-referee-merge-g05.sql

\set ON_ERROR_STOP on
\set survivor '''01a26999-9188-764d-aaf0-90855bffad64'''
\set duplicate '''01a26999-9189-7011-b555-a893c07b19a2'''

\echo '=== 1) G05 entitások (merge után: áldozat merged_into_id = túlélő) ==='
SELECT e.id, e.canonical_name, e.merged_into_id, e.country_id,
       (SELECT count(*) FROM identity.alias a WHERE a.entity_id = e.id) AS aliasok,
       (SELECT count(*) FROM identity.source_entity_ref r WHERE r.entity_id = e.id) AS refek,
       (SELECT count(*) FROM core.match m WHERE m.referee_entity_id = e.id) AS meccsek
  FROM core.entity e
 WHERE e.id IN (:survivor, :duplicate)
 ORDER BY e.id;

\echo '=== 2) aliasok a túlélőn (merge után: a kanonikus + az áldozat neve) ==='
SELECT a.id, a.entity_id, a.alias, a.lang, a.status, a.method, a.reviewed_by
  FROM identity.alias a
 WHERE a.entity_id IN (:survivor, :duplicate)
 ORDER BY a.entity_id, a.alias;

\echo '=== 3) forrás-refek a G05 source_entity_id-kra ==='
SELECT r.source_id, r.source_entity_id, r.entity_id, r.method, r.status
  FROM identity.source_entity_ref r
 WHERE r.entity_kind = 'referee'
   AND r.source_entity_id IN ('carlosandresgariano', 'andrescarlosgariano')
 ORDER BY r.source_entity_id;

\echo '=== 4) archívum és audit a G05 áldozatra (merge előtt: 0 sor) ==='
SELECT a.id, a.merged_at, a.survivor_entity_id, a.duplicate_entity_id, a.note,
       jsonb_array_length(a.payload->'aliases') AS payload_alias,
       jsonb_array_length(a.payload->'refs') AS payload_ref,
       jsonb_array_length(a.payload->'match_ids') AS payload_match
  FROM ops.entity_merge_archive a
 WHERE a.duplicate_entity_id = :duplicate
 ORDER BY a.merged_at;

SELECT ev.id, ev.actor, ev.action, ev.subject_kind, ev.subject_id, ev.detail, ev.created_at
  FROM ops.audit_event ev
 WHERE ev.action = 'referee_merge'
   AND (ev.subject_id IN (:survivor, :duplicate)
        OR ev.detail->>'duplicate_entity_id' = '01a26999-9189-7011-b555-a893c07b19a2')
 ORDER BY ev.created_at;

\echo '=== 5) review-sorok a G05 nevekre (állapot változatlan marad) ==='
SELECT q.id, q.proposed_name, q.status, q.decided_by
  FROM identity.review_queue q
 WHERE q.entity_kind = 'referee'
   AND identity.fold_name(q.proposed_name) LIKE '%gariano%'
 ORDER BY q.id;
