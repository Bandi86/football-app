-- Rollback: 2026-12-20-brazil-a-orientation-fix.sql
-- Policy: brazil-a-orientation-fix-2026-12-20
-- Az audit_event detail.old_match / old_result JSONB-bol allitja vissza a
-- meccsorientaciot, az eredmenyt es a kickoffot, majd torli a sajat audit sorait.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
UPDATE core.match m
   SET home_team_id = (e.detail->'old_match'->>'home_team_id')::uuid,
       away_team_id = (e.detail->'old_match'->>'away_team_id')::uuid,
       kickoff_at = (e.detail->'old_match'->>'kickoff_at')::timestamptz,
       kickoff_precision = e.detail->'old_match'->>'kickoff_precision',
       updated_at = now()
  FROM ops.audit_event e
 WHERE e.subject_kind='match' AND e.subject_id=m.id
   AND e.detail->>'policy'='brazil-a-orientation-fix-2026-12-20';

UPDATE core.match_result r
   SET home_ft = (e.detail->'old_result'->>'home_ft')::smallint,
       away_ft = (e.detail->'old_result'->>'away_ft')::smallint
  FROM ops.audit_event e
 WHERE e.subject_kind='match' AND e.subject_id=r.match_id
   AND e.detail->>'policy'='brazil-a-orientation-fix-2026-12-20'
   AND e.detail->'old_result' IS NOT NULL;

DELETE FROM ops.audit_event
 WHERE detail->>'policy'='brazil-a-orientation-fix-2026-12-20';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
