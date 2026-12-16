-- 2026-12-15 — referee-entitás merge visszaállítása az archívumból.
--
-- A `footballctl identity merge-referee --apply` nem automatikusan
-- visszafordítható; ez a script az `ops.entity_merge_archive` payloadjából
-- (teljes előtte-állapot) állítja vissza az áldozat entitást:
--   1. ellenőrzi, hogy az áldozat pontosan a túlélőbe van merge-elve;
--   2. törli a merge által létrehozott reviewed aliast (audit detail
--      `alias_created_id`), ha volt;
--   3. visszateszi az áldozat aliasait (eldobottak újra beszúrva, átmozgatottak
--      visszaállítva), a forrás-refeket, a meccsek referee_entity_id-ját;
--   4. visszaállítja a core.entity sort (canonical_name, country_id,
--      merged_into_id = NULL);
--   5. `ops.audit_event` (`referee_merge_restore`) sorral zárja a láncot.
--
-- Futtatás a repó gyökeréből (az archívum id-ja az audit `archive_id`-ja):
--   set -a; . ./.env; set +a
--   psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--     -v archive_id=<archive-uuid> \
--     -f scripts/archive/2026-12/rollback-2026-12-15-referee-entity-merge.sql
--
-- Ha az áldozat már nincs a túlélőbe merge-elve, a script hibával megáll és
-- nem ír semmit. Minden lépés egyetlen tranzakcióban fut.

\set ON_ERROR_STOP on

BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT a.id AS archive_id,
       a.survivor_entity_id AS survivor,
       a.duplicate_entity_id AS duplicate,
       a.payload
  FROM ops.entity_merge_archive a
 WHERE a.id = :'archive_id'::uuid;

DO $$
BEGIN
  IF (SELECT count(*) FROM pg_temp.target) <> 1 THEN
    RAISE EXCEPTION 'nincs ilyen archívum: %', current_setting('my.archive_id', true);
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_temp.target t
      JOIN core.entity e ON e.id = t.duplicate
     WHERE e.merged_into_id IS DISTINCT FROM t.survivor
  ) THEN
    RAISE EXCEPTION 'az áldozat entitás nincs a túlélőbe merge-elve (vagy már visszaállítva)';
  END IF;
  IF (SELECT payload->>'kind' FROM pg_temp.target) IS DISTINCT FROM 'referee' THEN
    RAISE EXCEPTION 'az archívum nem referee-merge (kind: %)',
      (SELECT payload->>'kind' FROM pg_temp.target);
  END IF;
END $$;

-- 1. A merge által létrehozott alias törlése (ha volt).
DELETE FROM identity.alias a
 USING ops.audit_event ev, pg_temp.target t
 WHERE ev.action = 'referee_merge'
   AND ev.subject_id = t.survivor
   AND ev.detail->>'duplicate_entity_id' = t.duplicate::text
   AND ev.detail->>'alias_created_id' = a.id::text;

-- 2. Az áldozat aliasainak visszaállítása (eldobottak újra beszúrva).
INSERT INTO identity.alias
  (id, entity_id, alias, lang, country_code, gender, age_group, branch,
   status, method, evidence_observation_id, reviewed_by, reviewed_at, created_at)
SELECT (x->>'id')::uuid,
       t.duplicate,
       x->>'alias',
       x->>'lang',
       x->>'country_code',
       x->>'gender',
       x->>'age_group',
       x->>'branch',
       x->>'status',
       x->>'method',
       NULLIF(x->>'evidence_observation_id', '')::uuid,
       x->>'reviewed_by',
       (x->>'reviewed_at')::timestamptz,
       COALESCE((x->>'created_at')::timestamptz, now())
  FROM pg_temp.target t, jsonb_array_elements(t.payload->'aliases') x
 WHERE NOT EXISTS (SELECT 1 FROM identity.alias a WHERE a.id = (x->>'id')::uuid)
ON CONFLICT DO NOTHING;

-- 3. Az átmozgatott aliasok visszaadása az áldozatnak.
UPDATE identity.alias a
   SET entity_id = t.duplicate
  FROM pg_temp.target t, jsonb_array_elements(t.payload->'aliases') x
 WHERE a.id = (x->>'id')::uuid
   AND a.entity_id = t.survivor;

-- 4. A forrás-refek visszaadása.
UPDATE identity.source_entity_ref r
   SET entity_id = t.duplicate
  FROM pg_temp.target t, jsonb_array_elements(t.payload->'refs') x
 WHERE r.id = (x->>'id')::uuid
   AND r.entity_id = t.survivor;

-- 5. A meccsek referee_entity_id-jának visszaállítása.
UPDATE core.match m
   SET referee_entity_id = t.duplicate
  FROM pg_temp.target t, jsonb_array_elements(t.payload->'match_ids') x
 WHERE m.id = (x #>> '{}')::uuid
   AND m.referee_entity_id = t.survivor;

-- 6. Az áldozat entitás sorának visszaállítása az archív payloadból.
UPDATE core.entity e
   SET canonical_name = t.payload->'entity'->>'canonical_name',
       country_id = NULLIF(t.payload->'entity'->>'country_id', '')::uuid,
       merged_into_id = NULLIF(t.payload->'entity'->>'merged_into_id', '')::uuid
  FROM pg_temp.target t
 WHERE e.id = t.duplicate;

-- 7. Audit.
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'referee_merge_restore', 'referee', t.survivor,
       jsonb_build_object('archive_id', t.archive_id,
                          'duplicate_entity_id', t.duplicate,
                          'note', 'referee merge visszaállítás archívumból')
  FROM pg_temp.target t;

COMMIT;
