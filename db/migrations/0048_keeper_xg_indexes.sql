-- 2026-12-16: részleges indexek a játékos-statisztika kapus és xG soraihoz.
--
-- A team-metrics és a meccs-részletező xG/kapus fallback lekérdezései a
-- 10,5 M soros fact.match_player_stats táblából csak néhány stat_key-t
-- olvasnak (Saves, Goals prevented, Expected goals (xG), xG Non-penalty).
-- A részleges indexek csak ezeket a sorokat indexelik, így a szezon/verseny
-- lekérdezés a teljes tábla helyett néhány ezer sort olvas.
--
-- Visszaállítási út: DROP INDEX fact.idx_mps_keeper_stats;
--   DROP INDEX fact.idx_mps_xg_stats;
-- (Csak olvasási teljesítményt adnak, adatot nem módosítanak.)

CREATE INDEX IF NOT EXISTS idx_mps_keeper_stats
    ON fact.match_player_stats (match_id, side, stat_key)
    WHERE stat_key IN ('Saves', 'Goals prevented');

CREATE INDEX IF NOT EXISTS idx_mps_xg_stats
    ON fact.match_player_stats (match_id, side, stat_key)
    WHERE stat_key IN ('Expected goals (xG)', 'xG Non-penalty');
