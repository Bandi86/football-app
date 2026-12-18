-- 2026-12-18 — megszűnt (árva) fact.conflict sorok lezárása.
-- Policy: orphaned-conflict-cleanup-2026-12-18
--
-- PROBLÉMA
--   A korábbi dedupe-merge-ek és meccs-törlések után a törölt (áldozat)
--   meccsekhez tartozó fact.conflict sorok 'unresolved' állapotban maradtak:
--   a táblában nincs FK a core.match-re, és a merge_duplicate korábban nem
--   zárta le őket (a kód 2026-12-18 óta a 6d lépésben megteszi). 2026-12-18-i
--   mérés: 1198 unresolved sor 1164 nem létező meccshez (1162 közülük
--   ops.dedupe_archive áldozat). A 2026-12-02-i
--   corrections-2026-12-02-orphaned-material-conflicts.sql óta keletkeztek
--   (opened_at 2026-11-20 .. 2026-12-18), nagy részük 'match', 'status',
--   'result' és 'penalties' field_key-jel.
--
-- HATÓKÖR
--   fact.conflict: status 'unresolved' -> 'resolved_auto',
--   winner_observation_id = NULL, resolved_at = now(),
--   resolution_reason = 'a subject meccs már nem létezik (árva konfliktus,
--   dedupe-merge/törlés)' azokra a sorokra, ahol subject_kind='match' és a
--   subject_id-hez nincs core.match sor.
--   ops.audit_event: soronként egy 'conflict_resolve_orphaned' esemény,
--   detail.conflict_id + old_row (minden oszlop másolata a visszaállításhoz).
--   Semmi máshoz nem nyúl.
--
-- IDEMPOTENCIA
--   A target csak az unresolved árva sorokat tartalmazza; ismételt futás
--   0 sort ír (0 audit sor).
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>               (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-18-orphaned-conflicts.sql
--   (old_row-ból visszaállítja az unresolved állapotot, majd kötelező a
--   reverify az érintett napokra és az integrity ellenőrzés).

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT c.id, c.subject_id, c.field_key, c.severity, to_jsonb(c) AS old_row
  FROM fact.conflict c
 WHERE c.status = 'unresolved'
   AND c.subject_kind = 'match'
   AND NOT EXISTS (SELECT 1 FROM core.match m WHERE m.id = c.subject_id);

SELECT count(*) AS cel,
       count(DISTINCT subject_id) AS erintett_meccs
  FROM target;

DO $$
DECLARE
    n_target bigint;
    n_field text;
BEGIN
    SELECT count(*) INTO n_target FROM target;
    SELECT string_agg(field_key || '=' || n, ', ' ORDER BY field_key)
      INTO n_field
      FROM (
        SELECT field_key, count(*) AS n FROM target GROUP BY field_key
      ) s;
    RAISE NOTICE 'PRE-CHECK: árva unresolved konfliktus = %, meccs = %, bontás: %',
        n_target, (SELECT count(DISTINCT subject_id) FROM target), COALESCE(n_field, '-');
    IF n_target = 0 THEN
        RAISE NOTICE 'Nincs lezárandó árva konfliktus — no-op.';
    END IF;
END $$;

WITH upd AS (
    UPDATE fact.conflict c
       SET status = 'resolved_auto',
           winner_observation_id = NULL,
           resolved_at = now(),
           resolution_reason = 'a subject meccs már nem létezik (árva konfliktus, dedupe-merge/törlés)'
      FROM target t
     WHERE c.id = t.id
       AND c.status = 'unresolved'
    RETURNING c.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'conflict_resolve_orphaned', 'match', t.subject_id,
       jsonb_build_object(
           'policy', 'orphaned-conflict-cleanup-2026-12-18',
           'conflict_id', t.id,
           'field_key', t.field_key,
           'severity', t.severity,
           'old_status', 'unresolved',
           'new_status', 'resolved_auto',
           'reason', 'a subject meccs már nem létezik (árva konfliktus, dedupe-merge/törlés)',
           'old_row', t.old_row
       ), now()
  FROM target t
  JOIN upd u ON u.id = t.id;

DO $$
DECLARE
    n_remaining bigint;
BEGIN
    SELECT count(*) INTO n_remaining
      FROM fact.conflict c
     WHERE c.status = 'unresolved'
       AND c.subject_kind = 'match'
       AND NOT EXISTS (SELECT 1 FROM core.match m WHERE m.id = c.subject_id);
    RAISE NOTICE 'POST-CHECK: maradék árva unresolved = %', n_remaining;
    IF n_remaining <> 0 THEN
        RAISE EXCEPTION 'Lezáratlan árva konfliktus maradt: %', n_remaining;
    END IF;
END $$;

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
