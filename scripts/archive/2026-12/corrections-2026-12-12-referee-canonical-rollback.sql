-- 2026-12-12 — játékvezető-duplikátumok kanonikus alakja: VISSZAÁLLÍTÁS.
--
-- Csak akkor futtasd, ha a batch él és van rá jóváhagyás. Törléssel jár.
-- Előfeltétel: a batch entitásaira ne mutasson meccs (a script ezt ellenőrzi
-- és hiba esetén megáll).
--
-- Futtatás:
--   psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--     -f scripts/archive/2026-12/corrections-2026-12-12-referee-canonical-rollback.sql
--
-- Sorrend: review vissza pending -> ref törlés -> alias törlés -> entitás
-- törlés -> záró audit sor. Egyetlen tranzakcióban.

\set ON_ERROR_STOP on

BEGIN;

CREATE TEMP TABLE b ON COMMIT DROP AS
SELECT a.action,
       (a.detail->>'queue_id')::uuid  AS queue_id,
       (a.detail->>'entity_id')::uuid AS entity_id
  FROM ops.audit_event a
 WHERE a.detail->>'note' = 'referee-canonical-2026-12-12'
   AND a.action IN ('identity_approve_create', 'identity_approve',
                    'referee_canonical_alias', 'referee_canonical_rename');

-- 1) Őr: a batch entitásaira nem mutathat meccs.
DO $$
DECLARE n int;
BEGIN
  SELECT count(*) INTO n
    FROM core.match m
   WHERE m.referee_entity_id IN (
     SELECT (detail->>'entity_id')::uuid FROM ops.audit_event
      WHERE action IN ('identity_approve_create','identity_approve',
                       'referee_canonical_alias','referee_canonical_rename')
        AND detail->>'note' = 'referee-canonical-2026-12-12');

  IF n > 0 THEN
    RAISE EXCEPTION 'MEGÁLLVA: % meccs mutat a batch entitásaira (core.match.referee_entity_id). Előbb azt kell rendezni.', n;
  END IF;
END $$;

-- 2) Review-sorok visszaállítása pending állapotba.
UPDATE identity.review_queue q
   SET status = 'pending', decided_by = NULL, decided_at = NULL
  FROM b
 WHERE q.id = b.queue_id
   AND q.status <> 'pending';

-- 3) A batch által létrehozott kézi source-ref-ek törlése.
DELETE FROM identity.source_entity_ref r
 USING b, identity.review_queue q
 WHERE q.id = b.queue_id
   AND r.source_id = q.source_id
   AND r.entity_kind = q.entity_kind
   AND r.source_entity_id = q.source_entity_id
   AND r.entity_id = b.entity_id
   AND r.method = 'manual_review';

-- 4) A batch alias sorainak törlése.
DELETE FROM identity.alias a
 USING b
 WHERE a.entity_id = b.entity_id
   AND a.method = 'manual_review'
   AND a.reviewed_by = 'referee-canonical-2026-12-12';

-- 5) A 45 új entitás törlése (csak a canonical létrehozás után keletkezhettek).
DELETE FROM core.entity e
 USING b
 WHERE e.id = b.entity_id
   AND e.kind = 'referee'
   AND NOT EXISTS (SELECT 1 FROM identity.alias a WHERE a.entity_id = e.id)
   AND NOT EXISTS (SELECT 1 FROM identity.source_entity_ref r WHERE r.entity_id = e.id);

-- 6) Záró audit sor (a lánc legyen teljes; az audit append-only).
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
VALUES (gen_random_uuid(), 'referee-canonical-2026-12-12', 'referee_canonical_rollback',
        'batch', NULL, jsonb_build_object('note', 'referee-canonical-2026-12-12'));

COMMIT;

\echo '=== visszaállítás után ==='
SELECT count(*) AS referee_entitas FROM core.entity WHERE kind='referee' AND merged_into_id IS NULL;
SELECT status, count(*) FROM identity.review_queue
 WHERE entity_kind='referee' GROUP BY 1 ORDER BY 1;
