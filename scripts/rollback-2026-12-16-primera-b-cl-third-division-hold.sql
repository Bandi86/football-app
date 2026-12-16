-- 2026-12-16 — Rollback: a Primera B [CL] 2026/27 harmadik osztályú sorainak
-- kivétele (ops.editorial_hold + audit visszavonása).
--
-- Csak azokat a hold sorokat törli, amelyek a
-- `primera-b-cl-third-division-hold-2026-12-16` batch-hez tartoznak.
-- Alapból dry-run; élesítés: -v apply=true.
-- Idempotens: második futás 0 DELETE, 0 audit.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT h.match_id, h.reason, h.note, h.created_at
  FROM ops.editorial_hold h
  JOIN ops.audit_event a
    ON a.action = 'match_editorial_hold'
   AND a.subject_kind = 'match'
   AND a.subject_id = h.match_id
   AND a.detail->>'batch' = 'primera-b-cl-third-division-hold-2026-12-16'
 WHERE h.reason = 'COMPETITION_THIRD_DIVISION_MISMATCH';

\echo '== ÖSSZESÍTŐ =='
SELECT count(*) AS visszavonando_hold FROM target;

\echo '== SOROK =='
SELECT match_id, reason, created_at FROM target ORDER BY match_id;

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
           'policy', 'primera-b-cl-third-division-hold-2026-12-16',
           'batch', 'primera-b-cl-third-division-hold-2026-12-16',
           'reason', 'rollback: a kivétel (hold) visszavonása',
           'old_hold_reason', 'COMPETITION_THIRD_DIVISION_MISMATCH'),
       now()
  FROM del d;
\else
\echo 'DRY-RUN: nincs írás (hold törlés és audit kimarad), a tranzakció ROLLBACK-kel zárul.'
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT (SELECT count(*) FROM ops.editorial_hold h
         WHERE h.reason = 'COMPETITION_THIRD_DIVISION_MISMATCH') AS hold_most,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action = 'match_editorial_hold_rollback'
           AND a.detail->>'batch' = 'primera-b-cl-third-division-hold-2026-12-16') AS rollback_audit;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
