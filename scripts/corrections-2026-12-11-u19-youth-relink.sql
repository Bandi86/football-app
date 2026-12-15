-- 2026-12-11 — Faroe Islands U19 / Lithuania U19 / Ukraine U19: döntés + relink
--
-- DÖNTÉS
-- A dry-run (docs/superpowers/plans/2026-12-10-team-ref-repair.md, 10.7) három
-- klasztert jelölt „két youth jelöltesnek”: Faroe Islands U19, Lithuania U19,
-- Ukraine U19. Az audit szerint ezek NEM duplikátumok:
--
--   csapat                | nem    | ág     | forrás    | létrehozva
--   ----------------------+--------+--------+-----------+--------------------
--   Faroe Islands U19     | male   | youth  | research  | 2026-11-17
--   Faroe Islands U19     | female | women  | soccerway | 2026-11-24
--   Lithuania U19         | male   | youth  | research  | 2026-11-17
--   Lithuania U19         | female | women  | soccerway | 2026-11-24
--   Ukraine U19           | male   | youth  | research  | 2026-11-17
--   Ukraine U19           | female | women  | soccerway | 2026-11-24
--
-- A két sor két külön válogatott (férfi U19 és női U19), külön forrás-oldallal
-- (Wh6VxEJ0 / 6XL3Bqvb / 2BZoCiir szemben juMFspbh / bFQ5DLjh / OzJvpkU3).
-- Ezért MERGE NEM TÖRTÉNIK: a merge más nemű és más ágú csapatot vonna össze,
-- és a `merge_team` kontextus-őre ezt el is utasítaná. A döntést audit rögzíti.
--
-- A „15 ref” a dry-runban 15 review_queue sor volt; ezek 4 különböző aktív
-- team-refre vezethetők vissza (a review-sorok többszörözöttek):
--
--   source_entity_id | ref (aktív)                          | mostani cél | helyes cél
--   -----------------+--------------------------------------+-------------+-------------------
--   Wh6VxEJ0         | 01a1e8a9-88d8-71af-8970-19a4ab6f8dea | Azerbaijan  | Faroe Islands U19 (male)
--   6XL3Bqvb         | 01a1e8a9-88d3-76a9-8486-641c4135ef81 | Lithuania   | Lithuania U19 (male)
--   2BZoCiir         | 01a1e8a9-88d4-772c-910e-eeadf5d5d341 | Ukraine     | Ukraine U19 (male)
--   Kt3jc6fh         | 01a1e8a9-88d0-736e-90d9-3af47ee9295a | Germany     | Germany (változatlan)
--
-- A negyedik sor (Kt3jc6fh) Németország U19 oldala; a „Lithuania U19” nevet
-- csak a fixture másik oldala miatt kapta, ezért NEM relinkeljük. A női U19
-- entitások refjei külön source_entity_id-k (juMFspbh, bFQ5DLjh, OzJvpkU3),
-- azok már helyesen a női entitásra mutatnak, és érintetlenek maradnak.
--
-- Bizonyíték a relinkhez: a review_queue.context mindhárom sornál
-- {gender: male, age_group: youth, country_code: FO/LT/UA}, a ref jelenlegi
-- célja senior férfi válogatott, a cél pedig pontosan az `<Ország> U19`
-- férfi youth entitás (nincs merge, ország egyezik).
--
-- IDEMPOTENCIA
-- A frissítés `entity_id <> új` feltétellel fut, ismételt futtatás 0 sor;
-- az audit csak a ténylegesen átírt sorokra ír (RETURNING).
--
-- VISSZAÁLLÍTÁS
--   BEGIN;
--   UPDATE identity.source_entity_ref r
--      SET entity_id = (a.detail->>'old_entity_id')::uuid
--     FROM ops.audit_event a
--    WHERE a.action = 'identity_ref_relink'
--      AND a.detail->>'batch' = 'u19-youth-relink-2026-12-11'
--      AND r.id = a.subject_id
--      AND r.entity_id = (a.detail->>'new_entity_id')::uuid;
--   DELETE FROM ops.audit_event
--    WHERE detail->>'batch' = 'u19-youth-relink-2026-12-11';
--   COMMIT;

BEGIN;

CREATE TEMP TABLE plan ON COMMIT DROP AS
SELECT * FROM (VALUES
  ('Wh6VxEJ0', '01a1e8a9-88d8-71af-8970-19a4ab6f8dea'::uuid,
   '01a1e8a9-88d8-71af-8970-19a3881d9b22'::uuid,
   '01a1e3ca-1873-7685-9c9b-01a69cf56283'::uuid),
  ('6XL3Bqvb', '01a1e8a9-88d3-76a9-8486-641c4135ef81'::uuid,
   '01a1e8a9-88d2-70a8-9b0d-966d5f4cc75d'::uuid,
   '01a1e3ca-18ad-7443-8016-3db79e46f438'::uuid),
  ('2BZoCiir', '01a1e8a9-88d4-772c-910e-eeadf5d5d341'::uuid,
   '01a1e8a9-88d4-772c-910e-eeaca4f61260'::uuid,
   '01a1e88c-19dc-70f7-a895-6ea443ea574e'::uuid)
) AS v(source_entity_id, ref_id, new_entity_id, old_entity_id);

DO $$
DECLARE
    refs_total int;
    refs_ok int;
BEGIN
    SELECT count(*) INTO refs_total FROM plan p
      JOIN identity.source_entity_ref r ON r.id = p.ref_id
      JOIN ops.source s ON s.id = r.source_id AND s.code = 'soccerway'
     WHERE r.status = 'active'
       AND r.source_entity_id = p.source_entity_id;

    SELECT count(*) INTO refs_ok FROM plan p
      JOIN identity.source_entity_ref r ON r.id = p.ref_id
      JOIN core.entity e ON e.id = p.new_entity_id AND e.kind = 'team'
                        AND e.merged_into_id IS NULL
      JOIN core.team t ON t.entity_id = e.id AND t.gender = 'male'
                      AND t.age_group = 'youth'
     WHERE r.status = 'active'
       AND r.source_entity_id = p.source_entity_id;

    IF refs_total <> 3 OR refs_ok <> 3 THEN
        RAISE EXCEPTION 'Előfeltétel hiba: elvárt 3 aktív soccerway ref és 3 érvényes cél, talált: % / %',
            refs_total, refs_ok;
    END IF;

    IF EXISTS (
        SELECT 1 FROM identity.source_entity_ref r JOIN plan p ON p.ref_id = r.id
         WHERE r.entity_id NOT IN (p.old_entity_id, p.new_entity_id)
    ) THEN
        RAISE EXCEPTION 'Valamelyik ref időközben más entitásra mutat; állj meg.';
    END IF;
END $$;

WITH moved AS (
    UPDATE identity.source_entity_ref r
       SET entity_id = p.new_entity_id
      FROM plan p
     WHERE r.id = p.ref_id
       AND r.status = 'active'
       AND r.entity_id = p.old_entity_id
    RETURNING r.id, r.source_id, r.source_entity_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'identity_ref_relink', 'source_entity_ref', m.id,
       jsonb_build_object(
         'batch', 'u19-youth-relink-2026-12-11',
         'reason', 'U19 youth klaszter: a ref senior férfi válogatottra mutatott; a forrás kontextusa male/youth, a helyes cél a férfi U19 entitás.',
         'evidence', jsonb_build_array(
            'review_queue.context.gender=male',
            'review_queue.context.age_group=youth',
            'target.team.gender=male, age_group=youth, country_code egyezik'),
         'cluster', p.new_entity_id,
         'source_id', m.source_id,
         'source_entity_id', m.source_entity_id,
         'old_entity_id', p.old_entity_id,
         'new_entity_id', p.new_entity_id,
         'old_name', (SELECT e.canonical_name FROM core.entity e WHERE e.id = p.old_entity_id),
         'new_name', (SELECT e.canonical_name FROM core.entity e WHERE e.id = p.new_entity_id))
  FROM moved m
  JOIN plan p ON p.ref_id = m.id;

-- A merge elmaradásának auditált rögzítése (klaszterenként 1 sor).
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'identity_duplicate_decision', 'entity', p.new_entity_id,
       jsonb_build_object(
         'batch', 'u19-youth-relink-2026-12-11',
         'decision', 'keep_separate',
         'reason', 'A két azonos nevű youth entitás nem duplikátum: férfi U19 és női U19 válogatott, külön forrás-oldallal. Merge nem történik.',
         'evidence', jsonb_build_object(
            'male_entity', p.new_entity_id,
            'female_entity', p.female_id,
            'male_source', 'research (livescore)',
            'female_source', 'soccerway (women)'))
  FROM (
    VALUES
      ('01a1e8a9-88d8-71af-8970-19a3881d9b22'::uuid, '01a20cb7-7d8e-7119-b39f-ef613f5ed697'::uuid),
      ('01a1e8a9-88d2-70a8-9b0d-966d5f4cc75d'::uuid, '01a20cb7-82c9-7748-b6bc-89350ee9614f'::uuid),
      ('01a1e8a9-88d4-772c-910e-eeaca4f61260'::uuid, '01a20cb7-8942-71f4-aff1-377760958d8c'::uuid)
  ) AS p(new_entity_id, female_id)
 WHERE NOT EXISTS (
    SELECT 1 FROM ops.audit_event a
     WHERE a.action = 'identity_duplicate_decision'
       AND a.detail->>'batch' = 'u19-youth-relink-2026-12-11'
       AND a.subject_id = p.new_entity_id);

COMMIT;

\echo '=== ELLENŐRZÉS: refek ==='
SELECT r.source_entity_id, e.canonical_name, t.gender,
       (r.entity_id = '01a1e8a9-88d8-71af-8970-19a3881d9b22'::uuid
        OR r.entity_id IN ('01a1e8a9-88d2-70a8-9b0d-966d5f4cc75d'::uuid,
                           '01a1e8a9-88d4-772c-910e-eeaca4f61260'::uuid)) AS ok
  FROM identity.source_entity_ref r
  JOIN core.entity e ON e.id = r.entity_id
  JOIN core.team t ON t.id = e.id
 WHERE r.source_entity_id IN ('Wh6VxEJ0', '6XL3Bqvb', '2BZoCiir', 'Kt3jc6fh')
 ORDER BY 1;

\echo '=== ELLENŐRZÉS: maradt rossz ref (markeres név, senior cél) ==='
SELECT count(*) AS bad_refs
  FROM identity.source_entity_ref r
  JOIN core.entity e ON e.id = r.entity_id
  JOIN core.team t ON t.id = e.id
 WHERE r.status = 'active' AND t.age_group = 'senior'
   AND r.source_entity_id IN ('Wh6VxEJ0', '6XL3Bqvb', '2BZoCiir')
   AND e.canonical_name !~* 'u19';

\echo '=== AUDIT ==='
SELECT action, count(*) FROM ops.audit_event
 WHERE detail->>'batch' = 'u19-youth-relink-2026-12-11' GROUP BY 1 ORDER BY 1;
