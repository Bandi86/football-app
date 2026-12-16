-- 2026-12-16: gyorsító indexek a napi feed, csapat-adatlap és verseny-adatlap
-- dátumtartomány + csapat/verseny szűréseihez.
--
-- A korábbi lekérdezések a (m.kickoff_at AT TIME ZONE tz)::date BETWEEN ...
-- kifejezést használták, ami nem használható indexként: 1,2 M meccs teljes
-- beolvasása miatt hideg cache-nél 2-30 s volt egy oldal betöltése. A
-- lekérdezések UTC-határra lettek átírva (idx_match_kickoff), a csapat- és
-- versenyszűrőhöz pedig ezek az indexek kellenek.
--
-- Visszaállítási út: DROP INDEX core.idx_match_home_team_kickoff;
--   DROP INDEX core.idx_match_away_team_kickoff;
--   DROP INDEX core.idx_match_competition_kickoff;
-- (Csak olvasási teljesítményt adnak, adatot nem módosítanak.)

CREATE INDEX IF NOT EXISTS idx_match_home_team_kickoff
    ON core.match (home_team_id, kickoff_at);

CREATE INDEX IF NOT EXISTS idx_match_away_team_kickoff
    ON core.match (away_team_id, kickoff_at);

CREATE INDEX IF NOT EXISTS idx_match_competition_kickoff
    ON core.match (competition_id, kickoff_at);
