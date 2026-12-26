-- Az orphan-match-provenance-reconciliation.sql audit snapshotjának visszajátszása.
-- A rollback a korábbi árva hivatkozásokat állítja vissza, ezért az integrity
-- árva-hivatkozás számlálója ismét nem nulla lesz.

\set ON_ERROR_STOP on
BEGIN;

CREATE TEMP TABLE reconciliation_snapshot ON COMMIT DROP AS
SELECT subject_id AS match_id, detail
  FROM ops.audit_event
 WHERE action = 'orphan_match_reference_reconciled'
   AND detail->>'policy' = 'orphan-match-provenance-reconciliation-2026-12-26';

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM reconciliation_snapshot s
    JOIN core.match m ON m.id = s.match_id
  ) THEN
    RAISE EXCEPTION 'egy érintett core.match azóta létrejött; kézi rollback döntés kell';
  END IF;
END $$;

INSERT INTO fact.provenance
SELECT p.*
  FROM reconciliation_snapshot s
 CROSS JOIN LATERAL jsonb_populate_recordset(NULL::fact.provenance,
                                             s.detail->'old_provenance') AS p;

UPDATE identity.source_entity_ref r
   SET status = old_ref.status,
       reviewed_by = old_ref.reviewed_by
  FROM reconciliation_snapshot s
 CROSS JOIN LATERAL jsonb_populate_recordset(
       NULL::identity.source_entity_ref,
       s.detail->'old_active_refs') AS old_ref
 WHERE r.id = old_ref.id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'orphan_match_reference_reconciliation_rollback', 'match', s.match_id,
       jsonb_build_object(
         'policy', 'orphan-match-provenance-reconciliation-2026-12-26',
         'restored_provenance_rows', jsonb_array_length(s.detail->'old_provenance'),
         'restored_active_refs', jsonb_array_length(s.detail->'old_active_refs')
       )
  FROM reconciliation_snapshot s;

COMMIT;
