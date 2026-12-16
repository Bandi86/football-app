-- 2026-12-13 — Read-only ellenőrzés a 2026-07-11-i
-- Huracán Ingeniero White – Colón sorra.
--
-- Terv: docs/superpowers/plans/2026-12-13-laliga2-huracan-iw-colon-decision.md
-- Futtatás: psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--             -f scripts/archive/2026-12/check-2026-12-13-huracan-iw-colon-row.sql
-- Ez a script NEM ír.

\set ON_ERROR_STOP on
\set mid '''01a1e9e9-2d4f-76da-ad8a-e438cde112f2'''

\echo '--- 1. A sor jelenlegi állapota (üres eredmény = már törölve) ---'
SELECT m.id, m.status, m.kickoff_precision AS prec,
       to_char(m.kickoff_at AT TIME ZONE 'Europe/Budapest', 'YYYY-MM-DD HH24:MI') AS ko_hu,
       s.label AS season, c.name AS competition,
       h.name AS home, a.name AS away,
       r.home_ft, r.away_ft, r.home_ht, r.away_ht
  FROM core.match m
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.team a ON a.id = m.away_team_id
  JOIN core.competition c ON c.id = m.competition_id
  LEFT JOIN core.season s ON s.id = m.season_id
  LEFT JOIN core.match_result r ON r.match_id = m.id
 WHERE m.id = :mid;

\echo '--- 2. Kapcsolódó sorok száma (törlés előtt/után) ---'
WITH dep AS (
    SELECT 'match_result' AS tabla, count(*) FROM core.match_result WHERE match_id = :mid
    UNION ALL SELECT 'publish_gate', count(*) FROM ops.publish_gate WHERE match_id = :mid
    UNION ALL SELECT 'provenance', count(*) FROM fact.provenance
                WHERE subject_kind = 'match' AND subject_id = :mid
    UNION ALL SELECT 'source_entity_ref (active)', count(*) FROM identity.source_entity_ref
                WHERE entity_kind = 'match' AND entity_id = :mid AND status = 'active'
    UNION ALL SELECT 'match_link', count(*) FROM fact.match_link WHERE match_id = :mid
    UNION ALL SELECT 'match_stats', count(*) FROM fact.match_stats WHERE match_id = :mid
    UNION ALL SELECT 'odds_snapshot', count(*) FROM fact.odds_snapshot WHERE match_id = :mid
    UNION ALL SELECT 'match_insight', count(*) FROM fact.match_insight WHERE match_id = :mid
    UNION ALL SELECT 'prediction', count(*) FROM analytics.prediction WHERE match_id = :mid
)
SELECT tabla, count FROM dep ORDER BY tabla;

\echo '--- 3. Van-e Huracán Ingeniero White másik Primera Nacional sora? ---'
SELECT count(*) AS pn_sorok
  FROM core.match m
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.team a ON a.id = m.away_team_id
  JOIN core.competition c ON c.id = m.competition_id
 WHERE c.name = 'Primera Nacional'
   AND (h.name = 'Huracán Ingeniero White' OR a.name = 'Huracán Ingeniero White');

\echo '--- 4. Colón 2026-07-01..20-i sorai (a valódi 20. fordulós pár hiányzik) ---'
SELECT m.id, to_char(m.kickoff_at AT TIME ZONE 'Europe/Budapest', 'YYYY-MM-DD HH24:MI') AS ko_hu,
       m.status, h.name AS home, a.name AS away, r.home_ft, r.away_ft
  FROM core.match m
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.team a ON a.id = m.away_team_id
  JOIN core.competition c ON c.id = m.competition_id
  LEFT JOIN core.match_result r ON r.match_id = m.id
 WHERE c.name = 'Primera Nacional'
   AND (h.name = 'Colón' OR a.name = 'Colón')
   AND m.kickoff_at BETWEEN '2026-07-01' AND '2026-07-20'
 ORDER BY m.kickoff_at;

\echo '--- 5. Készült-e már archiváló audit-esemény erre a sorra? ---'
SELECT id, action, created_at, detail->>'policy' AS policy
  FROM ops.audit_event
 WHERE subject_kind = 'match' AND subject_id = :mid
   AND action = 'match_delete_artifact';
