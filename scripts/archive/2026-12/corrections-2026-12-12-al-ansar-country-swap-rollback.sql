-- 2026-12-12 — Visszaállítás: a két Al Ansar entitás országkódja.
--
-- Az audit `old_row` mezőjéből visszaállítja a csapat országát, ha azóta nem
-- történt rá visszaállítás. Saját audit-sort ír
-- (`team_country_correction_rollback`). Törlés nincs.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-12-al-ansar-country-swap-rollback.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-12-al-ansar-country-swap-rollback.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE applied ON COMMIT DROP AS
SELECT a.subject_id AS team_id, a.detail->'old_row' AS old_row
  FROM ops.audit_event a
 WHERE a.action = 'team_country_correction'
   AND a.detail->>'policy' = 'team-country-al-ansar-swap-2026-12-12'
   AND NOT EXISTS (
       SELECT 1 FROM ops.audit_event r
        WHERE r.action = 'team_country_correction_rollback'
          AND r.subject_id = a.subject_id
          AND r.created_at > a.created_at);

SELECT count(*) AS applied_rows,
       count(*) FILTER (WHERE t.country_id IS DISTINCT FROM (b.old_row->>'country_id')::uuid) AS to_restore
  FROM applied b JOIN core.team t ON t.id = b.team_id;

SELECT e.canonical_name AS team, c.code AS now_cc, coalesce(o.code,'NULL') AS back_cc
  FROM applied b
  JOIN core.team t ON t.id = b.team_id
  JOIN core.entity e ON e.id = t.entity_id
  LEFT JOIN core.country c ON c.id = t.country_id
  LEFT JOIN core.country o ON o.id = (b.old_row->>'country_id')::uuid;

\if :apply
WITH restored AS (
    UPDATE core.team t
       SET country_id = (b.old_row->>'country_id')::uuid
      FROM applied b
     WHERE t.id = b.team_id
       AND t.country_id IS DISTINCT FROM (b.old_row->>'country_id')::uuid
    RETURNING t.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction_rollback', 'team', r.id,
       jsonb_build_object(
           'policy', 'team-country-al-ansar-swap-2026-12-12',
           'batch', 'al-ansar-country-swap-2026-12-12',
           'reason', 'rollback: vissza a javítás előtti országra'),
       now()
  FROM restored r;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
