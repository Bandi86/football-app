-- 2026-12-14 — Linares: a spanyol entitáson ülő chilei Primera B meccsek (csak olvasás).
--
-- KÉRDÉS
-- A spanyol `Linares Deportivo` (ES) entitáson 11 olyan meccs van, amelynek a
-- versenye chilei (CL, `Primera B`). Ezek a chilei `Linares` (CL) klubhoz
-- tartoznak-e? A vizsgálat eldönti, de nem ír: merge, relink és entitás-írás
-- nincs ebben a scriptben.
--
-- BIZONYÍTÉK, AMIT MÉR
--   1. a meccsek száma és oldalankénti megoszlása (11, ebből hány home/away);
--   2. a cél entitás: `Linares`, ország CL, él, nincs merge-ölve, azonos
--      nem/korosztály/ág (male/senior/senior);
--   3. a forrás-oldali bizonyíték: a meccsek kiválasztott megfigyelése melyik
--      forrás-csapat-id-t (`source_home_id`/`source_away_id`) hordozza, és ez
--      melyik `identity.source_entity_ref`-hez tartozik (a v1-ben egy rekord
--      vitte a két klubot);
--   4. az ellenfelek országa: mind CL-e;
--   5. a szezon/címke: a 11 meccs egy chilei szezonban van-e;
--   6. az átkötés utáni természetes kulcs ütközés (competition, season,
--      round_label, home, away, kickoff) = 0;
--   7. a jelenlegi gate-állapot (a relink után újra kell számolni).
--
-- DÖNTÉS
--   Az utolsó SELECT adja a verdiktet: `relink` vagy `nincs relink`.
--
-- FUTTATÁS (nincs kapcsoló, nincs írás)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/check-2026-12-14-linares-cl-relink.sql

\set ON_ERROR_STOP on

-- A temp táblák a tranzakcióhoz tartoznak és a ROLLBACK-kel eltűnnek;
-- a core/ops/fact táblákhoz nincs írás.
BEGIN;

-- Kiinduló adat: a spanyol entitás minden meccse, amelynek versenye nem ES.
CREATE TEMP TABLE cand ON COMMIT DROP AS
SELECT m.id AS match_id, m.kickoff_at, m.status, m.home_team_id, m.away_team_id,
       co.id AS competition_id, co.name AS competition, cc.code AS comp_cc,
       se.id AS season_id, se.label AS season, m.round_label,
       (m.home_team_id = t.id) AS linares_is_home,
       CASE WHEN m.home_team_id = t.id THEN m.away_team_id ELSE m.home_team_id END AS opponent_id
  FROM core.team t
  JOIN core.match m ON m.home_team_id = t.id OR m.away_team_id = t.id
  JOIN core.competition co ON co.id = m.competition_id
  LEFT JOIN core.country cc ON cc.id = co.country_id
  LEFT JOIN core.season se ON se.id = m.season_id
 WHERE t.entity_id = '01a1e9e6-e870-74d6-889f-af866dcb34e6'   -- Linares Deportivo (ES)
   AND coalesce(cc.code, 'NULL') <> 'ES';

-- 1. Sorok és oldalak.
SELECT count(*) AS matches,
       count(*) FILTER (WHERE linares_is_home) AS linares_home,
       count(*) FILTER (WHERE NOT linares_is_home) AS linares_away,
       count(DISTINCT competition) AS competitions,
       count(DISTINCT season) AS seasons,
       min(kickoff_at::date) AS first_match,
       max(kickoff_at::date) AS last_match
  FROM cand;

-- 2. Cél entitás állapota.
SELECT e.id AS target_entity_id, e.canonical_name, c.code AS cc,
       t.id AS target_team_id, t.gender, t.age_group, t.branch,
       (e.merged_into_id IS NULL) AS alive,
       (SELECT count(*) FROM core.match m
         WHERE m.home_team_id = t.id OR m.away_team_id = t.id) AS target_matches,
       (SELECT count(*) FROM cand) AS to_relink
  FROM core.entity e
  LEFT JOIN core.team t ON t.entity_id = e.id
  LEFT JOIN core.country c ON c.id = t.country_id
 WHERE e.id = '01a255fc-18d9-724c-9595-11bac343333c';        -- Linares (CL)

-- 3. Forrás-oldali bizonyíték: melyik v1 csapat-id szerepel a megfigyelésben.
WITH side AS (
    SELECT o.source_id, s.code AS source,
           CASE WHEN p.field_key = 'home_team_id'
                THEN o.normalized_payload->>'source_home_id'
                ELSE o.normalized_payload->>'source_away_id' END AS source_side_id
      FROM cand
      JOIN fact.provenance p ON p.subject_kind = 'match' AND p.subject_id = cand.match_id
                            AND p.is_selected AND p.field_key IN ('home_team_id','away_team_id')
      JOIN stage.observation o ON o.id = p.observation_id
      JOIN ops.source s ON s.id = o.source_id
)
SELECT sd.source, sd.source_side_id, count(*) AS matches,
       max(r.status) AS ref_status, max(r.entity_id::text) AS ref_entity_id,
       max(re.canonical_name) AS ref_entity_name, max(rc.code) AS ref_entity_cc
  FROM side sd
  LEFT JOIN identity.source_entity_ref r ON r.source_id = sd.source_id
                                        AND r.source_entity_id = sd.source_side_id
  LEFT JOIN core.entity re ON re.id = r.entity_id
  LEFT JOIN core.team rt ON rt.entity_id = re.id
  LEFT JOIN core.country rc ON rc.id = rt.country_id
 GROUP BY 1, 2 ORDER BY 3 DESC;

-- 4. Ellenfelek országa.
SELECT coalesce(c.code,'NULL') AS opponent_cc, count(*) AS matches
  FROM cand JOIN core.team t ON t.id = cand.opponent_id
  LEFT JOIN core.country c ON c.id = t.country_id
 GROUP BY 1 ORDER BY 2 DESC;

-- 5. Szezon és verseny.
SELECT competition, comp_cc, season, round_label, status,
       count(*) AS matches, min(kickoff_at::date) AS first_d, max(kickoff_at::date) AS last_d
  FROM cand
 GROUP BY 1,2,3,4,5 ORDER BY first_d;

-- 6. Természetes kulcs ütközés az átkötés után (ugyanaz a meccs a CL entitáson).
CREATE TEMP TABLE clash ON COMMIT DROP AS
SELECT c.match_id,
       (SELECT count(*) FROM core.match m2
         WHERE m2.id <> c.match_id
           AND m2.competition_id = c.competition_id
           AND m2.season_id = c.season_id
           AND m2.round_label IS NOT DISTINCT FROM c.round_label
           AND m2.kickoff_at = c.kickoff_at
           AND (   (m2.home_team_id = c.home_team_id AND m2.away_team_id = c.away_team_id)
                OR (m2.home_team_id = c.away_team_id AND m2.away_team_id = c.home_team_id))) AS same_key
  FROM cand c;

SELECT count(*) FILTER (WHERE same_key > 0) AS collisions,
       count(*) AS checked
  FROM clash;

-- 7. Jelenlegi gate-állapot.
SELECT coalesce(g.state,'nincs gate') AS state, count(*) AS matches
  FROM cand LEFT JOIN ops.publish_gate g ON g.match_id = cand.match_id
 GROUP BY 1 ORDER BY 2 DESC;

-- 8. Verdikt.
SELECT CASE
         WHEN (SELECT count(*) FROM cand) = 0                    THEN 'nincs relink (nincs érintett meccs)'
         WHEN (SELECT count(*) FROM clash WHERE same_key > 0) > 0 THEN 'nincs relink (kulcsütközés)'
         WHEN NOT EXISTS (SELECT 1 FROM core.entity e
                            JOIN core.team t ON t.entity_id = e.id
                            JOIN core.country c ON c.id = t.country_id
                           WHERE e.id = '01a255fc-18d9-724c-9595-11bac343333c'
                             AND e.merged_into_id IS NULL AND c.code = 'CL'
                             AND t.gender = 'male' AND t.age_group = 'senior' AND t.branch = 'senior')
                                                              THEN 'nincs relink (cél entitás nem alkalmas)'
         ELSE 'relink → Linares (CL)'
       END AS verdict;

ROLLBACK;
