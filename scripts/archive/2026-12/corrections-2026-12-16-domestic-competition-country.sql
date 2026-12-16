-- 2026-12-16 — NULL országú HAZAI versenyek besorolása (a nemzetköziek már XX-en).
--
-- Policy: domestic-competition-country-2026-12-16
-- Minden sor mellett a bizonyíték: vagy testvér-verseny ugyanazzal a névvel
-- (és annak már jó országkódja), vagy a verseny neve + a meccseiben szereplő
-- csapatok országa. Semmi sincs kitalálva: ha nincs ilyen támasz, a sor NULL marad.
--
-- Őr: csak NULL országú sor írható; második futás 0 UPDATE / 0 audit.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT * FROM (VALUES
  -- Elite One: kameruni élvonal; az 56 meccsében minden csapat CM.
  ('01a1e3ba-3b69-7141-a6a9-31e014491bde'::uuid, 'CM',
   'kameruni Elite One; az 56 meccs csapatai mind CM'),
  -- Skót Ligakupa; testvér skót versenyek GB-SCT, a csapatok GB.
  ('01a26e1c-2f1a-716a-ad0c-e307a5471264', 'GB-SCT',
   'skót Ligakupa; testvér: Scottish Premiership/Championship GB-SCT'),
  -- Angol Ligakupa (Carabao Cup).
  ('01a27867-4b6e-715f-baae-2c1fe92eb72f', 'GB-ENG',
   'angol Ligakupa; testvér angol versenyek GB-ENG'),
  -- Olasz Serie C csoportok; testvér: Serie C / Serie C - A csoport IT.
  ('01a1e3ba-3bd0-71c4-917c-590494a172a1', 'IT',
   'Serie C B csoport; testvér: Serie C (IT, 21831 meccs)'),
  ('01a1e3ba-3bd5-72bf-a07a-a452d6a660c5', 'IT',
   'Serie C C csoport; testvér: Serie C (IT, 21831 meccs)'),
  -- Copa Colombia 2. szakasz; testvér CO.
  ('01a1e896-0059-755c-b375-1a50105a91a9', 'CO',
   'Copa Colombia második szakasz; testvér: Copa Colombia (CO, 51 meccs)'),
  -- Copa Sudamericana rájátszás: nemzetközi (CONMEBOL), testvér XX.
  ('01a1fb68-fdc2-7031-be2f-42761bcd1872', 'XX',
   'Copa Sudamericana play off; testvér: Copa Sudamericana (XX)'),
  -- Torneo Federal osztályozó; testvér AR.
  ('01a1e895-fbcd-7593-9ec6-889c039f7637', 'AR',
   'Torneo Federal osztályozó; testvér: Torneo Federal A (AR, 1142 meccs)'),
  -- Mocambola: mozambiki élvonal; testvér MZ.
  ('01a1e896-009d-7338-822b-d8d0060cb866', 'MZ',
   'mozambiki Mocambola; testvér: Mocambola (MZ)'),
  -- ABFA Premier League: Antigua és Barbuda; testvér AG.
  ('01a1e3ba-3b64-7074-97a7-02ebfec25eb7', 'AG',
   'ABFA = Antigua and Barbuda FA; testvér: ABFA Premier League (AG)'),
  -- Kings Cup - Italy; testvér IT.
  ('01a1e3ba-3bda-70db-93b9-b3ff9c2d6c30', 'IT',
   'Kings Cup - Italy; testvér: Kings Cup - Italy (IT, 6 meccs)'),
  -- Kings Cup thaiföldi kiírás (2 duplikált sor, mindkettő 0 meccses).
  ('01a1e896-039a-7203-bbe2-be2c5f086f6e', 'TH',
   'thaiföldi Kings Cup; a verseny neve mondja meg az országot'),
  ('01a1e8a1-df79-7797-adb9-aaa1ccfa0f94', 'TH',
   'thai Kings Cup; a verseny neve mondja meg az országot'),
  -- USL Championship rájátszás; testvér US.
  ('01a1e896-013f-759a-9f8c-9b2708bb5d8b', 'US',
   'USL Championship play off; testvér: USL Championship (US, 5790 meccs)'),
  ('01a1e8a1-dd85-75db-9d79-8190bba6cb48', 'US',
   'USL Championship play offs (duplikált sor); testvér: USL Championship (US, 5790 meccs)'),
  -- Felkészülési mérkőzés = barátságos, nemzetközi; testvér Friendlies XX.
  ('01a1e896-0156-72ef-987a-1716c2e8a3c4', 'XX',
   'felkészülési/barátságos mérkőzés; testvér: Friendlies (XX)'),
  -- UEFA U19 női Eb-selejtező B-liga: nemzetközi.
  ('01a20c41-0fce-71bc-9018-8d4c70e9f395', 'XX',
   'UEFA U19 női Eb-selejtező; nemzeti-válogatott sorozat')
) AS t(id, new_cc, evidence);

SELECT count(*) AS cel_sor, sum(CASE WHEN c.country_id IS NULL THEN 1 ELSE 0 END) AS meg_irhato
  FROM target t JOIN core.competition c ON c.id = t.id;
SELECT t.new_cc, count(*) FROM target t JOIN core.competition c ON c.id=t.id
 WHERE c.country_id IS NULL GROUP BY 1 ORDER BY 1;
-- Ha bármelyik cél-sor nem NULL országú, álljunk meg.
DO $$
DECLARE v int;
BEGIN
  -- Idempotencia: ha egy cél-sor már nem NULL, akkor csak a szándékolt ország
  -- lehet rajta; minden más érték ütközés.
  SELECT count(*) INTO v
    FROM target t JOIN core.competition c ON c.id = t.id
   WHERE c.country_id IS NOT NULL
     AND c.country_id <> (SELECT id FROM core.country WHERE code = t.new_cc);
  IF v > 0 THEN RAISE EXCEPTION 'ÜTKÖZÉS: % cél-sor más országú', v; END IF;
END $$;

\if :apply
WITH old AS (
  SELECT c.id, t.new_cc, t.evidence, to_jsonb(c) AS old_row
    FROM target t JOIN core.competition c ON c.id = t.id
   WHERE c.country_id IS NULL
), upd AS (
  UPDATE core.competition c
     SET country_id = (SELECT id FROM core.country WHERE code = o.new_cc)
    FROM old o WHERE c.id = o.id
  RETURNING c.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'competition_country_fix', 'competition', u.id,
       jsonb_build_object('policy', 'domestic-competition-country-2026-12-16',
                          'from_cc', 'NULL', 'to_cc', o.new_cc, 'evidence', o.evidence,
                          'old_row', o.old_row),
       now()
  FROM upd u JOIN old o ON o.id = u.id;

SELECT count(*) AS audit_sor FROM ops.audit_event
 WHERE detail->>'policy' = 'domestic-competition-country-2026-12-16';
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
