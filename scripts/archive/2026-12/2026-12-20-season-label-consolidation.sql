-- 2026-12-20 — Széttöredezett szezoncímkék konszolidálása a főbb ligákban.
-- Policy: season-label-consolidation-2026-12-20
--
-- HÁTTÉR
--   A research/openfoot/v1 források eltérő szezoncímkével (pl. „2026” vs
--   „2026/27”) hozták ugyanazt az aktuális szezont, ezért a versenyeknek két
--   párhuzamos core.season sora volt, és a tabella-számítás (amely a legutóbbi
--   kickoffú szezont veszi) csak az egyik felét látta:
--     * Swiss Super League: 2026 (44) -> 2026/27 (90)
--     * Allsvenskan: 2026/27 (128) -> 2026 (114)
--     * Eliteserien: 2026/27 (3) -> 2026 (252)
--     * Brazil Serie A: 2026/27 (189) -> 2026 (216)
--     * Brazil Serie B: 2026/27 (195) -> 2026 (260)
--     * MLS: 2026/27 (277) -> 2026 (254)
--     * K League 1: 2026/27 (110) -> 2026 (122)
--   A kanonikus cél a naptári éves ligáknál a „2026”, a svájci őszi-tavaszi
--   ligánál a „2026/27” szezon. A régi, üresen maradó season sorokat nem
--   töröljük (visszaállíthatóság), a tabella a legutóbbi kickoffú Nem üres
--   szezont választja.
--
-- HATÓKÖR
--   7 verseny, 946 core.match.season_id átsorolása + 7 audit_event
--   (moved_match_ids tömbbel a visszaállításhoz).
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-season-label-consolidation.sql
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
CREATE TEMP TABLE season_move (
  label text PRIMARY KEY, competition_id uuid NOT NULL, old_season_id uuid NOT NULL,
  new_season_id uuid NOT NULL, expected_count integer NOT NULL
) ON COMMIT DROP;
INSERT INTO season_move VALUES
 ('Swiss Super League','01a1fa06-0b41-71b4-bc8d-1193e5ecfcee','01a245ac-a453-75b1-a8f1-fff54306d7b0','01a1fa06-0b41-71b4-bc8d-11945b708dea',44),
 ('Allsvenskan','01a1fa06-0be7-7731-9f55-bd008595d9ea','01a1fa06-0be7-7731-9f55-bd0151699c2f','01a245ad-707f-751c-bc31-e1c5dc2b7185',128),
 ('Eliteserien','01a1e9cc-ac7c-75eb-ad89-69efb1d72d79','01a1f7a8-b68f-7465-94c5-ccd730e40124','01a1e9cc-b1ac-733b-936b-c47f232c4a27',3),
 ('Brazil Serie A','01a1ea24-9508-77f2-88dd-f341ecd6bc67','01a1ed5a-b28c-7384-aea4-81015298ffc5','01a1ea24-bbf8-77c0-8c23-cbce328a3c57',189),
 ('Brazil Serie B','01a1fb4c-a33c-7238-9aa4-47ff7e241bb1','01a1fb4c-a33c-7238-9aa4-48009e1f7fc7','01a21bb4-0f1a-748d-80e5-62d50ecc9f05',195),
 ('MLS','01a208f6-09ea-740c-8804-88f82fd3bbb7','01a208f6-09ec-7048-9370-d929da7bc2dd','01a24b5a-1b51-756d-961c-5d244ea320f6',277),
 ('K League 1','01a1fb68-1a68-76fa-be04-78673cbeea1a','01a25a4f-2d2c-77f1-a238-6ee5dc671de6','01a1fb68-1a68-76fa-be04-7868a3a7a8f9',110);
\echo '== SZEZON ATsOROLASOK =='
SELECT sm.label, sm.old_season_id, sm.new_season_id, sm.expected_count,
       (SELECT count(*) FROM core.match m WHERE m.competition_id=sm.competition_id AND m.season_id=sm.old_season_id) actual
  FROM season_move sm ORDER BY sm.label;
DO $$
DECLARE r record; n integer;
BEGIN
  FOR r IN SELECT * FROM season_move LOOP
    SELECT count(*) INTO n FROM core.match m WHERE m.competition_id=r.competition_id AND m.season_id=r.old_season_id;
    IF n <> r.expected_count THEN RAISE EXCEPTION 'elofeltetel: % vart % helyett % match', r.label, r.expected_count, n; END IF;
    IF NOT EXISTS (SELECT 1 FROM core.season s WHERE s.id=r.new_season_id AND s.competition_id=r.competition_id) THEN
      RAISE EXCEPTION 'elofeltetel: hianyzo cel szezon %', r.label;
    END IF;
    IF EXISTS (
      SELECT 1 FROM core.match o JOIN core.match t
        ON t.competition_id=o.competition_id AND t.season_id=r.new_season_id
       AND t.home_team_id=o.home_team_id AND t.away_team_id=o.away_team_id
       AND t.kickoff_at=o.kickoff_at AND COALESCE(t.round_label,'')=COALESCE(o.round_label,'')
       AND t.id<>o.id
      WHERE o.competition_id=r.competition_id AND o.season_id=r.old_season_id) THEN
      RAISE EXCEPTION 'elofeltetel: natural key utkozes a mozgatás elott: %', r.label;
    END IF;
  END LOOP;
END $$;
\if :apply
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT * FROM season_move LOOP
    INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
    SELECT gen_random_uuid(), 'cli', 'match_season_move', 'competition', r.competition_id,
           jsonb_build_object('policy','season-label-consolidation-2026-12-20','label',r.label,
             'old_season_id',r.old_season_id,'new_season_id',r.new_season_id,
             'moved_match_ids',COALESCE(jsonb_agg(m.id ORDER BY m.kickoff_at),'[]'::jsonb)), now()
      FROM core.match m WHERE m.competition_id=r.competition_id AND m.season_id=r.old_season_id;
    UPDATE core.match SET season_id=r.new_season_id, updated_at=now()
     WHERE competition_id=r.competition_id AND season_id=r.old_season_id;
  END LOOP;
END $$;
\echo 'apply kesz'
\else
\echo 'dry-run: ellenorzesek lefutottak, iras nem tortent (add -v apply=true)'
\endif
COMMIT;
