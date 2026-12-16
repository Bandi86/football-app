-- 2026-12-07 — Két női válogatott-csapat országának javítása XX → AU / CO.
--
-- PROBLÉMA
-- Nemzetközi versenyben a forrás INT/XX országot ad; az `inferred_team_country_code`
-- a foldolt nevű, azonos nem/kor/ágú entitásból következtet. Amíg a női
-- entitások egy része `gender=male` volt, ez nem talált egyezést, ezért az
-- `Australia (W)` és `Colombia (W)` másodpéldánya `XX` országgal jött létre.
-- A gyökér-javítás (csapatnév-markerek a kontextusban) után a következtetés
-- helyes, de a meglévő XX sorokat rendezni kell.
--
-- HATÓKÖR
--   core.team.country_id (2 sor) + ops.audit_event. Semmi máshoz nem nyúl.
--
-- IDEMPOTENCIA
-- Az UPDATE a célországtól eltérő sorokat írja; ismételt futás 0 sort ír.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/corrections-2026-12-07-women-national-xx-country.sql
-- Utána: identity merge-team a Australia (W) és Colombia (W) párokra.
--
-- VISSZAÁLLÁS
-- A fájl végén kommentelt blokk az audit `old_row`-jából állítja vissza.

\set ON_ERROR_STOP on

BEGIN;

WITH targets(id, country_id) AS (
    VALUES
        ('01a20dd7-3858-7589-a12a-193e0b2de971'::uuid, '01a1e89d-da2a-748a-b10b-c3f141c50268'::uuid), -- Australia (W) → AU
        ('01a220f1-4b3d-7024-94a2-900e36314bcc'::uuid, '01a1e3c9-5b2d-753d-89b8-5e966366bec3'::uuid)  -- Colombia (W) → CO
),
before AS (
    SELECT t.id, t.country_id AS old_country_id, g.country_id AS new_country_id,
           to_jsonb(t) AS old_row
      FROM core.team t
      JOIN targets g ON g.id = t.id
     WHERE t.country_id IS DISTINCT FROM g.country_id
       FOR UPDATE
),
fixed AS (
    UPDATE core.team t
       SET country_id = b.new_country_id
      FROM before b
     WHERE t.id = b.id
    RETURNING t.id
)
INSERT INTO ops.audit_event
    (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(),
       'cli',
       'team_country_correction',
       'team',
       f.id,
       jsonb_build_object(
           'reason', 'női válogatott XX országgal; a név-variáns miatt nem talált az ország-következtetés',
           'policy', 'women-national-xx-1.0',
           'from_country_id', b.old_country_id,
           'to_country_id', b.new_country_id,
           'old_row', b.old_row
       ),
       now()
  FROM fixed f
  JOIN before b ON b.id = f.id;

-- Ellenőrzés: a két sor a valós országon, XX nem maradt.
SELECT t.id, t.name, co.code
  FROM core.team t
  LEFT JOIN core.country co ON co.id = t.country_id
 WHERE t.id IN ('01a20dd7-3858-7589-a12a-193e0b2de971',
                '01a220f1-4b3d-7024-94a2-900e36314bcc')
 ORDER BY t.name;

COMMIT;

-- VISSZAÁLLÁS (komment, kézzel futtatandó):
-- BEGIN;
-- UPDATE core.team t
--    SET country_id = (a.detail->'old_row'->>'country_id')::uuid
--   FROM ops.audit_event a
--  WHERE a.action = 'team_country_correction'
--    AND a.detail->>'policy' = 'women-national-xx-1.0'
--    AND a.subject_id = t.id;
-- COMMIT;
