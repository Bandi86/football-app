-- 2026-12-18 — Pumas UNAM (női) és a Liga MX Femenil országának javítása XX -> MX.
-- Policy: pumas-ligamx-femenil-country-2026-12-18
--
-- PROBLÉMA
--   A mexikói női liga kanonikus verseny-entitása (Liga MX Femenil,
--   01a208e9-6c9f-76da-a452-4624f93d2191) és a 2026-12-12-i / 2026-12-15-i
--   América–Pumas UNAM meccsekhez létrejött duplikált Pumas UNAM entitás
--   (01a28812-2425-7796-8c4c-72c31285974c) országa XX. A párjuk Amerika
--   (MX), a szezon Apertura verseny MX, és a Pumas női kanonikus csapata
--   (01a2554e-c76e-701c-84e2-886cfe762fff) MX országú.
--
--   Az entitás-merge guardja azonos országot követel, ezért a két XX -> MX
--   javítást a merge-ek előtt kell elvégezni.
--
-- HATÓKÖR
--   core.competition.country_id (1 sor)
--   core.team.country_id + core.entity.country_id (1 csapat)
--   ops.audit_event (competition_country_correction, team_country_correction,
--   entity_country_correction; old_row másolattal).
--   Semmi máshoz nem nyúl.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>          (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl>  (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-18-pumas-country.sql
--   (a verseny/csapat merge-ek előtt; merge után az ops.entity_merge_archive
--   és a merge-rollback szükséges hozzá).

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

CREATE TEMP TABLE target_comp ON COMMIT DROP AS
SELECT c.id, c.entity_id, c.name
  FROM core.competition c
  JOIN core.country co ON co.id = c.country_id AND co.code = 'XX'
 WHERE c.id = '01a208e9-6c9f-76da-a452-4624f93d2191'::uuid
   AND c.name = 'Liga MX Femenil'
   AND NOT EXISTS (
       SELECT 1 FROM core.entity e WHERE e.id = c.entity_id AND e.merged_into_id IS NOT NULL
   );

CREATE TEMP TABLE target_team ON COMMIT DROP AS
SELECT t.id, t.entity_id, t.name
  FROM core.team t
  JOIN core.country co ON co.id = t.country_id AND co.code = 'XX'
 WHERE t.id = '01a28812-2425-7796-8c4c-72c31285974c'::uuid
   AND t.name = 'Pumas UNAM'
   AND t.gender = 'female'
   AND NOT EXISTS (
       SELECT 1 FROM core.entity e WHERE e.id = t.entity_id AND e.merged_into_id IS NOT NULL
   );

DO $$
DECLARE
    n_comp int;
    n_team int;
    mx_id  uuid;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM core.country WHERE code = 'MX') THEN
        RAISE EXCEPTION 'előfeltétel: nincs MX ország-sor';
    END IF;
    SELECT count(*) INTO n_comp FROM target_comp;
    IF n_comp <> 1 THEN
        RAISE EXCEPTION 'előfeltétel: 1 XX országú Liga MX Femenil sor várt, talált: %', n_comp;
    END IF;
    SELECT count(*) INTO n_team FROM target_team;
    IF n_team <> 1 THEN
        RAISE EXCEPTION 'előfeltétel: 1 XX országú Pumas UNAM (női) sor várt, talált: %', n_team;
    END IF;
    SELECT id INTO mx_id FROM core.country WHERE code = 'MX';

    -- A pár Európa/América MX országú kell legyen, és a Pumas női kanonikus párja MX.
    IF NOT EXISTS (
        SELECT 1 FROM core.team t JOIN core.country c ON c.id = t.country_id AND c.code = 'MX'
         WHERE t.id = '01a2554e-c76e-701c-84e2-886cfe762fff'::uuid
    ) THEN
        RAISE EXCEPTION 'előfeltétel: a kanonikus Pumas női csapat nem MX';
    END IF;
END $$;

-- verseny országa
WITH old AS (
  SELECT c.id, to_jsonb(c) AS old_row FROM core.competition c
   WHERE c.id IN (SELECT id FROM target_comp)
), upd AS (
  UPDATE core.competition c
     SET country_id = (SELECT id FROM core.country WHERE code = 'MX')
    FROM old o WHERE c.id = o.id
   RETURNING c.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'competition_country_correction', 'competition', u.id,
       jsonb_build_object(
           'policy', 'pumas-ligamx-femenil-country-2026-12-18',
           'old_country', 'XX',
           'new_country', 'MX',
           'evidence', 'mexikói női liga (Liga MX Femenil); a 2026/27 Apertura verseny MX, a benne szereplő América (MX) és a kanonikus Pumas női (MX) is mexikói',
           'old_row', o.old_row
       ), now()
  FROM upd u JOIN old o ON o.id = u.id;

-- csapat országa
WITH old AS (
  SELECT t.id, to_jsonb(t) AS old_row FROM core.team t
   WHERE t.id IN (SELECT id FROM target_team)
), upd AS (
  UPDATE core.team t
     SET country_id = (SELECT id FROM core.country WHERE code = 'MX')
    FROM old o WHERE t.id = o.id
   RETURNING t.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction', 'team', u.id,
       jsonb_build_object(
           'policy', 'pumas-ligamx-femenil-country-2026-12-18',
           'to_cc', 'MX',
           'evidence', 'Pumas UNAM (női) = Pumas de la Universidad Nacional Autonoma de Mexico (01a2554e-c76e-701c-84e2-886cfe762fff, MX): azonos 2026-12-12 América 2:2 és 2026-12-15 0:4 meccsek',
           'old_row', o.old_row
       ), now()
  FROM upd u JOIN old o ON o.id = u.id;

-- entitás országa (a csapat-sorral együtt)
WITH old AS (
  SELECT e.id, to_jsonb(e) AS old_row FROM core.entity e
   WHERE e.id IN (SELECT entity_id FROM target_team)
), upd AS (
  UPDATE core.entity e
     SET country_id = (SELECT id FROM core.country WHERE code = 'MX')
    FROM old o WHERE e.id = o.id
   RETURNING e.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'entity_country_correction', 'entity', u.id,
       jsonb_build_object(
           'policy', 'pumas-ligamx-femenil-country-2026-12-18',
           'to_cc', 'MX',
           'evidence', 'Pumas UNAM (női) csapat-sor ország-javítása (pumas-ligamx-femenil-country-2026-12-18)',
           'old_row', o.old_row
       ), now()
  FROM upd u JOIN old o ON o.id = u.id;

DO $$
DECLARE
    comp_cc text;
    team_cc text;
    ent_cc  text;
BEGIN
    SELECT co.code INTO comp_cc FROM core.competition c LEFT JOIN core.country co ON co.id = c.country_id
     WHERE c.id = '01a208e9-6c9f-76da-a452-4624f93d2191';
    SELECT co.code INTO team_cc FROM core.team t LEFT JOIN core.country co ON co.id = t.country_id
     WHERE t.id = '01a28812-2425-7796-8c4c-72c31285974c';
    SELECT co.code INTO ent_cc FROM core.entity e LEFT JOIN core.country co ON co.id = e.country_id
     WHERE e.id = '01a28812-2425-7796-8c4c-72c31285974c';
    IF comp_cc IS DISTINCT FROM 'MX' OR team_cc IS DISTINCT FROM 'MX' OR ent_cc IS DISTINCT FROM 'MX' THEN
        RAISE EXCEPTION 'utóellenőrzés: országkód nem MX (verseny %, csapat %, entitás %)', comp_cc, team_cc, ent_cc;
    END IF;
END $$;

SELECT count(*) AS audit_sor
  FROM ops.audit_event
 WHERE detail->>'policy' = 'pumas-ligamx-femenil-country-2026-12-18';

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
