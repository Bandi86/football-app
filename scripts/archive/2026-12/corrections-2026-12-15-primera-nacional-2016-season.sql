-- 2026-12-15 — Primera Nacional [AR]: új 2016 szezon + a 11 meccs
-- áthelyezése a 2015 szezonból (2016-01-29..31, 1. forduló).
--
-- TERV / BIZONYÍTÉK
--   docs/superpowers/plans/2026-12-15-open-decisions-closeout.md
--   - A Primera Nacional [AR]-nak nincs 2016 szezonja (2014, 2015, 2016/17, …).
--   - A 2015 szezon 2016-01-31-ig tart; az egyetlen 2016-os adat 11 meccs
--     2016-01-29..31-én (teljes 1. forduló, 22 csapat), köztük a
--     Villa Dalmine meccs (01a2458c-65f5-770b-a09b-0a4cd008abb7).
--   - Forrás: Wikipedia Primera B Nacional 2016, Global Sports Archive
--     (2016-01-31 Independiente Rivadavia 0–0 Villa Dálmine, 1. forduló).
--   - A tervben korábban javasolt cél-id (01a24b79-3f3c-…) a Thai League 1
--     2016 szezonja volt: HIBÁS. Ez a script új szezont hoz létre.
--
-- HATÓKÖR
--   core.season (1 új sor: 2016, Primera Nacional [AR]) + 11 core.match
--   season_id átírás (2015 → 2016). Audit: season_create, match_season_correction
--   (old_row másolattal). Policy: primera-nacional-2016-season-2026-12-15.
--   Nem nyúl csapathoz, versenyhez, eredményhez, kapuhoz, provenance-hoz.
--
-- ŐRÖK
--   - a verseny Primera Nacional [AR]; a 2015 szezon a megszokott id-val él;
--   - nincs más 2016 címkéjű szezon a versenyhez (más id-vel: ÜTKÖZÉS);
--   - a 11 célmeccs a 2015 vagy a 2016 szezonban van, 2016-01-29..31 UTC-nap,
--     és nincs más 2016-os kezdésű meccs a 2015 szezonban.
--
-- IDEMPOTENCIA
--   A szezon csak hiányzó id esetén jön létre; a meccs csak akkor íródik, ha
--   most a 2015 szezonban van. Második futás: 0 INSERT, 0 UPDATE, 0 audit.
--
-- GATE-HATÁS
--   Nincs: a verification szabályok nem használnak szezont; a kapu-sorok
--   változatlanok. (Reverify nem kell.)
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-15-primera-nacional-2016-season.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-15-primera-nacional-2016-season.sql
--
-- VISSZAÁLLÁS
--   scripts/archive/2026-12/corrections-2026-12-15-primera-nacional-2016-season-rollback.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE cfg ON COMMIT DROP AS
SELECT '01a26002-0000-7000-8000-000000000016'::uuid AS new_season_id,
       '01a1fa06-171a-7657-b300-a5232109d2a4'::uuid AS competition_id,
       '01a2458c-4f3e-766c-8555-56f515209e8b'::uuid AS old_season_id,
       '2016'::text AS label;

CREATE TEMP TABLE targets (match_id uuid PRIMARY KEY) ON COMMIT DROP;
INSERT INTO targets VALUES
  ('01a25b4f-345f-7591-81db-884fcefdde41'),
  ('01a2458c-655e-7796-b710-f64f678102e7'),
  ('01a2458c-656f-7785-a320-6ef52a35888b'),
  ('01a2458c-6590-7596-91ba-4829d780446a'),
  ('01a2458c-65bf-75b6-b3d2-9f9e6c27e4c0'),
  ('01a25b4f-3547-705d-9262-bb8833fab700'),
  ('01a2458c-65c2-712b-96f4-be41acd68601'),
  ('01a2458c-65d4-7391-a231-e3519f155799'),
  ('01a2458c-65f5-770b-a09b-0a4cd008abb7'),
  ('01a2458c-6624-75c9-8597-3af77c56bbf4'),
  ('01a25b4f-3633-768f-96a2-bb07525696e9');

DO $$
DECLARE
    n bigint;
    v_id uuid;
BEGIN
    IF (SELECT count(*) FROM core.competition c JOIN core.country cc ON cc.id = c.country_id
         WHERE c.id = '01a1fa06-171a-7657-b300-a5232109d2a4' AND cc.code = 'AR') <> 1 THEN
        RAISE EXCEPTION 'MEGÁLLVA: a Primera Nacional [AR] verseny nem egyértelmű';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM core.season
                    WHERE id = '01a2458c-4f3e-766c-8555-56f515209e8b'
                      AND competition_id = '01a1fa06-171a-7657-b300-a5232109d2a4'
                      AND label = '2015') THEN
        RAISE EXCEPTION 'MEGÁLLVA: a 2015 szezon nem található';
    END IF;
    SELECT id INTO v_id FROM core.season
     WHERE competition_id = '01a1fa06-171a-7657-b300-a5232109d2a4' AND label = '2016';
    IF v_id IS NOT NULL AND v_id <> '01a26002-0000-7000-8000-000000000016' THEN
        RAISE EXCEPTION 'MEGÁLLVA: más id-vel már van 2016 szezon: %', v_id;
    END IF;
    SELECT count(*) INTO n
      FROM targets t
      JOIN core.match m ON m.id = t.match_id
     WHERE m.competition_id = '01a1fa06-171a-7657-b300-a5232109d2a4'
       AND (m.kickoff_at AT TIME ZONE 'UTC')::date BETWEEN DATE '2016-01-29' AND DATE '2016-01-31'
       AND m.season_id IN ('01a2458c-4f3e-766c-8555-56f515209e8b',
                           '01a26002-0000-7000-8000-000000000016');
    IF n <> 11 THEN
        RAISE EXCEPTION 'MEGÁLLVA: a 11 célmeccsből % található a várt állapotban', n;
    END IF;
    SELECT count(*) INTO n
      FROM core.match m
     WHERE m.competition_id = '01a1fa06-171a-7657-b300-a5232109d2a4'
       AND m.season_id = '01a2458c-4f3e-766c-8555-56f515209e8b'
       AND m.kickoff_at >= '2016-01-01 00:00+01'
       AND m.id NOT IN (SELECT match_id FROM targets);
    IF n > 0 THEN
        RAISE EXCEPTION 'MEGÁLLVA: % további 2016-os kezdésű meccs van a 2015 szezonban', n;
    END IF;
END $$;

\echo '--- 0. jelenlegi állapot a célmeccsekre (elvárt: 11 a 2015 szezonban) ---'
SELECT s.label AS season, count(*) AS meccs
  FROM targets t
  JOIN core.match m ON m.id = t.match_id
  JOIN core.season s ON s.id = m.season_id
 GROUP BY s.label ORDER BY s.label;

-- 1. Új 2016 szezon (csak ha még nincs).
WITH ins AS (
    INSERT INTO core.season (id, competition_id, label, starts_on, ends_on)
    SELECT c.new_season_id, c.competition_id, c.label, NULL, NULL
      FROM cfg c
     WHERE NOT EXISTS (SELECT 1 FROM core.season s WHERE s.id = c.new_season_id)
    RETURNING id, competition_id, label
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'season_create', 'season', ins.id,
       jsonb_build_object('policy', 'primera-nacional-2016-season-2026-12-15',
                          'competition_id', ins.competition_id,
                          'label', ins.label,
                          'reason', 'Primera B Nacional 2016, 1. forduló (11 meccs, 2016-01-29..31)'),
       now()
  FROM ins;

-- 2. A 11 meccs season_id átírása + audit old_row.
WITH old AS (
    SELECT m.id, to_jsonb(m) AS old_row
      FROM core.match m
      JOIN targets t ON t.match_id = m.id
      CROSS JOIN cfg c
     WHERE m.season_id = c.old_season_id
       AND m.competition_id = c.competition_id
), upd AS (
    UPDATE core.match m
       SET season_id = c.new_season_id,
           updated_at = now()
      FROM old o
      CROSS JOIN cfg c
     WHERE m.id = o.id
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_season_correction', 'match', u.id,
       jsonb_build_object('policy', 'primera-nacional-2016-season-2026-12-15',
                          'from_season_id', c.old_season_id,
                          'to_season_id', c.new_season_id,
                          'reason', 'Primera B Nacional 2016, 1. forduló; forrás: Wikipedia Primera B Nacional 2016, Global Sports Archive',
                          'old_row', o.old_row),
       now()
  FROM upd u
  JOIN old o ON o.id = u.id
  CROSS JOIN cfg c;

-- 3. Utóellenőrzés.
\echo '--- 3.1 a 2016 szezon (elvárt: 1 sor, 11 meccs) ---'
SELECT s.id, s.label, s.competition_id,
       (SELECT count(*) FROM core.match m WHERE m.season_id = s.id) AS meccs
  FROM core.season s
 WHERE s.id = '01a26002-0000-7000-8000-000000000016';

\echo '--- 3.2 a 2015 szezonban maradt 2016-os kezdésű meccs (elvárt: 0) ---'
SELECT count(*) AS maradt
  FROM core.match m
 WHERE m.competition_id = '01a1fa06-171a-7657-b300-a5232109d2a4'
   AND m.season_id = '01a2458c-4f3e-766c-8555-56f515209e8b'
   AND m.kickoff_at >= '2016-01-01 00:00+01';

\echo '--- 3.3 audit a policy-ra ---'
SELECT action, count(*) AS sorok
  FROM ops.audit_event
 WHERE detail->>'policy' = 'primera-nacional-2016-season-2026-12-15'
 GROUP BY action ORDER BY 1;

\if :apply
\echo 'APPLY: COMMIT'
COMMIT;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
ROLLBACK;
\endif
