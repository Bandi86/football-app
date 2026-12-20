-- 2026-12-20 — a 2026-12-19-i stale scheduled sorok közül 3 halasztott
-- meccs állapot-/időpont-javítása. Policy: stale-2026-12-19-postponed-2026-12-20
--
-- HÁTTÉR
--   A 2026-12-19-i stale scheduled sorok közül három meccs hivatalosan
--   elhalasztásra került (nem lejátszották):
--   * Berkhamsted–Malvern Town (Southern League Premier: South, 2026/27):
--     a v1-import sor tévesen 2026-12-19 15:00Z-re került (date_only helyett
--     exact). A valós eredeti időpont 2026-12-18 19:45Z (péntek) volt; a
--     Malvern Gazette 2026-12-18 19:34Z cikke szerint az M42-es balesetek
--     miatt halasztották el, új időpont egyelőre nincs. LiveScore feed
--     2026-12-18 event 1839262 "Postp.", Esd 20261218194500. A 2026-12-18-i
--     mezőn nincs másik Berkhamsted–Malvern sor.
--   * Tagour Provincial Club–Wombeye (Super Ligue, Niger, 15. forduló):
--     BetExplorer Super Ligue 2026/2027 Results oldal: "Tagour Provincial
--     Club - Wombeye POSTP."; a 2026-12-19 15:00Z exact időpont marad.
--   * Orlando Pirates–Polokwane City (PSL, 2026/27): a v1-import
--     date_only placeholder 2026-12-19 12:00Z volt; a PSL a meccset
--     korábban 2026-12-22 19:30 SAST (17:30Z) időpontra tette, majd
--     2026-12-15-én hivatalosan elhalasztotta (Soccer Laduma, KickOff,
--     iDiski Times, SuperSport, Foot Africa; új időpont 2027-ben, TBC).
--     A sor a ténylegesen kijelölt utolsó időpontra (2026-12-22 17:30Z
--     exact) kerül, status postponed.
--
-- HATÓKÖR
--   core.match: kickoff_at, kickoff_precision (csak ahol változik), status
--   ('scheduled' -> 'postponed'), updated_at (3 sor)
--   ops.audit_event (3 sor, action = match_status_fix, old_row másolattal)
--   Semmi máshoz nem nyúl. Utána footballctl reverify a 2026-12-18..22 napokra.
--
-- IDEMPOTENCIA
--   A target csak a várt régi (status='scheduled', kickoff_at, precision)
--   párost tartalmazó, eredmény nélküli sorokat célozza; második futás
--   0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-stale-2026-12-19-postponed.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT v.id, v.label, v.new_kickoff_at, v.new_precision, v.reason
  FROM (VALUES
    ('01a28d26-1fca-7793-b159-0b88a40a0ef7'::uuid, 'Berkhamsted–Malvern Town',
     '2026-12-18 19:45:00+00'::timestamptz, 'exact',
     'Southern League Premier: South 2026/27, eredeti időpont 2026-12-18 19:45Z (LiveScore 1839262 Postp., Esd 20261218194500); a Malvern Gazette 2026-12-18 19:34Z szerint M42 balesetek miatt elhalasztva, új időpont TBC. A v1 sor tévesen 2026-12-19 15:00Z exact volt.'),
    ('01a28d26-d849-75bd-a133-b7d6951ad2fa'::uuid, 'Tagour Provincial Club–Wombeye',
     NULL::timestamptz, NULL,
     'Super Ligue Niger 2026/27, 15. forduló, 2026-12-19 15:00Z: postponed. BetExplorer Super Ligue 2026/2027 Results: Tagour Provincial Club - Wombeye POSTP.'),
    ('01a26449-c496-7558-8326-228b70cb48f1'::uuid, 'Orlando Pirates–Polokwane City',
     '2026-12-22 17:30:00+00'::timestamptz, 'exact',
     'PSL 2026/27: a v1 date_only placeholder 2026-12-19 12:00Z átmozgatva a ténylegesen kijelölt 2026-12-22 19:30 SAST (17:30Z) időpontra, majd hivatalosan postponed (Soccer Laduma, KickOff, iDiski Times, SuperSport, Foot Africa; 2026-12-15). Új időpont 2027, TBC.')
  ) AS v(id, label, new_kickoff_at, new_precision, reason)
 WHERE EXISTS (
   SELECT 1 FROM core.match m
    WHERE m.id = v.id
      AND m.status = 'scheduled'
      AND NOT EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = m.id)
 );

\echo '== CÉL =='
SELECT count(*) AS cel FROM target;

CREATE TEMP TABLE old_match ON COMMIT DROP AS
SELECT m.id, to_jsonb(m) AS old_row
  FROM core.match m
 WHERE m.id IN (SELECT id FROM target);

UPDATE core.match m
   SET kickoff_at = COALESCE(t.new_kickoff_at, m.kickoff_at),
       kickoff_precision = COALESCE(t.new_precision, m.kickoff_precision),
       status = 'postponed',
       updated_at = now()
  FROM target t
 WHERE m.id = t.id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_status_fix', 'match', t.id,
       jsonb_build_object(
         'policy', 'stale-2026-12-19-postponed-2026-12-20',
         'old_status', 'scheduled',
         'new_status', 'postponed',
         'old_kickoff_at', o.old_row->>'kickoff_at',
         'new_kickoff_at', COALESCE(t.new_kickoff_at::text, o.old_row->>'kickoff_at'),
         'old_kickoff_precision', o.old_row->>'kickoff_precision',
         'new_kickoff_precision', COALESCE(t.new_precision, o.old_row->>'kickoff_precision'),
         'reason', t.reason,
         'old_row', o.old_row
       ),
       now()
  FROM target t
  JOIN old_match o ON o.id = t.id;

\echo '== UTÓELLENŐRZÉS =='
SELECT m.id, m.kickoff_at AT TIME ZONE 'UTC' AS utc, m.kickoff_precision AS prec,
       m.status,
       (SELECT count(*) FROM core.match_result r WHERE r.match_id = m.id) AS result_rows
  FROM core.match m
 WHERE m.id IN (SELECT id FROM target)
 ORDER BY m.kickoff_at;

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
