-- 2026-12-14 — a dedupe_archive survivor javítás visszaállítása.
--
-- Az audit old_survivor_id-jéből ír vissza; csak akkor, ha a sor még a javított
-- értéket tartalmazza. Idempotens, saját audit-sorral.

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

\if :apply
WITH upd AS (
  UPDATE ops.dedupe_archive d
     SET survivor_id = (a.detail->>'old_survivor_id')::uuid
    FROM ops.audit_event a
   WHERE a.action = 'dedupe_archive_survivor_fix'
     AND a.detail->>'policy' = 'dedupe-archive-survivor-2026-12-14'
     AND d.id = a.subject_id
     AND d.survivor_id = (a.detail->>'new_survivor_id')::uuid
  RETURNING d.id AS archive_id, d.survivor_id AS restored_survivor_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'dedupe_archive_survivor_rollback', 'dedupe_archive', u.archive_id,
       jsonb_build_object(
           'policy', 'dedupe-archive-survivor-2026-12-14',
           'restored_survivor_id', u.restored_survivor_id)
  FROM upd u;

SELECT count(*) AS visszaallitott
  FROM ops.audit_event
 WHERE action = 'dedupe_archive_survivor_rollback'
   AND detail->>'policy' = 'dedupe-archive-survivor-2026-12-14'
   AND created_at > now() - interval '5 minutes';
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.' AS uzenet;
ROLLBACK;
\endif
