-- 2026-12-19 — real-sociedad-2-alias-2026-12-19 visszaállítása.
-- Törli az általa beszúrt reviewed aliast és audit eseményét.
BEGIN;
SET LOCAL search_path = public, core, ops, identity;

DELETE FROM identity.alias
 WHERE entity_id = 'ce073baf-489b-4de6-83be-ffa824be84ad'::uuid
   AND alias = 'Real Sociedad 2'
   AND country_code = 'ES' AND gender = 'male'
   AND age_group = 'senior' AND branch = 'senior'
   AND reviewed_by = 'alias-review-2026-12-19';

DELETE FROM ops.audit_event
 WHERE action = 'identity_alias_add'
   AND detail->>'policy' = 'real-sociedad-2-alias-2026-12-19';

COMMIT;
