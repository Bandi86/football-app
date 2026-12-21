-- 2026-12-21: Forebet pre-match blokk a research insight mellett.
--
-- Miért: a FootballResearch api/v1 match detail JSON új top-level `forebet`
-- blokkot kap (10 piac előrejelzés + valószínűségek/coef, forma, H2H, tabella,
-- overall stats, trendek, sérültek, intro; forrás- és rögzítésjelöléssel).
-- A v2 a meglévő research insight úton tárolja, külön oszlopban, hogy a
-- research saját `prediction` (poisson_v1) blokkjával ne keveredjen.
--
-- Visszaállítási út: ALTER TABLE fact.match_insight DROP COLUMN IF EXISTS
-- forebet; a tábla többi oszlopa és a többi tábla érintetlen. A migráció
-- visszafordíthatatlan adatot nem hoz létre.

BEGIN;

ALTER TABLE fact.match_insight ADD COLUMN IF NOT EXISTS forebet jsonb;

COMMIT;
