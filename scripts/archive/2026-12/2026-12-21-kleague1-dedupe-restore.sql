-- 2026-12-21 — Tévesen futtatott K League 1 dedupe pair visszaállítása az archívumból.
-- Policy: kleague1-dedupe-restore-2026-12-21
--
-- HÁTTÉR
--   A 2026-12-20-i K League 1 tisztítás közben tévesen lefutott egy
--   `footballctl dedupe pair` a 2026-11-29 07:30 UTC-i Incheon United–Gangwon FC
--   1-4 mérkőzésre (áldozat 01a21ea3-4bd8-722b-883c-bf240b06951b), a túlélő a
--   2026-10-18-i Gangwon FC–Incheon United 1-1 meccs lett. A két meccs nem
--   azonos. Ez a script az ops.dedupe_archive sorból visszaállítja az áldozat
--   meccset, eredményét, provenance-át, forrás-hídjait, publish gate-jét,
--   odds/stats/insight sorait, majd eltávolítja a téves audit- és archívum-sort.
--
-- HATÓKÖR
--   * core.match, core.match_result, fact.provenance, identity.source_entity_ref,
--     ops.publish_gate, fact.odds_snapshot, fact.odds_quote, fact.match_stats,
--     fact.match_insight visszaállítása az archívumból;
--   * a túlélőre tévesen átmozgatott provenance/ref/gate sorok eltávolítása;
--   * téves audit_event és dedupe_archive sor törlése + korrekciós audit sor.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl>

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

CREATE TEMP TABLE cfg ON COMMIT DROP AS
SELECT a.id AS archive_id,
       a.survivor_id,
       a.duplicate_id,
       a.payload
  FROM ops.dedupe_archive a
 WHERE a.duplicate_id = '01a21ea3-4bd8-722b-883c-bf240b06951b'
   AND a.survivor_id = '01a20d7f-301f-7569-9594-7ffae7312a52'
   AND a.note = 'test';

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM cfg) THEN
    RAISE EXCEPTION 'elofeltetel: nem talalhato a visszaallitando archive sor';
  END IF;
  IF EXISTS (SELECT 1 FROM core.match WHERE id = '01a21ea3-4bd8-722b-883c-bf240b06951b') THEN
    RAISE EXCEPTION 'elofeltetel: a visszaallitando match mar letezik';
  END IF;
END $$;

\if :apply
-- 1. Kanonikus meccs és eredmény visszaállítása.
INSERT INTO core.match
SELECT * FROM jsonb_populate_record(NULL::core.match, (SELECT payload->'match' FROM cfg));

INSERT INTO core.match_result
SELECT * FROM jsonb_populate_record(NULL::core.match_result, (SELECT payload->'result' FROM cfg));

-- 2. A túlélőre tévesen átmozgatott provenance eltávolítása, majd az áldozat
--    provenance-ának visszaállítása.
DELETE FROM fact.provenance p
 USING cfg c
 WHERE p.subject_kind = 'match'
   AND p.subject_id = c.survivor_id
   AND p.observation_id IN (
       SELECT (e->>'observation_id')::uuid
         FROM jsonb_array_elements(c.payload->'provenance') e
   );

INSERT INTO fact.provenance
SELECT * FROM jsonb_populate_recordset(NULL::fact.provenance, (SELECT payload->'provenance' FROM cfg));

-- 3. Forrás-hidak visszahelyezése a túlélőről az áldozatra.
UPDATE identity.source_entity_ref r
   SET entity_id = c.duplicate_id
  FROM cfg c
 WHERE r.entity_kind = 'match'
   AND r.entity_id = c.survivor_id
   AND r.id IN (
       SELECT (e->>'id')::uuid
         FROM jsonb_array_elements(c.payload->'source_ref') e
   );

-- 4. Publish gate: a tévesen a túlélőre másolt 2026-11-29-i gate törlése,
--    az eredeti gate visszaállítása.
DELETE FROM ops.publish_gate g
 USING cfg c
 WHERE g.match_id = c.survivor_id
   AND g.publish_date = '2026-11-29';

INSERT INTO ops.publish_gate
SELECT * FROM jsonb_populate_recordset(NULL::ops.publish_gate, (SELECT payload->'gate' FROM cfg));

-- 5. Az archívumban lévő gyermeksorok visszaállítása (a túlélő saját sorai
--    nem ütköznek, mert a merge nem írta át őket).
INSERT INTO fact.odds_snapshot
SELECT * FROM jsonb_populate_recordset(NULL::fact.odds_snapshot, (SELECT payload->'odds_snapshot' FROM cfg));

INSERT INTO fact.odds_quote
SELECT * FROM jsonb_populate_recordset(NULL::fact.odds_quote, (SELECT payload->'odds_quote' FROM cfg));

INSERT INTO fact.match_stats
SELECT * FROM jsonb_populate_recordset(NULL::fact.match_stats, (SELECT payload->'stats' FROM cfg));

INSERT INTO fact.match_insight
SELECT * FROM jsonb_populate_recordset(NULL::fact.match_insight, (SELECT payload->'match_insight' FROM cfg));

-- 6. Téves audit és archívum sor törlése, korrekciós audit sor.
DELETE FROM ops.audit_event
 WHERE id = '01a2979d-a2f6-7714-89d2-8d557b121b84'
   AND action = 'match_dedupe_merge';

DELETE FROM ops.dedupe_archive
 WHERE id = (SELECT archive_id FROM cfg);

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'match_dedupe_restore', 'match', c.duplicate_id,
       jsonb_build_object('policy', 'kleague1-dedupe-restore-2026-12-21',
                          'archive_id', c.archive_id,
                          'survivor_id', c.survivor_id,
                          'reason', 'tevesen futtatott dedupe pair visszaallitasa')
  FROM cfg c;
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif

COMMIT;
