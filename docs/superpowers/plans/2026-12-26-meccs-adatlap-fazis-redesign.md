# Meccs-adatlap fázis-redesign végrehajtási terv

## Szelet

Az adatlap szerkesztett, fázisérzékeny újrarendezése a meglévő SwiftUI
nézetekkel és API-adatokkal. Külön backend vagy új külső függőség nem része.

## Lépések

1. [x] DTO és meglévő komponens leltár: saját modell/market outcome,
   Forebet + találati mezők, támadó/védekező coverage, esemény, lövés,
   felállás/játékos, sérült, H2H, tabella és bevezető szöveg.
2. [x] Az esemény-idővonal, meccsfej és tabellakivágat összeillesztése;
   az eseményfeed hiányát a státusz szerinti üres állapot jelzi.
3. [x] Közös fázismodell és tematikus szekciók: „Meccs előtt”, „Események”,
   „Statisztika”, „Egymás ellen”, „Források és háttér”.
4. [x] Pre-match nézet szerkesztett sorrendje: előrejelzések, összefüggések,
   forma/tabella, támadó-védekező mutatók, majd forrásrészletek.
5. [x] Live/post-match nézet fázissorrendje: eredményfej, események,
   statisztika/lövéstérkép, felállás, kontextus és pre-match vs. valóság.
6. [x] Kevés adatú ligák és hiányzó részek vizuális megoldása: a fázissorrend
   csak a ténylegesen adatot tartalmazó füleket mutatja; a timeline csak a
   már elindult meccsnél jelzi külön, ha a feed még nem érkezett meg.
7. [x] Külön bírói, büntető- és szögletnézet: referee metaadat, lap/fault,
   penalty miss/shootout, corners és pre-match corners átlag; csak a tényleg
   rögzített eseményből képzett idővonal.
8. [x] Visszafogott animációk, Reduce Motion környezeti feltétel, adaptív
   rács és AX leírás kódban és valódi nézetben ellenőrizve.
9. [x] Core/app tesztek és valódi macOS ellenőrzés kezdés előtt/élő/után,
   két ablakméreten. A hiányzó timeline és Forebet snapshot dokumentálva.

## Visszaállás

Az összes változás a `feat/ui-home-match-detail` branch-en készül. A
redesign commitjai visszavonhatók `git revert`-tel; adatbázist nem érint.
