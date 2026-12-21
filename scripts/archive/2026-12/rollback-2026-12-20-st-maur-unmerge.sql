-- Rollback: 2026-12-20-st-maur-unmerge.sql
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
DELETE FROM identity.alias a USING ops.audit_event e
 WHERE e.action='identity_alias_add' AND e.subject_kind='entity'
   AND e.subject_id='01a1fa06-47b1-7181-8201-cae07907e53f'
   AND e.detail->>'policy'='st-maur-unmerge-2026-12-20'
   AND a.entity_id=e.subject_id AND a.alias=e.detail->>'alias' AND a.reviewed_by='cli:2026-12-20-st-maur';
INSERT INTO identity.alias
SELECT * FROM jsonb_populate_recordset(null::identity.alias,
  (SELECT detail->'old_rows' FROM ops.audit_event
    WHERE action='identity_alias_remove' AND detail->>'policy'='st-maur-unmerge-2026-12-20' LIMIT 1))
ON CONFLICT DO NOTHING;
UPDATE core.entity e
   SET merged_into_id=(x.detail->'old_row'->>'merged_into_id')::uuid
  FROM ops.audit_event x
 WHERE e.id='01a1fa06-47b1-7181-8201-cae07907e53f'
   AND x.action='entity_unmerge_cleanup' AND x.subject_id=e.id
   AND x.detail->>'policy'='st-maur-unmerge-2026-12-20';
DELETE FROM ops.audit_event WHERE detail->>'policy'='st-maur-unmerge-2026-12-20';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)'
\endif
COMMIT;
