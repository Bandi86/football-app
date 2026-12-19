-- 2026-12-19: Segunda Federación tartalék (B) csapatok alias- és meccs-relinkje
--
-- Gyökér: a research `team_identity` a tartalékcsapatokat is `branch=senior`
-- kontextussal küldi ("Eibar B", "Girona B", "Las Palmas B"), a review-olt
-- aliasok viszont a felnőtt entitáson ültek, ezért a linker a felnőtt csapatra
-- oldotta fel a 2026-12-19-i Segunda Federación meccseket. A 2026-12-17-i
-- cleanup a meccseket kötötte át, az aliasokat nem.
--
-- Javítás: a B-aliasok átmozgatása a tartalék entitásokra (a kontextus-sor
-- ES/male/senior/senior marad, ahogy a research payload és a meglévő
-- tartalék-aliasok is), majd a 3 érintett meccs csapat-oldalának átkötése.
-- Policy: reserve-team-relink-2026-12-19
BEGIN;
SET LOCAL search_path = public, core, ops, identity;

CREATE TABLE IF NOT EXISTS ops.audit_20261219_reserve_cleanup_objects (
  kind text NOT NULL,
  object_id uuid NOT NULL,
  old_row jsonb NOT NULL,
  note text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (kind, object_id, note)
);

CREATE TABLE IF NOT EXISTS ops.audit_20261219_reserve_cleanup_matches (
  match_id uuid PRIMARY KEY,
  old_home_team_id uuid,
  old_away_team_id uuid,
  new_home_team_id uuid NOT NULL,
  new_away_team_id uuid NOT NULL,
  reason text NOT NULL,
  old_row jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- 1. Aliasok átmozgatása a tartalék entitásokra
INSERT INTO ops.audit_20261219_reserve_cleanup_objects (kind, object_id, old_row, note)
SELECT 'alias_move', a.id, to_jsonb(a), 'Eibar B alias átmozgatás a tartalék entitásra'
FROM identity.alias a
WHERE a.entity_id = '20000000-0000-7000-8000-000000000810'
  AND a.alias IN ('Eibar B', 'eibar b')
ON CONFLICT DO NOTHING;
UPDATE identity.alias SET entity_id = 'ddc4f2c3-2a76-4f30-b8f6-9f218d072d7c'
WHERE entity_id = '20000000-0000-7000-8000-000000000810'
  AND alias IN ('Eibar B', 'eibar b');

INSERT INTO ops.audit_20261219_reserve_cleanup_objects (kind, object_id, old_row, note)
SELECT 'alias_move', a.id, to_jsonb(a), 'Girona B alias átmozgatás a tartalék entitásra'
FROM identity.alias a
WHERE a.entity_id = '01a1e934-24a3-7377-a41f-70a72d43a36a'
  AND a.alias IN ('Girona B', 'girona b')
ON CONFLICT DO NOTHING;
UPDATE identity.alias SET entity_id = '1c662ec7-bb91-40ea-90dc-f4a0e8addcd7'
WHERE entity_id = '01a1e934-24a3-7377-a41f-70a72d43a36a'
  AND alias IN ('Girona B', 'girona b');

INSERT INTO ops.audit_20261219_reserve_cleanup_objects (kind, object_id, old_row, note)
SELECT 'alias_move', a.id, to_jsonb(a), 'Las Palmas B alias átmozgatás a tartalék entitásra'
FROM identity.alias a
WHERE a.entity_id = '01a1e934-24a1-77d3-941f-8a2ccec55a63'
  AND a.alias IN ('Las Palmas B', 'las palmas b')
ON CONFLICT DO NOTHING;
UPDATE identity.alias SET entity_id = '5bf876c5-dc06-4e96-b42d-68ee99f66b6e'
WHERE entity_id = '01a1e934-24a1-77d3-941f-8a2ccec55a63'
  AND alias IN ('Las Palmas B', 'las palmas b');

-- 2. A 3 érintett Segunda Federación meccs csapat-oldalának mentése
INSERT INTO ops.audit_20261219_reserve_cleanup_matches
  (match_id, old_home_team_id, old_away_team_id, new_home_team_id, new_away_team_id, reason, old_row)
SELECT m.id, m.home_team_id, m.away_team_id, m.home_team_id, 'ddc4f2c3-2a76-4f30-b8f6-9f218d072d7c'::uuid,
       'UD Llanera–Eibar (Group 1) vendég-oldal átkötése Eibar B tartalék entitásra (research livescore:334652 "Eibar B")',
       to_jsonb(m)
FROM core.match m
WHERE m.id = '01a28d27-28b4-730a-a632-1a424fb55f5c'
ON CONFLICT DO NOTHING;

INSERT INTO ops.audit_20261219_reserve_cleanup_matches
  (match_id, old_home_team_id, old_away_team_id, new_home_team_id, new_away_team_id, reason, old_row)
SELECT m.id, m.home_team_id, m.away_team_id, '1c662ec7-bb91-40ea-90dc-f4a0e8addcd7'::uuid, m.away_team_id,
       'Girona–Reus FC Reddis (Group 2) hazai-oldal átkötése Girona B tartalék entitásra (research livescore:101612 "Girona B")',
       to_jsonb(m)
FROM core.match m
WHERE m.id = '01a28d27-3084-74e9-b91d-1184c0f7b706'
ON CONFLICT DO NOTHING;

INSERT INTO ops.audit_20261219_reserve_cleanup_matches
  (match_id, old_home_team_id, old_away_team_id, new_home_team_id, new_away_team_id, reason, old_row)
SELECT m.id, m.home_team_id, m.away_team_id, m.home_team_id, '5bf876c5-dc06-4e96-b42d-68ee99f66b6e'::uuid,
       'UD Tamaraceite–Las Palmas (Group 4) vendég-oldal átkötése Las Palmas B tartalék entitásra (research livescore:4489 "Las Palmas B")',
       to_jsonb(m)
FROM core.match m
WHERE m.id = '01a28d27-37f1-758e-bff1-5d46ec92779a'
ON CONFLICT DO NOTHING;

-- 3. Tényleges frissítés
UPDATE core.match m SET
  home_team_id = a.new_home_team_id,
  away_team_id = a.new_away_team_id,
  updated_at = now()
FROM ops.audit_20261219_reserve_cleanup_matches a
WHERE m.id = a.match_id
  AND (m.home_team_id IS DISTINCT FROM a.new_home_team_id
       OR m.away_team_id IS DISTINCT FROM a.new_away_team_id);

-- 4. Audit események (idempotensek)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', a.match_id,
       jsonb_build_object(
         'policy', 'reserve-team-relink-2026-12-19',
         'reason', a.reason,
         'old_home_team_id', a.old_home_team_id,
         'old_away_team_id', a.old_away_team_id,
         'new_home_team_id', a.new_home_team_id,
         'new_away_team_id', a.new_away_team_id,
         'old_row', a.old_row
       )
FROM ops.audit_20261219_reserve_cleanup_matches a
WHERE NOT EXISTS (
  SELECT 1 FROM ops.audit_event e
  WHERE e.subject_id = a.match_id
    AND e.action = 'match_team_relink'
    AND e.detail->>'policy' = 'reserve-team-relink-2026-12-19'
);

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'alias_entity_move', 'team', o.object_id,
       jsonb_build_object(
         'policy', 'reserve-team-relink-2026-12-19',
         'note', o.note,
         'old_row', o.old_row
       )
FROM ops.audit_20261219_reserve_cleanup_objects o
WHERE o.kind = 'alias_move'
  AND NOT EXISTS (
    SELECT 1 FROM ops.audit_event e
    WHERE e.subject_id = o.object_id
      AND e.action = 'alias_entity_move'
      AND e.detail->>'policy' = 'reserve-team-relink-2026-12-19'
  );

-- 5. Utóellenőrző guard: a 3 meccs a tartalék entitásokon van, a seniorokon
--    nincs Segunda Federación meccsük, a B-aliasok a tartalékokon vannak.
DO $$
DECLARE
  bad integer;
BEGIN
  SELECT count(*) INTO bad
  FROM core.match m
  WHERE m.id IN ('01a28d27-28b4-730a-a632-1a424fb55f5c',
                 '01a28d27-3084-74e9-b91d-1184c0f7b706',
                 '01a28d27-37f1-758e-bff1-5d46ec92779a')
    AND NOT (
      m.away_team_id = 'ddc4f2c3-2a76-4f30-b8f6-9f218d072d7c'
      OR m.home_team_id = '1c662ec7-bb91-40ea-90dc-f4a0e8addcd7'
      OR m.away_team_id = '5bf876c5-dc06-4e96-b42d-68ee99f66b6e'
    );
  IF bad > 0 THEN
    RAISE EXCEPTION 'Reserve relink guard: % érintett meccs nem tartalék entitásra mutat', bad;
  END IF;

  SELECT count(*) INTO bad
  FROM core.match m
  JOIN core.competition c ON c.id = m.competition_id
  WHERE (c.name ILIKE 'Segunda %Federacion%' OR c.name = 'Segunda Division RFEF: Group 4')
    AND (m.home_team_id IN ('20000000-0000-7000-8000-000000000810',
                            '01a1e934-24a3-7377-a41f-70a72d43a36a',
                            '01a1e934-24a1-77d3-941f-8a2ccec55a63')
      OR m.away_team_id IN ('20000000-0000-7000-8000-000000000810',
                            '01a1e934-24a3-7377-a41f-70a72d43a36a',
                            '01a1e934-24a1-77d3-941f-8a2ccec55a63'));
  IF bad > 0 THEN
    RAISE EXCEPTION 'Reserve relink guard: % Segunda Federación meccs még felnőtt entitáson van', bad;
  END IF;

  SELECT count(*) INTO bad
  FROM identity.alias a
  WHERE (a.alias IN ('Eibar B', 'eibar b', 'Girona B', 'girona b', 'Las Palmas B', 'las palmas b'))
    AND ((a.alias ILIKE 'Eibar%' AND a.entity_id <> 'ddc4f2c3-2a76-4f30-b8f6-9f218d072d7c')
      OR (a.alias ILIKE 'Girona%' AND a.entity_id <> '1c662ec7-bb91-40ea-90dc-f4a0e8addcd7')
      OR (a.alias ILIKE 'Las Palmas B%' AND a.entity_id <> '5bf876c5-dc06-4e96-b42d-68ee99f66b6e'));
  IF bad > 0 THEN
    RAISE EXCEPTION 'Reserve relink guard: % B-alias nincs a tartalék entitáson', bad;
  END IF;
END $$;

COMMIT;
