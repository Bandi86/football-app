-- 2026-12-20 — Női NB I csapat-identitás: a Tipplap „Győr” rövid név
-- reviewed aliasa a Győri ETO (női) entitásra (a `gy-r` forrás-ref a férfi
-- Győri ETO-ra mutat, ezért a női kontextusban a név+kontextus dönt).
-- Policy: nb1-women-team-identity-2026-12-20
--
-- HÁTTÉR
--   A 2026-11-23-i tipplap replay (S106) női NB I-re vonatkozó
--   megfigyelései:
--     * team_identity `gy-r` / „Győr” / HU / female / women
--       (01a207c2-45ee-71a5-a8b7-b911eb0dfb93)
--     * team_identity `ftc` / „FTC” / HU / female / women
--       (01a207c2-45ee-71a5-a8b7-b910d7af9fc0)
--   Az `ftc` női duplikátum-entitást (FTC, 01a207c3-aedb-…) 2026-12-20-án
--   merge-eltük a meglévő Ferencváros (női) entitásba
--   (footballctl identity merge-team --via-alias --apply, archive
--   01a29304-0663-751f-95a8-8ffb726888d3, audit `team_merge`); a `ftc`
--   tipplap ref és az „FTC” női alias átkerült a survivorra.
--   A `gy-r` tipplap ref viszont a férfi Győri ETO-ra mutat (helyes, a
--   férfi NB II/B csapatokhoz kell), ezért a női kontextusban a linker a
--   refet kihagyja (S318 kontextus-őr), és név+kontextus alapján keres.
--   A „Győr” névre a Győri ETO (női) entitáson eddig nem volt alias, ezért
--   a resolution NotFound → pending review lett volna (a meccs kimarad).
--
-- HATÓKÖR
--   identity.alias: 1 új reviewed sor a Győri ETO (női) entitásra
--     (`01a26497-4db7-747e-9619-2befe947e2aa`):
--     alias „Győr”, lang hu, HU, female/senior/women, manual_review,
--     evidence_observation_id = 01a207c2-45ee-71a5-a8b7-b911eb0dfb93.
--   ops.audit_event: identity_alias_add (policy, alias, scope, evidence).
--   Semmi máshoz nem nyúl.
--
-- IDEMPOTENCIA
--   Csak akkor ír, ha az alias még nincs meg és az audit még nincs meg;
--   második futás 0 írás.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-nb1-women-team-identity-fix.sql
--   (az alias törlése + az FTC női entitás-merge visszabontása az archívumból)

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT '01a26497-4db7-747e-9619-2befe947e2aa'::uuid AS entity_id,
       'Győr'::text AS alias,
       '01a207c2-45ee-71a5-a8b7-b911eb0dfb93'::uuid AS evidence_obs
  FROM core.team t
  JOIN core.country c ON c.id = t.country_id AND c.code = 'HU'
  JOIN stage.observation o ON o.id = '01a207c2-45ee-71a5-a8b7-b911eb0dfb93'::uuid
                          AND o.aspect = 'team_identity'
                          AND o.natural_key = 'gy-r'
                          AND o.normalized_payload->>'name' = 'Győr'
                          AND o.normalized_payload->>'gender' = 'female'
                          AND o.normalized_payload->>'branch' = 'women'
 WHERE t.entity_id = '01a26497-4db7-747e-9619-2befe947e2aa'::uuid
   AND t.name = 'Győri ETO (női)'
   AND t.gender = 'female' AND t.branch = 'women'
   AND NOT EXISTS (
         SELECT 1 FROM identity.alias a
          WHERE a.entity_id = t.entity_id AND a.alias = 'Győr'
            AND a.lang = 'hu' AND a.country_code = 'HU'
            AND a.gender = 'female' AND a.age_group = 'senior' AND a.branch = 'women');

DO $$
DECLARE
  n integer;
  applied integer;
BEGIN
  SELECT count(*) INTO n FROM target;
  SELECT count(*) INTO applied
    FROM ops.audit_event
   WHERE action = 'identity_alias_add'
     AND subject_kind = 'entity'
     AND subject_id = '01a26497-4db7-747e-9619-2befe947e2aa'::uuid
     AND detail->>'policy' = 'nb1-women-team-identity-2026-12-20'
     AND detail->>'alias' = 'Győr';
  IF n <> 1 AND applied = 0 THEN
    RAISE EXCEPTION 'előfeltétel: a Győri ETO (női) entitás/alias cél helyett % sor (eltérő állapot)', n;
  END IF;
END $$;

\echo '== CÉL =='
SELECT entity_id, alias, evidence_obs FROM target;

\if :apply
INSERT INTO identity.alias
       (id, entity_id, alias, lang, country_code, gender, age_group, branch,
        status, method, reviewed_by, reviewed_at, evidence_observation_id)
SELECT gen_random_uuid(), t.entity_id, t.alias, 'hu', 'HU', 'female', 'senior', 'women',
       'reviewed', 'manual_review', 'cli:2026-12-20-nb1-women', now(), t.evidence_obs
  FROM target t
ON CONFLICT DO NOTHING;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_alias_add', 'entity', a.entity_id,
       jsonb_build_object(
         'policy', 'nb1-women-team-identity-2026-12-20',
         'alias', a.alias,
         'scope', jsonb_build_object('country_code', 'HU', 'gender', 'female',
                                     'age_group', 'senior', 'branch', 'women'),
         'evidence_observation_id', a.evidence_observation_id,
         'note', 'Tipplap női NB I: a „Győr” rövid név a férfi Győri ETO-re mutató gy-r ref mellett a női kontextusban a Győri ETO (női) entitásra oldódjon fel.'),
       now()
  FROM identity.alias a
 WHERE a.entity_id = '01a26497-4db7-747e-9619-2befe947e2aa'::uuid
   AND a.alias = 'Győr' AND a.lang = 'hu' AND a.country_code = 'HU'
   AND a.gender = 'female' AND a.age_group = 'senior' AND a.branch = 'women'
   AND a.reviewed_by = 'cli:2026-12-20-nb1-women'
   AND NOT EXISTS (
         SELECT 1 FROM ops.audit_event e
          WHERE e.action = 'identity_alias_add'
            AND e.subject_kind = 'entity'
            AND e.subject_id = a.entity_id
            AND e.detail->>'policy' = 'nb1-women-team-identity-2026-12-20'
            AND e.detail->>'alias' = a.alias);

\echo '== UTÓELLENŐRZÉS =='
SELECT a.entity_id, t.name AS team, a.alias, a.lang, a.country_code, a.gender, a.branch,
       a.status, a.method, a.reviewed_by, a.evidence_observation_id
  FROM identity.alias a
  JOIN core.team t ON t.entity_id = a.entity_id
 WHERE a.entity_id = '01a26497-4db7-747e-9619-2befe947e2aa'::uuid
 ORDER BY a.alias, a.lang;

COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
