-- 2026-12-20 — A 2026-07-28-i Kolding IF W–Fortuna Hjoerring W 2-6 meccs
-- átmozgatása a Kvindeliga 2026/27-ből az A-Liga 2026/27 versenybe.
-- Policy: a-liga-move-unmatched-2026-12-20
-- HÁTTÉR: a dán női élvonal 2026/27-től A-Liga; a v1 Kvindeliga importból
--   egyetlen nem duplikált, 07-28-i meccs maradt (a többi 18 duplikátum a
--   dedupe pair-ekkel archiválva). A csapatok már az A-Liga entitásokra
--   merge-elve (Fortuna Hjoerring W), így a meccs az A-Liga szezonjába kerül.
-- HATÓKÖR: 1 core.match competition_id/season_id + 1 audit_event.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
DO $$
BEGIN
  IF (SELECT count(*) FROM core.match WHERE id='01a25586-2a69-76bf-88e3-214591dcfb0f'
        AND competition_id='01a24667-3733-7465-8d1f-06b1db558a27'
        AND season_id='01a24667-b169-70d5-9a2b-4d4a3534ef99') <> 1 THEN
    RAISE EXCEPTION 'elofeltetel: a 07-28-i Kvindeliga meccs nem a vart allapotban van';
  END IF;
  IF EXISTS (SELECT 1 FROM core.match WHERE id='01a25586-2a69-76bf-88e3-214591dcfb0f'
        AND competition_id='01a1fb22-2740-7277-b67e-f020741a1cd7') THEN
    RAISE EXCEPTION 'elofeltetel: a meccs mar az A-Ligaban van';
  END IF;
END $$;
\if :apply
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_competition_move', 'match', m.id,
       jsonb_build_object('policy','a-liga-move-unmatched-2026-12-20',
         'note','2026-07-28 Kolding IF W–Fortuna Hjoerring W 2-6 atvezetese a Kvindeliga 2026/27-bol az A-Liga 2026/27-be (dan noi elvonal 2026/27-tol A-Liga)',
         'old_row', to_jsonb(m)), now()
  FROM core.match m WHERE m.id='01a25586-2a69-76bf-88e3-214591dcfb0f';
UPDATE core.match
   SET competition_id='01a1fb22-2740-7277-b67e-f020741a1cd7',
       season_id='01a1fb22-2740-7277-b67e-f02100554d1b', updated_at=now()
 WHERE id='01a25586-2a69-76bf-88e3-214591dcfb0f';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)'
\endif
COMMIT;
