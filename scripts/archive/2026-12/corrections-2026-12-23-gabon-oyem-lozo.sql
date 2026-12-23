-- 2026-12-23 — Gabon: forebet `US Oyem` (13227) a Union Sportive d'Oyem entitásra,
-- valamint a Lozo merge után maradt duplikált pending `Lozo` alias elutasítása.
-- Policy: gabon-oyem-lozo-relink-2026-12-23
--
-- PROBLÉMA
--   A forebet `US Oyem` (forebet:13227) csapat a `linker.rs` 4. lépésében a
--   `fold_name_without_club_tokens` kulccsal (`US`/`AC` klub-szó levágása után
--   mindkettő `oyem`) a `Oyem AC` entitásra linkelt. A `Valódi Oyem`:
--   a `US Oyem` a `Union Sportive d'Oyem` forrásneve, míg az `Oyem AC` külön
--   gaboni klub (2026-12-20-án egymás ellen játszottak). A linkelés miatt a
--   2026-12-23-i forebet fixture `Oyem AC` vendéggel jött létre.
--   Emellett a `Lozo Sport FC` -> `Lozo` merge után a Lozo entitáson maradt
--   egy `Lozo` pending alias (a reviewed `Lozo` alias duplikátuma, kontextus
--   nélkül), amelyet a linker nem használ, de zajt kelt.
--
-- BIZONYÍTÉK
--   - research 2026-12-22 event `fb2568265`: forebet:2568265 `FC 105 Libreville`
--     vs `US Oyem` (forebet:13227), country_code=GAB, male/senior/senior.
--   - `Union Sportive d'Oyem` (01a220db-1b49-71c2-96ce-269d5167f497) aktív,
--     GA/male/senior/senior, ref `research:livescore:225133`.
--   - `Oyem AC` (01a220db-2534-7182-9361-1abb5dfa06bf) külön klub, ref
--     `research:livescore:394962`.
--   - `forebet:13227`-hez nincs aktív source_entity_ref és nincs reviewed alias.
--   - Lozo pending alias (`01a29e87-042f-7369-9755-3b3e6d946a8d`) a Lozo
--     entitáson (a merge után), a Lozo entitásnak már van reviewed `Lozo`
--     aliasa (GA/male/senior/senior).
--
-- HATÓKÖR
--   identity.alias: 1 reviewed alias beszúrása (`US Oyem` -> Union Sportive
--     d'Oyem), 1 pending alias elutasítása (`Lozo`).
--   identity.source_entity_ref: 1 ref beszúrása (`research:forebet:13227` ->
--     Union Sportive d'Oyem, manual_review).
--   ops.audit_event: `identity_alias_add`, `identity_ref_link`, `alias_reject`.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/corrections-2026-12-23-gabon-oyem-lozo.sql
--   Íráshoz: ugyanez -v apply=true
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-23-gabon-oyem-lozo.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
SET LOCAL search_path = public, core, ops, identity;

DO $$
DECLARE
  n int;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM core.entity e
    JOIN core.team t ON t.entity_id = e.id
    JOIN core.country c ON c.id = t.country_id AND c.code = 'GA'
    WHERE e.id = '01a220db-1b49-71c2-96ce-269d5167f497'::uuid
      AND e.kind = 'team' AND e.merged_into_id IS NULL
      AND t.gender = 'male' AND t.age_group = 'senior' AND t.branch = 'senior'
  ) THEN
    RAISE EXCEPTION 'előfeltétel: a Union Sportive d''Oyem entitás nem GA/male/senior/senior';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM core.entity e
    WHERE e.id = '01a220db-1f73-736d-87ba-ee1d14ed5069'::uuid
      AND e.kind = 'team' AND e.merged_into_id IS NULL
  ) THEN
    RAISE EXCEPTION 'előfeltétel: a Lozo entitás nem aktív';
  END IF;
  IF EXISTS (
    SELECT 1 FROM identity.alias
    WHERE entity_id = '01a220db-1b49-71c2-96ce-269d5167f497'::uuid
      AND alias = 'US Oyem' AND country_code = 'GA'
      AND gender = 'male' AND age_group = 'senior' AND branch = 'senior'
  ) THEN
    RAISE EXCEPTION 'előfeltétel: az US Oyem reviewed alias már létezik';
  END IF;
  IF EXISTS (
    SELECT 1 FROM identity.alias
    WHERE fold_name(alias) = fold_name('US Oyem') AND status = 'reviewed'
      AND entity_id <> '01a220db-1b49-71c2-96ce-269d5167f497'::uuid
  ) THEN
    RAISE EXCEPTION 'előfeltétel: más entitáson már van reviewed US Oyem alias';
  END IF;
  IF EXISTS (
    SELECT 1 FROM identity.source_entity_ref r
    JOIN ops.source s ON s.id = r.source_id
    WHERE s.code = 'research' AND r.entity_kind = 'team'
      AND r.source_entity_id = 'forebet:13227'
  ) THEN
    RAISE EXCEPTION 'előfeltétel: a forebet:13227 source_entity_ref már létezik';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM identity.alias
    WHERE id = '01a29e87-042f-7369-9755-3b3e6d946a8d'::uuid
      AND entity_id = '01a220db-1f73-736d-87ba-ee1d14ed5069'::uuid
      AND alias = 'Lozo' AND status = 'pending'
  ) THEN
    RAISE EXCEPTION 'előfeltétel: a Lozo pending alias nem található';
  END IF;
END $$;

-- 1) reviewed alias `US Oyem` a Union Sportive d'Oyem entitásra
INSERT INTO identity.alias
       (id, entity_id, alias, lang, country_code, gender, age_group, branch,
        status, method, evidence_observation_id, reviewed_by, reviewed_at)
VALUES (gen_random_uuid(), '01a220db-1b49-71c2-96ce-269d5167f497'::uuid,
        'US Oyem', 'und', 'GA', 'male', 'senior', 'senior',
        'reviewed', 'manual_review', '01a2a19a-c3aa-7562-a654-56828b08d80f'::uuid,
        'cli:gabon-relink-2026-12-23', now());

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'identity_alias_add', 'entity',
       '01a220db-1b49-71c2-96ce-269d5167f497'::uuid,
       jsonb_build_object(
         'policy', 'gabon-oyem-lozo-relink-2026-12-23',
         'alias', 'US Oyem',
         'entity', 'Union Sportive d''Oyem',
         'scope', jsonb_build_object('country_code', 'GA', 'gender', 'male',
                                     'age_group', 'senior', 'branch', 'senior'),
         'evidence_observation_id', '01a2a19a-c3aa-7562-a654-56828b08d80f',
         'reason', 'forebet:13227 US Oyem a klub-szó levágó exact kulccsal tévesen az Oyem AC-ra linkelt; a US Oyem a Union Sportive d''Oyem forrásneve, reviewed alias + ref biztosítja a determinisztikus feloldást'
       );

-- 2) research source_entity_ref forebet:13227 -> Union Sportive d'Oyem
INSERT INTO identity.source_entity_ref
       (id, source_id, entity_kind, source_entity_id, entity_id, method,
        confidence, status, reviewed_by, evidence_observation_id)
SELECT gen_random_uuid(), s.id, 'team', 'forebet:13227',
       '01a220db-1b49-71c2-96ce-269d5167f497'::uuid,
       'manual_review', 1.000, 'active', 'cli:gabon-relink-2026-12-23',
       '01a2a19a-c3aa-7562-a654-56828b08d80f'::uuid
  FROM ops.source s WHERE s.code = 'research';

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'identity_ref_link', 'source_entity_ref',
       r.id,
       jsonb_build_object(
         'policy', 'gabon-oyem-lozo-relink-2026-12-23',
         'source', 'research', 'source_entity_id', 'forebet:13227',
         'entity_id', '01a220db-1b49-71c2-96ce-269d5167f497',
         'entity', 'Union Sportive d''Oyem',
         'method', 'manual_review',
         'evidence_observation_id', '01a2a19a-c3aa-7562-a654-56828b08d80f',
         'reason', 'forebet US Oyem forrásazonosító kötése a helyes gaboni klubhoz'
       )
  FROM identity.source_entity_ref r
 WHERE r.source_entity_id = 'forebet:13227' AND r.entity_kind = 'team';

-- 3) Lozo merge után maradt pending `Lozo` alias elutasítása
WITH old AS (
  SELECT a.id, a.entity_id, a.alias, to_jsonb(a) AS old_row
    FROM identity.alias a
   WHERE a.id = '01a29e87-042f-7369-9755-3b3e6d946a8d'::uuid
     AND a.status = 'pending'
   FOR UPDATE
), upd AS (
  UPDATE identity.alias a
     SET status = 'rejected',
         reviewed_by = 'cli:gabon-relink-2026-12-23',
         reviewed_at = now()
    FROM old
   WHERE a.id = old.id
  RETURNING a.id, old.entity_id, old.alias, old.old_row
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'alias_reject', 'alias', upd.id,
       jsonb_build_object(
         'policy', 'gabon-oyem-lozo-relink-2026-12-23',
         'alias', upd.alias,
         'entity', 'Lozo',
         'reason', 'a Lozo Sport FC -> Lozo merge után átkerült pending Lozo alias duplikátuma az entitás reviewed Lozo aliasának; kontextus nélküli, nem használt sor elutasítása',
         'old_row', upd.old_row
       )
  FROM upd;

\echo '== UTÓELLENŐRZÉS =='
SELECT a.id, a.entity_id, e.canonical_name, a.alias, a.status, a.method, a.reviewed_by
  FROM identity.alias a JOIN core.entity e ON e.id = a.entity_id
 WHERE (a.entity_id = '01a220db-1b49-71c2-96ce-269d5167f497'::uuid AND a.alias = 'US Oyem')
    OR a.id = '01a29e87-042f-7369-9755-3b3e6d946a8d'::uuid;
SELECT r.source_entity_id, r.entity_id, r.method, r.status
  FROM identity.source_entity_ref r
  JOIN ops.source s ON s.id = r.source_id
 WHERE s.code = 'research' AND r.source_entity_id = 'forebet:13227';

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás (add -v apply=true)' AS uzenet;
ROLLBACK;
\endif
