-- 2026-12-20 — Rollback: daily-team-context-fix-2026-12-20
-- Visszaállítja a 4 érintett core.team sor country_id/gender/age_group/branch
-- mezőjét az audit_event old_row másolatából. Alapból dry-run; írás: -v apply=true.
-- Idempotens. Ha a későbbi merge-team már beolvasta az entitást, előbb a merge-et
-- kell visszaállítani az ops.entity_merge_archive-ból, különben a core.team sor
-- nem létezik és a rollback nem talál célt.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT DISTINCT ON (a.subject_id)
       a.subject_id AS team_id,
       (a.detail->'old_row'->>'country_id')::uuid AS old_country_id,
       a.detail->'old_row'->>'gender' AS old_gender,
       a.detail->'old_row'->>'age_group' AS old_age_group,
       a.detail->'old_row'->>'branch' AS old_branch
  FROM ops.audit_event a
  JOIN core.team t ON t.id = a.subject_id
 WHERE a.action = 'team_context_fix'
   AND a.subject_kind = 'team'
   AND a.detail->>'policy' = 'daily-team-context-fix-2026-12-20'
   AND NOT EXISTS (
        SELECT 1 FROM ops.audit_event r
         WHERE r.action = 'team_context_fix_rollback'
           AND r.subject_kind = 'team'
           AND r.subject_id = a.subject_id
           AND r.detail->>'policy' = 'daily-team-context-fix-2026-12-20'
       )
   AND (t.country_id IS DISTINCT FROM (a.detail->'old_row'->>'country_id')::uuid
        OR t.gender IS DISTINCT FROM (a.detail->'old_row'->>'gender')
        OR t.age_group IS DISTINCT FROM (a.detail->'old_row'->>'age_group')
        OR t.branch IS DISTINCT FROM (a.detail->'old_row'->>'branch'))
 ORDER BY a.subject_id, a.created_at DESC;

\echo '== ÖSSZESÍTŐ =='
SELECT count(*) AS visszavonando_sor FROM target;

\if :apply
WITH upd AS (
    UPDATE core.team t
       SET country_id = target.old_country_id,
           gender = target.old_gender,
           age_group = target.old_age_group,
           branch = target.old_branch
      FROM target
     WHERE t.id = target.team_id
    RETURNING t.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_context_fix_rollback', 'team', u.id,
       jsonb_build_object(
         'policy', 'daily-team-context-fix-2026-12-20',
         'reason', 'rollback: csapat-kontextus/orszag visszaallitasa az audit old_row alapjan'),
       now()
  FROM upd u;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT t.id, t.name, c.code AS country_code, t.gender, t.age_group, t.branch
  FROM core.team t
  LEFT JOIN core.country c ON c.id = t.country_id
 WHERE t.id IN ('01a20d49-ed1f-7315-b028-6c433883eff3',
                '01a1f39f-a3e4-7427-b5d1-96a4776e3d97',
                '01a1f39f-a3e5-735b-8256-4c7ef867ce95',
                '01a29233-9ef5-758b-a197-23591485ce7d')
 ORDER BY t.name;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
