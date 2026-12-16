-- 2026-12-16 — Primera B [CL] 2026/27: a 7 harmadik osztályú csapat sorainak mérése.
--
-- Cél: a `Primera B` [CL] `2026/27` szezon(ok)ban azok a sorok, amelyekben a
-- 7 harmadik osztályú (Segunda División Profesional / Liga de Segunda) csapat
-- valamelyike szerepel.
--
-- CSAK OLVAS: minden írás a végén ROLLBACK; a script csak mér.
-- Futtatás:  psql "$DATABASE_URL" -X -P pager=off -v ON_ERROR_STOP=1 \
--              -f scripts/archive/2026-12/check-2026-12-16-primera-b-cl-third-division-rows.sql

BEGIN;

CREATE TEMP TABLE seven (name text PRIMARY KEY) ON COMMIT DROP;
INSERT INTO seven VALUES
  ('Colchagua'), ('Lota Schwager'), ('Deportes Rengo'), ('Provincial Osorno'),
  ('General Velásquez'), ('Santiago Morning'), ('Linares Deportivo');

CREATE TEMP TABLE rows AS
SELECT m.id, m.kickoff_at, m.status, m.kickoff_precision, m.duplicate_placeholder,
       m.round_label, m.competition_id, m.season_id,
       c.name AS competition, cc.code AS competition_cc, s.label AS season_label,
       he.canonical_name AS home, ae.canonical_name AS away,
       (he.canonical_name IN (SELECT name FROM seven)) AS home_seven,
       (ae.canonical_name IN (SELECT name FROM seven)) AS away_seven,
       EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = m.id) AS has_result,
       (SELECT count(*) FROM fact.provenance p
         WHERE p.subject_kind = 'match' AND p.subject_id = m.id) AS provenance_rows,
       EXISTS (SELECT 1 FROM ops.editorial_hold h WHERE h.match_id = m.id) AS held,
       (SELECT count(*) FROM ops.dedupe_archive d WHERE d.duplicate_id = m.id) AS archived_as_dup
  FROM core.match m
  JOIN core.competition c ON c.id = m.competition_id
  LEFT JOIN core.country cc ON cc.id = c.country_id
  LEFT JOIN core.season s ON s.id = m.season_id
  JOIN core.team th ON th.id = m.home_team_id
  JOIN core.entity he ON he.id = th.entity_id
  JOIN core.team ta ON ta.id = m.away_team_id
  JOIN core.entity ae ON ae.id = ta.entity_id
 WHERE c.name = 'Primera B' AND cc.code = 'CL' AND s.label = '2026/27'
   AND (he.canonical_name IN (SELECT name FROM seven)
        OR ae.canonical_name IN (SELECT name FROM seven));

-- 0) Összesítő
SELECT '0_osszesito' AS szakasz,
       count(*) AS sorok,
       count(DISTINCT CASE WHEN home_seven THEN home ELSE away END) AS erintett_csapat_ebbol,
       count(*) FILTER (WHERE status = 'finished') AS finished,
       count(*) FILTER (WHERE status = 'canceled') AS canceled,
       count(*) FILTER (WHERE home_seven AND away_seven) AS mindketto_het,
       count(*) FILTER (WHERE has_result) AS eredmenyes,
       count(*) FILTER (WHERE held) AS hold_alatt,
       count(*) FILTER (WHERE archived_as_dup > 0) AS archiv_duplikatum,
       min(kickoff_at)::date AS tol, max(kickoff_at)::date AS ig
  FROM rows;

-- 1) Szezononkénti bontás (a Primera B [CL] 2026/27-nek két season-sora van)
SELECT season_id, competition, season_label,
       (SELECT c2.name FROM core.competition c2 JOIN core.season s2 ON s2.competition_id = c2.id
         WHERE s2.id = rows.season_id) AS season_tulajdonos_verseny,
       count(*) AS sorok,
       count(*) FILTER (WHERE status = 'finished') AS finished,
       count(*) FILTER (WHERE status = 'canceled') AS canceled
  FROM rows
 GROUP BY 1,2,3
 ORDER BY 1;

-- 2) Csapatonkénti bontás
SELECT sv.name AS csapat,
       (SELECT count(*) FROM rows r WHERE r.home = sv.name) AS hazai,
       (SELECT count(*) FROM rows r WHERE r.away = sv.name) AS vendeg,
       (SELECT count(*) FROM rows r WHERE r.home = sv.name OR r.away = sv.name) AS osszes,
       (SELECT count(*) FROM rows r WHERE (r.home = sv.name OR r.away = sv.name) AND r.status = 'finished') AS finished,
       (SELECT count(*) FROM rows r WHERE (r.home = sv.name OR r.away = sv.name) AND r.status = 'canceled') AS canceled
  FROM seven sv ORDER BY 4 DESC, 1;

-- 3) Sorok listája
SELECT id, to_char(kickoff_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI') AS ko_utc,
       status, round_label AS rl, kickoff_precision AS prec, duplicate_placeholder AS ph,
       home, away, season_id, has_result, provenance_rows AS prov, held
  FROM rows ORDER BY kickoff_at, home;

-- 4) Kapu-állapot
SELECT g.state, count(*), array_agg(DISTINCT b) FILTER (WHERE b IS NOT NULL) AS blockers
  FROM rows r JOIN ops.publish_gate g ON g.match_id = r.id
  LEFT JOIN LATERAL jsonb_array_elements_text(g.blockers) b ON true
 GROUP BY 1 ORDER BY 1;

-- 5) Összevetés: a "tiszta" Primera B [CL] 2026/27 szezon (112 sor) és a 7 csapat
SELECT s.id AS season_id, s.label,
       (SELECT count(*) FROM core.match m WHERE m.season_id = s.id) AS szezon_sorok,
       (SELECT count(*) FROM core.match m WHERE m.season_id = s.id AND m.id IN (SELECT id FROM rows)) AS het_csapatos_sor
  FROM core.season s
 WHERE s.id IN ('01a1fb4d-0065-7357-b2a5-e6aba372d980', '01a1e933-6b8a-771b-ad14-028c852c8904')
 ORDER BY 1;

-- 6) Harmadosztályú nyomok a DB-ben (chilei 2026/27, harmadik osztály)
SELECT c.name, s.label, count(m.id) AS meccs
  FROM core.competition c JOIN core.country cc ON cc.id = c.country_id
  LEFT JOIN core.season s ON s.competition_id = c.id
  LEFT JOIN core.match m ON m.season_id = s.id
 WHERE cc.code = 'CL' AND (c.name ILIKE '%Segunda Division%' OR c.name = 'Tercera A')
 GROUP BY 1,2 ORDER BY 1,2;

ROLLBACK;
