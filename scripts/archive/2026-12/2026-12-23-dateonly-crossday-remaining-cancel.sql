-- 2026-12-23 — a maradék cross-day v1 date_only placeholderek cancelálása (32 sor).
--
-- HÁTTÉR
--   A 2026-12-22-i két script (crossday + upcoming) után 32 olyan `date_only`
--   placeholder maradt, amelynek ugyanabban a versenyben+szezonban van exact
--   párja ≤10 napon belül (a `dedupe fixtures` csak azonos UTC-napos párt lát,
--   ezért ezek nem csoportosulnak):
--   - 14 sor: a placeholder KÉSŐBBI napra szól, mint a lejátszott (exact,
--     finished/awarded) valódi meccs (dday -2..-7);
--   - 12 sor: AFCON Qualification 11-15 placeholder, két lejátszott exact
--     mérkőzés (11-13 oda-vissza és 11-17 visszavágó) között;
--   -  2 sor: Ghána PL 12-04 placeholder, a 12-06-i lejátszott exact meccs
--     mellett egy elavult 11-29-i exact scheduled sorral;
--   -  4 sor: a placeholder KORÁBBI napra szól, mint a jelenlegi exact sor
--     (12-08 postponed, 12-23 postponed/scheduled) — ugyanaz a minta, mint a
--     2026-12-22-dateonly-upcoming-cancel.sql, csak most postponed exact párral
--     és 12-23-án létrejött exact sorokkal (a 12-20-i placeholderekre).
--
-- KRITÉRIUM (közös alap)
--   placeholder: kickoff_precision='date_only', status='scheduled',
--   kickoff_at < now()-3h, nincs hozzá match_result; van exact pár ugyanabban
--   a versenyben+szezonban, ugyanarra a csapatpárra (tükrözés-toleráns),
--   ≤10 napon belül, nem canceled; egyik exact pár sem esik a placeholder
--   UTC-napjára.
--
--   A) crossday-finished: van legalább egy finished/awarded exact pár; a
--      placeholder utáni exact párok mind finished/awarded (nem lehet
--      jövőbeli/el nem játszott forduló), max 2 exact pár, és a legközelebbi
--      finished pár |dday| 1..7 nap.
--   B) upcoming-exact: nincs finished pár, pontosan 1 exact pár van, az
--      scheduled/confirmed/live/postponed, a placeholder korábbi (dday 1..5),
--      és a placeholder napján a két csapat egyikének sincs más exact meccse
--      ugyanabban a versenyben+szezonban.
--
-- HATÓKÖR
--   core.match: status='canceled', duplicate_placeholder=true, updated_at=now()
--   ops.audit_event: 'duplicate_fixture_cancel', detail: policy+batch+
--   winner_id+dday+old_row. Más mező nem változik; az exact sorok érintetlenek.
--
-- IDEMPOTENCIA
--   A canceled+duplicate_placeholder sorok kimaradnak; második futás 0 sor.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -X -q -v ON_ERROR_STOP=1 -f <ez a fájl>             (dry-run)
--   psql "$DATABASE_URL" -X -q -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl>
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-23-dateonly-crossday-remaining-cancel.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
WITH ph AS (
  SELECT m.id, m.home_team_id, m.away_team_id, m.kickoff_at, m.competition_id, m.season_id,
         (m.kickoff_at AT TIME ZONE 'UTC')::date AS ph_day
  FROM core.match m
  WHERE m.kickoff_precision = 'date_only'
    AND m.status = 'scheduled'
    AND m.kickoff_at < now() - interval '3 hours'
    AND NOT EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = m.id)
), pairs AS (
  SELECT ph.id AS ph_id, ph.ph_day, ph.home_team_id, ph.away_team_id,
         m2.id AS ex_id, m2.status AS ex_status,
         (m2.kickoff_at AT TIME ZONE 'UTC')::date AS ex_day,
         (m2.home_team_id = ph.home_team_id AND m2.away_team_id = ph.away_team_id) AS same_order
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
  SELECT p.ph_id,
         count(*) AS n_pair,
         count(*) FILTER (WHERE p.ex_status IN ('finished', 'awarded')) AS n_finished,
         bool_and(p.ex_day <> p.ph_day) AS all_other_day,
         bool_and(p.ex_day <= p.ph_day OR p.ex_status IN ('finished', 'awarded')) AS future_ok,
         min(CASE WHEN p.ex_status IN ('finished', 'awarded') THEN p.ex_day - p.ph_day END) AS finished_dday,
         min(CASE WHEN p.ex_status IN ('scheduled', 'confirmed', 'live', 'postponed') THEN p.ex_day - p.ph_day END) AS open_dday,
         (array_agg(p.ex_id ORDER BY (p.ex_status IN ('finished', 'awarded')) DESC,
                                     p.same_order DESC, p.ex_day DESC))[1] AS winner_id
  FROM pairs p
  GROUP BY p.ph_id
), same_day_team AS (
  SELECT DISTINCT ph.id AS ph_id
  FROM ph
  JOIN core.match m3
    ON m3.id <> ph.id
   AND m3.kickoff_precision = 'exact'
   AND m3.status <> 'canceled'
   AND m3.competition_id = ph.competition_id
   AND m3.season_id = ph.season_id
   AND (m3.home_team_id IN (ph.home_team_id, ph.away_team_id)
     OR m3.away_team_id IN (ph.home_team_id, ph.away_team_id))
   AND (m3.kickoff_at AT TIME ZONE 'UTC')::date = ph.ph_day
)
SELECT ph.id AS match_id, a.winner_id,
       CASE WHEN a.n_finished > 0
            THEN 'date-only-crossday-finished-2026-12-23'
            ELSE 'date-only-crossday-upcoming-2026-12-23' END AS policy,
       COALESCE(a.finished_dday, a.open_dday) AS dday,
       to_jsonb(m) AS old_row
FROM ph
JOIN agg a ON a.ph_id = ph.id
JOIN core.match m ON m.id = ph.id
WHERE a.all_other_day
  AND (
    (a.n_finished > 0
      AND a.n_pair <= 2
      AND a.future_ok
      AND abs(a.finished_dday) BETWEEN 1 AND 7)
    OR
    (a.n_finished = 0
      AND a.n_pair = 1
      AND a.open_dday BETWEEN 1 AND 5
      AND NOT EXISTS (SELECT 1 FROM same_day_team s WHERE s.ph_id = ph.id))
  );

\echo '== CÉL =='
SELECT policy, count(*) AS cel_sor, min(dday) AS min_nap, max(dday) AS max_nap
FROM target GROUP BY policy ORDER BY policy;
SELECT count(*) AS cel_osszesen FROM target;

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
           'policy', t.policy,
           'batch', 'dateonly-crossday-remaining-2026-12-23',
           'reason', 'v1 date_only placeholder cross-day duplikatum: exact par ugyanabban a versenyben+szezonban (finished/awarded vagy kesobbi exact scheduled/postponed)',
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
