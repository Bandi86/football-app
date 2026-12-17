-- Visszaállás: 2026-12-17 FlashScore Primera Federación utolsó 13 fixture-pótlása
-- (a 2026/27 szezon 760/40 teljes állapotából a 13 utolsó hiányzó mérkőzés)
BEGIN;
DELETE FROM ops.publish_gate
 WHERE match_id IN (SELECT match_id FROM ops.audit_20261217_primera_fixture_import_final);
DELETE FROM fact.provenance
 WHERE subject_kind = 'match'
   AND subject_id IN (SELECT match_id FROM ops.audit_20261217_primera_fixture_import_final);
DELETE FROM identity.source_entity_ref
 WHERE entity_kind = 'match'
   AND entity_id IN (SELECT match_id FROM ops.audit_20261217_primera_fixture_import_final);
DELETE FROM core.match
 WHERE id IN (SELECT match_id FROM ops.audit_20261217_primera_fixture_import_final);
DELETE FROM ops.audit_event
 WHERE action = 'missing_fixture_import'
   AND detail->>'policy' = 'flashscore-fixture-fill-primera-final-20261217';
COMMIT;
