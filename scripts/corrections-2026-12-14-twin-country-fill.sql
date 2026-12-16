-- 2026-12-14 — az 5 névazonos iker XX országának pótlása a merge-őr előtt.
--
-- TERV: docs/superpowers/plans/2026-12-14-twin-merge-5-groups.md
-- Policy: twin-country-fill-2026-12-14
--
-- Csak core.team.country_id (5 sor) + audit; meccshez/entitáshoz nem nyúl.
-- Őrök: team él, entitás nincs merge-ölve, mostani ország XX vagy a cél.
-- Idempotens: második futás 0 UPDATE, 0 audit.

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

CREATE TEMP TABLE target (team_id uuid PRIMARY KEY, name text NOT NULL, old_cc text NOT NULL, new_cc text NOT NULL) ON COMMIT DROP;
INSERT INTO target VALUES
  ('01a1fc05-44b3-7580-8016-c3e2ec1a9cd5', 'Al Ahli Tripoli',       'XX', 'LY'),
  ('01a1fc05-705d-72fb-81c3-936b0006d591', 'La Baule-Le Pouliguen', 'XX', 'FR'),
  ('01a1fc05-33a9-7489-b431-8699a9c69c33', 'Mjällby',               'XX', 'SE'),
  ('01a1fc05-6daf-708d-9d80-da1f50273082', 'Sablé FC',              'XX', 'FR'),
  ('01a1fc05-6e78-7037-87a6-38a8550dcc4e', 'Saint-Pierre Milizac',  'XX', 'FR');

CREATE TEMP TABLE state ON COMMIT DROP AS
SELECT t.team_id, t.name, t.old_cc, t.new_cc,
       tm.id AS found_team, e.merged_into_id,
       coalesce(tc.code, 'NULL') AS now_cc, nc.id AS new_country_id
  FROM target t
  LEFT JOIN core.country nc ON nc.code = t.new_cc
  LEFT JOIN core.team tm ON tm.id = t.team_id
  LEFT JOIN core.entity e ON e.id = tm.entity_id
  LEFT JOIN core.country tc ON tc.id = tm.country_id;

DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT * FROM state LOOP
    IF r.found_team IS NULL THEN RAISE EXCEPTION 'MEGÁLLVA: % nem található', r.name; END IF;
    IF r.merged_into_id IS NOT NULL THEN RAISE EXCEPTION 'MEGÁLLVA: % merge-ölt', r.name; END IF;
    IF r.now_cc NOT IN (r.old_cc, r.new_cc) THEN
      RAISE EXCEPTION 'ÜTKÖZÉS: % országa % (várt % vagy %)', r.name, r.now_cc, r.old_cc, r.new_cc;
    END IF;
    IF r.new_country_id IS NULL THEN RAISE EXCEPTION 'MEGÁLLVA: % ország nem található', r.new_cc; END IF;
  END LOOP;
END $$;

SELECT name, now_cc, new_cc FROM state ORDER BY name;

\if :apply
WITH old AS (
  SELECT tm.id AS team_id, to_jsonb(tm) AS old_row, st.old_cc, st.new_cc, st.new_country_id
    FROM state st JOIN core.team tm ON tm.id = st.team_id
   WHERE st.now_cc = st.old_cc AND st.merged_into_id IS NULL
), upd AS (
  UPDATE core.team tm SET country_id = o.new_country_id
    FROM old o
   WHERE tm.id = o.team_id AND tm.country_id IS DISTINCT FROM o.new_country_id
  RETURNING tm.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction', 'team', u.id,
       jsonb_build_object('policy', 'twin-country-fill-2026-12-14',
                          'from_cc', o.old_cc, 'to_cc', o.new_cc,
                          'reason', 'névazonos iker merge-őr: a XX csak hiányzó ország, a klub valódi ligája a cél-ország',
                          'old_row', o.old_row),
       now()
  FROM upd u JOIN old o ON o.team_id = u.id;
SELECT count(*) AS audit_sor FROM ops.audit_event WHERE detail->>'policy'='twin-country-fill-2026-12-14';
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
