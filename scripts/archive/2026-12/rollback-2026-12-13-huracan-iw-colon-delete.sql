-- 2026-12-13 — Visszaállítás: a 2026-07-11-i Huracán Ingeniero White – Colón
-- sor visszaemelése a ops.audit_event.detail JSON-jéből.
--
-- Előfeltétel: létezzen a 'match_delete_artifact' audit-esemény
-- (policy: laliga2-huracan-iw-colon-delete-2026-12-13).
--
-- Futtatás:
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/rollback-2026-12-13-huracan-iw-colon-delete.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/rollback-2026-12-13-huracan-iw-colon-delete.sql
--
-- Idempotens: ha a meccs már létezik, nem ír.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE fix ON COMMIT DROP AS
SELECT detail
  FROM ops.audit_event
 WHERE subject_kind = 'match'
   AND subject_id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2'
   AND action = 'match_delete_artifact'
 ORDER BY created_at
 LIMIT 1;

\echo '--- 0. van visszaállítási forrás? (1 kell) ---'
SELECT count(*) AS forras FROM fix;

DO $guard$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM fix) THEN
        RAISE EXCEPTION 'nincs match_delete_artifact audit-esemény ehhez a sorhoz';
    END IF;
END
$guard$;

-- 1. A meccs sora
INSERT INTO core.match
SELECT (jsonb_populate_record(NULL::core.match, f.detail->'match')).*
  FROM fix f
 WHERE f.detail ? 'match'
   AND NOT EXISTS (SELECT 1 FROM core.match m
                    WHERE m.id = (f.detail->'match'->>'id')::uuid);

-- 2. Az eredmény
INSERT INTO core.match_result
SELECT (jsonb_populate_record(NULL::core.match_result, f.detail->'result')).*
  FROM fix f
 WHERE f.detail ? 'result'
ON CONFLICT (match_id) DO NOTHING;

-- 3. Kapu-sorok
INSERT INTO ops.publish_gate
SELECT (jsonb_populate_record(NULL::ops.publish_gate, g)).*
  FROM fix f
  CROSS JOIN LATERAL jsonb_array_elements(COALESCE(f.detail->'gate', '[]'::jsonb)) g
ON CONFLICT DO NOTHING;

-- 4. Provenance-sorok
INSERT INTO fact.provenance
SELECT (jsonb_populate_record(NULL::fact.provenance, p)).*
  FROM fix f
  CROSS JOIN LATERAL jsonb_array_elements(COALESCE(f.detail->'provenance', '[]'::jsonb)) p
ON CONFLICT DO NOTHING;

-- 5. Forrás-hidak visszaaktiválása
UPDATE identity.source_entity_ref r
   SET status = 'active'
  FROM fix f
  CROSS JOIN LATERAL jsonb_array_elements(COALESCE(f.detail->'source_entity_refs', '[]'::jsonb)) s
 WHERE r.id = (s->>'id')::uuid
   AND r.status = 'rejected';

-- 6. Utóellenőrzés
\echo '--- 6.1 a sor visszakerült (1 kell) ---'
SELECT count(*) AS sor FROM core.match
 WHERE id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2';

\echo '--- 6.2 eredmény és kapu ---'
SELECT (SELECT count(*) FROM core.match_result
         WHERE match_id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2') AS eredmeny,
       (SELECT count(*) FROM ops.publish_gate
         WHERE match_id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2') AS kapu,
       (SELECT count(*) FROM fact.provenance
         WHERE subject_kind = 'match'
           AND subject_id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2') AS provenance;

\if :apply
\echo 'APPLY: COMMIT'
COMMIT;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
ROLLBACK;
\endif
