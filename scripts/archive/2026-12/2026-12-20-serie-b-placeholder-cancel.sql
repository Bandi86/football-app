-- 2026-12-20 — Brazil Serie B 2026-11-28 TBD Home–TBD Away placeholder leállítása.
-- Policy: serie-b-placeholder-cancel-2026-12-20
-- HÁTTÉR: az ESPN 401932610/401932611 mérkőzés-azonosítókat a research előbb
--   Brazil Serie B-ként, TBD csapatokkal hozta létre (2026-11-28 20:00), majd
--   ugyanezek az ID-k NCAAM Soccer meccsekként jelentek meg (SMU–Wisconsin,
--   Georgetown–UCLA, 11-28/29). A Serie B placeholder nem valódi fixture; a
--   valódi NCAAM sorok megvannak. A sort canceled + duplicate_placeholder
--   jelöléssel leállítjuk (nem töröljük, az audit és a provenance megmarad).
-- HATÓKÖR: 1 core.match status/duplicate_placeholder + 1 audit_event.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
DO $$
BEGIN
  IF (SELECT count(*) FROM core.match WHERE id='01a220da-e276-7135-8e1b-246d9ccddf21'
        AND status='scheduled' AND duplicate_placeholder=false) <> 1 THEN
    RAISE EXCEPTION 'elofeltetel: a Serie B placeholder nem a vart allapotban van';
  END IF;
END $$;
\if :apply
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'duplicate_fixture_cancel', 'match', m.id,
       jsonb_build_object('policy','serie-b-placeholder-cancel-2026-12-20',
         'reason','ESPN 401932610/401932611 teves Brazil Serie B TBD placeholder; a valodi esemeny NCAAM Soccer (SMU–Wisconsin, Georgetown–UCLA)',
         'old_row', to_jsonb(m)), now()
  FROM core.match m WHERE m.id='01a220da-e276-7135-8e1b-246d9ccddf21';
UPDATE core.match SET status='canceled', duplicate_placeholder=true, updated_at=now()
 WHERE id='01a220da-e276-7135-8e1b-246d9ccddf21';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)'
\endif
COMMIT;
