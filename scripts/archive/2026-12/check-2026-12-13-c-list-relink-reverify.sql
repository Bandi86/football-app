-- 2026-12-13 — C-lista relink: a kötelező utólépés (reverify) ellenőrzése.
--
-- Csak olvasás (a végén ROLLBACK). Minden ellenőrzés PASS/FAIL; ha bármelyik
-- FAIL, a script hibával áll meg (exit 1).
--
-- Miért: a relink után a relinkelt meccsek publish_gate sora a régi csapatokkal
-- számolt blokkolót őrizheti (6 relinkelt meccsen FOREIGN blokkoló maradt
-- withheld állapotban). A `footballctl reverify --from D --to D` a tárolt
-- megfigyelésekből újraszámolja a nap meccseit.
--
-- Futtatás:
--   psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--     -f scripts/archive/2026-12/check-2026-12-13-c-list-relink-reverify.sql

\set ON_ERROR_STOP on
\pset pager off
BEGIN;

CREATE TEMP TABLE chk (
    no     int  PRIMARY KEY,
    nev    text NOT NULL,
    vart   text NOT NULL,
    kapott text NOT NULL,
    allapot text NOT NULL DEFAULT 'x'
) ON COMMIT DROP;

CREATE TEMP TABLE relinked ON COMMIT DROP AS
SELECT a.subject_id AS match_id,
       max(a.created_at) AS relink_at
  FROM ops.audit_event a
 WHERE a.action IN ('match_team_relink', 'match_team_relink_rollback')
   AND a.detail->>'policy' = 'c-list-relink-2026-12-13'
 GROUP BY a.subject_id;

-- 1) Minden relinkelt meccsnek van aktuális gate sora (helyi publish_date).
INSERT INTO chk (no, nev, vart, kapott)
SELECT 1, 'relinkelt meccs gate sor nelkul', '0',
       (SELECT count(*)::text
          FROM relinked r
          JOIN core.match m ON m.id = r.match_id
         WHERE NOT EXISTS (
             SELECT 1 FROM ops.publish_gate g
              WHERE g.match_id = m.id
                AND g.publish_date = (m.kickoff_at AT TIME ZONE 'Europe/Budapest')::date
               ));

-- 2) Elavult FOREIGN blokkoló: a gate sor withheld + FOREIGN blokkolót tart,
--    de a szabály a mostani csapat-országokkal nem tüzelne (a verseny országa
--    valódi ország, mindkét csapat országa ismert, és legalább az egyik
--    megegyezik a verseny országával — a szabály akkor sem tüzel, ha mindkét
--    csapat ismeretlen országú). Forrás: verification ForeignTeamsDomestic…
INSERT INTO chk (no, nev, vart, kapott)
SELECT 2, 'relinkelt meccs elavult FOREIGN blokkoloval', '0',
       (SELECT count(*)::text
          FROM relinked r
          JOIN core.match m ON m.id = r.match_id
          JOIN ops.publish_gate g ON g.match_id = m.id
          JOIN core.competition c ON c.id = m.competition_id
          LEFT JOIN core.country cc ON cc.id = c.country_id
          JOIN core.team ht ON ht.id = m.home_team_id
          LEFT JOIN core.country hc ON hc.id = ht.country_id
          JOIN core.team at ON at.id = m.away_team_id
          LEFT JOIN core.country ac ON ac.id = at.country_id
         WHERE g.state = 'withheld'
           AND g.blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb
           AND NOT (
               coalesce(cc.code, '') NOT IN ('', 'INT', 'XX', 'EUR')
               AND coalesce(hc.code, '') NOT IN ('', 'INT', 'XX', 'UNK', 'ZZ', 'EUR')
               AND coalesce(ac.code, '') NOT IN ('', 'INT', 'XX', 'UNK', 'ZZ', 'EUR')
               AND hc.code <> cc.code
               AND ac.code <> cc.code
           ));

-- 3) A relinkelt meccseknek csak a helyi publish_date-re van gate sora.
INSERT INTO chk (no, nev, vart, kapott)
SELECT 3, 'relinkelt meccs gate sora rossz publish_date-tel', '0',
       (SELECT count(*)::text
          FROM relinked r
          JOIN core.match m ON m.id = r.match_id
          JOIN ops.publish_gate g ON g.match_id = m.id
         WHERE g.publish_date <> (m.kickoff_at AT TIME ZONE 'Europe/Budapest')::date);

UPDATE chk SET allapot = CASE WHEN kapott = vart THEN 'PASS' ELSE 'FAIL' END;

\echo '=== C-lista relink: reverify utani ellenorzes ==='
SELECT no, nev, vart, kapott, allapot FROM chk ORDER BY no;

\echo '=== relinkelt meccsek gate allapota (osszesen) ==='
SELECT g.state,
       count(*) AS meccs,
       count(*) FILTER (WHERE g.blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb) AS foreign_blokkoloval
  FROM relinked r
  JOIN ops.publish_gate g ON g.match_id = r.match_id
 GROUP BY 1 ORDER BY 1;

-- Naponkénti withheld állapot az érintett napokra (tájékoztató).
\echo '=== withheld allapot naponta (erintett napok, UTC nap) ==='
WITH moved AS (
    SELECT r.match_id
      FROM relinked r
), days AS (
    SELECT DISTINCT (m.kickoff_at AT TIME ZONE 'UTC')::date AS nap
      FROM moved JOIN core.match m ON m.id = moved.match_id
)
SELECT to_char(d.nap, 'YYYY-MM-DD') AS nap,
       count(g.id) AS meccs,
       count(*) FILTER (WHERE g.state = 'withheld') AS withheld,
       count(*) FILTER (WHERE g.state = 'provisional_publish') AS provisional,
       count(*) FILTER (WHERE g.state = 'verified_publish') AS verified
  FROM days d
  LEFT JOIN core.match m ON (m.kickoff_at AT TIME ZONE 'UTC')::date = d.nap
  LEFT JOIN ops.publish_gate g ON g.match_id = m.id
 GROUP BY d.nap
 ORDER BY d.nap;

DO $$
DECLARE hibak text;
BEGIN
  SELECT string_agg(no || ') ' || nev || ' (várt: ' || vart || ', kapott: ' || kapott || ')', '; ')
    INTO hibak
    FROM chk WHERE allapot = 'FAIL';
  IF hibak IS NOT NULL THEN
    RAISE EXCEPTION 'ELLENŐRZÉS BUKOTT: %', hibak;
  END IF;
END $$;

\echo 'MINDEN ELLENŐRZÉS PASS'
ROLLBACK;
