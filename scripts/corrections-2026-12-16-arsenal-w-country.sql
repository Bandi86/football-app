-- 2026-12-16 — Arsenal W országkód GB-ENG -> GB (egységes angol klub-konvenció).
-- Policy: arsenal-w-country-2026-12-16
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT tm.id AS team_id, tm.entity_id
  FROM core.team tm
  JOIN core.country c ON c.id = tm.country_id AND c.code = 'GB-ENG'
 WHERE tm.name = 'Arsenal W' AND tm.gender = 'female'
   AND NOT EXISTS (SELECT 1 FROM core.entity e WHERE e.id = tm.entity_id AND e.merged_into_id IS NOT NULL);

SELECT count(*) AS cel FROM target;

WITH old AS (
  SELECT tm.id, to_jsonb(tm) AS old_row FROM core.team tm WHERE tm.id IN (SELECT team_id FROM target)
), upd AS (
  UPDATE core.team tm SET country_id = (SELECT id FROM core.country WHERE code = 'GB')
    FROM old o WHERE tm.id = o.id RETURNING tm.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction', 'team', u.id,
       jsonb_build_object('policy', 'arsenal-w-country-2026-12-16', 'to_cc', 'GB',
         'evidence', 'Arsenal W (női) = Arsenal (női): azonos FA Women''s Super League és Women''s Champions League meccsek; az angol klubok konvenciója GB (1462 klub), GB-ENG kivétel',
         'old_row', o.old_row), now()
  FROM upd u JOIN old o ON o.id = u.id;

WITH old AS (
  SELECT e.id, to_jsonb(e) AS old_row FROM core.entity e WHERE e.id IN (SELECT entity_id FROM target)
), upd AS (
  UPDATE core.entity e SET country_id = (SELECT id FROM core.country WHERE code = 'GB')
    FROM old o WHERE e.id = o.id RETURNING e.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'entity_country_correction', 'entity', u.id,
       jsonb_build_object('policy', 'arsenal-w-country-2026-12-16', 'to_cc', 'GB',
         'evidence', 'Arsenal W (női) csapat-sor ország-javítása (arsenal-w-country-2026-12-16)',
         'old_row', o.old_row), now()
  FROM upd u JOIN old o ON o.id = u.id;

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
