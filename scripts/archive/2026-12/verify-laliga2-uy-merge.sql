-- 2026-12-02 — LaLiga 2 [ES] -> Segunda UY merge ellenőrzés.
-- Futtatás: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>
-- Minden ASSERT 0 sort ad vissza; ha nem, hibával áll meg.

DO $$
DECLARE
    remaining_ll int;
    canceled_dup int;
    moved int;
    audit_merge int;
    audit_move int;
BEGIN
    -- 1) Nem maradt LaLiga 2 sor UY csapat-id-val (sem aktív, sem canceled kivételével).
    SELECT count(*) INTO remaining_ll
    FROM core.match
    WHERE competition_id='01a1e933-6b89-75a4-8b82-66a3ab63cbbf'
      AND status <> 'canceled'
      AND (home_team_id IN ('01a1fa03-b3ec-71d0-8054-0b418d0370c9','01a208eb-4ee6-77be-abfa-2ac3f5106ffc','01a1fa03-b406-7206-a94c-aad2a04a2171')
        OR away_team_id IN ('01a1fa03-b3ec-71d0-8054-0b418d0370c9','01a208eb-4ee6-77be-abfa-2ac3f5106ffc','01a1fa03-b406-7206-a94c-aad2a04a2171'));
    IF remaining_ll <> 0 THEN
        RAISE EXCEPTION 'Maradt % aktív LaLiga 2 sor UY csapat-id-val', remaining_ll;
    END IF;

    -- 2) 26 canceled duplikátum.
    SELECT count(*) INTO canceled_dup
    FROM core.match
    WHERE competition_id='01a1e933-6b89-75a4-8b82-66a3ab63cbbf'
      AND status='canceled'
      AND (home_team_id IN ('01a1fa03-b3ec-71d0-8054-0b418d0370c9','01a208eb-4ee6-77be-abfa-2ac3f5106ffc','01a1fa03-b406-7206-a94c-aad2a04a2171')
        OR away_team_id IN ('01a1fa03-b3ec-71d0-8054-0b418d0370c9','01a208eb-4ee6-77be-abfa-2ac3f5106ffc','01a1fa03-b406-7206-a94c-aad2a04a2171'));
    IF canceled_dup <> 26 THEN
        RAISE EXCEPTION 'Elvárt 26 canceled duplikátum, talált: %', canceled_dup;
    END IF;

    -- 3) 26 átsorolt sor Segunda UY-ban.
    SELECT count(*) INTO moved
    FROM ops.audit_event
    WHERE action='laliga2_uy_reclassify'
      AND detail->>'policy'='laliga2-uy-merge-2026-12-02';
    IF moved <> 26 THEN
        RAISE EXCEPTION 'Elvárt 26 átsorolás-audit, talált: %', moved;
    END IF;

    -- 4) 26 merge-audit.
    SELECT count(*) INTO audit_merge
    FROM ops.audit_event
    WHERE action='laliga2_uy_duplicate_merge'
      AND detail->>'policy'='laliga2-uy-merge-2026-12-02';
    IF audit_merge <> 26 THEN
        RAISE EXCEPTION 'Elvárt 26 merge-audit, talált: %', audit_merge;
    END IF;

    -- 5) A canceled sorokon nincs eredmény (RESULT_STATUS_INVARIANT).
    IF EXISTS (
        SELECT 1 FROM core.match m
        JOIN core.match_result r ON r.match_id=m.id
        WHERE m.status='canceled'
          AND m.competition_id='01a1e933-6b89-75a4-8b82-66a3ab63cbbf'
          AND (r.home_ft IS NOT NULL OR r.away_ft IS NOT NULL)
    ) THEN
        RAISE EXCEPTION 'Canceled LaLiga 2 soron maradt eredmény';
    END IF;

    RAISE NOTICE 'VERIFY OK: 26 canceled + 26 moved, 0 leftover active, results cleared';
END $$;