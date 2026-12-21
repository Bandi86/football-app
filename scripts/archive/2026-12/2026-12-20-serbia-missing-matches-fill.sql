-- 2026-12-20 — Szerb SuperLiga 2 hiányzó nyitófordulós meccsének pótlása.
-- Policy: serbia-missing-fill-2026-12-20
--
-- HÁTTÉR
--   A tabellaellenőrzés után a 14 csapatos Serbian SuperLiga 2026/27-ben
--   2 mérkőzés hiányzott a kanonikus adatból (Radnik 16, Mladost 17,
--   OFK Beograd 17 a 18 helyett):
--     * 1. forduló: FK Radnik Surdulica–Mladost Lučani 1-1 (2026-07-19
--       17:00 UTC; félidő 0-0) — Sofascore, dongqiudi/All Football,
--       Tribuna, Forebet is ezt az eredményt adják.
--     * 2. forduló: OFK Beograd–FK Radnik Surdulica 0-0 (2026-07-25
--       18:00 UTC; félidő 0-0) — World Soccer Data, footballnation,
--       srbijasport.net, UniqueScores, AiScore is 0-0-t adnak.
--   A tábla eltérése (Radnik d+2, gf/ga +1; Mladost 1-1; OFK 0-0) ezzel
--   pontosan megszűnik.
--
-- HATÓKÖR
--   * 2 új core.match + core.match_result + 2+2 fact.match_link sor;
--   * 2 ops.audit_event match_create_fill sor.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-serbia-missing-matches-fill.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE fill_match (
  new_match_id uuid PRIMARY KEY, competition_id uuid, season_id uuid,
  round_label text, home_team_id uuid, away_team_id uuid,
  kickoff_at timestamptz, competition_timezone text,
  home_ft int, away_ft int, home_ht int, away_ht int,
  label text, home_name text, away_name text, evidence text,
  source_url text, ref_url text
) ON COMMIT DROP;
INSERT INTO fill_match VALUES
 ('8f1d2c3a-6b4e-4d2a-9a71-1c0e5b7d2a11',
  '01a1fa06-8cda-703f-bb4c-3a07158cffb4','01a1fa06-8cda-703f-bb4c-3a087c5bcb04',
  NULL,'01a1fa06-8d3d-703b-a92c-7b0dcce153be','01a1fc05-5daf-71dd-a5b7-d807a93ae2aa',
  '2026-07-19 17:00:00+00','Europe/Budapest',1,1,0,0,
  'Serbian SuperLiga 1. fordulo Radnik Surdulica-Mladost Lucani 1-1',
  'FK Radnik Surdulica','Mladost Lučani',
  'Sofascore 2026-07-19 17:00 FT 1-1; dongqiudi 54478934 (2026-07-19 17:00 UTC, HT 0-0); Tribuna 102836216; Forebet 2468626',
  'https://www.sofascore.com/football/match/fk-radnik-surdulica-fk-mladost-lucani/wfdsCxU',
  'http://m.dongqiudi.com/en/match/54478934'),
 ('b4e8a7f0-5c2d-4f31-8d6a-2e9b7c1f4d22',
  '01a1fa06-8cda-703f-bb4c-3a07158cffb4','01a1fa06-8cda-703f-bb4c-3a087c5bcb04',
  NULL,'01a1fa06-8cfc-7302-a624-25c04e017fdc','01a1fa06-8d3d-703b-a92c-7b0dcce153be',
  '2026-07-25 18:00:00+00','Europe/Budapest',0,0,0,0,
  'Serbian SuperLiga 2. fordulo OFK Beograd-Radnik Surdulica 0-0',
  'OFK Beograd','FK Radnik Surdulica',
  'World Soccer Data 25 Jul 2026 19:00 Europe/London (18:00 UTC) FT 0-0; footballnation.eu 787614; srbijasport.net 864655 (25.07.2026 20:00 lokal); UniqueScores 1553819',
  'https://www.worldsoccerdata.com/stats/serbia/super-liga/matches/ofk-beograd-vs-radnik-surdulica-25-07-2026',
  'https://footballnation.eu/match/linglong-tire-superliga/2026/787614');

DO $$
DECLARE n integer;
BEGIN
  IF EXISTS (SELECT 1 FROM core.match WHERE id IN (SELECT new_match_id FROM fill_match)) THEN
    RAISE EXCEPTION 'elofeltetel: uj match id mar letezik';
  END IF;
  SELECT count(*) INTO n FROM fill_match f
   WHERE NOT EXISTS (SELECT 1 FROM core.match m WHERE m.competition_id=f.competition_id AND m.season_id=f.season_id
       AND m.home_team_id=f.home_team_id AND m.away_team_id=f.away_team_id AND m.kickoff_at::date=f.kickoff_at::date);
  IF n <> 2 THEN RAISE EXCEPTION 'elofeltetel: a par valamelyike mar szerepel az adott napon'; END IF;
END $$;

\if :apply
INSERT INTO core.match (id, competition_id, season_id, round_label, home_team_id, away_team_id,
                        kickoff_at, competition_timezone, status, created_at, updated_at,
                        kickoff_precision, duplicate_placeholder)
SELECT f.new_match_id, f.competition_id, f.season_id, f.round_label, f.home_team_id, f.away_team_id,
       f.kickoff_at, f.competition_timezone, 'finished', now(), now(), 'exact', false
  FROM fill_match f;

INSERT INTO core.match_result (match_id, home_ft, away_ft, home_ht, away_ht, validity)
SELECT f.new_match_id, f.home_ft, f.away_ft, f.home_ht, f.away_ht, 'valid'
  FROM fill_match f;

INSERT INTO fact.match_link (id, match_id, kind, label, url, source_id, captured_at)
SELECT gen_random_uuid(), f.new_match_id, 'source', 'Meccs forrása', f.source_url,
       (SELECT id FROM ops.source WHERE code='research'), now()
  FROM fill_match f
ON CONFLICT (match_id, kind, url, source_id) DO NOTHING;

INSERT INTO fact.match_link (id, match_id, kind, label, url, source_id, captured_at)
SELECT gen_random_uuid(), f.new_match_id, 'reference', 'Hivatkozás', f.ref_url,
       (SELECT id FROM ops.source WHERE code='research'), now()
  FROM fill_match f
ON CONFLICT (match_id, kind, url, source_id) DO NOTHING;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_create_fill', 'match', f.new_match_id,
       jsonb_build_object('policy','serbia-missing-fill-2026-12-20','label',f.label,
                          'home',f.home_name,'away',f.away_name,'evidence',f.evidence,
                          'match',to_jsonb(m),'result',to_jsonb(mr)), now()
  FROM fill_match f
  JOIN core.match m ON m.id=f.new_match_id
  JOIN core.match_result mr ON mr.match_id=f.new_match_id;
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
