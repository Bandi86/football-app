-- 2026-12-22 — 2016-08-27 Emperor Cup: Tokushima Vortis–Tokushima (6:0) vendég
-- oldalának átkötése az FC Tokushima (akkori nevén FC Tokushima Celeste) entitásra.
-- Policy: tokushima-celeste-relink-2026-12-22
--
-- HÁTTÉR
--   A v1-import v1-1716720 rekord a hazai oldalon v1t-10556-ot (Tokushima Vortis),
--   a vendég oldalon v1t-891-et adja. A v1t-891 azonban a v1-ben a Tokushima
--   Vortis egyik ID-ja (2014-es és 2021-es J1 meccsek), így a v1-import ezt a
--   meccset Tokushima Vortis–Tokushima önmaga elleni sorként hozta létre; ez
--   blokkolta a Tokushima (footballdata) -> Tokushima Vortis entitás-merge-et
--   (match_check: home_team_id <> away_team_id).
--   A valós meccs a 2016-os Emperor Cup 1. fordulójában
--   Tokushima Vortis 6–0 FC Tokushima Celeste (Naruto, 2016-08-27) volt.
--   Az FC Tokushima Celeste 2018-ban FC Tokushima névre váltott, az entitás
--   már létezik: 01a212ae-6d5d-77de-b8b6-759fff7e0554 (research fm:860951,
--   2026-08-26 Tokushima Vortis–FC Tokushima 3:0).
--   Bizonyítékok: Wikipedia 2016 Emperor's Cup (Tokushima Vortis 6–0 FC Tokushima
--   Celeste), JFA/J.League 2026 mérkőzéslap (Tokushima Vortis–FC Tokushima),
--   Wikipedia FC Tokushima (2016–2017 FC Tokushima Celeste, 2018-tól FC Tokushima).
--
-- HATÓKÖR
--   core.match.away_team_id: 01a1ea33-330b-751b-acc6-8ccfbf1aaff5 (Tokushima)
--   -> 01a212ae-6d5d-77de-b8b6-759fff7e0554 (FC Tokushima), 1 sor
--   (01a26008-0a6e-769e-8e05-38bae11e049f);
--   ops.audit_event: 1 db match_team_relink sor (old_row másolattal).
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-22-tokushima-celeste-relink.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE relink_target ON COMMIT DROP AS
SELECT m.id AS match_id,
       m.home_team_id,
       m.away_team_id AS old_away_team_id,
       '01a212ae-6d5d-77de-b8b6-759fff7e0554'::uuid AS new_away_team_id,
       to_jsonb(m) AS old_row
  FROM core.match m
 WHERE m.id = '01a26008-0a6e-769e-8e05-38bae11e049f'::uuid
   AND m.home_team_id = '01a1fb4d-2cbc-7299-9dc0-1688bcbbc85e'::uuid
   AND m.away_team_id = '01a1ea33-330b-751b-acc6-8ccfbf1aaff5'::uuid
   AND NOT EXISTS (
        SELECT 1 FROM ops.audit_event e
         WHERE e.action = 'match_team_relink'
           AND e.subject_kind = 'match'
           AND e.subject_id = m.id
           AND e.detail->>'policy' = 'tokushima-celeste-relink-2026-12-22'
       );

\echo '== CÉL =='
SELECT match_id, home_team_id, old_away_team_id, new_away_team_id FROM relink_target;

DO $$
DECLARE
  n integer;
BEGIN
  SELECT count(*) INTO n FROM relink_target;
  IF n <> 1 AND NOT EXISTS (
       SELECT 1 FROM ops.audit_event
        WHERE detail->>'policy' = 'tokushima-celeste-relink-2026-12-22'
          AND action = 'match_team_relink') THEN
    RAISE EXCEPTION 'előfeltétel: 1 cél meccs helyett % található', n;
  END IF;
END $$;

\if :apply
WITH upd AS (
    UPDATE core.match m
       SET away_team_id = t.new_away_team_id,
           updated_at = now()
      FROM relink_target t
     WHERE m.id = t.match_id
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', u.id,
       jsonb_build_object(
         'policy', 'tokushima-celeste-relink-2026-12-22',
         'reason', 'v1-1716720 hibás vendég-ID (v1t-891 = Tokushima Vortis); a 2016-08-27 Emperor Cup meccs valós ellenfele FC Tokushima Celeste (2018-tól FC Tokushima)',
         'evidence', 'Wikipedia 2016 Emperor''s Cup; JFA/J.League 2026 Tokushima Vortis-FC Tokushima; Wikipedia FC Tokushima névváltozás',
         'old_away_team_id', t.old_away_team_id,
         'new_away_team_id', t.new_away_team_id,
         'old_row', t.old_row),
       now()
  FROM relink_target t JOIN upd u ON u.id = t.match_id;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT m.id, he.canonical_name AS home, ae.canonical_name AS away
  FROM core.match m
  JOIN core.team ht ON ht.id = m.home_team_id
  JOIN core.entity he ON he.id = ht.entity_id
  JOIN core.team at ON at.id = m.away_team_id
  JOIN core.entity ae ON ae.id = at.entity_id
 WHERE m.id = '01a26008-0a6e-769e-8e05-38bae11e049f'::uuid;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
