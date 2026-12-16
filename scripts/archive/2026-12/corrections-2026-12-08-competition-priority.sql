-- 2026-12-08 — Az UEFA klubversenyek prioritásának helyreállítása.
--
-- PROBLÉMA
-- A v1-import a Bajnokok Ligája / Európa-liga / Konferencia-liga entitást
-- `tier = 1` mellett `priority = 60`-nal hozta létre, miközben a hazai top-5
-- ligák prioritása 6, a Championship 12, a National League 18. A napi lista
-- ez alapján rendez, a „Kiemelt kör" szűrő pedig `priority <= 10`
-- (`LeagueGroup.featured`), ezért a Bajnokok Ligája fordulója a félamatőr
-- angol ligák ALÁ került, és a kiemelt körből is kiesett (2026-12-08-i mérés:
-- ma 9 CL-meccs, 0 a kiemelt körben).
--
-- HATÓKÖR
--   core.competition.priority (4 sor) + ops.audit_event. Más oszlophoz,
--   más versenyhez és a meccsekhez nem nyúl. A `tier` változatlan.
--
-- DÖNTÉS
--   Champions League 60 → 5   (a hazai top-5 = 6 előtt: ez a legfontosabb kör)
--   UEFA Champions League 30 → 5  (a 12-08-i duplikált entitás; az entitás
--                                   merge a tool név-őre miatt nyitott, addig
--                                   legalább a rendezés egységes)
--   Europa League 60 → 8
--   Conference League 60 → 9
--   Mindhárom bekerül a kiemelt körbe (≤ 10), a top-5 mögött/alatt.
--
-- IDEMPOTENCIA
-- Az UPDATE csak a céltól eltérő sorokat írja; ismételt futás 0 sort ír.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/corrections-2026-12-08-competition-priority.sql
--
-- VISSZAÁLLÁS
-- A fájl végén kommentelt blokk az audit `old_row`-jából állítja vissza.

\set ON_ERROR_STOP on

BEGIN;

WITH targets(id, name, priority) AS (
    VALUES
        ('01a1fc05-0335-7769-ac37-45ba90c7137f'::uuid, 'Champions League',      5),
        ('01a20c41-d4ca-71fb-a0af-3f4d6e006f59'::uuid, 'UEFA Champions League', 5),
        ('01a1fc05-3641-7539-be3e-21e240f4925a'::uuid, 'Europa League',         8),
        ('01a1fc05-2ffa-73fb-ae19-014697232d65'::uuid, 'Conference League',     9)
),
before AS (
    SELECT t.id, t.priority AS old_priority, g.priority AS new_priority,
           to_jsonb(t) AS old_row
      FROM core.competition t
      JOIN targets g ON g.id = t.id
     WHERE t.priority IS DISTINCT FROM g.priority
       FOR UPDATE
),
fixed AS (
    UPDATE core.competition c
       SET priority = b.new_priority
      FROM before b
     WHERE c.id = b.id
    RETURNING c.id
)
INSERT INTO ops.audit_event
    (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(),
       'cli',
       'competition_priority_correction',
       'competition',
       f.id,
       jsonb_build_object(
           'reason', 'UEFA klubverseny priority=60 volt: a napi listában a félamatőr ligák alá esett, a kiemelt körből kiesett',
           'policy', 'uefa-club-priority-1.0',
           'from_priority', b.old_priority,
           'to_priority', b.new_priority,
           'old_row', b.old_row
       ),
       now()
  FROM fixed f
  JOIN before b ON b.id = f.id;

-- Ellenőrzés: a négy sor a célprioritáson.
SELECT c.name, c.tier, c.priority
  FROM core.competition c
 WHERE c.id IN ('01a1fc05-0335-7769-ac37-45ba90c7137f',
                '01a20c41-d4ca-71fb-a0af-3f4d6e006f59',
                '01a1fc05-3641-7539-be3e-21e240f4925a',
                '01a1fc05-2ffa-73fb-ae19-014697232d65')
 ORDER BY c.priority, c.name;

COMMIT;

-- VISSZAÁLLÁS (komment, kézzel futtatandó):
-- BEGIN;
-- UPDATE core.competition c
--    SET priority = (a.detail->>'from_priority')::int
--   FROM ops.audit_event a
--  WHERE a.action = 'competition_priority_correction'
--    AND a.detail->>'policy' = 'uefa-club-priority-1.0'
--    AND a.subject_id = c.id;
-- COMMIT;
