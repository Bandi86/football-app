-- 2026-12-14 — Az 5 soros iker ország-pótlás visszaállítása.
-- Policy: twin-country-fill-2026-12-14
--
-- Működés: a policy utolsó team_country_correction audit sorából kiolvassa az
-- `old_row.country_id`-t, és visszaállítja, ha az élő team mostani országa
-- épp a pótolt `to_cc`. A merge-ölt áldozatoknak már nincs team-sora, ezeket
-- nem érinti. Rollback-audit: team_country_correction_rollback.
--
-- FUTTATÁS
--   Dry-run: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--              -f scripts/archive/2026-12/rollback-2026-12-14-twin-country-fill-5.sql
--   Élesítés: ugyanez -v apply=true

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

CREATE TEMP TABLE last_fill ON COMMIT DROP AS
SELECT DISTINCT ON (a.subject_id)
       a.subject_id AS team_id,
       a.detail->>'to_cc'                          AS to_cc,
       (a.detail->'old_row'->>'country_id')::uuid  AS old_country_id
  FROM ops.audit_event a
 WHERE a.action = 'team_country_correction'
   AND a.detail->>'policy' = 'twin-country-fill-2026-12-14'
 ORDER BY a.subject_id, a.created_at DESC;

SELECT l.team_id, e.canonical_name, coalesce(tc.code, 'nincs team') AS mostani_cc,
       l.to_cc AS potholt_cc, (l.old_country_id IS NOT NULL) AS van_old_row
  FROM last_fill l
  JOIN core.entity e   ON e.id = l.team_id
  LEFT JOIN core.team tm ON tm.id = l.team_id
  LEFT JOIN core.country tc ON tc.id = tm.country_id
 ORDER BY 2;

\if :apply
WITH upd AS (
    UPDATE core.team tm
       SET country_id = l.old_country_id
      FROM last_fill l
      JOIN core.country tc ON tc.code = l.to_cc
     WHERE tm.id = l.team_id
       AND l.old_country_id IS NOT NULL
       AND tm.country_id = tc.id
    RETURNING tm.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction_rollback', 'team', u.id,
       jsonb_build_object('policy', 'twin-country-fill-2026-12-14'), now()
  FROM upd u;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
