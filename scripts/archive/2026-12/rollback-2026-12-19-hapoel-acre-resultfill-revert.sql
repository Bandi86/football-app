-- 2026-12-19 — hapoel-acre-resultfill-revert-2026-12-19 visszaállítása.
-- A manual_match_edit_revert audit detail-jéből visszaállítja a finished 2-6
-- állapotot, a match_result sort, a manual-ui observationt és a provenance-t.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
WITH a AS (
  SELECT DISTINCT ON (subject_id) subject_id, detail
    FROM ops.audit_event
   WHERE action = 'manual_match_edit_revert'
     AND detail->>'policy' = 'hapoel-acre-resultfill-revert-2026-12-19'
   ORDER BY subject_id, created_at DESC
), obs AS (
  INSERT INTO stage.observation
  SELECT (jsonb_populate_record(NULL::stage.observation, a.detail->'old_observation')).*
    FROM a
  ON CONFLICT (id) DO NOTHING
  RETURNING id
), res AS (
  INSERT INTO core.match_result
  SELECT (jsonb_populate_record(NULL::core.match_result, a.detail->'old_result')).*
    FROM a
  ON CONFLICT (match_id) DO NOTHING
  RETURNING match_id
), prov AS (
  INSERT INTO fact.provenance
  SELECT (jsonb_populate_record(NULL::fact.provenance, p)).*
    FROM a, jsonb_array_elements(a.detail->'old_provenance') AS p
  ON CONFLICT (subject_kind, subject_id, field_key, observation_id) DO NOTHING
  RETURNING subject_id
), upd AS (
  UPDATE core.match m
     SET status = a.detail->'old_row'->>'status', updated_at = now()
    FROM a
   WHERE m.id = a.subject_id
  RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'manual_match_edit_revert_rollback', 'match', u.id,
       jsonb_build_object('policy', 'hapoel-acre-resultfill-revert-2026-12-19'), now()
  FROM upd u;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
