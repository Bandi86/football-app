-- 2026-12-20 — Tenerife B tartalékcsapat: aliasok átmozgatása és a 12-20-i
-- Segunda RFEF Group 4 meccs hazai oldalának átkötése a tartalék entitásra.
-- Policy: tenerife-b-reserve-relink-2026-12-20
--
-- HÁTTÉR
--   A research `team_identity` a "Tenerife B" csapatot is
--   male/senior/senior kontextussal küldi (a névben nincs U/női jelölő, a
--   forrás branch mezője senior). A senior Tenerife entitáson
--   (01a1e934-2497-76b7-93c0-618f6f46825d) reviewed "Tenerife B" /
--   "tenerife b" aliasok ültek, ezért a 2026-12-20 11:00-s Segunda Division
--   RFEF: Group 4 meccs (livescore:1815824, Tenerife – CA Antoniano) a
--   senior Tenerife-re oldódott a tartalék Tenerife B
--   (e2c2de5e-8ed1-40b4-8a90-e9ff7303258e, branch=reserve) helyett.
--   A 2026-12-17-i Segunda Federación cleanup a korábbi 14 meccset már
--   átkötötte a tartalékra, de az aliasokat nem; ez a javítás pótolja.
--
-- HATÓKÖR
--   identity.alias.entity_id (2 reviewed alias átmozgatása a seniorról a
--   tartalék entitásra; a kontextus-sor ES/male/senior/senior marad, ahogy
--   a research payload és a meglévő B-tartalék aliasok is), core.match
--   home_team_id (1 sor: 01a29228-59bb-7168-89ba-d00b24ce521f hazai oldala
--   senior Tenerife -> Tenerife B tartalék), ops.audit_event old_row másolattal.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-tenerife-b-relink.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE alias_target ON COMMIT DROP AS
SELECT a.id AS alias_id,
       a.entity_id AS old_entity_id,
       a.alias,
       to_jsonb(a) AS old_row
  FROM identity.alias a
 WHERE a.entity_id = '01a1e934-2497-76b7-93c0-618f6f46825d'::uuid
   AND a.alias IN ('Tenerife B', 'tenerife b')
   AND a.status = 'reviewed'
   AND NOT EXISTS (
        SELECT 1 FROM ops.audit_event e
         WHERE e.action = 'alias_entity_move'
           AND e.subject_kind = 'alias'
           AND e.subject_id = a.id
           AND e.detail->>'policy' = 'tenerife-b-reserve-relink-2026-12-20'
       );

CREATE TEMP TABLE match_target ON COMMIT DROP AS
SELECT m.id AS match_id,
       m.home_team_id AS old_home_team_id,
       m.away_team_id,
       to_jsonb(m) AS old_row
  FROM core.match m
 WHERE m.id = '01a29228-59bb-7168-89ba-d00b24ce521f'::uuid
   AND m.home_team_id = '01a1e934-2497-76b7-93c0-618f6f46825d'::uuid
   AND NOT EXISTS (
        SELECT 1 FROM ops.audit_event e
         WHERE e.action = 'match_team_relink'
           AND e.subject_kind = 'match'
           AND e.subject_id = m.id
           AND e.detail->>'policy' = 'tenerife-b-reserve-relink-2026-12-20'
       );

\echo '== ALIAS CÉLOK =='
SELECT alias_id, old_entity_id, alias FROM alias_target ORDER BY alias;
\echo '== MECCS CÉL =='
SELECT match_id, old_home_team_id, away_team_id FROM match_target;

DO $$
DECLARE
  n_alias integer;
  n_match integer;
  applied integer;
BEGIN
  SELECT count(*) INTO n_alias FROM alias_target;
  SELECT count(*) INTO n_match FROM match_target;
  SELECT count(*) INTO applied
    FROM ops.audit_event
   WHERE detail->>'policy' = 'tenerife-b-reserve-relink-2026-12-20'
     AND action IN ('alias_entity_move', 'match_team_relink');
  IF (n_alias <> 2 OR n_match <> 1) AND applied = 0 THEN
    RAISE EXCEPTION 'előfeltétel: 2 alias és 1 meccs helyett % alias / % meccs található (eltérő állapot)', n_alias, n_match;
  END IF;
END $$;

\if :apply
WITH upd AS (
    UPDATE identity.alias a
       SET entity_id = 'e2c2de5e-8ed1-40b4-8a90-e9ff7303258e'::uuid
      FROM alias_target target
     WHERE a.id = target.alias_id
    RETURNING a.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'alias_entity_move', 'alias', u.id,
       jsonb_build_object(
         'policy', 'tenerife-b-reserve-relink-2026-12-20',
         'note', 'Tenerife B reviewed alias atca mozgatasa a senior Tenerife entitasrol a Tenerife B tartalek entitasra',
         'old_row', target.old_row),
       now()
  FROM alias_target target JOIN upd u ON u.id = target.alias_id;

WITH upd AS (
    UPDATE core.match m
       SET home_team_id = 'e2c2de5e-8ed1-40b4-8a90-e9ff7303258e'::uuid,
           updated_at = now()
      FROM match_target target
     WHERE m.id = target.match_id
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', u.id,
       jsonb_build_object(
         'policy', 'tenerife-b-reserve-relink-2026-12-20',
         'note', 'Segunda Division RFEF: Group 4 2026-12-20 livescore:1815824 Tenerife–CA Antoniano hazai oldal atkotese Tenerife B tartalek entitasra',
         'old_home_team_id', target.old_home_team_id,
         'old_away_team_id', target.away_team_id,
         'new_home_team_id', 'e2c2de5e-8ed1-40b4-8a90-e9ff7303258e'::uuid,
         'new_away_team_id', target.away_team_id,
         'old_row', target.old_row),
       now()
  FROM match_target target JOIN upd u ON u.id = target.match_id;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT a.id, a.entity_id, t.name AS team, a.alias, a.status
  FROM identity.alias a JOIN core.team t ON t.id = a.entity_id
 WHERE a.alias IN ('Tenerife B', 'tenerife b')
 ORDER BY a.entity_id, a.alias, a.status;

SELECT m.id, m.home_team_id, ht.name AS home, ht.branch AS home_branch, at.name AS away
  FROM core.match m
  JOIN core.team ht ON ht.id = m.home_team_id
  JOIN core.team at ON at.id = m.away_team_id
 WHERE m.id = '01a29228-59bb-7168-89ba-d00b24ce521f';

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
