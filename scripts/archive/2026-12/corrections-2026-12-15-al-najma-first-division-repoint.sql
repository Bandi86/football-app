-- 2026-12-15 — Bahreini Al-Najma (BH) → szaúdi Al Najma (SA): a 122 szaúdi
-- First Division League meccs oldalának átírása (auditált, idempotens).
--
-- TERV: docs/superpowers/plans/2026-12-15-al-najma-first-division-repoint.md
-- ELLENŐRZÉS: scripts/archive/2026-12/check-2026-12-15-al-najma-first-division-repoint.sql
-- VISSZAÁLLÁS: scripts/archive/2026-12/rollback-2026-12-15-al-najma-first-division-repoint.sql
--
-- HATÓKÖR
--   core.match.home_team_id / away_team_id a First Division League [SA]
--   verseny 2010/11, 2012/13, 2023/24, 2024/25 szezonjában, ahol a jelenlegi
--   oldal a bahreini Al-Najma (01a22601-ab38-70af-9fd9-1429e3ade6ba):
--     01a22601-ab38-70af-9fd9-1429e3ade6ba → 01a1fc04-fc3b-7395-a9b9-d1b699c38ec1
--   + ops.audit_event meccsenként (action='match_team_repoint',
--     detail: policy, side, from_team_id, to_team_id, old_row = teljes meccs-sor).
--   Nem nyúl: fact.match_official, csapatok, entitások, kapu-sorok, eredmények.
--
-- ŐRÖK (soronként)
--   - a meccs a megjelölt verseny és a 4 szezon valamelyikében van;
--   - pontosan az egyik oldal a bahreini Al-Najma, a másik nem a szaúdi Al Najma;
--   - a forrás csapat országa BH, a cél csapat országa SA, egyik sem merge-ölt;
--   - az átírás után nincs ütközés a természetes kulccsal és nincs azonos
--     napi azonos páros másik meccs a versenyben.
--   Ha bármelyik sérül, a sor kimarad (verdict) és listázódik.
--
-- IDEMPOTENCIA
--   Csak olyan meccset vesz fel, ahol most a bahreini Al-Najma az oldal;
--   a második futás 0 sort frissít és 0 auditot ír.
--
-- FUTTATÁS
--   Dry-run (alapértelmezett, csak SELECT + temp táblák, ROLLBACK):
--     psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--       -f scripts/archive/2026-12/corrections-2026-12-15-al-najma-first-division-repoint.sql
--   Élesítés (egy tranzakció, jóváhagyás után):
--     psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--       -v apply=true -f scripts/archive/2026-12/corrections-2026-12-15-al-najma-first-division-repoint.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;
SET LOCAL statement_timeout = '300s';

-- 1. Hatókör: a 4 szezon First Division League [SA]-jában a BH entitás oldala.
CREATE TEMP TABLE scope ON COMMIT DROP AS
SELECT m.id AS match_id,
       m.season_id,
       s.label AS season,
       m.kickoff_at,
       m.home_team_id,
       m.away_team_id,
       m.round_label,
       CASE
         WHEN m.home_team_id = '01a22601-ab38-70af-9fd9-1429e3ade6ba' THEN 'home'
         WHEN m.away_team_id = '01a22601-ab38-70af-9fd9-1429e3ade6ba' THEN 'away'
         ELSE 'none'
       END AS side
  FROM core.match m
  JOIN core.competition c
    ON c.id = m.competition_id
   AND c.id = '01a26449-fd82-70b3-bf2a-9ad2aae6aca7'
   AND c.name = 'First Division League'
  JOIN core.season s ON s.id = m.season_id
 WHERE s.label IN ('2010/11', '2012/13', '2023/24', '2024/25')
   AND '01a22601-ab38-70af-9fd9-1429e3ade6ba'
       IN (m.home_team_id, m.away_team_id);

-- 2. Besorolás, ütközés- és ország-ellenőrzéssel.
CREATE TEMP TABLE cls ON COMMIT DROP AS
WITH base AS (
    SELECT sc.match_id, sc.season, sc.side, sc.home_team_id, sc.away_team_id,
           CASE WHEN sc.side = 'home' THEN '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1' ELSE sc.home_team_id END AS new_home,
           CASE WHEN sc.side = 'away' THEN '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1' ELSE sc.away_team_id END AS new_away
      FROM scope sc
),
teams AS (
    SELECT
      (SELECT count(*) FROM core.team WHERE id = '01a22601-ab38-70af-9fd9-1429e3ade6ba'
          AND country_id = (SELECT id FROM core.country WHERE code = 'BH')) AS from_ok,
      (SELECT count(*) FROM core.team t JOIN core.entity e ON e.id = t.entity_id
        WHERE t.id = '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1'
          AND t.country_id = (SELECT id FROM core.country WHERE code = 'SA')
          AND e.kind = 'team' AND e.merged_into_id IS NULL) AS to_ok
)
SELECT b.match_id, b.season, b.side, b.home_team_id, b.away_team_id, b.new_home, b.new_away,
       t.from_ok, t.to_ok,
       EXISTS (
         SELECT 1 FROM core.match m2
          WHERE m2.id <> b.match_id
            AND m2.competition_id = '01a26449-fd82-70b3-bf2a-9ad2aae6aca7'
            AND m2.season_id = (SELECT season_id FROM scope WHERE match_id = b.match_id)
            AND m2.round_label IS NOT DISTINCT FROM (SELECT round_label FROM scope WHERE match_id = b.match_id)
            AND m2.home_team_id = b.new_home
            AND m2.away_team_id = b.new_away
            AND m2.kickoff_at = (SELECT kickoff_at FROM scope WHERE match_id = b.match_id)
       ) AS kulcs_utkozes,
       EXISTS (
         SELECT 1 FROM core.match m2
          WHERE m2.id <> b.match_id
            AND m2.competition_id = '01a26449-fd82-70b3-bf2a-9ad2aae6aca7'
            AND m2.home_team_id = b.new_home
            AND m2.away_team_id = b.new_away
            AND m2.kickoff_at::date = (SELECT kickoff_at::date FROM scope WHERE match_id = b.match_id)
       ) AS napi_utkozes,
       'x'::text AS verdict
  FROM base b CROSS JOIN teams t;

UPDATE cls SET verdict = CASE
    WHEN side = 'none'                                   THEN 'kihagyva: nincs BH oldal'
    WHEN (home_team_id = new_home AND away_team_id = new_away) THEN 'már jó'
    WHEN new_home = new_away                             THEN 'kihagyva: mindkét oldal egy csapat'
    WHEN (CASE WHEN side = 'home' THEN away_team_id ELSE home_team_id END)
         = '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1'        THEN 'kihagyva: a cél csapat már jelen van'
    WHEN from_ok <> 1 OR to_ok <> 1                      THEN 'kihagyva: csapat/ország eltér'
    WHEN kulcs_utkozes                                   THEN 'ütközés: természetes kulcs'
    WHEN napi_utkozes                                    THEN 'ütközés: azonos napi páros'
    ELSE 'javítandó' END;

-- 3. Dry-run kép.
\echo '== ÖSSZESÍTŐ =='
SELECT (SELECT count(*) FROM scope) AS hatokor_meccs,
       (SELECT count(*) FROM cls WHERE verdict = 'javítandó') AS javitando,
       (SELECT count(*) FROM cls WHERE verdict = 'már jó') AS mar_jo,
       (SELECT count(*) FROM cls WHERE verdict LIKE 'ütközés%' OR verdict LIKE 'kihagyva%') AS kihagyott,
       (SELECT count(*) FILTER (WHERE side = 'home') FROM cls WHERE verdict = 'javítandó') AS home_oldal,
       (SELECT count(*) FILTER (WHERE side = 'away') FROM cls WHERE verdict = 'javítandó') AS away_oldal;

\echo '== SZEZONONKÉNT =='
SELECT season, side, count(*) AS meccsek
  FROM cls
 WHERE verdict = 'javítandó'
 GROUP BY 1, 2 ORDER BY 1, 2;

\echo '== KIHAGYOTT / ÜTKÖZŐ SOROK (elvárt: 0) =='
SELECT match_id, season, side, verdict
  FROM cls
 WHERE verdict <> 'javítandó' AND verdict <> 'már jó'
 ORDER BY season, match_id;

\echo '== MINTA (5 meccs) =='
SELECT c.match_id, c.season, c.side,
       eh.canonical_name AS most_home, ea.canonical_name AS most_away
  FROM cls c
  JOIN core.entity eh ON eh.id = c.home_team_id
  JOIN core.entity ea ON ea.id = c.away_team_id
 WHERE c.verdict = 'javítandó'
 ORDER BY c.season, c.match_id
 LIMIT 5;

-- 4. Írás: csak -v apply=true esetén; soronként FOR UPDATE + old_row audit.
\if :apply
WITH before AS (
    SELECT m.id,
           m.home_team_id AS old_home_team_id,
           m.away_team_id AS old_away_team_id,
           to_jsonb(m) AS old_row,
           c.side,
           c.new_home,
           c.new_away
      FROM core.match m
      JOIN cls c ON c.match_id = m.id
     WHERE c.verdict = 'javítandó'
       AND (m.home_team_id = '01a22601-ab38-70af-9fd9-1429e3ade6ba'
            OR m.away_team_id = '01a22601-ab38-70af-9fd9-1429e3ade6ba')
       FOR UPDATE OF m
),
upd AS (
    UPDATE core.match m
       SET home_team_id = b.new_home,
           away_team_id = b.new_away,
           updated_at = now()
      FROM before b
     WHERE m.id = b.id
       AND m.home_team_id = b.old_home_team_id
       AND m.away_team_id = b.old_away_team_id
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_repoint', 'match', u.id,
       jsonb_build_object(
           'policy', 'al-najma-first-division-repoint-2026-12-15',
           'batch', 'al-najma-first-division-repoint-2026-12-15',
           'reason', 'a szaúdi First Division League 2010/11, 2012/13, 2023/24, 2024/25 meccsei a szaúdi Al Najma (Unaizah) klubhoz tartoznak, nem a bahreini Al-Najmához',
           'side', b.side,
           'from_team_id', CASE WHEN b.side = 'home' THEN b.old_home_team_id ELSE b.old_away_team_id END,
           'to_team_id', CASE WHEN b.side = 'home' THEN b.new_home ELSE b.new_away END,
           'old_row', b.old_row),
       now()
  FROM upd u
  JOIN before b ON b.id = u.id;
\else
\echo 'DRY-RUN: nincs írás (UPDATE és audit kimarad), a tranzakció ROLLBACK-kel zárul.'
\endif

-- 5. Utóellenőrzés (dry-runban a jelenlegi állapot; apply után az új).
\echo '== UTÓELLENŐRZÉS =='
SELECT (SELECT count(*) FROM cls WHERE verdict = 'javítandó') AS hatokor_bh_oldal_maradt,
       (SELECT count(*) FROM core.match m
          JOIN core.season s ON s.id = m.season_id
         WHERE m.competition_id = '01a26449-fd82-70b3-bf2a-9ad2aae6aca7'
           AND s.label IN ('2010/11', '2012/13', '2023/24', '2024/25')
           AND '01a22601-ab38-70af-9fd9-1429e3ade6ba' IN (m.home_team_id, m.away_team_id))
         AS bh_oldal_a_4_szezonban,
       (SELECT count(*) FROM core.match m
          JOIN core.season s ON s.id = m.season_id
         WHERE m.competition_id = '01a26449-fd82-70b3-bf2a-9ad2aae6aca7'
           AND s.label IN ('2010/11', '2012/13', '2023/24', '2024/25')
           AND '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1' IN (m.home_team_id, m.away_team_id))
         AS sa_oldal_a_4_szezonban,
       (SELECT count(*) FROM ops.audit_event
         WHERE action = 'match_team_repoint'
           AND detail->>'policy' = 'al-najma-first-division-repoint-2026-12-15') AS audit_sor;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif

-- Visszaállítás: scripts/archive/2026-12/rollback-2026-12-15-al-najma-first-division-repoint.sql
