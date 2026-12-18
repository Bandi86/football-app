-- 2026-12-18 — Serie A Women 2026/27: rossz nemű (férfi) Como 1907 tabella-sor
-- eltávolítása. Policy: serie-a-women-standings-fix-2026-12-18.
--
-- PROBLÉMA
--   A `core.standing` 2026/27-es Serie A Women táblájában a 2026-11-15 15:00-kor
--   rögzített sor a férfi `Como 1907` entitásra (`01a1fa06-03b0-77ae-9517-ff20f064071b`)
--   mutat, holott a női liga tabellájában a női `Calcio Como 1907 (W)`
--   (`01a1fc04-b095-709d-a976-0cfdecd9c666`) szerepel. Ugyanarra a szezonra a
--   helyes női sor frissebb (2026-11-22 15:00, 5. hely) már létezik, ezért a
--   férfi sor nem relinkelhető (PK ütközés lenne), hanem törlendő.
--
-- HATÓKÖR
--   Pontosan 1 `core.standing` sor törlése audit `old_row`-nal; a férfi
--   entitás/mezsek érintetlenek. A Parma/Napoli névvariáns entitások merge-ét
--   az audited `identity merge-team --via-alias` végezte (`ops.entity_merge_archive`).
--
-- FUTTATÁS: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 [-v apply=true] -f <ez>
-- VISSZAÁLLÍTÁS: scripts/archive/2026-12/rollback-2026-12-18-serie-a-women-standings-fix.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

DO $$
DECLARE
    v_bad int;
    v_good int;
BEGIN
    SELECT count(*) INTO v_bad
      FROM core.standing s
      JOIN core.season se ON se.id = s.season_id
      JOIN core.competition c ON c.id = se.competition_id
      JOIN core.team t ON t.id = s.team_id
     WHERE c.name = 'Serie A Women' AND se.label = '2026/27'
       AND s.season_id = '01a24658-8c69-73ae-8873-22e661c18f37'
       AND s.team_id = '01a1fa06-03b0-77ae-9517-ff20f064071b'
       AND s.position = 5
       AND s.captured_at = '2026-11-15 15:00:00+01'::timestamptz
       AND t.gender = 'male';
    SELECT count(*) INTO v_good
      FROM core.standing s
      JOIN core.team t ON t.id = s.team_id
     WHERE s.season_id = '01a24658-8c69-73ae-8873-22e661c18f37'
       AND s.team_id = '01a1fc04-b095-709d-a976-0cfdecd9c666'
       AND s.position = 5
       AND s.captured_at = '2026-11-22 15:00:00+01'::timestamptz
       AND t.gender = 'female';
    RAISE NOTICE 'PRE-CHECK: torlendo ferfi sor = %, helyes noi sor = %', v_bad, v_good;
    IF v_bad <> 1 OR v_good <> 1 THEN
        RAISE EXCEPTION 'Serie A Women standing elofeltetel nem teljesul (bad=%, good=%)', v_bad, v_good;
    END IF;
END $$;

WITH old AS (
    DELETE FROM core.standing s
     WHERE s.season_id = '01a24658-8c69-73ae-8873-22e661c18f37'
       AND s.team_id = '01a1fa06-03b0-77ae-9517-ff20f064071b'
       AND s.position = 5
       AND s.captured_at = '2026-11-15 15:00:00+01'::timestamptz
    RETURNING s.season_id, s.team_id, s.position, s.source_id, s.captured_at
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'standing_team_cleanup', 'season_team', o.team_id,
       jsonb_build_object(
           'policy', 'serie-a-women-standings-fix-2026-12-18',
           'op', 'delete_wrong_gender',
           'reason', 'Serie A Women 2026/27: férfi Como 1907 sor a női tabellában; a helyes női Calcio Como 1907 (W) sor frissebb (2026-11-22)',
           'season_id', o.season_id,
           'old_row', to_jsonb(o)
       ), now()
  FROM old o;

DO $$
DECLARE
    v_left int;
BEGIN
    SELECT count(*) INTO v_left
      FROM core.standing s
      JOIN core.season se ON se.id = s.season_id
      JOIN core.competition c ON c.id = se.competition_id
      JOIN core.team t ON t.id = s.team_id
     WHERE c.name = 'Serie A Women' AND se.label = '2026/27'
       AND t.name = 'Como 1907' AND t.gender = 'male';
    RAISE NOTICE 'POST-CHECK: ferfi Como 1907 sor a noi Serie A tabellaban = %', v_left;
    IF v_left <> 0 THEN
        RAISE EXCEPTION 'ferfi Como 1907 sor maradt a noi tabellaban: %', v_left;
    END IF;
END $$;

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
