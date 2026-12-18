-- 2026-12-18 — pumas-ligamx-femenil-country-2026-12-18 visszaállítása.
-- Figyelem: a csapat- és verseny-merge-ek előtt futtatandó; a merge-ek után
-- előbb az ops.entity_merge_archive alapján a merge-eket kell visszabontani.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
-- verseny országa
WITH a AS (
  SELECT * FROM ops.audit_event
   WHERE action = 'competition_country_correction'
     AND detail->>'policy' = 'pumas-ligamx-femenil-country-2026-12-18'
), upd AS (
  UPDATE core.competition c SET country_id = (a.detail->'old_row'->>'country_id')::uuid
    FROM a WHERE c.id = a.subject_id RETURNING c.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'competition_country_correction_rollback', 'competition', u.id,
       jsonb_build_object('policy', 'pumas-ligamx-femenil-country-2026-12-18'), now()
  FROM upd u;
-- csapat országa
WITH a AS (
  SELECT * FROM ops.audit_event
   WHERE action = 'team_country_correction'
     AND detail->>'policy' = 'pumas-ligamx-femenil-country-2026-12-18'
), upd AS (
  UPDATE core.team t SET country_id = (a.detail->'old_row'->>'country_id')::uuid
    FROM a WHERE t.id = a.subject_id RETURNING t.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction_rollback', 'team', u.id,
       jsonb_build_object('policy', 'pumas-ligamx-femenil-country-2026-12-18'), now()
  FROM upd u;
-- entitás országa
WITH a AS (
  SELECT * FROM ops.audit_event
   WHERE action = 'entity_country_correction'
     AND detail->>'policy' = 'pumas-ligamx-femenil-country-2026-12-18'
), upd AS (
  UPDATE core.entity e SET country_id = (a.detail->'old_row'->>'country_id')::uuid
    FROM a WHERE e.id = a.subject_id RETURNING e.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'entity_country_correction_rollback', 'entity', u.id,
       jsonb_build_object('policy', 'pumas-ligamx-femenil-country-2026-12-18'), now()
  FROM upd u;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
