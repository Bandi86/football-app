-- 2026-12-13 — C-lista meccs-átírás: APPLY UTÁNI ellenőrzés.
--
-- Csak olvasás. Minden ellenőrzés PASS/FAIL eredményt ad; ha bármelyik FAIL,
-- a script hibával áll meg (exit 1), hogy a lépés ne legyen „csendben zöld”.
--
-- Sorrend apply után:
--   1) psql -f scripts/corrections-…-c-list-…       (ír, ha jóváhagyva)
--   2) footballctl reverify --from <nap> --to <nap>   (6 napra)
--   3) psql -f scripts/archive/2026-12/verify-2026-12-13-c-list-match-rewrite.sql  (ez a fájl)
--
-- Futtatás:
--   psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--     -f scripts/archive/2026-12/verify-2026-12-13-c-list-match-rewrite.sql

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

-- A tervben szereplő 6 meccs.
CREATE TEMP TABLE targets (match_id uuid PRIMARY KEY) ON COMMIT DROP;
INSERT INTO targets VALUES
  ('01a2644b-5e27-764f-a535-1b305b3e3a38'),
  ('01a2644b-9758-7188-9cdb-a5e78efe936a'),
  ('01a2644c-8da3-74c1-951f-56f64416b471'),
  ('01a2644c-d462-705e-a1fd-52790cf63e25'),
  ('01a26452-4eb1-74c2-a866-704cca22e6be'),
  ('01a26452-76c5-76ac-81b0-3561a1adcd36');

-- 1) Audit: 1 országjavítás + 6 meccs-átírás = 7 sor.
INSERT INTO chk (no, nev, vart, kapott)
SELECT 1, 'audit sorok (policy=c-list-match-rewrite-2026-12-13)', '7',
       (SELECT count(*)::text FROM ops.audit_event
         WHERE detail->>'policy' = 'c-list-match-rewrite-2026-12-13');

-- 2) Audit bontás: 6 match_team_repoint + 1 team_country_correction.
INSERT INTO chk (no, nev, vart, kapott)
SELECT 2, 'audit: match_team_repoint / team_country_correction', '6 / 1',
       (SELECT count(*) FILTER (WHERE action = 'match_team_repoint')::text
               || ' / ' ||
               count(*) FILTER (WHERE action = 'team_country_correction')::text
          FROM ops.audit_event
         WHERE detail->>'policy' = 'c-list-match-rewrite-2026-12-13');

-- 3) A 6 meccsen nincs többé Al-Najma (BH) oldal.
INSERT INTO chk (no, nev, vart, kapott)
SELECT 3, 'meccs Al-Najma (BH) oldallal', '0',
       (SELECT count(*)::text
          FROM core.match m
         WHERE m.id IN (SELECT match_id FROM targets)
           AND '01a22601-ab38-70af-9fd9-1429e3ade6ba' IN (m.home_team_id, m.away_team_id));

-- 4) A 6 meccs mindkét oldala a helyes entitáson van.
INSERT INTO chk (no, nev, vart, kapott)
SELECT 4, 'meccs a helyes csapatokkal (Al Najma SA / Al Ansar SA / Al Taraji)', '6',
       (SELECT count(*)::text
          FROM core.match m
         WHERE m.id IN (SELECT match_id FROM targets)
           AND m.home_team_id IN ('01a1fc04-fc3b-7395-a9b9-d1b699c38ec1',
                                  '01a1fdc9-30f8-7029-8e76-263a538d9501',
                                  '01a2644a-380f-757c-93a9-7f94c68b5ac8')
           AND m.away_team_id IN ('01a1fc04-fc3b-7395-a9b9-d1b699c38ec1',
                                  '01a1fdc9-30f8-7029-8e76-263a538d9501',
                                  '01a2644a-380f-757c-93a9-7f94c68b5ac8'));

-- 5) Egyik meccs sincs withheld + FOREIGN blokkolóval.
INSERT INTO chk (no, nev, vart, kapott)
SELECT 5, 'withheld + FOREIGN blokkolo a 6 meccsen', '0',
       (SELECT count(*)::text
          FROM ops.publish_gate g
         WHERE g.match_id IN (SELECT match_id FROM targets)
           AND g.state = 'withheld'
           AND g.blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb);

-- 6) Minden meccsnek pontosan egy aktuális gate-sora van (reverify után).
INSERT INTO chk (no, nev, vart, kapott)
SELECT 6, 'gate sorok a 6 meccsre (meccsenkent 1)', '6',
       (SELECT count(*)::text FROM ops.publish_gate
         WHERE match_id IN (SELECT match_id FROM targets));

-- 7) Összes withheld + FOREIGN blokkoló: 90 -> 84.
INSERT INTO chk (no, nev, vart, kapott)
SELECT 7, 'withheld + FOREIGN blokkolo (osszes meccs)', '84',
       (SELECT count(*)::text FROM ops.publish_gate
         WHERE state = 'withheld'
           AND blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb);

-- 8) Al Taraji csapat-orszaga SA.
INSERT INTO chk (no, nev, vart, kapott)
SELECT 8, 'Al Taraji csapat orszaga', 'SA',
       (SELECT coalesce(c.code,'NULL')
          FROM core.team t LEFT JOIN core.country c ON c.id = t.country_id
         WHERE t.entity_id = '01a2644a-380f-757c-93a9-7f94c68b5ac8');

UPDATE chk SET allapot = CASE WHEN kapott = vart THEN 'PASS' ELSE 'FAIL' END;

\echo '=== C-lista meccs-atiras: apply utani ellenorzes ==='
SELECT no, nev, vart AS vart, kapott, allapot FROM chk ORDER BY no;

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
