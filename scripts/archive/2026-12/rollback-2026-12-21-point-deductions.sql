-- Rollback: 2026-12-21-point-deductions.sql
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
DELETE FROM ops.audit_event
 WHERE action='point_deduction_add' AND detail->>'policy'='point-deductions-2026-12-21';
DELETE FROM core.point_deduction
 WHERE id IN ('f232451b-edbf-4c78-bc5e-9717c2e48f58',
              '29b4c37e-f8fe-4fc6-8b70-e94faa7d7476',
              '4d926d73-3ecc-45da-aa56-4fce858209d9',
              '6f7223aa-93b1-462c-9460-7fa7480fdd2d',
              '3f65fac7-c5b1-402b-bb11-7de16c19a7a7',
              '8612db5b-e7c7-46c8-82fe-20dddaa6de47');
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
