-- 2026-12-16 — a visszaállított dedupe-survivorok hiányzó eredményének pótlása.
-- Policy: placeholder-survivor-restore-result-2026-12-16
--
-- A 371 visszaállított sor közül 9-nél a survivorön nincs match_result, pedig a
-- dedupe_archive payloadja tartalmazza ugyanannak a fixture-nek az eredményét
-- (a merge eredmény-átvitele elveszett). Csak a bizonyított, nem NULL
-- végeredményt vesszük át, és csak akkor, ha a sornak nincs eredménye.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
CREATE TEMP TABLE src ON COMMIT DROP AS
SELECT DISTINCT ON (m.id) m.id AS match_id, d.id AS archive_id, d.payload->'result' AS res
  FROM core.match m
  JOIN ops.audit_event a ON a.subject_id = m.id AND a.action='match_status_fix'
       AND a.detail->>'policy'='placeholder-survivor-restore-2026-12-16'
  JOIN ops.dedupe_archive d ON d.survivor_id = m.id
 WHERE NOT EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = m.id)
   AND d.payload->'result'->>'home_ft' IS NOT NULL
   AND d.payload->'result'->>'away_ft' IS NOT NULL
 ORDER BY m.id, d.merged_at DESC;
SELECT count(*) AS potlasra_var FROM src;
\if :apply
WITH ins AS (
  INSERT INTO core.match_result
    (match_id, home_ft, away_ft, home_ht, away_ht, home_et, away_et,
     home_pens, away_pens, winner_method, validity, decided_at, reason, decided_by)
  SELECT match_id,
         (res->>'home_ft')::smallint, (res->>'away_ft')::smallint,
         (res->>'home_ht')::smallint, (res->>'away_ht')::smallint,
         (res->>'home_et')::smallint, (res->>'away_et')::smallint,
         (res->>'home_pens')::smallint, (res->>'away_pens')::smallint,
         res->>'winner_method', coalesce(res->>'validity','valid'),
         (res->>'decided_at')::timestamptz, res->>'reason', res->>'decided_by'
    FROM src
  ON CONFLICT (match_id) DO NOTHING
  RETURNING match_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(),'cli','match_result_restore','match',i.match_id,
  jsonb_build_object('policy','placeholder-survivor-restore-result-2026-12-16',
    'archive_id', s.archive_id, 'reason','a merge eredmény-átvitele elveszett; archívumból pótolva'), now()
  FROM ins i JOIN src s ON s.match_id=i.match_id;
SELECT count(*) AS potolt FROM core.match_result r JOIN src s ON s.match_id=r.match_id;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
