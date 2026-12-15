-- 2026-12-10 — A három kimaradt alias-pár döntése
--
-- DÖNTÉS
-- 1. `Leverkusen` -> `Leverkusen N`  **reviewed aliast kap**, női hatókörrel.
--    Ok: a forrás-sor (review_queue 01a207c2) kontextusa
--    {gender: female, branch: women, country_code: DE}; a férfi alias
--    (`Leverkusen` -> `Leverkusen`, male/senior/DE) már létezik, és a linker
--    kontextus szerint szűr, ezért a két alias nem ütközik.
-- 2. `RFC Seraing (1904-1996)` -> `RFC Seraing`  **nem kap aliast**.
--    Ok: az évszámos zárójel más korszakot jelöl (a klub 1996-ban megszűnt);
--    az alias összemosná a történelmi klubot a maival.
-- 3. `Rotor Volgograd (1929-2005)` -> `Rotor Volgograd`  **nem kap aliast**.
--    Ugyanaz: más korszak, az alias téves összevonást okozna.
-- A 2. és 3. pár a review-sorban marad (pending), hogy később külön entitás
-- vagy lezárás döntés szülessen.
--
-- IDEMPOTENCIA
-- A beszúrás ON CONFLICT DO NOTHING; az audit csak akkor íródik, ha az alias
-- sor tényleg bekerült (új sor).
--
-- VISSZAÁLLÍTÁS
--   DELETE FROM identity.alias WHERE reviewed_by='alias-review-2026-12-10';
--   DELETE FROM ops.audit_event
--    WHERE action='identity_alias_add'
--      AND detail->>'batch'='alias-review-2026-12-10';

BEGIN;

CREATE TEMP TABLE plan ON COMMIT DROP AS
SELECT e.id AS entity_id, e.canonical_name,
       'Leverkusen'::text AS alias, 'und'::text AS lang,
       'DE'::text AS country_code, 'female'::text AS gender,
       'senior'::text AS age_group, 'women'::text AS branch
  FROM core.entity e
 WHERE e.kind='team' AND e.merged_into_id IS NULL
   AND e.canonical_name = 'Leverkusen N';

\echo '=== DRY-RUN: beszúrandó alias ==='
SELECT canonical_name, alias, gender, branch, country_code FROM plan;

INSERT INTO identity.alias
       (id, entity_id, alias, lang, country_code, gender, age_group, branch,
        status, method, reviewed_by, reviewed_at)
SELECT gen_random_uuid(), p.entity_id, p.alias, p.lang, p.country_code,
       p.gender, p.age_group, p.branch, 'reviewed', 'manual_review',
       'alias-review-2026-12-10', now()
  FROM plan p
 WHERE NOT EXISTS (
        SELECT 1 FROM identity.alias a
         WHERE a.entity_id = p.entity_id AND a.alias = p.alias
           AND a.lang = p.lang AND a.country_code IS NOT DISTINCT FROM p.country_code
           AND a.gender IS NOT DISTINCT FROM p.gender
           AND a.age_group IS NOT DISTINCT FROM p.age_group
           AND a.branch IS NOT DISTINCT FROM p.branch)
 RETURNING entity_id, alias, gender, branch, country_code;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'identity_alias_add', 'entity', a.entity_id,
       jsonb_build_object(
         'batch', 'alias-review-2026-12-10',
         'alias', a.alias,
         'entity', 'Leverkusen N',
         'scope', jsonb_build_object('country_code', a.country_code,
                                     'gender', a.gender,
                                     'age_group', a.age_group,
                                     'branch', a.branch),
         'reason', 'női forrás-rekord; a férfi alias külön hatókörben marad',
         'review_queue_id', '01a207c2-5be9-7347-8d56-2e59b2679ea5')
  FROM identity.alias a
 WHERE a.reviewed_by = 'alias-review-2026-12-10'
   AND NOT EXISTS (
        SELECT 1 FROM ops.audit_event x
         WHERE x.action = 'identity_alias_add'
           AND x.detail->>'batch' = 'alias-review-2026-12-10'
           AND x.subject_id = a.entity_id);

COMMIT;

\echo '=== ELLENŐRZÉS ==='
SELECT a.alias, e.canonical_name, a.status, a.gender, a.branch, a.reviewed_by
  FROM identity.alias a JOIN core.entity e ON e.id = a.entity_id
 WHERE a.reviewed_by = 'alias-review-2026-12-10';
