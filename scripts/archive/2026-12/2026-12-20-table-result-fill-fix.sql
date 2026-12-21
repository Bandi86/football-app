-- 2026-12-20 — Ligue 1 / LaLiga 2 eredményjavítás és 2 pótlandó nyitófordulós meccs.
-- Policy: table-result-fill-fix-2026-12-20
--
-- HÁTTÉR
--   * Ligue 1, Paris FC–Angers (2026-11-22): a kanonikus eredmény 2-1 volt,
--     mert a research forrás egy téves ESPN eseményt (espn:401885643, valójában
--     a francia női Première Ligue Paris FC–Fleury 2-1 meccse) csatolt a
--     férfi Ligue 1 sorhoz. A hivatalos ESPN scoreboard (401876397) és a
--     footballdata/fm források is Paris FC 4-0 Angers eredményt adnak
--     (félidő 0-0). A tabella eltérése ezzel megszűnik.
--   * LaLiga 2, Granada–Girona (2026-12-13): a kanonikus eredmény 3-1 volt,
--     miközben a footballdata és a 2026-12-17-i manual-ui javítás is 0-0-t
--     rögzített; az ESPN hivatalos meccsoldala (401883090) szintén 0-0
--     (félidő 0-0). A 3-1 research hiba volt.
--   * Osztrák Bundesliga 1. forduló: LASK–Grazer AK 3-0 (2026-07-31 17:30 UTC,
--     ESPN 401881821; félidő 2-0) hiányzott a kanonikus táblából, ezért a
--     LASK és a Grazer AK is 15 meccset mutatott 16 helyett.
--   * Swiss Super League 1. forduló: Lugano–FC Vaduz 2-1 (2026-07-26 14:30
--     UTC, félidő 2-0; sportytrader/bluewin/worldfootball) hiányzott, ezért
--     a Lugano és a Vaduz is hiányos meccsszámot mutatott.
--   * A Grasshopper–Lugano 1-4 duplikátum (v1 2026-08-01 22:00 vs fm
--     2026-08-02 14:30) leválasztását a footballctl dedupe pair végzi
--     (survivor 01a21322-a0c3-74c2-9699-515f41c9c1d8); ez a script nem
--     módosítja.
--
-- HATÓKÖR
--   * 2 core.match_result javítás auditált másolattal;
--   * 2 új core.match + core.match_result + 2+2 fact.match_link sor;
--   * ops.audit_event sorok (match_result_fix, match_create_fill).
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
--   majd: ./rust/target/debug/footballctl dedupe pair \
--         --survivor 01a21322-a0c3-74c2-9699-515f41c9c1d8 \
--         --duplicate 01a245ac-a69d-7590-9c75-3a560d6113d3 --note "..."
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-table-result-fill-fix.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE fix_result (match_id uuid PRIMARY KEY, old_home_ft int, old_away_ft int,
  old_home_ht int, old_away_ht int, new_home_ft int, new_away_ft int,
  new_home_ht int, new_away_ht int, note text) ON COMMIT DROP;
INSERT INTO fix_result VALUES
 ('01a1e9ef-9c39-7022-8d13-47241eb2638a', 2, 1, 0, 1, 4, 0, 0, 0,
  'Ligue 1 Paris FC–Angers 4-0: ESPN 401876397 scoreboard, fm 5802997 es footballdata is 4-0; a korabbi 2-1 teves espn:401885643 women esemeny miatt volt'),
 ('01a1e9e9-2e5b-7619-b9c3-380728d6c9a3', 3, 1, 0, 0, 0, 0, 0, 0,
  'LaLiga 2 Granada–Girona 0-0: ESPN 401883090 meccsoldal es footballdata is 0-0; a 3-1 research hiba volt');

CREATE TEMP TABLE fill_match (
  new_match_id uuid PRIMARY KEY, competition_id uuid, season_id uuid,
  round_label text, home_team_id uuid, away_team_id uuid,
  kickoff_at timestamptz, competition_timezone text,
  home_ft int, away_ft int, home_ht int, away_ht int,
  label text, home_name text, away_name text, evidence text
) ON COMMIT DROP;
INSERT INTO fill_match VALUES
 ('7b7b71d5-0495-440d-9108-0d5a02e78ee5','01a1fedc-c787-72c8-99c7-9f671900701a','01a1fedc-c78a-74cb-b0fb-140fbb0130c6',
  '1','01a1ea25-afba-7196-95fd-dcc27193a0bb','01a1ea25-afb7-70be-8723-ed3e5052a37d',
  '2026-07-31 17:30:00+00','Europe/Budapest',3,0,2,0,
  'Osztrák Bundesliga 1. forduló LASK–Grazer AK 3-0',
  'LASK','Grazer AK','ESPN event 401881821 (2026-07-31 17:30Z, FT 3-0, HT 2-0); soccerway GjChve0K; fussballtransfers'),
 ('133244d9-442e-4482-840c-4422b2175836','01a1fa06-0b41-71b4-bc8d-1193e5ecfcee','01a1fa06-0b41-71b4-bc8d-11945b708dea',
  NULL,'01a1fa06-0b8c-769a-9d79-d7a63d2f44bd','01a1fc04-c292-74fe-8700-87559f7e6a78',
  '2026-07-26 14:30:00+00','Europe/Budapest',2,1,2,0,
  'Swiss Super League 1. forduló Lugano–FC Vaduz 2-1',
  'Lugano','FC Vaduz','Sportytrader 8552207 (26 July 2026, 14:30 UTC, 2-1); Bluewin; worldfootball; 2026–27 FC Lugano season');

DO $$
DECLARE n integer;
BEGIN
  IF EXISTS (SELECT 1 FROM core.match WHERE id IN (SELECT new_match_id FROM fill_match)) THEN
    RAISE EXCEPTION 'elofeltetel: uj match id mar letezik';
  END IF;
  SELECT count(*) INTO n FROM fix_result r JOIN core.match_result mr ON mr.match_id=r.match_id;
  IF n <> 2 THEN RAISE EXCEPTION 'elofeltetel: 2 javitando eredmeny helyett %', n; END IF;
  SELECT count(*) INTO n FROM fix_result r JOIN core.match m ON m.id=r.match_id JOIN core.team ht ON ht.id=m.home_team_id JOIN core.match_result mr ON mr.match_id=m.id
   WHERE mr.home_ht IS NOT DISTINCT FROM r.old_home_ht AND mr.away_ht IS NOT DISTINCT FROM r.old_away_ht
     AND mr.home_ft=r.old_home_ft AND mr.away_ft=r.old_away_ft;
  IF n <> 2 THEN RAISE EXCEPTION 'elofeltetel: a ket eredmeny nem a vart kiindulo allapot'; END IF;
  SELECT count(*) INTO n FROM fill_match f
   WHERE NOT EXISTS (SELECT 1 FROM core.match m WHERE m.competition_id=f.competition_id AND m.season_id=f.season_id
       AND m.home_team_id=f.home_team_id AND m.away_team_id=f.away_team_id);
  IF n <> 2 THEN RAISE EXCEPTION 'elofeltetel: a parok valamelyike mar szerepel a szezonban'; END IF;
  IF NOT EXISTS (SELECT 1 FROM core.team WHERE id='01a1ea25-afba-7196-95fd-dcc27193a0bb')
     OR NOT EXISTS (SELECT 1 FROM core.team WHERE id='01a1fa06-0b8c-769a-9d79-d7a63d2f44bd') THEN
    RAISE EXCEPTION 'elofeltetel: hianyzo csapat entitas';
  END IF;
END $$;

\if :apply
-- 1) meglévő eredmények javítása
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_result_fix', 'match', r.match_id,
       jsonb_build_object('policy','table-result-fill-fix-2026-12-20','note',r.note,
                          'old_row',to_jsonb(mr)), now()
  FROM fix_result r JOIN core.match_result mr ON mr.match_id=r.match_id;

UPDATE core.match_result mr
   SET home_ft=r.new_home_ft, away_ft=r.new_away_ft,
       home_ht=r.new_home_ht, away_ht=r.new_away_ht,
       reason=r.note, decided_at=now()
  FROM fix_result r WHERE mr.match_id=r.match_id;

-- 2) pótlandó nyitófordulós meccsek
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
SELECT gen_random_uuid(), f.new_match_id, 'source', 'Meccs forrása', v.url,
       (SELECT id FROM ops.source WHERE code='research'), now()
  FROM fill_match f
  CROSS JOIN LATERAL (SELECT CASE WHEN f.new_match_id='7b7b71d5-0495-440d-9108-0d5a02e78ee5'
      THEN 'https://www.espn.com/soccer/match/_/gameId/401881821'
      ELSE 'https://www.sportytrader.com/en/results-live/fc-lugano-fc-vaduz-8552207/' END AS url) v
ON CONFLICT (match_id, kind, url, source_id) DO NOTHING;

INSERT INTO fact.match_link (id, match_id, kind, label, url, source_id, captured_at)
SELECT gen_random_uuid(), f.new_match_id, 'reference', 'Hivatkozás',
       CASE WHEN f.new_match_id='7b7b71d5-0495-440d-9108-0d5a02e78ee5'
         THEN 'https://www.besoccer.com/match/lask-linz/grazer-ak/202719238'
         ELSE 'https://www.bluewin.ch/en/sport/football/lugano-scrapes-out-a-narrow-victory-against-newly-promoted-vaduz-li.3542586' END,
       (SELECT id FROM ops.source WHERE code='research'), now()
  FROM fill_match f
ON CONFLICT (match_id, kind, url, source_id) DO NOTHING;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_create_fill', 'match', f.new_match_id,
       jsonb_build_object('policy','table-result-fill-fix-2026-12-20','label',f.label,
                          'home',f.home_name,'away',f.away_name,'evidence',f.evidence,
                          'match',to_jsonb(m),'result',to_jsonb(mr)), now()
  FROM fill_match f
  JOIN core.match m ON m.id=f.new_match_id
  JOIN core.match_result mr ON mr.match_id=f.new_match_id;
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
