-- 2026-12-20 — A tévesen Créteilbe olvasztott St Maur Lusitanos entitás leválasztása.
-- Policy: st-maur-unmerge-2026-12-20
-- HÁTTÉR: a 2026-11-21-i S26e merge a „Lusitano névváltozat" bizonyítékkal a
--   St Maur Lusitanost (01a1fa06-47b1…) és a Thionville Lusitanost is a
--   Créteil-Lusitanos entitásba olvasztotta, és reviewed aliasként Créteiről
--   oldotta fel őket. A St Maur külön francia klub (livescore:3280); a
--   Créteilen lévő 2 „St Maur Lusitanos" alias törlendő, az entitás
--   merged_into_id mezője NULL-ra állítandó, majd egy reviewed alias a saját
--   entitására kerül. A 2026-12-20-i fixture-fix már a St Maur entitásra
--   kötötte a livescore:3280 refet és az érintett meccseket.
-- HATÓKÖR: identity.alias (2 törlés + 1 új reviewed sor), core.entity
--   merged_into_id NULL, ops.audit_event.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
CREATE TEMP TABLE old_alias ON COMMIT DROP AS
SELECT a.* FROM identity.alias a
 WHERE a.entity_id='01a1e9e6-e83e-7098-aa54-a772724ebe7a'::uuid AND a.alias='St Maur Lusitanos';
DO $$
BEGIN
  IF (SELECT count(*) FROM old_alias) <> 2 THEN RAISE EXCEPTION 'elofeltetel: 2 hibas St Maur alias helyett %', (SELECT count(*) FROM old_alias); END IF;
  IF (SELECT merged_into_id FROM core.entity WHERE id='01a1fa06-47b1-7181-8201-cae07907e53f') IS DISTINCT FROM '01a1e9e6-e83e-7098-aa54-a772724ebe7a'::uuid THEN
    RAISE EXCEPTION 'elofeltetel: St Maur merged_into_id nem Creteil';
  END IF;
  IF EXISTS (SELECT 1 FROM identity.alias WHERE entity_id='01a1fa06-47b1-7181-8201-cae07907e53f' AND alias='St Maur Lusitanos') THEN
    RAISE EXCEPTION 'elofeltetel: St Maur alias mar letezik';
  END IF;
END $$;
\if :apply
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_alias_remove', 'entity', '01a1e9e6-e83e-7098-aa54-a772724ebe7a',
       jsonb_build_object('policy','st-maur-unmerge-2026-12-20','note','hibas 2026-11-21-i St Maur Lusitanos -> Creteil aliasok eltavolitasa','old_rows',(SELECT jsonb_agg(to_jsonb(x)) FROM old_alias x)), now();
DELETE FROM identity.alias a USING old_alias o WHERE a.id=o.id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'entity_unmerge_cleanup', 'entity', '01a1fa06-47b1-7181-8201-cae07907e53f',
       jsonb_build_object('policy','st-maur-unmerge-2026-12-20','note','St Maur Lusitanos kulon francia klub, a 2026-11-21-i teves Creteil merge visszaallitasa','old_row',to_jsonb(e)), now()
  FROM core.entity e WHERE e.id='01a1fa06-47b1-7181-8201-cae07907e53f';
UPDATE core.entity SET merged_into_id=NULL WHERE id='01a1fa06-47b1-7181-8201-cae07907e53f';

INSERT INTO identity.alias
  (id, entity_id, alias, lang, country_code, gender, age_group, branch, status, method, reviewed_by, reviewed_at)
SELECT gen_random_uuid(), '01a1fa06-47b1-7181-8201-cae07907e53f', 'St Maur Lusitanos', 'en', 'FR',
       'male', 'senior', 'senior', 'reviewed', 'manual_review', 'cli:2026-12-20-st-maur', now();
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_alias_add', 'entity', '01a1fa06-47b1-7181-8201-cae07907e53f',
       jsonb_build_object('policy','st-maur-unmerge-2026-12-20','alias','St Maur Lusitanos','note','saját reviewed alias visszakerulese a teves Creteil merge utan'), now();
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)'
\endif
COMMIT;
