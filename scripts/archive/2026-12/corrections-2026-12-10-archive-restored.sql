-- 2026-12-10 — Visszaállított meccsek megjelölése az archívumban
--
-- PROBLÉMA
-- Az `ops.dedupe_archive` néhány sora olyan meccset jelöl töröltnek
-- (`duplicate_id`), amely ma él a `core.match` táblában. Ez nem hiba a
-- történetben — a meccset visszaállítottuk —, de a nyers összevetés
-- ellentmondást lát. A sort megjelöljük, hogy ez látszódjon.
--
-- HATÓKÖR
-- Csak a kézi családok (`S37c`, `S78`) azon sorai, amelyeknél a `duplicate_id`
-- ma is létezik. A jelölés a `note` végére kerül, és audit sor készül róla:
--   action='dedupe_archive_mark_restored', subject='dedupe_archive'.
--
-- IDEMPOTENCIA
-- A már megjelölt sorokat kihagyja (`note NOT LIKE '%[visszaállítva%'`).
--
-- VISSZAÁLLÍTÁS
--   UPDATE ops.dedupe_archive SET note = (a.detail->>'old_note')
--     FROM ops.audit_event a
--    WHERE a.action='dedupe_archive_mark_restored'
--      AND a.detail->>'batch'='archive-restored-2026-12-10'
--      AND a.subject_id = ops.dedupe_archive.id;

BEGIN;

CREATE TEMP TABLE mark ON COMMIT DROP AS
SELECT a.id AS archive_id, a.duplicate_id, a.survivor_id, a.note AS old_note,
       a.note || ' [visszaállítva 2026-12-10: a meccs él, ez a sor csak történet]'
         AS new_note
  FROM ops.dedupe_archive a
 WHERE (a.note ~* '^S37c' OR a.note ~* '^S78')
   AND EXISTS (SELECT 1 FROM core.match m WHERE m.id = a.duplicate_id)
   AND a.note NOT LIKE '%[visszaállítva%';

\echo '=== DRY-RUN: megjelölendő archív sor ==='
SELECT count(*) AS jelolendo FROM mark;

\echo '=== Sorok ==='
SELECT duplicate_id, survivor_id = duplicate_id AS onmaga_survivor,
       left(old_note, 60) AS note
  FROM mark ORDER BY duplicate_id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'dedupe_archive_mark_restored', 'dedupe_archive', m.archive_id,
       jsonb_build_object(
         'batch', 'archive-restored-2026-12-10',
         'duplicate_id', m.duplicate_id,
         'survivor_id', m.survivor_id,
         'old_note', m.old_note,
         'reason', 'az archív sor törölt meccset jelöl, de a meccs ma él (visszaállítás)')
  FROM mark m;

UPDATE ops.dedupe_archive a
   SET note = m.new_note
  FROM mark m
 WHERE a.id = m.archive_id;

COMMIT;

\echo '=== ELLENŐRZÉS: jelöletlen, de élő archív sor (kézi család) ==='
SELECT count(*) AS maradt
  FROM ops.dedupe_archive a
 WHERE (a.note ~* '^S37c' OR a.note ~* '^S78')
   AND EXISTS (SELECT 1 FROM core.match m WHERE m.id = a.duplicate_id)
   AND a.note NOT LIKE '%[visszaállítva%';
