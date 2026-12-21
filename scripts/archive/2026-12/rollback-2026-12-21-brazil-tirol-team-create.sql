-- Rollback: 2026-12-21-brazil-tirol-team-create.sql
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
UPDATE core.match
   SET away_team_id = '01a2501b-5c45-757b-9886-1081f2efb37d', updated_at = now()
 WHERE id = '01a2501f-9035-7364-9114-110be1441f26';

DELETE FROM ops.audit_event
 WHERE detail->>'policy' = 'brazil-tirol-team-create-2026-12-21';
DELETE FROM identity.alias WHERE id = 'be832bc0-7752-4ebd-9ab2-bd4c0e23cb14';
DELETE FROM core.team WHERE id = 'ba1de6d8-8f8e-479a-8b71-7446a35224ef';
DELETE FROM core.entity WHERE id = '52c87aea-18ad-4a3d-8f4d-9a33df7ad003';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
