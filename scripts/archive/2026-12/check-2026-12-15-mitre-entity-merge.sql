-- 2026-12-15 — Read-only ellenőrzés a két Mitre-csapatentitás összevonásához
-- (Primera Nacional [AR]: "Mitre Santiago d. Estero" vs "Club Atlético Mitre").
--
-- Terv: docs/superpowers/plans/2026-12-15-mitre-entity-merge.md
-- Futtatás: psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--             -f scripts/archive/2026-12/check-2026-12-15-mitre-entity-merge.sql
-- Ez a script NEM ír.

\set ON_ERROR_STOP on
-- A: "Club Atlético Mitre" (14 meccs, research); B: "Mitre Santiago d. Estero" (268 meccs, v1)
\set a '''01a20d19-5fc4-75ad-bed1-df3f024f8269'''
\set b '''01a25b4d-8e9f-7028-b9c6-68a523475092'''

\echo '--- 1. A két entitás és kontextusa ---'
SELECT e.id, e.canonical_name, e.created_at,
       t.id AS team_id, t.name, co.code AS orszag, t.gender, t.age_group, t.branch,
       (SELECT count(*) FROM core.match m WHERE m.home_team_id = t.id OR m.away_team_id = t.id) AS meccs
  FROM core.entity e JOIN core.team t ON t.entity_id = e.id LEFT JOIN core.country co ON co.id = t.country_id
 WHERE e.id IN (:a, :b) ORDER BY e.created_at;

\echo '--- 2. A két 2026-10-11-i Mitre – Colón sor ---'
SELECT m.id, m.round_label AS fordulo,
       to_char(m.kickoff_at AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI') AS ko_utc,
       to_char(m.kickoff_at AT TIME ZONE 'Europe/Budapest','YYYY-MM-DD HH24:MI') AS ko_bp,
       m.kickoff_precision AS prec, m.competition_timezone AS tz, m.status,
       r.home_ft || '-' || r.away_ft AS ft, m.created_at
  FROM core.match m LEFT JOIN core.match_result r ON r.match_id = m.id
 WHERE m.id IN ('01a20dc5-78bc-77ee-8009-dde4076cdc29', '01a25b55-1892-7418-92af-e1eddea70be7')
 ORDER BY m.kickoff_at;

\echo '--- 3. A két 2026-10-11-i sor gyermekei (link, provenance-forrás, kapu) ---'
WITH x AS (SELECT unnest(ARRAY['01a20dc5-78bc-77ee-8009-dde4076cdc29','01a25b55-1892-7418-92af-e1eddea70be7']::uuid[]) mid)
SELECT 'link' AS src, l.match_id, l.label, l.url
  FROM fact.match_link l WHERE l.match_id IN (SELECT mid FROM x)
UNION ALL
SELECT 'prov:' || p.field_key, p.subject_id, 'selected', s.code
  FROM fact.provenance p JOIN stage.observation o ON o.id = p.observation_id JOIN ops.source s ON s.id = o.source_id
 WHERE p.subject_kind = 'match' AND p.subject_id IN (SELECT mid FROM x) AND p.is_selected
UNION ALL
SELECT 'gate', g.match_id, g.state, g.publish_date::text
  FROM ops.publish_gate g WHERE g.match_id IN (SELECT mid FROM x)
ORDER BY 2, 1, 4;

\echo '--- 4. Bridge-ek és aliasok ---'
SELECT 'ref' AS tipus, r.entity_id, s.code || ' ' || r.source_entity_id AS ertek, r.status
  FROM identity.source_entity_ref r JOIN ops.source s ON s.id = r.source_id
 WHERE r.entity_id IN (:a, :b) AND r.entity_kind = 'team'
UNION ALL
SELECT 'alias', al.entity_id, al.alias || ' (' || al.status || ', ' || coalesce(al.method,'') || ')', al.country_code
  FROM identity.alias al WHERE al.entity_id IN (:a, :b)
ORDER BY 2, 1, 3;

\echo '--- 5. Parositott meccsek a ket entitas kozott (azonos irany + eredmeny + <=36 ora) ---'
WITH a AS (
    SELECT m.id, m.kickoff_at, m.round_label, (m.kickoff_at AT TIME ZONE 'UTC')::date AS nap,
           CASE WHEN m.home_team_id = :a THEN m.away_team_id ELSE m.home_team_id END AS opp,
           (m.home_team_id = :a) AS home, r.home_ft, r.away_ft, m.season_id
      FROM core.match m LEFT JOIN core.match_result r ON r.match_id = m.id
     WHERE (m.home_team_id = :a OR m.away_team_id = :a)
       AND m.season_id = '01a1fa06-171a-7657-b300-a524fe3e2b8a'
), b AS (
    SELECT m.id, m.kickoff_at, m.round_label, (m.kickoff_at AT TIME ZONE 'UTC')::date AS nap,
           CASE WHEN m.home_team_id = :b THEN m.away_team_id ELSE m.home_team_id END AS opp,
           (m.home_team_id = :b) AS home, r.home_ft, r.away_ft, m.season_id
      FROM core.match m LEFT JOIN core.match_result r ON r.match_id = m.id
     WHERE (m.home_team_id = :b OR m.away_team_id = :b)
       AND m.season_id IN ('01a1fa06-171a-7657-b300-a524fe3e2b8a', '01a1e933-6b8a-771b-ad14-028c852c8904')
)
SELECT a.id AS a_sor, a.round_label AS a_ford, to_char(a.kickoff_at AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI') AS a_ko, a.nap AS a_nap,
       a.home_ft || '-' || a.away_ft AS a_ft,
       b.id AS b_sor, to_char(b.kickoff_at AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI') AS b_ko, b.nap AS b_nap,
       b.home_ft || '-' || b.away_ft AS b_ft,
       (a.nap = b.nap) AS azonos_utc_nap,
       (a.season_id = b.season_id) AS azonos_szezon,
       (a.opp = b.opp) AS azonos_ellenfel_entitas,
       eh.canonical_name AS a_ellenfel, eb.canonical_name AS b_ellenfel
  FROM a JOIN b ON a.home = b.home
       AND a.home_ft = b.home_ft AND a.away_ft = b.away_ft
       AND abs(extract(epoch FROM (a.kickoff_at - b.kickoff_at))) <= 36*3600
  JOIN core.team t1 ON t1.id = a.opp JOIN core.entity eh ON eh.id = t1.entity_id
  JOIN core.team t2 ON t2.id = b.opp JOIN core.entity eb ON eb.id = t2.entity_id
 ORDER BY a.kickoff_at;

\echo '--- 6. Összesítő: mi történne a merge után (számolt, írás nélkül) ---'
WITH a AS (SELECT m.id, m.kickoff_at, (m.kickoff_at AT TIME ZONE 'UTC')::date nap, (m.home_team_id = :a) home, r.home_ft, r.away_ft
             FROM core.match m LEFT JOIN core.match_result r ON r.match_id = m.id
            WHERE (m.home_team_id = :a OR m.away_team_id = :a) AND m.season_id = '01a1fa06-171a-7657-b300-a524fe3e2b8a'),
     b AS (SELECT m.id, m.kickoff_at, (m.kickoff_at AT TIME ZONE 'UTC')::date nap, (m.home_team_id = :b) home, r.home_ft, r.away_ft
             FROM core.match m LEFT JOIN core.match_result r ON r.match_id = m.id
            WHERE (m.home_team_id = :b OR m.away_team_id = :b)
              AND m.season_id IN ('01a1fa06-171a-7657-b300-a524fe3e2b8a', '01a1e933-6b8a-771b-ad14-028c852c8904')),
     pairs AS (
       SELECT a.id a_id, b.id b_id, a.kickoff_at = b.kickoff_at exact, a.nap = b.nap sameday
         FROM a JOIN b ON a.home = b.home AND a.home_ft = b.home_ft AND a.away_ft = b.away_ft
       WHERE abs(extract(epoch FROM (a.kickoff_at - b.kickoff_at))) <= 36*3600
     )
SELECT (SELECT count(*) FROM core.match m WHERE m.home_team_id = :a OR m.away_team_id = :a) AS a_meccs,
       (SELECT count(*) FROM core.match m WHERE m.home_team_id = :b OR m.away_team_id = :b) AS b_meccs,
       (SELECT count(*) FROM pairs) AS parok,
       (SELECT count(*) FROM pairs WHERE exact) AS pontos_duplikatum,
       (SELECT count(*) FROM pairs WHERE sameday) AS azonos_napi_fixture,
       (SELECT count(*) FROM pairs WHERE NOT sameday) AS kulon_napi_fixture,
       (SELECT count(*) FROM core.standing s WHERE s.team_id = :a) AS a_tabella,
       (SELECT count(*) FROM core.standing s WHERE s.team_id = :b) AS b_tabella,
       (SELECT count(*) FROM fact.season_team_stats x WHERE x.team_id = :a) AS a_szezonstat,
       (SELECT count(*) FROM fact.season_team_stats x WHERE x.team_id = :b) AS b_szezonstat,
       (SELECT count(*) FROM ops.asset o WHERE o.entity_kind = 'team' AND o.entity_id IN (:a, :b)) AS asset,
       (SELECT count(*) FROM core.match m WHERE (m.home_team_id = :b OR m.away_team_id = :b)
          AND m.season_id = '01a1e933-6b8a-771b-ad14-028c852c8904') AS b_rossz_szezonban;
