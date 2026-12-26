-- 2026-12-26 — visszaállítás a forebet bulk import duplikáció-javításához.
--
-- Sorrend:
-- 1) A CLI merge-ek visszafordítása az `ops.entity_merge_archive` payloadból
--    (ugyanaz a minta, mint a korábbi rollback-*.sql fájlokban): előbb a
--    46 `team_merge` (entity_merge_archive note LIKE '2026-12-26 forebet bulk%'
--    és payload->'team' van), majd a 18 `competition_merge`. A payload
--    tartalmazza az áldozat entitás/team/verseny/szezon sorait, a match_ids
--    listát, az aliasokat és a refeket. A dedupe-olt 37 meccs az
--    `ops.dedupe_archive`-ból állítható vissza.
-- 2) Ez a script: az ország-összevonás és a szezon-átcímkézés visszaállítása a
--    `ops.backup_20261226_*` táblákból.
--
-- A visszaállítás csak akkor konzisztens, ha az 1) lépés megtörtént (a törölt
-- szezonok és áldozat-sorok újra léteznek).

BEGIN;

-- Ország-sorok visszaállítása.
INSERT INTO core.country (id, code, name)
SELECT id, code, name FROM ops.backup_20261226_country_merge
ON CONFLICT (id) DO NOTHING;

-- Entitás / verseny / csapat ország-hivatkozások visszaállítása.
UPDATE core.entity e
SET country_id = b.country_id
FROM ops.backup_20261226_entity_country b
WHERE e.id = b.id;

UPDATE core.competition c
SET country_id = b.country_id
FROM ops.backup_20261226_competition_country b
WHERE c.id = b.id;

UPDATE core.team t
SET country_id = b.country_id
FROM ops.backup_20261226_team_country b
WHERE t.id = b.id;

-- Szezon-átcímkézés visszaállítása (a match-ek eredeti szezonja).
UPDATE core.match m
SET season_id = b.season_id
FROM ops.backup_20261226_match_season b
WHERE m.id = b.match_id;

-- Az átcímkézéshez létrehozott cél-szezonok törlése, ha már üresek.
DELETE FROM core.season s
WHERE s.id IN (SELECT id FROM ops.backup_20261226_created_season)
  AND NOT EXISTS (SELECT 1 FROM core.match m WHERE m.season_id = s.id)
  AND NOT EXISTS (SELECT 1 FROM core.standing st WHERE st.season_id = s.id)
  AND NOT EXISTS (SELECT 1 FROM fact.season_team_stats x WHERE x.season_id = s.id)
  AND NOT EXISTS (SELECT 1 FROM fact.season_player_stats x WHERE x.season_id = s.id);

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'forebet_bulk_repair_rollback', 'country',
       (SELECT id FROM core.country WHERE code = 'GB-ENG'),
       jsonb_build_object('script', 'rollback-2026-12-26-forebet-bulk-dup-repair.sql');
COMMIT;
