-- 2026-12-18 — Liga MX Femenil: a 2026/27 szezon standing/stat konszolidálása
-- a verseny-merge előtt.
-- Policy: ligamx-femenil-season-data-2026-12-18
--
-- PROBLÉMA
--   A `Liga MX Femenil` (01a208e9-6c9f-76da-a452-4624f93d2191) 2026/27
--   szezonja (01a208e9-6ca0-744a-88ee-fe5bbcc57838) csak részleges: 5 standing
--   sor (Toluca, Santos Laguna, Atlas, Querétaro, Necaxa; research, 2026-11-01..06),
--   0 season_team_stats, 10 meccs (8 régi v1-import canceled + 2 Pumas duplikátum).
--   A beolvadó `Liga MX Femenil Apertura` 2026/27 szezonja
--   (01a20c8f-d638-7239-bed8-b500a370173c) teljes: 18 standing (2026-11-01..07),
--   198 season_team_stats (18 csapat × 11 kulcs, 2026-11-25), 138 meccs.
--
--   A `identity merge-competition` a beolvadó szezon meccseit átmozgatja, majd
--   törli a szezont — de a `core.standing` (FK, nincs cascade) és a
--   `fact.season_team_stats` (cascade, csendben törölné) sorait nem kezeli.
--   Ezért a standing/stat sorokat a merge előtt auditáltan át kell vinni a
--   survivor szezonba; a survivor 5 részleges standing sorát a teljes 18 soros
--   tábla váltja (mind az 5 csapat szerepel a beolvadó 18-ban, a captured_at
--   nem régebbi).
--
-- HATÓKÖR
--   core.standing (5 törlés + 18 áthelyezés)
--   fact.season_team_stats (198 áthelyezés)
--   ops.audit_event (minden érintett sorra egy sor, old_row másolattal)
--   Semmi máshoz nem nyúl.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>          (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl>  (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-18-ligamx-femenil-season-data.sql
--   (a verseny-merge előtt; a merge után a beolvadó szezon már nem létezik).

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

DO $$
DECLARE
    v_surv_comp uuid;
    v_surv_label text;
    v_vict_comp uuid;
    v_vict_label text;
    v_surv_standing int;
    v_surv_stats int;
    v_vict_standing int;
    v_vict_stats int;
    v_vict_teams int;
    v_surv_teams int;
BEGIN
    SELECT s.competition_id, s.label INTO v_surv_comp, v_surv_label
      FROM core.season s WHERE s.id = '01a208e9-6ca0-744a-88ee-fe5bbcc57838';
    SELECT s.competition_id, s.label INTO v_vict_comp, v_vict_label
      FROM core.season s WHERE s.id = '01a20c8f-d638-7239-bed8-b500a370173c';
    IF v_surv_comp IS DISTINCT FROM '01a208e9-6c9f-76da-a452-4624f93d2191'
       OR v_vict_comp IS DISTINCT FROM '01a20c8f-d628-72dd-a0fc-a3dec54a67ca'
       OR v_surv_label IS DISTINCT FROM '2026/27'
       OR v_vict_label IS DISTINCT FROM '2026/27' THEN
        RAISE EXCEPTION 'őr: a szezon-páros nem a várt (surv=%,% vict=%,%)',
            v_surv_comp, v_surv_label, v_vict_comp, v_vict_label;
    END IF;

    SELECT count(*) INTO v_surv_standing FROM core.standing
     WHERE season_id = '01a208e9-6ca0-744a-88ee-fe5bbcc57838';
    SELECT count(*) INTO v_surv_stats FROM fact.season_team_stats
     WHERE season_id = '01a208e9-6ca0-744a-88ee-fe5bbcc57838';
    SELECT count(*) INTO v_vict_standing FROM core.standing
     WHERE season_id = '01a20c8f-d638-7239-bed8-b500a370173c';
    SELECT count(*) INTO v_vict_stats FROM fact.season_team_stats
     WHERE season_id = '01a20c8f-d638-7239-bed8-b500a370173c';

    IF v_surv_standing <> 5 OR v_surv_stats <> 0
       OR v_vict_standing <> 18 OR v_vict_stats <> 198 THEN
        RAISE EXCEPTION 'őr: váratlan sor-szám (surv standing=% stats=%, vict standing=% stats=%)',
            v_surv_standing, v_surv_stats, v_vict_standing, v_vict_stats;
    END IF;

    -- A survivor összes csapata benne van a teljes 18-ban, és a beolvadó
    -- captured_at nem régebbi (a teljes tábla frissebb vagy azonos pillanatkép).
    SELECT count(*) INTO v_surv_teams FROM core.standing
     WHERE season_id = '01a208e9-6ca0-744a-88ee-fe5bbcc57838';
    IF EXISTS (
        SELECT 1 FROM core.standing s
        LEFT JOIN core.standing v
          ON v.season_id = '01a20c8f-d638-7239-bed8-b500a370173c'
         AND v.team_id = s.team_id
        WHERE s.season_id = '01a208e9-6ca0-744a-88ee-fe5bbcc57838'
          AND (v.team_id IS NULL OR v.captured_at < s.captured_at)
    ) THEN
        RAISE EXCEPTION 'őr: a survivor standing sora nem fedhető le frissebb beolvadó sorral';
    END IF;

    -- Átfedés a statokban nem lehet (a survivor-ban nincs stat).
    IF EXISTS (
        SELECT 1 FROM fact.season_team_stats d
        JOIN fact.season_team_stats s
          ON s.team_id = d.team_id AND s.source_id = d.source_id
         AND s.stat_key = d.stat_key
         AND s.season_id = '01a208e9-6ca0-744a-88ee-fe5bbcc57838'
        WHERE d.season_id = '01a20c8f-d638-7239-bed8-b500a370173c'
    ) THEN
        RAISE EXCEPTION 'őr: standing/stat kulcs-ütközés a két szezon között';
    END IF;
END $$;

\echo '== ÖSSZESÍTŐ =='
SELECT
  (SELECT count(*) FROM core.standing WHERE season_id = '01a208e9-6ca0-744a-88ee-fe5bbcc57838') AS surv_standing,
  (SELECT count(*) FROM fact.season_team_stats WHERE season_id = '01a208e9-6ca0-744a-88ee-fe5bbcc57838') AS surv_stats,
  (SELECT count(*) FROM core.standing WHERE season_id = '01a20c8f-d638-7239-bed8-b500a370173c') AS vict_standing,
  (SELECT count(*) FROM fact.season_team_stats WHERE season_id = '01a20c8f-d638-7239-bed8-b500a370173c') AS vict_stats;

\if :apply

-- 1. A survivor 5 részleges standing sorának törlése (audit old_row).
WITH old AS (
    DELETE FROM core.standing
     WHERE season_id = '01a208e9-6ca0-744a-88ee-fe5bbcc57838'
    RETURNING season_id, team_id, position, source_id, captured_at
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'standing_season_consolidation', 'season_team', o.team_id,
       jsonb_build_object(
           'policy', 'ligamx-femenil-season-data-2026-12-18',
           'op', 'delete_partial',
           'season_id', o.season_id,
           'old_row', to_jsonb(o)
       ), now()
  FROM old o;

-- 2. A beolvadó 18 standing sorának áthelyezése a survivor szezonba.
WITH old AS (
    SELECT st.*, to_jsonb(st) AS old_row
      FROM core.standing st
     WHERE st.season_id = '01a20c8f-d638-7239-bed8-b500a370173c'
     FOR UPDATE OF st
), upd AS (
    UPDATE core.standing st
       SET season_id = '01a208e9-6ca0-744a-88ee-fe5bbcc57838'
      FROM old o
     WHERE st.season_id = o.season_id AND st.team_id = o.team_id
    RETURNING st.season_id, st.team_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'standing_season_consolidation', 'season_team', u.team_id,
       jsonb_build_object(
           'policy', 'ligamx-femenil-season-data-2026-12-18',
           'op', 'move',
           'from_season_id', '01a20c8f-d638-7239-bed8-b500a370173c',
           'to_season_id', u.season_id,
           'old_row', o.old_row
       ), now()
  FROM upd u JOIN old o ON o.season_id = '01a20c8f-d638-7239-bed8-b500a370173c' AND o.team_id = u.team_id;

-- 3. A beolvadó 198 season_team_stats sorának áthelyezése a survivor szezonba.
WITH old AS (
    SELECT f.*, to_jsonb(f) AS old_row
      FROM fact.season_team_stats f
     WHERE f.season_id = '01a20c8f-d638-7239-bed8-b500a370173c'
     FOR UPDATE OF f
), upd AS (
    UPDATE fact.season_team_stats f
       SET season_id = '01a208e9-6ca0-744a-88ee-fe5bbcc57838'
      FROM old o
     WHERE f.season_id = o.season_id AND f.team_id = o.team_id
       AND f.source_id = o.source_id AND f.stat_key = o.stat_key
    RETURNING f.team_id, f.source_id, f.stat_key, f.season_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'season_team_stats_consolidation', 'season_team', u.team_id,
       jsonb_build_object(
           'policy', 'ligamx-femenil-season-data-2026-12-18',
           'from_season_id', '01a20c8f-d638-7239-bed8-b500a370173c',
           'to_season_id', u.season_id,
           'source_id', u.source_id,
           'stat_key', u.stat_key,
           'old_row', o.old_row
       ), now()
  FROM upd u JOIN old o ON o.team_id = u.team_id AND o.source_id = u.source_id
     AND o.stat_key = u.stat_key AND o.season_id = '01a20c8f-d638-7239-bed8-b500a370173c';

\else
\echo 'DRY-RUN: nincs írás, ROLLBACK'
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT
  (SELECT count(*) FROM core.standing WHERE season_id = '01a208e9-6ca0-744a-88ee-fe5bbcc57838') AS surv_standing,
  (SELECT count(*) FROM fact.season_team_stats WHERE season_id = '01a208e9-6ca0-744a-88ee-fe5bbcc57838') AS surv_stats,
  (SELECT count(*) FROM core.standing WHERE season_id = '01a20c8f-d638-7239-bed8-b500a370173c') AS vict_standing,
  (SELECT count(*) FROM fact.season_team_stats WHERE season_id = '01a20c8f-d638-7239-bed8-b500a370173c') AS vict_stats,
  (SELECT count(*) FROM ops.audit_event
    WHERE detail->>'policy' = 'ligamx-femenil-season-data-2026-12-18') AS audit_sor;

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
