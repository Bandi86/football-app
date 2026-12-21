-- Rollback: 2026-12-20-research-team-identity-fix.sql
-- Policy: research-team-identity-fix-2026-12-20
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
-- 1) meccs atkotetesek visszaallitasa
UPDATE core.match m
   SET home_team_id = (e.detail->>'old_home_team_id')::uuid,
       away_team_id = (e.detail->>'old_away_team_id')::uuid,
       updated_at = now()
  FROM ops.audit_event e
 WHERE e.action='match_team_relink' AND e.subject_kind='match' AND e.subject_id=m.id
   AND e.detail->>'policy'='research-team-identity-fix-2026-12-20';
-- 2) Coton provenance visszaallitasa
INSERT INTO fact.provenance
SELECT * FROM jsonb_populate_recordset(null::fact.provenance,
  (SELECT detail->'removed_provenance' FROM ops.audit_event
    WHERE action='provenance_unlink' AND subject_kind='match'
      AND subject_id='01a23573-a9bc-77c1-b67b-2cba64262dd4'
      AND detail->>'policy'='research-team-identity-fix-2026-12-20' LIMIT 1))
ON CONFLICT DO NOTHING;
-- 3) orszag javitasok visszaallitasa
UPDATE core.team t SET country_id = (e.detail->'old_row'->>'country_id')::uuid
  FROM ops.audit_event e
 WHERE e.action='team_context_fix' AND e.subject_kind='team' AND e.subject_id=t.id
   AND e.detail->>'policy'='research-team-identity-fix-2026-12-20';
-- 4) Charlotte ref vissza
UPDATE identity.source_entity_ref r
   SET entity_id='01a1f9ee-18f9-721f-b702-48258525982c'
 WHERE r.entity_kind='team' AND r.source_id=(SELECT id FROM ops.source WHERE code='research')
   AND r.source_entity_id='espn:5628';
-- 5) uj refek, csapatok, entitasok torlese
DELETE FROM identity.source_entity_ref r
 USING ops.audit_event e
 WHERE e.action='identity_ref_link' AND e.subject_kind='source_entity_ref' AND e.subject_id=r.id
   AND e.detail->>'policy'='research-team-identity-fix-2026-12-20';
DELETE FROM core.team WHERE id IN (SELECT subject_id FROM ops.audit_event
   WHERE action='entity_create' AND detail->>'policy'='research-team-identity-fix-2026-12-20');
DELETE FROM core.entity WHERE id IN (SELECT subject_id FROM ops.audit_event
   WHERE action='entity_create' AND detail->>'policy'='research-team-identity-fix-2026-12-20');
DELETE FROM ops.audit_event WHERE detail->>'policy'='research-team-identity-fix-2026-12-20';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)'
\endif
COMMIT;
