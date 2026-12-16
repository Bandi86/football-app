-- 2026-12-15 — referee_entity_id backfill visszaállítása az auditból.
--
-- A `scripts/archive/2026-12/corrections-2026-12-15-referee-null-backfill.sql` által írt
-- meccseket állítja vissza referee_entity_id = NULL-ra (az audit
-- `detail.old_row.referee_entity_id` / `old_referee_entity_id` értékére) és
-- visszaadja az `updated_at` előtte-értékét.
--
-- FELTÉTELEK
--   - csak olyan backfill audit-sor, amit még nem állítottunk vissza
--     (nincs későbbi 'referee_null_backfill_rollback' ugyanarra a backfill id-ra);
--   - a meccs referee_entity_id-ja MOST is a backfill által beírt érték
--     (ha közben más entitásra változott, a sor SKIP, nem írjuk felül).
--
-- FUTTATÁS
--   Dry-run (alapértelmezett, csak SELECT + temp táblák, ROLLBACK):
--     psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--       -f scripts/archive/2026-12/rollback-2026-12-15-referee-null-backfill.sql
--   Élesítés (egy tranzakció):
--     psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--       -v apply=true -f scripts/archive/2026-12/rollback-2026-12-15-referee-null-backfill.sql
--
-- IDEMPOTENCIA
--   A rollback audit jelöli a visszaállított backfill sorokat, ezért a
--   második futás 0 sort állít vissza és 0 auditot ír.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;
SET LOCAL statement_timeout = '300s';

CREATE TEMP TABLE todo ON COMMIT DROP AS
SELECT a.id AS backfill_audit_id,
       a.subject_id AS match_id,
       a.detail->'old_row'->>'referee_entity_id' AS old_referee_entity_id,
       a.detail->>'new_referee_entity_id' AS new_referee_entity_id,
       CASE
         WHEN m.id IS NULL THEN 'kihagyva: nincs ilyen meccs'
         WHEN m.referee_entity_id IS DISTINCT FROM (a.detail->>'new_referee_entity_id')::uuid
           THEN 'kihagyva: időközben változott'
         ELSE 'visszaállítandó'
       END AS verdict
  FROM ops.audit_event a
  LEFT JOIN core.match m ON m.id = a.subject_id
 WHERE a.action = 'referee_null_backfill'
   AND a.detail->>'policy' = 'referee-null-backfill-2026-12-15'
   AND NOT EXISTS (
         SELECT 1
           FROM ops.audit_event r
          WHERE r.action = 'referee_null_backfill_rollback'
            AND r.detail->>'backfill_audit_id' = a.id::text
       );

\echo '== ROLLBACK ÖSSZESÍTŐ =='
SELECT count(*) AS backfill_audit_osszesen,
       count(*) FILTER (WHERE verdict = 'visszaállítandó') AS visszaallitando,
       count(*) FILTER (WHERE verdict LIKE 'kihagyva%') AS kihagyott
  FROM todo;

\echo '== KIHAGYOTT SOROK (ha van) =='
SELECT backfill_audit_id, match_id, new_referee_entity_id, verdict
  FROM todo
 WHERE verdict <> 'visszaállítandó'
 ORDER BY match_id;

\echo '== MINTA (5 visszaállítandó) =='
SELECT match_id, old_referee_entity_id, new_referee_entity_id
  FROM todo
 WHERE verdict = 'visszaállítandó'
 ORDER BY match_id LIMIT 5;

\if :apply
WITH before AS (
    SELECT m.id,
           m.referee_entity_id AS current_referee_entity_id,
           m.updated_at AS current_updated_at,
           t.backfill_audit_id,
           NULLIF(t.old_referee_entity_id, '')::uuid AS restore_referee_entity_id,
           NULLIF(t.old_referee_entity_id, '')::uuid AS old_referee_entity_id,
           (SELECT (a.detail->'old_row'->>'updated_at')::timestamptz
              FROM ops.audit_event a WHERE a.id = t.backfill_audit_id) AS restore_updated_at
      FROM core.match m
      JOIN todo t ON t.match_id = m.id AND t.verdict = 'visszaállítandó'
     WHERE m.referee_entity_id = t.new_referee_entity_id::uuid
       FOR UPDATE OF m
),
upd AS (
    UPDATE core.match m
       SET referee_entity_id = b.old_referee_entity_id,
           updated_at = COALESCE(b.restore_updated_at, now())
      FROM before b
     WHERE m.id = b.id
       AND m.referee_entity_id = b.current_referee_entity_id
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'referee_null_backfill_rollback', 'match', u.id,
       jsonb_build_object(
           'policy', 'referee-null-backfill-2026-12-15',
           'backfill_audit_id', b.backfill_audit_id,
           'reason', 'rollback: referee_entity_id vissza NULL-ra az audit old_row-jából',
           'from_referee_entity_id', b.current_referee_entity_id,
           'restored_referee_entity_id', b.restore_referee_entity_id),
       now()
  FROM upd u
  JOIN before b ON b.id = u.id;
\else
\echo 'DRY-RUN: nincs írás (UPDATE és audit kimarad), a tranzakció ROLLBACK-kel zárul.'
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT (SELECT count(*)
          FROM todo t
          JOIN core.match m ON m.id = t.match_id
         WHERE t.verdict = 'visszaállítandó'
           AND m.referee_entity_id = t.new_referee_entity_id::uuid) AS visszaallitando_maradt,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action = 'referee_null_backfill_rollback'
           AND a.detail->>'policy' = 'referee-null-backfill-2026-12-15') AS audit_rollback_sor;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
