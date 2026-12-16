-- 2026-12-15 — A 2 CAF Champions League meccs átírása a Police United [TH]
-- entitásról a Kenya Police [KE] entitásra.
--
-- TERV / BIZONYÍTÉK
--   docs/superpowers/plans/2026-12-15-open-decisions-closeout.md
--   - 2025-10-17: Police United – Al Hilal Omdurman 0–1;
--     2025-10-24: Al Hilal Omdurman – Police United 1–3 (CAF CL selejtező).
--   - A valódi klub a kenyai Kenya Police FC (Nairobi); forrás: CAF,
--     Wikipedia 2025–26 CAF Champions League qualifying, Transfermarkt.
--   - A cél-entitás: Kenya Police (01a1fa06-71ae-7144-841d-e027ab419ada, KE).
--     (A Police FC / AX15Kdd9 entitást a wrapper merge-eli bele.)
--
-- HATÓKÖR
--   core.match home_team_id / away_team_id (2 sor) + ops.audit_event
--   (action='match_team_relink', old_row másolattal,
--   policy='kenya-police-caf-2026-12-15').
--   Nem nyúl csapathoz, entitáshoz, versenyhez, eredményhez, kapu-hoz.
--
-- ŐRÖK
--   - a 2 meccs a CAF Champions League versenyben van (verseny-ország XX);
--   - az egyik oldal a Police United [TH] csapat, a másik az Al Hilal Omdurman;
--   - a cél-csapat Kenya Police [KE], létezik;
--   - ha már mindkét oldal a cél-csapaton van: nincs teendő (idempotens).
--
-- GATE-HATÁS
--   Nincs (a verseny országa XX, semleges), de az utólépésként a 2 napra
--   footballctl reverify javasolt.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-15-kenya-police-caf-relink.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-15-kenya-police-caf-relink.sql
--
-- VISSZAÁLLÁS
--   scripts/archive/2026-12/corrections-2026-12-15-kenya-police-caf-relink-rollback.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE cfg ON COMMIT DROP AS
SELECT '01a24b7b-7449-73e0-929a-b51afb82bff5'::uuid AS from_team,
       '01a1fa06-71ae-7144-841d-e027ab419ada'::uuid AS to_team,
       '01a255d7-2788-76b8-9139-5434047c43a3'::uuid AS opponent_team;

CREATE TEMP TABLE targets (match_id uuid PRIMARY KEY) ON COMMIT DROP;
INSERT INTO targets VALUES
  ('01a255d7-8b5f-73e0-a7b0-2ca1dd4020b8'),
  ('01a255d7-8cc9-749f-8488-67fe7a5162c7');

DO $$
DECLARE
    r record;
    n bigint;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM core.team t JOIN core.country c ON c.id = t.country_id
                    WHERE t.id = '01a1fa06-71ae-7144-841d-e027ab419ada' AND c.code = 'KE') THEN
        RAISE EXCEPTION 'MEGÁLLVA: a Kenya Police [KE] csapat nem található';
    END IF;
    FOR r IN
        SELECT t.match_id, m.id AS mid, m.competition_id, m.home_team_id, m.away_team_id,
               c.name AS comp, coalesce(cc.code, 'NULL') AS comp_cc
          FROM targets t
          LEFT JOIN core.match m ON m.id = t.match_id
          LEFT JOIN core.competition c ON c.id = m.competition_id
          LEFT JOIN core.country cc ON cc.id = c.country_id
    LOOP
        IF r.mid IS NULL THEN
            RAISE EXCEPTION 'MEGÁLLVA: a meccs nem található (%)', r.match_id;
        END IF;
        IF r.comp <> 'CAF Champions League' THEN
            RAISE EXCEPTION 'MEGÁLLVA: a verseny CAF Champions League kell (%), most %', r.match_id, r.comp;
        END IF;
        IF r.comp_cc <> 'XX' THEN
            RAISE EXCEPTION 'MEGÁLLVA: a verseny országa XX kell (%), most %', r.match_id, r.comp_cc;
        END IF;
        IF r.home_team_id NOT IN ('01a24b7b-7449-73e0-929a-b51afb82bff5',
                                  '01a255d7-2788-76b8-9139-5434047c43a3',
                                  '01a1fa06-71ae-7144-841d-e027ab419ada')
           OR r.away_team_id NOT IN ('01a24b7b-7449-73e0-929a-b51afb82bff5',
                                     '01a255d7-2788-76b8-9139-5434047c43a3',
                                     '01a1fa06-71ae-7144-841d-e027ab419ada') THEN
            RAISE EXCEPTION 'MEGÁLLVA: váratlan csapat a meccsen (%)', r.match_id;
        END IF;
    END LOOP;
    SELECT count(*) INTO n
      FROM targets t
      JOIN core.match m ON m.id = t.match_id
     WHERE '01a24b7b-7449-73e0-929a-b51afb82bff5' NOT IN (m.home_team_id, m.away_team_id)
       AND '01a1fa06-71ae-7144-841d-e027ab419ada' IN (m.home_team_id, m.away_team_id);
    IF n = 2 THEN
        RAISE NOTICE 'mindkét meccs már a Kenya Police csapaton van (nincs teendő)';
    END IF;
END $$;

\echo '--- 0. jelenlegi állapot (elvárt: 2 meccs, Police United [TH] oldal) ---'
SELECT m.id, to_char(m.kickoff_at, 'YYYY-MM-DD HH24:MI') AS nap,
       ht.name AS home, ht.id AS h_team, at.name AS away, at.id AS a_team,
       coalesce(g.state, 'nincs gate') AS gate
  FROM targets t
  JOIN core.match m ON m.id = t.match_id
  JOIN core.team ht ON ht.id = m.home_team_id
  JOIN core.team at ON at.id = m.away_team_id
  LEFT JOIN ops.publish_gate g ON g.match_id = m.id
 ORDER BY m.kickoff_at;

WITH old AS (
    SELECT m.id, to_jsonb(m) AS old_row
      FROM core.match m
      JOIN targets t ON t.match_id = m.id
     WHERE '01a24b7b-7449-73e0-929a-b51afb82bff5' IN (m.home_team_id, m.away_team_id)
), upd AS (
    UPDATE core.match m
       SET home_team_id = CASE WHEN m.home_team_id = '01a24b7b-7449-73e0-929a-b51afb82bff5'
                               THEN '01a1fa06-71ae-7144-841d-e027ab419ada' ELSE m.home_team_id END,
           away_team_id = CASE WHEN m.away_team_id = '01a24b7b-7449-73e0-929a-b51afb82bff5'
                               THEN '01a1fa06-71ae-7144-841d-e027ab419ada' ELSE m.away_team_id END,
           updated_at = now()
      FROM old o
     WHERE m.id = o.id
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', u.id,
       jsonb_build_object('policy', 'kenya-police-caf-2026-12-15',
                          'from_team_id', '01a24b7b-7449-73e0-929a-b51afb82bff5',
                          'to_team_id', '01a1fa06-71ae-7144-841d-e027ab419ada',
                          'reason', '2025/26 CAF CL selejtező: Kenya Police FC – Al Hilal Omdurman; forrás: CAF, Wikipedia',
                          'old_row', o.old_row),
       now()
  FROM upd u
  JOIN old o ON o.id = u.id;

\echo '--- utóellenőrzés: a 2 meccs oldalai (elvárt: Kenya Police) ---'
SELECT m.id, ht.name AS home, at.name AS away
  FROM targets t
  JOIN core.match m ON m.id = t.match_id
  JOIN core.team ht ON ht.id = m.home_team_id
  JOIN core.team at ON at.id = m.away_team_id
 ORDER BY m.kickoff_at;

\echo '--- audit a policy-ra ---'
SELECT action, count(*) AS sorok
  FROM ops.audit_event
 WHERE detail->>'policy' = 'kenya-police-caf-2026-12-15'
 GROUP BY action ORDER BY 1;

\echo '--- UTÓLÉPÉS: footballctl reverify a 2 napra ---'
SELECT DISTINCT 'footballctl reverify --from ' ||
       to_char((m.kickoff_at AT TIME ZONE 'UTC')::date, 'YYYY-MM-DD') ||
       ' --to ' || to_char((m.kickoff_at AT TIME ZONE 'UTC')::date, 'YYYY-MM-DD') AS parancs
  FROM targets t JOIN core.match m ON m.id = t.match_id
 ORDER BY 1;

\if :apply
\echo 'APPLY: COMMIT'
COMMIT;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
ROLLBACK;
\endif
