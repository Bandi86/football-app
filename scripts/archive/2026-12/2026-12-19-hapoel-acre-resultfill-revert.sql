-- 2026-12-19 — téves result-fill visszavonása a v1 placeholder meccsen
-- (01a25aaa-acad-750c-a74b-61ba3b2bb5e2, Hapoel Acre–Kafr Qasim, 12-18 12:00 date_only).
-- Policy: hapoel-acre-resultfill-revert-2026-12-19
--
-- HÁTTÉR
--   A 2026-12-18-i stale meccsek lezárásakor a Liga Leumit Hapoel Acre–Kafr Qasim
--   placeholder sor (v1-import:v1-2631274, date_only 12:00) eredményt kapott
--   (result-fill, audit 01a28dc4-10b8-7126-b4e0-f6b0e32712e9, observation
--   01a28dc4-10ae-7323-ab11-fb05b35641e3), mert a LiveScore/Flashscore forrás
--   „Hapoel Ironi Akko 2-6 SC Kfar Kasem” néven hozta. Kiderült, hogy ugyanaz a
--   klub két-két entitáson élt (Hapoel Acre v1 / Hapoel Ironi Akko research;
--   Kafr Qasim v1 / SC Kfar Kasem research), és a valódi kanonikus fixture a
--   research 12-18-i exact sora 01a287d9-7c79-728a-8b05-d24386ad3e67
--   (research:livescore:1799388, 13:00 exact, finished 2-6).
--   A csapat-mergesek (identity merge-team --via-alias) után a placeholder a
--   `dedupe fixtures` merge áldozata; az eredmény csak a túlélő research soron marad.
--
-- HATÓKÖR
--   fact.provenance (manual-ui observation 3 sora), core.match_result (1 sor),
--   core.match.status ('finished' -> 'scheduled'), stage.observation (manual-ui sor),
--   ops.audit_event (1 sor, manual_match_edit_revert, a teljes régi állapottal:
--   old_row, old_result, old_observation, old_provenance — a rollback ebből állít vissza).
--
-- IDEMPOTENCIA
--   A target csak akkor nem üres, ha a placeholderen még ott van a finished 2-6
--   és a manual observation; második futás 0 sor.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-19-hapoel-acre-resultfill-revert.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT m.id, m.status AS old_status,
       r.home_ft, r.away_ft,
       o.id AS obs_id,
       to_jsonb(m) AS old_row,
       to_jsonb(r) AS old_result,
       to_jsonb(o) AS old_observation,
       (SELECT jsonb_agg(to_jsonb(p))
          FROM fact.provenance p
         WHERE p.subject_kind = 'match' AND p.subject_id = m.id
           AND p.observation_id = o.id) AS old_provenance
  FROM core.match m
  JOIN core.match_result r ON r.match_id = m.id
  JOIN stage.observation o ON o.id = '01a28dc4-10ae-7323-ab11-fb05b35641e3'
 WHERE m.id = '01a25aaa-acad-750c-a74b-61ba3b2bb5e2'
   AND m.status = 'finished'
   AND r.home_ft = 2 AND r.away_ft = 6
   AND EXISTS (SELECT 1 FROM fact.provenance p
                WHERE p.subject_kind = 'match' AND p.subject_id = m.id
                  AND p.observation_id = o.id);

SELECT count(*) AS cel FROM target;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'manual_match_edit_revert', 'match', t.id,
       jsonb_build_object(
         'policy', 'hapoel-acre-resultfill-revert-2026-12-19',
         'reason', 'duplicate fixture: a kanonikus sor a research exact 01a287d9-7c79-728a-8b05-d24386ad3e67 (livescore:1799388, 13:00, finished 2-6); a v1 date_only placeholder 01a25aaa-acad a dedupe fixtures merge áldozata',
         'reverted_audit_id', '01a28dc4-10b8-7126-b4e0-f6b0e32712e9',
         'reverted_observation_id', '01a28dc4-10ae-7323-ab11-fb05b35641e3',
         'old_row', t.old_row,
         'old_result', t.old_result,
         'old_observation', t.old_observation,
         'old_provenance', t.old_provenance
       ),
       now()
  FROM target t;

DELETE FROM fact.provenance
 WHERE subject_kind = 'match'
   AND subject_id IN (SELECT id FROM target)
   AND observation_id IN (SELECT obs_id FROM target);

DELETE FROM core.match_result
 WHERE match_id IN (SELECT id FROM target);

UPDATE core.match m
   SET status = 'scheduled', updated_at = now()
  FROM target t
 WHERE m.id = t.id;

DELETE FROM stage.observation o
 WHERE o.id IN (SELECT obs_id FROM target);

SELECT m.id, m.status, (SELECT count(*) FROM core.match_result r WHERE r.match_id = m.id) AS result_rows
  FROM core.match m
 WHERE m.id IN (SELECT id FROM target);

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
