# Meccs-adatlap fázis- és információtervezés

## Cél

A meccs-adatlap a kezdés előtt, élőben és a lefújás után is az adott
állapothoz illő kérdésekre válaszoljon. A jelenlegi, tíz egyenrangú fülre
bontott nézet helyett legyen fázisonként rendezett, szekciónavigációval
vezetett adatlap, egyértelmű fő fókuszokkal. A ritka adatot ne nagy üres panel foglalja el;
forrás, frissesség és bizonytalanság maradjon látható.

## Kutatási tanulságok

- A FotMob a tények, kommentár, felállás, tabella és statisztika köré rendezi
  a meccsnézetet; a lövéstérkép és csapatmutatók segítenek megérteni, hogyan
  alakult ki az eredmény.
- A SofaScore a meccs eseményeit, részletes statisztikáit, tabelláját és
  egymás elleni nézetét elkülöníti, de könnyen bővíthető vizuális blokkokkal.
- A Flashscore a preview-t, eseményeket, felállást, statisztikát, H2H-t és
  meccsriportot külön adatcsaládként kínálja.
- A Football App saját előnye az ellenőrzött tények, a forrás-metaadatok,
  a pre-match pillanatkép, a modell–piac összevetés és az as-of tabella.
  Ezeket nem szabad összemosni utólagos tényekkel vagy generált szöveggel.

Hivatkozások: FotMob https://www.fotmob.com/ ; SofaScore
https://www.sofascore.com/ ; Flashscore https://www.flashscore.com/ .
Kiegészítő szekció-összefoglalók: https://football-stats.co.uk/live-score-apps/fotmob/
és https://with-bet.com/tools/stats/sofascore . A külső oldalak minták az
információs architektúrához, nem vizuális másolatok.

## Fázisok és tartalmi sorrend

Az első implementáció fázisonként rendezett, keskeny vízszintes szekciófüleket
használ. A nézet egy szekciót mutat egyszerre, ezért az aktív blokk teljes
szélességét kapja; az adat nélküli fülek nem kerülnek a sorba. Az áttekintés
mindig megmarad, és a hiányzó, de az adott státuszban várt eseményfeed rövid,
tényszerű státuszt kap az események szekcióban.

Az adatlap ne csak technikai adatlap legyen: az állapot és az adatok alapján
fűzze össze, mit vártunk, mi történt, és mi látszik az utólagos mutatókból.
Minden blokk a forrásával, időbélyegével és bizonyosságával együtt jelenjen
meg. A sok tartalom rétegezett: a fő összefüggés látszik először, a részletes
táblák és nyers kutatási mezők egyértelműen címkézett további szekcióba
kerülnek.

### Kezdés előtt

1. **Meccsfej:** verseny/forduló, csapatok, kezdési idő és helyszín; a
   kezdőcsapat állapota külön jelzés (várható, megerősített, nincs adat).
2. **Meccselőzetes:** rövid, forrással és rögzítési idővel jelzett összefoglaló;
   hiányzók és szezonmutatók csak ha vannak.
3. **Forma és tabellahelyzet:** közös, hazai/vendég bontású vizuális
   összehasonlítás, utolsó öt meccs, helyezés körüli tabellakivágás.
4. **Piac és modell:** valószínűségek és odds csak a külön megjelölt
   forrás/frissesség/trust mellett; nincs tanácsként tálalás.
5. **H2H, következő meccsek, kutatási részletek** másodlagos rétegben.

Kezdés előtt a tartalmi csomag tehát: (a) saját modell előrejelzése és
modellverziója, (b) Forebet előrejelzés és piacai, külön forráskártyaként,
(c) támadó mutatók (gól/xG/lövések), (d) védekező mutatók (kapott gól/xGA,
kapott lövések, clean sheet), (e) forma és bajnoki helyezés, (f) sérült/
hiányzó játékosok és elérhető lineup státusz, (g) bevezető szöveg, külön
megjelölve, ha generált.

### Élőben

1. **Élő eredmény** nagy fókusz, perc/státusz, félidei állás és a score friss
   állapotának jelzése.
2. **Esemény-idővonal** a gólokkal, lapokkal, cserékkel; a legfrissebb esemény
   vizuálisan kiemelve, de visszafogott animációval.
3. **Meccs alakulása:** lövéstérkép, csapatstatisztika és (ha a backend adja)
   momentumdiagram. A hiányzó momentum nem helyettesíthető becsléssel.
4. **Felállás és játékosok**, utána tabella/H2H és odds.
5. **Saját és Forebet előrejelzés** csak „meccs előtti rögzített kép” jelöléssel;
   élő eredményként vagy frissített tényként nem jelenhet meg.

### Lefújás után

1. **Végeredmény és gólmenet**, hosszabbítás/tizenegyesek egyértelmű
   megkülönböztetésével.
2. **Mérkőzés története:** idővonal és fázisonkénti fordulópontok.
3. **Teljesítmény összevetése:** xG/lövések és rögzített csapatmutatók,
   lövéstérkép; adatforrás és lefedettség.
4. **Felállás/játékosadatok**, összevetve a gólszerzőkkel/cserékkel.
5. **Tabella változása/állapota:** a meccs időpontjához tartozó pillanatkép
   egyértelmű dátummal; aktuális tabella nem állítható be történeti állapotnak.
6. **Pre-match vs. actual** külön elemzési blokk, nem a meccstények közé
   keverve; modell/odds értékelés csak akkor, ha a szükséges mérés megvan.
7. **Saját modell és Forebet eredményessége** elkülönített validáció: a
   modell valószínűségét és a tényleges kimenetelt összeveti; Forebetnél a
   forrásból rögzített tippeket és találatot mutatja. Egy találat nem jelent
   modellminőséget; hiányzó piaci/valószínűségi adatnál nincs százalékos
   „pontosság” állítás.
8. **Bíró** külön meccsinfó blokk: név, meccshez rögzített kártyák/faultok
   és a büntetőesemények, ha ezek meccs-szinten rendelkezésre állnak.
   Játékvezetői szezonátlag vagy „szigorú bíró” állítás csak külön bírói
   mintából számítható, a jelenlegi referee név önmagában nem alap hozzá.
9. **Büntetők** saját eseménykártya: megítélt/rúgott/kihagyott és
   párbaj-büntetők megkülönböztetve; idő, játékos és eredmény az incidensből.
   Az egyszerű `home_pens/away_pens` tizenegyespárbaj eredmény, nem a
   mérkőzésen megítélt büntetők száma.
10. **Szögletek** külön elemzőlap: meccs összes csapatszöglete, hazai/vendég
    bontás és pre-match szögletátlag/lefedettség. Időpontos szöglet-timeline
    csak akkor, ha az incidensfeed ténylegesen tartalmaz sarokrúgás-típust.

## Tartalmi katalógus

| Blokk | Adat és vizuális forma | Fő fázis | Megjegyzés |
|---|---|---|---|
| Saját modell | 1X2 esély sáv, várható gól, legvalószínűbb eredmény, piac/edge táblázat | pre/live háttér/post validáció | modellverzió és capture idő kötelező |
| Forebet | előrejelzett piacok, tipp, százalékok, várható score | pre, post visszatekintés | eredeti forrás és rögzítési dátum; „nem ellenőrzött forrásjóslat” |
| Támadás | gólátlag, xG, lövések, kaput találó lövések, nagy esély csak ha elérhető | mindhárom | páros összehasonlító sor, minta/coverage címke |
| Védekezés | kapott gól/xGA, ellenfél lövései, clean sheet, mentések ha vannak | mindhárom | hiányzó adat nem nulla; összehasonlítható coverage |
| Forma | utolsó 5 eredmény, pont, rúgott/kapott gól, xG trend | pre; post kontextus | mérkőzés előtti formát ne keverje az utánaival |
| H2H | összesítő és időrendi korábbi meccsek | pre/post | minta elemszám és dátumtartomány |
| Bajnokság | csapatok közeli tabellakivágata és pozíció/forma | pre; post állapot | snapshot ideje és verseny/szezon |
| Események | timeline gól/lap/csere és score állapot | live/post | időrend, hosszabbítás-percek megőrzése |
| Felállás/játékosok | pálya, kezdő/csere, játékos mutatók | pre ha confirmed; live/post | várható/confirmed státusz |
| Sérültek | csapatonkénti hiányzók és státusz | pre/live | forrás szerint; üres adat nem „nincs sérült” |
| Bevezető | rövid összefüggő összefoglaló | pre/post | generált szöveg külön jelölve, tényhivatkozásokkal |
| Összevetés | pre-match várakozás kontra tényleges eredmény és stat | post | ugyanaz a metrika és időablak |
| Bíró | referee név, lap/fault/büntető meccsadattal | live/post | nincs bírói stílus-következtetés további történeti adat nélkül |
| Büntetők | missed penalty és penalty shootout incidensek, score és játékos | live/post | a shootout és a rendes játékidős büntető külön |
| Szögletek | corners meccsstat és pre-match for/counter átlag | pre/live/post | idővonal csak sarokrúgás incidensből |

## Közös vizuális nyelv

- A fejléc rögzített, kompakt; státusz és eredmény dominál, az entitások
  kattinthatók.
- 12 oszlopos, adaptív rács; nagy ablakban két oszlop, keskenyben egy.
- Szín csak státuszt és összehasonlítási irányt jelez. A csapatok következetes
  színei, semleges háttér, kontrasztos számok és rövid feliratok.
- Diagram csak összehasonlítható, megnevezett mértékegységű adatból készül.
  Minden diagramhoz szöveges/AX összefoglaló és táblázatos érték tartozik.
- Animáció: szekcióváltás finom áttűnés, új live esemény rövid highlight,
  diagram betöltése visszafogott; Reduce Motion mellett nincs mozgás.
- A szekciók hiányzó adatait nem mutatjuk alapértelmezett üres lapként.
  Összetett/ritkán használt blokkok összecsukható „További adatok” alá
  kerülhetnek, a fő történetben csak releváns tartalom marad.
- Mindegyik tényblokkon látható adatállapot: forrás, rögzítési idő, ellenőrzés
  vagy „nincs adat” magyarázat. Generált szöveg külön jelölendő.

## Meglévő adatlefedettség

`MatchDetail` már ad eredményt, félidőt, hosszabbítást, tizenegyest, helyszínt,
időjárást, játékvezetőt, meccsstatisztikát, xG-t, eseményeket, formát,
H2H-t, pre-match átlagokat, következő meccseket és tabellakivágatot.
`MatchMicro` ad felállást, játékosstatisztikát és lövéseket. Az `analysis`
modell–piac adatot, formát és H2H-t ad. Az adatmodellben nincs momentum-
idősor vagy tabella-előtte/utána diff; ilyen vizualizáció csak új adatforrás/
kontrakt után kerülhet be. Az aktuális szelet nem vezet be backend mezőt.

Konkrét jelenlegi források a kliensben:

- Saját modell: `/analysis` `model`, `predictions`, `market_outcomes`;
  modellverzió, `as_of`, quality, 1X2/egyéb piac valószínűség, fair odds,
  edge, elérhető piaci ár, bookmaker, trusthoz szükséges source/capture idő.
- Forebet: `MatchInsight.forebet`; piac, pick, valószínűség-felosztás,
  tippelt eredmény, actual/hit, trendek, forma, tabella és sérülések;
  `predictionCapturedAfterKickoff` jelzővel az as-of érvényesség.
- Saját forma/H2H/tabella: `analysis.form`, `analysis.h2h`, `analysis.table`,
  valamint `MatchDetail.tableSlice`, `homePosition`, `awayPosition`; a
  research snapshot külön `snapshotAt` időt hordoz.
- Támadás/védekezés: `PrematchStats` gól/xG/lövések/szögletek/kártyák/
  clean-sheet átlagok és metrikánkénti coverage; match-szintű
  `MatchTeamStatsPayload`, `homeMetrics`/`awayMetrics` és statisztika capture.
- Történet: `incidents`, `shots` (helyzet, perc, xG), `lineups`, `playerStats`;
  felállás szerep és capture idővel, játékosmutató rögzítési idővel.
- Személyi és narratív kontextus: `insight.injuries`, `previewHu`,
  `matchReportHu`; a generált riport `generated`, `verified`, `source` és
  `generatedAt` mezőkkel külön jelölendő.

Ezek a mezők lehetővé teszik a modell és Forebet előzetes jelzésének,
valamint néhány forrásjóslat tényleges találatának megjelenítését. Nem
igazolnak automatikusan statisztikai minőséget: ROI, kalibráció vagy
„modell pontossága” csak megfelelő, historikus mérési adatsorból állítható.

## Elfogadási feltételek

- A fázis automatikusan a match status alapján változik; kezdés előtt, élőben
  és befejezett meccsen a fő sorrend más.
- A Timeline, tabella, összehasonlítás, lövéstérkép, lineup, xG és odds
  megtalálható a megfelelő fázisban, adat hiányakor nincs félrevezető grafikon.
- A hosszú, ismétlődő fül-sor helyett a fő történet olvasható; további
  részletek továbbra is elérhetők.
- Animációk Reduce Motion kompatibilisek; minden adatvizualizáció kap
  akadálymentes szöveges alternatívát.
- Valódi macOS viselkedés ellenőrzése mindhárom fázisban, legalább két
  ablakméreten; magyar feliratok és AX szövegek visszaolvasva.
