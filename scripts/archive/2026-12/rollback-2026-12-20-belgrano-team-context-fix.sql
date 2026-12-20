-- 2026-12-20 — Rollback: Belgrano (Córdoba) research csapat ország-kontextus
-- visszaállítása XX-re. Policy: river-belgrano-team-context-fix-2026-12-20
-- Alapból dry-run; élesítés: -v apply=true. Idempotens.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT t.id AS team_id,
       (a.detail->'old_row'->>'country_id')::uuid AS old_country_id
  FROM ops.audit_event a
  JOIN core.team t ON t.id = a.subject_id
 WHERE a.action = 'team_context_fix'
   AND a.subject_kind = 'team'
   AND a.subject_id = '01a29233-7fad-7684-aa2a-79ced1f17e3f'::uuid
   AND a.detail->>'policy' = 'river-belgrano-team-context-fix-2026-12-20'
   AND t.country_id <> (a.detail->'old_row'->>'country_id')::uuid
 ORDER BY a.created_at DESC
 LIMIT 1;

\echo '== ÖSSZESÍTŐ =='
SELECT count(*) AS visszavonando_sor FROM target;

\if :apply
WITH upd AS (
    UPDATE core.team t
       SET country_id = target.old_country_id
      FROM target
     WHERE t.id = target.team_id
    RETURNING t.id, target.old_country_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_context_fix_rollback', 'team', u.id,
       jsonb_build_object(
         'policy', 'river-belgrano-team-context-fix-2026-12-20',
         'restored_country_code', 'XX',
         'reason', 'rollback: Belgrano (Cordoba) orszag-kontextus visszaallitasa XX-re'),
       now()
  FROM upd u;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT t.id, t.name, c.code AS country_code
  FROM core.team t
  JOIN core.country c ON c.id = t.country_id
 WHERE t.id = '01a29233-7fad-7684-aa2a-79ced1f17e3f';

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
