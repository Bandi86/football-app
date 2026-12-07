-- 2026-12-01 — RESULT_STATUS_INVARIANT: törölt duplikátumokon maradt eredmény.
--
-- A S229 `duplicate_fixture_cancel` a vesztes sort `canceled`-ra állítja, de a
-- `core.match_result` sorát nem törli, ezért a RESULT_STATUS_INVARIANT blokkolja.
-- A nyertes fixture `finished`, és ugyanazt az eredményt hordozza — a vesztes
-- soron az eredmény felesleg.
-- Kivétel a két argentin sor: ott a S229 győztes későbbi `match_dedupe_merge`
-- miatt megszűnt, a sor maradt a kanonikus fixture, ezért a `canceled` státusz
-- elavult, nem az eredmény.
--
-- Futtatás: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>
-- Idempotens: minden művelet a régi állapotra illeszkedik (canceled + gólérték,
-- illetve canceled + teljes FT), így ismételt futás nem ír.
-- Visszaállítás: a törölt sor teljes másolata az audit `old_result` mezőjében
-- van; a lenti blokk maga is idempotens, és a megszűnt meccseket kihagyja.

BEGIN;

-- A) A törölt duplikátumokon maradt eredmény törlése.
WITH targets(id) AS (
    VALUES
        ('01a1f834-8063-74fc-92a9-265b37531070'::uuid),
        ('01a1f834-8065-77d7-868e-fe908217b7e7'::uuid),
        ('01a1f834-8068-772e-935a-04bf94f48baa'::uuid),
        ('01a1f834-8068-772e-935a-04c0df0a5938'::uuid),
        ('01a1f834-8079-7130-9452-761868650d6c'::uuid),
        ('01a20d7f-6333-7356-a8b4-1ee047e9ec64'::uuid),
        ('01a20da3-8e83-7758-8eae-fe5fe5758220'::uuid),
        ('01a20dc5-5800-73ac-bf92-924d6cc9097e'::uuid),
        ('01a20dda-95c5-761c-bfe0-85da34518887'::uuid),
        ('01a2121e-6193-76ae-98dd-8242c97d0fa5'::uuid),
        ('01a2121e-9a52-704d-8d2c-48826bd967cd'::uuid),
        ('01a2123a-6a00-76be-a431-c416a5f4b3ea'::uuid),
        ('01a21243-5850-75a0-abe8-9c347a1e3779'::uuid),
        ('01a21258-9f11-7682-8678-fe4499d5d3a1'::uuid),
        ('01a2125b-4f36-72b9-a56c-b70ef92348c9'::uuid),
        ('01a21bb3-cc53-705d-90aa-ec4dc3a2f82e'::uuid),
        ('01a2233a-ce44-73e2-a46f-8da93a7dcc9a'::uuid),
        ('01a22639-8356-731d-90dd-290f0e7d1323'::uuid),
        ('01a22639-835b-758d-a88e-4daff16ee9e7'::uuid),
        ('01a22639-835e-7194-a0d8-8a2f06f95369'::uuid)
), deleted AS (
    DELETE FROM core.match_result r
     USING targets t, core.match m
     WHERE r.match_id = t.id
       AND m.id = t.id
       AND m.status = 'canceled'
       AND (r.home_ft IS NOT NULL OR r.away_ft IS NOT NULL
            OR r.home_ht IS NOT NULL OR r.away_ht IS NOT NULL
            OR r.home_et IS NOT NULL OR r.away_et IS NOT NULL
            OR r.home_pens IS NOT NULL OR r.away_pens IS NOT NULL)
    RETURNING r.match_id, to_jsonb(r) AS old_row
)
INSERT INTO ops.audit_event
    (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'duplicate_fixture_result_clear', 'match', d.match_id,
       jsonb_build_object(
           'reason', 'S229 duplikátum-törlés után a törölt soron maradt eredmény (RESULT_STATUS_INVARIANT)',
           'policy', 'S229-result-clear',
           'old_result', d.old_row
       ), now()
  FROM deleted d;

-- B) A két argentin sor: a S229 győztes később ebbe a sorba merge-elt, ezért a
--    `canceled` státusz elavult; az eredmény marad.
WITH targets(id) AS (
    VALUES
        ('01a220da-12f4-71e8-aad0-008c7e2d2dad'::uuid),
        ('01a220da-12f9-73d4-a80c-41f489e3679a'::uuid)
), restored AS (
    UPDATE core.match m
       SET status = 'finished', updated_at = now()
      FROM targets t
     WHERE m.id = t.id
       AND m.status = 'canceled'
       AND EXISTS (
           SELECT 1 FROM core.match_result r
            WHERE r.match_id = m.id
              AND r.home_ft IS NOT NULL AND r.away_ft IS NOT NULL
       )
    RETURNING m.id
)
INSERT INTO ops.audit_event
    (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'external_source_correction', 'match', u.id,
       jsonb_build_object(
           'reason', 'S229 győztes későbbi merge miatt megszűnt; a túlélő sor a kanonikus fixture, a forrás státusza finished',
           'policy', 'S229-result-clear'
       ), now()
  FROM restored u;

COMMIT;

-- Visszaállítás (kommentből futtatható, maga is idempotens):
--
-- BEGIN;
-- INSERT INTO core.match_result
--        (match_id, home_ft, away_ft, home_ht, away_ht, home_et, away_et,
--         home_pens, away_pens, winner_method, validity, decided_at, reason, decided_by)
-- SELECT a.subject_id, r.home_ft, r.away_ft, r.home_ht, r.away_ht, r.home_et, r.away_et,
--        r.home_pens, r.away_pens, r.winner_method, r.validity, r.decided_at, r.reason, r.decided_by
--   FROM ops.audit_event a,
--        jsonb_populate_record(NULL::core.match_result, a.detail->'old_result') r
--  WHERE a.action = 'duplicate_fixture_result_clear'
--    AND a.detail->>'policy' = 'S229-result-clear'
--    AND EXISTS (SELECT 1 FROM core.match m WHERE m.id = a.subject_id)
-- ON CONFLICT (match_id) DO NOTHING;
-- UPDATE core.match m
--    SET status = 'canceled', updated_at = now()
--   FROM ops.audit_event a
--  WHERE a.action = 'external_source_correction'
--    AND a.detail->>'policy' = 'S229-result-clear'
--    AND m.id = a.subject_id
--    AND m.status = 'finished';
-- COMMIT;