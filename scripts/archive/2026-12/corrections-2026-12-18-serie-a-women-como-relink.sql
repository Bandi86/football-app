-- 2026-12-18 — Serie A Women 2026-11-15: a Como 1907 (férfi) hazai entitás
-- átkötése a női Calcio Como 1907 (W) csapatra.
-- Policy: serie-a-women-como-relink-2026-12-18
--
-- PROBLÉMA
--   A 2026-11-15 14:00 UTC-s Serie A Women meccs
--   (01a20cdf-d1dc-75f5-afbe-143ddf9b0f03, 3:0) hazai csapata a férfi
--   `Como 1907` entitás (01a1fa06-03b0-77ae-9517-ff20f064071b). A forrás
--   megfigyelések (research livescore:1849748 / fm:5977900) női csapatot
--   írnak: fm:1802179 = `Calcio Como 1907 (W)` (női), a vendég fm:584394 =
--   `Como Women` (női). A hiba a 2026-12-15 előtti binárisból származik: a
--   `livescore:409951` férfi refre mutató aktív ref nem volt kontekus-védett.
--
-- HATÓKÖR
--   core.match.home_team_id: 01a1fa06-03b0-77ae-9517-ff20f064071b ->
--   01a1fc04-b095-709d-a976-0cfdecd9c666 (Calcio Como 1907 (W)) az egy
--   meccsre; ops.audit_event 'match_team_relink' (old_row másolattal).
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>               (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-18-serie-a-women-como-relink.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT m.id, m.home_team_id AS old_home, to_jsonb(m) AS old_row
  FROM core.match m
  JOIN core.competition c ON c.id = m.competition_id AND c.name = 'Serie A Women'
 WHERE m.id = '01a20cdf-d1dc-75f5-afbe-143ddf9b0f03'::uuid
   AND m.home_team_id = '01a1fa06-03b0-77ae-9517-ff20f064071b'::uuid
   AND EXISTS (
       SELECT 1 FROM core.team t
        WHERE t.id = '01a1fc04-b095-709d-a976-0cfdecd9c666'::uuid
          AND t.gender = 'female'
   );

SELECT count(*) AS cel FROM target;

UPDATE core.match m
   SET home_team_id = '01a1fc04-b095-709d-a976-0cfdecd9c666'::uuid,
       updated_at = now()
  FROM target t
 WHERE m.id = t.id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', t.id,
       jsonb_build_object(
           'policy', 'serie-a-women-como-relink-2026-12-18',
           'reason', 'Serie A Women 2026-11-15 Como 1907 (ferfi) -> Calcio Como 1907 (W) (noi); a research fm:1802179 noi entitas, a korabbi livescore:409951 ferfi ref nem kontextus-védett volt',
           'old_home_team_id', t.old_home,
           'new_home_team_id', '01a1fc04-b095-709d-a976-0cfdecd9c666',
           'old_row', t.old_row
       ), now()
  FROM target t;

SELECT m.id, ht.name AS home, ht.gender, aw.name AS away, aw.gender
  FROM core.match m
  JOIN core.team ht ON ht.id = m.home_team_id
  JOIN core.team aw ON aw.id = m.away_team_id
 WHERE m.id IN (SELECT id FROM target);

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
