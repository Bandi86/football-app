-- 2026-12-20 — Rollback: a női NB I csapat-identitás javítás visszavonása.
-- Policy: nb1-women-team-identity-2026-12-20
-- Alapból dry-run; élesítés: -v apply=true. Idempotens.
--
-- 1) a „Győr” reviewed alias törlése a Győri ETO (női) entitásról;
-- 2) az FTC (női) → Ferencváros (női) team-merge visszabontása a
--    01a29304-0663-751f-95a8-8ffb726888d3 archívumból: a beolvadó core.team
--    sor és entitás (merged_into_id=NULL) visszaállítása, a `ftc` tipplap
--    ref visszamozgatása, az archív alias visszaállítása, a merge-kori
--    „FTC” en import alias törlése. (Meccsek nem mozogtak: 0.)

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target_alias ON COMMIT DROP AS
SELECT a.entity_id, a.alias
  FROM identity.alias a
  JOIN ops.audit_event e ON e.action = 'identity_alias_add'
                        AND e.subject_kind = 'entity'
                        AND e.subject_id = a.entity_id
                        AND e.detail->>'policy' = 'nb1-women-team-identity-2026-12-20'
                        AND e.detail->>'alias' = a.alias
 WHERE a.entity_id = '01a26497-4db7-747e-9619-2befe947e2aa'::uuid
   AND a.alias = 'Győr' AND a.lang = 'hu' AND a.country_code = 'HU'
   AND a.reviewed_by = 'cli:2026-12-20-nb1-women'
   AND NOT EXISTS (
         SELECT 1 FROM ops.audit_event r
          WHERE r.action = 'identity_alias_remove'
            AND r.subject_kind = 'entity'
            AND r.subject_id = a.entity_id
            AND r.detail->>'policy' = 'nb1-women-team-identity-2026-12-20'
            AND r.detail->>'alias' = a.alias
            AND r.created_at > e.created_at)
 LIMIT 1;

CREATE TEMP TABLE target_merge ON COMMIT DROP AS
SELECT ar.id AS archive_id, ar.survivor_entity_id, ar.duplicate_entity_id, ar.payload
  FROM ops.entity_merge_archive ar
 WHERE ar.id = '01a29304-0663-751f-95a8-8ffb726888d3'::uuid
   AND ar.survivor_entity_id = '01a26497-4e85-751c-814f-a3e521ec44be'::uuid
   AND ar.duplicate_entity_id = '01a207c3-aedb-764c-8fbe-aca10e2fbc07'::uuid
   AND EXISTS (
         SELECT 1 FROM core.entity e
          WHERE e.id = ar.duplicate_entity_id
            AND e.merged_into_id = ar.survivor_entity_id)
   AND NOT EXISTS (
         SELECT 1 FROM ops.audit_event r
          WHERE r.action = 'team_merge_rollback'
            AND r.subject_kind = 'team'
            AND r.subject_id = ar.survivor_entity_id
            AND r.detail->>'archive_id' = ar.id::text);

\echo '== ÖSSZESÍTŐ =='
SELECT (SELECT count(*) FROM target_alias) AS alias_torles,
       (SELECT count(*) FROM target_merge) AS merge_visszabontas;

\if :apply
-- 1) alias törlése
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_alias_remove', 'entity', t.entity_id,
       jsonb_build_object(
         'policy', 'nb1-women-team-identity-2026-12-20',
         'alias', t.alias,
         'reason', 'rollback: a hozzáadott „Győr” reviewed alias törlése a Győri ETO (női) entitásról'),
       now()
  FROM target_alias t;

DELETE FROM identity.alias a
 USING target_alias t
 WHERE a.entity_id = t.entity_id AND a.alias = t.alias
   AND a.reviewed_by = 'cli:2026-12-20-nb1-women';

-- 2) team-merge visszabontása
INSERT INTO core.team
SELECT * FROM jsonb_populate_record(
       null::core.team,
       (SELECT payload->'team' FROM target_merge))
ON CONFLICT (id) DO NOTHING;

UPDATE core.entity e
   SET merged_into_id = NULL
  FROM target_merge t
 WHERE e.id = t.duplicate_entity_id;

UPDATE identity.source_entity_ref r
   SET entity_id = t.duplicate_entity_id
  FROM target_merge t
  JOIN ops.source s ON s.code = 'tipplap'
 WHERE r.source_id = s.id AND r.entity_kind = 'team' AND r.source_entity_id = 'ftc'
   AND r.entity_id = t.survivor_entity_id;

-- az archívumból visszaállított alias(ok) visszamozgatása a beolvadóhoz
UPDATE identity.alias a
   SET entity_id = t.duplicate_entity_id
  FROM target_merge t
 WHERE a.entity_id = t.survivor_entity_id
   AND a.id IN (SELECT (x->>'id')::uuid FROM jsonb_array_elements(t.payload->'aliases') x);

-- a merge-kori „FTC” en/import alias törlése a survivornál
DELETE FROM identity.alias a
 USING target_merge t
 WHERE a.entity_id = t.survivor_entity_id
   AND a.alias = 'FTC' AND a.lang = 'en' AND a.method = 'import'
   AND a.reviewed_by = 'cli:s26e';

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_merge_rollback', 'team', t.survivor_entity_id,
       jsonb_build_object(
         'policy', 'nb1-women-team-identity-2026-12-20',
         'archive_id', t.archive_id,
         'duplicate_entity_id', t.duplicate_entity_id,
         'reason', 'rollback: az FTC (női) → Ferencváros (női) team-merge visszabontása az entity_merge_archive archívumból'),
       now()
  FROM target_merge t;

\echo '== UTÓELLENŐRZÉS =='
SELECT e.id, e.canonical_name, e.merged_into_id,
       (SELECT count(*) FROM core.team t WHERE t.entity_id = e.id) AS team_sor
  FROM core.entity e
 WHERE e.id IN ('01a26497-4e85-751c-814f-a3e521ec44be'::uuid,
                '01a207c3-aedb-764c-8fbe-aca10e2fbc07'::uuid);

SELECT r.source_entity_id, e.canonical_name, r.status
  FROM identity.source_entity_ref r
  JOIN ops.source s ON s.id = r.source_id AND s.code = 'tipplap'
  JOIN core.entity e ON e.id = r.entity_id
 WHERE r.entity_kind = 'team' AND r.source_entity_id = 'ftc';

SELECT a.alias, a.lang, a.reviewed_by, e.canonical_name
  FROM identity.alias a
  JOIN core.entity e ON e.id = a.entity_id
 WHERE a.entity_id IN ('01a26497-4e85-751c-814f-a3e521ec44be'::uuid,
                       '01a207c3-aedb-764c-8fbe-aca10e2fbc07'::uuid,
                       '01a26497-4db7-747e-9619-2befe947e2aa'::uuid)
 ORDER BY e.canonical_name, a.alias, a.lang;

COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
