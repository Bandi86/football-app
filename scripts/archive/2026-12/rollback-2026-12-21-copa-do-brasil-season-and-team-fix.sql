-- Rollback: 2026-12-21-copa-do-brasil-season-and-team-fix.sql
-- A 6 dedupe pair visszaállítása külön történik: az áldozatok teljes sora a
-- ops.dedupe_archive.payload-ben van (merge_id alapján).
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

\if :apply
UPDATE core.match
   SET season_id = '01a208f6-b076-71e4-a07c-c284d87fbca8', updated_at = now()
 WHERE id IN (
  '01a21327-5c7b-774c-9a02-4042fdd266ec','01a21322-75c4-7033-86be-f7eb01b82240',
  '01a21322-75c8-739d-94e0-5448179ca269','01a21322-75cc-75e9-8177-fcc62b704671',
  '01a21322-75d0-773b-8cf4-3065892c2543','01a21322-75d4-7684-9fe7-b1924830543d',
  '01a2131e-91c7-77c8-853b-41bcec7c3ecf','01a2131c-b5a8-7052-ba49-94501221f544',
  '01a2131a-e664-7625-99d1-ce6ea405e1ed','01a2131a-e66b-74e7-b415-bbcd15c32edd',
  '01a21319-131f-7140-af71-84e982c7328e','01a21319-132c-735e-9547-4b7b0ad86056',
  '01a21319-1338-7135-9657-f5007dd7fd3a','01a21319-1331-7498-9249-b68e7571f9b8',
  '01a21317-4ce2-70ce-aeed-67f317bb2c30','01a21317-4cea-71ea-813a-2190c26cb056',
  '01a212ae-5701-70af-978a-718b3c91a761','01a212ab-a493-7073-920b-de071455547e',
  '01a212ab-a4ce-744a-8df6-745338ed9517','01a212a9-0afd-7536-b498-5388ed0fc0ce',
  '01a21281-f458-7533-af30-3e2fc6598f57','01a2127f-27e8-738b-9b84-8b01943af269',
  '01a2127f-27aa-7183-be39-0455088f0774','01a2127c-9074-70cf-9cc7-658b8114ad69',
  '01a20cd5-439e-71c7-9454-8bebe55a0733','01a20cd5-43c7-7305-b253-f55e1ef52959',
  '01a20c90-fee6-73fb-8134-d9af2b3b671b','01a208f6-b079-75de-b85a-16537fcd40b9',
  '01a24a0d-6463-7526-a3b3-e231f19beb72');

UPDATE core.match SET away_team_id = '01a1e9e6-e81c-75c3-860a-7ee747b8c35d', updated_at = now()
 WHERE id = '01a2501f-9a7e-7687-88ed-77948700e0da';
UPDATE core.match SET home_team_id = '01a1e9e6-e81c-75c3-860a-7ee747b8c35d', updated_at = now()
 WHERE id = '01a2501f-a073-75cf-90d0-e47171af42bd';

DELETE FROM ops.audit_event
 WHERE detail->>'policy' = 'copa-do-brasil-season-team-fix-2026-12-21'
   AND action IN ('match_season_move','match_team_fix');
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
