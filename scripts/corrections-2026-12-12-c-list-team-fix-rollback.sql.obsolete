-- 2026-12-12 — C-lista javítás visszaállítása.
--
-- Csak jóváhagyással futtasd: visszaírja a meccseket és az országokat a
-- javítás előtti állapotra, és törli a 3 új entitást.
--
-- Futtatás:
--   psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--     -f scripts/corrections-2026-12-12-c-list-team-fix-rollback.sql
--
-- Őr: ha a 3 új entitásra meccs, alias vagy forrás-ref mutat, a script megáll.

\set ON_ERROR_STOP on

BEGIN;

-- 1) Őr: az új entitások törölhetők-e.
DO $$
DECLARE n int;
BEGIN
  SELECT count(*) INTO n FROM core.match m
   WHERE m.home_team_id IN ('01a26001-0000-7000-8000-000000000001',
                            '01a26001-0000-7000-8000-000000000002',
                            '01a26001-0000-7000-8000-000000000003')
      OR m.away_team_id IN ('01a26001-0000-7000-8000-000000000001',
                            '01a26001-0000-7000-8000-000000000002',
                            '01a26001-0000-7000-8000-000000000003');
  IF n > 0 THEN
    RAISE EXCEPTION 'MEGÁLLVA: % meccs még az új entitásokon van. Először a meccs-visszaállítás kell.', n;
  END IF;

  SELECT count(*) INTO n FROM identity.source_entity_ref r
   WHERE r.entity_id IN ('01a26001-0000-7000-8000-000000000001',
                         '01a26001-0000-7000-8000-000000000002',
                         '01a26001-0000-7000-8000-000000000003');
  IF n > 0 THEN
    RAISE EXCEPTION 'MEGÁLLVA: % forrás-ref mutat az új entitásokra.', n;
  END IF;
END $$;

-- 2) Meccsek vissza az old_row-ból.
WITH applied AS (
    SELECT a.subject_id AS match_id, a.detail->'old_row' AS old_row
      FROM ops.audit_event a
     WHERE a.action = 'match_team_relink'
       AND a.detail->>'policy' = 'c-list-team-fix-2026-12-12'
       AND NOT EXISTS (
           SELECT 1 FROM ops.audit_event r
            WHERE r.action = 'match_team_relink_rollback'
              AND r.subject_id = a.subject_id
              AND r.created_at > a.created_at)
), restored AS (
    UPDATE core.match m
       SET home_team_id = (b.old_row->>'home_team_id')::uuid,
           away_team_id = (b.old_row->>'away_team_id')::uuid,
           updated_at = now()
      FROM applied b
     WHERE m.id = b.match_id
       AND (m.home_team_id, m.away_team_id) IS DISTINCT FROM
           ((b.old_row->>'home_team_id')::uuid, (b.old_row->>'away_team_id')::uuid)
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink_rollback', 'match', r.id,
       jsonb_build_object('policy', 'c-list-team-fix-2026-12-12',
                          'reason', 'rollback: vissza a javítás előtti csapatokra'),
       now()
  FROM restored r;

-- 3) Országok vissza az old_row-ból.
WITH applied AS (
    SELECT a.subject_id AS team_id, a.detail->'old_row'->>'country_id' AS old_country_id
      FROM ops.audit_event a
     WHERE a.action = 'team_country_correction'
       AND a.detail->>'policy' = 'c-list-team-fix-2026-12-12'
       AND NOT EXISTS (
           SELECT 1 FROM ops.audit_event r
            WHERE r.action = 'team_country_correction_rollback'
              AND r.subject_id = a.subject_id
              AND r.created_at > a.created_at)
), restored AS (
    UPDATE core.team t
       SET country_id = b.old_country_id::uuid
      FROM applied b
     WHERE t.id = b.team_id
       AND b.old_country_id IS NOT NULL
       AND t.country_id IS DISTINCT FROM b.old_country_id::uuid
    RETURNING t.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction_rollback', 'team', r.id,
       jsonb_build_object('policy', 'c-list-team-fix-2026-12-12',
                          'reason', 'rollback: vissza a javítás előtti országra'),
       now()
  FROM restored r;

-- 4) A 3 új entitás törlése (alias, team, entity).
DELETE FROM identity.alias a
 WHERE a.entity_id IN ('01a26001-0000-7000-8000-000000000001',
                       '01a26001-0000-7000-8000-000000000002',
                       '01a26001-0000-7000-8000-000000000003')
   AND a.method = 'manual_review';

DELETE FROM core.team t
 WHERE t.entity_id IN ('01a26001-0000-7000-8000-000000000001',
                       '01a26001-0000-7000-8000-000000000002',
                       '01a26001-0000-7000-8000-000000000003');

DELETE FROM core.entity e
 WHERE e.id IN ('01a26001-0000-7000-8000-000000000001',
                '01a26001-0000-7000-8000-000000000002',
                '01a26001-0000-7000-8000-000000000003');

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
VALUES (gen_random_uuid(), 'cli', 'c_list_team_fix_rollback', 'batch', NULL,
        jsonb_build_object('policy', 'c-list-team-fix-2026-12-12',
                           'reason', 'teljes batch visszaállítás'), now());

COMMIT;

\echo '=== visszaállítás után ==='
SELECT action, count(*) FROM ops.audit_event
 WHERE detail->>'policy' = 'c-list-team-fix-2026-12-12' GROUP BY 1 ORDER BY 1;
