-- 2026-12-19 — stale-2026-12-18-rescheduled-2026-12-19 visszaállítása.
-- Az audit old_row alapján visszaállítja a kickoff_at/kickoff_precision
-- értékeket; utána footballctl reverify az érintett napokra
-- (2026-12-18..2026-12-23 és 2027-03-22).
\set ON_ERROR_STOP on
\if :{?apply}
\else  \set apply false
\endif

BEGIN;
\if :apply
WITH a AS (
    SELECT subject_id AS match_id, detail->'old_row' AS old_row
      FROM ops.audit_event
     WHERE action = 'match_kickoff_correction'
       AND detail->>'policy' = 'stale-2026-12-18-rescheduled-2026-12-19'
       AND NOT EXISTS (
           SELECT 1 FROM ops.audit_event r
            WHERE r.action = 'match_kickoff_correction_rollback'
              AND r.subject_id = ops.audit_event.subject_id
              AND r.detail->>'policy' = 'stale-2026-12-18-rescheduled-2026-12-19'
              AND r.created_at > ops.audit_event.created_at)
), upd AS (
    UPDATE core.match m
       SET kickoff_at = (a.old_row->>'kickoff_at')::timestamptz,
           kickoff_precision = a.old_row->>'kickoff_precision',
           updated_at = now()
      FROM a
     WHERE m.id = a.match_id
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_kickoff_correction_rollback', 'match', u.id,
       jsonb_build_object('policy', 'stale-2026-12-18-rescheduled-2026-12-19'), now()
  FROM upd u;
\else
\echo 'DRY-RUN: nincs írás, ROLLBACK'
\endif
\if :apply
COMMIT;
\else
ROLLBACK;
\endif
