-- 2026-12-18 — ligamx-femenil-season-data-2026-12-18 visszaállítása.
-- Csak a verseny-merge előtt futtatható (a beolvadó szezon a merge után
-- megszűnik). A standing/stat sorokat az audit old_row alapján állítja vissza.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;
\if :apply

-- 1. A beolvadó szezonba áthelyezett standing sorok visszavétele.
WITH a AS (
    SELECT DISTINCT ON (subject_id)
           subject_id AS team_id,
           detail
      FROM ops.audit_event
     WHERE action = 'standing_season_consolidation'
       AND detail->>'policy' = 'ligamx-femenil-season-data-2026-12-18'
       AND detail->>'op' = 'move'
     ORDER BY subject_id, created_at DESC
), moved_back AS (
    UPDATE core.standing st
       SET season_id = '01a20c8f-d638-7239-bed8-b500a370173c'
      FROM a
     WHERE st.season_id = '01a208e9-6ca0-744a-88ee-fe5bbcc57838'
       AND st.team_id = a.team_id
    RETURNING st.team_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'standing_season_consolidation_rollback', 'season_team', m.team_id,
       jsonb_build_object('policy', 'ligamx-femenil-season-data-2026-12-18'), now()
  FROM moved_back m;

-- 2. A törölt 5 részleges survivor standing sor visszaállítása.
WITH a AS (
    SELECT subject_id AS team_id, detail
      FROM ops.audit_event
     WHERE action = 'standing_season_consolidation'
       AND detail->>'policy' = 'ligamx-femenil-season-data-2026-12-18'
       AND detail->>'op' = 'delete_partial'
), restored AS (
    INSERT INTO core.standing (season_id, team_id, position, source_id, captured_at)
    SELECT (a.detail->'old_row'->>'season_id')::uuid,
           (a.detail->'old_row'->>'team_id')::uuid,
           (a.detail->'old_row'->>'position')::smallint,
           (a.detail->'old_row'->>'source_id')::uuid,
           (a.detail->'old_row'->>'captured_at')::timestamptz
      FROM a
    ON CONFLICT (season_id, team_id) DO NOTHING
    RETURNING team_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'standing_season_consolidation_rollback', 'season_team', r.team_id,
       jsonb_build_object('policy', 'ligamx-femenil-season-data-2026-12-18', 'op', 'restore_partial'), now()
  FROM restored r;

-- 3. A beolvadó szezonba áthelyezett season_team_stats sorok visszavétele.
WITH a AS (
    SELECT subject_id AS team_id, detail
      FROM ops.audit_event
     WHERE action = 'season_team_stats_consolidation'
       AND detail->>'policy' = 'ligamx-femenil-season-data-2026-12-18'
), moved_back AS (
    UPDATE fact.season_team_stats f
       SET season_id = '01a20c8f-d638-7239-bed8-b500a370173c'
      FROM a
     WHERE f.season_id = '01a208e9-6ca0-744a-88ee-fe5bbcc57838'
       AND f.team_id = a.team_id
       AND f.source_id = (a.detail->>'source_id')::uuid
       AND f.stat_key = a.detail->>'stat_key'
    RETURNING f.team_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'season_team_stats_consolidation_rollback', 'season_team', m.team_id,
       jsonb_build_object('policy', 'ligamx-femenil-season-data-2026-12-18'), now()
  FROM moved_back m;

\else
\echo 'DRY-RUN: nincs írás, ROLLBACK'
\endif

SELECT
  (SELECT count(*) FROM core.standing WHERE season_id = '01a208e9-6ca0-744a-88ee-fe5bbcc57838') AS surv_standing,
  (SELECT count(*) FROM fact.season_team_stats WHERE season_id = '01a208e9-6ca0-744a-88ee-fe5bbcc57838') AS surv_stats,
  (SELECT count(*) FROM core.standing WHERE season_id = '01a20c8f-d638-7239-bed8-b500a370173c') AS vict_standing,
  (SELECT count(*) FROM fact.season_team_stats WHERE season_id = '01a20c8f-d638-7239-bed8-b500a370173c') AS vict_stats;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
