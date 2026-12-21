-- Rollback: 2026-12-20-j1-jef-missing-fixtures-fill.sql
-- Policy: j1-jef-missing-fixtures-fill-2026-12-20
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
DELETE FROM fact.match_link l
 USING ops.audit_event e
 WHERE e.subject_kind='match' AND e.subject_id=l.match_id
   AND e.detail->>'policy'='j1-jef-missing-fixtures-fill-2026-12-20'
   AND l.kind='source';
DELETE FROM core.match m
 USING ops.audit_event e
 WHERE e.subject_kind='match' AND e.subject_id=m.id
   AND e.detail->>'policy'='j1-jef-missing-fixtures-fill-2026-12-20';
DELETE FROM ops.audit_event WHERE detail->>'policy'='j1-jef-missing-fixtures-fill-2026-12-20';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
