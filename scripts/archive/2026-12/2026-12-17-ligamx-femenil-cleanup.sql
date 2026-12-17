-- 2026-12-17: Liga MX Femenil XX gyűjtőverseny férfi entitásainak átkötése a női entitásokra
BEGIN;
SET LOCAL search_path = public, core, ops, identity;

CREATE TABLE IF NOT EXISTS ops.audit_20261217_ligamx_relink (
  match_id uuid PRIMARY KEY,
  old_home_team_id uuid,
  old_away_team_id uuid,
  new_home_team_id uuid NOT NULL,
  new_away_team_id uuid NOT NULL,
  old_row jsonb NOT NULL,
  note text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO ops.audit_20261217_ligamx_relink (match_id, old_home_team_id, old_away_team_id, new_home_team_id, new_away_team_id, old_row, note)
SELECT m.id, m.home_team_id, m.away_team_id,
  CASE m.home_team_id
    WHEN '01a20c90-1d3d-73ab-9171-cab2426e3200' THEN '01a2554e-b805-75f4-87a9-f279902ce33c'::uuid
    WHEN '01a1fa06-0b17-7312-80c8-2658bf830f85' THEN '01a20cc1-f469-76cc-9582-59dc2c56daa4'::uuid
    WHEN '01a1fa06-0a9b-717c-a3c2-0084f8a199c6' THEN '01a2554e-c2b6-7098-b6b9-a5b99d23be7e'::uuid
    WHEN '01a1fa06-0ab4-7787-93c5-56a9fa19f7f1' THEN '01a2554e-c09c-7374-b1a4-6f9894bd1f76'::uuid
    WHEN '01a1fc04-e0e1-70f7-9278-56f69ae82bd7' THEN '01a2554e-b9a0-70cd-bbb8-10da8ecb3e6a'::uuid
    WHEN '01a1fa06-0a83-76af-9184-99539444baca' THEN '01a2554e-c681-7283-8279-57f4dd42720e'::uuid
    WHEN '01a1fb4c-9343-7666-bf7f-abb9c8b8389c' THEN '01a2554e-bb50-755a-8dfe-5db7a15d6810'::uuid
    WHEN '01a1fa06-0afe-7701-857b-728b7b6f94a9' THEN '01a2554e-be16-734d-9635-1da64ac4ccc8'::uuid
    WHEN '01a1fa06-0b2f-73a9-8d7f-6ccd4d432bfb' THEN '01a2554e-ba89-75f5-8fca-644643969c42'::uuid
    WHEN '01a2123a-60ed-7278-80fa-a1bd8dc47f74' THEN '01a2554e-c76e-701c-84e2-886cfe762fff'::uuid
    WHEN '01a211f7-a035-770b-b445-864fa5da672b' THEN '01a2554e-c4c5-7566-a6ec-8033c0e0ff09'::uuid
    WHEN '01a1fa06-0ae6-75a2-9629-e387c39d510d' THEN '01a2554e-b8cb-7350-83b4-36159b3a804f'::uuid
    WHEN '01a1fa06-0acd-7489-b58a-7a7aec9cb3e0' THEN '01a2554e-bd20-772a-a39d-c6bddc6d1970'::uuid
    ELSE m.home_team_id END,
  CASE m.away_team_id
    WHEN '01a20c90-1d3d-73ab-9171-cab2426e3200' THEN '01a2554e-b805-75f4-87a9-f279902ce33c'::uuid
    WHEN '01a1fa06-0b17-7312-80c8-2658bf830f85' THEN '01a20cc1-f469-76cc-9582-59dc2c56daa4'::uuid
    WHEN '01a1fa06-0a9b-717c-a3c2-0084f8a199c6' THEN '01a2554e-c2b6-7098-b6b9-a5b99d23be7e'::uuid
    WHEN '01a1fa06-0ab4-7787-93c5-56a9fa19f7f1' THEN '01a2554e-c09c-7374-b1a4-6f9894bd1f76'::uuid
    WHEN '01a1fc04-e0e1-70f7-9278-56f69ae82bd7' THEN '01a2554e-b9a0-70cd-bbb8-10da8ecb3e6a'::uuid
    WHEN '01a1fa06-0a83-76af-9184-99539444baca' THEN '01a2554e-c681-7283-8279-57f4dd42720e'::uuid
    WHEN '01a1fb4c-9343-7666-bf7f-abb9c8b8389c' THEN '01a2554e-bb50-755a-8dfe-5db7a15d6810'::uuid
    WHEN '01a1fa06-0afe-7701-857b-728b7b6f94a9' THEN '01a2554e-be16-734d-9635-1da64ac4ccc8'::uuid
    WHEN '01a1fa06-0b2f-73a9-8d7f-6ccd4d432bfb' THEN '01a2554e-ba89-75f5-8fca-644643969c42'::uuid
    WHEN '01a2123a-60ed-7278-80fa-a1bd8dc47f74' THEN '01a2554e-c76e-701c-84e2-886cfe762fff'::uuid
    WHEN '01a211f7-a035-770b-b445-864fa5da672b' THEN '01a2554e-c4c5-7566-a6ec-8033c0e0ff09'::uuid
    WHEN '01a1fa06-0ae6-75a2-9629-e387c39d510d' THEN '01a2554e-b8cb-7350-83b4-36159b3a804f'::uuid
    WHEN '01a1fa06-0acd-7489-b58a-7a7aec9cb3e0' THEN '01a2554e-bd20-772a-a39d-c6bddc6d1970'::uuid
    ELSE m.away_team_id END,
  to_jsonb(m),
  'Liga MX Femenil [XX] férfi entitású csapatának átkötése a női csapatra'
FROM core.match m
JOIN core.competition c ON c.id=m.competition_id AND c.name='Liga MX Femenil'
JOIN core.season s ON s.id=m.season_id AND s.label='2026/27'
WHERE m.home_team_id IN ('01a20c90-1d3d-73ab-9171-cab2426e3200','01a1fa06-0b17-7312-80c8-2658bf830f85','01a1fa06-0a9b-717c-a3c2-0084f8a199c6','01a1fa06-0ab4-7787-93c5-56a9fa19f7f1','01a1fc04-e0e1-70f7-9278-56f69ae82bd7','01a1fa06-0a83-76af-9184-99539444baca','01a1fb4c-9343-7666-bf7f-abb9c8b8389c','01a1fa06-0afe-7701-857b-728b7b6f94a9','01a1fa06-0b2f-73a9-8d7f-6ccd4d432bfb','01a2123a-60ed-7278-80fa-a1bd8dc47f74','01a211f7-a035-770b-b445-864fa5da672b','01a1fa06-0ae6-75a2-9629-e387c39d510d','01a1fa06-0acd-7489-b58a-7a7aec9cb3e0')
   OR m.away_team_id IN ('01a20c90-1d3d-73ab-9171-cab2426e3200','01a1fa06-0b17-7312-80c8-2658bf830f85','01a1fa06-0a9b-717c-a3c2-0084f8a199c6','01a1fa06-0ab4-7787-93c5-56a9fa19f7f1','01a1fc04-e0e1-70f7-9278-56f69ae82bd7','01a1fa06-0a83-76af-9184-99539444baca','01a1fb4c-9343-7666-bf7f-abb9c8b8389c','01a1fa06-0afe-7701-857b-728b7b6f94a9','01a1fa06-0b2f-73a9-8d7f-6ccd4d432bfb','01a2123a-60ed-7278-80fa-a1bd8dc47f74','01a211f7-a035-770b-b445-864fa5da672b','01a1fa06-0ae6-75a2-9629-e387c39d510d','01a1fa06-0acd-7489-b58a-7a7aec9cb3e0')
ON CONFLICT (match_id) DO NOTHING;

UPDATE core.match m SET
  home_team_id = a.new_home_team_id,
  away_team_id = a.new_away_team_id,
  updated_at = now()
FROM ops.audit_20261217_ligamx_relink a
WHERE m.id=a.match_id
  AND (m.home_team_id IS DISTINCT FROM a.new_home_team_id OR m.away_team_id IS DISTINCT FROM a.new_away_team_id);

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', a.match_id,
  jsonb_build_object('policy','ligamx-femenil-2026-12-17','reason',a.note,
    'old_home_team_id',a.old_home_team_id,'old_away_team_id',a.old_away_team_id,
    'new_home_team_id',a.new_home_team_id,'new_away_team_id',a.new_away_team_id,'old_row',a.old_row)
FROM ops.audit_20261217_ligamx_relink a
WHERE NOT EXISTS (SELECT 1 FROM ops.audit_event e WHERE e.subject_id=a.match_id AND e.detail->>'policy'='ligamx-femenil-2026-12-17');

COMMIT;
