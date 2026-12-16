-- 2026-12-15 — Al Shorta [SY] entitás-ország visszaállítása.
--
-- Az audit old_row-jából visszaírja a core.entity.country_id-t (NULL).
-- Idempotens: második futás 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-15-al-shorta-sy-entity-country-rollback.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-15-al-shorta-sy-entity-country-rollback.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE applied ON COMMIT DROP AS
SELECT a.subject_id AS entity_id, a.detail->'old_row' AS old_row
  FROM ops.audit_event a
 WHERE a.action = 'entity_country_correction'
   AND a.detail->>'policy' = 'al-shorta-sy-2026-12-15'
   AND NOT EXISTS (
       SELECT 1 FROM ops.audit_event r
        WHERE r.action = 'entity_country_correction_rollback'
          AND r.subject_id = a.subject_id
          AND r.created_at > a.created_at);

\echo '--- visszaállítandó entitás (elvárt: 1, ha még nem futott rollback) ---'
SELECT count(*) AS sor FROM applied;

WITH restored AS (
    UPDATE core.entity e
       SET country_id = NULLIF(b.old_row->>'country_id', '')::uuid
      FROM applied b
     WHERE e.id = b.entity_id
       AND e.country_id IS DISTINCT FROM NULLIF(b.old_row->>'country_id', '')::uuid
    RETURNING e.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'entity_country_correction_rollback', 'entity', r.id,
       jsonb_build_object('policy', 'al-shorta-sy-2026-12-15',
                          'reason', 'rollback: az entitás országa vissza NULL-ra'),
       now()
  FROM restored r;

\echo '--- utóellenőrzés: entitás országa (elvárt: NULL) ---'
SELECT e.id, e.canonical_name, coalesce(ec.code, 'NULL') AS entity_cc
  FROM core.entity e
  LEFT JOIN core.country ec ON ec.id = e.country_id
 WHERE e.id = '01a1f398-e4c3-7512-a4ff-10b71a156b46';

\if :apply
\echo 'APPLY: COMMIT'
COMMIT;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
ROLLBACK;
\endif
