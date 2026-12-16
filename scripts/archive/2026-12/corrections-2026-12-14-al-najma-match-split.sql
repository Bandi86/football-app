-- 2026-12-14 — Al-Najma [BH] entitás kevert meccseinek szétválasztása (S31x).
--
-- HÁTTÉR
-- Két külön klub él ugyanazzal a névvel:
--   Al Najma     01a1fc04-fc3b-7395-a9b9-d1b699c38ec1  SA (szaúdi)
--   Al-Najma     01a22601-ab38-70af-9fd9-1429e3ade6ba  BH (bahreini)
-- A BH entitáson 2026-12-14-én 190 meccs van, ebből 165 szaúdi versenyben
-- (ellenfél országa is SA), 25 bahreini Premier League-ben. A szaúdi meccsek
-- a szaúdi klubhoz tartoznak.
--
-- BIZONYÍTÉK (2026-12-14, dev DB)
--   - a szaúdi versenyek országa SA, az ellenfelek országa SA (122 First Division
--     League, 32 Saudi League, 7 Saudi First Division, 4 King's Cup);
--   - a bahreini verseny országa BH, az ellenfelek BH vagy XX (25 meccs);
--   - nincs olyan meccs, ahol mindkét entitás pályán lenne (0);
--   - az átmozgatás után 0 új duplikált meccs keletkezne.
--
-- HATÓKÖR
--   core.match.home_team_id / away_team_id (legfeljebb 165 sor) + ops.audit_event.
--   Entitás, ország, verseny, eredmény, ref, alias nem változik.
--
-- ŐRÖK (futás közben újra ellenőrizve)
--   1. mindkét entitás él, van team-soruk, nincs merge-ölve;
--   2. a szaúdi entitás országa SA, a bahreinié BH;
--   3. nincs olyan meccs, ahol mindkét entitás pályán van;
--   4. az átmozgatandó meccs versenyének országa SA, az ellenfél országa SA.
--
-- IDEMPOTENCIA
--   Csak olyan meccset ír, amelynek a csapata még a bahreini entitás. Második
--   futás: 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-14-al-najma-match-split.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-14-al-najma-match-split.sql
--
-- VISSZAÁLLÁS
--   A match-audit `old_team_id` mezőjéből (batch: al-najma-split-2026-12-14):
--   UPDATE core.match SET home_team_id/away_team_id = old_team_id, ahol az
--   adott audit-sor subject_id-ja a meccs és a `side` mező mondja meg az oldalt.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE cfg ON COMMIT DROP AS
SELECT '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1'::uuid AS sa_entity,
       '01a22601-ab38-70af-9fd9-1429e3ade6ba'::uuid AS bh_entity;

\echo '--- 1. őrök ---'
SELECT (SELECT count(*) FROM core.entity e JOIN cfg c ON e.id IN (c.sa_entity, c.bh_entity)
         WHERE e.merged_into_id IS NULL AND EXISTS (SELECT 1 FROM core.team t WHERE t.entity_id=e.id)) AS elo_ketto,
       (SELECT cc.code FROM core.team t JOIN core.country cc ON cc.id=t.country_id, cfg c
         WHERE t.entity_id=c.sa_entity) AS sa_cc,
       (SELECT cc.code FROM core.team t JOIN core.country cc ON cc.id=t.country_id, cfg c
         WHERE t.entity_id=c.bh_entity) AS bh_cc,
       (SELECT count(*) FROM core.match m
          JOIN core.team h ON h.id=m.home_team_id JOIN core.team a ON a.id=m.away_team_id, cfg c
         WHERE (h.entity_id=c.sa_entity AND a.entity_id=c.bh_entity)
            OR (h.entity_id=c.bh_entity AND a.entity_id=c.sa_entity)) AS mindketto_palyan;

CREATE TEMP TABLE cand ON COMMIT DROP AS
SELECT m.id AS match_id,
       CASE WHEN m.home_team_id = ht.id THEN 'home' ELSE 'away' END AS side,
       CASE WHEN m.home_team_id = ht.id THEN m.home_team_id ELSE m.away_team_id END AS old_team_id,
       CASE WHEN m.home_team_id = ht.id THEN m.away_team_id ELSE m.home_team_id END AS opp_team_id,
       c.sa_entity, c.bh_entity,
       sa_team.id AS sa_team_id,
       m.competition_id, comp.name AS comp_name, m.season_id, m.kickoff_at
  FROM core.match m
  JOIN cfg c ON true
  JOIN core.team ht ON ht.entity_id = c.bh_entity AND (m.home_team_id = ht.id OR m.away_team_id = ht.id)
  JOIN core.team sa_team ON sa_team.entity_id = c.sa_entity
  JOIN core.team ot ON ot.id = CASE WHEN m.home_team_id = ht.id THEN m.away_team_id ELSE m.home_team_id END
  JOIN core.competition comp ON comp.id = m.competition_id
  JOIN core.country comp_cc ON comp_cc.id = comp.country_id
  LEFT JOIN core.country ot_cc ON ot_cc.id = ot.country_id
 WHERE comp_cc.code = 'SA' AND ot_cc.code = 'SA';

\echo '--- 2. jelöltek és kockázat ---'
SELECT (SELECT count(*) FROM cand) AS atvinni,
       (SELECT count(*) FROM cand x WHERE EXISTS (
          SELECT 1 FROM core.match s
           WHERE s.id <> x.match_id
             AND s.competition_id = x.competition_id AND s.season_id = x.season_id
             AND s.kickoff_at = x.kickoff_at
             AND s.home_team_id = CASE WHEN x.side='home' THEN x.sa_team_id ELSE s.home_team_id END
             AND s.away_team_id = CASE WHEN x.side='away' THEN x.sa_team_id ELSE s.away_team_id END)) AS dupl_lesz,
       (SELECT count(*) FROM core.match m JOIN core.team t ON t.entity_id =
          (SELECT bh_entity FROM cfg) WHERE m.home_team_id=t.id OR m.away_team_id=t.id) AS bh_meccs_elotte,
       (SELECT count(*) FROM core.match m JOIN core.team t ON t.entity_id =
          (SELECT sa_entity FROM cfg) WHERE m.home_team_id=t.id OR m.away_team_id=t.id) AS sa_meccs_elotte;

SELECT comp_name AS verseny, side AS oldal, count(*) AS meccs, min(kickoff_at)::date AS elso, max(kickoff_at)::date AS utolso
  FROM cand GROUP BY 1,2 ORDER BY 1,2;

\if :apply
CREATE TEMP TABLE moved ON COMMIT DROP AS
WITH upd AS (
    UPDATE core.match m
       SET home_team_id = CASE WHEN x.side='home' THEN x.sa_team_id ELSE m.home_team_id END,
           away_team_id = CASE WHEN x.side='away' THEN x.sa_team_id ELSE m.away_team_id END
      FROM cand x
     WHERE m.id = x.match_id
       AND ((x.side='home' AND m.home_team_id = x.old_team_id)
         OR (x.side='away' AND m.away_team_id = x.old_team_id))
    RETURNING m.id AS match_id
)
SELECT x.* FROM cand x JOIN upd u ON u.match_id = x.match_id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', mv.match_id,
       jsonb_build_object(
           'batch', 'al-najma-split-2026-12-14',
           'policy', 'team-country-evidence-2026-12-14',
           'reason', 'a szaúdi verseny szaúdi ellenfelekkel a szaúdi Al Najma klubhoz tartozik, nem a bahreini Al-Najma entitáshoz',
           'rule', 'competition_and_opponent_country',
           'side', mv.side,
           'old_team_id', mv.old_team_id,
           'new_team_id', mv.sa_team_id,
           'old_entity_id', mv.bh_entity,
           'new_entity_id', mv.sa_entity,
           'competition', mv.comp_name,
           'kickoff_at', mv.kickoff_at),
       now()
  FROM moved mv;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

\echo '--- 3. utóellenőrzés ---'
SELECT (SELECT count(*) FROM core.match m JOIN core.team t ON t.entity_id =
           (SELECT bh_entity FROM cfg) WHERE m.home_team_id=t.id OR m.away_team_id=t.id) AS bh_meccs,
       (SELECT count(*) FROM core.match m JOIN core.team t ON t.entity_id =
           (SELECT sa_entity FROM cfg) WHERE m.home_team_id=t.id OR m.away_team_id=t.id) AS sa_meccs,
       (SELECT count(*) FROM core.match m
          JOIN core.team t ON t.entity_id = (SELECT bh_entity FROM cfg)
          JOIN core.competition comp ON comp.id=m.competition_id
          JOIN core.country cc ON cc.id=comp.country_id
         WHERE (m.home_team_id=t.id OR m.away_team_id=t.id) AND cc.code='SA') AS bh_sa_verseny_maradt,
       (SELECT count(*) FROM core.match m JOIN core.team h ON h.id=m.home_team_id JOIN core.team a ON a.id=m.away_team_id, cfg c
         WHERE (h.entity_id=c.sa_entity AND a.entity_id=c.bh_entity)
            OR (h.entity_id=c.bh_entity AND a.entity_id=c.sa_entity)) AS mindketto_palyan;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
