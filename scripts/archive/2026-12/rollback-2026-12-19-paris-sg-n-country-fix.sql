-- 2026-12-19 — paris-sg-n-country-2026-12-19 visszaállítása.
-- Figyelem: a Paris SG N -> Paris Saint-Germain (női) merge előtt futtatandó;
-- merge után előbb az ops.entity_merge_archive alapján a merge visszabontása
-- szükséges.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
WITH a AS (
  SELECT * FROM ops.audit_event
   WHERE action = 'team_country_correction'
     AND detail->>'policy' = 'paris-sg-n-country-2026-12-19'
), upd AS (
  UPDATE core.team t SET country_id = (a.detail->'old_row'->>'country_id')::uuid
    FROM a WHERE t.id = a.subject_id RETURNING t.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction_rollback', 'team', u.id,
       jsonb_build_object('policy', 'paris-sg-n-country-2026-12-19'), now()
  FROM upd u;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
