-- 2026-12-13 — A C-lista meccs-átírás visszaállítása.
--
-- Visszaírja a meccseket az audit `old_row` mezőjéből, törli az új
-- Al-Shorta Al-Qadarif entitást (csak ha már nincs rajta meccs/ref), és
-- záró audit-sort ír. Törlés csak a saját policy-ra.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-13-c-list-relink-rollback.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-13-c-list-relink-rollback.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

WITH applied AS (
    SELECT a.subject_id AS match_id, a.detail->'old_row' AS old_row
      FROM ops.audit_event a
     WHERE a.action = 'match_team_relink'
       AND a.detail->>'policy' = 'c-list-relink-2026-12-13'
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
       jsonb_build_object('policy', 'c-list-relink-2026-12-13',
                          'reason', 'rollback: vissza a javítás előtti csapatokra'),
       now()
  FROM restored r;

-- Őr: az új entitás törölhető-e (a meccsek visszaállítása után).
DO $$
DECLARE n int;
BEGIN
  SELECT count(*) INTO n FROM core.match m
   WHERE '01a26001-0000-7000-8000-000000000001' IN (m.home_team_id, m.away_team_id);
  IF n > 0 THEN
    RAISE EXCEPTION 'MEGÁLLVA: % meccs még az új SD entitáson van (nincs rá visszaállítási audit).', n;
  END IF;

  SELECT count(*) INTO n FROM identity.source_entity_ref r
   WHERE r.entity_id = '01a26001-0000-7000-8000-000000000001';
  IF n > 0 THEN
    RAISE EXCEPTION 'MEGÁLLVA: % forrás-ref mutat az új SD entitásra.', n;
  END IF;
END $$;

DELETE FROM identity.alias a
 WHERE a.entity_id = '01a26001-0000-7000-8000-000000000001'
   AND a.method = 'manual_review';

DELETE FROM core.team WHERE entity_id = '01a26001-0000-7000-8000-000000000001';
DELETE FROM core.entity WHERE id = '01a26001-0000-7000-8000-000000000001';

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'c_list_relink_rollback', 'batch', NULL,
       jsonb_build_object('policy', 'c-list-relink-2026-12-13',
                          'reason', 'meccsek vissza, új SD entitás törölve'),
       now();

\if :apply
COMMIT;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
ROLLBACK;
\endif
