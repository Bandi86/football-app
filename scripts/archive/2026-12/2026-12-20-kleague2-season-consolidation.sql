-- 2026-12-20 — K League 2 2026: a 2026/27 címkével importált mérkőzések
-- áthelyezése a kanonikus 2026 szezonba (a K League 2 naptári éves verseny).
-- Policy: kleague2-season-consolidation-2026-12-20
-- HATÓKÖR: 2026/27 szezon összes mérkőzésének season_id átkötése 2026-ra.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
CREATE TEMP TABLE cfg ON COMMIT DROP AS
SELECT '01a1fa06-862d-7191-8bef-7f8f208dafd9'::uuid AS comp,
       '01a25a1c-fe71-7239-b0f5-b6bff42f11e7'::uuid AS target_season,
       '01a1fa06-862d-7191-8bef-7f90290cb471'::uuid AS source_season;
DO $$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM core.match m, cfg c
   WHERE m.competition_id=c.comp AND m.season_id=c.source_season;
  IF n = 0 THEN RAISE EXCEPTION 'elofeltetel: nincs athelyezendo meccs'; END IF;
  IF NOT EXISTS (SELECT 1 FROM core.season s, cfg c WHERE s.id=c.target_season AND s.competition_id=c.comp AND s.label='2026') THEN
    RAISE EXCEPTION 'elofeltetel: cel szezon nem talalhato';
  END IF;
END $$;
\if :apply
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_season_consolidate', 'match', m.id,
       jsonb_build_object('policy','kleague2-season-consolidation-2026-12-20',
                          'old_season_id', m.season_id, 'new_season_id', c.target_season), now()
  FROM core.match m, cfg c WHERE m.competition_id=c.comp AND m.season_id=c.source_season;
UPDATE core.match m SET season_id=c.target_season, updated_at=now()
  FROM cfg c WHERE m.competition_id=c.comp AND m.season_id=c.source_season;
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
