-- 2026-12-07 — Két `canceled + eredmény` sor rendezése (RESULT_STATUS_INVARIANT).
--
-- PROBLÉMA
-- 1) Singapore W – Bangladesh Women (01a2305b-…): S229 leállította vesztesként,
--    majd ugyanaznap a S37e dedupe BELE olvasztotta a győztest. A sor canceled +
--    duplicate_placeholder maradt, de eredményt (1-5) és két aktív forrás-refet
--    hordoz. Nincs másik sora a fixture-nek → ez a kanonikus sor; helyre kell
--    állítani. Gyökér-javítás: merge_duplicate mostantól helyreállítja a leállított
--    placeholder túlélőt.
-- 2) Čelik Zenica – BSK Banja Luka (01a21bb3-…): leállított placeholder maradt
--    eredménnyel (a forrás-eredmény másik, 11-28-i sora 01a1fc05-948b… már
--    `finished 1-0`). A két sor kickoffja 23 órával tér el, ezért NEM vonjuk össze
--    őket (külön döntés); a placeholderen maradt eredményt töröljük, az S229
--    mintájára (a korábbi `duplicate_fixture_result_clear` audit folytatása).
--
-- HATÓKÖR
--   core.match.status/duplicate_placeholder (1 sor) + core.match_result (1 sor
--   törlése) + ops.audit_event. Semmi más.
--
-- IDEMPOTENCIA
-- Mindkét ág a javítás előtti állapotra illeszkedik; ismételt futás nem ír.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/corrections-2026-12-07-withheld-canceled-rows.sql
-- Utána: footballctl reverify --from 2026-11-27 --to 2026-12-01.
--
-- VISSZAÁLLÁS
-- A fájl végén kommentelt blokk az audit old_row / old_result mezőiből állítja vissza.

\set ON_ERROR_STOP on

BEGIN;

-- 1) A merge-hub túlélő helyreállítása (a valódi két forrás eredménye marad).
-- FIGYELEM: a `fixed` ág kötelezően a `before`-ra joinol. Ha literál WHERE-t
-- használna, a Postgres 2026-12-07-én mért viselkedése szerint az audit-INSERT
-- 0 sort kapott, miközben az UPDATE megtörtént (a hiányzó auditot külön pótoltuk).
WITH before AS (
    SELECT m.id, to_jsonb(m) AS old_row
      FROM core.match m
     WHERE m.id = '01a2305b-4939-731e-9b4f-9e96e50e3585'
       AND m.status = 'canceled' AND m.duplicate_placeholder
       FOR UPDATE
),
fixed AS (
    UPDATE core.match m
       SET status = 'finished', duplicate_placeholder = false, updated_at = now()
      FROM before b
     WHERE m.id = b.id
    RETURNING m.id
)
INSERT INTO ops.audit_event
    (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_status_correction', 'match', f.id,
       jsonb_build_object(
           'reason', 'a dedupe-hub túlélője maradt canceled + placeholder, de hordozza az eredményt és a forrás-refeket',
           'policy', 'merged-hub-reactivation-1.0',
           'from', jsonb_build_object('status', b.old_row->>'status',
                                      'duplicate_placeholder', b.old_row->>'duplicate_placeholder'),
           'to', jsonb_build_object('status', 'finished', 'duplicate_placeholder', 'false'),
           'old_row', b.old_row),
       now()
  FROM fixed f CROSS JOIN before b;

-- 2) A leállított placeholderen maradt eredmény törlése.
WITH before AS (
    SELECT r.match_id, to_jsonb(r) AS old_result
      FROM core.match_result r
     WHERE r.match_id = '01a21bb3-cc53-705d-90aa-ec4dc3a2f82e'
       FOR UPDATE
),
gone AS (
    DELETE FROM core.match_result r
     USING before b
     WHERE r.match_id = b.match_id
    RETURNING r.match_id
)
INSERT INTO ops.audit_event
    (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'duplicate_fixture_result_clear', 'match', g.match_id,
       jsonb_build_object(
           'policy', 'S229-result-clear',
           'reason', 'S229 duplikátum-törlés után a leállított soron maradt eredmény (RESULT_STATUS_INVARIANT)',
           'winner_id', '01a1fc05-948b-77cb-95b7-6a2d32578391',
           'old_result', b.old_result),
       now()
  FROM gone g CROSS JOIN before b;

-- Ellenőrzés: mindkét sor rendezett.
SELECT m.id, m.status, m.duplicate_placeholder,
       (SELECT home_ft || '-' || away_ft FROM core.match_result r WHERE r.match_id = m.id) AS res
  FROM core.match m
 WHERE m.id IN ('01a2305b-4939-731e-9b4f-9e96e50e3585',
                '01a21bb3-cc53-705d-90aa-ec4dc3a2f82e')
 ORDER BY m.id;

COMMIT;

-- VISSZAÁLLÁS (komment, kézzel futtatandó):
-- BEGIN;
-- UPDATE core.match m
--    SET status = a.detail->'old_row'->>'status',
--        duplicate_placeholder = (a.detail->'old_row'->>'duplicate_placeholder')::boolean,
--        updated_at = now()
--   FROM ops.audit_event a
--  WHERE a.action = 'match_status_correction'
--    AND a.detail->>'policy' = 'merged-hub-reactivation-1.0'
--    AND a.subject_id = m.id;
-- INSERT INTO core.match_result (match_id, home_ft, away_ft, home_ht, away_ht)
-- SELECT a.subject_id,
--        (a.detail->'old_result'->>'home_ft')::smallint,
--        (a.detail->'old_result'->>'away_ft')::smallint,
--        (a.detail->'old_result'->>'home_ht')::smallint,
--        (a.detail->'old_result'->>'away_ht')::smallint
--   FROM ops.audit_event a
--  WHERE a.action = 'duplicate_fixture_result_clear'
--    AND a.detail->>'policy' = 'S229-result-clear'
--    AND a.detail->'old_result' IS NOT NULL
--  ON CONFLICT (match_id) DO NOTHING;
-- COMMIT;
