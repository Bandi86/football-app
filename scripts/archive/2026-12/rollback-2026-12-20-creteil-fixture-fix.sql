-- Rollback: 2026-12-20-creteil-fixture-fix.sql
-- Policy: creteil-fixture-fix-2026-12-20
-- FIGYELEM: a Thionville Lusitanos -> Thionville CLI merge-et eloszor vissza kell
-- bontani az ops.entity_merge_archive alapjan (a most letrehozott archive sor),
-- majd ez a rollback futtathato. A korabbi (2026-11-21-i) teves merge allapotat
-- is visszaallitja.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
-- 5) Chantilly sor bontasa vissza
UPDATE fact.provenance p
   SET subject_id='01a268f5-5729-7693-9d75-6080eb06eaf4'::uuid, is_selected=false
 WHERE p.subject_kind='match' AND p.subject_id='138b054b-20eb-4181-8381-438ffb2589d9'::uuid
   AND p.observation_id IN (
     SELECT o.id FROM stage.observation o JOIN ops.source s ON s.id=o.source_id
      WHERE s.code='research' AND o.source_record_key='livescore:1844663');
DELETE FROM fact.provenance WHERE subject_kind='match' AND subject_id='138b054b-20eb-4181-8381-438ffb2589d9'::uuid;
DELETE FROM ops.publish_gate WHERE match_id='138b054b-20eb-4181-8381-438ffb2589d9'::uuid;
DELETE FROM core.match_result WHERE match_id='138b054b-20eb-4181-8381-438ffb2589d9'::uuid;
DELETE FROM core.match WHERE id='138b054b-20eb-4181-8381-438ffb2589d9'::uuid;

-- 4) Villefranche–Thionville eredmeny vissza
UPDATE core.match_result r
   SET home_ft=(e.detail->'old_row'->>'home_ft')::int,
       away_ft=(e.detail->'old_row'->>'away_ft')::int,
       home_ht=(e.detail->'old_row'->>'home_ht')::int,
       away_ht=(e.detail->'old_row'->>'away_ht')::int
  FROM ops.audit_event e
 WHERE r.match_id='01a268f5-5729-7693-9d75-6080eb06eaf4'
   AND e.action='match_result_fix' AND e.detail->>'policy'='creteil-fixture-fix-2026-12-20';

-- 3) meccs relinkek vissza
UPDATE core.match m
   SET home_team_id=(e.detail->>'old_home_team_id')::uuid,
       away_team_id=(e.detail->>'old_away_team_id')::uuid,
       updated_at=now()
  FROM ops.audit_event e
 WHERE e.action='match_team_relink' AND e.subject_kind='match' AND e.subject_id=m.id
   AND e.detail->>'policy'='creteil-fixture-fix-2026-12-20';

-- 2) refek vissza
UPDATE identity.source_entity_ref x
   SET entity_id=(e.detail->>'old_entity_id')::uuid
  FROM ops.audit_event e
 WHERE e.action='identity_ref_move' AND e.subject_kind='source_entity_ref' AND e.subject_id=x.id
   AND e.detail->>'policy'='creteil-fixture-fix-2026-12-20';
DELETE FROM identity.source_entity_ref x
 USING ops.audit_event e
 WHERE e.action='identity_ref_link' AND e.subject_kind='source_entity_ref' AND e.subject_id=x.id
   AND e.detail->>'policy'='creteil-fixture-fix-2026-12-20';

-- 1) aliasok es merged_into_id vissza
INSERT INTO identity.alias
SELECT * FROM jsonb_populate_recordset(null::identity.alias,
  (SELECT detail->'old_rows' FROM ops.audit_event
    WHERE action='identity_alias_remove' AND detail->>'policy'='creteil-fixture-fix-2026-12-20' LIMIT 1))
ON CONFLICT DO NOTHING;
UPDATE core.entity e
   SET merged_into_id=(x.detail->'old_row'->>'merged_into_id')::uuid
  FROM ops.audit_event x
 WHERE e.id='01a1fb4c-eb7c-75d9-8be0-5bb218fc3e88'
   AND x.action='entity_unmerge_cleanup' AND x.subject_id=e.id
   AND x.detail->>'policy'='creteil-fixture-fix-2026-12-20';

DELETE FROM ops.audit_event WHERE detail->>'policy'='creteil-fixture-fix-2026-12-20';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)'
\endif
COMMIT;
