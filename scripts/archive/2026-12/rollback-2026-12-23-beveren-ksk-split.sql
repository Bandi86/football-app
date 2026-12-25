-- Rollback: corrections-2026-12-23-beveren-ksk-split.sql
-- A beveren-ksk-split-2026-12-23 policy minden írását visszaállítja az
-- ops.audit_event old_row / old_rows / new_row mezői alapján.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/rollback-2026-12-23-beveren-ksk-split.sql
--   Visszaállításhoz: ugyanez -v apply=true
--   (A dedupe fixtures --apply után a 36 merger visszaállítása külön,
--    ops.dedupe_archive alapú lépés; lásd a checkpointot.)

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
SET LOCAL search_path = public, core, ops, identity, fact, stage;

\echo '== Rollback célok =='
SELECT action, count(*) FROM ops.audit_event
 WHERE detail->>'policy' = 'beveren-ksk-split-2026-12-23'
 GROUP BY 1 ORDER BY 1;

\if :apply
-- 1) provenance sorok vissza az eredeti match_id-ra (az áthelyezett sorok törlése után)
CREATE TEMP TABLE restore_prov ON COMMIT DROP AS
SELECT (e.detail->>'to_match_id')::uuid AS to_match_id,
       jsonb_array_elements(e.detail->'old_rows') AS row_data
  FROM ops.audit_event e
 WHERE e.action = 'provenance_subject_relink'
   AND e.detail->>'policy' = 'beveren-ksk-split-2026-12-23';

DELETE FROM fact.provenance p
 USING restore_prov r
 WHERE p.subject_kind = 'match'
   AND p.subject_id = r.to_match_id
   AND p.observation_id = (r.row_data->>'observation_id')::uuid;

INSERT INTO fact.provenance (subject_kind, subject_id, field_key, observation_id,
                             is_selected, policy_version, valid_from, valid_to)
SELECT 'match',
       (r.row_data->>'subject_id')::uuid,
       r.row_data->>'field_key',
       (r.row_data->>'observation_id')::uuid,
       (r.row_data->>'is_selected')::boolean,
       r.row_data->>'policy_version',
       (r.row_data->>'valid_from')::timestamptz,
       (r.row_data->>'valid_to')::timestamptz
  FROM restore_prov r
 ON CONFLICT DO NOTHING;

-- 2) 2005-01-15-i eredmény vissza 0:1-re
UPDATE core.match_result mr
   SET home_ft = (e.detail->'old_row'->>'home_ft')::smallint,
       away_ft = (e.detail->'old_row'->>'away_ft')::smallint,
       home_ht = (e.detail->'old_row'->>'home_ht')::smallint,
       away_ht = (e.detail->'old_row'->>'away_ht')::smallint,
       decided_by = e.detail->'old_row'->>'decided_by'
  FROM ops.audit_event e
 WHERE e.action = 'match_result_fix'
   AND e.detail->>'policy' = 'beveren-ksk-split-2026-12-23'
   AND e.subject_id = mr.match_id;

-- 3) új Challenger sor törlése (publish_gate nem CASCADE, előbb az)
DELETE FROM ops.publish_gate g
 USING ops.audit_event e
 WHERE e.action = 'match_split_create'
   AND e.detail->>'policy' = 'beveren-ksk-split-2026-12-23'
   AND g.match_id = (e.detail->'new_row'->>'id')::uuid;

DELETE FROM core.match m
 USING ops.audit_event e
 WHERE e.action = 'match_split_create'
   AND e.detail->>'policy' = 'beveren-ksk-split-2026-12-23'
   AND m.id = (e.detail->'new_row'->>'id')::uuid;

-- 4) 326 sor vissza az audit old_row alapján
UPDATE core.match m
   SET home_team_id   = (e.detail->'old_row'->>'home_team_id')::uuid,
       away_team_id   = (e.detail->'old_row'->>'away_team_id')::uuid,
       competition_id = (e.detail->'old_row'->>'competition_id')::uuid,
       season_id      = (e.detail->'old_row'->>'season_id')::uuid,
       updated_at     = (e.detail->'old_row'->>'updated_at')::timestamptz
  FROM ops.audit_event e
 WHERE e.action = 'match_team_relink'
   AND e.detail->>'policy' = 'beveren-ksk-split-2026-12-23'
   AND e.subject_kind = 'match'
   AND e.subject_id = m.id;

-- 5) v1t-4735 ref törlése
DELETE FROM identity.source_entity_ref r
 USING ops.audit_event e
 WHERE e.action = 'identity_ref_link'
   AND e.detail->>'policy' = 'beveren-ksk-split-2026-12-23'
   AND e.subject_id = r.id;

-- 6) policy audit sorok törlése
DELETE FROM ops.audit_event
 WHERE detail->>'policy' = 'beveren-ksk-split-2026-12-23';
\else
\echo 'DRY-RUN: nincs írás (add -v apply=true)';
\endif

\echo '== Utóellenőrzés: policy audit sorok száma (várható: 0 apply után) =='
SELECT count(*) AS maradek_audit FROM ops.audit_event
 WHERE detail->>'policy' = 'beveren-ksk-split-2026-12-23';

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
