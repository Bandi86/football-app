-- 2026-12-15 — USL Championship: 4 amerikai klub csapat-országának javítása
-- (GB/FI/JM/EE → US).
--
-- TERV: docs/superpowers/plans/2026-12-15-usl-championship-23-plan.md
-- MÉRÉS: scripts/archive/2026-12/check-2026-12-15-usl-championship-foreign.sql
--
-- HATÓKÖR
--   core.team.country_id (4 sor) + ops.audit_event (action='team_country_correction',
--   old_row másolattal, policy='usl-championship-country-2026-12-15').
--   Nem nyúl meccshez, versenyhez, szezonhoz, entitáshoz, névhez, refhez.
--
-- BIZONYÍTÉK
--   A 4 klub mind a 875 meccse US versenyben van (USL Championship stb.):
--     Penn             245 meccs, mind US; forrás: USL Championship (Harrisburg, PA)
--     Rio Grande Valley 253 meccs, mind US; forrás: USL Championship (Edinburg, TX)
--     Reno 1868         126 meccs, mind US; forrás: USL Championship (Reno, NV)
--     Birmingham Legion 251 meccs, mind US; forrás: USL Championship (Birmingham, AL)
--   A javítás 29 FOREIGN blokkolt meccsből 22-t old fel (mind USL Championship);
--   86 → 64 FOREIGN marad. A maradó 1 USL-meccs (Vancouver Whitecaps II –
--   Toronto II, 2015-04-19) valódi cross-border (CA–CA), szabály-módosítás kell.
--
-- ŐRÖK
--   a csapat él, az entitás nincs merge-ölve, a mostani ország a régi vagy US
--   (más ország: ÜTKÖZÉS, nincs írás).
--
-- IDEMPOTENCIA
--   Csak old_cc → US irányban ír. Második futás: 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-15-usl-championship-country-fix.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-15-usl-championship-country-fix.sql
--
-- KÖTELEZŐ UTÓLÉPÉS (apply után)
--   A gate sorok a régi országokkal számolt blokkolót tartják, ezért a fenti
--   22 napra (UTC) footballctl reverify kell. A wrapper ezt automatikusan
--   elvégzi: scripts/archive/2026-12/run-2026-12-15-usl-championship-country-fix.sh --apply
--
-- VISSZAÁLLÁS
--   scripts/archive/2026-12/corrections-2026-12-15-usl-championship-country-fix-rollback.sql
--   (rollback után ugyanaz a reverify kell a 22 napra)

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE target (
    team_id uuid PRIMARY KEY,
    name    text NOT NULL,
    old_cc  text NOT NULL,
    new_cc  text NOT NULL
) ON COMMIT DROP;

INSERT INTO target VALUES
  ('01a2509f-1e19-72bf-8aaf-f4a0cbc02335', 'Penn', 'GB', 'US'),
  ('01a2509f-1a76-7010-a8aa-114a0268e3fd', 'Rio Grande Valley', 'FI', 'US'),
  ('01a2509f-3b7d-7139-bc19-d9e1e4d2f966', 'Reno 1868', 'JM', 'US'),
  ('01a2509f-44bd-72ae-a034-197886d62c6c', 'Birmingham Legion', 'EE', 'US');

CREATE TEMP TABLE state ON COMMIT DROP AS
SELECT t.team_id, t.name, t.old_cc, t.new_cc,
       tm.id AS found_team, tm.entity_id, e.merged_into_id,
       tm.country_id AS now_country_id, coalesce(tc.code, 'NULL') AS now_cc,
       nc.id AS new_country_id
  FROM target t
  LEFT JOIN core.country nc ON nc.code = t.new_cc
  LEFT JOIN core.team tm ON tm.id = t.team_id
  LEFT JOIN core.entity e ON e.id = tm.entity_id
  LEFT JOIN core.country tc ON tc.id = tm.country_id;

-- 1. Őrök.
DO $$
DECLARE
    r record;
    n bigint;
    mar_jó bigint;
BEGIN
    IF (SELECT count(*) FROM core.country WHERE code = 'US') <> 1 THEN
        RAISE EXCEPTION 'MEGÁLLVA: a US ország nem egyértelmű';
    END IF;
    FOR r IN SELECT * FROM state LOOP
        IF r.found_team IS NULL THEN
            RAISE EXCEPTION 'MEGÁLLVA: % csapat nem található', r.name;
        END IF;
        IF r.merged_into_id IS NOT NULL THEN
            RAISE EXCEPTION 'MEGÁLLVA: % entitás merge-ölt', r.name;
        END IF;
        IF r.now_cc NOT IN (r.old_cc, r.new_cc) THEN
            RAISE EXCEPTION 'ÜTKÖZÉS: % országa % (várt % vagy %)', r.name, r.now_cc, r.old_cc, r.new_cc;
        END IF;
        IF r.new_country_id IS NULL THEN
            RAISE EXCEPTION 'MEGÁLLVA: a US ország-id nem található';
        END IF;
    END LOOP;
    SELECT count(*) INTO mar_jó FROM state WHERE now_cc = new_cc;
    RAISE NOTICE 'már jó (kihagyva): %, javítandó: %', mar_jó, (SELECT count(*) FROM state) - mar_jó;
END $$;

-- 2. Bizonyíték: a 4 csapat meccsei verseny-ország szerint.
\echo '--- bizonyíték: a 4 csapat meccsei verseny-ország szerint ---'
SELECT st.name, coalesce(cc.code, 'NULL') AS comp_cc, count(*) AS meccsek
  FROM state st
  JOIN core.match m ON st.team_id IN (m.home_team_id, m.away_team_id)
  JOIN core.competition c ON c.id = m.competition_id
  LEFT JOIN core.country cc ON cc.id = c.country_id
 GROUP BY 1, 2
 ORDER BY 1, 3 DESC;

-- 3. Az érintett (FOREIGN blokkolt) meccsek a javítás előtt.
CREATE TEMP TABLE affected ON COMMIT DROP AS
SELECT DISTINCT m.id AS match_id, m.kickoff_at
  FROM core.match m
  JOIN ops.publish_gate g ON g.match_id = m.id
 WHERE EXISTS (SELECT 1 FROM state st WHERE st.team_id IN (m.home_team_id, m.away_team_id))
   AND g.state = 'withheld'
   AND g.blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb;

\echo '--- javítandó entitások (jelenlegi ország -> US) ---'
SELECT st.name, st.now_cc, st.new_cc, st.team_id
  FROM state st
 ORDER BY st.name;

\echo '--- érintett FOREIGN meccsek (a gate a reverify után frissül) ---'
SELECT count(*) AS erintett_meccs,
       count(DISTINCT (kickoff_at AT TIME ZONE 'UTC')::date) AS utc_nap
  FROM affected;

-- 4. UPDATE + audit (csak a régi országról induló sorok).
WITH old AS (
    SELECT tm.id AS team_id, to_jsonb(tm) AS old_row,
           st.old_cc, st.new_cc, st.new_country_id
      FROM state st
      JOIN core.team tm ON tm.id = st.team_id
     WHERE st.now_cc = st.old_cc
       AND st.merged_into_id IS NULL
), upd AS (
    UPDATE core.team tm
       SET country_id = o.new_country_id
      FROM old o
     WHERE tm.id = o.team_id
       AND tm.country_id IS DISTINCT FROM o.new_country_id
    RETURNING tm.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction', 'team', u.id,
       jsonb_build_object('policy', 'usl-championship-country-2026-12-15',
                          'from_cc', o.old_cc, 'to_cc', o.new_cc,
                          'reason', 'USL Championship [US]: amerikai klub; forrás: USL Championship, Wikipedia',
                          'reverify_match_ids',
                          (SELECT coalesce(jsonb_agg(a.match_id ORDER BY a.match_id), '[]'::jsonb) FROM affected a),
                          'old_row', o.old_row),
       now()
  FROM upd u
  JOIN old o ON o.team_id = u.id;

-- 5. Utóellenőrzés (a tranzakció állapota).
\echo '--- utóellenőrzés: a 4 csapat országa (elvárt: US) ---'
SELECT st.name, coalesce(c.code, 'NULL') AS cc
  FROM state st
  JOIN core.team tm ON tm.id = st.team_id
  LEFT JOIN core.country c ON c.id = tm.country_id
 ORDER BY 1;

\echo '--- a 4 csapat FOREIGN blokkolt meccsei most (reverify előtt: 22 várható) ---'
SELECT count(DISTINCT g.match_id) AS foreign_meccs
  FROM core.match m
  JOIN ops.publish_gate g ON g.match_id = m.id
 WHERE EXISTS (SELECT 1 FROM state st WHERE st.team_id IN (m.home_team_id, m.away_team_id))
   AND g.state = 'withheld'
   AND g.blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb;

-- 6. Kötelező utólépés: az érintett napok (UTC) listája.
\echo '--- 6. KÖTELEZŐ UTÓLÉPÉS: footballctl reverify az érintett napokra ---'
SELECT 'footballctl reverify --from ' || nap || ' --to ' || nap AS parancs
  FROM (SELECT DISTINCT to_char((kickoff_at AT TIME ZONE 'UTC')::date, 'YYYY-MM-DD') AS nap
          FROM affected) d
 ORDER BY nap;
\echo '--- vagy egy lépésben: scripts/archive/2026-12/run-2026-12-15-usl-championship-country-fix.sh --apply ---'

\if :apply
\echo 'APPLY: COMMIT'
COMMIT;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
ROLLBACK;
\endif
