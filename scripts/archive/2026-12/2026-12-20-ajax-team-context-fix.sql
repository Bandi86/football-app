-- 2026-12-20 — Ajax Amsterdam (női) research csapat-entitás ország-kontextus javítása.
-- Policy: ajax-women-team-context-fix-2026-12-20
--
-- HÁTTÉR
--   A research ESPN fixture-seed 2026-11-21-én létrehozta az
--   "Ajax Amsterdam" női csapat-entitást (01a26e76-3721-73ce-b24c-b90fbe8a7469)
--   XX ország-kontextussal, 0 meccsel. Ugyanaz a csapat, mint a v1
--   "Ajax (női)" (01a25583-c7e4-724f-a39e-c5009f4130a3, NL, 195 meccs):
--   AFC Ajax női csapata, Amszterdam, Hollandia. Az identity merge-team
--   kontextus-őre miatt csak az ország NL-re javítása után vonható össze.
--
-- HATÓKÖR
--   core.team.country_id: XX -> NL (1 sor, csak a várt XX állapotból)
--   ops.audit_event (1 sor, action = team_context_fix, old_row másolattal)
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-ajax-team-context-fix.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT t.id AS team_id,
       t.country_id AS old_country_id,
       (SELECT id FROM core.country WHERE code = 'NL') AS new_country_id,
       to_jsonb(t) AS old_row
  FROM core.team t
  JOIN core.country c ON c.id = t.country_id
 WHERE t.id = '01a26e76-3721-73ce-b24c-b90fbe8a7469'::uuid
   AND c.code = 'XX'
   AND t.gender = 'female'
   AND t.age_group = 'senior'
   AND t.branch = 'women'
   AND NOT EXISTS (SELECT 1 FROM ops.audit_event a
                    WHERE a.action = 'team_context_fix'
                      AND a.subject_kind = 'team'
                      AND a.subject_id = t.id
                      AND a.detail->>'policy' = 'ajax-women-team-context-fix-2026-12-20');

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
         'policy', 'ajax-women-team-context-fix-2026-12-20',
         'old_country_code', 'XX',
         'new_country_code', 'NL',
         'reason', 'Ajax Amsterdam (noi) = AFC Ajax women, Amsterdam, NL; ESPN espn:20796 research entitas XX helyett NL; ugyanaz a csapat mint a v1 Ajax (noi) (NL, 195 meccs)',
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
 WHERE t.id = '01a26e76-3721-73ce-b24c-b90fbe8a7469';

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
