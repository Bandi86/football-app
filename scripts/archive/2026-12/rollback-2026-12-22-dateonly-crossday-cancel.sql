-- 2026-12-22 — a date-only-crossday-placeholder-2026-12-22 cancel visszaállítása.
-- Az ops.audit_event old_row alapján visszaállítja a core.match sorokat.
--
-- FUTTATÁS: psql "$DATABASE_URL" -X -q -v ON_ERROR_STOP=1 -f <ez a fájl>
\set ON_ERROR_STOP on
BEGIN;

WITH t AS (
  SELECT a.subject_id AS match_id,
         (a.detail->>'old_row')::jsonb AS old_row
    FROM ops.audit_event a
   WHERE a.action = 'duplicate_fixture_cancel'
     AND a.detail->>'batch' = 'date-only-crossday-placeholder-2026-12-22'
), upd AS (
  UPDATE core.match m
     SET status = (t.old_row->>'status'),
         duplicate_placeholder = COALESCE((t.old_row->>'duplicate_placeholder')::boolean, false),
         updated_at = now()
    FROM t
   WHERE m.id = t.match_id
  RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'duplicate_fixture_cancel_reverted', 'match', u.id,
       jsonb_build_object('batch', 'date-only-crossday-placeholder-2026-12-22',
                          'reason', 'manual rollback'), now()
  FROM upd u;

\echo '== UTÓELLENŐRZÉS =='
SELECT count(*) FILTER (WHERE status = 'scheduled' AND NOT duplicate_placeholder) AS visszaallitva
FROM core.match m
WHERE m.id IN (SELECT a.subject_id FROM ops.audit_event a
                WHERE a.action = 'duplicate_fixture_cancel'
                  AND a.detail->>'batch' = 'date-only-crossday-placeholder-2026-12-22');
COMMIT;
