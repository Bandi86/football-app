-- Visszaállás: 2026-12-17 FlashScore Primera Federación fixture-fill (40 meccs)
-- A 37 date_only sor precíziója a fill során exact-ról date_only-ra javítva;
-- a rollback a létrehozott meccseket törli, a forrás-megfigyelések auditként megmaradnak.
BEGIN;
DELETE FROM ops.publish_gate
 WHERE match_id IN (SELECT match_id FROM ops.audit_20261217_primera_fixture_import);
DELETE FROM fact.provenance
 WHERE subject_kind = 'match'
   AND subject_id IN (SELECT match_id FROM ops.audit_20261217_primera_fixture_import);
DELETE FROM identity.source_entity_ref
 WHERE entity_kind = 'match'
   AND entity_id IN (SELECT match_id FROM ops.audit_20261217_primera_fixture_import);
DELETE FROM core.match
 WHERE id IN (SELECT match_id FROM ops.audit_20261217_primera_fixture_import);
DELETE FROM ops.audit_event
 WHERE action = 'missing_fixture_import'
   AND detail->>'policy' = 'flashscore-fixture-fill-primera-20261217';
COMMIT;
