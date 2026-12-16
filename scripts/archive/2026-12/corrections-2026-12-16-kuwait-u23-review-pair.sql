-- 2026-12-16 — Kuwait U23 review pár másik fele: a ULvtOuns ref valódi
-- entitása Saudi Arabia U23 [SA], nem Kuwait U23.
--
-- TERV: docs/superpowers/plans/2026-12-16-kuwait-u23-review-context-fix.md (5.1)
-- Policy: kuwait-u23-review-2026-12-16
--
-- 1) identity.review_queue 01a1e8a8-5a1d-73ce-bdd3-026122e57c89:
--      proposed_name 'Kuwait U23' -> 'Saudi Arabia U23', context.country_code 'KW' -> 'SA'
-- 2) core.entity 01a1e8a9-8873-763d-9400-3eda939eacdb: ország NULL -> SA
-- 3) core.team 01a1e8a9-8873-763d-9400-3eda939eacdb: ország XX -> SA
--
-- Őrök: a ref aktív és a Saudi Arabia U23 entitásra mutat; a review-sor mostani
-- értéke pontosan a régi vagy már az új; sehol nincs más ország.
-- Idempotens: második futás 0 UPDATE, 0 új audit.

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

-- 0) Őrök
DO $$
DECLARE
  v_ref uuid;
  v_name text;
  v_cc text;
  v_entity uuid;
  v_entity_cc uuid;
  v_team_cc text;
BEGIN
  SELECT rr.entity_id INTO v_entity FROM identity.source_entity_ref rr
   WHERE rr.source_entity_id = 'ULvtOuns' AND rr.status = 'active';
  IF v_entity IS DISTINCT FROM '01a1e8a9-8873-763d-9400-3eda939eacdb'::uuid THEN
    RAISE EXCEPTION 'MEGÁLLVA: a ULvtOuns ref nem a Saudi Arabia U23 entitásra mutat (%)', v_entity;
  END IF;

  SELECT r.proposed_name, r.context->>'country_code' INTO v_name, v_cc
    FROM identity.review_queue r WHERE r.id = '01a1e8a8-5a1d-73ce-bdd3-026122e57c89';
  IF v_name IS NULL THEN RAISE EXCEPTION 'MEGÁLLVA: review-sor nem található'; END IF;
  IF NOT ((v_name, v_cc) IN (('Kuwait U23', 'KW'), ('Saudi Arabia U23', 'SA'))) THEN
    RAISE EXCEPTION 'ÜTKÖZÉS: review-sor most % / %', v_name, v_cc;
  END IF;

  SELECT country_id INTO v_entity_cc FROM core.entity WHERE id = v_entity;
  IF v_entity_cc IS NOT NULL AND v_entity_cc <> (SELECT id FROM core.country WHERE code = 'SA') THEN
    RAISE EXCEPTION 'ÜTKÖZÉS: entitás országa nem NULL és nem SA';
  END IF;

  SELECT c.code INTO v_team_cc FROM core.team t LEFT JOIN core.country c ON c.id = t.country_id
   WHERE t.id = v_entity;
  IF v_team_cc IS NOT NULL AND v_team_cc NOT IN ('XX', 'SA') THEN
    RAISE EXCEPTION 'ÜTKÖZÉS: csapat országa %', v_team_cc;
  END IF;
END $$;

SELECT r.id, r.proposed_name AS most, r.context->>'country_code' AS most_cc
  FROM identity.review_queue r WHERE r.id = '01a1e8a8-5a1d-73ce-bdd3-026122e57c89';

\if :apply
-- 1) review-sor
WITH old AS (
  SELECT r.id, to_jsonb(r) AS old_row FROM identity.review_queue r
   WHERE r.id = '01a1e8a8-5a1d-73ce-bdd3-026122e57c89'
     AND (r.proposed_name <> 'Saudi Arabia U23' OR r.context->>'country_code' <> 'SA')
), upd AS (
  UPDATE identity.review_queue r
     SET proposed_name = 'Saudi Arabia U23',
         context = jsonb_set(coalesce(r.context, '{}'::jsonb), '{country_code}', '"SA"'),
         decision_note = coalesce(r.decision_note, '') ||
           E'\n2026-12-16: forrás-oldali ellenőrzés szerint a soccerway ULvtOuns = Saudi Arabia U23 (SA); a 2026-11-17-i keresztezett observation miatt került ide Kuwait U23 / KW.'
    FROM old o WHERE r.id = o.id
  RETURNING r.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'review_queue_correction', 'review_queue', u.id,
       jsonb_build_object('policy', 'kuwait-u23-review-2026-12-16',
                          'from_name', 'Kuwait U23', 'to_name', 'Saudi Arabia U23',
                          'from_cc', 'KW', 'to_cc', 'SA',
                          'reason', 'a forrás-slug szerint ULvtOuns = saudi-arabia; a bootstrap batch keresztezte a két U23 csapat nevét',
                          'evidence_url', 'https://www.soccerway.com/match/x-YPYOUEU6/y-ULvtOuns/',
                          'old_row', o.old_row),
       now()
  FROM upd u JOIN old o ON o.id = u.id;

-- 2) entitás ország
WITH old AS (
  SELECT e.id, to_jsonb(e) AS old_row FROM core.entity e
   WHERE e.id = '01a1e8a9-8873-763d-9400-3eda939eacdb' AND e.country_id IS NULL
), upd AS (
  UPDATE core.entity e SET country_id = (SELECT id FROM core.country WHERE code = 'SA')
    FROM old o WHERE e.id = o.id
  RETURNING e.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'entity_country_correction', 'entity', u.id,
       jsonb_build_object('policy', 'kuwait-u23-review-2026-12-16', 'from_cc', 'NULL', 'to_cc', 'SA',
                          'reason', 'Saudi Arabia U23: az entitás országa hiányzott', 'old_row', o.old_row),
       now()
  FROM upd u JOIN old o ON o.id = u.id;

-- 3) csapat ország
WITH old AS (
  SELECT t.id, to_jsonb(t) AS old_row FROM core.team t
   WHERE t.id = '01a1e8a9-8873-763d-9400-3eda939eacdb'
     AND t.country_id = (SELECT id FROM core.country WHERE code = 'XX')
), upd AS (
  UPDATE core.team t SET country_id = (SELECT id FROM core.country WHERE code = 'SA')
    FROM old o WHERE t.id = o.id
  RETURNING t.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction', 'team', u.id,
       jsonb_build_object('policy', 'kuwait-u23-review-2026-12-16', 'from_cc', 'XX', 'to_cc', 'SA',
                          'reason', 'Saudi Arabia U23: XX csak hiányzó ország', 'old_row', o.old_row),
       now()
  FROM upd u JOIN old o ON o.id = u.id;

SELECT r.id, r.proposed_name AS uj, r.context->>'country_code' AS uj_cc
  FROM identity.review_queue r WHERE r.id = '01a1e8a8-5a1d-73ce-bdd3-026122e57c89';
SELECT count(*) AS audit_sor FROM ops.audit_event
 WHERE detail->>'policy' = 'kuwait-u23-review-2026-12-16';
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
