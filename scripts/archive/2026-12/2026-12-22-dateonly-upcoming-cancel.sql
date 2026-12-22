-- 2026-12-22 — a 12-20-i rossz dátumozású (jövőbeli fordulóra mutató) v1 date_only
-- placeholderek cancelálása.
--
-- HÁTTÉR
--   3 v1-import placeholder (12-20 13:00): Sporting Braga–Academico Viseu,
--   Sporting CP–Estoril, FC Porto B–Sporting CP B. A valódi meccsük 12-22-n van
--   (exact, scheduled: 19:45 / 21:45 / 19:00), ugyanabban a versenyben+szezonban.
--   A placeholder napján (12-20) a csapatoknak nincs más exact meccse.
--   Ez ugyanaz a cross-day duplikátum, mint a 2026-12-22-dateonly-crossday-cancel.sql
--   (ott a placeholder a KORÁBBI napra szólt); itt a placeholder napja a
--   KORÁBBI a valódi fordulóhoz képest — a placeholder a jövőbeli exact párra
--   mutat, ezért cancel (nem az exact sor).
--
-- KRITÉRIUM
--   1. placeholder date_only + scheduled + nincs eredménye;
--   2. pontosan EGY exact pár van ugyanarra a csapatpárra ugyanabban a
--      versenyben+szezonban, ≤10 napon belül, más napon (nem canceled);
--   3. a pár NAPJA KÉSŐBBI, mint a placeholder napja (1–5 nap);
--   4. a placeholder napján a csapatoknak NINCS más exact meccse (tehát nem
--      forduló-elcsúszás, hanem rossz placeholder-dátum).
--
-- HATÓKÖR: core.match (status='canceled', duplicate_placeholder=true,
--   updated_at=now()) + ops.audit_event ('duplicate_fixture_cancel').
--
-- IDEMPOTENCIA: a canceled+duplicate_placeholder sorok kimaradnak.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -X -q -v ON_ERROR_STOP=1 -f <ez a fájl>             (dry-run)
--   psql "$DATABASE_URL" -X -q -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl>
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-22-dateonly-upcoming-cancel.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
WITH ph AS (
  SELECT m.id, m.home_team_id, m.away_team_id, m.kickoff_at, m.competition_id, m.season_id
  FROM core.match m
  WHERE m.kickoff_precision = 'date_only'
    AND m.status = 'scheduled'
    AND m.kickoff_at < now() - interval '3 hours'
    AND NOT EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = m.id)
), pairs AS (
  SELECT ph.id AS ph_id, ph.home_team_id, ph.away_team_id, ph.kickoff_at AS ph_ko,
         m2.id AS ex_id, m2.status AS ex_status,
         (m2.kickoff_at AT TIME ZONE 'UTC')::date - (ph.kickoff_at AT TIME ZONE 'UTC')::date AS dday
  FROM ph
  JOIN core.match m2
    ON m2.id <> ph.id
   AND m2.kickoff_precision = 'exact'
   AND m2.competition_id = ph.competition_id
   AND m2.season_id = ph.season_id
   AND ((m2.home_team_id = ph.home_team_id AND m2.away_team_id = ph.away_team_id)
     OR (m2.home_team_id = ph.away_team_id AND m2.away_team_id = ph.home_team_id))
   AND m2.status <> 'canceled'
   AND abs(extract(epoch from (m2.kickoff_at - ph.kickoff_at))) <= 10 * 86400
), agg AS (
  SELECT p.*, count(*) OVER (PARTITION BY p.ph_id) AS n_pair
  FROM pairs p
)
SELECT a.ph_id AS match_id, a.ex_id AS winner_id, a.dday,
       to_jsonb(m) AS old_row
FROM agg a
JOIN core.match m ON m.id = a.ph_id
WHERE a.n_pair = 1
  AND a.ex_status IN ('scheduled', 'confirmed', 'live')
  AND a.dday BETWEEN 1 AND 5
  AND NOT EXISTS (
    SELECT 1 FROM core.match m3
    WHERE m3.id <> a.ph_id
      AND m3.kickoff_precision = 'exact'
      AND m3.status <> 'canceled'
      AND (m3.home_team_id IN (a.home_team_id, a.away_team_id)
        OR m3.away_team_id IN (a.home_team_id, a.away_team_id))
      AND (m3.kickoff_at AT TIME ZONE 'UTC')::date = (a.ph_ko AT TIME ZONE 'UTC')::date
  );

\echo '== CÉL =='
SELECT count(*) AS cel_sor, min(dday) AS min_nap, max(dday) AS max_nap FROM target;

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
           'policy', 'date-only-crossday-upcoming-2026-12-22',
           'batch', 'date-only-crossday-upcoming-2026-12-22',
           'reason', 'v1 date_only placeholder a jovo fordulora mutat (exact par kesobbi napon, aznap nincs mas exact meccs)',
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
