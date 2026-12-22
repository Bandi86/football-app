-- 2026-12-22 — cross-day v1 date_only placeholder-ek cancelálása (biztonságos esetek).
--
-- HÁTTÉR
--   A v1-import `date_only` sorai (13:00-ra beállítva) néhány esetben korábbi
--   napra dátumozva maradtak, mint a valódi meccs (amit később egy exact
--   forrás-rögzített ugyanazzal a csapatpárral, ugyanabban a versenyben és
--   szezonban, lezárva). Jellegzetes példa: Sporting CP–Estoril placeholder
--   2026-12-20 13:00 `scheduled`, a valódi meccs 2026-12-22 21:45.
--   A `duplicates-resolve` csak AZONOS UTC-napos párt lát, ezért ezek maradtak.
--
-- KRITÉRIUM (szigorú, mind a 4 kell)
--   1. placeholder: kickoff_precision='date_only', status='scheduled',
--      kickoff_at < now() - 3 óra, és nincs hozzá match_result;
--   2. a verseny+szezonban PONTOSAN EGY exact pár van ugyanerre a csapatpárra
--      (≤10 napon belül), és az `finished`/`awarded` (van eredménye);
--   3. a placeholder NAPJA KORÁBBI, mint a valódi meccs napja, 1–5 nap
--      távolsággal (dday = pár nap − placeholder nap); ha a placeholder
--      KÉSŐBBI, az lehet egy következő forduló → NEM nyúlunk hozzá;
--   4. a placeholder nincs eredményes (ha lenne, az már valódi sor).
--
-- HATÓKÖR
--   core.match: status='canceled', duplicate_placeholder=true, updated_at=now()
--   ops.audit_event: 'duplicate_fixture_cancel', detail: policy+batch+winner+dday+old_row
--   Nem íródik át semmi más mező; a valódi (exact, finished) sor érintetlen.
--
-- IDEMPOTENCIA
--   A canceled+duplicate_placeholder sorok kimaradnak; második futás 0 sor.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -X -q -v ON_ERROR_STOP=1 -f <ez a fájl>             (dry-run)
--   psql "$DATABASE_URL" -X -q -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl>
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-22-dateonly-crossday-cancel.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
WITH ph AS (
  SELECT m.id, m.home_team_id, m.away_team_id, m.kickoff_at, m.competition_id, m.season_id, m.status
  FROM core.match m
  WHERE m.kickoff_precision = 'date_only'
    AND m.status = 'scheduled'
    AND m.kickoff_at < now() - interval '3 hours'
    AND NOT EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = m.id)
), pairs AS (
  SELECT ph.id AS ph_id, ph.home_team_id, ph.away_team_id, ph.kickoff_at AS ph_ko,
         m2.id AS ex_id, m2.kickoff_at AS ex_ko, m2.status AS ex_status,
         (m2.kickoff_at AT TIME ZONE 'UTC')::date - (ph.kickoff_at AT TIME ZONE 'UTC')::date AS dday
  FROM ph
  JOIN core.match m2
    ON m2.id <> ph.id
   AND m2.kickoff_precision = 'exact'
   AND m2.competition_id = ph.competition_id
   AND m2.season_id = ph.season_id
   AND ((m2.home_team_id = ph.home_team_id AND m2.away_team_id = ph.away_team_id)
     OR (m2.home_team_id = ph.away_team_id AND m2.away_team_id = ph.home_team_id))
   AND abs(extract(epoch from (m2.kickoff_at - ph.kickoff_at))) <= 10 * 86400
   AND m2.status <> 'canceled'
), agg AS (
  SELECT p.*, count(*) OVER (PARTITION BY p.ph_id) AS n_pair
  FROM pairs p
)
SELECT a.ph_id AS match_id, a.ex_id AS winner_id, a.dday,
       to_jsonb(m) AS old_row
FROM agg a
JOIN core.match m ON m.id = a.ph_id
WHERE a.n_pair = 1
  AND a.ex_status IN ('finished', 'awarded')
  AND a.dday BETWEEN 1 AND 5;

\echo '== CÉL =='
SELECT count(*) AS cel_sor,
       min(dday) AS min_nap, max(dday) AS max_nap
FROM target;

\if :apply
WITH upd AS (
  UPDATE core.match m
     SET status = 'canceled', duplicate_placeholder = true, updated_at = now()
    FROM target t
   WHERE m.id = t.match_id
     AND m.status = 'scheduled'
  RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'duplicate_fixture_cancel', 'match', u.id,
       jsonb_build_object(
           'policy', 'date-only-crossday-placeholder-2026-12-22',
           'batch', 'date-only-crossday-placeholder-2026-12-22',
           'reason', 'v1 date_only placeholder korabbi napra datumozva; az exact, lezart valodi par ugyanabban a versenyben+szezonban (S229 minta)',
           'winner_id', t.winner_id,
           'dday', t.dday,
           'old_row', t.old_row),
       now()
  FROM upd u JOIN target t ON t.match_id = u.id;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT count(*) FILTER (WHERE m.status = 'canceled' AND m.duplicate_placeholder) AS canceled
FROM core.match m JOIN target t ON t.match_id = m.id;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
