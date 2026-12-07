-- 2026-12-02 — téves "League Two" verseny-ország javítása (GB-SCT -> GB-ENG).
--
-- Háttér: a tipplap forrás 2026-12-01-én 11 angol League Two meccshez új
-- verseny-entitást hozott létre "League Two" néven GB-SCT országgal
-- (01a20c41-c1cb-73ac-9259-97e4be5b1d76). A kanonikus angol League Two
-- 01a1e933-6798-75c2-a9d9-dbf210a475d2 (GB-ENG, 17 571 meccs).
--
-- Bizonyíték: a 11 meccs mindegyikének mindkét klubja GB országú (Accrington,
-- Crewe, Barnet, Rotherham, Cheltenham, Rochdale, Oldham, Bristol Rvs,
-- Crawley Town, Port Vale, Gillingham, Swindon, Grimsby, Colchester,
-- Newport County, Walsall, Northampton, Fleetwood Town, York, Shrewsbury),
-- mind 2026-12-01-i, eredmény nélküli, és csak tipplap provenance-szel jött
-- létre. Skót League Two-ban ezek a klubok nem játszanak.
--
-- Ez a script csak az országot javítja (a verseny-merge külön, a meglévő
-- `footballctl identity merge-competition` paranccsal fut, mert az ellenőrzi
-- a szezon-/alias-/ref-ütközéseket és archivál).
--
-- Futtatás: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>
-- Idempotens: ha az ország már GB-ENG, 0 sort ír.
-- Visszaállítás: UPDATE core.competition SET country_id='01a1f43f-4833-700d-a7d8-fa8d575b0744'
--               WHERE id='01a20c41-c1cb-73ac-9259-97e4be5b1d76';
--               (a merge előtt; a merge után az entitás merged_into_id-ját és a
--               match/season sorokat az ops.entity_merge_archive őrzi.)

BEGIN;

DO $$
DECLARE
    dup_id  uuid := '01a20c41-c1cb-73ac-9259-97e4be5b1d76';
    eng_id  uuid := '01a1c9bf-3dcd-70a3-97a9-43fcc03b6003';
    sct_id  uuid := '01a1f43f-4833-700d-a7d8-fa8d575b0744';
    match_cnt int;
    foreign_clubs int;
    tipplap_only int;
BEGIN
    SELECT count(*) INTO match_cnt FROM core.match WHERE competition_id = dup_id;
    IF match_cnt <> 11 THEN
        RAISE EXCEPTION 'előfeltétel: 11 meccs várt a duplikált versenyben, talált: %', match_cnt;
    END IF;

    -- Minden érintett klub GB országú kell legyen (nem GB-SCT).
    SELECT count(*) INTO foreign_clubs
      FROM core.match m
      JOIN core.team t ON t.id IN (m.home_team_id, m.away_team_id)
      LEFT JOIN core.country co ON co.id = t.country_id
     WHERE m.competition_id = dup_id AND co.code IS DISTINCT FROM 'GB';
    IF foreign_clubs <> 0 THEN
        RAISE EXCEPTION 'előfeltétel: % klub nem GB országú', foreign_clubs;
    END IF;

    -- Csak tipplap provenance: ez a forrás hozta létre a téves versenyt.
    SELECT count(*) INTO tipplap_only
      FROM core.match m
     WHERE m.competition_id = dup_id
       AND NOT EXISTS (
           SELECT 1 FROM fact.provenance p
             JOIN stage.observation o ON o.id = p.observation_id
             JOIN ops.source s ON s.id = o.source_id
            WHERE p.subject_kind = 'match' AND p.subject_id = m.id AND s.code = 'tipplap');
    IF tipplap_only <> 0 THEN
        RAISE EXCEPTION 'előfeltétel: % meccsnek nincs tipplap provenance-e', tipplap_only;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM core.country WHERE id = eng_id AND code = 'GB-ENG')
       OR NOT EXISTS (SELECT 1 FROM core.country WHERE id = sct_id AND code = 'GB-SCT') THEN
        RAISE EXCEPTION 'előfeltétel: a GB-ENG / GB-SCT ország-sor nem található';
    END IF;
END $$;

WITH corrected AS (
    UPDATE core.competition
       SET country_id = '01a1c9bf-3dcd-70a3-97a9-43fcc03b6003'::uuid,
           tier = 4
     WHERE id = '01a20c41-c1cb-73ac-9259-97e4be5b1d76'::uuid
       AND country_id = '01a1f43f-4833-700d-a7d8-fa8d575b0744'::uuid
    RETURNING id, name, country_id, tier
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'competition_country_correction', 'competition', c.id,
       jsonb_build_object(
           'reason', 'tipplap 11 angol League Two meccshez GB-SCT versenyt hozott létre; a klubok GB országúak',
           'policy', 'league-two-country-2026-12-02',
           'old_country', 'GB-SCT',
           'new_country', 'GB-ENG',
           'tier', c.tier,
           'next_step', 'footballctl identity merge-competition a kanonikus GB-ENG League Two-ba'
       ), now()
  FROM corrected c;

DO $$
DECLARE
    code text;
BEGIN
    SELECT co.code INTO code
      FROM core.competition c LEFT JOIN core.country co ON co.id = c.country_id
     WHERE c.id = '01a20c41-c1cb-73ac-9259-97e4be5b1d76';
    IF code IS DISTINCT FROM 'GB-ENG' THEN
        RAISE EXCEPTION 'utóellenőrzés: a verseny országa nem GB-ENG (hanem %)', code;
    END IF;
END $$;

COMMIT;
