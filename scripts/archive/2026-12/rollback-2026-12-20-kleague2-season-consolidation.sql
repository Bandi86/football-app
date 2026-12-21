-- Rollback: 2026-12-20-kleague2-season-consolidation.sql
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
UPDATE core.match m SET season_id='01a1fa06-862d-7191-8bef-7f90290cb471', updated_at=now()
 WHERE m.id IN (SELECT subject_id FROM ops.audit_event WHERE action='match_season_consolidate' AND detail->>'policy'='kleague2-season-consolidation-2026-12-20');
DELETE FROM ops.audit_event WHERE action='match_season_consolidate' AND detail->>'policy'='kleague2-season-consolidation-2026-12-20';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
