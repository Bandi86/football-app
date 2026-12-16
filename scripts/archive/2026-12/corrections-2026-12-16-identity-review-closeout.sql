-- 2026-12-16 — 18 függő identitás-review lezárása (B5 szelet).
--
-- Policy: identity-review-closeout-2026-12-16
-- Minden döntés mellett a bizonyíték. A forrás-ref a kanonikus entitásra
-- mutat; ahol volt csonk, azt az előző lépés merge-elte (9 merge).
-- Idempotens: a már aktív, jó entitásra mutató ref nem íródik újra; a már
-- lezárt review-t nem bélyegzi újra.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT * FROM (VALUES
  ('01a2733f-7eb1-728c-96b6-0e69cbca672e'::uuid, '01a2558d-8494-7408-a122-f4d4911430f8'::uuid, '1. FC Köln (női): az ESPN női meccs; a Köln (női) entitás 26 meccses, ország DE'),
  ('01a2733f-d506-7721-843c-778bd61a28bd'::uuid, '01a23573-aff7-7774-a48d-c5f956e78768'::uuid, 'Suez Petrojet: az egyiptomi Petrojet (441 meccs, EG); a Petrojet-Suez 11 meccses külön sor'),
  ('01a27378-f993-7444-9abf-dd1a29f85787'::uuid, '01a2503d-cde1-722b-9e95-2feb0a339c92'::uuid, 'ESPN D1 Feminine Lens = Lens (női); a csonk beolvadt'),
  ('01a27378-ff83-75fa-8e8c-553d950e8c09'::uuid, '01a2503d-daa5-76c3-82a1-862219a5d6e8'::uuid, 'ESPN D1 Feminine Saint-Malo = Saint-Malo (női); a csonk beolvadt'),
  ('01a27379-0527-7647-bb25-810df21e2d83'::uuid, '01a2503d-d084-7041-b76d-19dc63c4678e'::uuid, 'ESPN D1 Feminine Toulouse = Toulouse (női); a csonk beolvadt'),
  ('01a27379-148e-7567-a8b4-0b77576afd1d'::uuid, '01a2503d-cf8f-74df-a086-ddc7a7b2f0b6'::uuid, 'ESPN D1 Feminine Nantes = Nantes (női); a csonk beolvadt'),
  ('01a27379-1a52-778c-911e-64d353ae382c'::uuid, '01a2503d-d25c-74eb-8c33-179e76e4bbae'::uuid, 'ESPN D1 Feminine Strasbourg = Strasbourg (női); a csonk beolvadt'),
  ('01a2737a-7ee7-7474-9de5-5042e9be864b'::uuid, '01a1fa06-28a0-709a-a4fd-e3fa49b28986'::uuid, 'ESPN cseh liga Dukla Prague = Dukla Praha (CZ); nem a DUKLA PRAGUE II'),
  ('01a2737a-a62c-7549-9b58-1ed6e34af1db'::uuid, '01a2507b-96a1-71f1-a1c7-41a795734318'::uuid, 'ESPN női Arsenal = Arsenal (női), 188 meccs; az Arsenal W 18 meccses pár külön teendő'),
  ('01a2737a-b683-72d5-b394-82fd5476cee7'::uuid, '01a2503d-cc17-72d4-9d51-5804178e3223'::uuid, 'ESPN D1 Feminine Marseille = Marseille (női); a csonk beolvadt'),
  ('01a27866-c90c-7499-83b3-21b94180d9a3'::uuid, '01a1fc05-02cf-7014-9789-d48c5c5d8d85'::uuid, 'livescore Durban City F.C = Durban City (ZA, 519 meccs)'),
  ('01a2789f-e900-76be-8b58-363831be5570'::uuid, '01a2503d-dea7-70e1-ba00-3a9667da9c72'::uuid, 'ESPN D1 Feminine FC Fleury 91 = Fleury 91 (női); a csonk beolvadt'),
  ('01a27d8c-a4f9-7016-a9f9-82460d192635'::uuid, '01a2644a-3b3b-73e4-b05b-b0e6f045202f'::uuid, 'openfoot Al Fateh FC = Al Fateh (SA, 54 meccs); az Al Fateh FC 15 meccses pár külön teendő'),
  ('01a27d8f-2472-74b7-b90b-a975a2d92503'::uuid, '01a25a30-32a9-766a-90c8-a4aeea0a6016'::uuid, 'ESPN WSL Burnley = Burnley (női); a csonk beolvadt'),
  ('01a27dc5-bead-7671-a2d6-3853e8330f17'::uuid, '01a1fc04-db14-74b1-9234-cc70bea8bb3f'::uuid, 'ESPN női Sporting San José: 19 meccse a CR Primera Divisiónban; ország XX -> CR'),
  ('01a27dc8-2c5c-77a5-a7ad-e3ec77be93cb'::uuid, '01a212f2-797a-7561-9e86-b2d7ce3c7e5c'::uuid, 'livescore Mallorca B = Mallorca II (ES, 33 meccs); a Mallorca B 15 meccses pár külön teendő'),
  ('01a27dcb-edd4-7255-9072-7f8bd031f5f5'::uuid, '01a1e9e6-e892-71cd-ab5c-9a431b87c435'::uuid, 'livescore Villarreal B = Villarreal B (ES, 232 meccs); a Villarreal II 211 meccses pár külön teendő'),
  ('01a27dcd-84f2-7080-9666-d0ee3552469a'::uuid, '01a1fb4a-33e5-750c-b805-f212faf44add'::uuid, 'livescore CS Dinamo Bucuresti = CS Dinamo Bucuresti (RO, 64 meccs); a csonk beolvadt')
) AS t(review_id, target_id, note);

-- 1) hiányzó forrás-ref pótlása (csak ahol még nincs aktív ref)
WITH missing AS (
  SELECT r.id AS review_id, r.source_id, r.source_entity_id, t.target_id, t.note
    FROM target t JOIN identity.review_queue r ON r.id = t.review_id
   WHERE NOT EXISTS (
     SELECT 1 FROM identity.source_entity_ref rr
      WHERE rr.source_id = r.source_id AND rr.source_entity_id = r.source_entity_id
        AND rr.status = 'active' AND rr.entity_id = t.target_id)
), ins AS (
  INSERT INTO identity.source_entity_ref
    (id, source_id, entity_kind, source_entity_id, entity_id, method, confidence,
     status, reviewed_by, created_at)
  SELECT gen_random_uuid(), m.source_id, 'team', m.source_entity_id, m.target_id,
         'manual_review', 1.0, 'active', 'cli', now()
    FROM missing m
  RETURNING id, source_id, source_entity_id, entity_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_ref_link', 'source_entity_ref', i.id,
       jsonb_build_object('policy','identity-review-closeout-2026-12-16',
                          'source_entity_id', i.source_entity_id, 'entity_id', i.entity_id), now()
  FROM ins i;

-- 2) a csonk-merge-ek után minden cél-ref aktív és jó entitásra mutat
WITH fix AS (
  SELECT rr.id, t.target_id
    FROM target t JOIN identity.review_queue r ON r.id = t.review_id
    JOIN identity.source_entity_ref rr
      ON rr.source_id = r.source_id AND rr.source_entity_id = r.source_entity_id
   WHERE rr.entity_id <> t.target_id OR rr.status <> 'active'
), upd AS (
  UPDATE identity.source_entity_ref rr
     SET entity_id = f.target_id, status = 'active', reviewed_by = 'cli'
    FROM fix f WHERE rr.id = f.id
  RETURNING rr.id, rr.source_entity_id, rr.entity_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_ref_relink', 'source_entity_ref', u.id,
       jsonb_build_object('policy','identity-review-closeout-2026-12-16',
                          'source_entity_id', u.source_entity_id, 'entity_id', u.entity_id), now()
  FROM upd u;

-- 3) Sporting San José ország (csapat + entitás) XX -> CR
WITH old AS (
  SELECT x.id, to_jsonb(x) AS old_row FROM core.team x
   WHERE x.id = '01a1fc04-db14-74b1-9234-cc70bea8bb3f'
     AND x.country_id <> (SELECT id FROM core.country WHERE code='CR')
), upd AS (
  UPDATE core.team x SET country_id=(SELECT id FROM core.country WHERE code='CR')
    FROM old o WHERE x.id=o.id RETURNING x.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(),'cli','team_country_correction','team',u.id,
  jsonb_build_object('policy','identity-review-closeout-2026-12-16','from_cc','XX','to_cc','CR',
    'evidence','a 19 érintett meccs a CR Primera Divisiónban van','old_row',o.old_row), now()
  FROM upd u JOIN old o ON o.id=u.id;
WITH old AS (
  SELECT x.id, to_jsonb(x) AS old_row FROM core.entity x
   WHERE x.id = '01a1fc04-db14-74b1-9234-cc70bea8bb3f'
     AND x.country_id IS DISTINCT FROM (SELECT id FROM core.country WHERE code='CR')
), upd AS (
  UPDATE core.entity x SET country_id=(SELECT id FROM core.country WHERE code='CR')
    FROM old o WHERE x.id=o.id RETURNING x.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(),'cli','entity_country_correction','entity',u.id,
  jsonb_build_object('policy','identity-review-closeout-2026-12-16','to_cc','CR',
    'evidence','Sporting San José (női), CR Primera División','old_row',o.old_row), now()
  FROM upd u JOIN old o ON o.id=u.id;

-- 4) a review-sorok lezárása
WITH d AS (
  SELECT r.id, t.target_id, t.note
    FROM target t JOIN identity.review_queue r ON r.id = t.review_id
   WHERE r.status = 'pending'
), upd AS (
  UPDATE identity.review_queue r
     SET status='approved', decided_by='cli', decided_at=now(),
         decision_note = coalesce(r.decision_note,'') || E'\n2026-12-16: ' || d.note
    FROM d WHERE r.id = d.id
  RETURNING r.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(),'cli','review_queue_decision','review_queue',u.id,
  jsonb_build_object('policy','identity-review-closeout-2026-12-16','decision','approved',
                     'target_entity', d.target_id, 'note', d.note), now()
  FROM upd u JOIN d ON d.id=u.id;
SELECT count(*) FILTER (WHERE status='pending') AS meg_pending,
       count(*) FILTER (WHERE status='approved') AS jovahagyott
  FROM identity.review_queue;
\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
