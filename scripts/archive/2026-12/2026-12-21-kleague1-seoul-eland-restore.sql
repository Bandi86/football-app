-- 2026-12-21 — Tévesen futtatott dedupe pair visszaállítása: Seoul E-Land FC–Gwangju
-- 2026-12-09 (K League 1 rájátszás 1. mérkőzés), az archívumból.
-- Policy: kleague1-seoul-eland-restore-2026-12-21
--
-- HÁTTÉR
--   A 2026-12-20-i K League 1 tisztítás közben tévesen lefutott egy
--   `footballctl dedupe pair` a 2026-12-09-i Seoul E-Land FC–Gwangju 1-1
--   mérkőzésre (áldozat 01a25980-7544-763f-9664-e2ee7f7c638a), a túlélő a
--   2026-12-12-i Gwangju–Seoul E-Land FC 2-1 visszavágó lett. A két mérkőzés
--   nem azonos (különböző dátum és eredmény), ezért vissza kell állítani.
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
SELECT a.id AS archive_id, a.survivor_id, a.duplicate_id, a.payload
  FROM ops.dedupe_archive a
 WHERE a.duplicate_id = '01a25980-7544-763f-9664-e2ee7f7c638a'
   AND a.survivor_id = '01a268f5-f3c5-71d0-ad5a-61fc2eb6dd81';

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM cfg) THEN
    RAISE EXCEPTION 'elofeltetel: nem talalhato a visszaallitando archive sor';
  END IF;
  IF EXISTS (SELECT 1 FROM core.match WHERE id = '01a25980-7544-763f-9664-e2ee7f7c638a') THEN
    RAISE EXCEPTION 'elofeltetel: a visszaallitando match mar letezik';
  END IF;
END $$;

\if :apply
INSERT INTO core.match
SELECT * FROM jsonb_populate_record(NULL::core.match, (SELECT payload->'match' FROM cfg));

INSERT INTO core.match_result
SELECT * FROM jsonb_populate_record(NULL::core.match_result, (SELECT payload->'result' FROM cfg));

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

UPDATE identity.source_entity_ref r
   SET entity_id = c.duplicate_id
  FROM cfg c
 WHERE r.entity_kind = 'match'
   AND r.entity_id = c.survivor_id
   AND r.id IN (
       SELECT (e->>'id')::uuid
         FROM jsonb_array_elements(c.payload->'source_ref') e
   );

DELETE FROM ops.publish_gate g
 USING cfg c
 WHERE g.match_id = c.survivor_id
   AND g.publish_date = '2026-12-09';

INSERT INTO ops.publish_gate
SELECT * FROM jsonb_populate_recordset(NULL::ops.publish_gate, (SELECT payload->'gate' FROM cfg));

INSERT INTO fact.odds_snapshot
SELECT * FROM jsonb_populate_recordset(NULL::fact.odds_snapshot, (SELECT payload->'odds_snapshot' FROM cfg));

INSERT INTO fact.odds_quote
SELECT * FROM jsonb_populate_recordset(NULL::fact.odds_quote, (SELECT payload->'odds_quote' FROM cfg));

DELETE FROM ops.audit_event
 WHERE action = 'match_dedupe_merge'
   AND subject_id = '01a268f5-f3c5-71d0-ad5a-61fc2eb6dd81'
   AND detail->>'duplicate_id' = '01a25980-7544-763f-9664-e2ee7f7c638a';

DELETE FROM ops.dedupe_archive
 WHERE id = (SELECT archive_id FROM cfg);

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'match_dedupe_restore', 'match', c.duplicate_id,
       jsonb_build_object('policy', 'kleague1-seoul-eland-restore-2026-12-21',
                          'archive_id', c.archive_id,
                          'survivor_id', c.survivor_id,
                          'reason', 'tevesen futtatott dedupe pair visszaallitasa')
  FROM cfg c;
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif

COMMIT;
