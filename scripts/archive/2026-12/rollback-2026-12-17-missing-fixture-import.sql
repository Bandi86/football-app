-- Visszaállás: 2026-12-17 ESPN fixture-fill (LaLiga 2 Celta Fortuna + League One)
-- FIGYELEM: a 2027-04-27-i League One sor egy v1 date_only placeholderrel
-- lett összeolvasztva; ennek visszaállításához a dedupe_archive payload kell.
BEGIN;
DELETE FROM ops.publish_gate
 WHERE match_id IN (SELECT match_id FROM ops.audit_20261217_missing_fixture_import);
DELETE FROM fact.provenance
 WHERE subject_kind='match'
   AND subject_id IN (SELECT match_id FROM ops.audit_20261217_missing_fixture_import);
DELETE FROM identity.source_entity_ref
 WHERE entity_kind='match'
   AND entity_id IN (SELECT match_id FROM ops.audit_20261217_missing_fixture_import);
DELETE FROM core.match
 WHERE id IN (SELECT match_id FROM ops.audit_20261217_missing_fixture_import);
DELETE FROM ops.audit_event WHERE action='missing_fixture_import' AND detail->>'policy'='espn-fixture-fill-2026-12-17';
COMMIT;
