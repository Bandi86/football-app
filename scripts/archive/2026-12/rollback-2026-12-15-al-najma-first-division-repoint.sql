-- 2026-12-15 — Al-Najma First Division repoint visszaállítása az auditból.
--
-- A `scripts/archive/2026-12/corrections-2026-12-15-al-najma-first-division-repoint.sql` által
-- írt meccseken a csapatoldalt állítja vissza az audit `old_row` mezőjéből
-- (a bahreini Al-Najma oldalára), ha a meccs most is a szaúdi Al Najmára mutat
-- azon az oldalon. A backfill/repoint audit megmarad (append-only); a rollback
-- külön 'match_team_repoint_rollback' auditot ír.
--
-- FUTTATÁS
--   Dry-run (alapértelmezett, csak SELECT + temp táblák, ROLLBACK):
--     psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--       -f scripts/archive/2026-12/rollback-2026-12-15-al-najma-first-division-repoint.sql
--   Élesítés (egy tranzakció):
--     psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--       -v apply=true -f scripts/archive/2026-12/rollback-2026-12-15-al-najma-first-division-repoint.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;
SET LOCAL statement_timeout = '300s';

CREATE TEMP TABLE todo ON COMMIT DROP AS
SELECT a.id AS repoint_audit_id,
       a.subject_id AS match_id,
       a.detail->>'side' AS side,
       a.detail->>'from_team_id' AS from_team_id,
       a.detail->>'to_team_id' AS to_team_id,
       NULLIF(a.detail->'old_row'->>'home_team_id', '')::uuid AS old_home_team_id,
       NULLIF(a.detail->'old_row'->>'away_team_id', '')::uuid AS old_away_team_id,
       NULLIF(a.detail->'old_row'->>'updated_at', '')::timestamptz AS old_updated_at,
       CASE
         WHEN m.id IS NULL THEN 'kihagyva: nincs ilyen meccs'
         WHEN a.detail->>'side' = 'home'
              AND m.home_team_id IS DISTINCT FROM (a.detail->>'to_team_id')::uuid
           THEN 'kihagyva: időközben változott'
         WHEN a.detail->>'side' = 'away'
              AND m.away_team_id IS DISTINCT FROM (a.detail->>'to_team_id')::uuid
           THEN 'kihagyva: időközben változott'
         ELSE 'visszaállítandó'
       END AS verdict
  FROM ops.audit_event a
  LEFT JOIN core.match m ON m.id = a.subject_id
 WHERE a.action = 'match_team_repoint'
   AND a.detail->>'policy' = 'al-najma-first-division-repoint-2026-12-15'
   AND NOT EXISTS (
         SELECT 1 FROM ops.audit_event r
          WHERE r.action = 'match_team_repoint_rollback'
            AND r.detail->>'repoint_audit_id' = a.id::text
       );

\echo '== ROLLBACK ÖSSZESÍTŐ =='
SELECT count(*) AS repoint_audit_osszesen,
       count(*) FILTER (WHERE verdict = 'visszaállítandó') AS visszaallitando,
       count(*) FILTER (WHERE verdict LIKE 'kihagyva%') AS kihagyott
  FROM todo;

\echo '== KIHAGYOTT SOROK (ha van) =='
SELECT repoint_audit_id, match_id, side, verdict
  FROM todo
 WHERE verdict <> 'visszaállítandó'
 ORDER BY match_id;

\echo '== MINTA (5 visszaállítandó) =='
SELECT match_id, side, from_team_id, to_team_id
  FROM todo
 WHERE verdict = 'visszaállítandó'
 ORDER BY match_id LIMIT 5;

\if :apply
WITH before AS (
    SELECT m.id,
           m.home_team_id AS current_home_team_id,
           m.away_team_id AS current_away_team_id,
           t.repoint_audit_id,
           t.side,
           t.from_team_id,
           t.to_team_id,
           t.old_home_team_id,
           t.old_away_team_id,
           t.old_updated_at
      FROM core.match m
      JOIN todo t ON t.match_id = m.id AND t.verdict = 'visszaállítandó'
     WHERE (t.side = 'home' AND m.home_team_id = t.to_team_id::uuid)
        OR (t.side = 'away' AND m.away_team_id = t.to_team_id::uuid)
       FOR UPDATE OF m
),
upd AS (
    UPDATE core.match m
       SET home_team_id = b.old_home_team_id,
           away_team_id = b.old_away_team_id,
           updated_at = COALESCE(b.old_updated_at, now())
      FROM before b
     WHERE m.id = b.id
       AND m.home_team_id = b.current_home_team_id
       AND m.away_team_id = b.current_away_team_id
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_repoint_rollback', 'match', u.id,
       jsonb_build_object(
           'policy', 'al-najma-first-division-repoint-2026-12-15',
           'repoint_audit_id', b.repoint_audit_id,
           'reason', 'rollback: Al-Najma oldal visszaállítása az audit old_row-jából',
           'side', b.side,
           'from_team_id', b.from_team_id,
           'to_team_id', b.to_team_id,
           'restored_home_team_id', b.old_home_team_id,
           'restored_away_team_id', b.old_away_team_id),
       now()
  FROM upd u
  JOIN before b ON b.id = u.id;
\else
\echo 'DRY-RUN: nincs írás (UPDATE és audit kimarad), a tranzakció ROLLBACK-kel zárul.'
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT (SELECT count(*)
          FROM todo t
          JOIN core.match m ON m.id = t.match_id
         WHERE t.verdict = 'visszaállítandó'
           AND ((t.side = 'home' AND m.home_team_id = t.to_team_id::uuid)
             OR (t.side = 'away' AND m.away_team_id = t.to_team_id::uuid))
       ) AS visszaallitando_maradt,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action = 'match_team_repoint_rollback'
           AND a.detail->>'policy' = 'al-najma-first-division-repoint-2026-12-15') AS audit_rollback_sor;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
