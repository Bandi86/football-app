-- 2026-12-15 — canceled + eredmény a S229 duplicate_placeholder sorokon
-- (RESULT_STATUS_INVARIANT). JAVASLAT, alapból dry-run.
--
-- PROBLÉMA
--   A `duplicate_fix::apply` (S229, audit: duplicate_fixture_cancel /
--   result-country-uuid-rule) a vesztes sort `status='canceled',
--   duplicate_placeholder=true`-ra állítja, de a `core.match_result` sorát
--   nem törli. A törölt duplikátumon maradt eredmény blokkolja a
--   RESULT_STATUS_INVARIANT szabályt. Ugyanez a hibaosztály volt a
--   2026-12-01/02/07-i kézi pótlások tárgya (policy: S229-result-clear).
--
-- HATÓKÖR
--   core.match_result (DELETE, csak A-ág) + ops.audit_event
--   (duplicate_fixture_result_clear, old_result snapshot). A core.match
--   sorához nem nyúl (marad canceled + duplicate_placeholder).
--
-- ÁGAK
--   A: a leállított placeholdernek van `finished` párja (<=2 nap, azonos
--      csapatpár) ÉS a pár eredménye azonos (FT) -> az eredmény felesleg,
--      törlendő.
--   B: a pár eredménye eltér, vagy nincs finished pár -> NEM írunk,
--      kézi döntés (a lista kiíródik).
--
-- IDEMPOTENCIA
--   A célok a jelenlegi állapotból számolódnak (canceled + placeholder +
--   van eredmény + azonos eredményű finished pár); a törölt sor után a
--   következő futás 0 sort lát. Ismételt futás: 0 DELETE, 0 audit.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-15-canceled-result-clear.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-15-canceled-result-clear.sql
--
-- VISSZAÁLLÁS
--   A törölt sor teljes másolata az audit `old_result` mezőjében van; a
--   fájl végén kommentelt, idempotens visszaállító blokk.
--   Policy: `duplicate-fixture-result-clear-2026-12-15`.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

-- 1. Célok: canceled + duplicate_placeholder + van eredménye.
CREATE TEMP TABLE cls ON COMMIT DROP AS
SELECT m.id AS match_id,
       to_char(m.kickoff_at AT TIME ZONE 'Europe/Budapest','YYYY-MM-DD HH24:MI') AS bp,
       r.home_ft, r.away_ft, to_jsonb(r) AS old_result,
       c.name AS verseny, co.code AS orszag, s.label AS szezon,
       eh.canonical_name AS haza, ea.canonical_name AS vendeg,
       f.id AS par_id, fr.home_ft AS par_home_ft, fr.away_ft AS par_away_ft,
       (fr.match_id IS NOT NULL AND fr.home_ft = r.home_ft AND fr.away_ft = r.away_ft) AS azonos_par,
       p.code AS forras,
       'x'::text AS verdict
  FROM core.match m
  JOIN core.match_result r ON r.match_id = m.id
  LEFT JOIN core.competition c ON c.id = m.competition_id
  LEFT JOIN core.country co ON co.id = c.country_id
  LEFT JOIN core.season s ON s.id = m.season_id
  LEFT JOIN core.team th ON th.id = m.home_team_id
  LEFT JOIN core.entity eh ON eh.id = th.entity_id
  LEFT JOIN core.team ta ON ta.id = m.away_team_id
  LEFT JOIN core.entity ea ON ea.id = ta.entity_id
  LEFT JOIN LATERAL (
      SELECT f.id
        FROM core.match f
       WHERE f.id <> m.id AND f.status = 'finished'
         AND least(f.home_team_id, f.away_team_id) = least(m.home_team_id, m.away_team_id)
         AND greatest(f.home_team_id, f.away_team_id) = greatest(m.home_team_id, m.away_team_id)
         AND abs(extract(epoch FROM (f.kickoff_at - m.kickoff_at))) <= 2*86400
       ORDER BY abs(extract(epoch FROM (f.kickoff_at - m.kickoff_at)))
       LIMIT 1) f ON true
  LEFT JOIN core.match_result fr ON fr.match_id = f.id
  LEFT JOIN LATERAL (
      SELECT src.code
        FROM fact.provenance pv
        JOIN stage.observation o ON o.id = pv.observation_id
        JOIN ops.source src ON src.id = o.source_id
       WHERE pv.subject_kind = 'match' AND pv.subject_id = m.id
         AND pv.field_key = 'result' AND pv.is_selected
       LIMIT 1) p ON true
 WHERE m.status = 'canceled' AND m.duplicate_placeholder;

UPDATE cls SET verdict = CASE
    WHEN azonos_par                      THEN 'A: törlendő (azonos eredményű finished pár)'
    WHEN par_id IS NOT NULL              THEN 'B: kézi ellenőrzés (eltérő eredményű pár)'
    ELSE 'B: kézi ellenőrzés (nincs finished pár)' END;

\echo '== ÖSSZESÍTŐ =='
SELECT count(*) AS canceled_placeholder_eredmennyel,
       count(*) FILTER (WHERE verdict LIKE 'A:%') AS a_torlendo,
       count(*) FILTER (WHERE verdict LIKE 'B:%') AS b_kezi
  FROM cls;

\echo '== BONTÁS: forrás =='
SELECT coalesce(forras,'(nincs)') AS forras, count(*) FROM cls GROUP BY 1 ORDER BY 2 DESC;

\echo '== BONTÁS: szezon =='
SELECT szezon, count(*) FROM cls GROUP BY 1 ORDER BY 2 DESC;

\echo '== BONTÁS: verseny (top 15) =='
SELECT verseny, orszag, count(*) FROM cls GROUP BY 1,2 ORDER BY 3 DESC LIMIT 15;

\echo '== B: KÉZI ELLENŐRZÉS (nem írunk) =='
SELECT match_id, bp, verseny, orszag, haza, vendeg, home_ft||'-'||away_ft AS ft,
       par_id, par_home_ft||'-'||par_away_ft AS par_ft, verdict
  FROM cls WHERE verdict LIKE 'B:%' ORDER BY bp, match_id;

\echo '== ROLLBACK LISTA (darab; a teljes sor az audit old_result mezőjében) =='
SELECT count(*) AS rollback_sor FROM cls WHERE verdict LIKE 'A:%';

-- 2. ÍRÁS (csak apply=true)
\if :apply
WITH before AS (
    SELECT m.id, to_jsonb(r) AS old_result, k.par_id
      FROM cls k
      JOIN core.match m ON m.id = k.match_id
      JOIN core.match_result r ON r.match_id = m.id
     WHERE k.verdict LIKE 'A:%'
       AND m.status = 'canceled' AND m.duplicate_placeholder
       FOR UPDATE OF m, r
), del AS (
    DELETE FROM core.match_result r
     USING before b
     WHERE r.match_id = b.id
    RETURNING r.match_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'duplicate_fixture_result_clear', 'match', b.id,
       jsonb_build_object(
           'policy', 'duplicate-fixture-result-clear-2026-12-15',
           'batch', 'duplicate-fixture-result-clear-2026-12-15',
           'reason', 'S229 duplicate_fixture_cancel után a leállított placeholder soron maradt az eredmény; a finished pár ugyanazt hordozza (RESULT_STATUS_INVARIANT)',
           'winner_id', b.par_id,
           'old_result', b.old_result),
       now()
  FROM del d JOIN before b ON b.id = d.match_id;
\else
\echo 'DRY-RUN: nincs írás (DELETE és audit kimarad), a tranzakció ROLLBACK-kel zárul.'
\endif

-- 3. Utóellenőrzés (dry-runban a jelenlegi állapot)
\echo '== UTÓELLENŐRZÉS =='
SELECT (SELECT count(*) FROM core.match m JOIN core.match_result r ON r.match_id = m.id
         WHERE m.status = 'canceled') AS canceled_eredmeny,
       (SELECT count(*) FROM core.match m JOIN core.match_result r ON r.match_id = m.id
         WHERE m.status = 'canceled' AND m.duplicate_placeholder) AS canceled_placeholder_eredmeny,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action = 'duplicate_fixture_result_clear'
           AND a.detail->>'batch' = 'duplicate-fixture-result-clear-2026-12-15') AS audit_sor;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif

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
--    AND a.detail->>'policy' = 'duplicate-fixture-result-clear-2026-12-15'
-- ON CONFLICT (match_id) DO NOTHING;
-- COMMIT;
