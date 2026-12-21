-- 2026-12-20 — Wellington Phoenix research entitás országának javítása NZ-re,
-- majd footballctl identity merge-team a v1 entitásba.
-- Policy: wellington-country-fix-2026-12-20
--
-- HÁTTÉR
--   Az A-League Men 2026/27 tabellán két Wellington Phoenix entitás szerepelt:
--   a v1 entitás (01a25f8f-1195-72dd-a8c4-a8c31e4d225f, NZ) és a research
--   entitás (01a1fc04-8610-7324-aabe-3b0cdca47ab3, tévesen AU). A merge-team
--   országkülönbség miatt elutasította az egyesítést; ez a script a research
--   entitás country_id-ját NZ-re állítja, hogy a CLI merge elvégezhető legyen.
--
-- HATÓKÖR
--   * 1 core.team.country_id frissítés auditált old_row másolattal.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
--   majd: ./rust/target/debug/footballctl identity merge-team \
--         --from 01a1fc04-8610-7324-aabe-3b0cdca47ab3 \
--         --to 01a25f8f-1195-72dd-a8c4-a8c31e4d225f --via-alias "..." --apply
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-wellington-country-fix.sql
--   (a CLI merge után előbb a merge visszabontása szükséges)

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

DO $$
DECLARE nz uuid; n integer;
BEGIN
  SELECT id INTO nz FROM core.country WHERE code='NZ' LIMIT 1;
  IF nz IS NULL THEN RAISE EXCEPTION 'elofeltetel: NZ orszag nem talalhato'; END IF;
  SELECT count(*) INTO n FROM core.team t JOIN core.country c ON c.id=t.country_id
   WHERE t.id='01a1fc04-8610-7324-aabe-3b0cdca47ab3' AND c.code='AU';
  IF n <> 1 THEN RAISE EXCEPTION 'elofeltetel: a research Wellington Phoenix entitas nem AU orszaggal all'; END IF;
END $$;

\if :apply
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_fix', 'team', t.id,
       jsonb_build_object('policy','wellington-country-fix-2026-12-20',
                          'note','Wellington Phoenix (NZ) research entitas teves AU orszagkodjanak javitasa NZ-re az A-League entitas-merge elott',
                          'old_row',to_jsonb(t)), now()
  FROM core.team t WHERE t.id='01a1fc04-8610-7324-aabe-3b0cdca47ab3';

UPDATE core.team
   SET country_id=(SELECT id FROM core.country WHERE code='NZ' LIMIT 1)
 WHERE id='01a1fc04-8610-7324-aabe-3b0cdca47ab3';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
