-- ============================================================================
-- corrections-2026-12-02-laliga2-uy-season-decision.sql
--
-- Cél: a 2026-12-02 merge B) lépésével Segunda División [UY]-ba átsorolt
-- 26 sor közül a 23 pre-augusztusi (kickoff < 2026-08-01) sor szezon-
-- hozzárendelésének véglegesítése.
--
-- DÖNTÉS: az eredeti szezon (LaLiga 2 2026/27, 01a1e933-6b8a-771b-ad14-028c852c8904)
-- megtartása. Indoklás:
--   1. A Segunda División UY-nak NINCS 2025/26-os szezonja (csak 2026/27:
--      01a1fb4c-cce7-714b-bfb7-a96af8e56bab, starts_on=NULL, ends_on=NULL).
--   2. A core.season sorok starts_on/ends_on értéke NULL → a szezon csak címke,
--      nem dátumtartomány. A "2026/27" címke a LaLiga 2 2026/27 szezonra
--      (2026-03-22 .. 2027-06-06) vonatkozik, ami fedő a pre-aug sorokra.
--   3. Új 2025/26-os szezon létrehozása spekulatív (nincs forrásadat róla),
--      és AGENTS.md szerint új entitást csak jóváhagyott szeletben szabad
--      létrehozni.
--   4. Cancelálás adatvesztéssel járna.
--
-- Alternatívák (nem választva):
--   A) Új UY 2025/26 szezon létrehozása + 23 sor átmozgatása — elutasítva,
--      mert nincs forrásadat a szezon létezéséről.
--   B) Cancelálás — elutasítva, adatvesztés.
--
-- Hatókör: NINCS adatmódosítás a core.match-en. Csak ops.audit_event írás
-- (döntés dokumentálása). A 23 sor season_id-ja változatlan marad.
--
-- Idempotens: ha már létezik audit_event 'laliga2_uy_season_decision' policy
-- 'laliga2-uy-season-decision-2026-12-02'-rel, no-op.
--
-- Jóváhagyás szükséges futtatás előtt (adatírás — audit).
-- ============================================================================

\set ON_ERROR_STOP on

BEGIN;

-- ---------- 0. Pre-check ----------
DO $$
DECLARE
    v_pre_aug int;
    v_post_aug int;
    v_already_decided int;
BEGIN
    SELECT count(*) INTO v_pre_aug
    FROM core.match m
    JOIN ops.audit_event a ON a.subject_id = m.id
    WHERE m.competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a'::uuid
      AND a.action = 'laliga2_uy_reclassify'
      AND a.detail->>'policy' = 'laliga2-uy-merge-2026-12-02'
      AND m.kickoff_at < '2026-08-01'::timestamptz
      AND m.season_id = '01a1e933-6b8a-771b-ad14-028c852c8904'::uuid;

    SELECT count(*) INTO v_post_aug
    FROM core.match m
    JOIN ops.audit_event a ON a.subject_id = m.id
    WHERE m.competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a'::uuid
      AND a.action = 'laliga2_uy_reclassify'
      AND a.detail->>'policy' = 'laliga2-uy-merge-2026-12-02'
      AND m.kickoff_at >= '2026-08-01'::timestamptz
      AND m.season_id = '01a1fb4c-cce7-714b-bfb7-a96af8e56bab'::uuid;

    SELECT count(*) INTO v_already_decided
    FROM ops.audit_event
    WHERE action = 'laliga2_uy_season_decision'
      AND detail->>'policy' = 'laliga2-uy-season-decision-2026-12-02';

    RAISE NOTICE 'PRE-CHECK: pre_aug (LaLiga 2 season) = %, post_aug (UY season) = %, already_decided = %',
        v_pre_aug, v_post_aug, v_already_decided;

    IF v_pre_aug <> 23 THEN
        RAISE EXCEPTION 'Elvárt 23 pre-aug sor LaLiga 2 szezonnal, talált: %', v_pre_aug;
    END IF;
    IF v_post_aug <> 3 THEN
        RAISE EXCEPTION 'Elvárt 3 post-aug sor UY szezonnal, talált: %', v_post_aug;
    END IF;
    IF v_already_decided > 0 THEN
        RAISE NOTICE 'Döntés már rögzítve (idempotens no-op).';
        RETURN;
    END IF;
END $$;

-- ---------- 1. Döntés auditálása (egy sor, summary) ----------
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'laliga2_uy_season_decision', 'match', NULL,
       jsonb_build_object(
           'reason', '23 pre-aug reclassified sor szezon-hozzárendelése: eredeti szezon (LaLiga 2 2026/27) megtartása',
           'policy', 'laliga2-uy-season-decision-2026-12-02',
           'decision', 'keep_original_season',
           'pre_aug_count', 23,
           'post_aug_count', 3,
           'pre_aug_season_id', '01a1e933-6b8a-771b-ad14-028c852c8904',
           'pre_aug_season_label', 'LaLiga 2 2026/27',
           'post_aug_season_id', '01a1fb4c-cce7-714b-bfb7-a96af8e56bab',
           'post_aug_season_label', 'Segunda UY 2026/27',
           'alternatives_rejected', jsonb_build_array(
               'create_uy_2025_26_season (nincs forrásadat)',
               'cancel (adatvesztés)'
           ),
           'note', 'Ha később létrejön a UY 2025/26 szezon, a 23 sor season_id-ját frissíteni kell'
       ), now()
WHERE NOT EXISTS (
    SELECT 1 FROM ops.audit_event
    WHERE action = 'laliga2_uy_season_decision'
      AND detail->>'policy' = 'laliga2-uy-season-decision-2026-12-02'
);

-- ---------- 2. Post-check ----------
DO $$
DECLARE
    v_pre_aug int;
    v_post_aug int;
    v_audit int;
BEGIN
    SELECT count(*) INTO v_pre_aug
    FROM core.match m
    JOIN ops.audit_event a ON a.subject_id = m.id
    WHERE m.competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a'::uuid
      AND a.action = 'laliga2_uy_reclassify'
      AND a.detail->>'policy' = 'laliga2-uy-merge-2026-12-02'
      AND m.kickoff_at < '2026-08-01'::timestamptz
      AND m.season_id = '01a1e933-6b8a-771b-ad14-028c852c8904'::uuid;

    SELECT count(*) INTO v_post_aug
    FROM core.match m
    JOIN ops.audit_event a ON a.subject_id = m.id
    WHERE m.competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a'::uuid
      AND a.action = 'laliga2_uy_reclassify'
      AND a.detail->>'policy' = 'laliga2-uy-merge-2026-12-02'
      AND m.kickoff_at >= '2026-08-01'::timestamptz
      AND m.season_id = '01a1fb4c-cce7-714b-bfb7-a96af8e56bab'::uuid;

    SELECT count(*) INTO v_audit
    FROM ops.audit_event
    WHERE action = 'laliga2_uy_season_decision'
      AND detail->>'policy' = 'laliga2-uy-season-decision-2026-12-02';

    RAISE NOTICE 'POST-CHECK: pre_aug = %, post_aug = %, audit_events = %', v_pre_aug, v_post_aug, v_audit;
    IF v_pre_aug <> 23 OR v_post_aug <> 3 THEN
        RAISE EXCEPTION 'Szezon-hozzárendelés ellenőrzés bukott: pre=%, post=%', v_pre_aug, v_post_aug;
    END IF;
    IF v_audit = 0 THEN
        RAISE EXCEPTION 'Audit esemény nem íródott';
    END IF;
END $$;

COMMIT;

-- ---------- Idempotencia ellenőrzés ----------
-- Második futás: pre-check already_decided > 0 → no-op (RETURN). 0 audit sor.
-- Ellenőrzés: SELECT count(*) FROM ops.audit_event
--   WHERE action='laliga2_uy_season_decision' AND detail->>'policy'='laliga2-uy-season-decision-2026-12-02';
-- Várható: 1 (az első futásból).

-- ---------- Visszaállítás ----------
-- A döntés visszavonásához:
-- DELETE FROM ops.audit_event WHERE action='laliga2_uy_season_decision' AND detail->>'policy'='laliga2-uy-season-decision-2026-12-02';
-- (Nincs core.match módosítás, ezért nincs más visszaállítandó.)