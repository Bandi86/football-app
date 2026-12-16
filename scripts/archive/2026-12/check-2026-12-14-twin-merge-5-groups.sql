-- 2026-12-14 — Az 5 névazonos iker merge-terve (csak olvasás, nulla írás).
--
-- CSOPORTOK
--   1. Al Ahli Tripoli   (LY)  XX 6 meccs  ↔ LY 4 meccs
--   2. La Baule-Le Pouliguen (FR) XX 1 ↔ FR 1
--   3. Mjällby           (SE)  XX 701 ↔ SE 1, SE 0, XX 0
--   4. Sablé             (FR)  XX 1 ↔ FR 16, FR 1
--   5. Saint-Pierre Milizac (FR) XX 1 ↔ FR 4
--
-- Mit mér:
--   1. entitásonként: ország, meccsszám, ref, alias, név-alak (fold);
--   2. csoportonként: a merge-őr mai verdiktje (név és kontextus);
--   3. duplikált meccs a csoporton belül (azonos pillanat + azonos csapatpár);
--   4. a tervezett lépések sorrendje és a meccsmozgás.
--
-- Futtatás:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/check-2026-12-14-twin-merge-5-groups.sql

\set ON_ERROR_STOP on

BEGIN;

CREATE TEMP TABLE grp (grp text, survivor uuid, entity uuid, role text) ON COMMIT DROP;
INSERT INTO grp VALUES
  ('01 Al Ahli Tripoli',      '01a1fc05-44b3-7580-8016-c3e2ec1a9cd5', '01a1fc05-44b3-7580-8016-c3e2ec1a9cd5', 'survivor'),
  ('01 Al Ahli Tripoli',      '01a1fc05-44b3-7580-8016-c3e2ec1a9cd5', '01a1fa06-72fd-75cf-86f4-6d44726c6f19', 'merge'),
  ('02 La Baule-Le Pouliguen','01a1fb4c-8d89-73a3-aaa6-6ef0d706ef3d', '01a1fb4c-8d89-73a3-aaa6-6ef0d706ef3d', 'survivor'),
  ('02 La Baule-Le Pouliguen','01a1fb4c-8d89-73a3-aaa6-6ef0d706ef3d', '01a1fc05-705d-72fb-81c3-936b0006d591', 'merge'),
  ('03 Mjällby',              '01a1fc05-33a9-7489-b431-8699a9c69c33', '01a1fc05-33a9-7489-b431-8699a9c69c33', 'survivor'),
  ('03 Mjällby',              '01a1fc05-33a9-7489-b431-8699a9c69c33', '01a1fa06-0c32-7657-9406-adff73823489', 'merge'),
  ('03 Mjällby',              '01a1fc05-33a9-7489-b431-8699a9c69c33', '01a1fdc9-2dbf-73a1-abfd-0715d016a653', 'merge'),
  ('03 Mjällby',              '01a1fc05-33a9-7489-b431-8699a9c69c33', '01a25ea7-c7dd-764f-bc6c-fda285a1339b', 'merge'),
  ('04 Sablé',                '01a25530-fdb1-735a-a941-f60171312ba9', '01a25530-fdb1-735a-a941-f60171312ba9', 'survivor'),
  ('04 Sablé',                '01a25530-fdb1-735a-a941-f60171312ba9', '01a1fc05-6daf-708d-9d80-da1f50273082', 'merge'),
  ('04 Sablé',                '01a25530-fdb1-735a-a941-f60171312ba9', '01a1fb4c-8b55-7544-a786-ecd83d20e794', 'merge'),
  ('05 Saint-Pierre Milizac', '01a1fb4c-8d1f-70aa-b2f1-1a207f510940', '01a1fb4c-8d1f-70aa-b2f1-1a207f510940', 'survivor'),
  ('05 Saint-Pierre Milizac', '01a1fb4c-8d1f-70aa-b2f1-1a207f510940', '01a1fc05-6e78-7037-87a6-38a8550dcc4e', 'merge');

-- 1. Entitásonkénti kép.
CREATE TEMP TABLE ent ON COMMIT DROP AS
SELECT g.grp, g.role, e.id AS entity_id, e.canonical_name,
       identity.fold_name(e.canonical_name) AS folded,
       coalesce(c.code,'NULL') AS cc, t.id AS team_id, e.merged_into_id,
       coalesce(m.n, 0) AS matches,
       (SELECT count(*) FROM identity.source_entity_ref r WHERE r.entity_id = e.id) AS refs,
       (SELECT count(*) FROM identity.alias a WHERE a.entity_id = e.id) AS aliases
  FROM grp g
  JOIN core.entity e ON e.id = g.entity
  LEFT JOIN core.team t ON t.entity_id = e.id
  LEFT JOIN core.country c ON c.id = t.country_id
  LEFT JOIN LATERAL (SELECT count(*) AS n FROM core.match x
                      WHERE x.home_team_id = t.id OR x.away_team_id = t.id) m ON true
 ORDER BY 1, 2 DESC, 5;

SELECT grp, role, canonical_name, folded, cc, matches, refs, aliases,
       (merged_into_id IS NULL) AS alive
  FROM ent;

-- 2. A merge-őr mai verdiktje párban (a CLI ugyanezt a két feltételt nézi:
--    azonos foldolt név, azonos ország/nem/korosztály/ág).
SELECT s.grp, s.canonical_name AS survivor, d.canonical_name AS victim,
       (s.folded = d.folded)                     AS name_ok,
       (s.cc IS NOT DISTINCT FROM d.cc)          AS context_ok,
       CASE WHEN s.folded = d.folded AND s.cc IS NOT DISTINCT FROM d.cc THEN 'merge futhat'
            WHEN s.cc IS NOT DISTINCT FROM d.cc THEN 'előbb ország-pótlás'
            WHEN s.folded = d.folded            THEN 'előbb ország-pótlás + utána merge'
            ELSE 'ország-pótlás + via-alias kell' END AS step
  FROM ent s JOIN ent d ON d.grp = s.grp AND s.role = 'survivor' AND d.role = 'merge'
 ORDER BY 1, 3;

-- 3. Duplikált meccs a csoporton belül: azonos pillanat + azonos csapatpár.
WITH mem AS (SELECT DISTINCT grp, team_id FROM ent)
SELECT g.grp,
       max((SELECT count(*)
          FROM core.match a
          JOIN core.match b ON a.id < b.id AND a.kickoff_at = b.kickoff_at
         WHERE (a.home_team_id = x.team_id OR a.away_team_id = x.team_id)
           AND (b.home_team_id = x.team_id OR b.away_team_id = x.team_id)
           AND least(a.home_team_id, a.away_team_id) = least(b.home_team_id, b.away_team_id)
           AND greatest(a.home_team_id, a.away_team_id) = greatest(b.home_team_id, b.away_team_id))) AS same_moment_same_pair
  FROM (SELECT DISTINCT grp FROM mem) g
  JOIN mem x ON x.grp = g.grp
 GROUP BY 1 ORDER BY 1;

-- 4. Csoport-összegzés: meccsmozgás és ország-pótlás.
SELECT e.grp,
       count(*) FILTER (WHERE role = 'survivor')             AS entities_kept,
       count(*) FILTER (WHERE role = 'merge')                AS merges,
       sum(matches) FILTER (WHERE role = 'survivor')         AS survivor_matches,
       sum(matches) FILTER (WHERE role = 'merge')            AS matches_moved,
       sum(matches)                                          AS matches_after,
       count(*) FILTER (WHERE role = 'merge' AND cc = 'XX')  AS xx_to_fill,
       count(*) FILTER (WHERE role = 'survivor' AND cc = 'XX') AS survivor_needs_fill
  FROM ent e
 GROUP BY 1 ORDER BY 1;

-- 5. Összesítő.
SELECT (SELECT count(DISTINCT grp) FROM ent)                                       AS groups,
       (SELECT count(*) FROM ent)                                                  AS entities,
       (SELECT count(*) FROM ent WHERE role = 'merge')                             AS merges,
       (SELECT count(*) FROM ent WHERE cc = 'XX')                                  AS xx_entities,
       (SELECT sum(matches) FROM ent WHERE role = 'merge')                         AS matches_moved,
       (SELECT sum(matches) FROM ent)                                              AS matches_after;

ROLLBACK;
