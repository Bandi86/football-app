-- 2026-12-20 — K League 1 2026 rájátszás (Seoul E-Land FC–Gwangju) áthelyezése
-- a K-League 2 Playoff verseny 2026/27 szezonjába.
-- Policy: kleague1-playoff-move-2026-12-20
--
-- HÁTTÉR
--   A K League 1 2026/27 tabellaellenőrzéskor a K League 1 2026 szezonban
--   232 mérkőzés volt (12 csapat × 38 = 228 helyett). A többlet a
--   2026-12-09-i Seoul E-Land FC–Gwangju 1-1 és a 2026-12-12-i
--   Gwangju–Seoul E-Land FC 2-1 osztályozó (relegation play-off) mérkőzés,
--   amely a K League 1 tabellát torzította (Gwangju 40 mérkőzés).
--   A K-League 2 Playoff verseny 2026/27 szezonjában már megtalálhatók
--   a K League 2 rájátszás mérkőzései; az osztályozó döntő két mérkőzése
--   oda kerül.
--
-- HATÓKÖR
--   * 2 core.match competition_id/season_id átkötése (a meccs azonosítója,
--     csapatai, eredménye és forrásai változatlanok);
--   * 2 ops.audit_event sor a régi sor másolatával.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-kleague1-playoff-move.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE cfg ON COMMIT DROP AS
SELECT m.id AS match_id,
       '01a1fb68-1a68-76fa-be04-78673cbeea1a'::uuid AS old_comp,
       '01a1fb68-1a68-76fa-be04-7868a3a7a8f9'::uuid AS old_season,
       '01a23573-b867-703a-b6f1-0e2fef7eb045'::uuid AS new_comp,
       '01a23573-b86a-7330-85f3-acc1bfbd0bfb'::uuid AS new_season
  FROM core.match m
 WHERE m.id IN ('01a25980-7544-763f-9664-e2ee7f7c638a',
                '01a268f5-f3c5-71d0-ad5a-61fc2eb6dd81');

DO $$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM cfg;
  IF n <> 2 THEN RAISE EXCEPTION 'elofeltetel: ket playoff meccs nem talalhato'; END IF;
  SELECT count(*) INTO n FROM cfg c JOIN core.match m ON m.id=c.match_id
   WHERE m.competition_id=c.old_comp AND m.season_id=c.old_season;
  IF n <> 2 THEN RAISE EXCEPTION 'elofeltetel: a playoff meccsek nem a vart K League 1 2026 sorban vannak'; END IF;
  SELECT count(*) INTO n FROM core.season s
   WHERE s.id='01a23573-b86a-7330-85f3-acc1bfbd0bfb'
     AND s.competition_id='01a23573-b867-703a-b6f1-0e2fef7eb045'
     AND s.label='2026/27';
  IF n <> 1 THEN RAISE EXCEPTION 'elofeltetel: cel tura szezon nem talalhato'; END IF;
END $$;

\if :apply
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_move_competition', 'match', m.id,
       jsonb_build_object('policy','kleague1-playoff-move-2026-12-20',
                          'note','2026-12-09 Seoul E-Land FC-Gwangju 1-1 es 2026-12-12 Gwangju-Seoul E-Land FC 2-1 osztalyozo athelyezese a K-League 2 Playoff 2026/27 szezonba',
                          'old_row',to_jsonb(m)), now()
  FROM core.match m JOIN cfg c ON m.id=c.match_id;

UPDATE core.match m
   SET competition_id=c.new_comp, season_id=c.new_season, updated_at=now()
  FROM cfg c WHERE m.id=c.match_id;
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
