-- 2026-12-16 — a review-csonk csapatok országa a kanonikus pár országa.
-- Policy: review-stub-country-2026-12-16
-- A csonk (XX vagy ROM) ugyanaz a csapat, mint a kanonikus entitás; a merge-őr
-- csak azonos kontextussal enged összevonni, ezért előbb az országot kell
-- helyre tenni. Bizonyíték: a csonk meccsei a kanonikus csapat országának
-- bajnokságában vannak (ESPN D1 Feminine / WSL / Liga III).
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT * FROM (VALUES
  ('01a26a63-19a5-7310-8a43-ef5a99518f0d'::uuid, 'FR', 'ESPN D1 Feminine csonk; a meccse francia női bajnokságban van'),
  ('01a26a63-1ec0-77f0-9833-724e95523e33', 'FR', 'ESPN D1 Feminine csonk; francia női bajnokság'),
  ('01a26a63-23d1-775c-be2d-17a8b891b8ad', 'FR', 'ESPN D1 Feminine csonk; francia női bajnokság'),
  ('01a26a63-2e3d-7129-8a37-3b5203401462', 'FR', 'ESPN D1 Feminine csonk; francia női bajnokság'),
  ('01a26a63-333d-73dc-8a2a-9b2c02296346', 'FR', 'ESPN D1 Feminine csonk; francia női bajnokság'),
  ('01a26e52-96a0-7238-a3ef-c832bde65477', 'FR', 'ESPN D1 Feminine csonk; francia női bajnokság'),
  ('01a27379-0ef1-7206-8604-799dd4d813e2', 'FR', 'ESPN D1 Feminine csonk; francia női bajnokság'),
  ('01a26e1b-b831-71fb-a9c3-bd2b3ba59bb9', 'GB', 'ESPN WSL csonk; angol női bajnokság'),
  ('01a1fdc9-398c-7739-8300-10725611932b', 'RO', 'livescore CS Dinamo csonk; román bajnokság')
) AS t(id, new_cc, evidence);
-- csapat
WITH old AS (
  SELECT t.id, t.new_cc, t.evidence, to_jsonb(x) AS old_row
    FROM target t JOIN core.team x ON x.id = t.id
   WHERE x.country_id IS DISTINCT FROM (SELECT id FROM core.country WHERE code = t.new_cc)
), upd AS (
  UPDATE core.team x SET country_id = (SELECT id FROM core.country WHERE code = o.new_cc)
    FROM old o WHERE x.id = o.id RETURNING x.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction', 'team', u.id,
       jsonb_build_object('policy','review-stub-country-2026-12-16','to_cc', o.new_cc,
                          'evidence', o.evidence, 'old_row', o.old_row), now()
  FROM upd u JOIN old o ON o.id = u.id;
-- entitás
WITH old AS (
  SELECT t.id, t.new_cc, t.evidence, to_jsonb(e) AS old_row
    FROM target t JOIN core.entity e ON e.id = t.id
   WHERE e.country_id IS DISTINCT FROM (SELECT id FROM core.country WHERE code = t.new_cc)
), upd AS (
  UPDATE core.entity e SET country_id = (SELECT id FROM core.country WHERE code = o.new_cc)
    FROM old o WHERE e.id = o.id RETURNING e.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'entity_country_correction', 'entity', u.id,
       jsonb_build_object('policy','review-stub-country-2026-12-16','to_cc', o.new_cc,
                          'evidence', o.evidence, 'old_row', o.old_row), now()
  FROM upd u JOIN old o ON o.id = u.id;
SELECT count(*) AS audit_sor FROM ops.audit_event
 WHERE detail->>'policy' = 'review-stub-country-2026-12-16';
\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
