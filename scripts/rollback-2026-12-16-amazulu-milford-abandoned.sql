-- 2026-12-16 — amazulu-milford-abandoned-2026-12-16 visszaállítása.
-- A match_status_fix audit old_row-jából visszaállítja a 'finished' státuszt és
-- az eredmény-sort.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
WITH a AS (
  SELECT subject_id, detail
    FROM ops.audit_event
   WHERE action = 'match_status_fix'
     AND detail->>'policy' = 'amazulu-milford-abandoned-2026-12-16'
), upd AS (
  UPDATE core.match m SET status = a.detail->>'old_status', updated_at = now()
    FROM a WHERE m.id = a.subject_id
  RETURNING m.id
), ins AS (
  INSERT INTO core.match_result (match_id, home_ft, away_ft, home_ht, away_ht, home_et, away_et,
                                 home_pens, away_pens, winner_method, validity, decided_at, reason, decided_by)
  SELECT a.subject_id,
         (a.detail->'old_result_row'->>'home_ft')::smallint,
         (a.detail->'old_result_row'->>'away_ft')::smallint,
         (a.detail->'old_result_row'->>'home_ht')::smallint,
         (a.detail->'old_result_row'->>'away_ht')::smallint,
         (a.detail->'old_result_row'->>'home_et')::smallint,
         (a.detail->'old_result_row'->>'away_et')::smallint,
         (a.detail->'old_result_row'->>'home_pens')::smallint,
         (a.detail->'old_result_row'->>'away_pens')::smallint,
         a.detail->'old_result_row'->>'winner_method',
         coalesce(a.detail->'old_result_row'->>'validity', 'valid'),
         (a.detail->'old_result_row'->>'decided_at')::timestamptz,
         a.detail->'old_result_row'->>'reason',
         a.detail->'old_result_row'->>'decided_by'
    FROM a
   WHERE a.detail->'old_result_row' IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = a.subject_id)
  RETURNING match_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_status_fix_rollback', 'match', u.id,
       jsonb_build_object('policy', 'amazulu-milford-abandoned-2026-12-16'), now()
  FROM upd u;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
