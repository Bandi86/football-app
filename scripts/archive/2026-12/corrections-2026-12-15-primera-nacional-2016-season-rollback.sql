-- 2026-12-15 — A Primera Nacional 2016 szezon-áthelyezés visszaállítása.
--
-- Visszaírja a 11 meccs season_id-jét az audit old_row-jából (2015), majd
-- törli az újonnan létrehozott 2016 szezont (csak ha üres és ez a policy
-- hozta létre). Idempotens: második futás 0 UPDATE, 0 DELETE.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-15-primera-nacional-2016-season-rollback.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-15-primera-nacional-2016-season-rollback.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE applied ON COMMIT DROP AS
SELECT a.subject_id AS match_id, a.detail->'old_row' AS old_row
  FROM ops.audit_event a
 WHERE a.action = 'match_season_correction'
   AND a.detail->>'policy' = 'primera-nacional-2016-season-2026-12-15'
   AND NOT EXISTS (
       SELECT 1 FROM ops.audit_event r
        WHERE r.action = 'match_season_correction_rollback'
          AND r.subject_id = a.subject_id
          AND r.created_at > a.created_at);

\echo '--- visszaállítandó meccsek (elvárt: 11, ha még nem futott rollback) ---'
SELECT count(*) AS sor FROM applied;

DO $$
DECLARE r record;
BEGIN
    FOR r IN SELECT * FROM applied LOOP
        IF r.old_row IS NULL OR (r.old_row->>'season_id') IS NULL THEN
            RAISE EXCEPTION 'MEGÁLLVA: hiányzó old_row.season_id (%)', r.match_id;
        END IF;
        IF NOT EXISTS (SELECT 1 FROM core.match WHERE id = r.match_id) THEN
            RAISE EXCEPTION 'MEGÁLLVA: a meccs nem található (%)', r.match_id;
        END IF;
    END LOOP;
END $$;

WITH restored AS (
    UPDATE core.match m
       SET season_id = (b.old_row->>'season_id')::uuid,
           updated_at = now()
      FROM applied b
     WHERE m.id = b.match_id
       AND m.season_id IS DISTINCT FROM (b.old_row->>'season_id')::uuid
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_season_correction_rollback', 'match', r.id,
       jsonb_build_object('policy', 'primera-nacional-2016-season-2026-12-15',
                          'reason', 'rollback: vissza a 2015 szezonba'),
       now()
  FROM restored r;

-- A 2016 szezon törlése, csak ha üres és ez a policy hozta létre.
CREATE TEMP TABLE del_season ON COMMIT DROP AS
SELECT s.id
  FROM core.season s
 WHERE s.id = '01a26002-0000-7000-8000-000000000016'
   AND NOT EXISTS (SELECT 1 FROM core.match m WHERE m.season_id = s.id)
   AND NOT EXISTS (SELECT 1 FROM core.standing x WHERE x.season_id = s.id)
   AND NOT EXISTS (SELECT 1 FROM fact.season_team_stats x WHERE x.season_id = s.id)
   AND NOT EXISTS (SELECT 1 FROM fact.season_player_stats x WHERE x.season_id = s.id)
   AND EXISTS (SELECT 1 FROM ops.audit_event a
                WHERE a.action = 'season_create' AND a.subject_id = s.id
                  AND a.detail->>'policy' = 'primera-nacional-2016-season-2026-12-15');

DELETE FROM core.season s USING del_season d WHERE s.id = d.id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'season_rollback', 'season', d.id,
       jsonb_build_object('policy', 'primera-nacional-2016-season-2026-12-15',
                          'reason', 'rollback: az új üres 2016 szezon törlése'),
       now()
  FROM del_season d;

\echo '--- utóellenőrzés ---'
SELECT (SELECT count(*) FROM core.season WHERE id = '01a26002-0000-7000-8000-000000000016') AS szezon_van,
       (SELECT count(*) FROM core.match WHERE season_id = '01a26002-0000-7000-8000-000000000016') AS meccs_a_2016ban;

\if :apply
\echo 'APPLY: COMMIT'
COMMIT;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
ROLLBACK;
\endif
