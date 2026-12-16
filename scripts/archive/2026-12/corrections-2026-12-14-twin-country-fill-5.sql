-- 2026-12-14 — Az 5 soros iker ország-pótlás (a 2026-12-14-es terv A. pontja).
--
-- TERV: docs/superpowers/plans/2026-12-14-twin-merge-5-groups.md, A. pont
-- Policy: twin-country-fill-2026-12-14
--
-- 5 sor (XX → LY/FR/SE): core.team.country_id + ops.audit_event
-- (action team_country_correction, old_row). Meccshez, entitáshoz, névhez,
-- refhez nem nyúl.
--
-- ÁLLAPOTOK (soronként):
--   már jó                      — az élő team országa már a cél
--   javítandó                   — élő team, mostani ország XX → UPDATE + audit
--   már jó (merge-ölt, …)       — a team-sor már nincs meg (az entitást
--                                  beolvasztották), a túlélő országa a cél,
--                                  és az audit is megvan → nincs teendő
--   HIBA: …                     — bármi más (ütközés, hiányzó ország/team)
--                                  → a script megáll, nincs írás
--
-- Idempotens: második futás 0 UPDATE, 0 új audit. A merge-ölt áldozatokat is
-- kezeli (a terv A. pontja a merge ELŐTT futtatta volna; utána is lefuttatható).
--
-- FUTTATÁS
--   Dry-run (alapértelmezett, csak SELECT, a végén ROLLBACK):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--       -f scripts/archive/2026-12/corrections-2026-12-14-twin-country-fill-5.sql
--   Élesítés (egy tranzakció, jóváhagyás után):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--       -f scripts/archive/2026-12/corrections-2026-12-14-twin-country-fill-5.sql
--
-- VISSZAÁLLÁS
--   scripts/archive/2026-12/rollback-2026-12-14-twin-country-fill-5.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

-- 1. A terv A. pontjának 5 sora (entitás-id = team-id ezeknél a soroknál).
CREATE TEMP TABLE target (
    entity_id uuid PRIMARY KEY,
    team_id   uuid NOT NULL,
    name      text NOT NULL,
    old_cc    text NOT NULL,
    new_cc    text NOT NULL
) ON COMMIT DROP;

INSERT INTO target (entity_id, team_id, name, old_cc, new_cc) VALUES
    ('01a1fc05-44b3-7580-8016-c3e2ec1a9cd5', '01a1fc05-44b3-7580-8016-c3e2ec1a9cd5', 'Al Ahli Tripoli',       'XX', 'LY'),
    ('01a1fc05-705d-72fb-81c3-936b0006d591', '01a1fc05-705d-72fb-81c3-936b0006d591', 'La Baule-Le Pouliguen', 'XX', 'FR'),
    ('01a1fc05-33a9-7489-b431-8699a9c69c33', '01a1fc05-33a9-7489-b431-8699a9c69c33', 'Mjällby',               'XX', 'SE'),
    ('01a1fc05-6daf-708d-9d80-da1f50273082', '01a1fc05-6daf-708d-9d80-da1f50273082', 'Sablé FC',              'XX', 'FR'),
    ('01a1fc05-6e78-7037-87a6-38a8550dcc4e', '01a1fc05-6e78-7037-87a6-38a8550dcc4e', 'Saint-Pierre Milizac',  'XX', 'FR');

-- 2. Besorolás.
CREATE TEMP TABLE state ON COMMIT DROP AS
SELECT t.entity_id, t.team_id, t.name, t.old_cc, t.new_cc,
       e.id                                   AS found_entity,
       e.canonical_name,
       e.merged_into_id,
       tm.id                                  AS found_team,
       coalesce(tc.code, 'nincs team')        AS now_cc,
       nc.id                                  AS new_country_id,
       coalesce(sc.code, 'nincs team')        AS survivor_cc,
       EXISTS (SELECT 1 FROM ops.audit_event a
                WHERE a.action = 'team_country_correction'
                  AND a.subject_id = t.team_id
                  AND a.detail->>'policy' = 'twin-country-fill-2026-12-14'
                  AND a.detail->>'to_cc' = t.new_cc) AS audit_van,
       'x'::text                              AS status
  FROM target t
  LEFT JOIN core.entity e  ON e.id = t.entity_id
  LEFT JOIN core.team tm   ON tm.id = t.team_id AND tm.entity_id = t.entity_id
  LEFT JOIN core.country tc ON tc.id = tm.country_id
  LEFT JOIN core.country nc ON nc.code = t.new_cc
  LEFT JOIN core.team st   ON st.entity_id = e.merged_into_id
  LEFT JOIN core.country sc ON sc.id = st.country_id;

UPDATE state SET status = CASE
    WHEN found_entity IS NULL OR canonical_name IS DISTINCT FROM name
        THEN 'HIBA: az entitás vagy a név eltér a tervtől'
    WHEN new_country_id IS NULL
        THEN 'HIBA: a célország (' || new_cc || ') nincs a core.country-ban'
    WHEN found_team IS NOT NULL AND now_cc = new_cc THEN 'már jó'
    WHEN found_team IS NOT NULL AND now_cc = old_cc THEN 'javítandó'
    WHEN found_team IS NOT NULL THEN 'HIBA: ütközés, mostani ország ' || now_cc
    WHEN merged_into_id IS NOT NULL AND survivor_cc = new_cc AND audit_van
        THEN 'már jó (merge-ölt; a túlélő országa rendben, az audit megvan)'
    WHEN merged_into_id IS NOT NULL AND survivor_cc = new_cc
        THEN 'HIBA: merge-ölt, a túlélő országa rendben, de nincs audit'
    WHEN merged_into_id IS NOT NULL
        THEN 'HIBA: merge-ölt, de a túlélő országa ' || survivor_cc
    ELSE 'HIBA: nincs team-sor'
END;

DO $$
DECLARE
    bad record;
BEGIN
    FOR bad IN SELECT name, status FROM state WHERE status LIKE 'HIBA%' LOOP
        RAISE EXCEPTION 'MEGÁLLVA: % — %', bad.name, bad.status;
    END LOOP;
END $$;

-- 3. Soronkénti kép és összegzés.
SELECT name, old_cc, new_cc, now_cc, status
  FROM state
 ORDER BY name;

SELECT count(*)                                                        AS sorok,
       count(*) FILTER (WHERE status = 'javítandó')                    AS to_fix,
       count(*) FILTER (WHERE status = 'már jó')                       AS mar_jo,
       count(*) FILTER (WHERE status LIKE 'már jó (merge-ölt%')        AS mar_jo_mergelt,
       count(*) FILTER (WHERE status LIKE 'HIBA%')                     AS hiba
  FROM state;

-- 4. Élesítés: csak `-v apply=true` esetén. Egy tranzakció, soronként zárolva.
\if :apply
WITH old AS (
    SELECT s.team_id, s.entity_id, s.name, s.old_cc, s.new_cc, s.new_country_id,
           to_jsonb(tm) AS old_row
      FROM state s
      JOIN core.team tm ON tm.id = s.team_id
     WHERE s.status = 'javítandó'
       FOR UPDATE OF tm
),
upd AS (
    UPDATE core.team tm
       SET country_id = o.new_country_id
      FROM old o
     WHERE tm.id = o.team_id
       AND tm.country_id IS DISTINCT FROM o.new_country_id
    RETURNING tm.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction', 'team', u.id,
       jsonb_build_object(
           'policy', 'twin-country-fill-2026-12-14',
           'source', 'plan-2026-12-14-A',
           'entity_id', o.entity_id,
           'name', o.name,
           'from_cc', o.old_cc,
           'to_cc', o.new_cc,
           'reason', 'névazonos iker merge-őr: a XX csak hiányzó ország; a klub valódi ligája a cél-ország (2026-12-14-es terv A. pont)',
           'old_row', o.old_row),
       now()
  FROM upd u
  JOIN old o ON o.team_id = u.id;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

-- 5. Utóellenőrzés (apply után érdemi): soronként a végleges ország.
SELECT s.name, s.new_cc,
       coalesce(vc.code, 'nincs team') AS vegleges_cc,
       (s.found_team IS NOT NULL)      AS team_el,
       (s.status = 'javítandó')        AS most_fix
  FROM state s
  LEFT JOIN core.team vt   ON vt.id = s.team_id
  LEFT JOIN core.country vc ON vc.id = vt.country_id
  LEFT JOIN core.team st   ON st.entity_id = s.merged_into_id
  LEFT JOIN core.country sc ON sc.id = st.country_id
 ORDER BY s.name;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
