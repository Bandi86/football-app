-- 2026-12-20 — Rollback: a két 2026-12-19-i Club Friendly S317 unresolved
-- result hold visszavonása (ops.editorial_hold + audit).
-- Alapból dry-run; élesítés: -v apply=true. Idempotens.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT h.match_id, h.reason
  FROM ops.editorial_hold h
  JOIN ops.audit_event a
    ON a.action = 'match_editorial_hold'
   AND a.subject_kind = 'match'
   AND a.subject_id = h.match_id
   AND a.detail->>'batch' = 'stale-2026-12-19-unresolved-hold-2026-12-20'
 WHERE h.match_id IN ('01a28d24-873e-750e-906a-7dfce1d96b76', '01a28d24-8c60-700e-ade5-3e5e5441f814')
   AND h.reason = 'S317_unresolved_result';

\echo '== ÖSSZESÍTŐ =='
SELECT count(*) AS visszavonando_hold FROM target;

\if :apply
WITH del AS (
    DELETE FROM ops.editorial_hold h
     USING target t
     WHERE h.match_id = t.match_id
       AND h.reason = t.reason
    RETURNING h.match_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_editorial_hold_rollback', 'match', d.match_id,
       jsonb_build_object(
           'policy', 'stale-2026-12-19-unresolved-hold-2026-12-20',
           'batch', 'stale-2026-12-19-unresolved-hold-2026-12-20',
           'reason', 'rollback: a S317 unresolved result hold visszavonása',
           'old_hold_reason', 'S317_unresolved_result'),
       now()
  FROM del d;
\else
\echo 'DRY-RUN: nincs írás (hold törlés és audit kimarad), ROLLBACK.'
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT (SELECT count(*) FROM ops.editorial_hold h
         WHERE h.match_id IN ('01a28d24-873e-750e-906a-7dfce1d96b76', '01a28d24-8c60-700e-ade5-3e5e5441f814')
           AND h.reason = 'S317_unresolved_result') AS hold_most,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action = 'match_editorial_hold_rollback'
           AND a.detail->>'batch' = 'stale-2026-12-19-unresolved-hold-2026-12-20') AS rollback_audit;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
