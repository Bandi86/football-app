-- 2026-12-21 — Copa do Brasil 2026: szezonszakadás és két téves csapatazonosítás
-- javítása (a 6 azonos napi duplikátumot a footballctl dedupe pair már archiválta).
-- Policy: copa-do-brasil-season-team-fix-2026-12-21
--
-- HÁTTÉR
--   A v1-import a 2026-os naptári évi Copa do Brasil meccseit a „2026”, a
--   research/openfoot import ugyanennek a kiírásnak a nyári/őszi meccseit a
--   „2026/27” szezonba tette. Emiatt a verseny két párhuzamos szezonban élt,
--   és a Vasco–Fluminense (2026-08-01) túlélője is a rossz címkéjű szezonban
--   maradt. A Wikipédia 2026 Copa do Brasil oldala szerint a kiírás egyetlen
--   2026-os szezon; a fordulók (ötödik kör április/május, nyolcaddöntő augusztus,
--   negyeddöntő augusztus/szeptember, elődöntő november, döntő december) egy
--   naptári évbe esnek. A kanonikus cél szezon: 2026
--   (01a2501f-627d-74bf-acd7-0405950790bd).
--
--   Ugyancsak a Wikipédia (2026 Copa do Brasil, ötödik kör) igazolja, hogy a
--   v1-import két meccsén a brazil Esporte Clube Vitória helyett a portugál
--   Vitória Guimarães (PT) szerepelt:
--     * 2026-04-22 21:30 BRT Flamengo 2–1 Vitória  → DB 2026-04-23 12:00Z
--     * 2026-05-14 21:30 BRT Vitória 2–0 Flamengo  → DB 2026-05-15 12:00Z
--   A kickoff ezeknél date_only (naptári nap UTC-ben megegyezik), ezért csak a
--   csapatkapcsolatot javítjuk: Vitória Guimarães (01a1e9e6-e81c-...) → Vitoria
--   (BR, 01a1ea25-af9e-760c-b853-c56ca17c6730).
--
--   A nyolcaddöntő két hasonló, téves Vitória Guimarães-sorát a dedupe pair
--   archiválta (research túlélővel), ezért itt már nem szerepelnek.
--
-- HATÓKÖR
--   * 2 core.match csapatkapcsolat javítása + 2 audit_event (match_team_fix);
--   * 29 core.match season_id átsorolása 2026/27 → 2026 + 1 audit_event
--     (match_season_move, moved_match_ids-tel);
--   * a 6 dedupe pair külön audit/esemény- és ops.dedupe_archive-sorai.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÁS
--   scripts/archive/2026-12/rollback-2026-12-21-copa-do-brasil-season-and-team-fix.sql
--   (a 6 dedupe pair visszaállítása: ops.dedupe_archive payloadjából)

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE team_fix (
  match_id uuid PRIMARY KEY,
  side text NOT NULL CHECK (side IN ('home','away')),
  old_team_id uuid NOT NULL,
  new_team_id uuid NOT NULL,
  evidence text NOT NULL,
  source_url text NOT NULL
) ON COMMIT DROP;

INSERT INTO team_fix VALUES
 ('01a2501f-9a7e-7687-88ed-77948700e0da', 'away',
  '01a1e9e6-e81c-75c3-860a-7ee747b8c35d', '01a1ea25-af9e-760c-b853-c56ca17c6730',
  '2026 Copa do Brasil fifth round: Flamengo 2-1 Vitoria (22 April 2026)',
  'https://en.wikipedia.org/wiki/2026_Copa_do_Brasil'),
 ('01a2501f-a073-75cf-90d0-e47171af42bd', 'home',
  '01a1e9e6-e81c-75c3-860a-7ee747b8c35d', '01a1ea25-af9e-760c-b853-c56ca17c6730',
  '2026 Copa do Brasil fifth round: Vitoria 2-0 Flamengo (14 May 2026)',
  'https://en.wikipedia.org/wiki/2026_Copa_do_Brasil');

\echo '== CSAPATJAVITASOK =='
SELECT tf.match_id, tf.side, oldt.name AS old_team, newt.name AS new_team,
       m.kickoff_at, tf.evidence
  FROM team_fix tf
  JOIN core.match m ON m.id = tf.match_id
  JOIN core.team oldt ON oldt.id = tf.old_team_id
  JOIN core.team newt ON newt.id = tf.new_team_id
 ORDER BY m.kickoff_at;

\echo '== SZEZON ATTSOROLAS =='
SELECT s.label, count(*) AS matches, min(m.kickoff_at), max(m.kickoff_at)
  FROM core.match m JOIN core.season s ON s.id = m.season_id
 WHERE m.competition_id = '01a208f6-b076-71e4-a07c-c2815a439dd4'
   AND s.label IN ('2026','2026/27')
 GROUP BY s.label ORDER BY s.label;

DO $$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM team_fix tf JOIN core.match m ON m.id = tf.match_id
   WHERE (tf.side = 'home' AND m.home_team_id <> tf.old_team_id)
      OR (tf.side = 'away' AND m.away_team_id <> tf.old_team_id);
  IF n <> 0 THEN RAISE EXCEPTION 'elofeltetel: % team_fix rossz regi csapattal', n; END IF;
  SELECT count(*) INTO n FROM team_fix tf
   WHERE NOT EXISTS (SELECT 1 FROM core.team t WHERE t.id = tf.new_team_id);
  IF n <> 0 THEN RAISE EXCEPTION 'elofeltetel: % hianyzo cel csapat', n; END IF;

  SELECT count(*) INTO n FROM core.match m JOIN core.season s ON s.id = m.season_id
   WHERE m.competition_id = '01a208f6-b076-71e4-a07c-c2815a439dd4'
     AND s.id = '01a208f6-b076-71e4-a07c-c284d87fbca8';
  IF n <> 29 THEN RAISE EXCEPTION 'elofeltetel: 29 helyett % match a 2026/27 szezonban', n; END IF;
  IF NOT EXISTS (SELECT 1 FROM core.season s WHERE s.id = '01a2501f-627d-74bf-acd7-0405950790bd'
                   AND s.competition_id = '01a208f6-b076-71e4-a07c-c2815a439dd4') THEN
    RAISE EXCEPTION 'elofeltetel: hianyzo cel szezon 2026';
  END IF;
  IF EXISTS (
    SELECT 1 FROM core.match o
     WHERE o.competition_id = '01a208f6-b076-71e4-a07c-c2815a439dd4'
       AND o.season_id = '01a208f6-b076-71e4-a07c-c284d87fbca8'
       AND EXISTS (
         SELECT 1 FROM core.match t
          WHERE t.competition_id = o.competition_id
            AND t.season_id = '01a2501f-627d-74bf-acd7-0405950790bd'
            AND t.id <> o.id
            AND t.home_team_id = o.home_team_id AND t.away_team_id = o.away_team_id
            AND t.kickoff_at = o.kickoff_at
       )
  ) THEN RAISE EXCEPTION 'elofeltetel: natural key utkozes a szezon-osszevonas elott';
  END IF;
END $$;

\if :apply
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT * FROM team_fix LOOP
    INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
    SELECT gen_random_uuid(), 'cli', 'match_team_fix', 'match', r.match_id,
           jsonb_build_object(
             'policy','copa-do-brasil-season-team-fix-2026-12-21',
             'side',r.side,'old_team_id',r.old_team_id,'new_team_id',r.new_team_id,
             'evidence',r.evidence,'source_url',r.source_url,
             'old_match',to_jsonb(m)), now()
      FROM core.match m WHERE m.id = r.match_id;
    IF r.side = 'home' THEN
      UPDATE core.match SET home_team_id = r.new_team_id, updated_at = now() WHERE id = r.match_id;
    ELSE
      UPDATE core.match SET away_team_id = r.new_team_id, updated_at = now() WHERE id = r.match_id;
    END IF;
  END LOOP;

  INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
  SELECT gen_random_uuid(), 'cli', 'match_season_move', 'competition',
         '01a208f6-b076-71e4-a07c-c2815a439dd4',
         jsonb_build_object('policy','copa-do-brasil-season-team-fix-2026-12-21',
           'old_season_id','01a208f6-b076-71e4-a07c-c284d87fbca8',
           'new_season_id','01a2501f-627d-74bf-acd7-0405950790bd',
           'moved_match_ids',COALESCE(jsonb_agg(m.id ORDER BY m.kickoff_at),'[]'::jsonb)), now()
    FROM core.match m
   WHERE m.competition_id = '01a208f6-b076-71e4-a07c-c2815a439dd4'
     AND m.season_id = '01a208f6-b076-71e4-a07c-c284d87fbca8';

  UPDATE core.match SET season_id = '01a2501f-627d-74bf-acd7-0405950790bd', updated_at = now()
   WHERE competition_id = '01a208f6-b076-71e4-a07c-c2815a439dd4'
     AND season_id = '01a208f6-b076-71e4-a07c-c284d87fbca8';
END $$;
\echo 'apply kesz'
\else
\echo 'dry-run: ellenorzesek lefutottak, iras nem tortent (add -v apply=true)';
\endif
COMMIT;
