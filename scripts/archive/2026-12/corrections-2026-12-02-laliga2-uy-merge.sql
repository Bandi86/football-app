-- 2026-12-02 — LaLiga 2 [ES] -> Segunda División [UY] egyeztetés (merge + átsorolás).
--
-- Háttér: 52 LaLiga 2 [ES] sor UY klubokat hordozott rossz (argentin/portugál)
-- csapat-id-kkel. A csapat-id csere (2026-12-01) után 26 sor pontos duplikátuma
-- egy Segunda UY meccsnek (azonos két csapat, kickoff ±3 nap); a maradék 26 sor
-- nem duplikátum.
--
-- Ez a script:
--   A) a 26 pontos duplikátum LaLiga 2 sorát `canceled`-ra állítja, az eredményét
--      törli (RESULT_STATUS_INVARIANT), és audit eseményt ír (merge a UY sorba).
-- B) a maradék 26 sort átsorolja a Segunda UY versenybe.
--
-- Szezon-ellenőrzés (2026-12-02): a Segunda División UY-nak NINCS külön 2026-os
-- (naptári éves) szezonja. Csak egy szezon létezik:
--   01a1fb4c-cce7-714b-bfb7-a96af8e56bab  label='2026/27'  2026-08-01 .. 2026-11-14
-- (108 meccs a merge után). Ezért NEM bontjuk két cél-szezonra: a cél-szezon
-- egyetlen, a 2026/27 (01a1fb4c-cce7-714b-bfb7-a96af8e56bab).
--
-- A 23 pre-augusztusi átsorolt sor (kickoff 2026-03-22 .. 2026-07-25) ezért
-- NEM kap UY szezont (nincs fedő szezon), a season_id változatlan marad
-- (LaLiga 2 2026/27: 01a1e933-6b8a-771b-ad14-028c852c8904). A verseny
-- (competition_id) Segunda UY-ra vált, így a sor a UY versenyhez tartozik,
-- de a szezon a LaLiga 2 2026/27 fedő-szezon marad (inhomogén, de érvényes,
-- mert a LaLiga 2 2026/27 2026-03-22 .. 2027-06-06 tartományt fed).
-- A post-augusztusi (kickoff >= 2026-08-01) 3 sor a UY 2026/27 szezonba kerül.
-- Döntési pont: ha a UY 2025/26 szezon később létrejön, a 23 pre-aug sor
-- season_id-ját frissíteni kell (külön, auditált lépés).
--
-- Futtatás: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>
-- Idempotens: a duplikátum-detektálás a `status <> 'canceled'` szűrőn és a
-- verseny-id-n alapul; ismételt futás 0 sort érint.
-- Visszaállítás: lásd a fájl végén.

BEGIN;

-- Előfeltétel-ellenőrzés: pontosan 26 duplikátum-pár és 26 átsorolandó sor.
DO $$
DECLARE
    dup_cnt int;
    move_cnt int;
BEGIN
    SELECT count(*) INTO dup_cnt
    FROM core.match ll
    JOIN core.match uy ON abs(ll.kickoff_at::date - uy.kickoff_at::date) <= 3
       AND ((ll.home_team_id=uy.home_team_id AND ll.away_team_id=uy.away_team_id)
         OR (ll.home_team_id=uy.away_team_id AND ll.away_team_id=uy.home_team_id))
    WHERE ll.competition_id='01a1e933-6b89-75a4-8b82-66a3ab63cbbf'
      AND ll.status <> 'canceled'
      AND uy.competition_id='01a1fb4c-cce7-714b-bfb7-a969244b438a';

    SELECT count(*) INTO move_cnt
    FROM core.match ll
    WHERE ll.competition_id='01a1e933-6b89-75a4-8b82-66a3ab63cbbf'
      AND ll.status <> 'canceled'
      AND (ll.home_team_id IN ('01a1fa03-b3ec-71d0-8054-0b418d0370c9','01a208eb-4ee6-77be-abfa-2ac3f5106ffc','01a1fa03-b406-7206-a94c-aad2a04a2171')
        OR ll.away_team_id IN ('01a1fa03-b3ec-71d0-8054-0b418d0370c9','01a208eb-4ee6-77be-abfa-2ac3f5106ffc','01a1fa03-b406-7206-a94c-aad2a04a2171'))
      AND NOT EXISTS (
        SELECT 1 FROM core.match uy
        WHERE uy.competition_id='01a1fb4c-cce7-714b-bfb7-a969244b438a'
          AND abs(ll.kickoff_at::date - uy.kickoff_at::date) <= 3
          AND ((ll.home_team_id=uy.home_team_id AND ll.away_team_id=uy.away_team_id)
            OR (ll.home_team_id=uy.away_team_id AND ll.away_team_id=uy.home_team_id))
      );

    -- Idempotens: 0 = már alkalmazva, 26 = első futás. Egyéb érték hiba.
    IF dup_cnt NOT IN (0, 26) THEN
        RAISE EXCEPTION 'Elvárt 0 vagy 26 duplikátum-pár, talált: %', dup_cnt;
    END IF;
    IF move_cnt NOT IN (0, 26) THEN
        RAISE EXCEPTION 'Elvárt 0 vagy 26 átsorolandó sor, talált: %', move_cnt;
    END IF;
    -- Ha már alkalmazva (0/0), ne futtassuk újra a műveleteket.
    IF dup_cnt = 0 AND move_cnt = 0 THEN
        RAISE NOTICE 'Már alkalmazva (idempotens no-op).';
        RETURN;
    END IF;
END $$;

-- Ideiglenes duplikátum-lista (idempotens: a canceled sorok már nem szerepelnek).
CREATE TEMP TABLE _dup_pairs AS
SELECT ll.id AS ll_id, uy.id AS uy_id
FROM core.match ll
JOIN core.match uy ON abs(ll.kickoff_at::date - uy.kickoff_at::date) <= 3
   AND ((ll.home_team_id=uy.home_team_id AND ll.away_team_id=uy.away_team_id)
     OR (ll.home_team_id=uy.away_team_id AND ll.away_team_id=uy.home_team_id))
WHERE ll.competition_id='01a1e933-6b89-75a4-8b82-66a3ab63cbbf'
  AND ll.status <> 'canceled'
  AND uy.competition_id='01a1fb4c-cce7-714b-bfb7-a969244b438a';

-- A) Duplikátumok cancel + audit.
WITH canceled AS (
    UPDATE core.match m
       SET status = 'canceled', updated_at = now()
      FROM _dup_pairs d
     WHERE m.id = d.ll_id
       AND m.status <> 'canceled'
    RETURNING m.id
)
INSERT INTO ops.audit_event
    (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'laliga2_uy_duplicate_merge', 'match', c.id,
       jsonb_build_object(
           'reason', 'LaLiga 2 [ES] sor pontos duplikátuma egy Segunda UY meccsnek; a UY sor a kanonikus fixture',
           'policy', 'laliga2-uy-merge-2026-12-02',
           'winner_uy_match_id', (SELECT uy_id FROM _dup_pairs WHERE ll_id = c.id)
       ), now()
  FROM canceled c;

-- A) Az eredmény törlése a canceled sorokon (RESULT_STATUS_INVARIANT).
WITH cleared AS (
    DELETE FROM core.match_result r
     USING _dup_pairs d, core.match m
     WHERE r.match_id = d.ll_id
       AND m.id = d.ll_id
       AND m.status = 'canceled'
       AND (r.home_ft IS NOT NULL OR r.away_ft IS NOT NULL
            OR r.home_ht IS NOT NULL OR r.away_ht IS NOT NULL
            OR r.home_et IS NOT NULL OR r.away_et IS NOT NULL
            OR r.home_pens IS NOT NULL OR r.away_pens IS NOT NULL)
    RETURNING r.match_id, to_jsonb(r) AS old_row
)
INSERT INTO ops.audit_event
    (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'laliga2_uy_duplicate_result_clear', 'match', c.match_id,
       jsonb_build_object(
           'reason', 'Duplikátum-cancel után a törölt soron maradt eredmény (RESULT_STATUS_INVARIANT)',
           'policy', 'laliga2-uy-merge-2026-12-02',
           'old_result', c.old_row
       ), now()
  FROM cleared c;

-- B) A maradék 26 sor átsorolása Segunda UY-ba (post-Aug: UY szezon; pre-Aug: szezon változatlan).
WITH moved AS (
    UPDATE core.match m
       SET competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a'::uuid,
           season_id = CASE
               WHEN m.kickoff_at >= '2026-08-01'::timestamptz
                   THEN '01a1fb4c-cce7-714b-bfb7-a96af8e56bab'::uuid
               ELSE m.season_id
           END,
           updated_at = now()
      FROM (
        SELECT ll.id AS ll_id
        FROM core.match ll
        WHERE ll.competition_id='01a1e933-6b89-75a4-8b82-66a3ab63cbbf'
          AND ll.status <> 'canceled'
          AND (ll.home_team_id IN ('01a1fa03-b3ec-71d0-8054-0b418d0370c9','01a208eb-4ee6-77be-abfa-2ac3f5106ffc','01a1fa03-b406-7206-a94c-aad2a04a2171')
            OR ll.away_team_id IN ('01a1fa03-b3ec-71d0-8054-0b418d0370c9','01a208eb-4ee6-77be-abfa-2ac3f5106ffc','01a1fa03-b406-7206-a94c-aad2a04a2171'))
          AND NOT EXISTS (
            SELECT 1 FROM core.match uy
            WHERE uy.competition_id='01a1fb4c-cce7-714b-bfb7-a969244b438a'
              AND abs(ll.kickoff_at::date - uy.kickoff_at::date) <= 3
              AND ((ll.home_team_id=uy.home_team_id AND ll.away_team_id=uy.away_team_id)
                OR (ll.home_team_id=uy.away_team_id AND ll.away_team_id=uy.home_team_id))
          )
      ) x
     WHERE m.id = x.ll_id
    RETURNING m.id, m.kickoff_at
)
INSERT INTO ops.audit_event
    (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'laliga2_uy_reclassify', 'match', mv.id,
       jsonb_build_object(
           'reason', 'LaLiga 2 [ES] sor UY klubokat hordozott; átsorolás Segunda División [UY]-ba',
           'policy', 'laliga2-uy-merge-2026-12-02',
           'season_note', CASE WHEN mv.kickoff_at >= '2026-08-01'::timestamptz
                               THEN 'uy_2026_27' ELSE 'kept_original_season_no_uy_cover' END
       ), now()
  FROM moved mv;

DROP TABLE _dup_pairs;

COMMIT;

-- Visszaállítás (kommentből futtatható, maga is idempotens):
--
-- BEGIN;
-- -- 1) Az átsorolt sorok visszahelyezése LaLiga 2-be (szezon visszaállítás nélkül:
-- --    az eredeti season_id az audit-ban nem tárolódott; a dev-ben a LaLiga 2
-- --    2026/27 season a fedő. Kézi pontosítás szükséges, ha a szezon számít.)
-- UPDATE core.match m
--    SET competition_id = '01a1e933-6b89-75a4-8b82-66a3ab63cbbf'::uuid,
--        updated_at = now()
--   FROM ops.audit_event a
--  WHERE a.action = 'laliga2_uy_reclassify'
--    AND a.detail->>'policy' = 'laliga2-uy-merge-2026-12-02'
--    AND m.id = a.subject_id;
-- -- 2) A canceled duplikátumok visszaállítása + eredmény visszaállítása.
-- UPDATE core.match m
--    SET status = 'finished', updated_at = now()
--   FROM ops.audit_event a
--  WHERE a.action = 'laliga2_uy_duplicate_merge'
--    AND a.detail->>'policy' = 'laliga2-uy-merge-2026-12-02'
--    AND m.id = a.subject_id
--    AND m.status = 'canceled';
-- INSERT INTO core.match_result
--        (match_id, home_ft, away_ft, home_ht, away_ht, home_et, away_et,
--         home_pens, away_pens, winner_method, validity, decided_at, reason, decided_by)
-- SELECT a.subject_id, r.home_ft, r.away_ft, r.home_ht, r.away_ht, r.home_et, r.away_et,
--        r.home_pens, r.away_pens, r.winner_method, r.validity, r.decided_at, r.reason, r.decided_by
--   FROM ops.audit_event a,
--        jsonb_populate_record(NULL::core.match_result, a.detail->'old_result') r
--  WHERE a.action = 'laliga2_uy_duplicate_result_clear'
--    AND a.detail->>'policy' = 'laliga2-uy-merge-2026-12-02'
--    AND NOT EXISTS (SELECT 1 FROM core.match_result mr WHERE mr.match_id = a.subject_id);
-- COMMIT;