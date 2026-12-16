-- 2026-12-14 — Spanyol versenyű, országkód nélküli (XX) csapatok pótlása.
--
-- HÁTTÉR
-- A `LaLiga 2` [ES] versenyben 6 olyan csapat van, amelynek nincs országkódja
-- (`XX`): Atzeneta, Haro Deportivo, Leioa, Mutilvera, Olot, Osasuna II.
-- A teljes spanyol versenycsaládban 38 ilyen csapat van (Copa del Rey,
-- Segunda División RFEF, La Liga, Tercera División RFEF, Primera Federación,
-- División de Honor Juvenil, Liga F). Mind a 38 spanyol klub.
--
-- MIÉRT SZABÁLY ALAPÚ
-- A korábbi, 6 csapatos lista (`corrections-2026-12-14-laliga2-xx-teams-country-fill.sql`)
-- csak a LaLiga 2-t fedte. Ez a script a teljes, mérhető halmazt javítja, és a
-- dry-run kiírja a sorokat, ezért a lista nem kézi.
-- Megjegyzés: a `Real Sociedad` és a `Sevilla Atlético` nevű NULL országú
-- entitások merge-öltek (0 meccs), ezért nem jelöltek — a valódi klubok már
-- ES kóddal élnek (`Real Sociedad B`, `Sevilla Atlético`).
--
-- JELÖLT SZABÁLY (mind a 4 kell)
--   1. a csapat entitása él (`merged_into_id IS NULL`), van team-sora;
--   2. a csapat országa `XX` vagy nincs;
--   3. van legalább egy meccse spanyol (ES) versenyben;
--   4. nincs olyan meccse, amelynek versenye ismert, de nem spanyol
--      (`XX` és `INT` verseny semleges).
--   Őr: nincs azonos nevű, azonos nem/korosztály/ág ES kódú ikercsapat
--   (különben merge kellene, nem ország-pótlás).
--
-- MÉRÉS (2026-12-14): 1832 élő XX/NULL csapat van; ebből 38 spanyol versenyű,
-- idegen verseny nélkül.
--
-- HATÓKÖR
--   core.team.country_id (legfeljebb 38 sor) + ops.audit_event (ugyanannyi).
--   Meccs, verseny, entitás, név, ref nem változik.
--
-- IDEMPOTENCIA
--   Csak `XX/NULL → ES` irányban ír. Második futás: 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-14-spanish-xx-teams-country-fill.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-14-spanish-xx-teams-country-fill.sql
--
-- VISSZAÁLLÁS
--   A script kiírja a rollback listát (kész UPDATE utasítások) a régi
--   ország-azonosítóval. Policy: `spanish-xx-country-fill-2026-12-14`.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

-- 1. Meccs-aggregátum csapatonként (egyszeri végigérés, gyors).
CREATE TEMP TABLE agg ON COMMIT DROP AS
SELECT t.entity_id,
       count(*)                                                          AS meccs,
       count(*) FILTER (WHERE cc.code = 'ES')                            AS es_meccs,
       count(*) FILTER (WHERE cc.code NOT IN ('ES','XX','INT'))          AS idegen_meccs
  FROM core.match m
  JOIN core.competition co ON co.id = m.competition_id
  JOIN core.country cc ON cc.id = co.country_id
  JOIN core.team t ON t.id IN (m.home_team_id, m.away_team_id)
 GROUP BY t.entity_id;

-- 2. Jelöltek és ítélet.
CREATE TEMP TABLE cls ON COMMIT DROP AS
SELECT e.id                       AS entity_id,
       e.canonical_name,
       t.id                       AS team_id,
       t.gender, t.age_group, t.branch,
       coalesce(c.code,'NULL')    AS now_cc,
       t.country_id               AS old_country_id,
       tgt.id                     AS target_country_id,
       coalesce(a.meccs,0)        AS meccs,
       coalesce(a.es_meccs,0)     AS es_meccs,
       coalesce(a.idegen_meccs,0) AS idegen_meccs,
       (SELECT count(*) FROM core.team t2
          JOIN core.entity e2 ON e2.id = t2.entity_id
          JOIN core.country c2 ON c2.id = t2.country_id
         WHERE t2.entity_id <> t.entity_id AND e2.merged_into_id IS NULL
           AND c2.code = 'ES'
           AND identity.fold_name(e2.canonical_name) = identity.fold_name(e.canonical_name)
           AND t2.gender = t.gender AND t2.age_group = t.age_group
           AND t2.branch = t.branch)                        AS es_iker,
       'x'::text                  AS verdict
  FROM core.entity e
  JOIN core.team t ON t.entity_id = e.id
  LEFT JOIN core.country c ON c.id = t.country_id
  LEFT JOIN agg a ON a.entity_id = e.id
  CROSS JOIN LATERAL (SELECT id FROM core.country WHERE code = 'ES') tgt
 WHERE (c.code = 'XX' OR t.country_id IS NULL)
   AND e.merged_into_id IS NULL;

UPDATE cls SET verdict = CASE
    WHEN now_cc = 'ES'                THEN 'már jó'
    WHEN now_cc NOT IN ('XX','NULL')  THEN 'ütközés (más ország)'
    WHEN target_country_id IS NULL    THEN 'kihagyva: nincs ES kód'
    WHEN idegen_meccs > 0             THEN 'kihagyva: idegen verseny is van'
    WHEN es_meccs = 0                 THEN 'kihagyva: nincs spanyol verseny-bizonyíték'
    WHEN es_iker > 0                  THEN 'kihagyva: él ES ikercsapat (merge kell)'
    ELSE 'javítandó' END;

\echo '== ÖSSZESÍTŐ =='
SELECT count(*) AS jeloltek,
       count(*) FILTER (WHERE verdict='javítandó')      AS javitando,
       count(*) FILTER (WHERE verdict='már jó')         AS mar_jo,
       count(*) FILTER (WHERE verdict LIKE 'ütközés%')  AS utkozes,
       count(*) FILTER (WHERE verdict LIKE 'kihagyva%') AS kihagyva,
       sum(meccs) FILTER (WHERE verdict='javítandó')    AS erintett_meccs
  FROM cls;

\echo '== SOROK =='
SELECT canonical_name AS csapat, entity_id, now_cc AS most, 'ES' AS cel,
       meccs, es_meccs AS spanyol_meccs, idegen_meccs, es_iker, verdict
  FROM cls ORDER BY CASE WHEN verdict='javítandó' THEN 0 ELSE 1 END, canonical_name;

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
           'policy', 'spanish-xx-country-fill-2026-12-14',
           'batch', 'spanish-xx-country-fill-2026-12-14',
           'reason', 'A csapat minden ismert országú versenye spanyol; a hiányzó kód miatt külföldinek látszott.',
           'rule', 'spanish_competitions_only',
           'entity_id', k.entity_id,
           'from_cc', k.now_cc,
           'to_cc', 'ES',
           'from_country_id', b.old_country_id,
           'to_country_id', f.target_country_id,
           'matches', k.meccs,
           'es_matches', k.es_meccs,
           'evidence', 'minden ismert országú versenye ES; nincs ES ikercsapat',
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
           AND a.detail->>'batch'='spanish-xx-country-fill-2026-12-14')   AS audit_sor;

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
--        AND a.detail->>'policy'='spanish-xx-country-fill-2026-12-14'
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
--        jsonb_build_object('policy','spanish-xx-country-fill-2026-12-14',
--                           'reason','rollback: vissza az XX kódra'), now()
--   FROM restored r;
-- COMMIT;
