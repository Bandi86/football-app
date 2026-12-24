-- Rollback: corrections-2026-12-24-chaves-ii-cdp-relink.sql
-- A 24 sor csapatoldalait az audit old_row alapján visszaállítja, majd törli
-- a policy audit sorokat.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
SET LOCAL search_path = public, core, ops;

\if :apply
UPDATE core.match m
   SET home_team_id = (e.detail->'old_row'->>'home_team_id')::uuid,
       away_team_id = (e.detail->'old_row'->>'away_team_id')::uuid,
       updated_at = now()
  FROM ops.audit_event e
 WHERE e.action = 'match_team_relink'
   AND e.detail->>'policy' = 'chaves-ii-cdp-relink-2026-12-24'
   AND e.subject_kind = 'match'
   AND e.subject_id = m.id;

DELETE FROM ops.audit_event
 WHERE action = 'match_team_relink'
   AND detail->>'policy' = 'chaves-ii-cdp-relink-2026-12-24';
\else
SELECT subject_id, detail->'old_row'->>'home_team_id' AS revert_home,
       detail->'old_row'->>'away_team_id' AS revert_away
  FROM ops.audit_event
 WHERE action = 'match_team_relink'
   AND detail->>'policy' = 'chaves-ii-cdp-relink-2026-12-24';
\echo 'DRY-RUN: nincs írás (add -v apply=true)';
\endif

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
