-- 2026-12-17: Segunda Federación 2026/27 csapat-szétválasztás és relink
-- Auditált, tranzakciós. Mantissa: ops.audit_20261217_segunda_cleanup_matches
-- és ops.audit_20261217_segunda_cleanup_objects.
BEGIN;
SET LOCAL search_path = public, core, ops, identity;

CREATE TABLE IF NOT EXISTS ops.audit_20261217_segunda_cleanup_matches (
  match_id uuid PRIMARY KEY,
  old_home_team_id uuid,
  old_away_team_id uuid,
  old_competition_id uuid,
  old_season_id uuid,
  new_home_team_id uuid NOT NULL,
  new_away_team_id uuid NOT NULL,
  new_competition_id uuid NOT NULL,
  new_season_id uuid NOT NULL,
  reason text NOT NULL,
  old_row jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS ops.audit_20261217_segunda_cleanup_objects (
  kind text NOT NULL,
  object_id uuid NOT NULL,
  old_row jsonb,
  note text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (kind, object_id, note)
);

-- 0. Új csapatok fix ID-kkal (idempotens létrehozás)
DO $$
DECLARE
  es uuid := (SELECT id FROM core.country WHERE code = 'ES');
  mx uuid := (SELECT id FROM core.country WHERE code = 'MX');
BEGIN
  -- Ourense CF (Group 1) leválasztása UD Ourense-ről
  IF NOT EXISTS (SELECT 1 FROM core.entity WHERE id = '01a2a000-0000-7000-8000-000000000001') THEN
    INSERT INTO core.entity (id, kind, canonical_name, country_id, created_at)
    VALUES ('01a2a000-0000-7000-8000-000000000001', 'team', 'Ourense CF', es, now());
    INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch, active)
    VALUES ('01a2a000-0000-7000-8000-000000000001', '01a2a000-0000-7000-8000-000000000001', es, 'Ourense CF', 'male', 'senior', 'senior', true);
    INSERT INTO ops.audit_20261217_segunda_cleanup_objects (kind, object_id, old_row, note)
    VALUES ('new_team', '01a2a000-0000-7000-8000-000000000001', NULL, 'Ourense CF új csapat a Segunda Federación Group 1 számára')
    ON CONFLICT DO NOTHING;
  END IF;

  -- SD Logroñés (Group 2) leválasztása UD Logroñés entitásról
  IF NOT EXISTS (SELECT 1 FROM core.entity WHERE id = '01a2a000-0000-7000-8000-000000000002') THEN
    INSERT INTO core.entity (id, kind, canonical_name, country_id, created_at)
    VALUES ('01a2a000-0000-7000-8000-000000000002', 'team', 'SD Logroñés', es, now());
    INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch, active)
    VALUES ('01a2a000-0000-7000-8000-000000000002', '01a2a000-0000-7000-8000-000000000002', es, 'SD Logroñés', 'male', 'senior', 'senior', true);
    INSERT INTO ops.audit_20261217_segunda_cleanup_objects (kind, object_id, old_row, note)
    VALUES ('new_team', '01a2a000-0000-7000-8000-000000000002', NULL, 'SD Logroñés új csapat a Segunda Federación Group 2 számára')
    ON CONFLICT DO NOTHING;
  END IF;
END $$;

-- 1. Ourense régi entitás átnevezése UD Ourense-re, aliasok és source-refek mozgatása
INSERT INTO ops.audit_20261217_segunda_cleanup_objects (kind, object_id, old_row, note)
SELECT 'entity_rename', e.id, to_jsonb(e), 'Ourense -> UD Ourense'
FROM core.entity e WHERE e.id = '01a1ea13-8918-72b5-9074-dd97161f08d0' AND e.canonical_name = 'Ourense'
ON CONFLICT DO NOTHING;
UPDATE core.entity SET canonical_name = 'UD Ourense'
WHERE id = '01a1ea13-8918-72b5-9074-dd97161f08d0' AND canonical_name = 'Ourense';
UPDATE core.team SET name = 'UD Ourense' WHERE id = '01a1ea13-8918-72b5-9074-dd97161f08d0' AND name = 'Ourense';

INSERT INTO ops.audit_20261217_segunda_cleanup_objects (kind, object_id, old_row, note)
SELECT 'alias_move', a.id, to_jsonb(a), 'Ourense CF alias átmozgatás'
FROM identity.alias a
WHERE a.entity_id = '01a1ea13-8918-72b5-9074-dd97161f08d0' AND a.alias = 'Ourense CF'
  AND NOT EXISTS (SELECT 1 FROM ops.audit_20261217_segunda_cleanup_objects o WHERE o.kind='alias_move' AND o.object_id=a.id)
ON CONFLICT DO NOTHING;
UPDATE identity.alias SET entity_id = '01a2a000-0000-7000-8000-000000000001'
WHERE entity_id = '01a1ea13-8918-72b5-9074-dd97161f08d0' AND alias = 'Ourense CF';

INSERT INTO ops.audit_20261217_segunda_cleanup_objects (kind, object_id, old_row, note)
SELECT 'source_ref_move', r.id, to_jsonb(r), 'livescore:82555 Ourense CF ref átmozgatás'
FROM identity.source_entity_ref r
WHERE r.entity_kind = 'team' AND r.entity_id = '01a1ea13-8918-72b5-9074-dd97161f08d0' AND r.source_entity_id = 'livescore:82555'
  AND NOT EXISTS (SELECT 1 FROM ops.audit_20261217_segunda_cleanup_objects o WHERE o.kind='source_ref_move' AND o.object_id=r.id)
ON CONFLICT DO NOTHING;
UPDATE identity.source_entity_ref SET entity_id = '01a2a000-0000-7000-8000-000000000001'
WHERE entity_kind = 'team' AND entity_id = '01a1ea13-8918-72b5-9074-dd97161f08d0' AND source_entity_id = 'livescore:82555';

INSERT INTO identity.source_entity_ref (id, source_id, entity_kind, source_entity_id, entity_id, method, confidence, status, created_at)
SELECT gen_random_uuid(), (SELECT id FROM ops.source WHERE code='research'), 'team', 'fm:7859', '01a2a000-0000-7000-8000-000000000001', 'manual_review', 1.0, 'active', now()
WHERE NOT EXISTS (SELECT 1 FROM identity.source_entity_ref r WHERE r.source_entity_id='fm:7859' AND r.entity_kind='team');

-- 2. SD Logroñés aliasok és source-refek mozgatása
INSERT INTO ops.audit_20261217_segunda_cleanup_objects (kind, object_id, old_row, note)
SELECT 'alias_move', a.id, to_jsonb(a), 'SD Logroñés alias átmozgatás'
FROM identity.alias a
WHERE a.entity_id = '01a1e9e6-e882-7545-b4f3-978b5548751d' AND a.alias IN ('SD Logrones','SD Logroñés')
  AND NOT EXISTS (SELECT 1 FROM ops.audit_20261217_segunda_cleanup_objects o WHERE o.kind='alias_move' AND o.object_id=a.id)
ON CONFLICT DO NOTHING;
UPDATE identity.alias SET entity_id = '01a2a000-0000-7000-8000-000000000002'
WHERE entity_id = '01a1e9e6-e882-7545-b4f3-978b5548751d' AND alias IN ('SD Logrones','SD Logroñés');

INSERT INTO ops.audit_20261217_segunda_cleanup_objects (kind, object_id, old_row, note)
SELECT 'source_ref_move', r.id, to_jsonb(r), 'SD Logroñés source-ref átmozgatás'
FROM identity.source_entity_ref r
WHERE r.entity_kind = 'team' AND r.entity_id = '01a1e9e6-e882-7545-b4f3-978b5548751d' AND r.source_entity_id IN ('fm:210847','livescore:6329')
  AND NOT EXISTS (SELECT 1 FROM ops.audit_20261217_segunda_cleanup_objects o WHERE o.kind='source_ref_move' AND o.object_id=r.id)
ON CONFLICT DO NOTHING;
UPDATE identity.source_entity_ref SET entity_id = '01a2a000-0000-7000-8000-000000000002'
WHERE entity_kind = 'team' AND entity_id = '01a1e9e6-e882-7545-b4f3-978b5548751d' AND source_entity_id IN ('fm:210847','livescore:6329');

-- 3. Guadalajara női source-ref pótlás (ESPN csapat-ID a női csapathoz)
INSERT INTO identity.source_entity_ref (id, source_id, entity_kind, source_entity_id, entity_id, method, confidence, status, created_at)
SELECT gen_random_uuid(), (SELECT id FROM ops.source WHERE code='research'), 'team', 'espn:22416', '01a2554e-c3b6-72f3-99bb-f1bde65e88b7', 'manual_review', 1.0, 'active', now()
WHERE NOT EXISTS (SELECT 1 FROM identity.source_entity_ref r WHERE r.source_entity_id='espn:22416' AND r.entity_kind='team');

-- 4. Meccs-hozzárendelések mentése (minden sor egy művelet, old_row rollbackhez)
-- 4a. Girona senior vs Almeria LaLiga 2 meccs visszahelyezése (téves S7 bleed_move)
INSERT INTO ops.audit_20261217_segunda_cleanup_matches (match_id, old_home_team_id, old_away_team_id, old_competition_id, old_season_id, new_home_team_id, new_away_team_id, new_competition_id, new_season_id, reason, old_row)
SELECT m.id, m.home_team_id, m.away_team_id, m.competition_id, m.season_id, m.home_team_id, m.away_team_id,
       '01a1e933-6b89-75a4-8b82-66a3ab63cbbf'::uuid, '01a1e933-6b8a-771b-ad14-028c852c8904'::uuid,
       'Girona-Almeria 2026-11-08 visszahelyezése a LaLiga 2 2026/27 szezonba (S7 competition_bleed_move téves áthelyezés)', to_jsonb(m)
FROM core.match m
WHERE m.id = '01a1e9e2-9994-73bd-a952-1835413a052d'
ON CONFLICT (match_id) DO NOTHING;

-- 4b. Ourense Group 1 meccsek átkötése az Ourense CF entitásra
INSERT INTO ops.audit_20261217_segunda_cleanup_matches (match_id, old_home_team_id, old_away_team_id, old_competition_id, old_season_id, new_home_team_id, new_away_team_id, new_competition_id, new_season_id, reason, old_row)
SELECT m.id, m.home_team_id, m.away_team_id, m.competition_id, m.season_id,
       CASE WHEN m.home_team_id='01a1ea13-8918-72b5-9074-dd97161f08d0' THEN '01a2a000-0000-7000-8000-000000000001'::uuid ELSE m.home_team_id END,
       CASE WHEN m.away_team_id='01a1ea13-8918-72b5-9074-dd97161f08d0' THEN '01a2a000-0000-7000-8000-000000000001'::uuid ELSE m.away_team_id END,
       m.competition_id, m.season_id,
       'Ourense CF leválasztása: Group 1 meccs az Ourense CF entitásra', to_jsonb(m)
FROM core.match m
JOIN core.competition c ON c.id=m.competition_id AND c.name='Segunda Federacion - Group 1'
JOIN core.season s ON s.id=m.season_id AND s.label='2026/27'
WHERE m.home_team_id='01a1ea13-8918-72b5-9074-dd97161f08d0' OR m.away_team_id='01a1ea13-8918-72b5-9074-dd97161f08d0'
ON CONFLICT (match_id) DO NOTHING;

-- 4c. SD Logroñés Group 2 meccsek átkötése
INSERT INTO ops.audit_20261217_segunda_cleanup_matches (match_id, old_home_team_id, old_away_team_id, old_competition_id, old_season_id, new_home_team_id, new_away_team_id, new_competition_id, new_season_id, reason, old_row)
SELECT m.id, m.home_team_id, m.away_team_id, m.competition_id, m.season_id,
       CASE WHEN m.home_team_id='01a1e9e6-e882-7545-b4f3-978b5548751d' THEN '01a2a000-0000-7000-8000-000000000002'::uuid ELSE m.home_team_id END,
       CASE WHEN m.away_team_id='01a1e9e6-e882-7545-b4f3-978b5548751d' THEN '01a2a000-0000-7000-8000-000000000002'::uuid ELSE m.away_team_id END,
       m.competition_id, m.season_id,
       'SD Logroñés leválasztása: Group 2 meccs az SD Logroñés entitásra', to_jsonb(m)
FROM core.match m
JOIN core.competition c ON c.id=m.competition_id AND c.name='Segunda Federacion - Group 2'
JOIN core.season s ON s.id=m.season_id AND s.label='2026/27'
WHERE m.home_team_id='01a1e9e6-e882-7545-b4f3-978b5548751d' OR m.away_team_id='01a1e9e6-e882-7545-b4f3-978b5548751d'
ON CONFLICT (match_id) DO NOTHING;

-- 4d. Eibar main -> Eibar B (Group 1)
INSERT INTO ops.audit_20261217_segunda_cleanup_matches (match_id, old_home_team_id, old_away_team_id, old_competition_id, old_season_id, new_home_team_id, new_away_team_id, new_competition_id, new_season_id, reason, old_row)
SELECT m.id, m.home_team_id, m.away_team_id, m.competition_id, m.season_id,
       CASE WHEN m.home_team_id='20000000-0000-7000-8000-000000000810' THEN 'ddc4f2c3-2a76-4f30-b8f6-9f218d072d7c'::uuid ELSE m.home_team_id END,
       CASE WHEN m.away_team_id='20000000-0000-7000-8000-000000000810' THEN 'ddc4f2c3-2a76-4f30-b8f6-9f218d072d7c'::uuid ELSE m.away_team_id END,
       m.competition_id, m.season_id,
       'Eibar main Group 1 meccseinek átkötése Eibar B-re', to_jsonb(m)
FROM core.match m
JOIN core.competition c ON c.id=m.competition_id AND c.name='Segunda Federacion - Group 1'
JOIN core.season s ON s.id=m.season_id AND s.label='2026/27'
WHERE m.home_team_id='20000000-0000-7000-8000-000000000810' OR m.away_team_id='20000000-0000-7000-8000-000000000810'
ON CONFLICT (match_id) DO NOTHING;

-- 4e. Girona main -> Girona B (Group 2, a LaLiga2-re visszatett meccs kivételével)
INSERT INTO ops.audit_20261217_segunda_cleanup_matches (match_id, old_home_team_id, old_away_team_id, old_competition_id, old_season_id, new_home_team_id, new_away_team_id, new_competition_id, new_season_id, reason, old_row)
SELECT m.id, m.home_team_id, m.away_team_id, m.competition_id, m.season_id,
       CASE WHEN m.home_team_id='01a1e934-24a3-7377-a41f-70a72d43a36a' THEN '1c662ec7-bb91-40ea-90dc-f4a0e8addcd7'::uuid ELSE m.home_team_id END,
       CASE WHEN m.away_team_id='01a1e934-24a3-7377-a41f-70a72d43a36a' THEN '1c662ec7-bb91-40ea-90dc-f4a0e8addcd7'::uuid ELSE m.away_team_id END,
       m.competition_id, m.season_id,
       'Girona main Group 2 meccseinek átkötése Girona B-re', to_jsonb(m)
FROM core.match m
JOIN core.competition c ON c.id=m.competition_id AND c.name='Segunda Federacion - Group 2'
JOIN core.season s ON s.id=m.season_id AND s.label='2026/27'
WHERE (m.home_team_id='01a1e934-24a3-7377-a41f-70a72d43a36a' OR m.away_team_id='01a1e934-24a3-7377-a41f-70a72d43a36a')
  AND m.id <> '01a1e9e2-9994-73bd-a952-1835413a052d'
ON CONFLICT (match_id) DO NOTHING;

-- 4f. Castellon -> Castellon B (Group 3)
INSERT INTO ops.audit_20261217_segunda_cleanup_matches (match_id, old_home_team_id, old_away_team_id, old_competition_id, old_season_id, new_home_team_id, new_away_team_id, new_competition_id, new_season_id, reason, old_row)
SELECT m.id, m.home_team_id, m.away_team_id, m.competition_id, m.season_id,
       CASE WHEN m.home_team_id='01a1e934-24aa-7634-b861-8b2d4b265bb2' THEN '960c086a-3fe5-4566-8e00-b3831a290b24'::uuid ELSE m.home_team_id END,
       CASE WHEN m.away_team_id='01a1e934-24aa-7634-b861-8b2d4b265bb2' THEN '960c086a-3fe5-4566-8e00-b3831a290b24'::uuid ELSE m.away_team_id END,
       m.competition_id, m.season_id,
       'Castellon main Group 3 meccseinek átkötése Castellon B-re', to_jsonb(m)
FROM core.match m
JOIN core.competition c ON c.id=m.competition_id AND c.name='Segunda Federacion - Group 3'
JOIN core.season s ON s.id=m.season_id AND s.label='2026/27'
WHERE m.home_team_id='01a1e934-24aa-7634-b861-8b2d4b265bb2' OR m.away_team_id='01a1e934-24aa-7634-b861-8b2d4b265bb2'
ON CONFLICT (match_id) DO NOTHING;

-- 4g. Tenerife main -> Tenerife B (Group 4)
INSERT INTO ops.audit_20261217_segunda_cleanup_matches (match_id, old_home_team_id, old_away_team_id, old_competition_id, old_season_id, new_home_team_id, new_away_team_id, new_competition_id, new_season_id, reason, old_row)
SELECT m.id, m.home_team_id, m.away_team_id, m.competition_id, m.season_id,
       CASE WHEN m.home_team_id='01a1e934-2497-76b7-93c0-618f6f46825d' THEN 'e2c2de5e-8ed1-40b4-8a90-e9ff7303258e'::uuid ELSE m.home_team_id END,
       CASE WHEN m.away_team_id='01a1e934-2497-76b7-93c0-618f6f46825d' THEN 'e2c2de5e-8ed1-40b4-8a90-e9ff7303258e'::uuid ELSE m.away_team_id END,
       m.competition_id, m.season_id,
       'Tenerife main Group 4 meccseinek átkötése Tenerife B-re', to_jsonb(m)
FROM core.match m
JOIN core.competition c ON c.id=m.competition_id AND c.name='Segunda Division RFEF: Group 4'
JOIN core.season s ON s.id=m.season_id AND s.label='2026/27'
WHERE m.home_team_id='01a1e934-2497-76b7-93c0-618f6f46825d' OR m.away_team_id='01a1e934-2497-76b7-93c0-618f6f46825d'
ON CONFLICT (match_id) DO NOTHING;

-- 4h. Las Palmas main -> Las Palmas B (Group 4)
INSERT INTO ops.audit_20261217_segunda_cleanup_matches (match_id, old_home_team_id, old_away_team_id, old_competition_id, old_season_id, new_home_team_id, new_away_team_id, new_competition_id, new_season_id, reason, old_row)
SELECT m.id, m.home_team_id, m.away_team_id, m.competition_id, m.season_id,
       CASE WHEN m.home_team_id='01a1e934-24a1-77d3-941f-8a2ccec55a63' THEN '5bf876c5-dc06-4e96-b42d-68ee99f66b6e'::uuid ELSE m.home_team_id END,
       CASE WHEN m.away_team_id='01a1e934-24a1-77d3-941f-8a2ccec55a63' THEN '5bf876c5-dc06-4e96-b42d-68ee99f66b6e'::uuid ELSE m.away_team_id END,
       m.competition_id, m.season_id,
       'Las Palmas main Group 4 meccseinek átkötése Las Palmas B-re', to_jsonb(m)
FROM core.match m
JOIN core.competition c ON c.id=m.competition_id AND c.name='Segunda Division RFEF: Group 4'
JOIN core.season s ON s.id=m.season_id AND s.label='2026/27'
WHERE m.home_team_id='01a1e934-24a1-77d3-941f-8a2ccec55a63' OR m.away_team_id='01a1e934-24a1-77d3-941f-8a2ccec55a63'
ON CONFLICT (match_id) DO NOTHING;

-- 4i. Guadalajara (ES) -> Guadalajara Chivas (női) Liga MX Femenil meccsek
INSERT INTO ops.audit_20261217_segunda_cleanup_matches (match_id, old_home_team_id, old_away_team_id, old_competition_id, old_season_id, new_home_team_id, new_away_team_id, new_competition_id, new_season_id, reason, old_row)
SELECT m.id, m.home_team_id, m.away_team_id, m.competition_id, m.season_id,
       CASE WHEN m.home_team_id='01a1ea18-9128-71c7-a051-644c81b9c5d7' THEN '01a2554e-c3b6-72f3-99bb-f1bde65e88b7'::uuid ELSE m.home_team_id END,
       CASE WHEN m.away_team_id='01a1ea18-9128-71c7-a051-644c81b9c5d7' THEN '01a2554e-c3b6-72f3-99bb-f1bde65e88b7'::uuid ELSE m.away_team_id END,
       m.competition_id, m.season_id,
       'Guadalajara (spanyol) Liga MX Femenil meccseinek átkötése Guadalajara Chivas (női)-re', to_jsonb(m)
FROM core.match m
JOIN core.competition c ON c.id=m.competition_id AND c.name='Liga MX Femenil'
JOIN core.season s ON s.id=m.season_id AND s.label='2026/27'
WHERE m.home_team_id='01a1ea18-9128-71c7-a051-644c81b9c5d7' OR m.away_team_id='01a1ea18-9128-71c7-a051-644c81b9c5d7'
ON CONFLICT (match_id) DO NOTHING;

-- 4j. Kereszt-átfedő meccsek (mindkét oldalon régi entitás): mindkét oldal átképezése
UPDATE ops.audit_20261217_segunda_cleanup_matches a SET
  new_home_team_id = CASE a.new_home_team_id
    WHEN '01a1ea13-8918-72b5-9074-dd97161f08d0' THEN '01a2a000-0000-7000-8000-000000000001'::uuid
    WHEN '01a1e9e6-e882-7545-b4f3-978b5548751d' THEN '01a2a000-0000-7000-8000-000000000002'::uuid
    WHEN '20000000-0000-7000-8000-000000000810' THEN 'ddc4f2c3-2a76-4f30-b8f6-9f218d072d7c'::uuid
    WHEN '01a1e934-24a3-7377-a41f-70a72d43a36a' THEN '1c662ec7-bb91-40ea-90dc-f4a0e8addcd7'::uuid
    WHEN '01a1e934-24aa-7634-b861-8b2d4b265bb2' THEN '960c086a-3fe5-4566-8e00-b3831a290b24'::uuid
    WHEN '01a1e934-2497-76b7-93c0-618f6f46825d' THEN 'e2c2de5e-8ed1-40b4-8a90-e9ff7303258e'::uuid
    WHEN '01a1e934-24a1-77d3-941f-8a2ccec55a63' THEN '5bf876c5-dc06-4e96-b42d-68ee99f66b6e'::uuid
    WHEN '01a1ea18-9128-71c7-a051-644c81b9c5d7' THEN '01a2554e-c3b6-72f3-99bb-f1bde65e88b7'::uuid
    ELSE a.new_home_team_id END,
  new_away_team_id = CASE a.new_away_team_id
    WHEN '01a1ea13-8918-72b5-9074-dd97161f08d0' THEN '01a2a000-0000-7000-8000-000000000001'::uuid
    WHEN '01a1e9e6-e882-7545-b4f3-978b5548751d' THEN '01a2a000-0000-7000-8000-000000000002'::uuid
    WHEN '20000000-0000-7000-8000-000000000810' THEN 'ddc4f2c3-2a76-4f30-b8f6-9f218d072d7c'::uuid
    WHEN '01a1e934-24a3-7377-a41f-70a72d43a36a' THEN '1c662ec7-bb91-40ea-90dc-f4a0e8addcd7'::uuid
    WHEN '01a1e934-24aa-7634-b861-8b2d4b265bb2' THEN '960c086a-3fe5-4566-8e00-b3831a290b24'::uuid
    WHEN '01a1e934-2497-76b7-93c0-618f6f46825d' THEN 'e2c2de5e-8ed1-40b4-8a90-e9ff7303258e'::uuid
    WHEN '01a1e934-24a1-77d3-941f-8a2ccec55a63' THEN '5bf876c5-dc06-4e96-b42d-68ee99f66b6e'::uuid
    WHEN '01a1ea18-9128-71c7-a051-644c81b9c5d7' THEN '01a2554e-c3b6-72f3-99bb-f1bde65e88b7'::uuid
    ELSE a.new_away_team_id END
WHERE a.match_id <> '01a1e9e2-9994-73bd-a952-1835413a052d';

-- 5. Tényleges frissítés a mentett műveletek alapján
UPDATE core.match m SET
  home_team_id = a.new_home_team_id,
  away_team_id = a.new_away_team_id,
  competition_id = a.new_competition_id,
  season_id = a.new_season_id,
  updated_at = now()
FROM ops.audit_20261217_segunda_cleanup_matches a
WHERE m.id = a.match_id
  AND (m.home_team_id IS DISTINCT FROM a.new_home_team_id
       OR m.away_team_id IS DISTINCT FROM a.new_away_team_id
       OR m.competition_id IS DISTINCT FROM a.new_competition_id
       OR m.season_id IS DISTINCT FROM a.new_season_id);

-- 6. Audit események (idempotensek)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli',
       CASE WHEN a.old_competition_id <> a.new_competition_id OR a.old_season_id <> a.new_season_id
            THEN 'match_competition_correction' ELSE 'match_team_relink' END,
       'match', a.match_id,
       jsonb_build_object(
         'policy', 'segunda-federacion-2026-12-17',
         'reason', a.reason,
         'old_home_team_id', a.old_home_team_id,
         'old_away_team_id', a.old_away_team_id,
         'new_home_team_id', a.new_home_team_id,
         'new_away_team_id', a.new_away_team_id,
         'old_competition_id', a.old_competition_id,
         'new_competition_id', a.new_competition_id,
         'old_season_id', a.old_season_id,
         'new_season_id', a.new_season_id,
         'old_row', a.old_row
       )
FROM ops.audit_20261217_segunda_cleanup_matches a
WHERE NOT EXISTS (
  SELECT 1 FROM ops.audit_event e
  WHERE e.subject_id = a.match_id
    AND e.action IN ('match_team_relink','match_competition_correction')
    AND e.detail->>'policy' = 'segunda-federacion-2026-12-17'
);

-- 7. Utóellenőrző guard: csoportonként 18 csapat, 0 alacsony meccsszámú
DO $$
DECLARE
  bad integer;
  bad_detail text;
BEGIN
  SELECT count(*) INTO bad FROM (
    SELECT c.id
    FROM core.competition c
    JOIN core.season s ON s.competition_id=c.id AND s.label='2026/27'
    JOIN core.match m ON m.competition_id=c.id AND m.season_id=s.id AND m.status<>'canceled'
    JOIN LATERAL (SELECT m.home_team_id tid UNION SELECT m.away_team_id) x ON true
    WHERE c.name ILIKE 'Segunda %Federacion%' OR c.name='Segunda Division RFEF: Group 4'
    GROUP BY c.id
    HAVING count(DISTINCT x.tid) <> 18
  ) z;
  IF bad > 0 THEN
    SELECT string_agg(q.name || '=' || q.cnt, ', ') INTO bad_detail
    FROM (
      SELECT c.name, count(DISTINCT x.tid) cnt
      FROM core.competition c
      JOIN core.season s ON s.competition_id=c.id AND s.label='2026/27'
      JOIN core.match m ON m.competition_id=c.id AND m.season_id=s.id AND m.status<>'canceled'
      JOIN LATERAL (SELECT m.home_team_id tid UNION SELECT m.away_team_id) x ON true
      WHERE c.name ILIKE 'Segunda %Federacion%' OR c.name='Segunda Division RFEF: Group 4'
      GROUP BY c.name
      HAVING count(DISTINCT x.tid) <> 18
    ) q;
    RAISE EXCEPTION 'Segunda Federación csoportonként nem 18 csapat maradt: % hibás csoport; reszletek: %', bad, bad_detail;
  END IF;
END $$;

COMMIT;
