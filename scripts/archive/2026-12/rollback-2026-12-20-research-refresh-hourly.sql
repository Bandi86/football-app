-- 2026-12-20 — Rollback: research-refresh-hourly-2026-12-20
-- Visszaállítja a research policy events-ét az auditban tárolt old_events-re,
-- és törli az általa létrehozott slot-04..slot-23 jobokat az adott napra.
-- Alapból dry-run; írás: -v apply=true. Idempotens.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT DISTINCT ON (a.id)
       a.id AS audit_id,
       a.created_at,
       a.detail->'old_events' AS old_events,
       a.detail->>'slot_date' AS slot_date
  FROM ops.audit_event a
 WHERE a.action = 'source_policy_update'
   AND a.subject_kind = 'source_policy'
   AND a.detail->>'policy' = 'research-refresh-hourly-2026-12-20'
   AND NOT EXISTS (
        SELECT 1 FROM ops.audit_event r
         WHERE r.action = 'source_policy_update_rollback'
           AND r.detail->>'policy' = 'research-refresh-hourly-2026-12-20'
           AND r.detail->>'original_audit_id' = a.id::text
       )
 ORDER BY a.id, a.created_at DESC;

\echo '== ÖSSZESÍTŐ =='
SELECT count(*) AS visszavonando_policy FROM target;

\if :apply
WITH upd AS (
    UPDATE ops.source_policy p
       SET events = target.old_events,
           updated_at = now()
      FROM target
     WHERE p.source_slug = 'research'
    RETURNING target.audit_id, target.slot_date
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'source_policy_update_rollback', 'source_policy', NULL,
       jsonb_build_object(
         'policy', 'research-refresh-hourly-2026-12-20',
         'original_audit_id', u.audit_id::text,
         'restored_events', target.old_events
       ),
       now()
  FROM upd u JOIN target ON target.audit_id = u.audit_id;

DELETE FROM ops.job j
 USING target t
 WHERE j.source_slug = 'research' AND j.domain = 'day'
   AND j.event_type = 'refresh'
   AND j.time_window = t.slot_date
   AND j.entity_key >= 'slot-04'
   AND j.created_at >= t.created_at;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT source_slug, events FROM ops.source_policy WHERE source_slug = 'research';

SELECT status, count(*)
  FROM ops.job
 WHERE source_slug = 'research' AND event_type = 'refresh'
   AND time_window = (now() AT TIME ZONE 'UTC')::date::text
 GROUP BY status ORDER BY status;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
