-- 2026-12-14 — LaLiga 2 [ES]: országkód nélküli (XX) spanyol csapatok pótlása.
--
-- HÁTTÉR
-- A `LaLiga 2` [ES] versenyben 6 olyan csapat van, amelynek nincs országkódja
-- (`XX`), ezért a riportok külföldinek látják őket. Mind a hat spanyol klub.
--
-- MÉRÉS (2026-12-14)
--   LaLiga 2 [ES] csapatai ország szerint: ES 140, XX 6, CL 1.
--   A hat XX-es csapat:
--     Atzeneta (28 meccs), Haro Deportivo (34), Leioa (37),
--     Mutilvera (133), Olot (72), Osasuna II (205).
--   Egyiknek sincs azonos nevű, azonos nem/korosztály/ág ikercsapata ES kóddal.
--   Spanyol versenyekben összesen 38 XX-es csapat van; ebből 6 a LaLiga 2-ben.
--
-- BIZONYÍTÉK (minden sorra külön ellenőrizve a futás közben)
--   1. a csapat minden ismert országú versenye spanyol (ES), és nincs olyan
--      meccse, amelynek versenye ismert, de nem spanyol országú;
--   2. a csapat szerepel legalább egy spanyol versenyben (ES);
--   3. a név a listán szereplő név;
--   4. nincs ES kódú ikercsapat (különben merge kellene, nem ország-pótlás).
--   Megjegyzés: a `Club Friendly` [XX] verseny semleges, nem számít külföldinek.
--
-- HATÓKÖR
--   core.team.country_id (legfeljebb 6 sor) + ops.audit_event (legfeljebb 6 sor).
--   Meccs, verseny, entitás, név, ref nem változik.
--
-- ŐRÖK (futás közben újra ellenőrizve)
--   - az entitás él (nincs merge-ölve), van team-sora;
--   - a mostani ország `XX` vagy nincs; ha már `ES` → `már jó`; más kód → `ütközés`;
--   - a cél kód (`ES`) létezik;
--   - van spanyol verseny-bizonyíték, és nincs idegen verseny.
--
-- IDEMPOTENCIA
--   Csak `XX/NULL → ES` irányban ír. Második futás: 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-14-laliga2-xx-teams-country-fill.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-14-laliga2-xx-teams-country-fill.sql
--
-- VISSZAÁLLÁS
--   A script kiírja a rollback listát (kész UPDATE utasítások) a régi
--   ország-azonosítókkal. Policy: `laliga2-xx-country-fill-2026-12-14`.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

-- 1. LISTA
CREATE TEMP TABLE want (entity_id uuid PRIMARY KEY, expect_name text NOT NULL) ON COMMIT DROP;
INSERT INTO want VALUES
    ('01a212fd-6dee-7599-909f-f5234d328055','Atzeneta'),
    ('01a212f7-30c0-702a-87fa-535964072d48','Haro Deportivo'),
    ('01a212a2-1b69-7410-8f4e-c27e99b9bd6c','Leioa'),
    ('01a212d0-03d6-70a2-a1ef-669624c83ea8','Mutilvera'),
    ('01a21307-ef39-73d1-9a85-dd17a1f78c05','Olot'),
    ('01a212c8-176c-70b8-ac94-2cfe888cfe7d','Osasuna II');

-- 2. OSZTÁLYOZÁS
CREATE TEMP TABLE cls ON COMMIT DROP AS
SELECT w.entity_id, w.expect_name,
       e.id IS NOT NULL               AS entity_exists,
       e.merged_into_id,
       e.canonical_name,
       t.id                           AS team_id,
       t.gender, t.age_group, t.branch,
       coalesce(c.code,'NULL')        AS now_cc,
       t.country_id                   AS old_country_id,
       tgt.id                         AS target_country_id,
       (SELECT count(*) FROM core.match m JOIN core.competition co ON co.id=m.competition_id
         JOIN core.country cc ON cc.id=co.country_id
         WHERE (m.home_team_id=t.id OR m.away_team_id=t.id) AND cc.code='ES')        AS es_meccs,
       (SELECT count(*) FROM core.match m JOIN core.competition co ON co.id=m.competition_id
         JOIN core.country cc ON cc.id=co.country_id
         WHERE (m.home_team_id=t.id OR m.away_team_id=t.id)
           AND cc.code NOT IN ('ES','XX') AND cc.code <> 'INT')                      AS idegen_meccs,
       (SELECT count(*) FROM core.match m WHERE m.home_team_id=t.id OR m.away_team_id=t.id) AS osszes_meccs,
       (SELECT count(*) FROM core.team t2 JOIN core.entity e2 ON e2.id=t2.entity_id
          JOIN core.country c2 ON c2.id=t2.country_id
         WHERE t2.entity_id <> t.entity_id AND e2.merged_into_id IS NULL
           AND c2.code='ES'
           AND identity.fold_name(e2.canonical_name)=identity.fold_name(e.canonical_name)
           AND t2.gender=t.gender AND t2.age_group=t.age_group AND t2.branch=t.branch) AS es_iker,
       (SELECT count(*) FROM core.match m WHERE m.home_team_id=t.id OR m.away_team_id=t.id) AS laliga2_relevancia,
       'x'::text                      AS verdict
  FROM want w
  LEFT JOIN core.entity e ON e.id = w.entity_id
  LEFT JOIN core.team t ON t.entity_id = e.id
  LEFT JOIN core.country c ON c.id = t.country_id
  LEFT JOIN core.country tgt ON tgt.code = 'ES';

UPDATE cls SET verdict = CASE
    WHEN NOT entity_exists            THEN 'kihagyva: hiányzó entitás'
    WHEN merged_into_id IS NOT NULL   THEN 'kihagyva: merge-ölt'
    WHEN team_id IS NULL              THEN 'kihagyva: hiányzó csapat'
    WHEN now_cc = 'ES'                THEN 'már jó'
    WHEN now_cc NOT IN ('XX','NULL')  THEN 'ütközés (más ország)'
    WHEN target_country_id IS NULL    THEN 'kihagyva: nincs ES kód'
    WHEN identity.fold_name(canonical_name) <> identity.fold_name(expect_name)
                                      THEN 'kihagyva: név eltér'
    WHEN idegen_meccs > 0             THEN 'kihagyva: idegen verseny is van'
    WHEN es_meccs = 0                 THEN 'kihagyva: nincs spanyol verseny-bizonyíték'
    WHEN es_iker > 0                  THEN 'kihagyva: él ES ikercsapat (merge kell)'
    ELSE 'javítandó' END;

\echo '== ÖSSZESÍTŐ =='
SELECT count(*) AS sorok,
       count(*) FILTER (WHERE verdict='javítandó')       AS javitando,
       count(*) FILTER (WHERE verdict='már jó')          AS mar_jo,
       count(*) FILTER (WHERE verdict LIKE 'ütközés%')   AS utkozes,
       count(*) FILTER (WHERE verdict LIKE 'kihagyva%')  AS kihagyva
  FROM cls;

\echo '== SOROK =='
SELECT canonical_name AS csapat, entity_id, now_cc AS most, 'ES' AS cel,
       osszes_meccs AS meccs, es_meccs AS spanyol_meccs, idegen_meccs AS idegen_meccs,
       es_iker AS es_iker, verdict
  FROM cls ORDER BY CASE WHEN verdict='javítandó' THEN 0 ELSE 1 END, csapat;

\echo '== ROLLBACK LISTA =='
SELECT format('UPDATE core.team SET country_id = %L WHERE id = %L;  -- %s (XX -> ES)',
              old_country_id, team_id, canonical_name) AS rollback_utasitas
  FROM cls WHERE verdict='javítandó' ORDER BY canonical_name;

-- 3. ÍRÁS
\if :apply
WITH before AS (
    SELECT t.id, t.country_id AS old_country_id, to_jsonb(t) AS old_row
      FROM core.team t JOIN cls k ON k.team_id = t.id
     WHERE k.verdict = 'javítandó'
       FOR UPDATE OF t
), fixed AS (
    UPDATE core.team t SET country_id = k.target_country_id
      FROM before b JOIN cls k ON k.team_id = b.id
     WHERE t.id = b.id
    RETURNING t.id, k.target_country_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction', 'team', f.id,
       jsonb_build_object(
           'policy', 'laliga2-xx-country-fill-2026-12-14',
           'batch', 'laliga2-xx-country-fill-2026-12-14',
           'reason', 'A csapat a LaLiga 2 [ES] versenyben játszik, minden ismert országú versenye spanyol; a hiányzó kód miatt külföldinek látszott.',
           'rule', 'spanish_competitions_only',
           'entity_id', k.entity_id,
           'from_cc', k.now_cc,
           'to_cc', 'ES',
           'from_country_id', b.old_country_id,
           'to_country_id', f.target_country_id,
           'matches', k.osszes_meccs,
           'es_matches', k.es_meccs,
           'evidence', 'minden ismert országú versenye ES; nincs ES ikercsapat (nincs merge-szükség)',
           'old_row', b.old_row),
       now()
  FROM fixed f JOIN before b ON b.id = f.id JOIN cls k ON k.team_id = f.id;
\else
\echo 'DRY-RUN: nincs írás (UPDATE és audit kimarad), a tranzakció ROLLBACK-kel zárul.'
\endif

-- 4. UTÓELLENŐRZÉS (dry-runban a jelenlegi állapot)
\echo '== UTÓELLENŐRZÉS =='
SELECT (SELECT count(*) FROM core.match m JOIN core.competition co ON co.id=m.competition_id
          JOIN core.country coc ON coc.id=co.country_id
          JOIN core.team t ON t.id IN (m.home_team_id, m.away_team_id)
          LEFT JOIN core.country c ON c.id=t.country_id
         WHERE co.name='LaLiga 2' AND coc.code='ES'
           AND (c.code='XX' OR t.country_id IS NULL))                     AS laliga2_xx_sorok,
       (SELECT count(DISTINCT t.entity_id) FROM core.match m
          JOIN core.competition co ON co.id=m.competition_id
          JOIN core.country coc ON coc.id=co.country_id
          JOIN core.team t ON t.id IN (m.home_team_id, m.away_team_id)
          LEFT JOIN core.country c ON c.id=t.country_id
         WHERE co.name='LaLiga 2' AND coc.code='ES'
           AND (c.code='XX' OR t.country_id IS NULL))                     AS laliga2_xx_csapat,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action='team_country_correction'
           AND a.detail->>'batch'='laliga2-xx-country-fill-2026-12-14')   AS audit_sor;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif

-- Visszaállítás (kommentből futtatható, maga is idempotens):
--
-- BEGIN;
-- WITH applied AS (
--     SELECT a.subject_id AS team_id,
--            (a.detail->>'from_country_id')::uuid AS old_country,
--            a.created_at
--       FROM ops.audit_event a
--      WHERE a.action='team_country_correction'
--        AND a.detail->>'policy'='laliga2-xx-country-fill-2026-12-14'
--        AND NOT EXISTS (SELECT 1 FROM ops.audit_event r
--                         WHERE r.action='team_country_correction_rollback'
--                           AND r.subject_id=a.subject_id
--                           AND r.created_at > a.created_at)
-- ), restored AS (
--     UPDATE core.team t SET country_id = b.old_country
--       FROM applied b
--      WHERE t.id = b.team_id AND t.country_id <> b.old_country
--     RETURNING t.id
-- )
-- INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
-- SELECT gen_random_uuid(), 'cli', 'team_country_correction_rollback', 'team', r.id,
--        jsonb_build_object('policy','laliga2-xx-country-fill-2026-12-14',
--                           'reason','rollback: vissza az XX kódra'), now()
--   FROM restored r;
-- COMMIT;
