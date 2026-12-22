-- 2026-12-22 — a stale-unresolved-hold-2026-12-22 batch visszaállítása.
-- Törli az ops.editorial_hold sorokat és audit eseményt ír.
--
-- FUTTATÁS: psql "$DATABASE_URL" -X -q -v ON_ERROR_STOP=1 -f <ez a fájl>
\set ON_ERROR_STOP on
BEGIN;

WITH t AS (
  SELECT a.subject_id AS match_id, a.detail->'old_row' AS old_row
    FROM ops.audit_event a
   WHERE a.action = 'match_editorial_hold'
     AND a.detail->>'batch' = 'stale-unresolved-hold-2026-12-22'
), d AS (
  DELETE FROM ops.editorial_hold h
   USING t
   WHERE h.match_id = t.match_id AND h.reason = 'S317_unresolved_result'
  RETURNING h.match_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_editorial_hold_reverted', 'match', d.match_id,
       jsonb_build_object('batch', 'stale-unresolved-hold-2026-12-22', 'reason', 'manual rollback'),
       now()
  FROM d;

\echo '== UTÓELLENŐRZÉS =='
SELECT (SELECT count(*) FROM ops.editorial_hold h
         WHERE h.reason = 'S317_unresolved_result'
           AND h.match_id IN (SELECT a.subject_id FROM ops.audit_event a
                               WHERE a.action = 'match_editorial_hold'
                                 AND a.detail->>'batch' = 'stale-unresolved-hold-2026-12-22')) AS maradt_hold;
COMMIT;
