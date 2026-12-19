-- 2026-12-19 — a 2026-12-18-i lejárt, eredmény nélküli scheduled meccsek közül
-- 17 átütemezett meccs kanonikus kickoffjának javítása a valós új időpontra.
-- Policy: stale-2026-12-18-rescheduled-2026-12-19
--
-- HÁTTÉR
--   A 2026-12-18-i 32 stale meccsből 13 valódi eredményt kapott (result-fill),
--   2 duplikátum a 12-19-i, illetve a research exact sorba olvadt (Araz–Şamaxı,
--   Hapoel Acre–Kafr Qasim). A maradék 17 meccs a források szerint NEM maradt a
--   12-18-i időpontban: mindegyiket későbbre ütemezték át. A v1-import
--   date_only (12:00Z) helyőrzői és a research/v1 sorok az eredeti 12-18-i
--   időponttal maradtak a kanonikus táblában.
--
--   A kickoff_at + kickoff_precision frissítése a valós új időpontra történik
--   (nem postponed): a források (LiveScore napi feed az új napra, a research
--   2026-12-20-i napi JSON, Flashscore fixture-lista, BBC/LiveScore meccs-oldal)
--   az új időpontot adják meg, és a meccsek a valós napon scheduled státusszal
--   jelennek meg. A régi állapot az audit old_row-ában marad; az időpontokat
--   nem találjuk ki.
--
-- HATÓKÖR
--   core.match.kickoff_at, core.match.kickoff_precision (17 sor)
--   ops.audit_event (17 sor, match_kickoff_correction, old_row másolattal)
--   Semmi máshoz nem nyúl. Utána footballctl reverify az érintett napokra
--   (2026-12-20..2026-12-23 és 2027-03-22), ami a publish gate-eket is átszámolja.
--
-- IDEMPOTENCIA
--   A target csak a várt régi (kickoff_at, kickoff_precision) párost tartalmazó
--   sorokat célozza; második futás 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-19-stale-2026-12-18-rescheduled-kickoff.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT * FROM (VALUES
  -- NPFL
  ('01a24b91-1c42-7402-b1b5-9676e8603997'::uuid, 'Enugu Rangers–Kano Pillars',
   '2026-12-18T15:00:00Z'::timestamptz, 'exact',
   '2026-12-20T15:00:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-20 (Eid 1881317) 15:00Z + research 2026-12-20 JSON ls1881317 15:00Z scheduled; footlive 20/12 15:00Z'),
  -- PSL
  ('01a26449-c319-774e-902a-c8acdba44253'::uuid, 'Stellenbosch FC–Mamelodi Sundowns FC',
   '2026-12-18T12:00:00Z'::timestamptz, 'date_only',
   '2026-12-20T13:30:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-20 (Eid 1840007) 13:30Z + research 2026-12-20 JSON ls1840007 13:30Z scheduled'),
  -- Premyer Liqa (AZE)
  ('01a25f6e-84b8-7451-ba7e-a89bb7cc2117'::uuid, 'Zira–Turan',
   '2026-12-18T12:00:00Z'::timestamptz, 'date_only',
   '2026-12-20T11:00:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-20 (Eid 1852944) 11:00Z + research 2026-12-20 JSON ls1852944 11:00Z scheduled'),
  ('01a25f6e-8571-774a-96f9-e0566d292650'::uuid, 'Neftçi–Qəbələ',
   '2026-12-18T12:00:00Z'::timestamptz, 'date_only',
   '2026-12-20T13:15:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-20 (Eid 1852949) 13:15Z + research 2026-12-20 JSON ls1852949 13:15Z scheduled'),
  ('01a25f6e-843a-7123-8067-e391b1978f41'::uuid, 'Safa–Qarabağ',
   '2026-12-18T12:00:00Z'::timestamptz, 'date_only',
   '2026-12-21T14:00:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-21 (Eid 1852948) 14:00Z'),
  ('01a25f6e-8669-70be-ac94-1fce843128e6'::uuid, 'Sumqayıt–FC Kapaz',
   '2026-12-18T12:00:00Z'::timestamptz, 'date_only',
   '2026-12-22T15:00:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-22 (Eid 1852943) 15:00Z'),
  -- Ghana Premier League
  ('01a25555-0f9d-7411-b6cd-12f65b7bafe2'::uuid, 'Swedru All Blacks–Dreams FC',
   '2026-12-18T12:00:00Z'::timestamptz, 'date_only',
   '2026-12-20T15:00:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-20 (Eid 1848653) 15:00Z + research 2026-12-20 JSON ls1848653 15:00Z scheduled'),
  ('01a25020-4bd9-750d-87c2-94181e24378a'::uuid, 'Berekum Chelsea–Karela United',
   '2026-12-18T12:00:00Z'::timestamptz, 'date_only',
   '2026-12-20T15:00:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-20 (Eid 1848656) 15:00Z + research 2026-12-20 JSON ls1848656 15:00Z scheduled'),
  ('01a25020-4b8c-747c-939a-c216e9508b8d'::uuid, 'Medeama–Bibiani Gold Stars',
   '2026-12-18T12:00:00Z'::timestamptz, 'date_only',
   '2026-12-20T15:00:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-20 (Eid 1848657) 15:00Z + research 2026-12-20 JSON ls1848657 15:00Z scheduled'),
  ('01a25020-4b64-762d-aa06-3df17e7e83ca'::uuid, 'Young Apostles–Hearts of Oak',
   '2026-12-18T12:00:00Z'::timestamptz, 'date_only',
   '2026-12-20T15:00:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-20 (Eid 1848654) 15:00Z + research 2026-12-20 JSON ls1848654 15:00Z scheduled'),
  ('01a25555-0ec4-7053-b008-e290b314ae4e'::uuid, 'Samartex–Basake Holy Stars',
   '2026-12-18T12:00:00Z'::timestamptz, 'date_only',
   '2026-12-20T16:00:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-20 (Eid 1848658) 16:00Z + research 2026-12-20 JSON ls1848658 16:00Z scheduled'),
  -- Liga Leumit (IL)
  ('01a25aaa-adc4-72b4-b7d4-cd7f89bee9f6'::uuid, 'Hapoel Kfar Shalem–Bnei Yehuda',
   '2026-12-18T12:00:00Z'::timestamptz, 'date_only',
   '2026-12-21T17:00:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-21 (Eid 1799390) 17:00Z + Flashscore websearch 21/12/2026'),
  ('01a2459f-6cee-7176-9483-d5fa2e28fda1'::uuid, 'Ironi Modiin–Hapoel Kfar Saba',
   '2026-12-18T12:00:00Z'::timestamptz, 'date_only',
   '2026-12-21T17:00:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-21 (Eid 1799392) 17:00Z + Flashscore websearch 21/12/2026'),
  ('01a25aaa-af1d-762a-8ab9-2ab0dabe773b'::uuid, 'Maccabi Kabilio Jaffa–FC Ashdod',
   '2026-12-18T12:00:00Z'::timestamptz, 'date_only',
   '2026-12-21T17:00:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-21 (Eid 1799395) 17:00Z + Flashscore websearch 21/12/2026'),
  -- Saudi First Division
  ('01a26453-b80a-7162-8bbd-2a9e6cddfb51'::uuid, 'Al Jabalain–Al-Adalah',
   '2026-12-18T12:00:00Z'::timestamptz, 'date_only',
   '2026-12-23T12:25:00Z'::timestamptz, 'exact',
   'Flashscore fixture-lista + meccs-oldal (egQxFl2T, eventStageStartTime 1798028700 = 2026-12-23 12:25Z, Round 16); a 12-18-i találkozó elhalasztva (Sofascore/Flashscore)'),
  ('01a26453-b7cb-7464-864a-6abd971c1aaa'::uuid, 'Hajer–Damac',
   '2026-12-18T12:00:00Z'::timestamptz, 'date_only',
   '2026-12-23T14:35:00Z'::timestamptz, 'exact',
   'Flashscore fixture-lista (APB89SPj, AD 1798036500 = 2026-12-23 14:35Z, Round 16) + xscores 23-12-2026; Sofascore: postponed 18/12'),
  -- Premier League 2
  ('01a287d9-4985-713f-80c1-b89f5e31cf81'::uuid, 'Norwich City U21–Ipswich Town U21',
   '2026-12-18T13:00:00Z'::timestamptz, 'exact',
   '2027-03-22T19:00:00Z'::timestamptz, 'exact',
   'LiveScore meccs-oldal schemaData startDate 2027-03-22T19:00:00Z (Eid 1870927) + BBC Sport event page (Mon 22 Mar 2027, kick off 19:00); a v1 12-19 placeholder duplikátuma a dedupe pair merge-dzsel megszűnt')
) AS t(id, label, old_kickoff_at, old_precision, new_kickoff_at, new_precision, evidence);

DO $$
DECLARE
    n int;
BEGIN
    SELECT count(*) INTO n FROM target t JOIN core.match m ON m.id = t.id
     WHERE m.kickoff_at = t.old_kickoff_at AND m.kickoff_precision = t.old_precision;
    IF n <> 17 THEN
        RAISE EXCEPTION 'őr: a 17 cél-sor kickoff/precíziója nem a várt régi érték (talált: %)', n;
    END IF;
END $$;

\echo '== ELŐTTE =='
SELECT t.id, t.label, m.kickoff_at, m.kickoff_precision, t.new_kickoff_at AS uj_kickoff, t.new_precision AS uj_prec
  FROM target t JOIN core.match m ON m.id = t.id ORDER BY t.new_kickoff_at, t.label;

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
           'policy', 'stale-2026-12-18-rescheduled-2026-12-19',
           'evidence', o.evidence,
           'old_row', o.old_row
       ), now()
  FROM upd u JOIN old o ON o.id = u.id;
\else
\echo 'DRY-RUN: nincs írás, ROLLBACK'
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT t.id, t.label, m.kickoff_at, m.kickoff_precision, m.status,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action = 'match_kickoff_correction'
           AND a.subject_id = t.id
           AND a.detail->>'policy' = 'stale-2026-12-18-rescheduled-2026-12-19') AS audit_sor
  FROM target t JOIN core.match m ON m.id = t.id ORDER BY t.new_kickoff_at, t.label;

\if :apply
SELECT 'APPLY: COMMIT' AS uzenet;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
