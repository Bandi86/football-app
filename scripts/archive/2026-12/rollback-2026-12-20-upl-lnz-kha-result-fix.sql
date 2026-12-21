-- Rollback: 2026-12-20-upl-lnz-kha-result-fix.sql
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
INSERT INTO core.match_result
SELECT * FROM jsonb_populate_record(NULL::core.match_result,
  (SELECT detail->'old_result' FROM ops.audit_event
    WHERE action='match_result_delete' AND detail->>'policy'='upl-lnz-kha-result-fix-2026-12-20'
      AND subject_id='01a20cd5-16d3-7385-8650-3da0a0c547f9' ORDER BY created_at DESC LIMIT 1))
ON CONFLICT (match_id) DO NOTHING;
DELETE FROM ops.audit_event WHERE action='match_result_delete' AND detail->>'policy'='upl-lnz-kha-result-fix-2026-12-20';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
