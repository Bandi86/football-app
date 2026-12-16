-- ============================================================================
-- corrections-2026-12-02-orphaned-material-conflicts.sql
--
-- Cél: azoknak az unresolved material konfliktusoknak az auditált lezárása,
-- amelyek subject meccse már nem létezik (árva sorok: dedupe-merge vagy
-- törlés miatt eltűnt kanonikus meccs). Ezek a konfliktusok nem oldhatók
-- fel winner-observationnel (nincs élő subject), ezért manual resolve
-- 'subject meccs már nem létezik' indokkal.
--
-- Hatókör: fact.conflict WHERE severity='material' AND status='unresolved'
--           AND subject_kind='match' AND subject_id NOT IN (SELECT id FROM core.match)
--
-- Előzetes mérés (2026-12-02): 553 sor (550 'match' field + 3 'result' field).
-- Az 551/553 dedupe-merge áldozat (ops.dedupe_archive.duplicate_id).
--
-- Idempotens: második futás 0 sort érint (status már 'resolved_manual').
-- Tranzakciós: egyetlen BEGIN/COMMIT, hiba esetén ROLLBACK.
-- Auditált: minden lezárt sorhoz ops.audit_event 'conflict_resolve_orphaned' sor.
--
-- Várható hatás a gate-állapotokra: NINCS változás.
--   - Az árva konfliktusok subject meccse nem létezik → nincs ops.publish_gate
--     sor hozzájuk (FK), így a withheld/provisional/verified számok nem
--     változnak. Jelenlegi withheld = 4 (élő meccsek), érintetlen marad.
--   - Csak a fact.conflict unresolved számláló csökken 553 → 0 (árva bucket).
--
-- Jóváhagyás szükséges futtatás előtt (adatírás).
-- ============================================================================

\set ON_ERROR_STOP on

BEGIN;

-- ---------- 0. Pre-check (előzetes állapot) ----------
DO $$
DECLARE
    v_orphaned bigint;
    v_total_unresolved bigint;
BEGIN
    SELECT count(*) INTO v_orphaned
      FROM fact.conflict c
      LEFT JOIN core.match m ON m.id = c.subject_id
     WHERE c.severity = 'material' AND c.status = 'unresolved'
       AND c.subject_kind = 'match' AND m.id IS NULL;
    SELECT count(*) INTO v_total_unresolved
      FROM fact.conflict
     WHERE severity = 'material' AND status = 'unresolved';
    RAISE NOTICE 'PRE-CHECK: orphaned material conflicts = %, total unresolved material = %',
        v_orphaned, v_total_unresolved;
    IF v_orphaned = 0 THEN
        RAISE NOTICE 'Nincs lezárandó árva konfliktus — no-op.';
    END IF;
END $$;

-- ---------- 1. Audit események (egy sor konfliktusonként) ----------
-- Csak azokhoz a konfliktusokhoz írunk auditot, amelyek most kerülnek lezárásra.
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT
    gen_random_uuid(),
    'script',
    'conflict_resolve_orphaned',
    'match',
    c.subject_id,
    jsonb_build_object(
        'field_key', c.field_key,
        'severity', c.severity,
        'reason', 'subject meccs már nem létezik (árva konfliktus, dedupe-merge/törlés)',
        'policy', 'orphaned-material-conflict-cleanup-1.0',
        'resolved_at', now()
    )
FROM fact.conflict c
LEFT JOIN core.match m ON m.id = c.subject_id
WHERE c.severity = 'material' AND c.status = 'unresolved'
  AND c.subject_kind = 'match' AND m.id IS NULL;

-- ---------- 2. Lezárás ----------
UPDATE fact.conflict
   SET status = 'resolved_manual',
       winner_observation_id = NULL,
       resolved_at = now(),
       resolution_reason = 'subject meccs már nem létezik (árva konfliktus, dedupe-merge/törlés)'
 WHERE severity = 'material' AND status = 'unresolved'
   AND subject_kind = 'match'
   AND subject_id NOT IN (SELECT id FROM core.match);

-- ---------- 3. Post-check ----------
DO $$
DECLARE
    v_remaining_orphaned bigint;
    v_total_unresolved bigint;
    v_withheld bigint;
BEGIN
    SELECT count(*) INTO v_remaining_orphaned
      FROM fact.conflict c
      LEFT JOIN core.match m ON m.id = c.subject_id
     WHERE c.severity = 'material' AND c.status = 'unresolved'
       AND c.subject_kind = 'match' AND m.id IS NULL;
    SELECT count(*) INTO v_total_unresolved
      FROM fact.conflict
     WHERE severity = 'material' AND status = 'unresolved';
    SELECT count(*) INTO v_withheld
      FROM ops.publish_gate WHERE state = 'withheld';
    RAISE NOTICE 'POST-CHECK: remaining orphaned = %, total unresolved material = %, withheld gates = %',
        v_remaining_orphaned, v_total_unresolved, v_withheld;
    IF v_remaining_orphaned <> 0 THEN
        RAISE EXCEPTION 'Lezáratlan árva konfliktus maradt: %', v_remaining_orphaned;
    END IF;
END $$;

COMMIT;

-- ---------- 4. Idempotencia ellenőrzés (második futás no-op) ----------
-- Várt: 0 sor frissítve, 0 audit sor beszúrva.
-- Futtatás után ellenőrizd: SELECT count(*) FROM fact.conflict WHERE severity='material' AND status='unresolved' AND subject_kind='match' AND subject_id NOT IN (SELECT id FROM core.match);  -- 0