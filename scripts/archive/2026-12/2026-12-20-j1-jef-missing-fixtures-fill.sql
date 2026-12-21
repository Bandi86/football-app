-- 2026-12-20 — Japanese J1 League 2026/27: a JEF United 18 hiányzó jövőbeli
-- (scheduled) mérkőzésének pótlása ESPN fixture-forrásból.
-- Policy: j1-jef-missing-fixtures-fill-2026-12-20
--
-- HÁTTÉR
--   A tabellaellenőrzésnél a J1 League 2026/27 szezonban 20 csapatból 19 csapatnak
--   37-38 mérkőzése volt (20 lejátszott + 17-18 scheduled), míg a JEF United
--   (korábban JEF United Chiba / JEF United Ichihara-Chiba entitásokra széttördelve)
--   csak a 20 lejátszott mérkőzéssel szerepelt; a 18 jövőbeli (2027. február-június)
--   forduló hiányzott a v1-importból. Az ESPN jpn.1 scoreboard mind a 18
--   párosítást és pontos UTC kezdést tartalmazza.
--
-- HATÓKÖR
--   * 18 új core.match (status='scheduled', kickoff_precision='exact',
--     competition_timezone='UTC') a Japanese J1 League 2026/27 szezonba;
--   * 18 fact.match_link 'source' sor (ESPN meccs URL);
--   * 18 ops.audit_event match_create_fill sor.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-j1-jef-missing-fixtures-fill.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE fill_match (
  new_match_id uuid PRIMARY KEY, home_team_id uuid, away_team_id uuid,
  kickoff_at timestamptz, label text, evidence text, source_url text
) ON COMMIT DROP;

INSERT INTO fill_match VALUES
 ('8ad69522-817a-45d2-b273-a5b9a598f004','01a1ea33-3304-7781-b55b-53d0e905bce2','01a25a91-4735-743b-85dc-adf3902f5b88','2027-02-13 07:00:00+00',
  'Japanese J1 League 2026/27 2027-02-13 Machida-JEF United',
  'ESPN jpn.1 scoreboard event 401877490: 2027-02-13 07:00:00+00 UTC, Machida vs JEF United (fixture)',
  'https://www.espn.com/soccer/match/_/gameId/401877490'),
 ('c1676eaa-d9e2-4e50-96f5-8adab11a731b','01a25a91-4735-743b-85dc-adf3902f5b88','01a1ea33-3314-702a-a618-b7e090e9364e','2027-02-20 04:00:00+00',
  'Japanese J1 League 2026/27 2027-02-20 JEF United-Kawasaki Frontale',
  'ESPN jpn.1 scoreboard event 401877470: 2027-02-20 04:00:00+00 UTC, JEF United vs Kawasaki Frontale (fixture)',
  'https://www.espn.com/soccer/match/_/gameId/401877470'),
 ('cf7ad1a2-6f10-409f-984e-d8ed09e64e03','01a25a91-4735-743b-85dc-adf3902f5b88','01a1ea33-3318-73b9-9031-8559cef45308','2027-02-27 05:00:00+00',
  'Japanese J1 League 2026/27 2027-02-27 JEF United-FC Tokyo',
  'ESPN jpn.1 scoreboard event 401877482: 2027-02-27 05:00:00+00 UTC, JEF United vs FC Tokyo (fixture)',
  'https://www.espn.com/soccer/match/_/gameId/401877482'),
 ('f2d94428-a5a5-44df-84eb-13e4f5f9b0b2','01a1ea33-3315-7505-a3aa-24244d920f52','01a25a91-4735-743b-85dc-adf3902f5b88','2027-03-05 20:00:00+00',
  'Japanese J1 League 2026/27 2027-03-05 Kashima Antlers-JEF United',
  'ESPN jpn.1 scoreboard event 401877478: 2027-03-05 20:00:00+00 UTC, Kashima Antlers vs JEF United (fixture)',
  'https://www.espn.com/soccer/match/_/gameId/401877478'),
 ('0e6a4370-7959-466e-8d9a-363a66df7c85','01a25a91-4735-743b-85dc-adf3902f5b88','01a1ea33-3307-752f-8ca2-a83482648d5f','2027-03-10 10:00:00+00',
  'Japanese J1 League 2026/27 2027-03-10 JEF United-Verdy',
  'ESPN jpn.1 scoreboard event 401877430: 2027-03-10 10:00:00+00 UTC, JEF United vs Verdy (fixture)',
  'https://www.espn.com/soccer/match/_/gameId/401877430'),
 ('ddfdaebc-919d-43de-a32d-f0f8f2650f87','01a25a91-4735-743b-85dc-adf3902f5b88','01a1ea33-330f-7071-8cac-55c5f78a8178','2027-03-14 05:00:00+00',
  'Japanese J1 League 2026/27 2027-03-14 JEF United-Urawa Reds',
  'ESPN jpn.1 scoreboard event 401877425: 2027-03-14 05:00:00+00 UTC, JEF United vs Urawa Reds (fixture)',
  'https://www.espn.com/soccer/match/_/gameId/401877425'),
 ('8ffc67d8-3098-4e3a-a1dd-f8ad7c48a6a3','01a1ea33-3309-72a6-8192-765db0f02d66','01a25a91-4735-743b-85dc-adf3902f5b88','2027-03-20 05:30:00+00',
  'Japanese J1 League 2026/27 2027-03-20 Avispa Fukuoka-JEF United',
  'ESPN jpn.1 scoreboard event 401877438: 2027-03-20 05:30:00+00 UTC, Avispa Fukuoka vs JEF United (fixture)',
  'https://www.espn.com/soccer/match/_/gameId/401877438'),
 ('5da0814d-2403-4659-8135-b48871fdd008','01a1ea33-3302-7679-b398-39d7ccd71caa','01a25a91-4735-743b-85dc-adf3902f5b88','2027-04-03 06:00:00+00',
  'Japanese J1 League 2026/27 2027-04-03 Mito-JEF United',
  'ESPN jpn.1 scoreboard event 401877436: 2027-04-03 06:00:00+00 UTC, Mito vs JEF United (fixture)',
  'https://www.espn.com/soccer/match/_/gameId/401877436'),
 ('b8b8acab-00c9-4c6f-8c56-8b59219c51cb','01a25a91-4735-743b-85dc-adf3902f5b88','01a1ea33-3306-75a3-b841-a3b19de6758b','2027-04-10 07:00:00+00',
  'Japanese J1 League 2026/27 2027-04-10 JEF United-Kyoto',
  'ESPN jpn.1 scoreboard event 401877417: 2027-04-10 07:00:00+00 UTC, JEF United vs Kyoto (fixture)',
  'https://www.espn.com/soccer/match/_/gameId/401877417'),
 ('85aef7bb-12ea-44ed-ac47-bc3b373b56e9','01a1ea33-3317-772f-ba7c-2da9b7c76204','01a25a91-4735-743b-85dc-adf3902f5b88','2027-04-18 06:00:00+00',
  'Japanese J1 League 2026/27 2027-04-18 Gamba Osaka-JEF United',
  'ESPN jpn.1 scoreboard event 401877399: 2027-04-18 06:00:00+00 UTC, Gamba Osaka vs JEF United (fixture)',
  'https://www.espn.com/soccer/match/_/gameId/401877399'),
 ('056cd815-86af-4ea6-adbd-52b33021c5bc','01a1ea33-3308-73f5-8732-1233970883cd','01a25a91-4735-743b-85dc-adf3902f5b88','2027-04-24 05:00:00+00',
  'Japanese J1 League 2026/27 2027-04-24 V-Varen Nagasaki-JEF United',
  'ESPN jpn.1 scoreboard event 401877391: 2027-04-24 05:00:00+00 UTC, V-Varen Nagasaki vs JEF United (fixture)',
  'https://www.espn.com/soccer/match/_/gameId/401877391'),
 ('a8d3e0df-777d-4a29-9e54-7ef31fbdde84','01a25a91-4735-743b-85dc-adf3902f5b88','01a1ea33-3311-7340-b19d-39603dea99c8','2027-04-29 07:00:00+00',
  'Japanese J1 League 2026/27 2027-04-29 JEF United-Sanfrecce Hiroshima',
  'ESPN jpn.1 scoreboard event 401877387: 2027-04-29 07:00:00+00 UTC, JEF United vs Sanfrecce Hiroshima (fixture)',
  'https://www.espn.com/soccer/match/_/gameId/401877387'),
 ('a7647a89-1a44-44e9-b05d-f99a7d572cc8','01a1fdc9-39e0-73a2-b34c-e72936b2f69a','01a25a91-4735-743b-85dc-adf3902f5b88','2027-05-03 05:00:00+00',
  'Japanese J1 League 2026/27 2027-05-03 Nagoya Grampus Eight-JEF United',
  'ESPN jpn.1 scoreboard event 401877378: 2027-05-03 05:00:00+00 UTC, Nagoya Grampus Eight vs JEF United (fixture)',
  'https://www.espn.com/soccer/match/_/gameId/401877378'),
 ('7b9c1c07-fdad-4a05-beb9-c18780676ef9','01a25a91-4735-743b-85dc-adf3902f5b88','01a1ea33-3310-7765-9e0e-44b4173d4515','2027-05-09 07:00:00+00',
  'Japanese J1 League 2026/27 2027-05-09 JEF United-Shimizu S-Pulse',
  'ESPN jpn.1 scoreboard event 401877358: 2027-05-09 07:00:00+00 UTC, JEF United vs Shimizu S-Pulse (fixture)',
  'https://www.espn.com/soccer/match/_/gameId/401877358'),
 ('3f0bfcef-d110-4141-b9cf-8aef00aa8281','01a1ea33-3305-70b4-9145-0af6a6fba731','01a25a91-4735-743b-85dc-adf3902f5b88','2027-05-16 05:00:00+00',
  'Japanese J1 League 2026/27 2027-05-16 Okayama-JEF United',
  'ESPN jpn.1 scoreboard event 401877346: 2027-05-16 05:00:00+00 UTC, Okayama vs JEF United (fixture)',
  'https://www.espn.com/soccer/match/_/gameId/401877346'),
 ('e79f1fec-3c81-4b2e-9d98-72a04c649530','01a25a91-4735-743b-85dc-adf3902f5b88','01a1ea33-330e-76c1-b0de-f0bbe1ba315f','2027-05-23 07:00:00+00',
  'Japanese J1 League 2026/27 2027-05-23 JEF United-Vissel Kobe',
  'ESPN jpn.1 scoreboard event 401877308: 2027-05-23 07:00:00+00 UTC, JEF United vs Vissel Kobe (fixture)',
  'https://www.espn.com/soccer/match/_/gameId/401877308'),
 ('d55dd1c0-6dbf-41c4-bbb5-810df9421920','01a1fa06-0f60-770b-b4b6-ad2e3e95b857','01a25a91-4735-743b-85dc-adf3902f5b88','2027-05-29 09:00:00+00',
  'Japanese J1 League 2026/27 2027-05-29 Yokohama F.Marinos-JEF United',
  'ESPN jpn.1 scoreboard event 401877304: 2027-05-29 09:00:00+00 UTC, Yokohama F.Marinos vs JEF United (fixture)',
  'https://www.espn.com/soccer/match/_/gameId/401877304'),
 ('07ba7eb3-4edb-48e6-82bb-2f80a9fa2edb','01a25a91-4735-743b-85dc-adf3902f5b88','01a1ea33-3314-702a-a618-b7e32d6402e7','2027-06-06 05:00:00+00',
  'Japanese J1 League 2026/27 2027-06-06 JEF United-Kashiwa Reysol',
  'ESPN jpn.1 scoreboard event 401877330: 2027-06-06 05:00:00+00 UTC, JEF United vs Kashiwa Reysol (fixture)',
  'https://www.espn.com/soccer/match/_/gameId/401877330');

DO $$
DECLARE n integer;
BEGIN
  IF EXISTS (SELECT 1 FROM core.match WHERE id IN (SELECT new_match_id FROM fill_match)) THEN
    RAISE EXCEPTION 'elofeltetel: uj match id mar letezik';
  END IF;
  SELECT count(*) INTO n FROM fill_match f
   WHERE EXISTS (SELECT 1 FROM core.match m
      WHERE m.competition_id='01a1fc05-10ba-7654-bce0-45bf6b8c9d7d'
        AND m.season_id='01a1fc05-10ba-7654-bce0-45c07a8e4e7c'
        AND m.home_team_id=f.home_team_id AND m.away_team_id=f.away_team_id);
  IF n <> 0 THEN RAISE EXCEPTION 'elofeltetel: % par mar szerepel a szezonban', n; END IF;
END $$;

\if :apply
INSERT INTO core.match (id, competition_id, season_id, round_label, home_team_id, away_team_id,
                        kickoff_at, competition_timezone, status, created_at, updated_at,
                        kickoff_precision, duplicate_placeholder)
SELECT f.new_match_id, '01a1fc05-10ba-7654-bce0-45bf6b8c9d7d', '01a1fc05-10ba-7654-bce0-45c07a8e4e7c',
       NULL, f.home_team_id, f.away_team_id, f.kickoff_at, 'UTC', 'scheduled', now(), now(),
       'exact', false
  FROM fill_match f;

INSERT INTO fact.match_link (id, match_id, kind, label, url, source_id, captured_at)
SELECT gen_random_uuid(), f.new_match_id, 'source', 'Meccs forrása', f.source_url,
       (SELECT id FROM ops.source WHERE code='research'), now()
  FROM fill_match f
ON CONFLICT (match_id, kind, url, source_id) DO NOTHING;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_create_fill', 'match', f.new_match_id,
       jsonb_build_object('policy','j1-jef-missing-fixtures-fill-2026-12-20',
                          'label', f.label, 'evidence', f.evidence,
                          'source_url', f.source_url, 'match', to_jsonb(m)), now()
  FROM fill_match f
  JOIN core.match m ON m.id=f.new_match_id;
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
