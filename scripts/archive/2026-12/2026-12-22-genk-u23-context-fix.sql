-- 2026-12-22 — Genk U23 csapat-kontextus javítása (youth/youth -> senior/senior)
-- Policy: genk-u23-context-fix-2026-12-22
--
-- HÁTTÉR
--   A research `Genk U23` entitása (01a1fc04-ccfd-72eb-ba61-76f25efa8284,
--   12 meccs) a Challenger Pro League-ben (felnőtt, belga másodosztály)
--   szereplő Jong KRC Genk U23 tartalékcsapat; a v1 ugyanezt a csapatot
--   `KRC Genk II` néven (01a25ac0-f990-702b-bf11-453c87277436, 151 meccs)
--   senior/senior kontextussal tartja. A hivatalos Pro League / RSCA
--   mérkőzéslap egyaránt `KRC Genk II` / `Jong Genk` / `Genk U23` néven
--   ugyanarra a csapatra hivatkozik. A `Genk U23` reviewed aliasa
--   (01a1fc04-ccfe-7092-a82f-9db4d54532cf) már senior/senior, csak a
--   core.team sor maradt youth/youth, ami blokkolja az entitás-merge-et
--   (eltérő kontextus: ország/nem/korosztály/ág).
--
-- HATÓKÖR
--   core.team: 1 sor age_group 'youth' -> 'senior', branch 'youth' -> 'senior'
--   ops.audit_event: 1 db team_context_correction sor (old_row másolattal).
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-22-genk-u23-context-fix.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE ctx_target ON COMMIT DROP AS
SELECT t.id AS team_id,
       t.entity_id,
       t.name,
       t.age_group AS old_age_group,
       t.branch AS old_branch,
       to_jsonb(t) AS old_row
  FROM core.team t
 WHERE t.id = '01a1fc04-ccfd-72eb-ba61-76f25efa8284'::uuid
   AND t.entity_id = '01a1fc04-ccfd-72eb-ba61-76f25efa8284'::uuid
   AND t.age_group = 'youth'
   AND t.branch = 'youth'
   AND NOT EXISTS (
     SELECT 1 FROM ops.audit_event e
      WHERE e.action = 'team_context_correction'
        AND e.subject_kind = 'team'
        AND e.subject_id = t.id
        AND e.detail->>'policy' = 'genk-u23-context-fix-2026-12-22'
   );

\echo '== CÉL =='
SELECT team_id, entity_id, name, old_age_group, old_branch FROM ctx_target;

DO $$
DECLARE
  n integer;
BEGIN
  SELECT count(*) INTO n FROM ctx_target;
  IF n <> 1 AND NOT EXISTS (
       SELECT 1 FROM ops.audit_event
        WHERE detail->>'policy' = 'genk-u23-context-fix-2026-12-22'
          AND action = 'team_context_correction') THEN
    RAISE EXCEPTION 'előfeltétel: 1 cél csapat helyett % található', n;
  END IF;
END $$;

\if :apply
WITH upd AS (
    UPDATE core.team t
       SET age_group = 'senior',
           branch = 'senior'
      FROM ctx_target c
     WHERE t.id = c.team_id
    RETURNING t.id, t.name, c.old_row
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT uuidv7(), 'cli', 'team_context_correction', 'team', upd.id,
       jsonb_build_object(
         'policy', 'genk-u23-context-fix-2026-12-22',
         'reason', 'Genk U23 = Jong KRC Genk U23 = KRC Genk II, Challenger Pro League (senior); a reviewed alias is senior/senior',
         'old_row', upd.old_row
       )
  FROM upd;
\else
SELECT 'dry-run: nem tortent iras (add -v apply=true)' AS info;
\endif
COMMIT;
