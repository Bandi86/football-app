-- 2026-12-20 — Rollback: tenerife-b-reserve-relink-2026-12-20
-- Visszaállítja a Tenerife B aliasok entitását és a 2026-12-20-i meccs hazai
-- oldalát az audit_event old_row másolataiból, majd törli a policy audit
-- eseményeit. Alapból dry-run; írás: -v apply=true. Idempotens.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE alias_target ON COMMIT DROP AS
SELECT DISTINCT ON (a.subject_id)
       a.subject_id AS alias_id,
       (a.detail->'old_row'->>'entity_id')::uuid AS old_entity_id
  FROM ops.audit_event a
  JOIN identity.alias al ON al.id = a.subject_id
 WHERE a.action = 'alias_entity_move'
   AND a.subject_kind = 'alias'
   AND a.detail->>'policy' = 'tenerife-b-reserve-relink-2026-12-20'
   AND NOT EXISTS (
        SELECT 1 FROM ops.audit_event r
         WHERE r.action = 'alias_entity_move_rollback'
           AND r.subject_kind = 'alias'
           AND r.subject_id = a.subject_id
           AND r.detail->>'policy' = 'tenerife-b-reserve-relink-2026-12-20'
       )
   AND al.entity_id IS DISTINCT FROM (a.detail->'old_row'->>'entity_id')::uuid
 ORDER BY a.subject_id, a.created_at DESC;

CREATE TEMP TABLE match_target ON COMMIT DROP AS
SELECT DISTINCT ON (a.subject_id)
       a.subject_id AS match_id,
       (a.detail->'old_row'->>'home_team_id')::uuid AS old_home_team_id,
       (a.detail->'old_row'->>'away_team_id')::uuid AS old_away_team_id
  FROM ops.audit_event a
  JOIN core.match m ON m.id = a.subject_id
 WHERE a.action = 'match_team_relink'
   AND a.subject_kind = 'match'
   AND a.detail->>'policy' = 'tenerife-b-reserve-relink-2026-12-20'
   AND NOT EXISTS (
        SELECT 1 FROM ops.audit_event r
         WHERE r.action = 'match_team_relink_rollback'
           AND r.subject_kind = 'match'
           AND r.subject_id = a.subject_id
           AND r.detail->>'policy' = 'tenerife-b-reserve-relink-2026-12-20'
       )
   AND m.home_team_id IS DISTINCT FROM (a.detail->'old_row'->>'home_team_id')::uuid
 ORDER BY a.subject_id, a.created_at DESC;

\echo '== ÖSSZESÍTŐ =='
SELECT (SELECT count(*) FROM alias_target) AS visszavonando_alias,
       (SELECT count(*) FROM match_target) AS visszavonando_meccs;

\if :apply
WITH upd AS (
    UPDATE identity.alias a
       SET entity_id = target.old_entity_id
      FROM alias_target target
     WHERE a.id = target.alias_id
    RETURNING a.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'alias_entity_move_rollback', 'alias', u.id,
       jsonb_build_object(
         'policy', 'tenerife-b-reserve-relink-2026-12-20',
         'reason', 'rollback: Tenerife B alias visszaallitasa a senior entitasra'),
       now()
  FROM upd u;

WITH upd AS (
    UPDATE core.match m
       SET home_team_id = target.old_home_team_id,
           away_team_id = target.old_away_team_id,
           updated_at = now()
      FROM match_target target
     WHERE m.id = target.match_id
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink_rollback', 'match', u.id,
       jsonb_build_object(
         'policy', 'tenerife-b-reserve-relink-2026-12-20',
         'reason', 'rollback: Tenerife B meccs hazai oldalanak visszaallitasa'),
       now()
  FROM upd u;

DELETE FROM ops.audit_event e
 WHERE e.detail->>'policy' = 'tenerife-b-reserve-relink-2026-12-20'
   AND e.action IN ('alias_entity_move', 'match_team_relink');
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT a.id, a.entity_id, a.alias, a.status
  FROM identity.alias a
 WHERE a.alias IN ('Tenerife B', 'tenerife b')
 ORDER BY a.entity_id, a.alias, a.status;

SELECT m.id, m.home_team_id, ht.name AS home, at.name AS away
  FROM core.match m
  JOIN core.team ht ON ht.id = m.home_team_id
  JOIN core.team at ON at.id = m.away_team_id
 WHERE m.id = '01a29228-59bb-7168-89ba-d00b24ce521f';

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
