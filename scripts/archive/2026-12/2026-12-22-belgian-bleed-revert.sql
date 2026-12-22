-- 2026-12-22 — belga 2011/12 és 2013/14 "competition_bleed_move" visszafordítása
-- Policy: belgian-bleed-revert-2026-12-22
--
-- HÁTTÉR
--   A 2026-12-15-i verseny-szivárgás tisztítás (S331) tévesen áttette az alábbi
--   3 footballdata-eredetű belga mérkőzést a Cup competition/season alá; valójában
--   mindhárom a Belgian Pro League 2011/12 ill. 2013/14 szezonjának meccse.
--   A footballdata megfigyelés payloadja mindhárom esetben
--   competition.name = "Belgian Pro League", country_code = "BE"; a
--   Transfermarkt is megerősíti (pl. Sint-Truidense–Lokeren 2011-08-20, 0:2).
--   Az eredeti állapot a ops.audit_20261215_comp_move_archive táblában is megvan:
--     * 2011-08-20 Sint-Truiden–Lokeren 0:2  -> Pro League 2011/12 (season 01a1ea19-e399-74a4-ba71-b09641d07f96)
--     * 2011-08-27 Lokeren–OH Leuven 0:1     -> Pro League 2011/12 (season 01a1ea19-e399-74a4-ba71-b09641d07f96)
--     * 2013-08-24 OH Leuven–Lokeren 2:1     -> Pro League 2013/14 (season 01a1ea1a-0561-7631-9bc5-9cc8ac8deb14)
--
-- ELŐFELTÉTEL
--   A 3 azonos versenyű v1-import duplikátumot előbb `footballctl dedupe pair`
--   zárta le (túlélő = footballdata sor, áldozat = v1 date_only sor:
--   01a24b5d-aa84-739a-9f34-dad7f7666897, 01a24b5d-abe9-7060-81b6-9faffa0ca8ef,
--   01a24b5e-8a40-71f1-bbd8-ee4ca592af78); így a visszahelyezés nem ütközik
--   az uq_match_natural_key egyedi indexbe.
--
-- HATÓKÖR
--   * core.match: 3 sor competition_id + season_id visszaállítása;
--   * ops.audit_event: 3 db match_competition_reassign sor (old_row = teljes
--     meccs JSONB, policy, reason, new_competition_id, new_season_id).
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-22-belgian-bleed-revert.sql
--   (a dedupe pair visszaállítása külön, ops.dedupe_archive alapján)

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE belgian_revert (
  match_id uuid PRIMARY KEY,
  old_competition_id uuid NOT NULL,
  old_season_id uuid NOT NULL,
  new_competition_id uuid NOT NULL,
  new_season_id uuid NOT NULL
) ON COMMIT DROP;

INSERT INTO belgian_revert VALUES
 ('01a1ea19-e3fa-769c-a4ff-700ea8c5d885',
  '01a20d7f-4ea0-715f-abee-1aec52d07e76',
  '01a24bb5-f25c-708d-a40b-13f005954dd8',
  '01a1e9e3-cb52-7741-87d3-03e3ae59dc57',
  '01a1ea19-e399-74a4-ba71-b09641d07f96'),
 ('01a1ea19-e408-7494-b8bd-014d481af3f9',
  '01a20d7f-4ea0-715f-abee-1aec52d07e76',
  '01a24bb5-f25c-708d-a40b-13f005954dd8',
  '01a1e9e3-cb52-7741-87d3-03e3ae59dc57',
  '01a1ea19-e399-74a4-ba71-b09641d07f96'),
 ('01a1ea1a-05cd-713d-ad32-b3d96055b6dc',
  '01a20d7f-4ea0-715f-abee-1aec52d07e76',
  '01a24bb7-2c7b-710d-a1e9-4d3ef0cd5b4e',
  '01a1e9e3-cb52-7741-87d3-03e3ae59dc57',
  '01a1ea1a-0561-7631-9bc5-9cc8ac8deb14');

-- Biztonsági ellenőrzés: mindhárom sor a várt Cup competition/season alatt van,
-- és a cél verseny/szezon létezik.
DO $$
DECLARE bad int;
BEGIN
  SELECT count(*) INTO bad
    FROM belgian_revert f
    LEFT JOIN core.match m ON m.id = f.match_id
    LEFT JOIN core.season s ON s.id = f.new_season_id AND s.competition_id = f.new_competition_id
   WHERE m.id IS NULL
      OR m.competition_id <> f.old_competition_id
      OR m.season_id <> f.old_season_id
      OR s.id IS NULL;
  IF bad > 0 THEN
    RAISE EXCEPTION 'belgian bleed revert: % sor nem a vart kiindulo allapotban van', bad;
  END IF;
END $$;

\if :apply
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'match_competition_reassign', 'match', f.match_id,
       jsonb_build_object(
         'policy', 'belgian-bleed-revert-2026-12-22',
         'reason', 'S331 competition_bleed_move visszafordítása: a footballdata megfigyelés és a Transfermarkt szerint Belgian Pro League 2011/12 ill. 2013/14',
         'old_row', to_jsonb(m),
         'new_competition_id', f.new_competition_id,
         'new_season_id', f.new_season_id,
         'source_archive', 'ops.audit_20261215_comp_move_archive')
  FROM belgian_revert f
  JOIN core.match m ON m.id = f.match_id;

UPDATE core.match m
   SET competition_id = f.new_competition_id,
       season_id = f.new_season_id,
       updated_at = now()
  FROM belgian_revert f
 WHERE m.id = f.match_id;

\echo 'alkalmazva: 3 sor visszahelyezve a Belgian Pro League 2011/12 ill. 2013/14 alá'
\else
SELECT f.match_id, m.competition_id AS current_competition_id,
       f.new_competition_id, m.season_id AS current_season_id, f.new_season_id
  FROM belgian_revert f JOIN core.match m ON m.id = f.match_id
 ORDER BY f.match_id;
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif

COMMIT;
