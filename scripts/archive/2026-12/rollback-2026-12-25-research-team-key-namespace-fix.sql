-- Rollback: 2026-12-25-research-team-key-namespace-fix.sql
-- A törölt 26 team_identity observationt és az elutasított review-t
-- visszaállítja az ops.audit_event detail mezőiből, majd törli az audit sorokat.
-- Futtatás: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl>
-- (apply nélkül dry-run.)

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

SELECT action, count(*)
  FROM ops.audit_event
 WHERE detail ->> 'policy' = 'research-team-key-namespace-fix-2026-12-25'
 GROUP BY action
 ORDER BY action;

\if :apply
INSERT INTO stage.observation
SELECT r.*
  FROM ops.audit_event e
  CROSS JOIN LATERAL jsonb_populate_record(
      NULL::stage.observation,
      e.detail -> 'old_observation'
  ) r
 WHERE e.detail ->> 'policy' = 'research-team-key-namespace-fix-2026-12-25'
   AND e.action = 'observation_cleanup'
ON CONFLICT DO NOTHING;

UPDATE identity.review_queue q
   SET status = e.detail -> 'old_review' ->> 'status',
       decided_by = e.detail -> 'old_review' ->> 'decided_by',
       decided_at = (e.detail -> 'old_review' ->> 'decided_at')::timestamptz,
       decision_note = e.detail -> 'old_review' ->> 'decision_note'
  FROM ops.audit_event e
 WHERE e.detail ->> 'policy' = 'research-team-key-namespace-fix-2026-12-25'
   AND e.action = 'review_reject'
   AND q.id = (e.detail -> 'old_review' ->> 'id')::uuid;

DELETE FROM ops.audit_event
 WHERE detail ->> 'policy' = 'research-team-key-namespace-fix-2026-12-25';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
