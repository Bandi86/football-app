-- 2026-12-19: Gent U23 (research) kontextus-korrekció a Gent II (v1) tükör előtt
--
-- A research team_identity payload (fm:1379188, livescore:225413) is
-- branch=senior, age_group=senior kontextust küld, a 2026-12-10-i névjelölő
-- batch viszont a "Gent U23" entitást youth/youth-ra állította. A v1 tükör
-- (Gent II, Challenger Pro League, 60 meccs) senior/senior; a két entitás
-- ugyanaz a KAA Gent tartalékcsapat. A merge-team kontextus-egyezést kér,
-- ezért az áldozat entitás kontextusát a payloadhoz és a tükörhöz igazítjuk.
-- Policy: gent-u23-context-2026-12-19
BEGIN;
SET LOCAL search_path = public, core, ops, identity;

CREATE TABLE IF NOT EXISTS ops.audit_20261219_team_context_fix (
  team_id uuid PRIMARY KEY,
  old_row jsonb NOT NULL,
  new_age_group text NOT NULL,
  new_branch text NOT NULL,
  reason text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO ops.audit_20261219_team_context_fix (team_id, old_row, new_age_group, new_branch, reason)
SELECT t.id, to_jsonb(t), 'senior', 'senior',
       'Gent U23 = KAA Gent tartalékcsapat (Gent II) a Challenger Pro League-ben; research team_identity payload senior/senior'
FROM core.team t
WHERE t.entity_id = '01a1fc04-cd29-757e-b84c-0b6f6c7fc283'
  AND (t.age_group <> 'senior' OR t.branch <> 'senior')
ON CONFLICT DO NOTHING;

UPDATE core.team t
SET age_group = 'senior', branch = 'senior'
WHERE t.entity_id = '01a1fc04-cd29-757e-b84c-0b6f6c7fc283'
  AND (t.age_group <> 'senior' OR t.branch <> 'senior');

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'team_attribute_correction', 'team', a.team_id,
       jsonb_build_object(
         'policy', 'gent-u23-context-2026-12-19',
         'reason', a.reason,
         'old', jsonb_build_object(
           'gender', a.old_row->>'gender',
           'age_group', a.old_row->>'age_group',
           'branch', a.old_row->>'branch'),
         'new', jsonb_build_object(
           'gender', a.old_row->>'gender',
           'age_group', a.new_age_group,
           'branch', a.new_branch),
         'old_row', a.old_row
       )
FROM ops.audit_20261219_team_context_fix a
WHERE NOT EXISTS (
  SELECT 1 FROM ops.audit_event e
  WHERE e.subject_id = a.team_id
    AND e.action = 'team_attribute_correction'
    AND e.detail->>'policy' = 'gent-u23-context-2026-12-19'
);

DO $$
DECLARE
  bad integer;
BEGIN
  SELECT count(*) INTO bad
  FROM core.team t
  WHERE t.entity_id = '01a1fc04-cd29-757e-b84c-0b6f6c7fc283'
    AND (t.gender <> 'male' OR t.age_group <> 'senior' OR t.branch <> 'senior');
  IF bad > 0 THEN
    RAISE EXCEPTION 'Gent U23 kontextus guard: % sor nem senior/senior maradt', bad;
  END IF;
END $$;

COMMIT;
