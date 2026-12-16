-- 2026-12-12 — Két „Al Ansar” entitás országkódjának cseréje (LB ↔ SA).
--
-- PROBLÉMA
-- Két különböző, élő csapat-entitás viseli ugyanazt a nevet. Az országkódjaik
-- fel vannak cserélve:
--   01a1fdc9-30f8-7029-8e76-263a538d9501  most LB  → 317 szaúdi meccs
--   01a259cc-98a2-7777-9a89-bd7ea517d830  most SA  → 168 libanoni meccs
-- Emiatt mindkettőnek minden meccse más országú versenyben van.
--
-- BIZONYÍTÉK (a meccs-verseny országa, nem névhasonlóság; 2026-12-12-i mérés)
--   LB-kóddal jelölt entitás, 320 meccs:
--     First Division League [SA] 244 (2007–2020), Saudi League [SA] 68
--     (2004–2012), King's Cup [SA] 3, Division 2 [SA] 2,
--     AFC Challenge League Grp. A [XX] 3 (2026-10)  → 317 SA, 0 LB
--   SA-kóddal jelölt entitás, 168 meccs:
--     Premier League [LB] 168 (2015–2026)  → 168 LB, 0 SA
--   A verseny országkódját a GB-alosztás miatt gyökérre vágva hasonlítjuk
--   (`split_part(code,'-',1)`), az `XX` gyűjtőországot kihagyjuk.
--
-- HATÓKÖR
--   core.team.country_id (2 sor) + ops.audit_event.
--   Nem nyúl meccshez, versenyhez, entitáshoz, névhez, refhez.
--   A 3 AFC Challenge League-meccs entitás-hozzárendelése NEM része ennek a
--   szeletnek (külön relink-döntés, lásd a napló megjegyzését).
--
-- ŐRÖK (futás közben újra ellenőrizve)
--   1. mindkét entitás él (nincs merge-ölve), van csapata, a csapat mostani
--      országa a lista szerinti régi kód;
--   2. a bizonyíték ma is áll: az entitásnak van meccse az új országú
--      versenyben, és nincs meccse a régi országú versenyben;
--   3. a két sor együtt cserélhető: pontosan 2 „javítandó” sor kell, különben
--      a script nem ír (nincs félcsere).
--
-- IDEMPOTENCIA
--   Csak LB → SA és SA → LB irányban ír, a lista szerinti régi kódról.
--   Második futás: 0 UPDATE, 0 audit (mindkét sor „már jó”).
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-12-al-ansar-country-swap.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-12-al-ansar-country-swap.sql
--
-- VISSZAÁLLÁS
--   scripts/archive/2026-12/corrections-2026-12-12-al-ansar-country-swap-rollback.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

-- 1. Csere-lista.
CREATE TEMP TABLE fix (
    entity_id uuid PRIMARY KEY,
    old_cc    text NOT NULL,
    new_cc    text NOT NULL
) ON COMMIT DROP;

INSERT INTO fix (entity_id, old_cc, new_cc) VALUES
    ('01a1fdc9-30f8-7029-8e76-263a538d9501','LB','SA'),
    ('01a259cc-98a2-7777-9a89-bd7ea517d830','SA','LB');

-- 2. Meccs-verseny bizonyíték entitásonként, ország-gyökérre vágva.
CREATE TEMP TABLE sides ON COMMIT DROP AS
SELECT m.home_team_id AS team_id, m.competition_id FROM core.match m
UNION ALL
SELECT m.away_team_id, m.competition_id FROM core.match m;

CREATE TEMP TABLE ev ON COMMIT DROP AS
SELECT t.entity_id,
       count(*) FILTER (WHERE split_part(cn.code,'-',1) = f.new_cc) AS new_cc_matches,
       count(*) FILTER (WHERE split_part(cn.code,'-',1) = f.old_cc) AS old_cc_matches,
       count(*) AS all_matches
  FROM fix f
  JOIN core.team t ON t.entity_id = f.entity_id
  JOIN sides s ON s.team_id = t.id
  JOIN core.competition co ON co.id = s.competition_id
  LEFT JOIN core.country cn ON cn.id = co.country_id
 GROUP BY t.entity_id;

-- 3. Besorolás.
CREATE TEMP TABLE cls ON COMMIT DROP AS
SELECT f.entity_id, f.old_cc, f.new_cc,
       e.canonical_name, e.merged_into_id,
       t.id AS team_id,
       coalesce(nowc.code,'NULL') AS now_cc,
       coalesce(ev.new_cc_matches,0) AS new_cc_matches,
       coalesce(ev.old_cc_matches,0) AS old_cc_matches,
       coalesce(ev.all_matches,0)     AS all_matches,
       'x'::text AS status
  FROM fix f
  LEFT JOIN core.entity e ON e.id = f.entity_id
  LEFT JOIN core.team t ON t.entity_id = f.entity_id
  LEFT JOIN core.country nowc ON nowc.id = t.country_id
  LEFT JOIN ev ON ev.entity_id = f.entity_id;

UPDATE cls SET status = CASE
    WHEN merged_into_id IS NOT NULL THEN 'kihagyva: merge-ölt entitás'
    WHEN team_id IS NULL            THEN 'kihagyva: hiányzó csapat'
    WHEN now_cc = new_cc            THEN 'már jó'
    WHEN now_cc IS DISTINCT FROM old_cc THEN 'ütközés (más ország)'
    WHEN new_cc_matches = 0         THEN 'kihagyva: nincs meccs az új országban'
    WHEN old_cc_matches > 0         THEN 'kihagyva: van meccs a régi országban'
    ELSE 'javítandó' END;

-- 4. Őr: pontosan 2 javítandó sor kell, különben nincs írás.
CREATE TEMP TABLE gate ON COMMIT DROP AS
SELECT count(*) FILTER (WHERE status = 'javítandó')     AS to_fix,
       count(*) FILTER (WHERE status = 'már jó')        AS already_fixed,
       count(*) FILTER (WHERE status LIKE 'ütközés%' OR status LIKE 'kihagyva%') AS blocked
  FROM cls;

SELECT entity_id, canonical_name AS team, now_cc, old_cc, new_cc,
       all_matches, new_cc_matches, old_cc_matches, status
  FROM cls ORDER BY old_cc;

SELECT * FROM gate;

-- 5. Élesítés: csak `-v apply=true` ÉS tiszta őr esetén.
\if :apply
WITH g AS (SELECT * FROM gate),
before AS (
    SELECT t.id, t.country_id AS old_country_id, to_jsonb(t) AS old_row
      FROM core.team t
      JOIN cls ON cls.team_id = t.id
     WHERE cls.status = 'javítandó'
       AND (SELECT to_fix FROM g) = 2
       AND (SELECT blocked FROM g) = 0
       FOR UPDATE OF t
),
fixed AS (
    UPDATE core.team t
       SET country_id = nc.id
      FROM before b
      JOIN cls ON cls.team_id = b.id
      JOIN core.country nc ON nc.code = cls.new_cc
     WHERE t.id = b.id
    RETURNING t.id, nc.id AS new_country_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction', 'team', fi.id,
       jsonb_build_object(
           'policy', 'team-country-al-ansar-swap-2026-12-12',
           'batch', 'al-ansar-country-swap-2026-12-12',
           'group', 'névazonos, eltérő ország',
           'from_country_id', b.old_country_id,
           'to_country_id', fi.new_country_id,
           'from_cc', cl.now_cc,
           'to_cc', cl.new_cc,
           'evidence', 'a meccsek a másik ország versenyeiben vannak: az entitásnak nincs meccse a mostani országkódjához tartozó versenyben',
           'evidence_detail', jsonb_build_object(
               'new_cc_matches', cl.new_cc_matches,
               'old_cc_matches', cl.old_cc_matches,
               'all_matches', cl.all_matches),
           'old_row', b.old_row),
       now()
  FROM fixed fi
  JOIN before b ON b.id = fi.id
  JOIN cls cl ON cl.team_id = fi.id;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

-- 6. Utóellenőrzés.
SELECT canonical_name AS team, coalesce(c.code,'NULL') AS cc_after,
       CASE WHEN c.code = cl.new_cc THEN 'ok' ELSE 'NEM JÓ' END AS check
  FROM cls cl JOIN core.team t ON t.id = cl.team_id
  LEFT JOIN core.country c ON c.id = t.country_id
 ORDER BY cl.old_cc;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
