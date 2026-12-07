-- ============================================================================
-- corrections-2026-12-02-laliga2-uy-cancel-reclassified.sql
--
-- Cél: a 2026-12-02 merge B) lépésével Segunda División [UY]-ba átsorolt
-- 26 sor "Option A" szerinti cancelálása: status='canceled' + eredmény törlés
-- (RESULT_STATUS_INVARIANT) + audit (old_row snapshot).
--
-- Háttér: a 26 sor eredetileg LaLiga 2 [ES]-ben volt, UY klubokat hordozott
-- rossz (AR/PT) csapat-id-kkel. A merge B) átsorolta őket Segunda UY-ba.
-- Ez a script visszavonja a B) lépést: cancel + eredmény törlés.
-- A 26 már canceled duplikátum (merge A) nem érintett (más audit action).
--
-- Hatókör: Segunda UY sorok, amelyeknek van 'laliga2_uy_reclassify' audit
-- eseménye policy='laliga2-uy-merge-2026-12-02'-rel, és status <> 'canceled'.
--
-- Idempotens: második futás 0 sort érint (status már 'canceled').
-- Tranzakciós: egyetlen BEGIN/COMMIT, hiba esetén ROLLBACK.
-- FOR UPDATE: a sorok zárolása a versenyhelyzet elkerülésére.
-- Auditált: minden cancelált sorhoz ops.audit_event 'laliga2_uy_reclassified_cancel'
--   sor az eredeti match + result snapshot-tal.
--
-- Várható hatás a gate-állapotokra: NINCS változás a publish_gate állapotokban.
-- A meglévő canceled meccsek (27 sor) gate-állapota is változatlan maradt
-- (provisional_publish 315, verified_publish 628, withheld 4), tehát a cancel
-- nem módosítja a publish_gate.state-et. A 26 sor gate-állapota a script után
-- is provisional_publish (24) + verified_publish (2) marad.
-- Érintett: core.match.status (finished→canceled) + core.match_result (törlés).
--
-- Jóváhagyás szükséges futtatás előtt (adatírás). DRY-RUN: a script NEM futtatva.
-- ============================================================================

\set ON_ERROR_STOP on

BEGIN;

-- ---------- 0. Pre-check (idempotens: 26 vagy 0) ----------
DO $$
DECLARE
    v_to_cancel int;
    v_already int;
BEGIN
    SELECT count(*) INTO v_to_cancel
    FROM core.match m
    JOIN ops.audit_event a ON a.subject_id = m.id
    WHERE m.competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a'::uuid
      AND a.action = 'laliga2_uy_reclassify'
      AND a.detail->>'policy' = 'laliga2-uy-merge-2026-12-02'
      AND m.status <> 'canceled';

    SELECT count(*) INTO v_already
    FROM core.match m
    JOIN ops.audit_event a ON a.subject_id = m.id
    WHERE m.competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a'::uuid
      AND a.action = 'laliga2_uy_reclassify'
      AND a.detail->>'policy' = 'laliga2-uy-merge-2026-12-02'
      AND m.status = 'canceled';

    RAISE NOTICE 'PRE-CHECK: to_cancel = %, already_canceled = %', v_to_cancel, v_already;

    IF v_to_cancel NOT IN (0, 26) THEN
        RAISE EXCEPTION 'Elvárt 0 vagy 26 cancelálandó sor, talált: %', v_to_cancel;
    END IF;
    IF v_to_cancel = 0 THEN
        RAISE NOTICE 'Már cancelálva (idempotens no-op).';
        RETURN;
    END IF;
END $$;

-- ---------- 1. Ideiglenes lista (FOR UPDATE zárolással) ----------
CREATE TEMP TABLE _cancel_targets AS
SELECT m.id AS match_id, m.kickoff_at, m.home_team_id, m.away_team_id,
       m.status AS old_status, m.competition_id, m.season_id
FROM core.match m
JOIN ops.audit_event a ON a.subject_id = m.id
WHERE m.competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a'::uuid
  AND a.action = 'laliga2_uy_reclassify'
  AND a.detail->>'policy' = 'laliga2-uy-merge-2026-12-02'
  AND m.status <> 'canceled'
FOR UPDATE OF m;

-- ---------- 2. Eredmény-snapshot audit (cancel előtt, old_row) ----------
WITH snap AS (
    SELECT r.match_id, to_jsonb(r) AS old_result
    FROM core.match_result r
    JOIN _cancel_targets t ON t.match_id = r.match_id
    WHERE r.home_ft IS NOT NULL OR r.away_ft IS NOT NULL
       OR r.home_ht IS NOT NULL OR r.away_ht IS NOT NULL
       OR r.home_et IS NOT NULL OR r.away_et IS NOT NULL
       OR r.home_pens IS NOT NULL OR r.away_pens IS NOT NULL
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'laliga2_uy_reclassified_result_clear', 'match', s.match_id,
       jsonb_build_object(
           'reason', 'Option A cancel: reclassified Segunda UY sor eredményének törlése (RESULT_STATUS_INVARIANT)',
           'policy', 'laliga2-uy-cancel-reclassified-2026-12-02',
           'old_result', s.old_result,
           'old_status', (SELECT old_status FROM _cancel_targets WHERE match_id = s.match_id)
       ), now()
FROM snap s;

-- ---------- 3. Eredmény törlés ----------
DELETE FROM core.match_result r
USING _cancel_targets t
WHERE r.match_id = t.match_id
  AND (r.home_ft IS NOT NULL OR r.away_ft IS NOT NULL
       OR r.home_ht IS NOT NULL OR r.away_ht IS NOT NULL
       OR r.home_et IS NOT NULL OR r.away_et IS NOT NULL
       OR r.home_pens IS NOT NULL OR r.away_pens IS NOT NULL);

-- ---------- 4. Cancel (status='canceled') ----------
WITH canceled AS (
    UPDATE core.match m
       SET status = 'canceled', updated_at = now()
      FROM _cancel_targets t
     WHERE m.id = t.match_id
       AND m.status <> 'canceled'
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'laliga2_uy_reclassified_cancel', 'match', c.id,
       jsonb_build_object(
           'reason', 'Option A: LaLiga 2 [ES] sor (UY klubok, rossz csapat-id) cancelálása a Segunda UY-ban a merge B) visszavonásaként',
           'policy', 'laliga2-uy-cancel-reclassified-2026-12-02',
           'old_status', (SELECT old_status FROM _cancel_targets WHERE match_id = c.id),
           'kickoff_at', (SELECT kickoff_at FROM _cancel_targets WHERE match_id = c.id),
           'home_team_id', (SELECT home_team_id FROM _cancel_targets WHERE match_id = c.id),
           'away_team_id', (SELECT away_team_id FROM _cancel_targets WHERE match_id = c.id)
       ), now()
  FROM canceled c;

-- ---------- 5. Post-check ----------
DO $$
DECLARE
    v_remaining int;
    v_canceled int;
BEGIN
    SELECT count(*) INTO v_remaining
    FROM core.match m
    JOIN ops.audit_event a ON a.subject_id = m.id
    WHERE m.competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a'::uuid
      AND a.action = 'laliga2_uy_reclassify'
      AND a.detail->>'policy' = 'laliga2-uy-merge-2026-12-02'
      AND m.status <> 'canceled';

    SELECT count(*) INTO v_canceled
    FROM core.match m
    JOIN ops.audit_event a ON a.subject_id = m.id
    WHERE m.competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a'::uuid
      AND a.action = 'laliga2_uy_reclassify'
      AND a.detail->>'policy' = 'laliga2-uy-merge-2026-12-02'
      AND m.status = 'canceled';

    RAISE NOTICE 'POST-CHECK: remaining (non-canceled) = %, canceled = %', v_remaining, v_canceled;
    IF v_remaining <> 0 THEN
        RAISE EXCEPTION 'Cancelálatlan reclassified sor maradt: %', v_remaining;
    END IF;
END $$;

DROP TABLE _cancel_targets;

COMMIT;

-- ---------- Idempotencia ellenőrzés ----------
-- Második futás: pre-check to_cancel=0 → no-op (RETURN). 0 sor érintve.
-- Ellenőrzés: SELECT count(*) FROM core.match m JOIN ops.audit_event a ON a.subject_id=m.id
--   WHERE m.competition_id='01a1fb4c-cce7-714b-bfb7-a969244b438a'::uuid
--     AND a.action='laliga2_uy_reclassify' AND a.detail->>'policy'='laliga2-uy-merge-2026-12-02'
--     AND m.status<>'canceled';  -- várható: 0

-- ============================================================================
-- VISSZAÁLLÍTÁS (kommentből futtatható, maga is idempotens):
-- ============================================================================
-- BEGIN;
-- -- 1) A cancelált sorok visszaállítása finished státuszra.
-- UPDATE core.match m
--    SET status = 'finished', updated_at = now()
--   FROM ops.audit_event a
--  WHERE a.action = 'laliga2_uy_reclassified_cancel'
--    AND a.detail->>'policy' = 'laliga2-uy-cancel-reclassified-2026-12-02'
--    AND m.id = a.subject_id
--    AND m.status = 'canceled';
-- -- 2) Az eredmény visszaállítása az audit snapshotból.
-- INSERT INTO core.match_result
--        (match_id, home_ft, away_ft, home_ht, away_ht, home_et, away_et,
--         home_pens, away_pens, winner_method, validity, decided_at, reason, decided_by)
-- SELECT a.subject_id, r.home_ft, r.away_ft, r.home_ht, r.away_ht, r.home_et, r.away_et,
--        r.home_pens, r.away_pens, r.winner_method, r.validity, r.decided_at, r.reason, r.decided_by
--   FROM ops.audit_event a,
--        jsonb_populate_record(NULL::core.match_result, a.detail->'old_result') r
--  WHERE a.action = 'laliga2_uy_reclassified_result_clear'
--    AND a.detail->>'policy' = 'laliga2-uy-cancel-reclassified-2026-12-02'
--    AND NOT EXISTS (SELECT 1 FROM core.match_result mr WHERE mr.match_id = a.subject_id);
-- COMMIT;