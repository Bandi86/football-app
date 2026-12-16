-- 2026-12-15 — FOREIGN-blokkolt withheld meccsek B csoportja (rossz csapat-országkód).
--
-- TERV: docs/superpowers/plans/2026-12-15-foreign-withheld-82-plan.md (B csoport)
--       docs/decisions/2026-12-14-cross-border-team-country-audit.md (B3 lista)
-- Policy: foreign-withheld-team-country-2026-12-15
--
-- 12 entitás valódi országkódja (auditált lista) + a taiwani TAI→TW kódpótlás
-- (a core.country TAI sor hibás kódja; a helyes TW).
-- Csak core.team.country_id + audit; meccshez/entitáshoz nem nyúl.
-- Őrök: team él, entitás nincs merge-ölve, mostani ország a régi vagy a cél.
-- Idempotens: második futás 0 UPDATE, 0 audit.

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

CREATE TEMP TABLE target (team_id uuid PRIMARY KEY, name text NOT NULL, old_cc text NOT NULL, new_cc text NOT NULL) ON COMMIT DROP;
INSERT INTO target VALUES
  -- B1: amerikai klubok rossz országkóddal (US)
  ('01a255a5-8220-76bd-857a-de2478527dac', 'San Francisco Deltas', 'PA', 'US'),
  ('01a255a5-6864-755f-9e27-2cbaa774c155', 'Capo',                 'IT', 'US'),
  ('01a255a5-b1f9-7527-9e49-9ee5862d0fac', 'Savannah Clovers',     'JM', 'US'),
  -- B3: egyedi esetek
  ('01a264a3-3c81-7724-b93f-5da2bf5fce96', 'Islanders',            'GU', 'VG'),
  ('01a264a3-3a9d-7791-8d2a-509c1c2d8bdb', 'Old Madrid',           'ES', 'VG'),
  ('01a264a3-3d5d-7750-9524-dd878682f218', 'Panthers',             'AU', 'VG'),
  ('01a25a37-5c26-7355-b92a-18b6fc2611a6', 'FAS',                  'TR', 'SV'),
  ('01a2649c-d6d2-7746-b9d1-5ddc531ed58f', 'Municipal Limeño',     'GT', 'SV'),
  ('01a26486-b554-72dd-a0dd-f42e88a3807a', 'Hard Rock',            'AT', 'GD'),
  ('01a26486-b232-76ca-bcb8-3da82f47cb2f', 'SAB Spartans',         'GB-SCT', 'GD'),
  ('01a26470-3445-71f0-8781-df5afc31eb17', 'Al Wahda Aden',        'AE', 'YE'),
  ('01a26470-3529-777c-bf7f-98235a95e6e9', 'Al Wahda San''a',      'AE', 'YE'),
  -- TAI → TW: a tajvani bajnokság csapatai hibás TAI kóddal kerültek be
  ('01a201f5-81c7-7029-94ae-0b17b01384ca', 'Hang Yuan',            'TAI', 'TW'),
  ('01a201f5-7b86-7529-8bb9-f9a9c7a8629a', 'Kaohsiung Attackers',  'TAI', 'TW'),
  ('01a201f5-80bf-7230-b074-8f2ee6fbd803', 'Tainan City',          'TAI', 'TW'),
  ('01a201f5-7c7e-7405-b4eb-9308a0a0095b', 'Taipower',             'TAI', 'TW'),
  ('01a201f5-7967-7058-975e-d36f508619a6', 'AC Taipei',            'TAI', 'TW'),
  ('01a201f5-82bc-74d2-958f-437d12e8637d', 'Taichung Futuro',      'TAI', 'TW'),
  ('01a201f5-7a6f-72e4-a941-7fd2bc4bb309', 'Taichung Rock',        'TAI', 'TW'),
  ('01a201f5-7ddb-728b-b671-f23de40108a5', 'Taipei City Tatung',   'TAI', 'TW');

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

SELECT name, now_cc, new_cc FROM state ORDER BY new_cc, name;

CREATE TEMP TABLE affected ON COMMIT DROP AS
SELECT DISTINCT m.id AS match_id, m.kickoff_at
  FROM core.match m
 WHERE EXISTS (SELECT 1 FROM state st WHERE st.team_id IN (m.home_team_id, m.away_team_id));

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
       jsonb_build_object('policy', 'foreign-withheld-team-country-2026-12-15',
                          'from_cc', o.old_cc, 'to_cc', o.new_cc,
                          'reason', 'rossz csapat-országkód: a klub valódi hazája / TAI→TW kódpótlás',
                          'reverify_match_ids',
                          (SELECT coalesce(jsonb_agg(a.match_id ORDER BY a.match_id), '[]'::jsonb) FROM affected a),
                          'old_row', o.old_row),
       now()
  FROM upd u JOIN old o ON o.team_id = u.id;

SELECT count(*) AS audit_sor FROM ops.audit_event
 WHERE detail->>'policy' = 'foreign-withheld-team-country-2026-12-15';
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
