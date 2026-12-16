-- 2026-12-14 — `ops.dedupe_archive` önmagába olvasztott sorai (csak olvasás).
--
-- PROBLÉMA
-- 22 archive-sorban `survivor_id = duplicate_id`. A sor azt állítja, hogy a
-- meccset önmagába olvasztották. Ez adathiba a lenyomatban: vagy a valódi
-- túlélő meccs id-ja hiányzik, vagy a self-hivatkozás szándékos (a meccs él).
--
-- BESOROLÁS (a payload `match` mezője + a mai `core.match` ellen)
--   A  egyetlen azonos csapatpárú meccs ±10 napon belül, és az nem a
--      duplicate maga → a helyes `survivor_id` ez a meccs.
--   B  a talált meccs a duplicate maga (a meccs ma él) → a self-hivatkozás
--      helyes, a sor történet; nincs írás.
--   C  nincs azonos pár a ±10 napos ablakban → nincs mire állítani, HOLD.
--
-- Futtatás:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/check-2026-12-14-dedupe-archive-self-survivor.sql

\set ON_ERROR_STOP on

BEGIN;

CREATE TEMP TABLE dup ON COMMIT DROP AS
SELECT d.id AS archive_id, d.duplicate_id, d.merged_at, d.note,
       (d.payload->'match'->>'home_team_id')::uuid   AS home_id,
       (d.payload->'match'->>'away_team_id')::uuid   AS away_id,
       (d.payload->'match'->>'kickoff_at')::timestamptz AS kickoff,
       (SELECT count(*) FROM core.match m WHERE m.id = d.duplicate_id) AS dup_alive
  FROM ops.dedupe_archive d
 WHERE d.survivor_id = d.duplicate_id;

CREATE TEMP TABLE cand ON COMMIT DROP AS
SELECT dup.archive_id, m.id AS cand_id, m.kickoff_at, co.name AS competition,
       coalesce(se.label,'-') AS season,
       abs(extract(epoch FROM (m.kickoff_at - dup.kickoff))) / 86400.0 AS day_diff
  FROM dup
  JOIN core.match m
    ON least(m.home_team_id, m.away_team_id) = least(dup.home_id, dup.away_id)
   AND greatest(m.home_team_id, m.away_team_id) = greatest(dup.home_id, dup.away_id)
   AND dup.kickoff IS NOT NULL
   AND m.kickoff_at BETWEEN dup.kickoff - interval '10 days' AND dup.kickoff + interval '10 days'
  JOIN core.competition co ON co.id = m.competition_id
  LEFT JOIN core.season se ON se.id = m.season_id;

CREATE TEMP TABLE cls ON COMMIT DROP AS
SELECT dup.archive_id, dup.duplicate_id, dup.kickoff::date AS fake_date,
       dup.dup_alive,
       (SELECT count(*) FROM cand c WHERE c.archive_id = dup.archive_id) AS cands,
       (SELECT c.cand_id FROM cand c WHERE c.archive_id = dup.archive_id
         ORDER BY c.day_diff, c.cand_id LIMIT 1) AS cand_id,
       (SELECT c.competition FROM cand c WHERE c.archive_id = dup.archive_id
         ORDER BY c.day_diff, c.cand_id LIMIT 1) AS cand_competition,
       (SELECT c.day_diff FROM cand c WHERE c.archive_id = dup.archive_id
         ORDER BY c.day_diff, c.cand_id LIMIT 1) AS cand_day_diff,
       'x'::text AS bucket
  FROM dup;

UPDATE cls SET bucket = CASE
    WHEN cands = 0                       THEN 'C HOLD (nincs pár)'
    WHEN cand_id = duplicate_id          THEN 'B self helyes (meccs él)'
    WHEN cands = 1                       THEN 'A javítható'
    ELSE 'C HOLD (nem egyértelmű)' END;

SELECT bucket, count(*) FROM cls GROUP BY 1 ORDER BY 1;

SELECT bucket, archive_id, duplicate_id, fake_date, cand_id, cand_competition,
       round(cand_day_diff::numeric, 2) AS day_diff, dup_alive
  FROM cls ORDER BY bucket, fake_date, archive_id;

-- Őr: az A-bucketben a javasolt túlélő ma él, és nem szerepel duplikátumként.
SELECT count(*) AS a_rows,
       count(*) FILTER (WHERE c.cand_id IS NULL) AS cand_missing
  FROM cls c WHERE c.bucket = 'A javítható';

ROLLBACK;
