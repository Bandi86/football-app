-- 2026-12-13 — C-lista: 1 országjavítás + 6 meccs-átírás.
--
-- Terv: docs/superpowers/plans/2026-12-13-c-list-match-rewrite.md
-- Mérés: scripts/archive/2026-12/check-2026-12-13-c-list-withheld.sql
-- Utóellenőrzés: scripts/archive/2026-12/verify-2026-12-13-c-list-match-rewrite.sql
--
-- HATÓKÖR (a 2026-12-13-i döntés szerint)
--   A) core.team.country_id: Al Taraji PS -> SA (1 sor)
--   B) core.match: 6 meccs Al-Najma (BH) oldala -> Al Najma (SA) (6 sor)
--   C) ops.audit_event: 1 + 6 sor, policy='c-list-match-rewrite-2026-12-13'
--   Nem nyúl alias-hoz, refhez, entitás-névhez, versenyhez, más meccshez.
--
-- BIZONYÍTÉK
--   Al Taraji szaúdi klub (Qatif, Second Division): SAFF + Wikipedia.
--   Az Al-Najma (Unaizah) 2010-11 és 2012-13 között a szaúdi First Division
--   tagja volt; a bahreini Al-Najma (Manama) külön klub.
--   Részletek: a terv 2. pontja.
--
-- IDEMPOTENCIA
--   Az ország csak PS -> SA irányban íródik; a meccs-oldal csak akkor, ha most
--   a BH entitás. Második futás: 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run (alapértelmezett, csak SELECT, a végén ROLLBACK):
--     psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--       -f scripts/archive/2026-12/corrections-2026-12-13-c-list-match-rewrite.sql
--   Élesítés:
--     psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off -v apply=true \
--       -f scripts/archive/2026-12/corrections-2026-12-13-c-list-match-rewrite.sql
--
--   Élesítés után KÖTELEZŐ a gate újraszámítása (a gate nem számol magától):
--     footballctl reverify --from <nap> --to <nap>   a 6 napra
--     psql ... -f scripts/archive/2026-12/verify-2026-12-13-c-list-match-rewrite.sql
--
-- VISSZAÁLLÁS
--   Az audit old_row / from_* mezőiből; utána a 6 napra újra reverify.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

-- 1. Országjavítás: Al Taraji PS -> SA (csapat-szint).
CREATE TEMP TABLE cfix (
    entity_id uuid PRIMARY KEY,
    old_cc    text NOT NULL,
    new_cc    text NOT NULL
) ON COMMIT DROP;

INSERT INTO cfix VALUES
    ('01a2644a-380f-757c-93a9-7f94c68b5ac8','PS','SA');

-- 2. Meccs-átírás: 6 meccs, ahol az Al-Najma (BH) oldal a szaúdi Al Najma.
CREATE TEMP TABLE repaint (
    match_id  uuid NOT NULL,
    side      text NOT NULL CHECK (side IN ('home','away')),
    from_team uuid NOT NULL,
    to_team   uuid NOT NULL,
    nap       date NOT NULL,
    PRIMARY KEY (match_id, side)
) ON COMMIT DROP;

INSERT INTO repaint VALUES
  ('01a2644b-5e27-764f-a535-1b305b3e3a38','home','01a22601-ab38-70af-9fd9-1429e3ade6ba','01a1fc04-fc3b-7395-a9b9-d1b699c38ec1','2010-10-27'),
  ('01a2644b-9758-7188-9cdb-a5e78efe936a','away','01a22601-ab38-70af-9fd9-1429e3ade6ba','01a1fc04-fc3b-7395-a9b9-d1b699c38ec1','2011-02-24'),
  ('01a2644c-8da3-74c1-951f-56f64416b471','home','01a22601-ab38-70af-9fd9-1429e3ade6ba','01a1fc04-fc3b-7395-a9b9-d1b699c38ec1','2012-09-13'),
  ('01a2644c-d462-705e-a1fd-52790cf63e25','away','01a22601-ab38-70af-9fd9-1429e3ade6ba','01a1fc04-fc3b-7395-a9b9-d1b699c38ec1','2013-01-23'),
  ('01a26452-4eb1-74c2-a866-704cca22e6be','away','01a22601-ab38-70af-9fd9-1429e3ade6ba','01a1fc04-fc3b-7395-a9b9-d1b699c38ec1','2023-09-01'),
  ('01a26452-76c5-76ac-81b0-3561a1adcd36','home','01a22601-ab38-70af-9fd9-1429e3ade6ba','01a1fc04-fc3b-7395-a9b9-d1b699c38ec1','2024-02-13');

-- 3. Besorolás: ország.
CREATE TEMP TABLE cls_c ON COMMIT DROP AS
SELECT f.entity_id, f.old_cc, f.new_cc,
       coalesce(tc.code,'NULL')            AS now_cc,
       t.id IS NOT NULL                    AS team_exists,
       e.merged_into_id IS NOT NULL        AS merged,
       nc.id IS NOT NULL                   AS new_cc_exists,
       'x'::text                           AS status
  FROM cfix f
  LEFT JOIN core.team t     ON t.entity_id = f.entity_id
  LEFT JOIN core.entity e   ON e.id = f.entity_id
  LEFT JOIN core.country tc ON tc.id = t.country_id
  LEFT JOIN core.country nc ON nc.code = f.new_cc;

UPDATE cls_c SET status = CASE
    WHEN NOT team_exists          THEN 'kihagyva: nincs csapat'
    WHEN merged                   THEN 'kihagyva: merge-ölt entitás'
    WHEN NOT new_cc_exists        THEN 'kihagyva: ismeretlen országkód'
    WHEN now_cc = new_cc          THEN 'már jó'
    WHEN now_cc <> old_cc         THEN 'ütközés (más ország)'
    ELSE 'javítandó' END;

-- 4. Besorolás: meccs-oldal.
CREATE TEMP TABLE cls_m ON COMMIT DROP AS
SELECT r.match_id, r.side, r.from_team, r.to_team, r.nap,
       m.id IS NOT NULL                                   AS match_exists,
       m.kickoff_at::date = r.nap                         AS date_ok,
       CASE r.side WHEN 'home' THEN m.home_team_id ELSE m.away_team_id END AS now_team,
       tt.entity_id IS NOT NULL                           AS to_team_exists,
       te.merged_into_id IS NOT NULL                      AS to_merged,
       'x'::text                                          AS status
  FROM repaint r
  LEFT JOIN core.match m  ON m.id = r.match_id
  LEFT JOIN core.team tt  ON tt.entity_id = r.to_team
  LEFT JOIN core.entity te ON te.id = r.to_team;

UPDATE cls_m SET status = CASE
    WHEN NOT match_exists   THEN 'kihagyva: nincs meccs'
    WHEN NOT date_ok        THEN 'kihagyva: dátum eltér'
    WHEN NOT to_team_exists THEN 'kihagyva: nincs cél csapat'
    WHEN to_merged          THEN 'kihagyva: merge-ölt cél'
    WHEN now_team = to_team THEN 'már jó'
    WHEN now_team = from_team THEN 'javítandó'
    ELSE 'ütközés (más csapat az oldalon)' END;

-- 5. Őr: számok.
\echo '=== 5) orszag: soronkent ==='
SELECT now_cc, new_cc, status, team_exists, merged FROM cls_c;
\echo '=== 5) meccs: soronkent ==='
SELECT nap, side, status FROM cls_m ORDER BY nap;
\echo '=== 5) osszegzes ==='
SELECT (SELECT count(*) FROM cls_c WHERE status='javítandó') AS orszag_javitando,
       (SELECT count(*) FROM cls_m WHERE status='javítandó') AS meccs_javitando,
       (SELECT count(*) FROM cls_c WHERE status LIKE 'ütközés%' OR status LIKE 'kihagyva%') AS orszag_kihagyva,
       (SELECT count(*) FROM cls_m WHERE status LIKE 'ütközés%' OR status LIKE 'kihagyva%') AS meccs_kihagyva;

-- 6. Élesítés: csak `-v apply=true` esetén.
\if :apply

-- 6a) Ország.
WITH before AS (
    SELECT t.id, t.entity_id, t.country_id AS old_country_id, to_jsonb(t) AS old_row
      FROM core.team t
      JOIN cls_c c ON c.entity_id = t.entity_id
     WHERE c.status = 'javítandó'
       FOR UPDATE OF t
),
fixed AS (
    UPDATE core.team t
       SET country_id = nc.id
      FROM before b
      JOIN cls_c c      ON c.entity_id = b.entity_id
      JOIN core.country nc ON nc.code = c.new_cc
     WHERE t.id = b.id
    RETURNING t.id, t.entity_id, nc.id AS new_country_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction', 'team', fi.id,
       jsonb_build_object(
           'policy', 'c-list-match-rewrite-2026-12-13',
           'entity_id', fi.entity_id,
           'from_country_id', b.old_country_id,
           'to_country_id', fi.new_country_id,
           'new_cc', c.new_cc,
           'evidence', 'SAFF + Wikipedia: az Al-Taraji szaudi klub (Qatif), Saudi Second Division',
           'old_row', b.old_row),
       now()
  FROM fixed fi
  JOIN before b ON b.id = fi.id
  JOIN cls_c c  ON c.entity_id = fi.entity_id;

-- 6b) Meccs-oldalak.
WITH before AS (
    SELECT m.id, m.home_team_id, m.away_team_id, to_jsonb(m) AS old_row,
           r.side, r.from_team, r.to_team
      FROM core.match m
      JOIN cls_m r ON r.match_id = m.id
     WHERE r.status = 'javítandó'
       FOR UPDATE OF m
),
fixed_home AS (
    UPDATE core.match m
       SET home_team_id = b.to_team
      FROM before b
     WHERE m.id = b.id AND b.side = 'home'
    RETURNING m.id
),
fixed_away AS (
    UPDATE core.match m
       SET away_team_id = b.to_team
      FROM before b
     WHERE m.id = b.id AND b.side = 'away'
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_repoint', 'match', b.id,
       jsonb_build_object(
           'policy', 'c-list-match-rewrite-2026-12-13',
           'side', b.side,
           'from_team_id', b.from_team,
           'to_team_id', b.to_team,
           'evidence', 'az Al-Najma (Unaizah) 2010-11 es 2012-13 kozott a szaudi First Division tagja; a bahreini Al-Najma kulon klub',
           'old_row', b.old_row),
       now()
  FROM before b
 WHERE b.id IN (SELECT id FROM fixed_home UNION SELECT id FROM fixed_away);

\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

-- 7. Utóellenőrzés a tranzakción belül (apply után érdemi).
\echo '=== 7) utoellenorzes ==='
SELECT (SELECT coalesce(c.code,'NULL') FROM core.team t
          LEFT JOIN core.country c ON c.id = t.country_id
         WHERE t.entity_id = '01a2644a-380f-757c-93a9-7f94c68b5ac8') AS al_taraji_cc,
       (SELECT count(*) FROM core.match
         WHERE id IN (SELECT match_id FROM repaint)
           AND '01a22601-ab38-70af-9fd9-1429e3ade6ba' IN (home_team_id, away_team_id)) AS maradt_bh_oldal,
       (SELECT count(*) FROM ops.audit_event
         WHERE detail->>'policy' = 'c-list-match-rewrite-2026-12-13') AS audit_sorok;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif

-- Visszaállítás: az audit old_row / from_team_id / from_country_id mezőiből,
-- utána a 6 napra újra: footballctl reverify --from <nap> --to <nap>
