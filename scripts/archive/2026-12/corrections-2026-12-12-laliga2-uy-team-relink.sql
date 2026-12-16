-- 2026-12-12 — LaLiga 2 [ES] alatti uruguayi meccsek: rossz csapathivatkozás.
--
-- *** NE FUTTASD — ELAVULT (2026-12-12) ***
-- A benne szereplő meccs (01a24afd-96ef-76ed-a55f-a7bfc6e6fdfa, 2026-07-11
-- Huracán–Colón) nem egyedi fixture: van párja a Primera Nacional [AR]
-- versenyben, azonos kickoffal, csapatpárral és eredménnyel. Ezért a helyes
-- lépés dedupe, nem relink:
--   docs/superpowers/plans/2026-12-12-laliga2-cl-ar-dedupe.md
--   scripts/archive/2026-12/run-2026-12-12-laliga2-cl-ar-dedupe.sh
-- A fájl csak a döntés nyoma; a 41 uruguayi duplikátumot a
-- run-2026-12-12-laliga2-uy-dedupe.sh kezeli.
--
-- PROBLÉMA
-- A LaLiga 2 versenyben 42 meccs során a csapat a külföldi névrokont kapta:
--   Oriental Lisboa (PT)          -> helyes: Oriental (UY)
--   Colón (AR)                    -> helyes: Colon (UY)
--   Huracán Ingeniero White (AR)  -> helyes: Huracan FC (UY)
-- A meccsek valójában a Segunda División Profesional (UY) 2026-os fordulói.
--
-- BIZONYÍTÉK
--   * Az AUF hivatalos 2026-os Segunda División mezőnye: Huracán FC, Oriental,
--     Colón FC (auf.org.uy, liga-profesional-de-segunda-division).
--   * Az ellenfelek mind uruguayi Segunda División klubok (Plaza Colonia,
--     La Luz, Miramar Misiones, Tacuarembó, Rentistas, Fénix, River Plate,
--     Cerrito, Atenas, Paysandú, Uruguay Montevideo).
--   * Oriental Lisboa portugál (oriental.pt), Colón argentin (Liga
--     Profesional), Huracán Ingeniero White argentin (Liga del Sur, Bahía
--     Blanca). Egyik sem játszhat spanyol LaLiga 2-ben.
--
-- HATÓKÖR
--   Ebben a scriptben PONTOSAN 1 meccs van: a 2026-07-11-i Huracán–Colón,
--   amelynek nincs párja a Segunda Divisiónban. A másik 41 meccsnek van
--   helyes párja, azok dedupe-pal oldódnak meg
--   (scripts/archive/2026-12/corrections-2026-12-12-laliga2-uy-dedupe-pairs.tsv).
--
-- KEMÉNY ŐR (2026-12-13)
--   Apply módban a script leáll (RAISE EXCEPTION, nincs COMMIT), ha a
--   meccsnek van Primera Nacional [AR] párja: ugyanaz a nap, ugyanaz a
--   csapatpár (bármely állásban), AR versenyben. Ilyenkor a helyes lépés a
--   dedupe, nem a relink. A guard a dry-runban is kiírja a talált párokat
--   (`primera_nacional_par`).
--
-- ÁLLAPOT (2026-12-13)
--   A meccs (`01a24afd-96ef`) 2026-12-12 10:33-kor már dedupe-pal archiválva
--   lett, ezért a DB-ben nincs. Az apply így 0 sort ír; a guard a jövőbeli
--   újrafuttatás ellen véd.
--
-- IDEMPOTENCIA
--   Az UPDATE csak akkor ír, ha a meccs csapatai most is a rossz entitások.
--   Második futás: 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run (alapértelmezett, csak SELECT, a végén ROLLBACK):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--       -f scripts/archive/2026-12/corrections-2026-12-12-laliga2-uy-team-relink.sql
--   Élesítés:
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--       -f scripts/archive/2026-12/corrections-2026-12-12-laliga2-uy-team-relink.sql
--
-- VISSZAÁLLÁS
--   A fájl végén kommentelt blokk az audit `old_row` mezőjéből állítja
--   vissza a két csapat-hivatkozást; maga is idempotens.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE fix (
    match_id        uuid PRIMARY KEY,
    old_home_entity uuid NOT NULL,
    new_home_entity uuid NOT NULL,
    old_away_entity uuid NOT NULL,
    new_away_entity uuid NOT NULL,
    evidence        text NOT NULL
) ON COMMIT DROP;

INSERT INTO fix VALUES (
    '01a24afd-96ef-76ed-a55f-a7bfc6e6fdfa',
    '01a1e9e6-e86f-7694-a762-3b6487753869',   -- Huracán Ingeniero White (AR)
    '01a208eb-4ee6-77be-abfa-2ac3f5106ffc',   -- Huracan FC (UY)
    '01a1e9e6-e876-7381-8243-a69d93e74749',   -- Colón (AR)
    '01a1fa03-b3ec-71d0-8054-0b418d0370c9',   -- Colon (UY)
    'AUF Segunda División 2026: Huracán FC és Colón FC uruguayi klubok; az ellenfél-listák uruguayi bajnokságot mutatnak'
);

-- 1. Őr: a meccs létezik, a régi és az új csapat is él, nincs merge-ölve.
SELECT count(*)                                        AS fix_rows,
       count(*) FILTER (WHERE m.id IS NULL)            AS missing_match,
       count(*) FILTER (WHERE oh.entity_id IS NULL OR oa.entity_id IS NULL) AS missing_old_team,
       count(*) FILTER (WHERE nh.entity_id IS NULL OR na.entity_id IS NULL) AS missing_new_team,
       count(*) FILTER (WHERE oh_country.code IS NULL OR oa_country.code IS NULL) AS old_no_country,
       count(*) FILTER (WHERE nh_country.code <> 'UY' OR na_country.code <> 'UY') AS new_not_uy,
       count(*) FILTER (WHERE m.home_team_id = nh.id
                          AND m.away_team_id = na.id)   AS already_fixed,
       count(*) FILTER (WHERE m.home_team_id = oh.id
                          AND m.away_team_id = oa.id)   AS to_fix
  FROM fix f
  LEFT JOIN core.match m        ON m.id = f.match_id
  LEFT JOIN core.team oh        ON oh.entity_id = f.old_home_entity
  LEFT JOIN core.team oa        ON oa.entity_id = f.old_away_entity
  LEFT JOIN core.team nh        ON nh.entity_id = f.new_home_entity
  LEFT JOIN core.team na        ON na.entity_id = f.new_away_entity
  LEFT JOIN core.country oh_country ON oh_country.id = oh.country_id
  LEFT JOIN core.country oa_country ON oa_country.id = oa.country_id
  LEFT JOIN core.country nh_country ON nh_country.id = nh.country_id
  LEFT JOIN core.country na_country ON na_country.id = na.country_id;

-- 2. A meccs jelenlegi és javított képe.
SELECT m.id, m.kickoff_at, c.name AS competition,
       oh.name AS old_home, oh_country.code AS old_home_cc,
       oa.name AS old_away, oa_country.code AS old_away_cc,
       nh.name AS new_home, nh_country.code AS new_home_cc,
       na.name AS new_away, na_country.code AS new_away_cc,
       CASE WHEN m.home_team_id = f.old_home_entity
             AND m.away_team_id = f.old_away_entity THEN 'javítandó'
            WHEN m.home_team_id = f.new_home_entity
             AND m.away_team_id = f.new_away_entity THEN 'már jó'
            ELSE 'ÜTKÖZÉS' END AS status
  FROM fix f
  JOIN core.match m  ON m.id = f.match_id
  LEFT JOIN core.competition c ON c.id = m.competition_id
  JOIN core.team oh ON oh.entity_id = f.old_home_entity
  JOIN core.team oa ON oa.entity_id = f.old_away_entity
  JOIN core.team nh ON nh.entity_id = f.new_home_entity
  JOIN core.team na ON na.entity_id = f.new_away_entity
  LEFT JOIN core.country oh_country ON oh_country.id = oh.country_id
  LEFT JOIN core.country oa_country ON oa_country.id = oa.country_id
  LEFT JOIN core.country nh_country ON nh_country.id = nh.country_id
  LEFT JOIN core.country na_country ON na_country.id = na.country_id;

-- 2b. Kemény őr: van-e a meccsnek Primera Nacional [AR] párja?
--     Ugyanaz a nap, ugyanaz a csapatpár (bármely állásban), AR versenyben.
--     Ha igen, ez a meccs duplikátum: a relink tilos.
CREATE TEMP TABLE pn_guard ON COMMIT DROP AS
SELECT f.match_id,
       count(p.id) AS pn_parok,
       coalesce(string_agg(p.id::text, ', '), '-') AS pn_ids
  FROM fix f
  JOIN core.match m ON m.id = f.match_id
  LEFT JOIN core.match p
    ON p.id <> m.id
   AND p.kickoff_at::date = m.kickoff_at::date
   AND ((p.home_team_id = m.home_team_id AND p.away_team_id = m.away_team_id)
     OR (p.home_team_id = m.away_team_id AND p.away_team_id = m.home_team_id))
   AND EXISTS (SELECT 1 FROM core.competition c
                 JOIN core.country cc ON cc.id = c.country_id
                WHERE c.id = p.competition_id AND cc.code = 'AR')
 GROUP BY f.match_id;

SELECT match_id, pn_parok AS primera_nacional_par, pn_ids
  FROM pn_guard;

-- 3. Élesítés.
\if :apply
DO $$
DECLARE n int;
BEGIN
    SELECT coalesce(sum(pn_parok), 0) INTO n FROM pn_guard;
    IF n > 0 THEN
        RAISE EXCEPTION
            'MEGÁLLVA: a meccsnek % Primera Nacional [AR] párja van, ezért ez duplikátum, nem relink. Használd a dedupe utat: scripts/archive/2026-12/run-2026-12-12-laliga2-cl-ar-dedupe.sh', n;
    END IF;
END $$;

WITH before AS (
    SELECT m.id, to_jsonb(m) AS old_row
      FROM core.match m
      JOIN fix f ON f.match_id = m.id
      JOIN core.team oh ON oh.entity_id = f.old_home_entity AND oh.id = m.home_team_id
      JOIN core.team oa ON oa.entity_id = f.old_away_entity AND oa.id = m.away_team_id
       FOR UPDATE OF m
),
fixed AS (
    UPDATE core.match m
       SET home_team_id = nh.id,
           away_team_id = na.id
      FROM fix f
      JOIN core.team nh ON nh.entity_id = f.new_home_entity
      JOIN core.team na ON na.entity_id = f.new_away_entity
     WHERE m.id = f.match_id
    RETURNING m.id, nh.id AS new_home_team, na.id AS new_away_team
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', fi.id,
       jsonb_build_object(
           'policy', 'laliga2-uy-team-relink-2026-12-12',
           'batch', 'laliga2-uy-team-relink-2026-12-12',
           'competition', 'LaLiga 2',
           'new_home_team_id', fi.new_home_team,
           'new_away_team_id', fi.new_away_team,
           'evidence', f.evidence,
           'note', 'A meccs a Segunda División Profesional (UY) 2026-os fordulója; verseny-hozzárendelés külön döntés.',
           'old_row', b.old_row),
       now()
  FROM fixed fi JOIN before b ON b.id = fi.id JOIN fix f ON f.match_id = fi.id;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

-- 4. Utóellenőrzés.
SELECT count(*) FILTER (WHERE m.home_team_id = nh.id AND m.away_team_id = na.id) AS javitva,
       count(*) FILTER (WHERE m.home_team_id <> nh.id OR m.away_team_id <> na.id) AS nem_javitva
  FROM fix f
  JOIN core.match m ON m.id = f.match_id
  JOIN core.team nh ON nh.entity_id = f.new_home_entity
  JOIN core.team na ON na.entity_id = f.new_away_entity;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif

-- Visszaállítás (kommentből futtatható, maga is idempotens):
--
-- BEGIN;
-- WITH applied AS (
--     SELECT a.subject_id AS id, a.detail->'old_row' AS old_row
--       FROM ops.audit_event a
--      WHERE a.action = 'match_team_relink'
--        AND a.detail->>'batch' = 'laliga2-uy-team-relink-2026-12-12'
--        AND NOT EXISTS (SELECT 1 FROM ops.audit_event r
--                         WHERE r.action = 'match_team_relink_rollback'
--                           AND r.subject_id = a.subject_id
--                           AND r.created_at > a.created_at)
-- ), restored AS (
--     UPDATE core.match m
--        SET home_team_id = (b.old_row->>'home_team_id')::uuid,
--            away_team_id = (b.old_row->>'away_team_id')::uuid
--       FROM applied b
--      WHERE m.id = b.id
--        AND m.home_team_id <> (b.old_row->>'home_team_id')::uuid
--     RETURNING m.id
-- )
-- INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
-- SELECT gen_random_uuid(), 'cli', 'match_team_relink_rollback', 'match', r.id,
--        jsonb_build_object('batch', 'laliga2-uy-team-relink-2026-12-12',
--                           'reason', 'rollback: vissza a javítás előtti csapatokra'),
--        now()
--   FROM restored r;
-- COMMIT;
