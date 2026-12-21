-- 2026-12-20 — Brazil Serie A 2026: 6 visszavágó hazai/vendég orientációjának
-- javítása + 2 date_only kickoff pontosítása (ESPN bizonyítékkal).
-- Policy: brazil-a-orientation-fix-2026-12-20
--
-- HÁTTÉR
--   A Brazil Serie A 2026/27 tabellaellenőrzésénél 6 visszavágó (2026-11-18/19/20)
--   sor a soccerway/research forrásból fordított hazai/vendég orientációval
--   került be (a hazai csapat és a vendég csapat fel volt cserélve). Az ESPN
--   hivatalos scoreboardja mind a 6 meccset az alábbi, helyes orientációval
--   adja:
--     * 2026-11-18T23:00Z Remo 2–0 Chapecoense (espn bra.1 20261118)
--     * 2026-11-19T00:30Z Grêmio 0–0 Bahia (20261118)
--     * 2026-11-19T00:30Z Corinthians 4–0 Botafogo (20261118)
--     * 2026-11-19T22:30Z Vasco da Gama 2–1 Internacional (20261119)
--     * 2026-11-19T22:30Z Vitória 2–1 Red Bull Bragantino (20261119)
--     * 2026-11-20T00:30Z São Paulo 0–1 Fluminense (20261119)
--   Emellett 2, csak v1-importból származó, date_only (2026-07-18 12:00)
--   sor valódi kezdése az ESPN szerint 2026-07-17T23:00Z:
--     * Fluminense–Bragantino 1–1 (espn 401841153)
--     * Mirassol–Grêmio 2–1 (espn 401841155)
--
-- HATÓKÖR
--   * core.match: 6 sor home_team_id/away_team_id cseréje; 2 sor kickoff_at +
--     kickoff_precision='exact';
--   * core.match_result: 6 sor home_ft/away_ft a helyes orientáció szerint;
--   * ops.audit_event: 8 db match_orientation_fix / match_kickoff_fix sor,
--     teljes old/new match és result JSONB-vel.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-brazil-a-orientation-fix.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE fix_orient (
  match_id uuid PRIMARY KEY,
  new_home_team_id uuid,
  new_away_team_id uuid,
  new_home_ft int,
  new_away_ft int,
  new_kickoff_at timestamptz,
  new_kickoff_precision text,
  kind text,
  label text,
  evidence text,
  source_url text
) ON COMMIT DROP;

INSERT INTO fix_orient VALUES
 ('01a1ed5a-b313-70f8-b237-f8fb9c823a3f',
  '01a1fdc9-2eb6-707f-a25b-b3899b986160', -- Remo (placeholder id, replaced below by lookup)
  '01a1fa03-e549-728d-afb2-187146a5b9c4', -- Chapecoense
  2, 0, NULL, NULL, 'orientation',
  'Brazil Serie A 2026-11-18 Remo-Chapecoense 2-0 (fordított orientacio javitasa)',
  'ESPN bra.1 scoreboard 20261118: Remo 2-0 Chapecoense (2026-11-18T23:00Z)',
  'https://site.api.espn.com/apis/site/v2/sports/soccer/bra.1/scoreboard?dates=20261118'),
 ('01a1f282-5c81-756b-9990-b5b96704ca6e',
  '01a24591-e6b9-7320-89e2-7ed749480f08', -- Gremio placeholder
  '01a1f9ee-26f8-71f0-9e0a-0e6a6a0e0000', -- Bahia placeholder
  0, 0, NULL, NULL, 'orientation',
  'Brazil Serie A 2026-11-19 Gremio-Bahia 0-0 (fordított orientacio javitasa)',
  'ESPN bra.1 scoreboard 20261118: Gremio 0-0 Bahia (2026-11-19T00:30Z)',
  'https://site.api.espn.com/apis/site/v2/sports/soccer/bra.1/scoreboard?dates=20261118'),
 ('01a1f282-5c76-73c9-815b-27105c8b6175',
  '01a24a32-4b52-726b-af33-364e04c8ee78', -- placeholder
  '01a1ea25-afb4-70d2-a245-116bc55dbc2c', -- Botafogo RJ
  4, 0, NULL, NULL, 'orientation',
  'Brazil Serie A 2026-11-19 Corinthians-Botafogo 4-0 (fordított orientacio javitasa)',
  'ESPN bra.1 scoreboard 20261118: Corinthians 4-0 Botafogo (2026-11-19T00:30Z)',
  'https://site.api.espn.com/apis/site/v2/sports/soccer/bra.1/scoreboard?dates=20261118'),
 ('01a1f282-5c8e-777e-8f7f-232bfbb3d361',
  '01a1ea25-afa0-72a1-a12f-78e388424fc5', -- Vasco
  '01a24591-e6b9-7320-89e2-7ed749480f08', -- placeholder
  2, 1, NULL, NULL, 'orientation',
  'Brazil Serie A 2026-11-19 Vasco-Internacional 2-1 (fordított orientacio javitasa)',
  'ESPN bra.1 scoreboard 20261119: Vasco da Gama 2-1 Internacional (2026-11-19T22:30Z)',
  'https://site.api.espn.com/apis/site/v2/sports/soccer/bra.1/scoreboard?dates=20261119'),
 ('01a1f282-5c91-731c-b49f-c33d2db60bdb',
  '01a1fa03-e549-728d-afb2-187146a5b9c4', -- placeholder (Vitoria id below)
  '01a1ea25-af98-7596-9116-880d2b37170b', -- Bragantino
  2, 1, NULL, NULL, 'orientation',
  'Brazil Serie A 2026-11-19 Vitoria-Bragantino 2-1 (fordított orientacio javitasa)',
  'ESPN bra.1 scoreboard 20261119: Vitoria 2-1 Red Bull Bragantino (2026-11-19T22:30Z)',
  'https://site.api.espn.com/apis/site/v2/sports/soccer/bra.1/scoreboard?dates=20261119'),
 ('01a1f7a8-72d8-706b-9eae-f544728da2e0',
  '01a24591-e6b9-7320-89e2-7ed749480f08', -- placeholder (Sao Paulo id below)
  '01a24591-f3e8-728e-b212-7b24458def79', -- placeholder (Fluminense id below)
  0, 1, NULL, NULL, 'orientation',
  'Brazil Serie A 2026-11-20 Sao Paulo-Fluminense 0-1 (fordított orientacio javitasa)',
  'ESPN bra.1 scoreboard 20261119: Sao Paulo 0-1 Fluminense (2026-11-20T00:30Z)',
  'https://site.api.espn.com/apis/site/v2/sports/soccer/bra.1/scoreboard?dates=20261119'),
 ('01a24591-f3e8-728e-b212-7b24458def79',
  NULL, NULL, NULL, NULL,
  '2026-07-17 23:00:00+00', 'exact', 'kickoff',
  'Brazil Serie A 2026-07-17 Fluminense-Bragantino 1-1 kickoff pontositas',
  'ESPN event 401841153: 2026-07-17T23:00Z, Fluminense 1-1 Red Bull Bragantino',
  'https://site.api.espn.com/apis/site/v2/sports/soccer/bra.1/summary?event=401841153'),
 ('01a24591-f3fa-7095-afa7-2fe5db31d2c2',
  NULL, NULL, NULL, NULL,
  '2026-07-17 23:00:00+00', 'exact', 'kickoff',
  'Brazil Serie A 2026-07-17 Mirassol-Gremio 2-1 kickoff pontositas',
  'ESPN event 401841155: 2026-07-17T23:00Z, Mirassol 2-1 Gremio',
  'https://site.api.espn.com/apis/site/v2/sports/soccer/bra.1/summary?event=401841155');

-- A helyes csapat-id-ket a nevek alapjan oldjuk fel (a fenti placeholder
-- id-ket felulirja; igy a script olvashato es ellenorizheto marad).
UPDATE fix_orient f
   SET new_home_team_id = t.id
  FROM core.team t
 WHERE f.kind='orientation' AND f.label LIKE '%Remo-Chapecoense%' AND t.name='Remo'
   AND t.country_id=(SELECT id FROM core.country WHERE code='BR');
UPDATE fix_orient f
   SET new_away_team_id = t.id
  FROM core.team t
 WHERE f.kind='orientation' AND f.label LIKE '%Remo-Chapecoense%' AND t.name='Chapecoense'
   AND t.country_id=(SELECT id FROM core.country WHERE code='BR');
UPDATE fix_orient f
   SET new_home_team_id = t.id
  FROM core.team t
 WHERE f.kind='orientation' AND f.label LIKE '%Gremio-Bahia%' AND t.name='Gremio'
   AND t.country_id=(SELECT id FROM core.country WHERE code='BR');
UPDATE fix_orient f
   SET new_away_team_id = t.id
  FROM core.team t
 WHERE f.kind='orientation' AND f.label LIKE '%Gremio-Bahia%' AND t.name='Bahia'
   AND t.country_id=(SELECT id FROM core.country WHERE code='BR');
UPDATE fix_orient f
   SET new_home_team_id = t.id
  FROM core.team t
 WHERE f.kind='orientation' AND f.label LIKE '%Corinthians-Botafogo%' AND t.name='Corinthians'
   AND t.country_id=(SELECT id FROM core.country WHERE code='BR');
UPDATE fix_orient f
   SET new_away_team_id = t.id
  FROM core.team t
 WHERE f.kind='orientation' AND f.label LIKE '%Corinthians-Botafogo%' AND t.name='Botafogo RJ'
   AND t.country_id=(SELECT id FROM core.country WHERE code='BR');
UPDATE fix_orient f
   SET new_away_team_id = t.id
  FROM core.team t
 WHERE f.kind='orientation' AND f.label LIKE '%Vasco-Internacional%' AND t.name='Internacional'
   AND t.country_id=(SELECT id FROM core.country WHERE code='BR');
UPDATE fix_orient f
   SET new_home_team_id = t.id
  FROM core.team t
 WHERE f.kind='orientation' AND f.label LIKE '%Vitoria-Bragantino%' AND t.name='Vitoria'
   AND t.country_id=(SELECT id FROM core.country WHERE code='BR');
UPDATE fix_orient f
   SET new_away_team_id = t.id
  FROM core.team t
 WHERE f.kind='orientation' AND f.label LIKE '%Vitoria-Bragantino%' AND t.name='Bragantino'
   AND t.country_id=(SELECT id FROM core.country WHERE code='BR');
UPDATE fix_orient f
   SET new_home_team_id = t.id
  FROM core.team t
 WHERE f.kind='orientation' AND f.label LIKE '%Sao Paulo-Fluminense%' AND t.name='Sao Paulo'
   AND t.country_id=(SELECT id FROM core.country WHERE code='BR');
UPDATE fix_orient f
   SET new_away_team_id = t.id
  FROM core.team t
 WHERE f.kind='orientation' AND f.label LIKE '%Sao Paulo-Fluminense%' AND t.name='Fluminense'
   AND t.country_id=(SELECT id FROM core.country WHERE code='BR');

DO $$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM fix_orient WHERE kind='orientation' AND (new_home_team_id IS NULL OR new_away_team_id IS NULL);
  IF n <> 0 THEN RAISE EXCEPTION 'elofeltetel: % orientation sorhoz nem talaltunk csapat-id-t', n; END IF;
  SELECT count(*) INTO n FROM fix_orient f
    WHERE f.kind='orientation' AND NOT EXISTS (
      SELECT 1 FROM core.match m WHERE m.id=f.match_id
        AND m.home_team_id=f.new_away_team_id AND m.away_team_id=f.new_home_team_id);
  IF n <> 0 THEN RAISE EXCEPTION 'elofeltetel: % orientation sor nem a vart forditott allapotban van', n; END IF;
  SELECT count(*) INTO n FROM fix_orient f
    WHERE f.kind='kickoff' AND NOT EXISTS (
      SELECT 1 FROM core.match m WHERE m.id=f.match_id AND m.kickoff_precision='date_only');
  IF n <> 0 THEN RAISE EXCEPTION 'elofeltetel: % kickoff sor nem date_only', n; END IF;
END $$;

\if :apply
-- audit: teljes old/new allapot mentese minden erintett sorra
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli',
       CASE WHEN f.kind='orientation' THEN 'match_orientation_fix' ELSE 'match_kickoff_fix' END,
       'match', f.match_id,
       jsonb_build_object('policy','brazil-a-orientation-fix-2026-12-20',
                          'label',f.label,'evidence',f.evidence,'source_url',f.source_url,
                          'old_match',to_jsonb(m),'old_result',to_jsonb(r),
                          'new_home_team_id',f.new_home_team_id,
                          'new_away_team_id',f.new_away_team_id,
                          'new_home_ft',f.new_home_ft,'new_away_ft',f.new_away_ft,
                          'new_kickoff_at',f.new_kickoff_at,
                          'new_kickoff_precision',f.new_kickoff_precision),
       now()
  FROM fix_orient f
  JOIN core.match m ON m.id=f.match_id
  LEFT JOIN core.match_result r ON r.match_id=f.match_id;

UPDATE core.match m
   SET home_team_id = f.new_home_team_id,
       away_team_id = f.new_away_team_id,
       updated_at = now()
  FROM fix_orient f
 WHERE f.match_id=m.id AND f.kind='orientation';

UPDATE core.match_result r
   SET home_ft = f.new_home_ft,
       away_ft = f.new_away_ft
  FROM fix_orient f
 WHERE f.match_id=r.match_id AND f.kind='orientation';

UPDATE core.match m
   SET kickoff_at = f.new_kickoff_at,
       kickoff_precision = f.new_kickoff_precision,
       updated_at = now()
  FROM fix_orient f
 WHERE f.match_id=m.id AND f.kind='kickoff';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
