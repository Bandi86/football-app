-- 2026-12-15 — A 2 CAF meccs Kenya Police-ra átírásának visszaállítása.
--
-- Az audit old_row-jából visszaírja a 2 meccs csapat-oldalát (Police United
-- [TH]). Idempotens: második futás 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-15-kenya-police-caf-relink-rollback.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-15-kenya-police-caf-relink-rollback.sql
--
-- UTÓLÉPÉS: rollback után footballctl reverify a 2 napra (2025-10-17, 2025-10-24).

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE applied ON COMMIT DROP AS
SELECT a.subject_id AS match_id, a.detail->'old_row' AS old_row
  FROM ops.audit_event a
 WHERE a.action = 'match_team_relink'
   AND a.detail->>'policy' = 'kenya-police-caf-2026-12-15'
   AND NOT EXISTS (
       SELECT 1 FROM ops.audit_event r
        WHERE r.action = 'match_team_relink_rollback'
          AND r.subject_id = a.subject_id
          AND r.created_at > a.created_at);

\echo '--- visszaállítandó meccsek (elvárt: 2, ha még nem futott rollback) ---'
SELECT count(*) AS sor FROM applied;

WITH restored AS (
    UPDATE core.match m
       SET home_team_id = (b.old_row->>'home_team_id')::uuid,
           away_team_id = (b.old_row->>'away_team_id')::uuid,
           updated_at = now()
      FROM applied b
     WHERE m.id = b.match_id
       AND (m.home_team_id, m.away_team_id) IS DISTINCT FROM
           ((b.old_row->>'home_team_id')::uuid, (b.old_row->>'away_team_id')::uuid)
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink_rollback', 'match', r.id,
       jsonb_build_object('policy', 'kenya-police-caf-2026-12-15',
                          'reason', 'rollback: vissza a Police United [TH] oldalra'),
       now()
  FROM restored r;

\echo '--- utóellenőrzés: a 2 meccs oldalai ---'
SELECT m.id, ht.name AS home, at.name AS away
  FROM applied a
  JOIN core.match m ON m.id = a.match_id
  JOIN core.team ht ON ht.id = m.home_team_id
  JOIN core.team at ON at.id = m.away_team_id
 ORDER BY m.kickoff_at;

\echo '--- UTÓLÉPÉS: footballctl reverify a 2 napra ---'
SELECT DISTINCT 'footballctl reverify --from ' ||
       to_char((m.kickoff_at AT TIME ZONE 'UTC')::date, 'YYYY-MM-DD') ||
       ' --to ' || to_char((m.kickoff_at AT TIME ZONE 'UTC')::date, 'YYYY-MM-DD') AS parancs
  FROM applied a JOIN core.match m ON m.id = a.match_id
 ORDER BY 1;

\if :apply
\echo 'APPLY: COMMIT'
COMMIT;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
ROLLBACK;
\endif
