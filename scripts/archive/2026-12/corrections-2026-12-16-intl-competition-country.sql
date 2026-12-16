-- 2026-12-16 — NULL országú nemzetközi versenyek besorolása XX-re.
--
-- A sémában a \'XX\' ország neve \'Nemzetközi\': a nemzeti-válogatott sorozatok
-- (UEFA/AFC/CAF/CONCACAF/CONMEBOL/OFC/FIFA, világbajnokság, nemzetek ligája,
-- Eb, Copa America, olimpia, barátságos meccsek) helyes kódja XX, nem NULL.
-- A NULL és az XX ugyanazt jelentené, de csak az XX-re nem tüzel a
-- FOREIGN_TEAMS_DOMESTIC_COMPETITION szabály, és a felület is erre számít.
--
-- Policy: intl-competition-country-2026-12-16
--
-- Őr: csak olyan verseny kap XX-et, amelynél a meccsekben legalább 2 különböző
-- csapat-ország szerepel (vagy nincs meccse, de a neve egyértelmű nemzetközi
-- sorozat). Az egy-országos versenyeket NEM érinti.
-- Idempotens: második futás 0 UPDATE, 0 új audit.

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT * FROM (
  SELECT c.id, c.name,
         count(DISTINCT m.id) AS meccs,
         count(DISTINCT t.country_id) FILTER (WHERE t.country_id IS NOT NULL) AS cc_cnt,
         (c.name ~* '(uefa|\mafc\M|\mcaf\M|concacaf|conmebol|\mofc\M|fifa|world cup|nations league|nemzetek ligája|europ|european championship|copa america|asean|gulf|olympic|olimpia|friendl|barátságos|international|tournoi|championship qualification|qualifiers|selejtez)') AS intl_name
    FROM core.competition c
    LEFT JOIN core.match m ON m.competition_id = c.id
    LEFT JOIN core.team t ON t.id IN (m.home_team_id, m.away_team_id)
   WHERE c.country_id IS NULL
   GROUP BY c.id, c.name
) x
 WHERE cc_cnt >= 2
    OR (meccs = 0 AND intl_name)
    OR (meccs > 0 AND meccs <= 2 AND cc_cnt = 0 AND intl_name);

SELECT count(*) AS verseny, sum(meccs) AS meccs,
       count(*) FILTER (WHERE cc_cnt = 0) AS nulla_orszaggal
  FROM target;

SELECT name, meccs, cc_cnt FROM target WHERE cc_cnt < 2 ORDER BY meccs DESC;

\if :apply
WITH old AS (
  SELECT c.id, to_jsonb(c) AS old_row, t.meccs, t.cc_cnt
    FROM target t JOIN core.competition c ON c.id = t.id
   WHERE c.country_id IS NULL
), upd AS (
  UPDATE core.competition c
     SET country_id = (SELECT id FROM core.country WHERE code = 'XX')
    FROM old o WHERE c.id = o.id
  RETURNING c.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'competition_country_fix', 'competition', u.id,
       jsonb_build_object('policy', 'intl-competition-country-2026-12-16',
                          'from_cc', 'NULL', 'to_cc', 'XX',
                          'reason', 'nemzeti-válogatott sorozat: a séma szerint XX = Nemzetközi; a meccsekben >=2 csapat-ország szerepel',
                          'old_row', o.old_row),
       now()
  FROM upd u JOIN old o ON o.id = u.id;

SELECT count(*) AS audit_sor FROM ops.audit_event
 WHERE detail->>'policy' = 'intl-competition-country-2026-12-16';
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
