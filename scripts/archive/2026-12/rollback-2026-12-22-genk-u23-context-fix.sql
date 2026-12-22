-- Rollback: 2026-12-22-genk-u23-context-fix.sql
-- A Genk U23 csapat age_group/branch értékét visszaállítja az audit old_row
-- alapján, majd törli a policy audit sorát.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
UPDATE core.team t
   SET age_group = e.detail->'old_row'->>'age_group',
       branch = e.detail->'old_row'->>'branch'
  FROM ops.audit_event e
 WHERE e.subject_kind = 'team'
   AND e.action = 'team_context_correction'
   AND e.detail->>'policy' = 'genk-u23-context-fix-2026-12-22'
   AND e.subject_id = t.id;

DELETE FROM ops.audit_event
 WHERE subject_kind = 'team'
   AND action = 'team_context_correction'
   AND detail->>'policy' = 'genk-u23-context-fix-2026-12-22';
\else
SELECT subject_id, detail->'old_row'->>'age_group' AS revert_age_group,
       detail->'old_row'->>'branch' AS revert_branch
  FROM ops.audit_event
 WHERE subject_kind = 'team'
   AND action = 'team_context_correction'
   AND detail->>'policy' = 'genk-u23-context-fix-2026-12-22';
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
