-- 2026-12-20 — Rollback: copa-women-relink-2026-12-20
-- Visszaállítja a 3 meccs csapat-oldalát az audit_event old_row alapján,
-- törli a policy által beszúrt reviewed aliasokat, source-refeket és
-- audit eseményeket. Alapból dry-run; írás: -v apply=true. Idempotens.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT DISTINCT ON (a.subject_id)
       a.subject_id AS match_id,
       (a.detail->'old_row'->>'home_team_id')::uuid AS old_home_team_id,
       (a.detail->'old_row'->>'away_team_id')::uuid AS old_away_team_id
  FROM ops.audit_event a
  JOIN core.match m ON m.id = a.subject_id
 WHERE a.action = 'match_team_relink'
   AND a.subject_kind = 'match'
   AND a.detail->>'policy' = 'copa-women-relink-2026-12-20'
   AND NOT EXISTS (
        SELECT 1 FROM ops.audit_event r
         WHERE r.action = 'match_team_relink_rollback'
           AND r.subject_kind = 'match'
           AND r.subject_id = a.subject_id
           AND r.detail->>'policy' = 'copa-women-relink-2026-12-20'
       )
   AND (m.home_team_id IS DISTINCT FROM (a.detail->'old_row'->>'home_team_id')::uuid
        OR m.away_team_id IS DISTINCT FROM (a.detail->'old_row'->>'away_team_id')::uuid)
 ORDER BY a.subject_id, a.created_at DESC;

\echo '== ÖSSZESÍTŐ =='
SELECT count(*) AS visszavonando_meccs FROM target;

\if :apply
WITH upd AS (
    UPDATE core.match m
       SET home_team_id = target.old_home_team_id,
           away_team_id = target.old_away_team_id,
           updated_at = now()
      FROM target
     WHERE m.id = target.match_id
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink_rollback', 'match', u.id,
       jsonb_build_object(
         'policy', 'copa-women-relink-2026-12-20',
         'reason', 'rollback: Copa noi meccsek csapat-oldalainak visszaallitasa'),
       now()
  FROM upd u;

DELETE FROM identity.alias a
 WHERE a.reviewed_by = 'cli:2026-12-20-copa'
   AND ((a.entity_id = '01a1fa59-c8a4-707c-9823-9cfe7972c1cd'::uuid AND a.alias = 'Celta Vigo')
     OR (a.entity_id = '01a25046-ff87-7712-9513-3d62fa968929'::uuid AND a.alias = 'Valencia'));

DELETE FROM identity.source_entity_ref r
 WHERE r.reviewed_by = 'cli:2026-12-20-copa'
   AND r.entity_kind = 'team'
   AND r.source_entity_id IN ('espn:133288', 'espn:21374');

DELETE FROM ops.audit_event e
 WHERE e.detail->>'policy' = 'copa-women-relink-2026-12-20'
   AND e.action IN ('match_team_relink', 'identity_alias_add', 'identity_ref_link');
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT m.id, ht.name AS home, at.name AS away
  FROM core.match m
  JOIN core.team ht ON ht.id = m.home_team_id
  JOIN core.team at ON at.id = m.away_team_id
 WHERE m.id IN ('01a28d25-35c6-75fe-b443-7a049a575253',
                '01a29233-a20e-7637-9c18-6d9f6ecdcc8d',
                '01a29233-a518-71b1-be69-e60ebe27e6d3')
 ORDER BY m.id;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
