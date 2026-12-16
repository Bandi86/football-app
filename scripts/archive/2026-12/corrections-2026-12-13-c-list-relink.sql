-- 2026-12-13 — C-lista meccs-átírás (a felhasználó döntése szerint).
--
-- TERV / ELŐZMÉNY
--   docs/superpowers/plans/2026-12-12-c-list-team-fix.md
--   A 2026-12-13-i döntés: a 12 MR és 6 UG meccs NEM új entitásra megy, hanem
--   a már létező `Police` [MR] és `Police` [UG] entitásra; új entitás csak az
--   Al-Shorta Al-Qadarif (SD) jön létre.
--
-- HATÓKÖR
--   1) 1 új csapat-entitás: Al-Shorta Al-Qadarif (SD)
--   2) 5 meccs-átírás csoport (22 + 9 + 34 + 12 + 6 = 83 meccs)
--   Nem nyúl országhoz, versenyhez, szezonhoz, eredményhez, kapuhoz.
--
-- CSOPORTOK (2026-12-13-i mérés)
--   Al Najma         01a1fc04-fc3b (SA) → Al-Najma 01a22601-ab38 (BH)  | BH | 22
--   Villa Dalmine    01a1fa06-1849 (AR) → SC Villa  01a25578-ece2 (UG)  | UG |  9
--   Al Shorta        01a1f823-93a4 (IQ) → új SD entitás                 | SD | 34
--   Police United    01a24b7b-7449 (TH) → Police    01a264a3-11f0 (MR)  | MR | 12
--   Police United    01a24b7b-7449 (TH) → Police    01a1f823-921d (UG)  | UG |  6
--
--   Az Al-Najma [SA] entitás a 22 BH meccs nélkül csak SA meccseket tart
--   (13 Saudi First Division + 1 King's Cup), a BH entitás pedig a BH
--   meccseket kapja. Országot ez a script nem ír.
--
-- BIZONYÍTÉK (a meccs versenye dönt, nem a név)
--   Al-Najma [SA]: 22 meccs a bahreini Premier League 2025/26-ban, bahreini
--   ellenfelekkel. Al Shorta [IQ]: 34 meccs a Sudani Premier League 2017-ben,
--   18 sudani ellenféllel; az iraki meccsei (17 IQ + 20 AFC) helyesek.
--   Police United [TH]: 164+30 TH meccs helyes; 12 MR (2025/26, 6 mauritániai
--   ellenfél) és 6 UG (2026/27, 6 ugandai ellenfél). Villa Dalmine [AR]:
--   330 AR meccs helyes; 9 UG meccs az ugandai Premier League 2026/27-ben.
--
-- ŐRÖK
--   1. a forrás-entitás él, a cél-entitás él (az új SD entitás csak egyszer
--      jön létre, ha még nincs ilyen nevű SD entitás);
--   2. a meccs a forrás-entitáson van ÉS a verseny országa a csoport országa;
--   3. duplikátum-gyanú: a cél-entitásnak ugyanazon a napon, ugyanazzal az
--      ellenféllel már van meccse → a sor kimarad és listázódik;
--   4. a záró ellenőrzés az átírt meccsekre 0 duplikátumot vár.
--
-- IDEMPOTENCIA
--   Új entitás csak hiányzó id esetén; meccs csak akkor íródik, ha a forrás
--   entitáson van. Második futás: 0 INSERT, 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-13-c-list-relink.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-13-c-list-relink.sql
--
-- KÖTELEZŐ UTÓLÉPÉS (apply után)
--   A relink után a relinkelt meccsek publish_gate sora a régi csapatokkal
--   számolt blokkolót őrizheti (6 meccsen FOREIGN blokkoló maradt). Ezért a
--   relinkelt meccsek napjaira (a 4. pont listázza, UTC nap) újra kell mérni:
--     footballctl reverify --from <nap> --to <nap>
--   A wrapper ezt automatikusan elvégzi az érintett napokra:
--     scripts/archive/2026-12/run-2026-12-13-c-list-relink.sh --apply
--   Utóellenőrzés: scripts/archive/2026-12/check-2026-12-13-c-list-relink-reverify.sql
--
-- VISSZAÁLLÁS
--   scripts/archive/2026-12/corrections-2026-12-13-c-list-relink-rollback.sql
--   (rollback után ugyanaz a kötelező reverify az érintett napokra)

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Új entitás: Al-Shorta Al-Qadarif (SD)
-- ---------------------------------------------------------------------------
CREATE TEMP TABLE new_team (
    id   uuid PRIMARY KEY,
    name text NOT NULL,
    cc   text NOT NULL
) ON COMMIT DROP;

INSERT INTO new_team (id, name, cc) VALUES
  ('01a26001-0000-7000-8000-000000000001', 'Al-Shorta Al-Qadarif', 'SD');

CREATE TEMP TABLE created (id uuid PRIMARY KEY) ON COMMIT DROP;

WITH ins AS (
    INSERT INTO core.entity (id, kind, canonical_name, country_id)
    SELECT nt.id, 'team', nt.name, c.id
      FROM new_team nt
      JOIN core.country c ON c.code = nt.cc
     WHERE NOT EXISTS (SELECT 1 FROM core.entity e WHERE e.id = nt.id)
    RETURNING id
)
INSERT INTO created SELECT id FROM ins;

INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch)
SELECT nt.id, nt.id, c.id, nt.name, 'male', 'senior', 'senior'
  FROM new_team nt
  JOIN created cr ON cr.id = nt.id
  JOIN core.country c ON c.code = nt.cc
ON CONFLICT (entity_id) DO NOTHING;

INSERT INTO identity.alias (id, entity_id, alias, lang, country_code, status, method, reviewed_by, reviewed_at)
SELECT gen_random_uuid(), nt.id, nt.name, 'und', nt.cc, 'reviewed', 'manual_review',
       'c-list-relink-2026-12-13', now()
  FROM new_team nt
  JOIN created cr ON cr.id = nt.id
 WHERE NOT EXISTS (SELECT 1 FROM identity.alias a WHERE a.entity_id = nt.id AND a.alias = nt.name);

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_create', 'team', cr.id,
       jsonb_build_object('policy', 'c-list-relink-2026-12-13',
                          'name', nt.name, 'country', nt.cc,
                          'note', '34 Sudani Premier League meccs az iraki Al Shorta entitásról'),
       now()
  FROM created cr JOIN new_team nt ON nt.id = cr.id;

-- ---------------------------------------------------------------------------
-- 2. Meccs-átírások (5 csoport)
-- ---------------------------------------------------------------------------
CREATE TEMP TABLE mv (
    src uuid NOT NULL,
    dst uuid NOT NULL,
    cc  text NOT NULL
) ON COMMIT DROP;

INSERT INTO mv (src, dst, cc) VALUES
  ('01a1fc04-fc3b-7395-a9b9-d1b699c38ec1', '01a22601-ab38-70af-9fd9-1429e3ade6ba', 'BH'),
  ('01a1fa06-1849-7446-ba7c-d5a5e3d355cf', '01a25578-ece2-729e-8efc-2dd45f9d6a0a', 'UG'),
  ('01a1f823-93a4-76d8-9c0f-c794807c84c8', '01a26001-0000-7000-8000-000000000001', 'SD'),
  ('01a24b7b-7449-73e0-929a-b51afb82bff5', '01a264a3-11f0-71e3-bf14-05db10ce78bc', 'MR'),
  ('01a24b7b-7449-73e0-929a-b51afb82bff5', '01a1f823-921d-70cf-a948-d53d983c4791', 'UG');

-- Egy meccsnek két oldala is érintett lehet (Police United – Villa Dalmine,
-- UG): meccsenként egy UPDATE, oldalanként a saját cél-entitással.
WITH before AS (
    SELECT m.id, mv.src, mv.dst, mv.cc, to_jsonb(m) AS old_row,
           (m.home_team_id = mv.src) AS is_home
      FROM mv
      JOIN core.match m ON mv.src IN (m.home_team_id, m.away_team_id)
      JOIN core.competition c ON c.id = m.competition_id
      JOIN core.country cc ON cc.id = c.country_id
     WHERE cc.code = mv.cc
       AND NOT EXISTS (
           SELECT 1 FROM core.match m2
            WHERE mv.dst IN (m2.home_team_id, m2.away_team_id)
              AND m2.id <> m.id
              AND m2.kickoff_at::date = m.kickoff_at::date
              AND (CASE WHEN m2.home_team_id = mv.dst THEN m2.away_team_id ELSE m2.home_team_id END)
                = (CASE WHEN m.home_team_id = mv.src THEN m.away_team_id ELSE m.home_team_id END))
       FOR UPDATE OF m
), per_match AS (
    SELECT id,
           (array_agg(dst) FILTER (WHERE is_home))[1]     AS new_home,
           (array_agg(dst) FILTER (WHERE NOT is_home))[1] AS new_away
      FROM before GROUP BY id
), fixed AS (
    UPDATE core.match m
       SET home_team_id = coalesce(p.new_home, m.home_team_id),
           away_team_id = coalesce(p.new_away, m.away_team_id),
           updated_at = now()
      FROM per_match p
     WHERE m.id = p.id
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', fi.id,
       jsonb_build_object('policy', 'c-list-relink-2026-12-13',
                          'from_team_id', b.src, 'to_team_id', b.dst,
                          'competition_country', b.cc,
                          'old_row', b.old_row),
       now()
  FROM fixed fi
  JOIN before b ON b.id = fi.id;

\echo '--- kihagyott duplikátum-gyanú (nem íródik) ---'
SELECT cc.code AS comp_cc, to_char(m.kickoff_at,'YYYY-MM-DD') AS nap,
       h.name AS home, aw.name AS away, m.id
  FROM mv
  JOIN core.match m ON mv.src IN (m.home_team_id, m.away_team_id)
  JOIN core.competition c ON c.id = m.competition_id
  JOIN core.country cc ON cc.id = c.country_id
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.team aw ON aw.id = m.away_team_id
 WHERE cc.code = mv.cc
   AND EXISTS (
       SELECT 1 FROM core.match m2
        WHERE mv.dst IN (m2.home_team_id, m2.away_team_id)
          AND m2.id <> m.id
          AND m2.kickoff_at::date = m.kickoff_at::date
          AND (CASE WHEN m2.home_team_id = mv.dst THEN m2.away_team_id ELSE m2.home_team_id END)
            = (CASE WHEN m.home_team_id = mv.src THEN m.away_team_id ELSE m.home_team_id END))
 ORDER BY 2;

-- ---------------------------------------------------------------------------
-- 3. Utóellenőrzés (a tranzakció végleges állapotát méri)
-- ---------------------------------------------------------------------------
\echo '--- 3.1 csoportonként: maradt-e meccs a forráson (elvárt: 0), és mennyi van a célon ---'
WITH sides AS (
    SELECT m.home_team_id AS tid, m.competition_id FROM core.match m
    UNION ALL
    SELECT m.away_team_id, m.competition_id FROM core.match m
)
SELECT mv.cc AS comp_cc,
       count(*) FILTER (WHERE s.tid = mv.src) AS maradt_a_forrason,
       count(*) FILTER (WHERE s.tid = mv.dst) AS a_celon_ebben_az_orszagban
  FROM mv
  LEFT JOIN sides s ON s.tid IN (mv.src, mv.dst)
  LEFT JOIN core.competition c ON c.id = s.competition_id
  LEFT JOIN core.country cc ON cc.id = c.country_id AND cc.code = mv.cc
 WHERE cc.id IS NOT NULL
 GROUP BY 1 ORDER BY 1;

\echo '--- 3.2 duplikált meccs az átírt meccsekre (elvárt: 0) ---'
WITH moved AS (
    SELECT a.subject_id AS match_id
      FROM ops.audit_event a
     WHERE a.action = 'match_team_relink'
       AND a.detail->>'policy' = 'c-list-relink-2026-12-13'
       AND a.created_at >= now() - interval '1 hour'
)
SELECT count(DISTINCT m.id) AS duplikalt_meccs
  FROM core.match m
  JOIN core.match o
    ON o.id <> m.id
   AND o.competition_id = m.competition_id
   AND o.home_team_id = m.home_team_id
   AND o.away_team_id = m.away_team_id
   AND o.kickoff_at::date = m.kickoff_at::date
 WHERE m.id IN (SELECT match_id FROM moved);

\echo '--- 3.3 a két Police entitás meccsei ország szerint ---'
WITH sides AS (
    SELECT m.home_team_id AS tid, m.competition_id FROM core.match m
    UNION ALL
    SELECT m.away_team_id, m.competition_id FROM core.match m
)
SELECT e.canonical_name AS team, tc.code AS team_cc, cc.code AS comp_cc, count(*) AS meccs
  FROM sides s
  JOIN core.team t ON t.id = s.tid
  JOIN core.entity e ON e.id = t.entity_id
  LEFT JOIN core.country tc ON tc.id = t.country_id
  JOIN core.competition c ON c.id = s.competition_id
  LEFT JOIN core.country cc ON cc.id = c.country_id
 WHERE e.id IN ('01a264a3-11f0-71e3-bf14-05db10ce78bc','01a1f823-921d-70cf-a948-d53d983c4791')
 GROUP BY 1,2,3 ORDER BY 1,4 DESC;

\echo '--- 3.4 audit a batch-re ---'
SELECT action, count(*) AS sorok
  FROM ops.audit_event
 WHERE detail->>'policy' = 'c-list-relink-2026-12-13'
 GROUP BY action ORDER BY 1;

-- ---------------------------------------------------------------------------
-- 4. Kötelező utólépés: érintett napok (reverify). Csak listázás.
-- ---------------------------------------------------------------------------
\echo '--- 4.1 érintett napok (UTC nap; a reverify UTC-dátum szerint válogat) ---'
WITH moved AS (
    SELECT a.subject_id AS match_id
      FROM ops.audit_event a
     WHERE a.action IN ('match_team_relink', 'match_team_relink_rollback')
       AND a.detail->>'policy' = 'c-list-relink-2026-12-13'
)
SELECT to_char((m.kickoff_at AT TIME ZONE 'UTC')::date, 'YYYY-MM-DD') AS nap,
       count(*) AS meccs
  FROM moved JOIN core.match m ON m.id = moved.match_id
 GROUP BY 1 ORDER BY 1;

\echo '--- 4.2 KÖTELEZŐ apply után: footballctl reverify az érintett napokra ---'
WITH moved AS (
    SELECT a.subject_id AS match_id
      FROM ops.audit_event a
     WHERE a.action IN ('match_team_relink', 'match_team_relink_rollback')
       AND a.detail->>'policy' = 'c-list-relink-2026-12-13'
), days AS (
    SELECT DISTINCT to_char((m.kickoff_at AT TIME ZONE 'UTC')::date, 'YYYY-MM-DD') AS nap
      FROM moved JOIN core.match m ON m.id = moved.match_id
)
SELECT 'footballctl reverify --from ' || nap || ' --to ' || nap AS parancs
  FROM days ORDER BY nap;

\echo '--- 4.3 vagy egy lépésben: scripts/archive/2026-12/run-2026-12-13-c-list-relink.sh --apply ---'

\if :apply
\echo 'APPLY: COMMIT'
COMMIT;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
ROLLBACK;
\endif
