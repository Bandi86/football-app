-- Visszaállás: 2026-12-17 FlashScore stats/xG import (Primera Federación és a
-- flashscore-leagues.json szerinti jelentős ligák; mindkettő ugyanabba az audit
-- táblába importál). Az importált meccsek listája:
-- ops.audit_20261217_flashscore_primera_stats.
BEGIN;
DELETE FROM fact.match_team_stats
 WHERE source_id = (SELECT id FROM ops.source WHERE code = 'flashscore')
   AND match_id IN (SELECT match_id FROM ops.audit_20261217_flashscore_primera_stats);
DELETE FROM fact.match_stats
 WHERE source_id = (SELECT id FROM ops.source WHERE code = 'flashscore')
   AND match_id IN (SELECT match_id FROM ops.audit_20261217_flashscore_primera_stats);
DELETE FROM ops.audit_event
 WHERE action = 'flashscore_stats_import'
   AND detail->>'policy' = 'flashscore-primera-stats-20261217';
COMMIT;
