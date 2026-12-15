-- 2026-12-10 — Team-mezők javítása a névjelölő (U / W) alapján (G osztály)
--
-- PROBLÉMA
-- Az entitás nevében U17/U19/U21/U23 vagy W/Women/Női jelölő szerepel, de a
-- core.team sorban `age_group='senior'`, illetve `gender`/`branch` nem illik
-- hozzá. Emiatt a korosztályos és női csapatok senior férfiként viselkednek
-- (korosztály- és nem-érzékeny ellenőrzések, összevonások tévesen tüzelnek).
--
-- HATÓKÖR
-- Csak a névben lévő jelölőt követjük, nem találgatunk:
--   * U<szám>  -> age_group='youth'
--   * női jelölő (W / Women / Női) -> gender='female', branch='women'
--   * U<szám> + férfi -> branch='youth'
--   * U<szám> + női   -> branch='women'
-- A `gender` mezőt a javítás nem állítja át férfira: ha a név női, akkor
-- female lesz; ha nem női, marad, ami volt.
--
-- AUDIT
-- Soronként egy `ops.audit_event` sor: action='team_attribute_correction',
-- subject='team', detail = {batch, entity_name, old{gender,age_group,branch},
-- new{...}, reason}.
--
-- IDEMPOTENCIA
-- A fix halmaz csak az ellentmondó sorokat tartalmazza, ezért ismételt
-- futásnál 0 sor, `INSERT 0 0`, `UPDATE 0`.
--
-- VISSZAÁLLÍTÁS
--   UPDATE core.team t SET gender = (a.detail->'old'->>'gender'),
--          age_group = (a.detail->'old'->>'age_group'),
--          branch    = (a.detail->'old'->>'branch')
--     FROM ops.audit_event a
--    WHERE a.action='team_attribute_correction'
--      AND a.detail->>'batch'='team-marker-fix-2026-12-10'
--      AND a.subject_id = t.id;
--
-- 2026-12-10-i futás: 246 team sor, 246 audit sor (253 aktív ref érintett).

BEGIN;

CREATE TEMP TABLE fix ON COMMIT DROP AS
SELECT t.id AS team_id, e.canonical_name,
       t.gender AS old_gender, t.age_group AS old_age_group, t.branch AS old_branch,
       t.gender AS new_gender,
       CASE WHEN e.canonical_name ~* '(^|\s|\()u-?\s?[0-9]{2}(\s|\)|$)' THEN 'youth'
            ELSE t.age_group END AS new_age_group,
       CASE WHEN e.canonical_name ~* '(^|\s|\()u-?\s?[0-9]{2}(\s|\)|$)' THEN
                 CASE WHEN t.gender = 'female' THEN 'women' ELSE 'youth' END
            WHEN t.gender = 'female' THEN 'women'
            ELSE t.branch END AS new_branch
  FROM core.team t
  JOIN core.entity e ON e.id = t.entity_id AND e.kind = 'team'
 WHERE (e.canonical_name ~* '(^|\s|\()u-?\s?[0-9]{2}(\s|\)|$)'
        AND (t.age_group <> 'youth'
             OR t.branch <> CASE WHEN t.gender = 'female' THEN 'women' ELSE 'youth' END))
    OR (e.canonical_name ~* '(^|\s|\()(w|women|womens|n[oő]i)(\s|\)|$)'
        AND (t.gender <> 'female' OR t.branch <> 'women'));

\echo '=== DRY-RUN: javítandó team sor ==='
SELECT count(*) AS javitando_team_sor FROM fix;

\echo '=== Változás típusonként ==='
SELECT old_gender || '/' || old_age_group || '/' || old_branch AS regi,
       new_gender || '/' || new_age_group || '/' || new_branch AS uj,
       count(*) AS sor
  FROM fix
 GROUP BY 1, 2 ORDER BY 3 DESC;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'team_attribute_correction', 'team', f.team_id,
       jsonb_build_object(
         'batch', 'team-marker-fix-2026-12-10',
         'entity_name', f.canonical_name,
         'old', jsonb_build_object('gender', f.old_gender,
                                   'age_group', f.old_age_group,
                                   'branch', f.old_branch),
         'new', jsonb_build_object('gender', f.new_gender,
                                   'age_group', f.new_age_group,
                                   'branch', f.new_branch),
         'reason', 'névjelölő (U/W) és core.team mező ellentmondás')
  FROM fix f;

UPDATE core.team t
   SET gender = f.new_gender,
       age_group = f.new_age_group,
       branch = f.new_branch
  FROM fix f
 WHERE t.id = f.team_id
   AND (t.gender, t.age_group, t.branch)
       IS DISTINCT FROM (f.new_gender, f.new_age_group, f.new_branch);

COMMIT;

\echo '=== ELLENŐRZÉS: maradt ellentmondás ==='
SELECT count(*) AS maradt
  FROM core.team t
  JOIN core.entity e ON e.id = t.entity_id
 WHERE (e.canonical_name ~* '(^|\s|\()u-?\s?[0-9]{2}(\s|\)|$)'
        AND (t.age_group <> 'youth'
             OR t.branch <> CASE WHEN t.gender = 'female' THEN 'women' ELSE 'youth' END))
    OR (e.canonical_name ~* '(^|\s|\()(w|women|womens|n[oő]i)(\s|\)|$)'
        AND (t.gender <> 'female' OR t.branch <> 'women'));
