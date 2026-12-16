-- 2026-12-15 — Rollback: a Segunda División [UY] két „2026/27” season-sorának
-- egyesítése (a 27/30 meccs season_id-jének visszaállítása a LaLiga 2 [ES]
-- 2026/27 szezonra).
--
-- Csak azokat a meccseket állítja vissza, amelyek a
-- `segunda-division-uy-season-merge-2026-12-15` batch auditjában vannak, és
-- amelyek most a cél-szezonban (Segunda División [UY] 2026/27) vannak.
-- Alapból dry-run; élesítés: -v apply=true.
-- Idempotens: második futás 0 UPDATE, 0 audit.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT a.subject_id AS match_id,
       (a.detail->>'from_season_id')::uuid AS old_season_id,
       (a.detail->>'to_season_id')::uuid AS new_season_id,
       a.created_at
  FROM ops.audit_event a
 WHERE a.action = 'match_season_correction'
   AND a.detail->>'batch' = 'segunda-division-uy-season-merge-2026-12-15'
   AND NOT EXISTS (SELECT 1 FROM ops.audit_event r
                    WHERE r.action = 'match_season_correction_rollback'
                      AND r.subject_id = a.subject_id
                      AND r.created_at > a.created_at);

\echo '== ÖSSZESÍTŐ =='
SELECT count(*) AS visszaallitando_audit_sor FROM target;

\echo '== SOROK =='
SELECT match_id, old_season_id, new_season_id FROM target ORDER BY match_id;

\if :apply
WITH restored AS (
    UPDATE core.match m
       SET season_id = b.old_season_id,
           updated_at = now()
      FROM target b
     WHERE m.id = b.match_id
       AND m.season_id = b.new_season_id
    RETURNING m.id, b.old_season_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_season_correction_rollback', 'match', r.id,
       jsonb_build_object(
           'policy', 'segunda-division-uy-season-merge-2026-12-15',
           'batch', 'segunda-division-uy-season-merge-2026-12-15',
           'reason', 'rollback: vissza a LaLiga 2 [ES] 2026/27 szezonra',
           'from_season_id', '01a1fb4c-cce7-714b-bfb7-a96af8e56bab',
           'to_season_id', r.old_season_id),
       now()
  FROM restored r;
\else
\echo 'DRY-RUN: nincs írás (UPDATE és audit kimarad), a tranzakció ROLLBACK-kel zárul.'
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT (SELECT count(*) FROM core.match
         WHERE competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a'
           AND season_id = '01a1e933-6b8a-771b-ad14-028c852c8904')   AS laliga2_seasonu_sor,
       (SELECT count(*) FROM core.match
         WHERE season_id = '01a1fb4c-cce7-714b-bfb7-a96af8e56bab')  AS cel_szezon_sor,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action = 'match_season_correction_rollback'
           AND a.detail->>'batch' = 'segunda-division-uy-season-merge-2026-12-15') AS rollback_audit;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
