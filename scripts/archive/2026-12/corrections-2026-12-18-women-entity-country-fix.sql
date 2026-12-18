-- 2026-12-18 — két női csapat-entitás országának javítása XX -> valós ország.
-- Policy: women-entity-country-fix-2026-12-18
--
-- 01a1fb4c-d5ec-7783-bdb7-d8202b99f3ed Austria Wien W (XX -> AT)
-- 01a27d8f-aa6f-7305-b237-a89344330996 HB Køge (XX -> DK)
-- A merge-team guard azonos országot követel; a duplikátum-párok másik tagja
-- már AT / DK országú (Austria Vienna W, illetve HB Koege W).
-- Hatókör: core.team.country_id (2 sor) + ops.audit_event (old_row).
-- Visszaállítás: scripts/archive/2026-12/rollback-2026-12-18-women-entity-country-fix.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT v.team_id, v.cc, t.country_id AS old_country
  FROM (VALUES
    ('01a1fb4c-d5ec-7783-bdb7-d8202b99f3ed'::uuid, 'AT'),
    ('01a27d8f-aa6f-7305-b237-a89344330996'::uuid, 'DK')
  ) AS v(team_id, cc)
  JOIN core.team t ON t.id = v.team_id
  JOIN core.country oldc ON oldc.id = t.country_id AND oldc.code = 'XX';

SELECT count(*) AS cel FROM target;

CREATE TEMP TABLE old_rows ON COMMIT DROP AS
SELECT t.id, to_jsonb(t) AS old_row FROM core.team t WHERE t.id IN (SELECT team_id FROM target);

UPDATE core.team t
   SET country_id = (SELECT id FROM core.country WHERE code = tg.cc)
  FROM target tg
 WHERE t.id = tg.team_id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction', 'team', tg.team_id,
       jsonb_build_object(
           'policy', 'women-entity-country-fix-2026-12-18',
           'old_country', 'XX',
           'new_country', tg.cc,
           'reason', 'női liga duplikált entitás merge-előfeltétel: azonos ország a pár másik tagjával',
           'old_row', o.old_row
       ), now()
  FROM target tg JOIN old_rows o ON o.id = tg.team_id;

SELECT t.id, t.name, c.code FROM core.team t JOIN core.country c ON c.id = t.country_id
 WHERE t.id IN (SELECT team_id FROM target);

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
