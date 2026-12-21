-- 2026-12-20 — MLS 2026: két XX (Nemzetközi) országgal importált klub országának
-- javítása US-re, hogy a duplikált entitások egyesíthetők legyenek.
-- Policy: mls-country-fix-2026-12-20
--
-- HÁTTÉR
--   A 2026-os MLS tabellaellenőrzésnél a research (ESPN/fm) forrásból származó
--   LAFC (8 meccs) és St. Louis CITY SC (4 meccs) entitás XX országgal jött létre,
--   míg a klubok kanonikus entitásai (Los Angeles FC, St. Louis City) US országgal
--   szerepelnek. A fordítás/kupa-meccsek is ugyanezekhez a klubokhoz tartoznak.
--
-- HATÓKÖR
--   * core.team.country_id: 2 sor átállítása XX -> US;
--   * ops.audit_event: 2 db team_country_fix sor.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-mls-country-fix.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE fix_team (
  team_id uuid PRIMARY KEY,
  new_country_id uuid,
  old_country_id uuid,
  label text
) ON COMMIT DROP;

INSERT INTO fix_team (team_id, new_country_id, label)
SELECT t.id, c.id, 'MLS 2026 XX -> US: ' || t.name
  FROM core.team t
  JOIN core.country c ON c.code = 'US'
 WHERE t.name IN ('LAFC', 'St. Louis CITY SC')
   AND t.country_id = (SELECT id FROM core.country WHERE code = 'XX');

UPDATE fix_team f SET old_country_id = t.country_id
  FROM core.team t WHERE t.id = f.team_id;

DO $$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM fix_team;
  IF n <> 2 THEN RAISE EXCEPTION 'elofeltetel: 2 XX orszagu csapat varhato, talalt: %', n; END IF;
END $$;

\if :apply
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_fix', 'team', f.team_id,
       jsonb_build_object('policy','mls-country-fix-2026-12-20',
                          'label', f.label,
                          'old_country_id', f.old_country_id,
                          'new_country_id', f.new_country_id),
       now()
  FROM fix_team f;

UPDATE core.team t
   SET country_id = f.new_country_id
  FROM fix_team f
 WHERE t.id = f.team_id;
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
