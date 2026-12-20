-- 2026-12-20 — Rollback: a 2026-12-19-i stale postponed javítás visszavonása.
-- Policy: stale-2026-12-19-postponed-2026-12-20
-- Alapból dry-run; élesítés: -v apply=true. Idempotens.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT a.subject_id AS match_id,
       (a.detail->'old_row'->>'kickoff_at')::timestamptz AS old_kickoff_at,
       a.detail->'old_row'->>'kickoff_precision' AS old_kickoff_precision,
       a.detail->'old_row'->>'status' AS old_status
  FROM ops.audit_event a
  JOIN core.match m ON m.id = a.subject_id
 WHERE a.action = 'match_status_fix'
   AND a.subject_kind = 'match'
   AND a.detail->>'policy' = 'stale-2026-12-19-postponed-2026-12-20'
   AND a.subject_id IN (
     '01a28d26-1fca-7793-b159-0b88a40a0ef7'::uuid,
     '01a28d26-d849-75bd-a133-b7d6951ad2fa'::uuid,
     '01a26449-c496-7558-8326-228b70cb48f1'::uuid
   )
   AND m.status = 'postponed'
 ORDER BY a.created_at DESC
 LIMIT 3;

\echo '== ÖSSZESÍTŐ =='
SELECT count(*) AS visszavonando_sor FROM target;

\if :apply
UPDATE core.match m
   SET kickoff_at = t.old_kickoff_at,
       kickoff_precision = t.old_kickoff_precision,
       status = t.old_status,
       updated_at = now()
  FROM target t
 WHERE m.id = t.match_id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_status_fix_rollback', 'match', t.match_id,
       jsonb_build_object(
         'policy', 'stale-2026-12-19-postponed-2026-12-20',
         'restored_kickoff_at', t.old_kickoff_at,
         'restored_kickoff_precision', t.old_kickoff_precision,
         'restored_status', t.old_status,
         'reason', 'rollback: a 2026-12-19 stale postponed javítás visszavonása'),
       now()
  FROM target t;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT m.id, m.kickoff_at AT TIME ZONE 'UTC' AS utc, m.kickoff_precision AS prec,
       m.status
  FROM core.match m
 WHERE m.id IN (
     '01a28d26-1fca-7793-b159-0b88a40a0ef7'::uuid,
     '01a28d26-d849-75bd-a133-b7d6951ad2fa'::uuid,
     '01a26449-c496-7558-8326-228b70cb48f1'::uuid
   );

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
