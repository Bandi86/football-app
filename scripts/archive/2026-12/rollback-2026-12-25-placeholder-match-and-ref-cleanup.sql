-- Rollback: 2026-12-25-placeholder-match-and-ref-cleanup.sql
-- A placeholder meccsek, refek, aliasok és a verseny-ref átkötések
-- visszaállítása az ops.audit_event detail mezőiből, majd az audit sorok
-- törlése. Futtatás:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl>
-- (apply nélkül dry-run.)

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

SELECT action, count(*)
  FROM ops.audit_event
 WHERE detail ->> 'policy' = 'placeholder-match-and-ref-cleanup-2026-12-25'
 GROUP BY action
 ORDER BY action;

\if :apply
-- 1) placeholder meccsek visszaállítása + gyermek sorok
UPDATE core.match m
   SET status = e.detail -> 'old_match' ->> 'status',
       duplicate_placeholder = (e.detail -> 'old_match' ->> 'duplicate_placeholder')::boolean,
       updated_at = (e.detail -> 'old_match' ->> 'updated_at')::timestamptz
  FROM ops.audit_event e
 WHERE e.detail ->> 'policy' = 'placeholder-match-and-ref-cleanup-2026-12-25'
   AND e.action = 'placeholder_match_cancel'
   AND m.id = e.subject_id;

INSERT INTO core.match_result
SELECT (jsonb_populate_record(NULL::core.match_result, e.detail -> 'old_result')).*
  FROM ops.audit_event e
 WHERE e.detail ->> 'policy' = 'placeholder-match-and-ref-cleanup-2026-12-25'
   AND e.action = 'placeholder_match_cancel'
   AND jsonb_typeof(e.detail -> 'old_result') = 'object'
ON CONFLICT (match_id) DO NOTHING;

INSERT INTO ops.publish_gate
SELECT g.*
  FROM ops.audit_event e
  CROSS JOIN LATERAL jsonb_array_elements(e.detail -> 'old_gates') elem
  CROSS JOIN LATERAL jsonb_populate_record(NULL::ops.publish_gate, elem) g
 WHERE e.detail ->> 'policy' = 'placeholder-match-and-ref-cleanup-2026-12-25'
   AND e.action = 'placeholder_match_cancel'
ON CONFLICT (match_id, publish_date) DO NOTHING;

INSERT INTO ops.editorial_hold
SELECT (jsonb_populate_record(NULL::ops.editorial_hold, e.detail -> 'old_hold')).*
  FROM ops.audit_event e
 WHERE e.detail ->> 'policy' = 'placeholder-match-and-ref-cleanup-2026-12-25'
   AND e.action = 'placeholder_match_cancel'
   AND jsonb_typeof(e.detail -> 'old_hold') = 'object'
ON CONFLICT (match_id) DO NOTHING;

-- 2) placeholder match-ref visszaállítása
UPDATE identity.source_entity_ref x
   SET status = e.detail -> 'old_ref' ->> 'status',
       reviewed_by = e.detail -> 'old_ref' ->> 'reviewed_by'
  FROM ops.audit_event e
 WHERE e.detail ->> 'policy' = 'placeholder-match-and-ref-cleanup-2026-12-25'
   AND e.action = 'placeholder_match_ref_reject'
   AND x.id = e.subject_id;

-- 3) Indonesia away csapat visszaállítása
UPDATE core.match m
   SET away_team_id = (e.detail -> 'old_match' ->> 'away_team_id')::uuid,
       updated_at = (e.detail -> 'old_match' ->> 'updated_at')::timestamptz
  FROM ops.audit_event e
 WHERE e.detail ->> 'policy' = 'placeholder-match-and-ref-cleanup-2026-12-25'
   AND e.action = 'match_team_correction'
   AND m.id = e.subject_id;

-- 4) placeholder csapat-refek visszaállítása
UPDATE identity.source_entity_ref x
   SET status = e.detail -> 'old_ref' ->> 'status',
       reviewed_by = e.detail -> 'old_ref' ->> 'reviewed_by'
  FROM ops.audit_event e
 WHERE e.detail ->> 'policy' = 'placeholder-match-and-ref-cleanup-2026-12-25'
   AND e.action = 'placeholder_team_ref_reject'
   AND x.id = e.subject_id;

-- 5) placeholder aliasok visszaállítása
UPDATE identity.alias x
   SET status = e.detail -> 'old_alias' ->> 'status',
       reviewed_by = e.detail -> 'old_alias' ->> 'reviewed_by',
       reviewed_at = (e.detail -> 'old_alias' ->> 'reviewed_at')::timestamptz
  FROM ops.audit_event e
 WHERE e.detail ->> 'policy' = 'placeholder-match-and-ref-cleanup-2026-12-25'
   AND e.action = 'placeholder_alias_reject'
   AND x.id = e.subject_id;

-- 6) verseny-refek visszaállítása
UPDATE identity.source_entity_ref x
   SET entity_id = (e.detail -> 'old_ref' ->> 'entity_id')::uuid,
       reviewed_by = e.detail -> 'old_ref' ->> 'reviewed_by'
  FROM ops.audit_event e
 WHERE e.detail ->> 'policy' = 'placeholder-match-and-ref-cleanup-2026-12-25'
   AND e.action = 'competition_ref_relink'
   AND x.id = e.subject_id;

DELETE FROM ops.audit_event
 WHERE detail ->> 'policy' = 'placeholder-match-and-ref-cleanup-2026-12-25';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
