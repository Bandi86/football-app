-- Képesség-alapú fedettség-ellenőrző (read-only) — 2026-12-24
-- Adatcsoportonként mutatja, melyik kanonikus táblát melyik forrás tölti,
-- hol van egyszeres függőség, és hol képes a tartalék forrás kiegészíteni.
-- Lásd: docs/operations/forras-kepesseg-katalogus.md

\pset pager off
\pset fieldsep ' | '

\echo '== 1) Kanonikus részletes táblák forrásonként (2026-12-18..24, lezárt meccsek) =='
WITH fin AS (SELECT id FROM core.match WHERE status='finished' AND (kickoff_at AT TIME ZONE 'UTC')::date BETWEEN '2026-12-18' AND '2026-12-24')
SELECT 'match_insight' tbl, sp.code src, count(*) rows, count(DISTINCT f.id) matches FROM fact.match_insight t JOIN ops.source sp ON sp.id=t.source_id JOIN fin f ON f.id=t.match_id GROUP BY 1,2
UNION ALL SELECT 'match_environment', sp.code, count(*), count(DISTINCT f.id) FROM fact.match_environment t JOIN ops.source sp ON sp.id=t.source_id JOIN fin f ON f.id=t.match_id GROUP BY 1,2
UNION ALL SELECT 'match_incidents', sp.code, count(*), count(DISTINCT f.id) FROM fact.match_incidents t JOIN ops.source sp ON sp.id=t.source_id JOIN fin f ON f.id=t.match_id GROUP BY 1,2
UNION ALL SELECT 'match_lineups', sp.code, count(*), count(DISTINCT f.id) FROM fact.match_lineups t JOIN ops.source sp ON sp.id=t.source_id JOIN fin f ON f.id=t.match_id GROUP BY 1,2
UNION ALL SELECT 'match_player_stats', sp.code, count(*), count(DISTINCT f.id) FROM fact.match_player_stats t JOIN ops.source sp ON sp.id=t.source_id JOIN fin f ON f.id=t.match_id GROUP BY 1,2
UNION ALL SELECT 'match_stats', sp.code, count(*), count(DISTINCT f.id) FROM fact.match_stats t JOIN ops.source sp ON sp.id=t.source_id JOIN fin f ON f.id=t.match_id GROUP BY 1,2
UNION ALL SELECT 'match_team_stats', sp.code, count(*), count(DISTINCT f.id) FROM fact.match_team_stats t JOIN ops.source sp ON sp.id=t.source_id JOIN fin f ON f.id=t.match_id GROUP BY 1,2
UNION ALL SELECT 'odds_quote', sp.code, count(*), count(DISTINCT f.id) FROM fact.odds_quote t JOIN ops.source sp ON sp.id=t.source_id JOIN fin f ON f.id=t.match_id GROUP BY 1,2
ORDER BY 1,3 DESC;

\echo '== 2) Keresztforrásos kiegészítés (research nélkül egyedül adó források) =='
WITH fin AS (SELECT id FROM core.match WHERE status='finished' AND (kickoff_at AT TIME ZONE 'UTC')::date BETWEEN '2026-12-18' AND '2026-12-24'),
srcs AS (
  SELECT 'match_stats' cat, f.id mid, sp.code src FROM fact.match_stats t JOIN ops.source sp ON sp.id=t.source_id JOIN fin f ON f.id=t.match_id
  UNION SELECT 'match_team_stats', f.id, sp.code FROM fact.match_team_stats t JOIN ops.source sp ON sp.id=t.source_id JOIN fin f ON f.id=t.match_id
  UNION SELECT 'match_incidents', f.id, sp.code FROM fact.match_incidents t JOIN ops.source sp ON sp.id=t.source_id JOIN fin f ON f.id=t.match_id
  UNION SELECT 'match_lineups', f.id, sp.code FROM fact.match_lineups t JOIN ops.source sp ON sp.id=t.source_id JOIN fin f ON f.id=t.match_id
  UNION SELECT 'odds_quote', f.id, sp.code FROM fact.odds_quote t JOIN ops.source sp ON sp.id=t.source_id JOIN fin f ON f.id=t.match_id
)
SELECT cat,
       count(DISTINCT mid) FILTER (WHERE src='research') research,
       count(DISTINCT mid) FILTER (WHERE src<>'research') other,
       count(DISTINCT mid) FILTER (WHERE src<>'research' AND NOT EXISTS (SELECT 1 FROM srcs r WHERE r.cat=srcs.cat AND r.mid=srcs.mid AND r.src='research')) only_other,
       count(DISTINCT mid) total
FROM srcs GROUP BY 1 ORDER BY 1;

\echo '== 3) Összeállított odds piacok (match_detail.rs képesség-alapú összefogása) =='
WITH fin AS (SELECT id FROM core.match WHERE status='finished' AND (kickoff_at AT TIME ZONE 'UTC')::date BETWEEN '2026-12-18' AND '2026-12-24')
SELECT count(DISTINCT q.match_id) odds_matches,
       count(DISTINCT q.bookmaker) bookmakers,
       count(*) quotes,
       count(DISTINCT (q.match_id, q.market, q.outcome, q.line)) distinct_markets
FROM fact.odds_quote q JOIN fin f ON f.id=q.match_id;
