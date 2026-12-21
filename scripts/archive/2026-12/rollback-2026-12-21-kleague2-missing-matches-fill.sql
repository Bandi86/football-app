-- Rollback: 2026-12-21-kleague2-missing-matches-fill.sql
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
CREATE TEMP TABLE ids ON COMMIT DROP AS
SELECT subject_id AS match_id FROM ops.audit_event
 WHERE action='match_create_fill' AND detail->>'policy'='kleague2-missing-matches-fill-2026-12-21';
DELETE FROM fact.match_link WHERE match_id IN (SELECT match_id FROM ids);
DELETE FROM core.match_result WHERE match_id IN (SELECT match_id FROM ids);
DELETE FROM ops.audit_event
 WHERE action='match_create_fill' AND detail->>'policy'='kleague2-missing-matches-fill-2026-12-21';
DELETE FROM core.match WHERE id IN (SELECT match_id FROM ids);
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
