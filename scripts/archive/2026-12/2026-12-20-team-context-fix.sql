-- 2026-12-20 — Csapat-kontextus és ország javítások a 12-20-i azonosítási körhöz.
-- Policy: daily-team-context-fix-2026-12-20
--
-- HÁTTÉR
--   1) Club Sportif Sfaxien (01a20d49-ed1f-7315-b028-6c433883eff3) XX országú
--      research fixture-seed entitás; ugyanaz a tunéziai klub, mint a CS
--      Sfaxien (01a1fa06-9913-766f-b562-a19797cbe554, TN, 17 meccs). A
--      merge-team kontextus-őre miatt csak TN-re javítás után vonható össze.
--   2) Ratchaburi (01a1f39f-a3e4-7427-b5d1-96a4776e3d97) ország nélküli
--      (NULL) entitás, 451 meccsel; a thaiföldi Ratchaburi FC (TH) párja.
--   3) Borneo (01a1f39f-a3e5-735b-8256-4c7ef867ce95) ország nélküli (NULL)
--      entitás, 221 meccsel; az indonéz Borneo Samarinda (ID) párja.
--   4) Dux Logroño (01a29233-9ef5-758b-a197-23591485ce7d): a research napi
--      envelope a Copa de la Reina 2026-12-20-i mérkőzéséhez (espn:401936729)
--      férfi/senior/senior kontextussal hozta létre; valójában a spanyol női
--      Logroño (női) csapat (a Logroño (női) entitáson már reviewed "Dux
--      Logroño" alias van). A női kontextusra javítás után a victim a
--      Logroño (női)-be vonható.
--
-- HATÓKÖR
--   core.team.country_id / gender / age_group / branch (4 sor, csak a várt
--   kiinduló állapotból) + ops.audit_event (action = team_context_fix,
--   old_row másolattal).
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-team-context-fix.sql
--   (Ha a későbbi CLI merge-team már beolvasztotta az érintett entitást,
--    előbb a merge-et kell visszaállítani az ops.entity_merge_archive-ból,
--    majd ez a rollback.)

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT t.id AS team_id,
       t.name,
       t.country_id AS old_country_id,
       t.gender AS old_gender,
       t.age_group AS old_age_group,
       t.branch AS old_branch,
       target_row.new_country_id,
       target_row.new_gender,
       target_row.new_age_group,
       target_row.new_branch,
       target_row.note,
       to_jsonb(t) AS old_row
  FROM (
    -- 1) Sfaxien: XX -> TN
    SELECT '01a20d49-ed1f-7315-b028-6c433883eff3'::uuid AS team_id,
           (SELECT id FROM core.country WHERE code = 'TN') AS new_country_id,
           NULL::text AS new_gender, NULL::text AS new_age_group, NULL::text AS new_branch,
           'Club Sportif Sfaxien = CS Sfaxien; TN felnott ferfi senior klub (Sfax), research fixture-seed entitas XX helyett TN' AS note
    UNION ALL
    -- 2) Ratchaburi: NULL -> TH
    SELECT '01a1f39f-a3e4-7427-b5d1-96a4776e3d97'::uuid,
           (SELECT id FROM core.country WHERE code = 'TH'),
           NULL, NULL, NULL,
           'Ratchaburi = Ratchaburi FC; TH felnott ferfi senior klub, orszag nelkuli (NULL) legacy entitas TH-ra javitasa'
    UNION ALL
    -- 3) Borneo: NULL -> ID
    SELECT '01a1f39f-a3e5-735b-8256-4c7ef867ce95'::uuid,
           (SELECT id FROM core.country WHERE code = 'ID'),
           NULL, NULL, NULL,
           'Borneo = Borneo Samarinda; ID felnott ferfi senior klub (Samarinda), orszag nelkuli (NULL) legacy entitas ID-re javitasa'
    UNION ALL
    -- 4) Dux Logroño: male/senior/senior -> female/senior/women
    SELECT '01a29233-9ef5-758b-a197-23591485ce7d'::uuid,
           (SELECT id FROM core.country WHERE code = 'ES'),
           'female', 'senior', 'women',
           'Dux Logroño = Logroño (noi); Copa de la Reina 2026-12-20 espn:401936729 no-i kupa, a research tevesen ferfi/senior/senior kontextussal hozta letre'
  ) target_row
  JOIN core.team t ON t.id = target_row.team_id
  -- csak a várt kiinduló állapotból
 WHERE (
        (target_row.team_id = '01a20d49-ed1f-7315-b028-6c433883eff3'
         AND t.country_id = (SELECT id FROM core.country WHERE code = 'XX')
         AND t.gender = 'male' AND t.age_group = 'senior' AND t.branch = 'senior')
     OR (target_row.team_id = '01a1f39f-a3e4-7427-b5d1-96a4776e3d97'
         AND t.country_id IS NULL
         AND t.gender = 'male' AND t.age_group = 'senior' AND t.branch = 'senior')
     OR (target_row.team_id = '01a1f39f-a3e5-735b-8256-4c7ef867ce95'
         AND t.country_id IS NULL
         AND t.gender = 'male' AND t.age_group = 'senior' AND t.branch = 'senior')
     OR (target_row.team_id = '01a29233-9ef5-758b-a197-23591485ce7d'
         AND t.country_id = (SELECT id FROM core.country WHERE code = 'ES')
         AND t.gender = 'male' AND t.age_group = 'senior' AND t.branch = 'senior')
       )
   AND NOT EXISTS (
        SELECT 1 FROM ops.audit_event a
         WHERE a.action = 'team_context_fix'
           AND a.subject_kind = 'team'
           AND a.subject_id = target_row.team_id
           AND a.detail->>'policy' = 'daily-team-context-fix-2026-12-20'
       );

\echo '== CÉL =='
SELECT team_id, name, old_gender, old_branch, old_country_id, new_gender, new_branch, new_country_id, note
  FROM target ORDER BY name;

DO $$
DECLARE
  n integer;
  applied integer;
BEGIN
  SELECT count(*) INTO n FROM target;
  SELECT count(*) INTO applied
    FROM ops.audit_event
   WHERE action = 'team_context_fix'
     AND detail->>'policy' = 'daily-team-context-fix-2026-12-20';
  IF n <> 4 AND applied = 0 THEN
    RAISE EXCEPTION 'előfeltétel: 4 cél sor helyett % található (eltérő állapot)', n;
  END IF;
END $$;

\if :apply
WITH upd AS (
    UPDATE core.team t
       SET country_id = COALESCE(target.new_country_id, t.country_id),
           gender = COALESCE(target.new_gender, t.gender),
           age_group = COALESCE(target.new_age_group, t.age_group),
           branch = COALESCE(target.new_branch, t.branch)
      FROM target
     WHERE t.id = target.team_id
    RETURNING t.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_context_fix', 'team', u.id,
       jsonb_build_object(
         'policy', 'daily-team-context-fix-2026-12-20',
         'note', target.note,
         'old_row', target.old_row),
       now()
  FROM target JOIN upd u ON u.id = target.team_id;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT t.id, t.name, c.code AS country_code, t.gender, t.age_group, t.branch
  FROM core.team t
  LEFT JOIN core.country c ON c.id = t.country_id
 WHERE t.id IN ('01a20d49-ed1f-7315-b028-6c433883eff3',
                '01a1f39f-a3e4-7427-b5d1-96a4776e3d97',
                '01a1f39f-a3e5-735b-8256-4c7ef867ce95',
                '01a29233-9ef5-758b-a197-23591485ce7d')
 ORDER BY t.name;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
