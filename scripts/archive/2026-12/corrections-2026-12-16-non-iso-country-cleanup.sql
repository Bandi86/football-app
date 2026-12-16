-- 2026-12-16 — nem ISO országkódok megszüntetése (IND/KSA/ROM/TAI).
-- Policy: non-iso-country-cleanup-2026-12-16
-- A törzsben maradt 3+1 betűs kódok csak elírt változatok: IND=IN, KSA=SA,
-- ROM=RO, TAI=TW. A hivatkozó csapatok átkötése után a sorok törölhetők.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
-- 1) Rajasthan United IND -> IN
WITH old AS (
  SELECT t.id, to_jsonb(t) old_row FROM core.team t JOIN core.country c ON c.id=t.country_id
   WHERE c.code='IND'
), upd AS (
  UPDATE core.team t SET country_id=(SELECT id FROM core.country WHERE code='IN')
    FROM old o WHERE t.id=o.id RETURNING t.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(),'cli','team_country_correction','team',u.id,
  jsonb_build_object('policy','non-iso-country-cleanup-2026-12-16','from_cc','IND','to_cc','IN',
    'evidence','Rajasthan United indiai klub','old_row',o.old_row), now()
  FROM upd u JOIN old o ON o.id=u.id;
-- 2) Al Nassr KSA -> SA
WITH old AS (
  SELECT t.id, to_jsonb(t) old_row FROM core.team t JOIN core.country c ON c.id=t.country_id
   WHERE c.code='KSA'
), upd AS (
  UPDATE core.team t SET country_id=(SELECT id FROM core.country WHERE code='SA')
    FROM old o WHERE t.id=o.id RETURNING t.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(),'cli','team_country_correction','team',u.id,
  jsonb_build_object('policy','non-iso-country-cleanup-2026-12-16','from_cc','KSA','to_cc','SA',
    'evidence','Al Nassr szaúdi klub','old_row',o.old_row), now()
  FROM upd u JOIN old o ON o.id=u.id;
-- 3) a már hivatkozás nélküli sorok törlése
DO $$
DECLARE v int;
BEGIN
  SELECT count(*) INTO v FROM core.country c
   WHERE c.code IN ('IND','KSA','ROM','TAI')
     AND (EXISTS (SELECT 1 FROM core.team t WHERE t.country_id=c.id)
       OR EXISTS (SELECT 1 FROM core.entity e WHERE e.country_id=c.id)
       OR EXISTS (SELECT 1 FROM core.competition k WHERE k.country_id=c.id));
  IF v > 0 THEN RAISE EXCEPTION 'MEGÁLLVA: % országsor még hivatkozott', v; END IF;
END $$;
\if :apply
WITH del AS (
  DELETE FROM core.country WHERE code IN ('IND','KSA','ROM','TAI') RETURNING code
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(),'cli','country_row_removed','country',gen_random_uuid(),
  jsonb_build_object('policy','non-iso-country-cleanup-2026-12-16','code',d.code,
    'reason','nem ISO kód; a hivatkozó csapatok IN/SA/RO/TW-re átkötve'), now() FROM del d;
SELECT code, name FROM core.country WHERE length(code)<>2 AND code NOT LIKE 'GB-%' ORDER BY 1;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
