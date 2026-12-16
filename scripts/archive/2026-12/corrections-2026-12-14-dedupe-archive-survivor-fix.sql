-- 2026-12-14 — ops.dedupe_archive: önmagába olvasztott sorok javítása (A-bucket).
--
-- Probléma: 22 archive-sorban survivor_id = duplicate_id. Az A-bucketben
-- pontosan 1 élő, azonos csapatpárú (±10 nap), a duplicate-től eltérő meccs
-- van; ez a valódi túlélő. A B (self helyes) és C (nincs pár) sorokhoz nem
-- nyúlunk.
--
-- Terv: docs/superpowers/plans/2026-12-14-dedupe-archive-self-survivor.md
--
-- Használat:
--   dry-run: psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -f scripts/archive/2026-12/corrections-2026-12-14-dedupe-archive-survivor-fix.sql
--   apply:   ... -v apply=true -f ...
--
-- Őrök: csak survivor_id = duplicate_id sor; a jelölt ma él; a jelölt nem a
-- duplicate; a jelölt nem szerepel másik archive-sor duplicate_id-jaként;
-- idempotens (második futás 0 sor).

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

CREATE TEMP TABLE dup ON COMMIT DROP AS
SELECT d.id AS archive_id, d.duplicate_id, d.merged_at, d.note,
       (d.payload->'match'->>'home_team_id')::uuid   AS home_id,
       (d.payload->'match'->>'away_team_id')::uuid   AS away_id,
       (d.payload->'match'->>'kickoff_at')::timestamptz AS kickoff
  FROM ops.dedupe_archive d
 WHERE d.survivor_id = d.duplicate_id;

CREATE TEMP TABLE cand ON COMMIT DROP AS
SELECT dup.archive_id, m.id AS cand_id, m.kickoff_at,
       abs(extract(epoch FROM (m.kickoff_at - dup.kickoff))) / 86400.0 AS day_diff
  FROM dup
  JOIN core.match m
    ON least(m.home_team_id, m.away_team_id) = least(dup.home_id, dup.away_id)
   AND greatest(m.home_team_id, m.away_team_id) = greatest(dup.home_id, dup.away_id)
   AND dup.kickoff IS NOT NULL
   AND m.kickoff_at BETWEEN dup.kickoff - interval '10 days' AND dup.kickoff + interval '10 days';

CREATE TEMP TABLE cls ON COMMIT DROP AS
SELECT dup.archive_id, dup.duplicate_id, dup.kickoff::date AS fake_date,
       (SELECT count(*) FROM cand c WHERE c.archive_id = dup.archive_id) AS cands,
       (SELECT c.cand_id FROM cand c WHERE c.archive_id = dup.archive_id
         ORDER BY c.day_diff, c.cand_id LIMIT 1) AS cand_id
  FROM dup;

CREATE TEMP TABLE fixlist ON COMMIT DROP AS
SELECT c.archive_id, c.duplicate_id, c.cand_id AS new_survivor_id
  FROM cls c
 WHERE c.cands = 1
   AND c.cand_id <> c.duplicate_id
   AND NOT EXISTS (SELECT 1 FROM ops.dedupe_archive d2 WHERE d2.duplicate_id = c.cand_id);

SELECT count(*) AS self_rows FROM dup;
SELECT count(*) AS javitando FROM fixlist;

SELECT c.archive_id, c.duplicate_id, c.fake_date, f.new_survivor_id
  FROM cls c JOIN fixlist f ON f.archive_id = c.archive_id
 ORDER BY c.fake_date, c.archive_id;

\if :apply
WITH upd AS (
  UPDATE ops.dedupe_archive d
     SET survivor_id = f.new_survivor_id
    FROM fixlist f
   WHERE d.id = f.archive_id
     AND d.survivor_id = d.duplicate_id
  RETURNING d.id AS archive_id, d.duplicate_id, d.survivor_id AS new_survivor_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'dedupe_archive_survivor_fix', 'dedupe_archive', u.archive_id,
       jsonb_build_object(
           'policy', 'dedupe-archive-survivor-2026-12-14',
           'batch', 'dedupe-archive-survivor-2026-12-14',
           'old_survivor_id', u.duplicate_id,
           'new_survivor_id', u.new_survivor_id,
           'duplicate_id', u.duplicate_id,
           'evidence', 'azonos csapatpár, azonos nap, a duplicate törölve, a jelölt ma él'),
       now()
  FROM upd u;

SELECT count(*) AS audit_sor FROM ops.audit_event
 WHERE action = 'dedupe_archive_survivor_fix'
   AND detail->>'policy' = 'dedupe-archive-survivor-2026-12-14';

SELECT count(*) AS maradt_self FROM ops.dedupe_archive WHERE survivor_id = duplicate_id;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.' AS uzenet;
ROLLBACK;
\endif
