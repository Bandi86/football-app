-- 2026-12-20 — Allsvenskan rájátszás-meccs áthelyezése az Allsvenskan - Osztályozó versenybe.
-- Policy: allsvenskan-playoff-move-2026-12-20
--
-- HÁTTÉR
--   A 2026-11-21 12:00 UTC-i Östersunds FK–Varbergs BoIS FC 0-2 mérkőzés
--   (fm:6586299, livescore:1916962; a FotMob „Allsvenskan Qualification”
--   verseny alá sorolja, ezért a research ingest Allsvenskan 2026-os
--   szezonjába tette. Valójában Allsvenskan-osztályozó (promotion/
--   relegation play-off) mérkőzés, nem bajnoki forduló; az Allsvenskan
--   tabellát 242 meccsre hizlalta 240 helyett. Az „Allsvenskan -
--   Osztályozó” versenynek van 2026/27 szezonja, üresen.
--
-- HATÓKÖR
--   * 1 core.match competition_id/season_id átkötése (a meccs azonosítója,
--     csapatai, eredménye és forrásai változatlanok);
--   * 1 ops.audit_event sor régi sor másolattal.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-allsvenskan-playoff-move.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE cfg ON COMMIT DROP AS
SELECT '01a1fd96-1811-7311-a869-c56db0ea13be'::uuid AS match_id,
       '01a1fa06-0be7-7731-9f55-bd008595d9ea'::uuid AS old_comp,
       '01a245ad-707f-751c-bc31-e1c5dc2b7185'::uuid AS old_season,
       '01a1fb69-d354-7785-ba81-f13335d9a122'::uuid AS new_comp,
       '01a1fb69-d354-7785-ba81-f134e308541e'::uuid AS new_season;

DO $$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM cfg c JOIN core.match m ON m.id=c.match_id
   WHERE m.competition_id=c.old_comp AND m.season_id=c.old_season;
  IF n <> 1 THEN RAISE EXCEPTION 'elofeltetel: a playoff meccs nem a vart Allsvenskan sorban van'; END IF;
  SELECT count(*) INTO n FROM cfg c JOIN core.season s ON s.id=c.new_season WHERE s.competition_id=c.new_comp AND s.label='2026/27';
  IF n <> 1 THEN RAISE EXCEPTION 'elofeltetel: cel tura szezon nem talalhato'; END IF;
  IF EXISTS (SELECT 1 FROM cfg c JOIN core.match m ON m.competition_id=c.new_comp AND m.season_id=c.new_season) THEN
    RAISE EXCEPTION 'elofeltetel: cel tura szezon nem ures';
  END IF;
END $$;

\if :apply
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_move_competition', 'match', m.id,
       jsonb_build_object('policy','allsvenskan-playoff-move-2026-12-20',
                          'note','2026-11-21 Ostersunds FK-Varbergs BoIS 0-2 Allsvenskan Qualification playoff meccs athelyezese az Allsvenskan - Osztalyozo 2026/27 szezonba',
                          'old_row',to_jsonb(m)), now()
  FROM core.match m JOIN cfg c ON m.id=c.match_id;

UPDATE core.match m
   SET competition_id=c.new_comp, season_id=c.new_season, updated_at=now()
  FROM cfg c WHERE m.id=c.match_id;
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
