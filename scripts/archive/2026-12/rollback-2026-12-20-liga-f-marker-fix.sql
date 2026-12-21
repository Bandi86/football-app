-- Rollback: 2026-12-20-liga-f-marker-fix.sql
-- A 24 áldozat csapat-entitás kontextusának visszaállítása female/women-re
-- (a merge-ek visszabontása után futtatandó; merge előtt is működik).
-- Policy: liga-f-marker-fix-2026-12-20
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
UPDATE core.team t
   SET gender = 'female', branch = 'women', age_group = 'senior'
 WHERE t.entity_id IN (
   SELECT subject_id FROM ops.audit_event
    WHERE action = 'team_context_fix' AND detail->>'policy' = 'liga-f-marker-fix-2026-12-20')
   AND t.id IN (SELECT (detail->'old_team'->>'id')::uuid FROM ops.audit_event
                 WHERE action = 'team_context_fix' AND detail->>'policy' = 'liga-f-marker-fix-2026-12-20');

UPDATE identity.alias a
   SET gender = 'female', branch = 'women', age_group = 'senior'
 WHERE a.entity_id IN (
   SELECT subject_id FROM ops.audit_event
    WHERE action = 'team_context_fix' AND detail->>'policy' = 'liga-f-marker-fix-2026-12-20')
   AND a.id IN (SELECT (x->>'id')::uuid
                  FROM ops.audit_event e,
                       jsonb_array_elements(e.detail->'old_aliases') x
                 WHERE e.action = 'team_context_fix'
                   AND e.detail->>'policy' = 'liga-f-marker-fix-2026-12-20');

DELETE FROM ops.audit_event
 WHERE action = 'team_context_fix' AND detail->>'policy' = 'liga-f-marker-fix-2026-12-20';
\else
\echo 'dry-run: nem történt írás (add -v apply=true)'
\endif
COMMIT;
