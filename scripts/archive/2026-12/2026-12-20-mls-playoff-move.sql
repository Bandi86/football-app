-- 2026-12-20 — MLS 2026 rájátszás-meccsek áthelyezése a Major League Soccer Playoff 2026/27 szezonba.
-- Policy: mls-playoff-move-2026-12-20
--
-- HÁTTÉR
--   Az MLS 2026 kanonikus szezonjában 515 lezárt meccs volt: 510 alapszakasz
--   (30 csapat × 34 meccs) + 5 rájátszás-meccs, amelyeket a research az MLS
--   verseny alá sorolt. A „Major League Soccer Playoff” verseny 2026/27
--   szezonja 26 sort tartalmaz (ebből 1 belső duplikátum a 12-03-i
--   St. Louis–LAFC pár), és a 2026 MLS Cup playoffs (28 meccs) hiányzó
--   3 egyedi meccse az MLS 2026 szezonban ült:
--     2026-12-06 Dallas–St. Louis City 0-2 (Conference semifinal)
--     2026-12-13 Vancouver Whitecaps–St. Louis City 2-0 (Conference final)
--     2026-12-19 Vancouver Whitecaps–New England Revolution 1-0 (MLS Cup)
--   A másik 2 MLS-es rájátszás-sor (11-24, 11-29 St. Louis–LAFC) a Playoff
--   versenyben lévő párjának duplikátuma, azokat külön `dedupe pair` zárja.
--
-- HATÓKÖR
--   * 3 core.match competition_id/season_id átkötése (meccsazonosító, csapatok,
--     eredmény, round_label és források változatlanok);
--   * 3 ops.audit_event sor régi sor másolattal.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-mls-playoff-move.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE cfg ON COMMIT DROP AS
SELECT v.match_id,
       '01a208f6-09ea-740c-8804-88f82fd3bbb7'::uuid AS old_comp,
       '01a24b5a-1b51-756d-961c-5d244ea320f6'::uuid AS old_season,
       '01a1f9ee-1b20-75d2-a5ee-7223b1cae3c9'::uuid AS new_comp,
       '01a1f9ee-1b21-76b5-875f-e84478be6be5'::uuid AS new_season
FROM (VALUES
  ('01a24a0f-59ba-737e-ada0-e1d17a012e04'::uuid),
  ('01a26e1b-5b54-753b-8d4b-876fca386c72'::uuid),
  ('01a28d24-128b-7449-adfe-31a00d8ee463'::uuid)
) AS v(match_id);

DO $$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM cfg c JOIN core.match m ON m.id=c.match_id
   WHERE m.competition_id=c.old_comp AND m.season_id=c.old_season;
  IF n <> 3 THEN RAISE EXCEPTION 'elofeltetel: a 3 MLS rajtatszas meccs nem a vart MLS 2026 sorban van (talalat: %)', n; END IF;
  IF NOT EXISTS (SELECT 1 FROM core.season s WHERE s.id='01a1f9ee-1b21-76b5-875f-e84478be6be5'
                   AND s.competition_id='01a1f9ee-1b20-75d2-a5ee-7223b1cae3c9' AND s.label='2026/27') THEN
    RAISE EXCEPTION 'elofeltetel: cel rajtatszas szezon nem talalhato';
  END IF;
END $$;

\if :apply
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_move_competition', 'match', m.id,
       jsonb_build_object('policy','mls-playoff-move-2026-12-20',
                          'note','2026 MLS Cup playoffs meccs athelyezese az MLS 2026 alapszakaszbol a Major League Soccer Playoff 2026/27 szezonba',
                          'old_row',to_jsonb(m)), now()
  FROM core.match m JOIN cfg c ON m.id=c.match_id;

UPDATE core.match m
   SET competition_id=c.new_comp, season_id=c.new_season, updated_at=now()
  FROM cfg c WHERE m.id=c.match_id;
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
