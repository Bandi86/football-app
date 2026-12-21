-- 2026-12-21 — A 2026/27-es szezon hat dokumentált pontlevonása.
-- Policy: point-deductions-2026-12-21
--
-- HÁTTÉR
--   A tabella a meccsekből számolt bruttó pontokat mutatta, ezért több liga
--   tabellája eltért a hivatalostól. A pontlevonásokat a core.point_deduction
--   tábla tárolja (0052 migráció); ez a script a következő hat, Wikipédia
--   sablonokban és hírekben dokumentált esetet rögzíti:
--     * Championship 2026/27: Southampton -4 (EFL-szabálysértések, BBC)
--     * Serie B 2026/27: Juve Stabia -4 (2 adminisztratív + 2 adóügyi, FIGC)
--     * Ligue 1 2026/27: Marseille -1 (pénzügyi/bérkeret, AP)
--     * Super League 2026/27: NFC Volos -3 (2024/25-es bundagyanú, sdna.gr)
--     * Liga I 2026/27: CFR Cluj -11 (pénzügyi okok)
--     * Liga I 2026/27: Petrolul Ploiești -8 (pénzügyi okok)
--
-- HATÓKÖR
--   * 6 core.point_deduction sor;
--   * 6 ops.audit_event sor (policy: point-deductions-2026-12-21).
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-21-point-deductions.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE deduction (
  id uuid PRIMARY KEY,
  season_id uuid NOT NULL,
  team_id uuid NOT NULL,
  points integer NOT NULL,
  reason text NOT NULL,
  source_url text NOT NULL
) ON COMMIT DROP;

INSERT INTO deduction VALUES
 ('f232451b-edbf-4c78-bc5e-9717c2e48f58',
  '01a1e98b-87ba-7612-8869-610e227ee244',
  '01a1e93f-64a5-718f-a7f7-cf27d129a21b',
  4,
  'Southampton -4 points (EFL regulations breaches, unauthorised filming)',
  'https://www.bbc.co.uk/sport/football/articles/cwy2pnpqjl7o'),
 ('29b4c37e-f8fe-4fc6-8b70-e94faa7d7476',
  '01a1e9e1-aa97-7163-86e0-272c1aab46a6',
  '01a1e9e6-e85f-7390-82f6-2c56ba36384d',
  4,
  'Juve Stabia -4 points (2 administrative/financial + 2 tax payment irregularities)',
  'https://www.figc.it/it/federazione/news/violazioni-amministrative-2-punti-di-penalizzazione-alla-juve-stabia-6-al-crotone-5-al-trapani-e-7-al-siracusa-o8y5dxvf'),
 ('4d926d73-3ecc-45da-aa56-4fce858209d9',
  '01a1d9dd-58e5-72e8-ba05-10b8810e6632',
  '01a1da40-ab27-73cc-9913-b14569cb8589',
  1,
  'Marseille -1 point (financial and wage-bill targets)',
  'https://apnews.com/article/marseille-point-deduction-french-league-2c5be09f1889caa0e574d97e870f62a9'),
 ('6f7223aa-93b1-462c-9460-7fa7480fdd2d',
  '01a1e9e8-19b2-71a3-a23e-c8f5764482e5',
  '01a1fdc9-2a69-70ea-af0d-24135f7a3405',
  3,
  'NFC Volos -3 points (match-fixing, 2024/25 relegation play-outs)',
  'https://www.sdna.gr/podosfairo/1472297_afairesi-trion-bathmon-kai-prostimo-ston-bolo-elabet-logo-soyntgkren-i-antidrasi'),
 ('3f65fac7-c5b1-402b-bb11-7de16c19a7a7',
  '01a260b1-44db-73c0-b898-68161d839f48',
  '01a1fa06-1166-732a-b732-aeea73230aa9',
  11,
  'CFR Cluj -11 points (financial reasons)',
  'https://en.wikipedia.org/wiki/2026%E2%80%9327_Liga_I'),
 ('8612db5b-e7c7-46c8-82fe-20dddaa6de47',
  '01a260b1-44db-73c0-b898-68161d839f48',
  '01a1fc05-4859-76cd-a226-9f1315a1903a',
  8,
  'Petrolul Ploiesti -8 points (financial reasons)',
  'https://en.wikipedia.org/wiki/2026%E2%80%9327_Liga_I');

\echo '== PONTLVONASOK =='
SELECT d.id, s.label AS season, t.name AS team, d.points, d.reason
  FROM deduction d
  JOIN core.season s ON s.id = d.season_id
  JOIN core.team t ON t.id = d.team_id
 ORDER BY s.label, t.name;

DO $$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM deduction d
   WHERE NOT EXISTS (SELECT 1 FROM core.season s WHERE s.id = d.season_id)
      OR NOT EXISTS (SELECT 1 FROM core.team t WHERE t.id = d.team_id);
  IF n <> 0 THEN RAISE EXCEPTION 'elofeltetel: % hianyzo szezon/csapat', n; END IF;
  SELECT count(*) INTO n FROM deduction d
   WHERE EXISTS (SELECT 1 FROM core.point_deduction pd
                  WHERE pd.id = d.id
                     OR (pd.season_id = d.season_id AND pd.team_id = d.team_id AND pd.reason = d.reason));
  IF n <> 0 THEN RAISE EXCEPTION 'elofeltetel: % mar letezo pontlevonas', n; END IF;
  IF (SELECT count(*) FROM deduction) <> 6 THEN RAISE EXCEPTION 'elofeltetel: vart 6 sor'; END IF;
END $$;

\if :apply
INSERT INTO core.point_deduction (id, season_id, team_id, points, reason, source_url)
SELECT id, season_id, team_id, points, reason, source_url FROM deduction;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'point_deduction_add', 'team', d.team_id,
       jsonb_build_object('policy', 'point-deductions-2026-12-21',
                          'season_id', d.season_id,
                          'points', d.points,
                          'reason', d.reason,
                          'source_url', d.source_url),
       now()
  FROM deduction d;
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
