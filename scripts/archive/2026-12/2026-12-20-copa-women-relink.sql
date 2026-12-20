-- 2026-12-20 — Copa de la Reina férfi kontextussal feloldott meccseinek
-- átkötése női csapatokra + hiányzó női aliasok/source-refek pótlása.
-- Policy: copa-women-relink-2026-12-20
--
-- HÁTTÉR
--   A research napi envelope a Copa de la Reina (spanyol női kupa) nevét nem
--   ismerte fel női versenyként (a névben nincs női jelölő), ezért a
--   csapatokat férfi/senior/senior kontextussal oldotta fel. A 2026-12-20-i
--   női kupa 3 valós mérkőzése férfi csapatokra került:
--     * espn:401936727  Celta Vigo – Granada (11:00): Celta / Granada -> Celta Vigo W / Granada (női)
--     * espn:401936916  Alavés – Atlético Madrid (11:00): Alaves / Atlético de Madrid -> Deportivo Alavés (női) / Atlético Madrid (női)
--     * espn:401936729  Dux Logroño – Barcelona (19:00): Dux Logroño / Barcelona -> Logroño (női) / Barcelona (női)
--   A másik két espn Copa sor (401936919 Valencia–Sociedad, 401936918
--   Eibar–Tenerife) a tipplap sorok duplikátuma, azokat a dedupe pair
--   archiválja (külön lépés). A 12-20-i férfi Celta/Granada/Alavés/Atlético/
--   Barcelona stb. entitások a La Liga / LaLiga 2 / egyéb férfi meccseken
--   használatosak, ezért az entitásokat nem érintjük, csak a meccs-oldalakat.
--
--   Hiányzó női identitás-elemek a jövőbeli (javított) ingesthez:
--     * research espn:133288 (Celta Vigo) -> Celta Vigo W (nincs aktív ref)
--     * research espn:21374 (Valencia) -> Valencia (női) (nincs aktív ref)
--     * reviewed "Celta Vigo" alias Celta Vigo W-n (csak a férfi Celta-n volt)
--     * reviewed "Valencia" alias Valencia (női)-n (csak a férfi Valencia-n volt)
--
-- HATÓKÖR
--   core.match home_team_id/away_team_id (3 sor, csak a várt férfi kiinduló
--   állapotból), identity.alias (2 új reviewed sor), identity.source_entity_ref
--   (2 új aktív team-ref), ops.audit_event (old_row másolattal).
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-copa-women-relink.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE match_target ON COMMIT DROP AS
SELECT m.id AS match_id,
       m.home_team_id AS old_home_team_id,
       m.away_team_id AS old_away_team_id,
       t.new_home_team_id,
       t.new_away_team_id,
       t.note,
       to_jsonb(m) AS old_row
  FROM (
    SELECT '01a28d25-35c6-75fe-b443-7a049a575253'::uuid AS match_id,
           '01a1fa59-c8a4-707c-9823-9cfe7972c1cd'::uuid AS new_home_team_id,
           '01a25046-eac2-7687-b902-3c40713d5184'::uuid AS new_away_team_id,
           'Copa de la Reina 2026-12-20 espn:401936727 Celta Vigo–Granada (noi) atkotese Celta Vigo W / Granada (noi) entitasra' AS note
    UNION ALL
    SELECT '01a29233-a20e-7637-9c18-6d9f6ecdcc8d'::uuid,
           '01a25046-ef26-766e-95e8-e6b7a1d718da'::uuid,
           '01a25046-fe67-72ac-bed1-0d62943ada8e'::uuid,
           'Copa de la Reina 2026-12-20 espn:401936916 Alaves–Atletico Madrid (noi) atkotese Deportivo Alaves (noi) / Atletico Madrid (noi) entitasra'
    UNION ALL
    SELECT '01a29233-a518-71b1-be69-e60ebe27e6d3'::uuid,
           '01a25046-f4cb-7755-a6e8-a350bc531054'::uuid,
           '01a25047-00c3-74ed-b302-bd913e815dc9'::uuid,
           'Copa de la Reina 2026-12-20 espn:401936729 Dux Logrono–Barcelona (noi) atkotese Logrono (noi) / Barcelona (noi) entitasra'
  ) t
  JOIN core.match m ON m.id = t.match_id
 WHERE m.home_team_id = CASE t.match_id
         WHEN '01a28d25-35c6-75fe-b443-7a049a575253' THEN '01a1da40-aab1-76ac-90f3-4ae728548355'::uuid
         WHEN '01a29233-a20e-7637-9c18-6d9f6ecdcc8d' THEN '01a1e97d-3a4d-7443-9ac1-c521dfab4004'::uuid
         WHEN '01a29233-a518-71b1-be69-e60ebe27e6d3' THEN '01a29233-9ef5-758b-a197-23591485ce7d'::uuid
       END
   AND m.away_team_id = CASE t.match_id
         WHEN '01a28d25-35c6-75fe-b443-7a049a575253' THEN '01a1e934-24a2-72eb-af46-0bcfb095c235'::uuid
         WHEN '01a29233-a20e-7637-9c18-6d9f6ecdcc8d' THEN '01a1e9e6-e894-77ed-b5d9-5c5ccf084612'::uuid
         WHEN '01a29233-a518-71b1-be69-e60ebe27e6d3' THEN '01a1da40-aab6-7509-9eb1-1e054434905b'::uuid
       END
   AND NOT EXISTS (
        SELECT 1 FROM ops.audit_event a
         WHERE a.action = 'match_team_relink'
           AND a.subject_kind = 'match'
           AND a.subject_id = t.match_id
           AND a.detail->>'policy' = 'copa-women-relink-2026-12-20'
       );

\echo '== MECCSCÉLOK =='
SELECT match_id, old_home_team_id, new_home_team_id, old_away_team_id, new_away_team_id, note
  FROM match_target ORDER BY match_id;

DO $$
DECLARE
  n integer;
  applied integer;
BEGIN
  SELECT count(*) INTO n FROM match_target;
  SELECT count(*) INTO applied
    FROM ops.audit_event
   WHERE action = 'match_team_relink'
     AND detail->>'policy' = 'copa-women-relink-2026-12-20';
  IF n <> 3 AND applied = 0 THEN
    RAISE EXCEPTION 'előfeltétel: 3 cél meccs helyett % található (eltérő állapot)', n;
  END IF;
END $$;

\if :apply
WITH upd AS (
    UPDATE core.match m
       SET home_team_id = target.new_home_team_id,
           away_team_id = target.new_away_team_id,
           updated_at = now()
      FROM match_target target
     WHERE m.id = target.match_id
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', u.id,
       jsonb_build_object(
         'policy', 'copa-women-relink-2026-12-20',
         'note', target.note,
         'old_home_team_id', target.old_home_team_id,
         'old_away_team_id', target.old_away_team_id,
         'new_home_team_id', target.new_home_team_id,
         'new_away_team_id', target.new_away_team_id,
         'old_row', target.old_row),
       now()
  FROM match_target target JOIN upd u ON u.id = target.match_id;

-- Hiányzó research team-refek a női entitásokra
INSERT INTO identity.source_entity_ref
       (id, source_id, entity_kind, source_entity_id, entity_id, method, confidence,
        status, reviewed_by, evidence_observation_id, created_at)
SELECT gen_random_uuid(), (SELECT id FROM ops.source WHERE code = 'research'), 'team',
       r.source_entity_id, r.entity_id, 'manual_review', 1.0, 'active',
       'cli:2026-12-20-copa',
       (SELECT o.id
          FROM stage.observation o JOIN ops.source s ON s.id = o.source_id
         WHERE s.code = 'research' AND o.entity_kind = 'team'
           AND o.aspect = 'team_identity' AND o.natural_key = r.source_entity_id
         ORDER BY o.observed_at DESC LIMIT 1),
       now()
  FROM (VALUES
         ('espn:133288', '01a1fa59-c8a4-707c-9823-9cfe7972c1cd'::uuid),
         ('espn:21374',  '01a25046-ff87-7712-9513-3d62fa968929'::uuid)
       ) AS r(source_entity_id, entity_id)
 WHERE NOT EXISTS (
        SELECT 1 FROM identity.source_entity_ref x
         WHERE x.source_id = (SELECT id FROM ops.source WHERE code = 'research')
           AND x.entity_kind = 'team' AND x.source_entity_id = r.source_entity_id
       );

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_ref_link', 'source_entity_ref', x.id,
       jsonb_build_object(
         'policy', 'copa-women-relink-2026-12-20',
         'source_entity_id', x.source_entity_id,
         'entity_id', x.entity_id,
         'note', 'ESPN csapat-ID a Copa de la Reina noi csapathoz (research napi envelope)'),
       now()
  FROM identity.source_entity_ref x
 WHERE x.source_entity_id IN ('espn:133288', 'espn:21374')
   AND x.entity_kind = 'team'
   AND x.reviewed_by = 'cli:2026-12-20-copa'
   AND NOT EXISTS (
        SELECT 1 FROM ops.audit_event a
         WHERE a.action = 'identity_ref_link'
           AND a.subject_kind = 'source_entity_ref'
           AND a.subject_id = x.id
           AND a.detail->>'policy' = 'copa-women-relink-2026-12-20'
       );

-- Hiányzó reviewed női aliasok (a forrás rövid neve a női entitáson)
INSERT INTO identity.alias
       (id, entity_id, alias, lang, country_code, gender, age_group, branch,
        status, method, reviewed_by, reviewed_at)
SELECT gen_random_uuid(), r.entity_id, r.alias, 'en', 'ES', 'female', 'senior', 'women',
       'reviewed', 'manual_review', 'cli:2026-12-20-copa', now()
  FROM (VALUES
         ('01a1fa59-c8a4-707c-9823-9cfe7972c1cd'::uuid, 'Celta Vigo'),
         ('01a25046-ff87-7712-9513-3d62fa968929'::uuid, 'Valencia')
       ) AS r(entity_id, alias)
 WHERE NOT EXISTS (
        SELECT 1 FROM identity.alias a
         WHERE a.entity_id = r.entity_id AND a.alias = r.alias
           AND a.lang = 'en' AND a.country_code = 'ES'
           AND a.gender = 'female' AND a.age_group = 'senior' AND a.branch = 'women'
       )
ON CONFLICT DO NOTHING;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_alias_add', 'entity', a.entity_id,
       jsonb_build_object(
         'policy', 'copa-women-relink-2026-12-20',
         'alias', a.alias,
         'scope', jsonb_build_object('country_code', 'ES', 'gender', 'female',
                                     'age_group', 'senior', 'branch', 'women'),
         'note', 'Copa de la Reina noi csapatok rövid forrásneve reviewed aliasként'),
       now()
  FROM identity.alias a
 WHERE a.reviewed_by = 'cli:2026-12-20-copa'
   AND ((a.entity_id = '01a1fa59-c8a4-707c-9823-9cfe7972c1cd'::uuid AND a.alias = 'Celta Vigo')
     OR (a.entity_id = '01a25046-ff87-7712-9513-3d62fa968929'::uuid AND a.alias = 'Valencia'))
   AND NOT EXISTS (
        SELECT 1 FROM ops.audit_event e
         WHERE e.action = 'identity_alias_add'
           AND e.subject_kind = 'entity'
           AND e.subject_id = a.entity_id
           AND e.detail->>'policy' = 'copa-women-relink-2026-12-20'
           AND e.detail->>'alias' = a.alias
       );
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT m.id, c.name AS competition, ht.name AS home, at.name AS away, ht.gender AS home_gender, at.gender AS away_gender
  FROM core.match m
  JOIN core.competition c ON c.id = m.competition_id
  JOIN core.team ht ON ht.id = m.home_team_id
  JOIN core.team at ON at.id = m.away_team_id
 WHERE m.id IN ('01a28d25-35c6-75fe-b443-7a049a575253',
                '01a29233-a20e-7637-9c18-6d9f6ecdcc8d',
                '01a29233-a518-71b1-be69-e60ebe27e6d3')
 ORDER BY m.kickoff_at;

SELECT r.source_entity_id, t.name AS team, r.method, r.status
  FROM identity.source_entity_ref r
  JOIN core.team t ON t.entity_id = r.entity_id AND r.entity_kind = 'team'
 WHERE r.source_entity_id IN ('espn:133288', 'espn:21374') AND r.status = 'active'
 ORDER BY r.source_entity_id;

SELECT a.entity_id, t.name AS team, a.alias, a.country_code, a.gender, a.branch, a.status
  FROM identity.alias a JOIN core.team t ON t.id = a.entity_id
 WHERE a.reviewed_by = 'cli:2026-12-20-copa'
 ORDER BY t.name, a.alias;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
