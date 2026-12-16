-- 2026-12-15 — Az Al Najma duplikátum-párok archiválásának visszaállítása.
--
-- Az audit (`match_dedupe_merge`, policy al-najma-duplicate-2026-12-15) és az
-- ops.dedupe_archive payload alapján visszaemeli a 2 törölt BH-oldali sort,
-- eredményét, kapu-sorát, provenance-át és forrás-refjét; a túlélőről eltávolítja
-- az átmozgatott provenance-sorokat. Idempotens: ha a sor már létezik, kihagyja.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-15-al-najma-duplicate-archive-rollback.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-15-al-najma-duplicate-archive-rollback.sql
--
-- UTÓLÉPÉS: rollback után footballctl reverify a 2 napra (2026-09-01, 2026-09-07).

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE todo ON COMMIT DROP AS
SELECT a.subject_id AS survivor_id,
       (a.detail->>'duplicate_id')::uuid AS duplicate_id
  FROM ops.audit_event a
 WHERE a.action = 'match_dedupe_merge'
   AND a.detail->>'policy' = 'al-najma-duplicate-2026-12-15'
   AND NOT EXISTS (
       SELECT 1 FROM ops.audit_event r
        WHERE r.action = 'match_dedupe_merge_rollback'
          AND r.subject_id = a.subject_id
          AND r.detail->>'duplicate_id' = a.detail->>'duplicate_id'
          AND r.created_at > a.created_at)
   AND NOT EXISTS (SELECT 1 FROM core.match m WHERE m.id = (a.detail->>'duplicate_id')::uuid);

CREATE TEMP TABLE arc ON COMMIT DROP AS
SELECT da.id, da.survivor_id, da.duplicate_id, da.payload
  FROM ops.dedupe_archive da
  JOIN todo t ON t.duplicate_id = da.duplicate_id AND t.survivor_id = da.survivor_id
 WHERE da.note LIKE 'Al Najma duplikátum-pár%';

\echo '--- visszaállítandó sorok (elvárt: 2, ha még nem futott rollback) ---'
SELECT count(*) AS sor FROM arc;

-- 1. Meccs-sorok.
INSERT INTO core.match
SELECT (jsonb_populate_record(NULL::core.match, a.payload->'match')).*
  FROM arc a
 WHERE a.payload ? 'match';

-- 2. Eredmény.
INSERT INTO core.match_result
SELECT (jsonb_populate_record(NULL::core.match_result, a.payload->'result')).*
  FROM arc a
 WHERE a.payload ? 'result'
   AND a.payload->'result' IS NOT NULL
ON CONFLICT (match_id) DO NOTHING;

-- 3. Kapu-sorok.
INSERT INTO ops.publish_gate
SELECT (jsonb_populate_record(NULL::ops.publish_gate, g)).*
  FROM arc a
  CROSS JOIN LATERAL jsonb_array_elements(coalesce(a.payload->'gate', '[]'::jsonb)) g
ON CONFLICT DO NOTHING;

-- 4. Provenance-sorok a duplikátumra.
INSERT INTO fact.provenance
SELECT (jsonb_populate_record(NULL::fact.provenance, pv)).*
  FROM arc a
  CROSS JOIN LATERAL jsonb_array_elements(coalesce(a.payload->'provenance', '[]'::jsonb)) pv
ON CONFLICT DO NOTHING;

-- 5. A túlélőről az átmozgatott provenance-sorok törlése.
DELETE FROM fact.provenance s
 USING arc a,
       LATERAL jsonb_array_elements(coalesce(a.payload->'provenance', '[]'::jsonb)) pv
 WHERE s.subject_kind = 'match'
   AND s.subject_id = a.survivor_id
   AND s.observation_id = (pv->>'observation_id')::uuid
   AND s.field_key = pv->>'field_key';

-- 6. A meccs-refek visszaállítása a duplikátumra.
UPDATE identity.source_entity_ref rf
   SET entity_id = a.duplicate_id
  FROM arc a,
       LATERAL jsonb_array_elements(coalesce(a.payload->'source_ref', '[]'::jsonb)) s
 WHERE rf.id = (s->>'id')::uuid
   AND rf.entity_id = a.survivor_id
   AND rf.entity_kind = 'match';

-- 7. Audit.
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_dedupe_merge_rollback', 'match', a.survivor_id,
       jsonb_build_object('policy', 'al-najma-duplicate-2026-12-15',
                          'duplicate_id', a.duplicate_id,
                          'reason', 'rollback: a BH-oldali (v1-import) sor visszaemelése'),
       now()
  FROM arc a;

\echo '--- utóellenőrzés: a visszaemelt sorok (elvárt: 2) ---'
SELECT count(*) AS visszaemelt
  FROM core.match m
 WHERE m.id IN (SELECT duplicate_id FROM arc);

\echo '--- UTÓLÉPÉS: footballctl reverify a 2 napra ---'
SELECT 'footballctl reverify --from ' || day || ' --to ' || day AS parancs
  FROM (SELECT DISTINCT to_char((m.kickoff_at AT TIME ZONE 'UTC')::date, 'YYYY-MM-DD') AS day
          FROM arc a JOIN core.match m ON m.id = a.duplicate_id) d
 ORDER BY day;

\if :apply
\echo 'APPLY: COMMIT'
COMMIT;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
ROLLBACK;
\endif
