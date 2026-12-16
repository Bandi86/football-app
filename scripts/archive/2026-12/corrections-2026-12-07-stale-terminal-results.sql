-- 2026-12-07 — Elavult payload miatt elveszett terminus eredmények helyreállítása.
--
-- PROBLÉMA
-- A provenance-kiválasztás a legfrissebb megfigyelést követi, a státusz/eredmény
-- merge viszont a futás payloadjából számolt. Elavult envelope újrajátszásakor a
-- kanonikus sor nyitott maradt, noha a terminus megfigyelés (eredménnyel) már
-- tárolva volt. A gyökér-javítás S262 (canonicalize), ez a script a meglévő
-- 21 érintett sort állítja helyre a tárolt bizonyítékból.
--
-- HATÓKÖR
--   core.match.status + core.match_result + a status/result provenance
--   kijelölése + ops.audit_event. Csak nyitott, eredmény nélküli meccs, amelyhez
--   tartozó forrás-megfigyelés terminus státuszt és teljes FT-t hordoz.
--
-- IDEMPOTENCIA
-- A célhalmaz feltétele a javítás előtti állapot; ismételt futás 0 sort ír.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/corrections-2026-12-07-stale-terminal-results.sql
-- Utána kötelező: footballctl reverify a 2026-11-21…2026-12-06 tartományra,
-- majd footballctl integrity.
--
-- VISSZAÁLLÁS
-- A fájl végén kommentelt blokk az audit `old_row`-jából állítja vissza a
-- státuszt, és törli az itt beszúrt eredményt.

\set ON_ERROR_STOP on

BEGIN;

CREATE TEMP TABLE repair_targets ON COMMIT DROP AS
SELECT DISTINCT ON (m.id)
       m.id AS match_id,
       o.id AS observation_id,
       o.normalized_payload->>'status' AS new_status,
       o.normalized_payload->'result' AS result,
       o.observed_at,
       to_jsonb(m) AS old_row
  FROM core.match m
  JOIN identity.source_entity_ref r
    ON r.entity_id = m.id AND r.entity_kind = 'match' AND r.status = 'active'
  JOIN stage.observation o
    ON o.source_id = r.source_id AND o.source_record_key = r.source_entity_id
   AND o.aspect = 'match_core'
 WHERE m.status IN ('scheduled','confirmed','live','halftime')
   AND NOT EXISTS (SELECT 1 FROM core.match_result mr WHERE mr.match_id = m.id)
   AND o.normalized_payload->>'status' IN ('finished','awarded')
   AND o.normalized_payload->'result'->>'home_ft' IS NOT NULL
   AND o.normalized_payload->'result'->>'away_ft' IS NOT NULL
 ORDER BY m.id, o.observed_at DESC;

-- Elvárt: 21 (2026-12-07-i mérés). Újabb sorok is jöhetnek, ha közben keletkeztek.
SELECT count(*) AS targets FROM repair_targets;

UPDATE core.match m
   SET status = t.new_status,
       updated_at = now()
  FROM repair_targets t
 WHERE m.id = t.match_id
   AND m.status <> t.new_status;

INSERT INTO core.match_result
    (match_id, home_ft, away_ft, home_ht, away_ht, decided_by, decided_at)
SELECT t.match_id,
       (t.result->>'home_ft')::smallint,
       (t.result->>'away_ft')::smallint,
       (t.result->>'home_ht')::smallint,
       (t.result->>'away_ht')::smallint,
       CASE WHEN t.new_status = 'finished' THEN 'ft' END,
       t.observed_at
  FROM repair_targets t
 ON CONFLICT (match_id) DO NOTHING;

-- A terminus megfigyelés legyen a kiválasztott bizonyíték a státuszra/eredményre.
UPDATE fact.provenance p
   SET is_selected = false
  FROM repair_targets t
 WHERE p.subject_kind = 'match' AND p.subject_id = t.match_id
   AND p.field_key IN ('status','result')
   AND p.is_selected
   AND p.observation_id <> t.observation_id;

INSERT INTO fact.provenance
    (subject_kind, subject_id, field_key, observation_id, is_selected,
     policy_version, valid_from)
SELECT 'match', t.match_id, f.field_key, t.observation_id, true, 'fixture-1.0', now()
  FROM repair_targets t
  CROSS JOIN (VALUES ('status'), ('result')) AS f(field_key)
 ON CONFLICT (subject_kind, subject_id, field_key, observation_id)
 DO UPDATE SET is_selected = EXCLUDED.is_selected, valid_from = EXCLUDED.valid_from;

INSERT INTO ops.audit_event
    (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_result_from_observation', 'match', t.match_id,
       jsonb_build_object(
           'reason', 'a terminus megfigyelés eredménye nem került a kanonikus sorra',
           'policy', 'stored-terminal-result-1.0',
           'observation_id', t.observation_id,
           'new_status', t.new_status,
           'result', t.result,
           'old_row', t.old_row
       ),
       now()
  FROM repair_targets t;

-- Ellenőrzés: a javítás után 0 ilyen sor marad.
SELECT count(*) AS remaining
  FROM core.match m
 WHERE m.status IN ('scheduled','confirmed','live','halftime')
   AND NOT EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = m.id)
   AND EXISTS (
       SELECT 1 FROM identity.source_entity_ref rr
        JOIN stage.observation o
          ON o.source_id = rr.source_id AND o.source_record_key = rr.source_entity_id
         AND o.aspect = 'match_core'
        WHERE rr.entity_kind = 'match' AND rr.entity_id = m.id AND rr.status = 'active'
          AND o.normalized_payload->>'status' IN ('finished','awarded')
          AND o.normalized_payload->'result'->>'home_ft' IS NOT NULL
          AND o.normalized_payload->'result'->>'away_ft' IS NOT NULL
   );

COMMIT;

-- VISSZAÁLLÁS (komment, kézzel futtatandó):
-- BEGIN;
-- UPDATE core.match m
--    SET status = a.detail->'old_row'->>'status', updated_at = now()
--   FROM ops.audit_event a
--  WHERE a.action = 'match_result_from_observation'
--    AND a.detail->>'policy' = 'stored-terminal-result-1.0'
--    AND a.subject_id = m.id;
-- DELETE FROM core.match_result r
--  USING ops.audit_event a
--  WHERE a.action = 'match_result_from_observation'
--    AND a.detail->>'policy' = 'stored-terminal-result-1.0'
--    AND a.subject_id = r.match_id;
-- -- A provenance-kijelölést az audit observation_id-jei alapján kell visszaállítani.
-- COMMIT;
