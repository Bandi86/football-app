-- 2026-12-15 — Bahreini Al-Najma (BH) → szaúdi Al Najma (SA): a BH entitáson
-- maradt szaúdi versenyű meccsek oldalának átírása (auditált, idempotens).
--
-- TERV: docs/superpowers/plans/2026-12-15-al-najma-saudi-repoint.md
-- ELLENŐRZÉS: scripts/archive/2026-12/check-2026-12-15-al-najma-saudi-repoint.sql
-- VISSZAÁLLÁS: scripts/archive/2026-12/rollback-2026-12-15-al-najma-saudi-repoint.sql
--
-- HATÓKÖR (4 szaúdi verseny, minden szezon)
--   First Division League  01a26449-fd82-70b3-bf2a-9ad2aae6aca7
--   Saudi League           01a25f4f-564f-75ac-9e7d-ed85470b6a26
--   Saudi First Division   01a1fa03-af56-74dd-a553-77d03ea1c4f5
--   King's Cup             01a212d6-5a99-7163-a3b8-a8af0f31aa3b
--   ahol a jelenlegi oldal a bahreini Al-Najma
--   (01a22601-ab38-70af-9fd9-1429e3ade6ba) → szaúdi Al Najma
--   (01a1fc04-fc3b-7395-a9b9-d1b699c38ec1).
--   + ops.audit_event meccsenként (action='match_team_repoint', detail:
--     policy, side, from_team_id, to_team_id, old_row = teljes meccs-sor).
--
-- KIHAGYÁS (duplikátum-gyanú, külön döntés)
--   A Saudi First Division 2026/27 két BH-sora azonos a SA entitás meccsével
--   (2026-09-01 és 2026-09-07, eltérő kickoff; utóbbinál az ellenfél is
--   duplikátum: Al Okhdood / Al Akhdoud). Ezeket a script NEM írja át.
--    01a26453-8021-7112-9e91-682ab6af1686
--    01a26453-85ff-77da-901f-247f3a7291b5
--
-- ŐRÖK (soronként)
--   - a meccs a 4 verseny valamelyikében van;
--   - pontosan az egyik oldal a BH Al-Najma, a másik nem a SA Al Najma;
--   - a BH csapat országa BH, a SA csapat országa SA, nem merge-ölt;
--   - az átírás után nincs természetes kulcs és azonos napi páros ütközés.
--
-- IDEMPOTENCIA
--   Csak olyan meccset vesz fel, ahol most a BH Al-Najma az oldal; a 2.
--   futás 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run (alapértelmezett, csak SELECT + temp táblák, ROLLBACK):
--     psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--       -f scripts/archive/2026-12/corrections-2026-12-15-al-najma-saudi-repoint.sql
--   Élesítés (egy tranzakció, jóváhagyás után):
--     psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--       -v apply=true -f scripts/archive/2026-12/corrections-2026-12-15-al-najma-saudi-repoint.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;
SET LOCAL statement_timeout = '300s';

CREATE TEMP TABLE from_list (competition_id uuid PRIMARY KEY) ON COMMIT DROP;
INSERT INTO from_list VALUES
  ('01a26449-fd82-70b3-bf2a-9ad2aae6aca7'),  -- First Division League
  ('01a25f4f-564f-75ac-9e7d-ed85470b6a26'),  -- Saudi League
  ('01a1fa03-af56-74dd-a553-77d03ea1c4f5'),  -- Saudi First Division
  ('01a212d6-5a99-7163-a3b8-a8af0f31aa3b');  -- King's Cup

CREATE TEMP TABLE hold_list (match_id uuid PRIMARY KEY, ok text) ON COMMIT DROP;
INSERT INTO hold_list VALUES
  ('01a26453-8021-7112-9e91-682ab6af1686', 'duplikátum-pár: Al Najma–Al Jabalain 2026-09-01 (BH 02:00 vs SA 19:40)'),
  ('01a26453-85ff-77da-901f-247f3a7291b5', 'duplikátum-pár: Al Okhdood/Al Akhdoud–Al Najma 2026-09-07 (BH 14:00 vs SA 19:20; ellenfél is duplikátum)');

-- 1. Hatókör: a 4 verseny BH-oldalú meccsei.
CREATE TEMP TABLE scope ON COMMIT DROP AS
SELECT m.id AS match_id,
       c.id AS competition_id,
       c.name AS competition,
       s.label AS season,
       m.season_id,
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
  JOIN from_list fl ON fl.competition_id = m.competition_id
  JOIN core.competition c ON c.id = m.competition_id
  JOIN core.season s ON s.id = m.season_id
 WHERE '01a22601-ab38-70af-9fd9-1429e3ade6ba'
       IN (m.home_team_id, m.away_team_id);

-- 2. Besorolás, hold-lista és ütközés-ellenőrzéssel.
CREATE TEMP TABLE cls ON COMMIT DROP AS
WITH base AS (
    SELECT sc.*,
           CASE WHEN sc.side = 'home' THEN '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1' ELSE sc.home_team_id END AS new_home,
           CASE WHEN sc.side = 'away' THEN '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1' ELSE sc.away_team_id END AS new_away,
           h.ok AS hold_reason
      FROM scope sc
      LEFT JOIN hold_list h ON h.match_id = sc.match_id
),
teams AS (
    SELECT
      (SELECT count(*) FROM core.team
        WHERE id = '01a22601-ab38-70af-9fd9-1429e3ade6ba'
          AND country_id = (SELECT id FROM core.country WHERE code = 'BH')) AS from_ok,
      (SELECT count(*) FROM core.team t JOIN core.entity e ON e.id = t.entity_id
        WHERE t.id = '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1'
          AND t.country_id = (SELECT id FROM core.country WHERE code = 'SA')
          AND e.kind = 'team' AND e.merged_into_id IS NULL) AS to_ok
)
SELECT b.*, t.from_ok, t.to_ok,
       EXISTS (
         SELECT 1 FROM core.match m2
          WHERE m2.id <> b.match_id
            AND m2.competition_id = b.competition_id
            AND m2.season_id = b.season_id
            AND m2.round_label IS NOT DISTINCT FROM b.round_label
            AND m2.home_team_id = b.new_home
            AND m2.away_team_id = b.new_away
            AND m2.kickoff_at = b.kickoff_at
       ) AS kulcs_utkozes,
       EXISTS (
         SELECT 1 FROM core.match m2
          WHERE m2.id <> b.match_id
            AND m2.competition_id = b.competition_id
            AND m2.home_team_id = b.new_home
            AND m2.away_team_id = b.new_away
            AND m2.kickoff_at::date = b.kickoff_at::date
       ) AS napi_utkozes,
       'x'::text AS verdict
  FROM base b CROSS JOIN teams t;

UPDATE cls SET verdict = CASE
    WHEN side = 'none'                                   THEN 'kihagyva: nincs BH oldal'
    WHEN (home_team_id = new_home AND away_team_id = new_away) THEN 'már jó'
    WHEN hold_reason IS NOT NULL                         THEN 'kihagyva: ' || hold_reason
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
       (SELECT count(*) FROM cls WHERE verdict LIKE 'ütközés%') AS utkozes,
       (SELECT count(*) FROM cls WHERE verdict LIKE 'kihagyva%') AS kihagyott,
       (SELECT count(*) FILTER (WHERE side = 'home') FROM cls WHERE verdict = 'javítandó') AS home_oldal,
       (SELECT count(*) FILTER (WHERE side = 'away') FROM cls WHERE verdict = 'javítandó') AS away_oldal;

\echo '== VERSENYENKÉNT (javítandó) =='
SELECT competition, season, count(*) AS meccsek
  FROM cls WHERE verdict = 'javítandó'
 GROUP BY 1, 2 ORDER BY 1, 2;

\echo '== VERSENYENKÉNT (hatókör összesen) =='
SELECT competition, count(*) AS hatokor,
       count(*) FILTER (WHERE verdict = 'javítandó') AS javitando,
       count(*) FILTER (WHERE verdict LIKE 'kihagyva%' OR verdict LIKE 'ütközés%') AS kihagyott
  FROM cls GROUP BY 1 ORDER BY 1;

\echo '== KIHAGYOTT / ÜTKÖZŐ SOROK (elvárt: 2 kihagyott duplikátum, 0 ütközés) =='
SELECT match_id, competition, season, side, verdict
  FROM cls
 WHERE verdict <> 'javítandó' AND verdict <> 'már jó'
 ORDER BY competition, kickoff_at;

\echo '== MINTA (5 meccs) =='
SELECT c.match_id, c.competition, c.season, c.side,
       eh.canonical_name AS most_home, ea.canonical_name AS most_away
  FROM cls c
  JOIN core.entity eh ON eh.id = c.home_team_id
  JOIN core.entity ea ON ea.id = c.away_team_id
 WHERE c.verdict = 'javítandó'
 ORDER BY c.kickoff_at, c.match_id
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
           c.new_away,
           c.competition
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
           'policy', 'al-najma-saudi-repoint-2026-12-15',
           'batch', 'al-najma-saudi-repoint-2026-12-15',
           'reason', 'a szaúdi versenyek (First Division League, Saudi League, Saudi First Division, King''s Cup) Al-Najma sorai a szaúdi Al Najma (Unaizah) klubhoz tartoznak, nem a bahreini Al-Najmához',
           'competition', b.competition,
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
       (SELECT count(*)
          FROM core.match m
          JOIN from_list fl ON fl.competition_id = m.competition_id
         WHERE '01a22601-ab38-70af-9fd9-1429e3ade6ba' IN (m.home_team_id, m.away_team_id)) AS bh_oldal_a_4_versenyben,
       (SELECT count(*)
          FROM core.match m
          JOIN from_list fl ON fl.competition_id = m.competition_id
         WHERE '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1' IN (m.home_team_id, m.away_team_id)) AS sa_oldal_a_4_versenyben,
       (SELECT count(*) FROM ops.audit_event
         WHERE action = 'match_team_repoint'
           AND detail->>'policy' = 'al-najma-saudi-repoint-2026-12-15') AS audit_sor;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif

-- Visszaállítás: scripts/archive/2026-12/rollback-2026-12-15-al-najma-saudi-repoint.sql
