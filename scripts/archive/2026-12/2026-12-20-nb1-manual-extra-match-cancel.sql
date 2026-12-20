-- 2026-12-20 — NB I 2026/27: a kézi extra meccs leállítása (canceled).
-- Policy: nb1-manual-extra-match-cancel-2026-12-20
--
-- HÁTTÉR
--   A 2026-11-18 14:00 CET-s Ferencváros–Győri ETO 0–3 meccs
--   (01a1ed5a-eb50-77b9-8f29-3f212eef7179) egy 2026-11-18-i kézi/tipmlap
--   felvitel, amit 2026-11-21-én `manual-ui` eredménnyel (0–3, „nem volt meg
--   az eredmeny”) lezártak. A hivatalos NB I 2026/27 sorsolás (a 2026-11-20-i
--   bulk import 194 + a későbbi 4 élő sor = 198 aktív meccs, 12 csapat × 33)
--   ezt a meccset NEM tartalmazza: a Ferencváros–Győri ETO három hivatalos
--   találkozója 2026-09-03 (Győr–Fradi 0–3), 2026-11-21 (Fradi–Győr 1–3) és
--   2027-03-13 (Győr–Fradi). A 11-18-i sor a 4. aktív párosítás, ezért
--   duplikátum: a tabellában Fradit 19, Győrt 18 meccsesre és Győrt 34
--   pontosra (2. hely) torzította.
--   Független ellenőrzés (2026-12-20): a hivatalos 2026/27-es NB I állás a
--   18. forduló után: Ferencváros 18 meccs 36 pont (30:14), Debrecen 18/32,
--   Győr 17/31, Vasas 18/27, Újpest 18/27, Paks 18/27, Puskás 17/25, ZTE
--   17/18, Honvéd 17/17, Kisvárda 17/16, MTK 17/16, Nyíregyháza 18/15.
--
-- HATÓKÖR
--   core.match: status 'finished' -> 'canceled', updated_at (1 sor)
--   core.match_result: a meccs eredmény-sorának törlése (1 sor; old_result
--   az auditban) — a canceled meccs ne hordozzon eredményt.
--   ops.audit_event: 1 sor, action = match_cancel_manual_duplicate, az
--   old_row és old_result teljes másolatával.
--   Semmi máshoz nem nyúl (a publish_gate/odds sorok megmaradnak; a napi
--   lista a canceled meccset amúgy sem mutatja).
--
-- IDEMPOTENCIA
--   A cél csak a várt régi (status='finished', 0:3, 11-18 14:00 CET) állapotú
--   sort célozza; második futás 0 UPDATE, 0 DELETE, 0 audit.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-nb1-manual-extra-match-cancel.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT m.id,
       to_jsonb(m) AS old_row,
       to_jsonb(r) AS old_result
  FROM core.match m
  LEFT JOIN core.match_result r ON r.match_id = m.id
 WHERE m.id = '01a1ed5a-eb50-77b9-8f29-3f212eef7179'::uuid
   AND m.competition_id = '01a1ed5a-eb3f-73b3-9770-6f2dac1a74e4'::uuid
   AND m.season_id = '01a1ed5a-eb3f-73b3-9770-6f2e5db0d952'::uuid
   AND m.kickoff_at = '2026-11-18 14:00:00+01'::timestamptz
   AND m.status = 'finished'
   AND r.home_ft = 0
   AND r.away_ft = 3;

\echo '== CÉL =='
SELECT count(*) AS cel FROM target;

CREATE TEMP TABLE old_target ON COMMIT DROP AS
SELECT * FROM target;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_cancel_manual_duplicate', 'match', t.id,
       jsonb_build_object(
         'policy', 'nb1-manual-extra-match-cancel-2026-12-20',
         'old_status', 'finished',
         'new_status', 'canceled',
         'old_result', t.old_result,
         'old_row', t.old_row,
         'reason', 'NB I 2026/27 kézi extra meccs (2026-11-18 Fradi–Győr 0–3), nincs a hivatalos 198 meccses sorsolásban; a tabella Fradit 19, Győrt 18 meccsesre torzította. Hivatalos állás: Fradi 18/36, Győr 17/31.'
       ),
       now()
  FROM target t;

DELETE FROM core.match_result r
 USING old_target t
 WHERE r.match_id = t.id;

UPDATE core.match m
   SET status = 'canceled',
       updated_at = now()
  FROM old_target t
 WHERE m.id = t.id;

\echo '== UTÓELLENŐRZÉS =='
SELECT m.id, m.status,
       (SELECT count(*) FROM core.match_result r WHERE r.match_id = m.id) AS result_rows
  FROM core.match m
 WHERE m.id IN (SELECT id FROM old_target);

SELECT count(*) FILTER (WHERE m.status <> 'canceled') AS aktiv_nb1_meccs
  FROM core.match m
 WHERE m.competition_id = '01a1ed5a-eb3f-73b3-9770-6f2dac1a74e4'::uuid
   AND m.season_id = '01a1ed5a-eb3f-73b3-9770-6f2e5db0d952'::uuid;

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
