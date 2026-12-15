-- 2026-12-12: csapatpár + kickoff-ablak index.
--
-- A napi feed `date_only` orphan-guardja és a duplikátum-keresés
-- (least/greatest csapatpár + ±3 nap) e nélkül a teljes meccstáblát
-- pásztázza soronként; mért hatás: a /v1/day végpont 60 s timeout.
-- Az index pontosan a guard kifejezésére illeszkedik.
--
-- Visszaállítási út: DROP INDEX core.idx_match_pair_kickoff;
-- (Az index csak olvasási teljesítményt ad, adatot nem módosít.)

CREATE INDEX IF NOT EXISTS idx_match_pair_kickoff
    ON core.match (
        least(home_team_id, away_team_id),
        greatest(home_team_id, away_team_id),
        kickoff_at
    );
