-- 2026-12-16 — placeholder-survivor-restore-2026-12-16 visszaállítása.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
WITH a AS (
  SELECT * FROM ops.audit_event
   WHERE action='match_status_fix' AND detail->>'policy'='placeholder-survivor-restore-2026-12-16'
), upd AS (
  UPDATE core.match m SET status='canceled', duplicate_placeholder=true, updated_at=now()
    FROM a WHERE m.id=a.subject_id
  RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(),'cli','match_status_fix_rollback','match',u.id,
  jsonb_build_object('policy','placeholder-survivor-restore-2026-12-16'), now() FROM upd u;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
