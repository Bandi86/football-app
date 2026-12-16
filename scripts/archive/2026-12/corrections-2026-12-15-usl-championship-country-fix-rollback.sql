-- 2026-12-15 — USL Championship: a 4 csapat országjavításának visszaállítása.
--
-- Visszaírja a 4 csapat országát az audit `old_row` mezőjéből, záró audit-sort
-- ír (action='team_country_correction_rollback'), és listázza a reverify
-- napokat. Csak a saját policy-ra; idempotens (második futás: 0 UPDATE).
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-15-usl-championship-country-fix-rollback.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-15-usl-championship-country-fix-rollback.sql
--
-- UTÓLÉPÉS: rollback után ugyanaz a kötelező reverify kell az érintett napokra
-- (a lenti lista; vagy a wrapper --reverify módja).

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE applied ON COMMIT DROP AS
SELECT a.subject_id AS team_id,
       a.detail->>'from_cc' AS old_cc,
       a.detail->'old_row' AS old_row,
       a.detail->'reverify_match_ids' AS reverify_match_ids
  FROM ops.audit_event a
 WHERE a.action = 'team_country_correction'
   AND a.detail->>'policy' = 'usl-championship-country-2026-12-15'
   AND NOT EXISTS (
       SELECT 1 FROM ops.audit_event r
        WHERE r.action = 'team_country_correction_rollback'
          AND r.subject_id = a.subject_id
          AND r.created_at > a.created_at);

DO $$
DECLARE
    r record;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM applied) THEN
        RAISE NOTICE 'nincs visszaállítandó sor (már visszaállítva vagy nem futott apply)';
    END IF;
    FOR r IN SELECT * FROM applied LOOP
        IF r.old_row IS NULL OR (r.old_row->>'country_id') IS NULL THEN
            RAISE EXCEPTION 'MEGÁLLVA: hiányzó old_row.country_id az auditban (%)', r.team_id;
        END IF;
        IF NOT EXISTS (SELECT 1 FROM core.team WHERE id = r.team_id) THEN
            RAISE EXCEPTION 'MEGÁLLVA: a csapat nem található (%)', r.team_id;
        END IF;
    END LOOP;
END $$;

\echo '--- visszaállítandó csapatok ---'
SELECT a.team_id, e.canonical_name AS name,
       coalesce(c.code, 'NULL') AS mostani_cc, a.old_cc AS vissza_cc
  FROM applied a
  JOIN core.team tm ON tm.id = a.team_id
  JOIN core.entity e ON e.id = tm.entity_id
  LEFT JOIN core.country c ON c.id = tm.country_id
 ORDER BY 2;

WITH restored AS (
    UPDATE core.team tm
       SET country_id = (b.old_row->>'country_id')::uuid
      FROM applied b
     WHERE tm.id = b.team_id
       AND tm.country_id IS DISTINCT FROM (b.old_row->>'country_id')::uuid
    RETURNING tm.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction_rollback', 'team', r.id,
       jsonb_build_object('policy', 'usl-championship-country-2026-12-15',
                          'reason', 'rollback: vissza a javítás előtti országra',
                          'reverify_match_ids',
                          (SELECT coalesce(jsonb_agg(DISTINCT v), '[]'::jsonb)
                             FROM applied ap,
                                  LATERAL jsonb_array_elements_text(ap.reverify_match_ids) v)),
       now()
  FROM restored r;

\echo '--- utóellenőrzés: a csapatok országa ---'
SELECT e.canonical_name AS name, coalesce(c.code, 'NULL') AS cc
  FROM applied a
  JOIN core.team tm ON tm.id = a.team_id
  JOIN core.entity e ON e.id = tm.entity_id
  LEFT JOIN core.country c ON c.id = tm.country_id
 ORDER BY 1;

\echo '--- KÖTELEZŐ UTÓLÉPÉS: footballctl reverify az érintett napokra ---'
SELECT 'footballctl reverify --from ' || nap || ' --to ' || nap AS parancs
  FROM (SELECT DISTINCT to_char((m.kickoff_at AT TIME ZONE 'UTC')::date, 'YYYY-MM-DD') AS nap
          FROM applied ap,
               LATERAL jsonb_array_elements_text(ap.reverify_match_ids) v
          JOIN core.match m ON m.id = (v)::uuid) d
 ORDER BY nap;

\if :apply
\echo 'APPLY: COMMIT'
COMMIT;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
ROLLBACK;
\endif
