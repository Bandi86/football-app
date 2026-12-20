-- 2026-12-20 — Belgrano (Córdoba) research csapat-entitás ország-kontextus javítása.
-- Policy: river-belgrano-team-context-fix-2026-12-20
--
-- HÁTTÉR
--   A 2026-12-19-i Trofeo de Campeones (River Plate–Belgrano, 4-0) ESPN
--   research ingestje külön csapat-entitást hozott létre
--   "Belgrano (Córdoba)" néven (entity 01a29233-7fad-7684-aa2a-79ced1f17e3f,
--   research espn:4), XX ("Nemzetközi") ország-kontextussal. Ugyanaz a
--   csapat, mint a v1 "Belgrano" (entity 01a1ea25-afd8-734a-b3fc-24f4e8d39e70,
--   AR, 775 meccs): a Club Atlético Belgrano Córdoba városából, Argentina.
--   Az identity merge-team kontextus-őre miatt az entitás csak az ország
--   AR-ra javítása után vonható össze a v1 Belgranóval (a nem/ág/korosztály
--   male/senior/senior egyezik).
--
-- HATÓKÖR
--   core.team.country_id: XX -> AR (1 sor, csak a várt XX állapotból)
--   ops.audit_event (1 sor, action = team_context_fix, old_row másolattal)
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-belgrano-team-context-fix.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT t.id AS team_id,
       t.country_id AS old_country_id,
       (SELECT id FROM core.country WHERE code = 'AR') AS new_country_id,
       to_jsonb(t) AS old_row
  FROM core.team t
  JOIN core.country c ON c.id = t.country_id
 WHERE t.id = '01a29233-7fad-7684-aa2a-79ced1f17e3f'::uuid
   AND c.code = 'XX'
   AND t.gender = 'male'
   AND t.age_group = 'senior'
   AND t.branch = 'senior'
   AND NOT EXISTS (SELECT 1 FROM ops.audit_event a
                    WHERE a.action = 'team_context_fix'
                      AND a.subject_kind = 'team'
                      AND a.subject_id = t.id
                      AND a.detail->>'policy' = 'river-belgrano-team-context-fix-2026-12-20');

\echo '== CÉL =='
SELECT team_id, old_country_id, new_country_id FROM target;

\if :apply
WITH upd AS (
    UPDATE core.team t
       SET country_id = target.new_country_id
      FROM target
     WHERE t.id = target.team_id
       AND t.country_id = target.old_country_id
    RETURNING t.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_context_fix', 'team', u.id,
       jsonb_build_object(
         'policy', 'river-belgrano-team-context-fix-2026-12-20',
         'old_country_code', 'XX',
         'new_country_code', 'AR',
         'reason', 'Belgrano (Cordoba) = Club Atletico Belgrano, Cordoba, Argentina (ESPN espn:4 research entitas XX helyett AR); ugyanaz a csapat mint a v1 Belgrano (AR)',
         'old_row', target.old_row),
       now()
  FROM target JOIN upd u ON u.id = target.team_id;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT t.id, t.name, c.code AS country_code
  FROM core.team t
  JOIN core.country c ON c.id = t.country_id
 WHERE t.id = '01a29233-7fad-7684-aa2a-79ced1f17e3f';

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
