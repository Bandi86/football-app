-- 2026-12-20 — a 2026-12-19-i lejárt, eredmény nélküli scheduled meccsek
-- közül 11 igazoltan átütemezett meccs kanonikus kickoffjának javítása a
-- valós új időpontra. Policy: stale-2026-12-19-rescheduled-2026-12-20
--
-- HÁTTÉR
--   A 2026-12-19-i stale scheduled sorok közül a források több meccset
--   későbbi napra (12-20 vagy 12-21) helyeztek át. A v1-import date_only
--   (12:00Z) helyőrzői és a research/v1 sorok az eredeti 12-19-i időponttal
--   maradtak a kanonikus táblában. A kickoff_at + kickoff_precision frissítése
--   a valós új időpontra történik (nem postponed): a LiveScore napi feed,
--   a research napi JSON és az ESPN API egyezően az új időpontot adja.
--
-- HATÓKÖR
--   core.match.kickoff_at, core.match.kickoff_precision (11 sor)
--   ops.audit_event (11 sor, match_kickoff_correction, old_row másolattal)
--   Semmi máshoz nem nyúl. Utána footballctl reverify a 2026-12-19..21 napokra.
--
-- IDEMPOTENCIA
--   A target csak a várt régi (kickoff_at, kickoff_precision) párost tartalmazó
--   sorokat célozza; második futás 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-stale-2026-12-19-rescheduled-kickoff.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT * FROM (VALUES
  -- Championnat: Division 1 (Gabon)
  ('01a28d26-750a-7780-b304-8695c467dcae'::uuid, 'CF Mounana–US Bitam',
   '2026-12-19T14:30:00Z'::timestamptz, 'exact',
   '2026-12-20T14:30:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-20 (Eid 1923322) 14:30Z scheduled + research 2026-12-20 JSON ls1923322 14:30Z scheduled'),
  ('01a28d26-77cb-74f3-87a0-568adbcf5eb6'::uuid, 'Union Sportive d''Oyem–Oyem AC',
   '2026-12-19T14:30:00Z'::timestamptz, 'exact',
   '2026-12-20T14:30:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-20 (Eid 1923333) 14:30Z scheduled + research 2026-12-20 JSON ls1923333 14:30Z scheduled'),
  ('01a28d26-7409-75d5-b3a0-31231a9bfdd2'::uuid, 'AS Stade Mandji–Stade Migoveen de Lambarene',
   '2026-12-19T14:30:00Z'::timestamptz, 'exact',
   '2026-12-20T14:30:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-20 (Eid 1923332) 14:30Z scheduled + research 2026-12-20 JSON ls1923332 14:30Z scheduled'),
  -- Ligue 1 (Benin / Burkina Faso)
  ('01a28d25-a310-766f-8252-ccbd28f21b1e'::uuid, 'Espoir de Savalou–Djeffa',
   '2026-12-19T15:00:00Z'::timestamptz, 'exact',
   '2026-12-20T15:00:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-20 (Eid 1898898) 15:00Z scheduled + research 2026-12-20 JSON ls1898898 15:00Z scheduled'),
  ('01a28d25-a995-76c9-87b3-c71c9f1898a3'::uuid, 'Salitas–US Comoe',
   '2026-12-19T15:30:00Z'::timestamptz, 'exact',
   '2026-12-20T15:30:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-20 (Eid 1915210) 15:30Z scheduled + research 2026-12-20 JSON ls1915210 15:30Z scheduled'),
  -- Copa de la Reina (Spanyolország)
  ('01a28d25-35c6-75fe-b443-7a049a575253'::uuid, 'Celta–Granada (Copa de la Reina)',
   '2026-12-19T17:00:00Z'::timestamptz, 'exact',
   '2026-12-20T11:00:00Z'::timestamptz, 'exact',
   'ESPN API event 401936727 2026-12-20T11:00Z Scheduled + research 2026-12-20 JSON espn401936727 11:00Z + Atlántico/La Voz de Galicia/AS (2026-12-19): a meteorológiai riasztás miatt a 12-19 18:00 helyett 12-20 12:00 CET (11:00Z)'),
  -- PSL (Dél-Afrika) — a 12-20-i openfoot sor a dedupe fixtures során ebbe olvadt
  ('01a26449-c35b-71e7-91ce-ca86243b5b9d'::uuid, 'AmaZulu FC–Kruger United',
   '2026-12-19T16:00:00Z'::timestamptz, 'exact',
   '2026-12-20T09:00:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-20 (Eid 1840015) 09:00Z scheduled + ESPN API event 401901981 2026-12-20T09:00Z Scheduled + research 2026-12-20 JSON espn401901981 09:00Z + openfoot 12-20 09:00Z'),
  -- Campionato Primavera 1 (Olaszország)
  ('01a24b8b-f42a-7124-af3b-aa1195177f0e'::uuid, 'Lazio U20–Hellas Verona U20',
   '2026-12-19T12:00:00Z'::timestamptz, 'date_only',
   '2026-12-21T10:00:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-21 (Eid 1875499) 10:00Z scheduled + research 2026-12-21 JSON ls1875499 10:00Z scheduled'),
  ('01a24b8b-f579-70a6-b642-1ca98250b860'::uuid, 'Sassuolo U20–Roma U20',
   '2026-12-19T12:00:00Z'::timestamptz, 'date_only',
   '2026-12-21T12:00:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-21 (Eid 1875496) 12:00Z scheduled + research 2026-12-21 JSON ls1875496 12:00Z scheduled'),
  -- Liga I (Románia)
  ('01a260b1-9d22-70b1-bc3e-83df38b2cd56'::uuid, 'U Craiova–Otelul Galati',
   '2026-12-19T12:00:00Z'::timestamptz, 'date_only',
   '2026-12-21T18:00:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-21 (Eid 1807357) 18:00Z scheduled + research 2026-12-21 JSON ls1807357 18:00Z scheduled'),
  -- Premier League (Anglia)
  ('01a1e9e7-725d-75a2-b12a-e79b5f987c88'::uuid, 'Chelsea–Aston Villa',
   '2026-12-19T12:00:00Z'::timestamptz, 'date_only',
   '2026-12-21T20:00:00Z'::timestamptz, 'exact',
   'LiveScore napi feed 2026-12-21 (Eid 1793722) 20:00Z scheduled + research 2026-12-21 JSON ls1793722 20:00Z scheduled')
) AS t(id, label, old_kickoff_at, old_precision, new_kickoff_at, new_precision, evidence);

DO $$
DECLARE
    n int;
BEGIN
    SELECT count(*) INTO n FROM target t JOIN core.match m ON m.id = t.id
     WHERE m.kickoff_at = t.old_kickoff_at AND m.kickoff_precision = t.old_precision;
    IF n <> 11 THEN
        RAISE EXCEPTION 'őr: a 11 cél-sor kickoff/precíziója nem a várt régi érték (talált: %)', n;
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
           'policy', 'stale-2026-12-19-rescheduled-2026-12-20',
           'evidence', o.evidence,
           'old_row', o.old_row
       ), now()
  FROM upd u JOIN old o ON o.id = u.id;
\else
\echo 'DRY-RUN: nincs írás, ROLLBACK'
\endif

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
