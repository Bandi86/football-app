-- Rollback: 2026-12-23-gabon-oyem-lozo.sql
-- A policy által beszúrt `US Oyem` reviewed aliast és `forebet:13227` refet
-- törli, a `Lozo` pending aliast visszaállítja pending-re, majd törli a policy
-- audit sorait. Alapból dry-run; írás: -v apply=true. Idempotens.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

\if :apply
DELETE FROM identity.alias
 WHERE entity_id = '01a220db-1b49-71c2-96ce-269d5167f497'::uuid
   AND alias = 'US Oyem'
   AND reviewed_by = 'cli:gabon-relink-2026-12-23';

DELETE FROM identity.source_entity_ref r
 USING ops.source s
 WHERE r.source_id = s.id
   AND s.code = 'research'
   AND r.entity_kind = 'team'
   AND r.source_entity_id = 'forebet:13227'
   AND r.reviewed_by = 'cli:gabon-relink-2026-12-23';

UPDATE identity.alias a
   SET status = e.detail->'old_row'->>'status',
       reviewed_by = NULL,
       reviewed_at = NULL
  FROM ops.audit_event e
 WHERE e.subject_kind = 'alias'
   AND e.action = 'alias_reject'
   AND e.detail->>'policy' = 'gabon-oyem-lozo-relink-2026-12-23'
   AND e.subject_id = a.id;

DELETE FROM ops.audit_event
 WHERE detail->>'policy' = 'gabon-oyem-lozo-relink-2026-12-23'
   AND action IN ('identity_alias_add', 'identity_ref_link', 'alias_reject');
\else
SELECT action, subject_kind, subject_id
  FROM ops.audit_event
 WHERE detail->>'policy' = 'gabon-oyem-lozo-relink-2026-12-23'
 ORDER BY action, subject_id;
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
