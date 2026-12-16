-- 2026-12-13 — 4 játékvezető ország-pótlásának VISSZAÁLLÍTÁSA.
--
-- Csak akkor futtasd, ha a pótlás lefutott (audit:
-- action='referee_country_fill', note='referee-country-2026-12-13').
-- A visszaállítás a pótlás előtti országot írja vissza (jelenleg NULL), és
-- a lánc zárásaként saját audit-sort ír (az audit append-only).
--
-- Futtatás:
--   psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--     -f scripts/archive/2026-12/corrections-2026-12-13-referee-country-fill-rollback.sql

\set ON_ERROR_STOP on

BEGIN;

CREATE TEMP TABLE b ON COMMIT DROP AS
SELECT DISTINCT ON (a.subject_id)
       a.subject_id AS entity_id,
       (a.detail->>'from_country_id')::uuid AS old_country_id,
       (a.detail->>'to_country_id')::uuid   AS filled_country_id
  FROM ops.audit_event a
 WHERE a.action = 'referee_country_fill'
   AND a.detail->>'note' = 'referee-country-2026-12-13'
 ORDER BY a.subject_id, a.created_at DESC;

-- Őr: csak azt írjuk vissza, ami most is a pótolt országot tartalmazza.
DO $$
DECLARE n int;
BEGIN
  SELECT count(*) INTO n
    FROM core.entity e
    JOIN b ON b.entity_id = e.id
   WHERE e.country_id IS DISTINCT FROM b.filled_country_id;

  IF n > 0 THEN
    RAISE EXCEPTION 'MEGÁLLVA: % entitás országa időközben megváltozott. Előbb azt kell rendezni.', n;
  END IF;
END $$;

UPDATE core.entity e
   SET country_id = b.old_country_id
  FROM b
 WHERE e.id = b.entity_id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'referee_country_fill_rollback', 'batch', NULL,
       jsonb_build_object('note', 'referee-country-2026-12-13',
                          'restored_rows', (SELECT count(*) FROM b));

COMMIT;

\echo '=== visszaállítás után ==='
SELECT e.canonical_name, coalesce(c.code,'NULL') AS country
  FROM core.entity e
  LEFT JOIN core.country c ON c.id = e.country_id
 WHERE e.id IN ('01a26928-9af7-7059-97a9-9c1163800116','01a26928-b313-73d3-b440-23308512b53b',
               '01a26929-1945-75e0-8644-2e737e9010d8','01a26929-2b32-753b-b3a1-92394a7e082d')
 ORDER BY e.canonical_name;
