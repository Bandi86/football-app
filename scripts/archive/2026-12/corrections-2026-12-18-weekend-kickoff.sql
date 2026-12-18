-- 2026-12-18 — S1: a 2026-12-14-i Teplice–Sparta és Turan–Araz kanonikus
-- kickoffjának javítása a duplikátum-merge után.
-- Policy: weekend-duplicate-kickoff-2026-12-18
--
-- PROBLÉMA
--   A `dedupe fixtures` a 2026-12-14-i duplikátumpároknál a korábban létrejött
--   sort tartotta meg túlélőként, pedig a másik sor hordozta a pontossági
--   (exact) és a research-szel egyező kickoffot:
--
--   1) Teplice–Sparta Praha (01a25109-c33e-73f2-9c3f-5fbbaa98cb79):
--      kanonikus kickoff 2026-12-14T12:00Z / date_only (v1 + manual-ui
--      placeholder), miközben a research livescore:1800511 mind a 75
--      megfigyelésében 18:00Z / exact, és a 2026-12-17-i statsinfo_import
--      audit is `statsinfo_kickoff: 2026-12-14T18:00:00+00:00`-t rögzít.
--      A valós kezdés 18:00 UTC (a checkpoint is ezt rögzíti).
--
--   2) Turan–Araz Naxçıvan (01a25f6e-81c0-733f-a2d6-51e3c956948a):
--      a 2026-12-17-i stale-repair manual-ui 15:15Z / exact értéket írt,
--      de a research livescore:1852935 13:00Z / exact (75 megfigyelés),
--      az openfoot is 13:00Z, és a research állapot-idősora 13:05Z-kor és
--      14:05Z-kor `live`, 15:05Z-kor `finished` — ez 13:00Z kezdéssel
--      konzisztens, 15:15Z-vel nem. A kanonikus érték 13:00Z / exact.
--
-- HATÓKÖR
--   core.match.kickoff_at és kickoff_precision (2 sor)
--   ops.audit_event (2 sor, match_kickoff_correction, old_row másolattal)
--   Semmi máshoz nem nyúl. A konfliktus-feloldást (Turan kickoff_at
--   research győztes) a footballctl resolve-conflict külön végzi.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>          (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl>  (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-18-weekend-kickoff.sql
--   (audit old_row alapján; reverify szükséges utána).

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT * FROM (VALUES
  ('01a25109-c33e-73f2-9c3f-5fbbaa98cb79'::uuid,
   '2026-12-14T12:00:00Z'::timestamptz, 'date_only',
   '2026-12-14T18:00:00Z'::timestamptz, 'exact',
   'research livescore:1800511 (75 megfigyelés, 18:00Z exact) + statsinfo_import audit 18:00Z + FK Teplice hivatalos; a v1-import/manual-ui 12:00Z date_only nap-helyőrző'),
  ('01a25f6e-81c0-733f-a2d6-51e3c956948a'::uuid,
   '2026-12-14T15:15:00Z'::timestamptz, 'exact',
   '2026-12-14T13:00:00Z'::timestamptz, 'exact',
   'research livescore:1852935 (75 megfigyelés, 13:00Z exact; 13:05Z/14:05Z live, 15:05Z finished) + openfoot 13:00Z + v1 sor 12-13-i date_only placeholder; a stale-repair manual-ui 15:15Z ellentmond a live/finished idősornak')
) AS t(id, old_kickoff_at, old_precision, new_kickoff_at, new_precision, evidence);

DO $$
DECLARE
    n int;
    r record;
BEGIN
    SELECT count(*) INTO n FROM target t JOIN core.match m ON m.id = t.id
     WHERE m.kickoff_at = t.old_kickoff_at AND m.kickoff_precision = t.old_precision;
    IF n <> 2 THEN
        RAISE EXCEPTION 'őr: a 2 cél-sor kickoff/precíziója nem a várt régi érték (talált: %)', n;
    END IF;
    FOR r IN SELECT t.id, m.kickoff_at, m.kickoff_precision FROM target t
             LEFT JOIN core.match m ON m.id = t.id LOOP
        IF r.kickoff_at IS NULL THEN
            RAISE EXCEPTION 'őr: hiányzó meccs %', r.id;
        END IF;
    END LOOP;
END $$;

\echo '== ELŐTTE =='
SELECT t.id, m.kickoff_at, m.kickoff_precision, t.new_kickoff_at AS uj_kickoff, t.new_precision AS uj_prec
  FROM target t JOIN core.match m ON m.id = t.id ORDER BY t.id;

\if :apply
WITH old AS (
    SELECT m.id, to_jsonb(m) AS old_row,
           t.new_kickoff_at, t.new_precision, t.evidence
      FROM core.match m JOIN target t ON t.id = m.id
     WHERE m.kickoff_at = t.old_kickoff_at AND m.kickoff_precision = t.old_precision
     FOR UPDATE OF m
), upd AS (
    UPDATE core.match m
       SET kickoff_at = o.new_kickoff_at,
           kickoff_precision = o.new_precision,
           updated_at = now()
      FROM old o
     WHERE m.id = o.id
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_kickoff_correction', 'match', u.id,
       jsonb_build_object(
           'policy', 'weekend-duplicate-kickoff-2026-12-18',
           'evidence', o.evidence,
           'old_row', o.old_row
       ), now()
  FROM upd u JOIN old o ON o.id = u.id;
\else
\echo 'DRY-RUN: nincs írás, ROLLBACK'
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT t.id, m.kickoff_at, m.kickoff_precision,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action = 'match_kickoff_correction'
           AND a.subject_id = t.id
           AND a.detail->>'policy' = 'weekend-duplicate-kickoff-2026-12-18') AS audit_sor
  FROM target t JOIN core.match m ON m.id = t.id ORDER BY t.id;

\if :apply
SELECT 'APPLY: COMMIT' AS uzenet;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
