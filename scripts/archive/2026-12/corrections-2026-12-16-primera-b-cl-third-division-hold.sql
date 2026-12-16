-- 2026-12-16 — Primera B [CL] 2026/27: 7 harmadik osztályú csapat sorainak
-- kivétele (editorial hold + audit).
--
-- HÁTTÉR
-- A `Primera B` [CL] `2026/27` szezonban 12 sor olyan csapatokhoz tartozik,
-- amelyek a chilei harmadik osztályban (Segunda División Profesional /
-- "Liga de Segunda") játszanak: Colchagua, Lota Schwager, Deportes Rengo,
-- Provincial Osorno, General Velásquez, Santiago Morning, Linares Deportivo.
-- A DB-ben nincs harmadik osztályú verseny, ahova át lehetne tenni őket.
-- Terv: docs/superpowers/plans/2026-12-16-primera-b-cl-harmadosztaly-kivetel.md
--
-- HATÓKÖR
--   ops.editorial_hold (legfeljebb 12 sor) + ops.audit_event (ugyanannyi).
--   Meccs, eredmény, verseny, szezon, csapat nem változik.
--
-- PÁLYÁZÁS
--   A 7 csapatnév valamelyike hazai vagy vendég oldalon, `Primera B` [CL]
--   verseny, `2026/27` szezoncímke. (A mérő script ugyanezt a halmazt adja.)
--
-- IDEMPOTENCIA
--   Csak akkor ír, ha a sor még nincs `ops.editorial_hold` alatt. Második
--   futás: 0 UPDATE, 0 INSERT, 0 audit.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-16-primera-b-cl-third-division-hold.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-16-primera-b-cl-third-division-hold.sql
--
-- VISSZAÁLLÁS
--   scripts/archive/2026-12/rollback-2026-12-16-primera-b-cl-third-division-hold.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE seven (name text PRIMARY KEY) ON COMMIT DROP;
INSERT INTO seven VALUES
  ('Colchagua'), ('Lota Schwager'), ('Deportes Rengo'), ('Provincial Osorno'),
  ('General Velásquez'), ('Santiago Morning'), ('Linares Deportivo');

CREATE TEMP TABLE cls ON COMMIT DROP AS
SELECT m.id AS match_id,
       m.kickoff_at, m.status,
       s.id AS season_id, s.label AS season_label,
       he.canonical_name AS home, ae.canonical_name AS away,
       EXISTS (SELECT 1 FROM ops.editorial_hold h WHERE h.match_id = m.id) AS held,
       (SELECT h.reason FROM ops.editorial_hold h WHERE h.match_id = m.id) AS hold_reason,
       'x'::text AS verdict
  FROM core.match m
  JOIN core.competition c ON c.id = m.competition_id
  JOIN core.country cc ON cc.id = c.country_id AND cc.code = 'CL'
  JOIN core.season s ON s.id = m.season_id
  JOIN core.team th ON th.id = m.home_team_id
  JOIN core.entity he ON he.id = th.entity_id
  JOIN core.team ta ON ta.id = m.away_team_id
  JOIN core.entity ae ON ae.id = ta.entity_id
 WHERE c.name = 'Primera B' AND s.label = '2026/27'
   AND (he.canonical_name IN (SELECT name FROM seven)
        OR ae.canonical_name IN (SELECT name FROM seven));

UPDATE cls SET verdict = CASE
    WHEN held AND hold_reason = 'COMPETITION_THIRD_DIVISION_MISMATCH' THEN 'már jó (hold alatt)'
    WHEN held                                                            THEN 'ütközés: más okból már hold alatt'
    ELSE 'kivétel (hold + audit)'
  END;

\echo '== ÖSSZESÍTŐ =='
SELECT count(*) AS sorok,
       count(*) FILTER (WHERE verdict = 'kivétel (hold + audit)') AS hold_alá_tevendő,
       count(*) FILTER (WHERE verdict = 'már jó (hold alatt)')     AS mar_jo,
       count(*) FILTER (WHERE verdict LIKE 'ütközés%')             AS utkozes
  FROM cls;

\echo '== SOROK =='
SELECT match_id, to_char(kickoff_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI') AS ko_utc,
       status, home, away, season_id, verdict
  FROM cls ORDER BY kickoff_at, home;

-- 1. ÍRÁS: hold + audit
\if :apply
WITH target AS (
    SELECT c.*, m2.j AS old_row
      FROM cls c
      JOIN (SELECT m.id, to_jsonb(m) AS j FROM core.match m) m2 ON m2.id = c.match_id
     WHERE c.verdict = 'kivétel (hold + audit)'
),
ins AS (
    INSERT INTO ops.editorial_hold (match_id, reason, note, created_at)
    SELECT t.match_id, 'COMPETITION_THIRD_DIVISION_MISMATCH',
           'A csapat a chilei harmadik osztályban (Segunda División Profesional / Liga de Segunda) játszik; a sor a Primera B [CL] 2026/27-ben van, de nincs harmadik osztályú verseny a DB-ben. Kivétel (hold), amíg a verseny-hozzárendelés rendeződik.',
           now()
      FROM target t
    ON CONFLICT (match_id) DO NOTHING
    RETURNING match_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_editorial_hold', 'match', i.match_id,
       jsonb_build_object(
           'policy', 'primera-b-cl-third-division-hold-2026-12-16',
           'batch', 'primera-b-cl-third-division-hold-2026-12-16',
           'reason', 'COMPETITION_THIRD_DIVISION_MISMATCH',
           'competition_id', '01a1fb4d-0065-7357-b2a5-e6aa68115b38',
           'season_id', t.season_id,
           'season_label', t.season_label,
           'home', t.home,
           'away', t.away,
           'evidence', jsonb_build_array(
               'docs/decisions/2026-12-14-laliga2-linares-colchagua-96f1.md',
               'docs/superpowers/plans/2026-12-16-primera-b-cl-harmadosztaly-kivetel.md'),
           'old_row', t.old_row),
       now()
  FROM ins i JOIN target t ON t.match_id = i.match_id;
\else
\echo 'DRY-RUN: nincs írás (hold és audit kimarad), a tranzakció ROLLBACK-kel zárul.'
\endif

-- 2. Utóellenőrzés (dry-runban a jelenlegi állapot)
\echo '== UTÓELLENŐRZÉS =='
SELECT (SELECT count(*) FROM ops.editorial_hold h
          JOIN core.match m ON m.id = h.match_id
          JOIN core.competition c ON c.id = m.competition_id
          JOIN core.country cc ON cc.id = c.country_id
          JOIN core.season s ON s.id = m.season_id
         WHERE h.reason = 'COMPETITION_THIRD_DIVISION_MISMATCH'
           AND c.name = 'Primera B' AND cc.code = 'CL' AND s.label = '2026/27') AS hold_sorok,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action = 'match_editorial_hold'
           AND a.detail->>'batch' = 'primera-b-cl-third-division-hold-2026-12-16') AS audit_sor,
       (SELECT count(*) FROM cls WHERE verdict = 'kivétel (hold + audit)') AS meg_hold_alatt_nem_all;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
