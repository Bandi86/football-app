-- 2026-12-15 — Read-only ellenőrzés a 2026-07-12-i Colón – Central Norte
-- (20. forduló, 4:0) Primera Nacional sorra és a duplikátum-kockázatra.
--
-- Terv: docs/decisions/2026-12-15-primera-nacional-colon-central-norte-fill.md
-- Futtatás: psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--             -f scripts/archive/2026-12/check-2026-12-15-colon-central-norte.sql
-- Ez a script NEM ír.

\set ON_ERROR_STOP on

\echo '--- 1. Létezik-e már a sor? (üres eredmény = nincs) ---'
SELECT m.id, m.status, m.kickoff_precision AS prec,
       to_char(m.kickoff_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI') AS ko_utc,
       s.label AS season, co.name AS competition, m.round_label,
       h.name AS home, a.name AS away, r.home_ft, r.away_ft
  FROM core.match m
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.team a ON a.id = m.away_team_id
  JOIN core.competition co ON co.id = m.competition_id
  LEFT JOIN core.season s ON s.id = m.season_id
  LEFT JOIN core.match_result r ON r.match_id = m.id
 WHERE m.competition_id = '01a1fa06-171a-7657-b300-a5232109d2a4'
   AND m.round_label = '20'
   AND least(h.name, a.name) = 'Central Norte' AND greatest(h.name, a.name) = 'Colón'
   AND m.kickoff_at >= '2026-07-11' AND m.kickoff_at < '2026-07-13';

\echo '--- 2. A csapatpár összes meccse (bármely verseny) ---'
SELECT m.id, co.name AS competition, s.label AS season, co2.code AS comp_country,
       to_char(m.kickoff_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI') AS ko_utc,
       m.status, m.round_label, h.name AS home, a.name AS away, r.home_ft, r.away_ft
  FROM core.match m
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.team a ON a.id = m.away_team_id
  JOIN core.competition co ON co.id = m.competition_id
  LEFT JOIN core.country co2 ON co2.id = co.country_id
  LEFT JOIN core.season s ON s.id = m.season_id
  LEFT JOIN core.match_result r ON r.match_id = m.id
 WHERE (m.home_team_id = '01a1e9e6-e876-7381-8243-a69d93e74749' AND m.away_team_id = '01a20d19-5c1e-74b5-b8de-30e0b2db79b4')
    OR (m.home_team_id = '01a20d19-5c1e-74b5-b8de-30e0b2db79b4' AND m.away_team_id = '01a1e9e6-e876-7381-8243-a69d93e74749')
 ORDER BY m.kickoff_at;

\echo '--- 3. Duplikátum-próbák (mind 0 kell, kivéve a végleges sor 1) ---'
SELECT
  (SELECT count(*) FROM core.match m
    WHERE m.competition_id = '01a1fa06-171a-7657-b300-a5232109d2a4'
      AND m.season_id = '01a201f3-cf36-71b0-8c39-4dbd1da6fce2'
      AND m.round_label = '20'
      AND m.home_team_id = '01a1e9e6-e876-7381-8243-a69d93e74749'
      AND m.away_team_id = '01a20d19-5c1e-74b5-b8de-30e0b2db79b4'
      AND m.kickoff_at = '2026-07-12 12:00:00+00') AS natural_kulcs,
  (SELECT count(*) FROM core.match m
    WHERE m.competition_id = '01a1fa06-171a-7657-b300-a5232109d2a4'
      AND ((m.home_team_id = '01a1e9e6-e876-7381-8243-a69d93e74749' AND m.away_team_id = '01a20d19-5c1e-74b5-b8de-30e0b2db79b4')
        OR (m.home_team_id = '01a20d19-5c1e-74b5-b8de-30e0b2db79b4' AND m.away_team_id = '01a1e9e6-e876-7381-8243-a69d93e74749'))
      AND m.kickoff_at::date BETWEEN '2026-07-05' AND '2026-07-19') AS par_primera_nacional_2het,
  (SELECT count(*) FROM core.match m
    WHERE m.kickoff_at::date = '2026-07-12'
      AND ((m.home_team_id = '01a1e9e6-e876-7381-8243-a69d93e74749' AND m.away_team_id = '01a20d19-5c1e-74b5-b8de-30e0b2db79b4')
        OR (m.home_team_id = '01a20d19-5c1e-74b5-b8de-30e0b2db79b4' AND m.away_team_id = '01a1e9e6-e876-7381-8243-a69d93e74749'))) AS par_azonos_nap_bárhol,
  (SELECT count(*) FROM core.match m
    WHERE m.competition_id = '01a1fa06-171a-7657-b300-a5232109d2a4'
      AND m.season_id = '01a201f3-cf36-71b0-8c39-4dbd1da6fce2') AS pn_2026_meccsek;

\echo '--- 4. A környező Colón-sorok (2026-07-01..07-20) ---'
SELECT m.id, s.label AS season, m.round_label,
       to_char(m.kickoff_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI') AS ko_utc,
       m.kickoff_precision AS prec, m.status, h.name AS home, a.name AS away, r.home_ft, r.away_ft
  FROM core.match m
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.team a ON a.id = m.away_team_id
  JOIN core.competition co ON co.id = m.competition_id
  LEFT JOIN core.season s ON s.id = m.season_id
  LEFT JOIN core.match_result r ON r.match_id = m.id
 WHERE co.name = 'Primera Nacional'
   AND (h.name = 'Colón' OR a.name = 'Colón')
   AND m.kickoff_at BETWEEN '2026-07-01' AND '2026-07-20'
 ORDER BY m.kickoff_at;

\echo '--- 5. Készült-e már pótló audit-esemény? (0 kell az első futás előtt) ---'
SELECT count(*) AS audit
  FROM ops.audit_event
 WHERE action = 'match_create_fill'
   AND detail->>'policy' = 'primera-nacional-colon-central-norte-fill-2026-12-15';
