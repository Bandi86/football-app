-- 2026-12-10 — Kézi meccs-törlések auditjának kiegészítése a törölt id-kkel
--
-- PROBLÉMA
-- A 2026-11-21-i kézi törlések audit-sorai (`match_wrong_fixture_removed`)
-- csak indokot tartalmaznak, a törölt meccs-id-ket nem. A S73 és S74 batch-hez
-- egyáltalán nincs audit sor. Az id-k az `ops.dedupe_archive` soraiban
-- megvannak (`duplicate_id`).
--
-- MIT TESZ
--   1. A meglévő S72 és S78 események `detail`-jébe beírja a `match_ids`
--      tömböt (és `backfilled='2026-12-10'`).
--   2. S73 és S74 esetére létrehozza a hiányzó `match_wrong_fixture_removed`
--      eseményt, a `match_ids` listával és `backfilled` jelöléssel.
--   3. Soronként `audit_detail_backfill` eseményt ír (ki mit kapott).
--
-- IDEMPOTENCIA
-- Csak azt írja, ahol `detail->'match_ids'` még nincs, illetve ahol a batch
-- esemény még nincs meg.
--
-- VISSZAÁLLÍTÁS
--   UPDATE ops.audit_event SET detail = detail - 'match_ids' - 'backfilled'
--    WHERE id IN (... a backfill detail.target_event_id listája ...);
--   DELETE FROM ops.audit_event
--    WHERE action='match_wrong_fixture_removed' AND detail->>'batch' IN ('S73','S74')
--      AND detail->>'backfilled' = '2026-12-10';

BEGIN;

CREATE TEMP TABLE fill ON COMMIT DROP AS
SELECT e.id AS event_id, e.detail->>'reason' AS reason,
       CASE WHEN e.detail->>'reason' LIKE 'S78:%algériai%' THEN 'S78-algeriai'
            WHEN e.detail->>'reason' LIKE 'S78:%TBD%' THEN 'S78-tbd'
            WHEN e.detail->>'reason' LIKE 'S72:%' THEN 'S72'
       END AS csoport
  FROM ops.audit_event e
 WHERE e.action = 'match_wrong_fixture_removed'
   AND e.detail->'match_ids' IS NULL
   AND (e.detail->>'reason' LIKE 'S72:%'
        OR e.detail->>'reason' LIKE 'S78:%algériai%'
        OR e.detail->>'reason' LIKE 'S78:%TBD%');

\echo '=== DRY-RUN: kiegészítendő meglévő esemény ==='
SELECT csoport, count(*) FROM fill GROUP BY 1 ORDER BY 1;

\echo '=== DRY-RUN: létrehozandó hiányzó esemény (S73, S74) ==='
SELECT b.batch, count(DISTINCT a.duplicate_id) AS id_db
  FROM (VALUES ('S73'), ('S74')) b(batch)
  JOIN ops.dedupe_archive a ON a.note ~* ('^' || b.batch)
 WHERE NOT EXISTS (
        SELECT 1 FROM ops.audit_event e
         WHERE e.action='match_wrong_fixture_removed'
           AND e.detail->>'batch' = b.batch)
 GROUP BY 1 ORDER BY 1;

-- 1) Meglévő események kiegészítése.
WITH ids AS (
  SELECT 'S72' AS csoport,
         array_agg(a.duplicate_id ORDER BY a.duplicate_id) AS m
    FROM ops.dedupe_archive a WHERE a.note ~* '^S72'
  UNION ALL
  SELECT 'S78-algeriai', array_agg(a.duplicate_id ORDER BY a.duplicate_id)
    FROM ops.dedupe_archive a WHERE a.note ~* '^S78: algériai'
  UNION ALL
  SELECT 'S78-tbd', array_agg(a.duplicate_id ORDER BY a.duplicate_id)
    FROM ops.dedupe_archive a WHERE a.note ~* '^S78: TBD'
)
UPDATE ops.audit_event e
   SET detail = e.detail
                || jsonb_build_object('match_ids', ids.m,
                                      'backfilled', '2026-12-10')
  FROM fill f
  JOIN ids ON ids.csoport = f.csoport
 WHERE e.id = f.event_id;

-- 2) Hiányzó S73 / S74 események.
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'match_wrong_fixture_removed', 'match', NULL,
       jsonb_build_object(
         'batch', b.batch,
         'backfilled', '2026-12-10',
         'reason', b.batch || ': visszamenőleges audit a kézi törlésről (archívumból)',
         'match_ids', b.ids)
  FROM (
        SELECT x.batch, array_agg(a.duplicate_id ORDER BY a.duplicate_id) AS ids
          FROM (VALUES ('S73'), ('S74')) x(batch)
          JOIN ops.dedupe_archive a ON a.note ~* ('^' || x.batch)
         GROUP BY 1) b
 WHERE NOT EXISTS (
        SELECT 1 FROM ops.audit_event e
         WHERE e.action='match_wrong_fixture_removed'
           AND e.detail->>'batch' = b.batch);

-- 2b) S68c: az id-k már benne vannak `removed` néven; egységes kulcs.
UPDATE ops.audit_event e
   SET detail = e.detail || jsonb_build_object('match_ids', e.detail->'removed')
 WHERE e.action = 'match_wrong_fixture_removed'
   AND e.detail ? 'removed'
   AND e.detail->'match_ids' IS NULL;

-- 3) Backfill-audit.
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'audit_detail_backfill', 'audit_event', e.id,
       jsonb_build_object(
         'batch', 'audit-backfill-2026-12-10',
         'target_event_id', e.id,
         'match_ids_added', jsonb_array_length(e.detail->'match_ids'),
         'reason', 'a törölt meccs-id-k pótlása az archívumból')
  FROM ops.audit_event e
 WHERE e.action = 'match_wrong_fixture_removed'
   AND e.detail->>'backfilled' = '2026-12-10'
   AND NOT EXISTS (
        SELECT 1 FROM ops.audit_event x
         WHERE x.action='audit_detail_backfill'
           AND x.subject_id = e.id
           AND x.detail->>'batch' = 'audit-backfill-2026-12-10');

COMMIT;

\echo '=== ELLENŐRZÉS: batch-enkénti id-szám (audit vs archívum) ==='
SELECT b.batch,
       (SELECT count(*) FROM ops.audit_event e
         WHERE e.action='match_wrong_fixture_removed'
           AND (e.detail->>'reason' LIKE b.batch || '%'
                OR e.detail->>'batch' = b.batch)
           AND e.detail ? 'match_ids') AS audit_sor,
       (SELECT coalesce(sum(jsonb_array_length(e.detail->'match_ids')),0)
          FROM ops.audit_event e
         WHERE e.action='match_wrong_fixture_removed'
           AND (e.detail->>'reason' LIKE b.batch || '%'
                OR e.detail->>'batch' = b.batch)) AS id_db,
       (SELECT count(DISTINCT a.duplicate_id) FROM ops.dedupe_archive a
         WHERE a.note ~* ('^' || b.batch)) AS archiv_id
  FROM (VALUES ('S68c'), ('S72'), ('S73'), ('S74'), ('S78')) b(batch)
 ORDER BY 1;
