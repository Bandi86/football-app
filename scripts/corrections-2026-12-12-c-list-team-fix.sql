-- 2026-12-12 — C-lista: a 6 tartott csapat ország- és verseny-döntése.
--
-- !!! ELAVULT — NE FUTTASD (2026-12-13) !!!
--   A 2026-12-13-i döntés szerint a meccs-átírás helyes scriptje:
--   scripts/corrections-2026-12-13-c-list-relink.sql (22 BH, 9 UG, 34 SD,
--   12 MR, 6 UG; új entitás csak Al-Shorta Al-Qadarif).
--   Ennek a fájlnak a 3. lépése (ország-csere SA↔BH) ma MÁR HIBÁS lenne:
--   az Al Najma [SA] a 22 BH meccs átírása után csak SA meccseket tart.
--
-- TERV: docs/superpowers/plans/2026-12-12-c-list-team-fix.md
--
-- HATÓKÖR
--   1) 3 új csapat-entitás (core.entity + core.team + identity.alias)
--   2) 77 meccs-átírás 6 csoportban (core.match home/away)
--   3) 4 ország-javítás (core.team.country_id)
--   Minden lépés auditált az ops.audit_event táblába, old_row másolattal.
--
-- NEM nyúl hozzá: HOLD elemekhez (lásd a terv 2. pontja), eredményhez,
-- versenyhez, szezonhoz, kapuhoz.
--
-- IDEMPOTENCIA
--   - új entitás csak akkor jön létre, ha az id még nincs;
--   - meccs-átírás csak akkor, ha a meccs most is a forrás-entitáson van;
--   - ország csak akkor íródik, ha most a régi kód van rajta.
--   Második futás: 0 INSERT, 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run (alap, a végén ROLLBACK):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--       -f scripts/corrections-2026-12-12-c-list-team-fix.sql
--   Élesítés:
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--       -f scripts/corrections-2026-12-12-c-list-team-fix.sql
--
-- VISSZAÁLLÁS
--   scripts/corrections-2026-12-12-c-list-team-fix-rollback.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Új entitások (3): SD Al-Shorta Al-Qadarif, MR ASC Police, UG Police FC
-- ---------------------------------------------------------------------------
CREATE TEMP TABLE new_team (
    id    uuid PRIMARY KEY,
    name  text NOT NULL,
    cc    text NOT NULL,
    note  text NOT NULL
) ON COMMIT DROP;

INSERT INTO new_team (id, name, cc, note) VALUES
  ('01a26001-0000-7000-8000-000000000001', 'Al-Shorta Al-Qadarif', 'SD',
   '34 Sudani Premier League meccs az iraki Al Shorta entitasrol (18 sudani ellenfél)'),
  ('01a26001-0000-7000-8000-000000000002', 'ASC Police', 'MR',
   '12 mauritániai Premier League meccs a thaiföldi Police United entitasrol (6 ellenfél)'),
  ('01a26001-0000-7000-8000-000000000003', 'Police FC (Uganda)', 'UG',
   '6 ugandai Premier League meccs a thaiföldi Police United entitasrol (6 ellenfél)');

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
       'c-list-team-fix-2026-12-12', now()
  FROM new_team nt
  JOIN created cr ON cr.id = nt.id
 WHERE NOT EXISTS (
     SELECT 1 FROM identity.alias a WHERE a.entity_id = nt.id AND a.alias = nt.name);

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_create', 'team', cr.id,
       jsonb_build_object('policy', 'c-list-team-fix-2026-12-12',
                          'name', nt.name, 'country', nt.cc, 'note', nt.note),
       now()
  FROM created cr JOIN new_team nt ON nt.id = cr.id;

-- ---------------------------------------------------------------------------
-- 2. Meccs-átírások (6 csoport)
-- ---------------------------------------------------------------------------
CREATE TEMP TABLE mv (
    src  uuid NOT NULL,
    dst  uuid NOT NULL,
    cc   text NOT NULL,
    note text NOT NULL
) ON COMMIT DROP;

INSERT INTO mv (src, dst, cc, note) VALUES
  ('01a1fc04-fc3b-7395-a9b9-d1b699c38ec1', '01a22601-ab38-70af-9fd9-1429e3ade6ba', 'SA',
   '2026/27 szaúdi meccsek a szaúdi Al-Najma entitásra'),
  ('01a22601-ab38-70af-9fd9-1429e3ade6ba', '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1', 'BH',
   '2026/27 bahreini meccsek a bahreini Al Najma entitásra'),
  ('01a1f823-93a4-76d8-9c0f-c794807c84c8', '01a26001-0000-7000-8000-000000000001', 'SD',
   'sudani Premier League meccsek az Al-Shorta Al-Qadarif entitásra'),
  ('01a24b7b-7449-73e0-929a-b51afb82bff5', '01a26001-0000-7000-8000-000000000002', 'MR',
   'mauritániai Premier League meccsek az ASC Police entitásra'),
  ('01a24b7b-7449-73e0-929a-b51afb82bff5', '01a26001-0000-7000-8000-000000000003', 'UG',
   'ugandai Premier League meccsek a Police FC (Uganda) entitásra'),
  ('01a1fa06-1849-7446-ba7c-d5a5e3d355cf', '01a25578-ece2-729e-8efc-2dd45f9d6a0a', 'UG',
   'ugandai Premier League meccsek az SC Villa entitásra');

-- Egy meccsnek két oldala is érintett lehet (pl. Police United - Villa Dalmine
-- UG meccs): ezért meccsenként egy UPDATE fut, oldalanként a saját cél-entitással.
WITH before AS (
    SELECT m.id, mv.src, mv.dst, mv.cc, mv.note, to_jsonb(m) AS old_row,
           (m.home_team_id = mv.src) AS is_home
      FROM mv
      JOIN core.match m ON mv.src IN (m.home_team_id, m.away_team_id)
      JOIN core.competition c ON c.id = m.competition_id
      JOIN core.country cc ON cc.id = c.country_id
     WHERE cc.code = mv.cc
       -- duplikátum-gyanú: a cél-entitásnak ugyanaznap, ugyanazzal az ellenféllel már van meccse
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
           (array_agg(dst) FILTER (WHERE is_home))[1]      AS new_home,
           (array_agg(dst) FILTER (WHERE NOT is_home))[1]  AS new_away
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
       jsonb_build_object('policy', 'c-list-team-fix-2026-12-12',
                          'from_team_id', b.src, 'to_team_id', b.dst,
                          'competition_country', b.cc, 'note', b.note,
                          'old_row', b.old_row),
       now()
  FROM fixed fi
  JOIN before b ON b.id = fi.id;

-- A kihagyott (duplikátum-gyanús) sorok listája:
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
-- 3. Ország-javítás (4 sor)
-- ---------------------------------------------------------------------------
CREATE TEMP TABLE cfix (
    entity uuid PRIMARY KEY,
    old_cc text NOT NULL,
    new_cc text NOT NULL,
    note   text NOT NULL
) ON COMMIT DROP;

INSERT INTO cfix (entity, old_cc, new_cc, note) VALUES
  ('01a1fdc9-30f8-7029-8e76-263a538d9501', 'LB', 'SA',
   'szaúdi Al-Ansar: 317/320 meccs SA-versenyben'),
  ('01a259cc-98a2-7777-9a89-bd7ea517d830', 'SA', 'LB',
   'libanoni Al Ansar: 168/168 meccs LB Premier League'),
  ('01a1fc04-fc3b-7395-a9b9-d1b699c38ec1', 'SA', 'BH',
   'bahreini Al Najma: 25 bahreini meccs (2025/26 és 2026/27)'),
  ('01a22601-ab38-70af-9fd9-1429e3ade6ba', 'BH', 'SA',
   'szaúdi Al-Najma: 184 SA meccs');

WITH before AS (
    SELECT t.id, t.entity_id, t.country_id AS old_country_id, to_jsonb(t) AS old_row
      FROM core.team t
      JOIN cfix f ON f.entity = t.entity_id
      JOIN core.country oc ON oc.id = t.country_id AND oc.code = f.old_cc
       FOR UPDATE OF t
), fixed AS (
    UPDATE core.team t
       SET country_id = nc.id
      FROM before b
      JOIN cfix f ON f.entity = b.entity_id
      JOIN core.country nc ON nc.code = f.new_cc
     WHERE t.id = b.id
    RETURNING t.id, nc.id AS new_country_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction', 'team', fi.id,
       jsonb_build_object('policy', 'c-list-team-fix-2026-12-12',
                          'from_country_id', b.old_country_id,
                          'to_country_id', fi.new_country_id,
                          'evidence', f.note,
                          'old_row', b.old_row),
       now()
  FROM fixed fi
  JOIN before b ON b.id = fi.id
  JOIN cfix f ON f.entity = b.entity_id;

-- ---------------------------------------------------------------------------
-- 4. Utóellenőrzés (a végleges állapotot méri apply előtt is, mert a
--    tranzakción belül fut)
-- ---------------------------------------------------------------------------
\echo '--- 4.1 entitásonként: ország vs. a meccsek verseny-országa (eltérés; elvárt: 0) ---'
WITH sides AS (
    SELECT m.home_team_id team_id, m.competition_id FROM core.match m
    UNION ALL
    SELECT m.away_team_id, m.competition_id FROM core.match m
)
SELECT e.canonical_name, tc.code AS team_cc, cc.code AS comp_cc, count(*) AS meccs
  FROM sides s
  JOIN core.entity e ON e.id = s.team_id
  JOIN core.team t ON t.entity_id = e.id
  LEFT JOIN core.country tc ON tc.id = t.country_id
  JOIN core.competition c ON c.id = s.competition_id
  LEFT JOIN core.country cc ON cc.id = c.country_id
 WHERE e.id IN ('01a1fdc9-30f8-7029-8e76-263a538d9501','01a259cc-98a2-7777-9a89-bd7ea517d830',
                '01a1fc04-fc3b-7395-a9b9-d1b699c38ec1','01a22601-ab38-70af-9fd9-1429e3ade6ba',
                '01a1f823-93a4-76d8-9c0f-c794807c84c8','01a24b7b-7449-73e0-929a-b51afb82bff5',
                '01a1fa06-1849-7446-ba7c-d5a5e3d355cf',
                '01a26001-0000-7000-8000-000000000001','01a26001-0000-7000-8000-000000000002',
                '01a26001-0000-7000-8000-000000000003')
   AND cc.code NOT IN ('XX','UNK','ZZ','INT','EUR','')
   AND cc.code <> tc.code
 GROUP BY 1,2,3 ORDER BY 4 DESC;

\echo '--- 4.2 audit a batch-re ---'
SELECT action, count(*) AS sorok
  FROM ops.audit_event
 WHERE detail->>'policy' = 'c-list-team-fix-2026-12-12'
 GROUP BY action ORDER BY 1;

\if :apply
\echo 'APPLY: COMMIT'
COMMIT;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
ROLLBACK;
\endif
