-- 2026-12-19 — Club Friendly Querétaro–Puebla (12-18): S317 unresolved result hold.
-- Policy: stale-2026-12-18-unresolved-hold-2026-12-19
--
-- HÁTTÉR
--   A 2026-12-18 20:00Z-ra ütemezett Club Friendly Querétaro–Puebla
--   (research:espn:401942561) lejárt, de sem eredmény, sem halasztás nem igazolható:
--   * ESPN event 401942561: STATUS_SCHEDULED, "12/18 - TBD", nincs eredmény;
--   * Flashscore meccs-oldal (18/12/2026): nincs eredmény (eventStageTypeId 1);
--   * e-consulta.com 2026-12-18 17:44 cikk ("Wilke y Mustre sacuden las redes en
--     el amistoso del Puebla ante Querétaro"): a meccs lejátszódott, Wilke és
--     Mustre is gólt szerzett, de a klubok a végeredményt nem hozták nyilvánosságra.
--   Hitelesített végeredmény tehát nem áll rendelkezésre; eredményt nem találunk ki.
--   A meccs a S317 (unresolved result) editorial hold alá kerül, a publish gate
--   a withheld állapotot a reverify számolja újra.
--
-- HATÓKÖR
--   ops.editorial_hold (1 sor, reason = 'S317_unresolved_result')
--   ops.audit_event (1 sor, match_editorial_hold, old_row másolattal)
--   A core.match sor nem változik (scheduled, 2026-12-18 20:00Z exact).
--
-- IDEMPOTENCIA
--   ON CONFLICT (match_id) DO NOTHING; második futás 0 INSERT, 0 audit.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-19-queretaro-puebla-hold.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT m.id AS match_id, to_jsonb(m) AS old_row
  FROM core.match m
 WHERE m.id = '01a287db-980f-7230-8261-565c1ed4357d'
   AND m.status = 'scheduled'
   AND NOT EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = m.id)
   AND NOT EXISTS (SELECT 1 FROM ops.editorial_hold h WHERE h.match_id = m.id);

\echo '== CÉL =='
SELECT match_id, old_row->>'kickoff_at' AS kickoff_at, old_row->>'status' AS status FROM target;

\if :apply
WITH ins AS (
    INSERT INTO ops.editorial_hold (match_id, reason, note, created_at)
    SELECT t.match_id, 'S317_unresolved_result',
           'Querétaro–Puebla Club Friendly (2026-12-18 20:00Z): a meccs lejátszódott (e-consulta 2026-12-18), de a klubok a végeredményt nem hozták nyilvánosságra; ESPN/Flashscore/LiveScore nem közöl eredményt. Hitelesített eredmény nincs, ezért S317 unresolved result hold.',
           now()
      FROM target t
    ON CONFLICT (match_id) DO NOTHING
    RETURNING match_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_editorial_hold', 'match', i.match_id,
       jsonb_build_object(
           'policy', 'stale-2026-12-18-unresolved-hold-2026-12-19',
           'batch', 'stale-2026-12-18-unresolved-hold-2026-12-19',
           'reason', 'S317_unresolved_result',
           'evidence', jsonb_build_array(
               'https://espndeportes.espn.com/futbol/partido/_/juegoId/401942561/puebla-queretaro',
               'https://www.e-consulta.com/deportes/wilke-y-mustre-sacuden-las-redes-en-el-amistoso-del-puebla-ante-queretaro',
               'https://www.flashscore.es/partido/futbol/puebla-pO5ijKm0/queretaro-fqJAznPc/'),
           'old_row', t.old_row),
       now()
  FROM ins i JOIN target t ON t.match_id = i.match_id;
\else
\echo 'DRY-RUN: nincs írás (hold és audit kimarad), a tranzakció ROLLBACK-kel zárul.'
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT (SELECT count(*) FROM ops.editorial_hold h
         WHERE h.match_id = '01a287db-980f-7230-8261-565c1ed4357d'
           AND h.reason = 'S317_unresolved_result') AS hold_sor,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action = 'match_editorial_hold'
           AND a.detail->>'batch' = 'stale-2026-12-18-unresolved-hold-2026-12-19') AS audit_sor;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
