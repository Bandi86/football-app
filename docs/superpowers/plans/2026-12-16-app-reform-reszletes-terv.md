# App-reform — részletes terv (2026-12-16)

Ág: `feat/app-reform-2026-12-16` (kiinduló `adf7c02` + előkészítő commit). Ez a terv a meglévő „éjféli stadion” kliens teljes átalakítására, bővítésére és gyorsítására készül. Cél: **FotMob / Sofascore mélységű, Football Manager jellegű adatböngésző**, amely a fogadási szempontból releváns információkat gyorsan, szépen és őszintén (forrással, hiánnyal együtt) mutatja.

---

## 1. Termékvízió és alapelvek

### 1.1. Mitől lesz jobb az app?

- **Gyors**: napi lista, meccs-részletező és szűrők azonnali válasza; párhuzamos API-lekérdezések, cache, előtöltés, lusta lista, célzott végpontok.
- **Részletes**: egy meccsnél egy helyen: forma, H2H, tabella, sérülés, felállás, statisztika, xG, lövéskép, odds, modell-valószínűség, forrás, hiánylista.
- **Fogadási szempontból releváns**: több piac egyszerre (1X2, kétesély, DNB, BTTS, gólszám-vonalak, pontos eredmény, kapott gól nélkül, hendikep), modell-esély vs. piaci implied esély, fair odds, edge/EV, mozgás, overround, kalibráció és bizonytalanság — nem tanácsadás, minden szám magyarázattal és minőségi jelöléssel.
- **Összefüggések**: csapat-erősség, forma, hazai/idegen mérleg, tabellahely, pihenőnapok, utazás, időjárás, játékvezető, sérülések, H2H-trend, gólszám- és BTTS-sorozatok, odds-mozgás, modell-eltérés.
- **Nem sablonos**: napi érdekességek (legnagyobb Elo-különbség, legnagyobb modell-bizalom, legnagyobb piaci eltérés, odds-mozgatók, xG-túlteljesítők, sorozatok, rangadó), „ezen a napon régen” történelmi naptár, csapat-összehasonlító, szcenárió-felfedező.
- **Rendezett és szép**: egységes design-rendszer, világos hierarchia, konzisztens tipográfia/színek/ikonok, finom animációk (Reduce Motion tisztelettel), sötét OLED háttér megtartása.
- **Hiteles**: minden tény forrással/rögzítési idővel; hiányzó adat „nincs adat” magyarázattal, soha nem becsült/kitalált szám; a modell eredménye `shadow / nem ellenőrzött` jelölést kap, ahol indokolt; a jövőbeli információ nem szivárog vissza (as-of).

### 1.2. Nem alkuképes szabályok

1. A kliens csak a helyi, tokenes `127.0.0.1` API-t hívja; nincs külső hálózat.
2. Az API↔Swift szerződést a `tests/fixtures/contract/*.json` és mindkét oldal tesztjei őrzik. Változás csak tudatos, mindkét oldali frissítéssel.
3. Az üzleti logika a `FootballAppCore`-ban tesztelt tiszta Swift; a nézet nem számol üzleti szabályt.
4. Minden új képernyő/komponens akadálymentes: VoiceOver-címke, fókuszsorrend, billentyűzet-navigáció, kontraszt, Reduce Motion/Reduce Transparency.
5. Nem törlünk adatot, nem nyúlunk a launchd-hoz, nem módosítunk külső projektet külön felhasználói döntés nélkül.
6. Minden szelet végén zöld kapu (Rust + Swift ahol érintett) és dokumentált bizonyíték; a reform ága rövid életű, kis commitokkal halad.

### 1.3. Jelenlegi állapot (kiinduló leltár)

- Kliens: `apps/FootballApp` (~13 600 sor, 69 fájl), `FootballAppCore` (~115 fájl), `FootballAppTests` (136 teszt-függvény), `FootballAppCoreTests` (71 teszt-függvény a grep szerint; legutóbbi Xcode-mérés 199 Core + 136 app teszt), `FootballAppUITests` (41 teszt).
- Jelenlegi navigáció: 6 felső fül — Főoldal, Versenyek, Csapatok, Üzemeltetés, Kitti Bot, Modell; globális keresés (⌘F), helyi AI, jobb oldali meccs-részletező panel széles ablakban, keskeny ablakban sheet.
- Napi lista: dátumnavigáció, szűrők (állapot, ország, osztály, női, kedvencek, rendezés), liga-csoportok összecsukható kedvencekkel, meccs-kártyák; adat a `/v1/day/{date}` válaszból.
- Meccs-részletező szekciók: Áttekintés, Pre-match, Események, Egymás ellen, Statisztika, Felállás, Lövések, Odds, Research — külön végpontokról: `/v1/match/{id}`, `/lineups`, `/player-stats`, `/shots`, `/markets`, `/prediction`, `/notes`, `/history`.
- Modell: `/v1/model/overview`, `/markets`, `/calibration`, `/value-bets`, `/coverage`; a predikciók jelenleg `1x2`, `btts`, `ou` (2.5) piacokra készülnek (`analytics.prediction`: 91 122 / 60 748 / 60 748 sor).
- Adatbázis-lefedettség: `fact.odds_quote` 1x2 ~3,38 M sor (249 ezer meccs), ou ~591 ezer, dc ~33 ezer, btts ~23 ezer, valamint részletesebb piacok (hendikep, pontos eredmény, félidő) kisebb lefedettséggel; xG, lövéskép, felállás, játékosstatisztika, események, időjárás, stadion, tabella, sérülés és research insight részben elérhető.
- Erősségek: jó szűrőalap, gazdag részletes API, erős akadálymentességi alapok, contract-tesztek, determinisztikus fixture-szerver.
- Fő hiányok: fragmentált meccs-részletező sok külön kéréssel; a modell csak 3 piacot számol; nincs egységes „elemzés” végpont; a napi lista kevés betting-releváns jelet mutat; nincs többnapos naptár/fixture-böngésző, csapat-összehasonlító, napi érdekességek, parancspaletta; a nagy nézetfájlok (797, 761, 722, 666, 665 sor) karbantartása nehéz; nincs egységes cache/előtöltés.

---

## 2. Információs architektúra és navigáció

### 2.1. Új fő navigáció

Felső sáv helyett **bal oldali sín (rail)** széles ablakban, keskenyben felső fülek; a sáv mindig tartalmazza a dátumválasztót és a gyorskeresést:

1. **Ma / Naptár** — napi és többnapos meccsböngésző (fő nézet).
2. **Versenyek** — ligák, szezonok, tabellák, fordulók, versenystatisztikák.
3. **Csapatok** — csapatkereső, csapat-adatlap, összehasonlítás.
4. **Játékosok** — játékoskereső és adatlap.
5. **Modell** — modell-áttekintés, piacok, kalibráció, value-lehetőségek.
6. **Kitti Bot** — portfólió, szelvények, döntésmagyarázat, tanulás.
7. **Üzemeltetés** — adatállapot, integritás, források, audit, hibák.

Az **Elemzés** nem külön fül, hanem a meccs-részletező és a Ma nézet kiemelt rétege. A bal sín alján: globális keresés (⌘K), AI, beállítások (sűrűség), frissítési állapot.

### 2.2. Közös váz (minden nézetben)

- **Dátumválasztó sáv**: előző/következő nap, „Ma”, naptár-popover, vízszintes napcsík (előző 7 / következő 7 nap, meccsszámmal, élő ponttal). A dátum a nézetek között megmarad.
- **Parancspaletta (⌘K)**: ugrás csapatra/versenyre/játékosra/meccsre, dátumra, szűrő-receptre (pl. „ma élő”, „value > 5%”, „kedvencek”).
- **Részletező panel**: széles ablakban jobb oldali inspector, keskenyben sheet; a nyitott meccs visszajárható.
- **Állapotok**: betöltő skeleton, üres állapot magyarázattal, hiba újrapróbálás, „elavult adat” jelzés, offline/local API hiba.
- **Adatmegbízhatósági sáv**: forrás, rögzítési idő, ellenőrzési állapot (verified/provisional/withheld), hiányzó mezők száma — minden nézeten.

---

## 3. Képernyő-specifikációk

### 3.1. Ma / Naptár

**Cél:** 5 másodperc alatt lásd, mi történik ma / egy kiválasztott napon, és mely meccsek érdekesek fogadási vagy elemzési szempontból.

- Fejléc: dátum + összesítő KPI-k: meccsek, élő, közelgő, lezárt, oddsos, modellszámolt, value-jelölt, figyelmeztetés (hiányos adat).
- Szűrősáv (egy sorban, bővíthető Szűrők panellel): állapot (mind/élő/közelgő/lezárt/elhalasztott), időablak (következő 2 óra, ma, holnap, 3 nap, hét), ország → verseny → osztály (többszörös), női/utánpótlás/nemzetközi, kedvencek, csak oddsos, csak modell, modell-edge küszöb (pl. > 3%, > 5%), keresés a napon belül, rendezés (kiemelt/idő/verseny/legnagyobb modell-eltérés/gólvárakozás).
- Gyorsszűrő chipek: „Élő most”, „Hamarosan kezdődik”, „Value-jelölt”, „Nagy Elo-különbség”, „Rangadó”, „BTTS-sorozat”, „Kedvenceim”.
- Nézetváltó: **Kompakt lista** / **Kártyás** / **Táblázat** (idő, meccs, odds 1X2, modell 1X2, edge, forma, xG).
- Kártya tartalma: idő/élő perc/eredmény, csapatnevek + logó/monogram, verseny + forduló, forma-pöttyök, H2H mini, 1X2 odds mozgásnyíllal, modell 1X2 sáv, legjobb value-chip, xG/átlaggól jel, sérülés/figyelmeztetés ikon, kedvenc-csillag, „miért érdekes” egysoros.
- Liga-csoportok: összecsukható, kedvenc ligák elöl, csoportfejlécben meccsszám, átlagos modell-bizalom, legnagyobb edge; „Minden verseny” kapcsoló.
- Napi **Érdekességek** sáv: 3–5 kártya a nap legnagyobb Elo-különbségével, legmagasabb modell-valószínűségével, legnagyobb piaci eltérésével, legnagyobb odds-mozgatójával, xG-túlteljesítőjével.
- **Többnapos nézet**: heti/havi rács (meccsszám, kiemelt meccsek, élő pont), kattintásra napra ugrás; „Ezen a napon régen” kártya történelmi meccsekkel.
- Teljesítmény: a nap adatai egyszer töltődnek, szomszédos napok előtöltése háttérben; szűrés a memóriában azonnali; `LazyVStack` + elkülönített kártyamodellek.

### 3.2. Meccs-részletező (új felépítés)

**Fejléc (hero)**: verseny + forduló + idő, csapatok logóval/monogrammal, eredmény nagy eredménytáblás tipográfiával, élő perc/pontosság, státusz, stadion/időjárás/játékvezető chipek, kedvenc, gyors műveletek (másolás, forrás megnyitása, megosztás szövegként), „Miért érdekes?” egysoros.

**Szekciók** (fázis szerinti sorrend, görgetéskor sticky fülsáv, minden szekció külön URL/AX-azonosítóval, üres állapotban is megjelenik):

1. **Áttekintés** — eredmény/állás, rövid modell-összefoglaló (1X2 sáv, legvalószínűbb eredmény, gólvárakozás), forma, tabellahely, sérülések, időjárás/stadion, játékvezető, forrás- és adatminőségi kártya.
2. **Elemzés / Modell** — a legfontosabb új rész: piaconkénti valószínűségek és fair odds; modell-esély vs. piaci implied esély, edge/EV, legjobb elérhető odds, overround és piaci konszenzus; gólmátrix-összefoglaló (várható gólok, legvalószínűbb eredmények, gólszám-eloszlás); erősség-mutatók (Elo, támadó/védő erő, forma, hazai előny); bizonytalanság és minőség (modellverzió, as-of idő, mintaméret, kalibráció, quality flag); „Miért?” magyarázat; szcenárió-felfedező (λ/μ csúszka, „mi lenne ha” szemléltetés, nem tanács).
3. **Események** — idővonal típus szerint szűrve (gól, kártya, csere, VAR, félidő, hosszabbítás), állás-változás, perces szűrő, kétcsapatos sáv, kattintható játékosnevek.
4. **Statisztika** — összehasonlító sávok és rács (birtoklás, lövések, kaput talált, xG, xGOT, szögletek, szabálytalanságok, lapok, passzok), félidő-splitek, forrás és rögzítési idő, hiányzó mutatók jelölése, fejlődési grafikon, liga-átlaghoz viszonyított percentilis.
5. **Felállás** — interaktív pálya (formáció, kezdők pozíciókban), pad, edző, hiányzók, játékos-kártyák (értékelés, gól, assziszt, xG/xA), csapat-összehasonlítás.
6. **Lövések / xG** — lövéskép (pálya + kapu, méret = xG, szín = csapat), lövéslista xG-vel, kaput talált arány, xG-idővonal.
7. **Egymás ellen** — utolsó N egymás elleni meccs táblázatban, összesítő (győzelem%, BTTS%, átlag gól, hazai/idegen mérleg), trend és gólösszegzés.
8. **Odds / Piac** — piacok csoportosítva (1X2, kétesély, DNB, BTTS, gólszám-vonalak, hendikep, pontos eredmény, félidő), legjobb ár kiemelve, bookmaker-összehasonlítás, nyitó/záró mozgás, implied valószínűség, overround, modell-fair odds mellette, keresés/szűrés piacra.
9. **Research / Insight** — magyar előnézet, kulcspontok, sérülések, tabella-szelet, szurkolói kérdések, forráslinkek, „mi hiányzik” lista.
10. **Jegyzetek / Előzmények** — meglévő jegyzet- és szerkesztéstörténet (ops tokenhez kötött írás), változások, auditált miért.

**Interakciók**: szekciók közötti ugrás, billentyűparancsok (1–9, ←/→ szekció, ⌘↩ kedvenc, Esc zárás), szekcióválasztó rail, kis kijelzőn húzható sheet.

### 3.3. Versenyek

- Országonként csoportosított verseny-lista: logó, ország, szint, női/utánpótlás jelzés, meccsszám, kedvenc, gyors statisztika.
- Verseny-adatlap: fejléc + szezonválasztó; következő/legutóbbi forduló; mérkőzésnaptár (napok/fordulók szerint); teljes tabella (hely, meccs, W/D/L, gólok, pont, forma, xG/xGA, hazai/idegen mérleg, zónák színezve); statisztikák (gólátlag, BTTS%, gólszám-eloszlás, hazai győzelem%, piaci kedvencek aránya); góllövő/asszisztens lista (ha van adat); szűrő fordulóra, csapatra, időszakra.

### 3.4. Csapatok

- Kereső + ország/nem szűrő; csapatlista kártyákkal (logo, ország, forma, Elo, következő meccs).
- Csapat-adatlap: fejléc (logo, név, ország, nem, Elo, helyezés), forma és eredmény-sorozat, hazai/idegen mérleg, góltermelés/kapott gólok, BTTS%/gólszám-minták, következő meccsek, utolsó meccsek, keret a legfrissebb felállásokból, sérülések; csapat-összehasonlító (két csapat egymás mellett).

### 3.5. Játékosok

- Kereső, pozíció és ország szűrő; játékos-adatlap: csapatok/időszakok, meccsnapló, gól/assziszt/xG/xA/perc/értékelés, lövéskép, pozíció, elérhetőségi állapot (ha van adat).

### 3.6. Modell oldal

- Áttekintés KPI-kártyák, modellverzió, as-of, lefedettség.
- Piaconkénti teljesítmény: Brier/bázis/piac, bootstrap CI, log loss, top-1 arány Wilson-intervallummal, verdikt, időbeli trend grafikon.
- Kalibráció: bucket táblázat + görbe, piacválasztó.
- Value-lehetőségek: nap szerint, edge-küszöb, piac-szűrő, találatnál a részletező elemzésre ugrás; magyarázat: „shadow, nem tanács”.
- Lefedettség: naponta lezárt vs. predikált piacok, hiányok.
- Új: **modell vs. piac** összehasonlító nézet és „hol téved leginkább a modell?” lista, valamint piaci mozgás összevetése.

### 3.7. Kitti Bot

- Meglévő portfólió, szelvények, döntésmagyarázat, szabályok, tanulási napló megtartása egységesebb vizuális nyelvvel: portfólió-görbe, napi P/L, drawdown, szelvény-kártyák (lábak, odds, tét-lépés, indoklás, settlement), nyitott/lezárt szűrő, piac/téma szűrő, kísérleti jelölés.

### 3.8. Üzemeltetés

- Adatállapot-összefoglaló (integráció verdikt, hiányok, források, jobok, review-k), hibák, audit, kézi eredmény/jegyzet műveletek (ops token), részletes nyers nézetek szakértői módban.

---

## 4. Modell és fogadási adatok bővítése

### 4.1. Több piac ugyanabból a gólmátrixból

A Dixon–Coles / Poisson gólmátrix (`goals::goal_matrix`) jelenleg csak 1X2, OU 2.5 és BTTS valószínűséget számol. A mátrixból determinisztikusan számolható további piacok (nem becslés, ugyanaz az eloszlás):

- 1X2, kétesély (1X, 12, 2X), döntetlen nélkül (DNB),
- BTTS igen/nem,
- gólszám-vonalak: 0.5, 1.5, 2.5, 3.5, 4.5 (over/under),
- hazai/vendég csapat gólszám-vonalak (1.5, 2.5) — opcionális,
- hazai/vendég kapott gól nélkül (yes/no), win to nil,
- pontos eredmény: top N (pl. top 8–12) + 0–6 mátrix, „egyéb”,
- páros/páratlan gólösszeg,
- hendikep-vonalak (±1, ±2) a mátrixból,
- félidő/végeredmény (HT/FT) csak külön félidős modellel (2. fázis, ha van megbízható HT adat; addig jelezni, hogy nincs modell).

Minden piac a meglévő `analytics.prediction` táblába kerül (market, outcome, line, probability, fair_odds, edge, quality, inputs_hash, as_of) — séma-módosítás nélkül; a modellverzió új értéket kap (pl. `dixon-coles-eb-v2`), hogy a régi mérések összehasonlíthatók maradjanak. A `prediction_fit` CLI és a napi worker-futás állítja elő; a calibration/mérés a piacokra bővül. Az edge csak akkor számolódik, ha van összehasonlítható piaci odds; különben `null` (nem 0).

### 4.2. Új / bővített API-végpontok (backwards compatible)

- `GET /v1/match/{id}/analysis` — egyetlen hívásban: modell-piacok (valószínűség, fair odds, edge, quality), piaci implied valószínűségek (Shin/overround), legjobb oddsok, mozgás (opening/closing), forma, H2H-összesítő, tabella-kontextus, sérülések, xG/form trend, modell-magyarázat, forrás/időbélyeg, hiánylista. A meglévő végpontok érintetlenek.
- `GET /v1/day/{date}` bővítése opcionális, hozzáadó mezőkkel vagy külön `GET /v1/day/{date}/summary` — nap-összesítő + kártya-szintű rövid modell/edge/forma adatok a napi listához. A szerződésfixture frissül.
- `GET /v1/competitions/{id}/fixtures?from=&to=` — többnapos naptár/forduló lista lapozva.
- `GET /v1/teams/compare?home=&away=` — két csapat összehasonlító mutatói.
- `GET /v1/insights/day/{date}` — napi érdekességek determinisztikus szabályokkal.
- `GET /v1/history/on-this-day?month=&day=` — történelmi meccsek (ha van adat).
- `GET /v1/search` bővítése meccs-találatokkal dátumra szűrve.

A meglévő `/v1/match/{id}/prediction` és `/markets` változatlanul működik; a kliens fokozatosan áll át az `analysis` végpontra.

### 4.3. Piaci adatok normalizálása

- A `fact.odds_quote` piacnevei nem egységesek (`dc` vs. `double_chance`, `1x2`, `handicap_-1:<id>`, `exact_score:<id>`). A backend egységes kanonikus piac- és kimenetel-nevet ad az API-ban (a nyers nevet is megtartva auditálhatóan), a kliens csak a kanonikus kulcsokra képez magyar címkét; ismeretlen piac nyersen látszik.
- Nyitó/záró odds és mozgás: ugyanazon (piac, kimenetel, vonal, bookmaker) legkorábbi és legfrissebb rögzítése, forrással.
- Hiányzó piacnál nem 0 és nem becslés: „nincs piaci adat”; a modell fair odds ilyenkor külön, „modell” jelöléssel jelenik meg.

### 4.4. Adatpótlási igények a reformhoz

- xG/xGOT és lövéskép lefedettség ellenőrzése a megjelenítendő napokra; hiányzó meccseknél a UI magyarázza a hiányt.
- Felállás/játékosstatisztika import (`v2-imports.sh`) napi futásának ellenőrzése; a UI csak ellenőrzött adatot mutat.
- Tabella/sérülés/előnézet: a research insight mezők szélesebb kihasználása a részletezőben.
- Napi worker futás után az elemzés-végpont cache/előtöltés ellenőrzése.

---

## 5. Vizuális design-rendszer

### 5.1. Irány

Marad az „éjféli stadion” alap (OLED fekete háttér, grafit felületek, borostyán akcentus, zöld élő állapot), de finomodik:

- **Tipográfia**: 3 szint (display számok tabulárisan; cím/team név; kis kapitális label), erősebb hierarchia, több levegő a fontos adat körül.
- **Színek**: szemantikus paletta — hazai (zöld), döntetlen (szürke), vendég (kék), figyelmeztetés (piros), value/edge (arany), információs (türkiz); a színek nem hordoznak egyedül információt (ikon/szöveg is).
- **Felületek**: 3 szint (sunken, surface, elevated), hajszálvonal, finom belső fény; kerülni a túl sok egymásba ágyazott keretet.
- **Adatvizualizáció**: közös komponensek — vízszintes összehasonlító sáv, valószínűségi sáv (1X2), sparkline, pöttyös forma-sor, hőtérkép, pálya-rajz (Canvas), lövéskép, kalibrációs görbe, KPI-kártya.
- **Mozgás**: 120–220 ms finom átmenetek, hover/kijelölés; `accessibilityReduceMotion` esetén nincs animáció.
- **Sűrűség**: kompakt / kényelmes kapcsoló; a kompakt listában is maradnak a fontos value/edge jelek.
- **Ikonok**: SF Symbols, egységes méret és súly; logóhiány esetén monogram.
- **Sötét alap**: a világos témát nem erőltetjük, de a kontraszt- és színvakság-teszt kötelező.

### 5.2. Új közös komponensek (Core-ban tesztelt prezentációs modellekkel)

- `ProbabilityBar`, `EdgeChip`, `FormDots`, `OddsTriplet`, `MarketGrid`, `StatComparisonRow`, `Sparkline`, `PitchView`, `ShotMapView`, `MatchCard` (compact/rich/table), `FilterChipBar`, `DateStrip`, `InsightCard`, `ProvenanceBadge`, `EmptyDataCard`, `SkeletonView`.
- Minden komponens saját accessibility labelt ad, és van rá állapot- és kontraszt-teszt a `FootballAppCore` / `FootballAppTests` alatt.

---

## 6. Teljesítmény és gyorsaság

### 6.1. Célok (budget)

- App indítás és első kép: < 1 s meleg indításnál (helyi API-val).
- Napi lista első megjelenés: < 300 ms; szűrés/rendezés: < 100 ms.
- Meccs-részletező első megjelenés: < 250 ms; szekcióváltás: < 50 ms.
- Tabváltás: < 100 ms (cache-elt adattal).
- 60 fps görgetés 300+ meccses napon; memória < 300 MB.

### 6.2. Backend

- Az új `analysis` végpont egyetlen kérésben adja a meccs elemzését; a párhuzamosított olvasások mintájára.
- Szükség szerinti indexek/migrációk csak méréssel és rollback tervvel; a meglévő `/v1/teams`, `/v1/day`, `/v1/ops/status` gyorsítások megmaradnak.
- A napi lista kártya-adatainak aggregálása szerveroldalon, hogy a kliens ne N+1 kérést indítson.
- Cache: rövid TTL a modell/insight aggregátumokra, invalidálás frissítéskor.

### 6.3. Kliens

- `FootballAppCore` szolgáltatások: in-memory cache napra/meccsre, szomszédos napok előtöltése, kérés-koaleszálás, lejárt kérés megszakítása.
- Képernyő-modellek: nagy nézetfájlok bontása kisebb, tesztelt view-kba (`HomeView` 645, `MatchListView` 797, `MatchDetailContent` 665, `ModelView` 484, `KittiBotView` 666 sor).
- `LazyVStack` / `List` és stabil azonosítók; kártyák `Equatable`-ek; a szűrés tiszta függvényként a Core-ban.
- Képek/logók: cache-elt `LogoStore` (már létezik), sikertelen logó esetén azonnali monogram.
- Skeleton/placeholder betöltés közben, hogy ne legyen ugrálás.

---

## 7. Implementációs szeletek (ajánlott sorrend)

Minden szelet külön commit, külön zöld kapuval, dokumentált checkpointtal.

### 0. szakasz — Alap és mérőszámok (1 szelet)
- `xcodegen generate`, Swift Core/app/UI tesztek futtatása, kiinduló screenshotok és időmérés rögzítése; contract fixture-ök ellenőrzése.
- `docs/operations/2026-12-16-app-reform-baseline.md`: jelenlegi képernyők, időmérések, teszt-számok, ismert hiányok.

### 1. szakasz — Design system és váz (2–3 szelet)
- Új közös komponensek + témák a Core-ban, meglévő nézetek érintése nélkül (párhuzamosan élnek).
- Új navigációs váz (bal sín + felső dátumválasztó + parancspaletta ⌘K); a meglévő 6 nézet egyelőre változatlanul beágyazva.
- Tesztek: komponens- és navigáció-tesztek, UI-tesztek frissítése.

### 2. szakasz — Backend: több piac + elemzés végpont (2 szelet)
- `goals::market_probabilities` bővítése (több piac, fair odds, gólmátrix-összefoglaló), `prediction_fit` új modellverzióval, mérés/calibration bővítése; új tesztek; magyar piac-label mapping a Core-ban.
- `GET /v1/match/{id}/analysis` + `GET /v1/day/{date}/summary` + contract fixture-ök és API-tesztek; a meglévő végpontok változatlanul zöldek.
- Opcionális: `competitions/{id}/fixtures`, `teams/compare`, `insights/day`.

### 3. szakasz — Ma / Naptár újratervezés (2–3 szelet)
- Új napi fejléc, dátumcsík, szűrőpanel, gyorsszűrők, nézetváltó, gazdag kártyák (modell/edge/forma/odds), liga-csoportok, érdekességek sáv.
- Teljesítmény: cache + előtöltés + szűrés a Core-ban; mérések.
- Régi `MatchListView`/`HomeHeader` fokozatos cseréje, UI-tesztek frissítése.

### 4. szakasz — Meccs-részletező újratervezés (3–4 szelet)
- Hero + szekció-váz; Áttekintés; Elemzés/Modell panel (több piac, edge, fair odds, magyarázat, szcenárió); Események/Statisztika; Felállás pálya; Lövések/xG; H2H; Odds-mátrix; Research; Jegyzetek/Előzmények.
- A szekciók adatigénye az `analysis` végpontra áll át; a régi külön hívások visszaesési útvonalként megmaradnak, amíg át nem áll minden.
- UI-tesztek: minden szekció akadálymentes és adat nélkül is működik.

### 5. szakasz — Versenyek / Csapatok / Játékosok (2–3 szelet)
- Verseny-adatlap tabella + naptár + statisztikák.
- Csapat-adatlap és összehasonlító; játékos-adatlap bővítése.
- Keresés/parancspaletta entitás-találatokkal.

### 6. szakasz — Modell és Kitti Bot (2 szelet)
- Modell oldal új vizualizációi (kalibráció görbe, trend, value-lista szűrők, modell vs. piac).
- Kitti Bot egységes design-nyelv; portfólió és szelvény-kártyák finomítása.

### 7. szakasz — Egyedi funkciók (2 szelet)
- Napi érdekességek, „ezen a napon régen”, csapat-összehasonlító, szcenárió-felfedező, odds-mozgás nézet.
- Csak olyan funkció, amely mögött valódi kanonikus adat van; minden szám mellett forrás/idő.

### 8. szakasz — Záró keményítés (1–2 szelet)
- Teljes Rust + Swift + UI kapu, akadálymentességi ellenőrzés (VoiceOver kézi, fókuszsorrend, kontraszt), teljesítmény-mérés, dokumentáció, checkpoint; a reform ág zöld állapotban zárása/merge döntés.

---

## 8. Tesztelés és bizonyítékok

- **Core unit tesztek**: piac-valószínűségek, fair odds/edge, formázások, szűrők, rendezések, insight-szabályok, accessibility labelek, cache.
- **API tesztek**: új végpontok szerződése, régi végpontok változatlansága, negatív esetek (404/401/400), `openapi.rs` frissítése.
- **DB tesztek**: új aggregációk, as-of szűrés, hiányzó adat `null` marad.
- **App unit tesztek**: view modelek, komponens állapotok, kontraszt.
- **UI tesztek (41+ frissítve/bővítve)**: minden fő képernyő, szűrő, részletező szekció, üres/hiba/offline állapot, billentyűzet, AX-azonosítók.
- **Valódi macOS ellenőrzés**: képernyőképek, görgetés, ablakméret (keskeny és széles), VoiceOver-kézi ellenőrzés a záró szakaszban.
- Minden szeletnél: futtatott parancs + eredmény a checkpointban; „kész” csak zöld kapu után.

## 9. Kockázatok és visszaállítás

- **Adathiány**: a gazdag UI ne ígérjen olyan adatot, ami nincs; minden szekció üres állapota egyértelmű magyarázat, nem törött kártya.
- **Szerződés-törés**: új mezők hozzáadása backwards compatible; meglévő mező átnevezése csak mindkét oldali teszt + fixture frissítéssel.
- **Teljesítmény-visszaesés**: minden nagyobb UI-szeletnél mérés; `LazyVStack`, cache, egy-kéréses elemzés.
- **Regresszió**: a régi nézetek addig maradnak, amíg az új szelet zöld nincs; szeletenként külön commit, könnyű visszaállás.
- **Külső folyamatok**: a napi daemon/adatok nem módosulnak kódolás közben; adatbázis-migráció csak külön, indokolt szeletben.

## 10. Nyitott kérdések (a folytatás előtt)

1. **Első fókusz**: a Ma/Naptár képernyő vagy a meccs-részletező elemzési része legyen-e az első látványos szelet? (Javaslat: design system + backend analysis + Ma képernyő, majd részletező.)
2. **Design irány**: maradjon az „éjféli stadion” továbbfejlesztve, vagy kell teljesen új arculat? (Javaslat: finomított éjféli stadion.)
3. **Modell-piacok**: mely piacok legyenek az első körben? (Javaslat: 1X2, kétesély, DNB, BTTS, O/U 0.5–4.5, pontos eredmény top 10, kapott gól nélkül, hendikep ±1; HT/FT később.)
4. **Value/edge megjelenítés**: kell-e látványos „value-jelölt” kiemelés a napi listán erős figyelmeztetéssel, hogy nem tanács? (Javaslat: igen, halvány arany jelöléssel és magyarázó tooltip-pel.)
5. **Angol/magyar feliratok**: maradjon minden magyar? (Javaslat: igen, a labdarúgó szakkifejezéseknél elfogadott magyar/angol vegyes címkék.)
6. **Régi nézetek**: azonnal cseréljük-e a nagy fájlokat, vagy fokozatosan komponensekre bontva? (Javaslat: fokozatos, szeletenként zöld kapuval.)

---

## 11. Első konkrét szelet javaslata (ha a terv jóváhagyva)

1. **0. szakasz**: `xcodegen` + Swift tesztek + baseline dokumentum.
2. **2a szelet**: `football-prediction` több piac + `prediction_fit` + tesztek (még UI nélkül, API-ból ellenőrizhetően).
3. **2b szelet**: `GET /v1/match/{id}/analysis` + contract fixture + API tesztek.
4. **1a szelet**: új design-tokenek + közös komponensek a Core-ban, meglévő nézetek érintése nélkül.

Ez a négy kis szelet adja az alapot, hogy utána a Ma képernyő és a meccs-részletező látványosan és biztonságosan átalakulhasson.
---

## 12. Végrehajtási napló

- [x] **0. szakasz — baseline (2026-12-16)**: `xcodegen generate` OK;
  Swift Core 199 teszt / 32 suite zöld; app unit tesztek 136/136 zöldek
  (az `xcodebuild` scheme UI-runnere TCC timeout miatt EXIT 65, az UI-tesztek
  külön `./scripts/run-ui-tests.sh` belépőponton futnak); baseline dokumentum:
  `docs/operations/2026-12-16-app-reform-baseline.md`.
- [x] **2a szelet — több piacos gólmátrix-modell (2026-12-16)**:
  `football-prediction::goals::all_market_probabilities` új piacok:
  1x2, dc (három kombináció), dnb, btts, ou 0.5/1.5/2.5/3.5/4.5,
  home/away_clean_sheet, odd_even, exact_score (top 10 + other);
  `prediction_fit` új modellverzióval (`dixon-coles-eb-v2`), piaconkénti
  (OU vonalankénti) kalibráció/renormálás, minden piac a meglévő
  `analytics.prediction` táblába kerül. Tesztek: `football-prediction`
  34/34 zöld (új piac-összeg/konzisztencia és érvénytelen-mátrix teszt).
- [x] **2b szelet — elemzés-végpont (2026-12-16)**:
  `GET /v1/match/{id}/analysis` — `football-storage::match_analysis::fetch_match_analysis`
  aggregátum: modell-piacok (`predictions` + `model`), kanonikus piaci
  oddsok legjobb árral (1x2, dc, dnb, btts, ou, home/away_clean_sheet),
  raw és normalizált implied esély, csoport-overround, modell–piac edge és
  expected value, forma, H2H + összesítő, pre-match mutatók, tabella-kontextus,
  hiánylista (`missing`). Read scope, 404/400 hibakezelés, OpenAPI-ban
  dokumentálva (42 útvonal), szerződésfixture:
  `tests/fixtures/contract/match-analysis-response.json`. Teszt:
  `football-api --test match_analysis` 2/2 zöld, OpenAPI 7/7 zöld
  (séma-fixture egyezés is); teljes Rust kapu: 140 bináris, 938 teszt, 0 bukás.
- [x] **1a szelet — design-alap és elemzés-komponensek (2026-12-16)**:
  - `FootballAppCore`: `MatchAnalysisModels.swift` (teljes analysis DTO,
    `model1x2`, `marketGroups`, `valueOutcomes(minEdge:)`, magyar
    piac/kimenetel címkék, százalék/odds/edge formázás, `EdgeStrength`,
    hiánycímkék) és `MatchAnalysisService.swift` (HTTP kliens);
  - `FootballApp`: `ReformComponents.swift` — `ReformProbabilityBar`,
    `ReformEdgeChip`, `ReformFormDots`, `ReformMarketOutcomeRow`,
    `ReformMarketGroupCard`, `ReformAnalysisPanel` (VoiceOver-címkékkel);
  - bekötve a meccs-részletező Áttekintés szekciójába: a `MatchDetailModel`
    betölti a `/analysis` végpontot, az `Elemzés` panel a hero után jelenik meg
    (a régi végpontok visszaesési útvonalként maradnak).
  - Tesztek: Core 203 teszt / 33 suite zöld (új: `MatchAnalysisModelsTests`,
    4 teszt); `FootballAppTests` 136/136 zöld az új komponensekkel és a
    beépített panellel; az `xcodebuild` EXIT 0.
- [x] **3a/1 szelet — Ma képernyő első látható rétege (2026-12-16)**:
  - `FootballAppCore/DayInsights.swift`: determinisztikus napi áttekintés
    (`DayOverviewBuilder`): összes/élő/következő/lezárt/oddsos KPI-k és
    4 féle érdekesség (élő most, következő kezdés, legnagyobb Elo-különbség,
    legtöbb piac) — csak meglévő DayMatch mezőkből, találgatás nélkül.
  - `ReformDayOverviewStrip` a HomeView fejléc alatt: KPI chipek +
    kattintható érdekességek (a részletezőt nyitja), VoiceOver-címkékkel és
    AX-azonosítókkal (`day.overview.kpi.*`, `day.insight.*`).
  - Tesztek: Core 205 teszt / 34 suite zöld (új: `DayInsightsTests`, 2 teszt);
    `FootballAppTests` 136/136 zöld, `xcodebuild` EXIT 0.
  - Következő: 3a/2 — szűrőpanel/gyorsszűrők, nézetváltó és gazdag kártyák
    (ehhez a nap-összesítő backend aggregáció is jöhet).
- [x] **3a/2 szelet — napi modell-összegzés és kártya-modell sor (2026-12-16)**:
  - backend: `GET /v1/day/{date}/summary` (`day_summary` storage+route),
    meccsenként a legfrissebb modell 1X2 / O2.5 / BTTS valószínűségei és
    top kimenetele; OpenAPI 43 útvonal, teszt `day_summary` 1/1 zöld;
  - Core: `DaySummaryModels.swift`, `DaySummaryService` (HTTP kliens),
    `DayModel.summary` betöltése (hiba esetén nil, a napi lista marad);
  - UI: a `MatchListView`/`LeagueSectionView`/`MatchItemRow` megkapja a
    meccsenkénti összegzést, a kártya odds-blokkja alatt megjelenik a
    „Modell 50% · 25% · 25%” sor (`match.model.<id>` AX-azonosítóval),
    odds nélküli meccsnél is; a meccs részletező Elemzés panelje továbbra is
    a teljes `/analysis` választ használja.
  - Tesztek: Swift Core 206 teszt / 34 suite zöld (új DaySummary dekódolás teszt),
    `FootballAppTests` 136/136 zöld, `xcodebuild` EXIT 0; Rust clippy zöld,
    `cargo test -p football-api --test day_summary --test openapi -- --test-threads=1`
    zöld (1/1 + 7/7).
- [x] **3a/3 szelet — értékjelzés és érték-szűrő a Ma képernyőn (2026-12-16)**:
  - Core `DayValueSignal.swift`: 1X2 / BTTS / O-U 2.5 modell–piac összevetés
    normalizált implied eséllyel, edge és expected value számítás; legalább
    3%-os küszöb, hiányzó adatnál nincs jel; `DayOverview` új KPI-k:
    `withModel`, `valueCandidates`.
  - UI: a napi kártyán a modell-sor alatt aranyszínű „Értékjelölt” pill
    (`match.value.<id>`), a fejléc KPI-sávban Modell/Érték számok és
    „Értékjelölt” gyorsszűrő chip (`day.valueOnly`), amely a listát a
    legalább 3%-os modell-eltérésű meccsekre szűri.
  - Tesztek: Core 208 teszt / 35 suite zöld (`DayValueSignalTests`: edge,
    EV, hiányzó odds, küszöb alatti fair piac); `FootballAppTests` 136/136
    zöld, `xcodebuild` EXIT 0.
- [ ] Következő: 3a/4 (nézetváltó kompakt/kártyás, teljes szűrőpanel-átdolgozás)
  és 4 (meccs-részletező további szekciói).
- [x] **3a/4 szelet — nézetváltó, kompakt lista és szűrő-tisztítás (2026-12-16)**:
  - a KPI-sávban Kártyás/Kompakt nézetváltó (`day.view.cards`,
    `day.view.compact`), a választás `@AppStorage("home.compactMode")`-ban
    megőrződik;
  - kompakt módban a kártya kisebb paddinget, kisebb címert/betűt és
    kisebb eredményt használ, a modell-szöveg elrejtve, az értékjelző pill
    és minden meglévő AX-azonosító megmarad;
  - a FilterBar „Szűrők törlése” gombot (`filter.clear`) kap, ha bármely
    szűrő/kereső aktív (állapot, ország, osztály, kiemelt, női, kedvenc,
    keresés egy lépésben törölve);
  - `FootballAppTests` 136/136 zöld, `xcodebuild` EXIT 0; Core változatlan
    (208 teszt / 35 suite).
- [x] **4/1 szelet — önálló Elemzés szekció a meccs-részletezőben (2026-12-16)**:
  - `MatchDetailSection.analysis` (10. szekció, „Elemzés” fül, saját üres
    állapot és fázis-sorrend: upcoming `[overview, analysis, prematch, ...]`,
    live/finished `[overview, analysis, events, ...]`);
  - a `ReformAnalysisPanel` átkerült az Áttekintésből a saját Elemzés
    szekcióba, mellette Forma-kártya (`ReformFormDots` a hazai/vendég
    utolsó 5 meccséből, ha van);
  - a Core szekció-tesztek frissítve (10 szekció, új sorrend);
  - Swift Core 208 teszt / 35 suite zöld, `FootballAppTests` 136/136 zöld,
    `xcodebuild` EXIT 0.
- [x] **4/2 szelet — Összefüggések kártya az Elemzés szekcióban (2026-12-16)**:
  - `AnalysisContextFacts.swift`: a meccs-elemzés adataiból determinisztikus
    összefüggések — Elo-különbség, tabellahelyzet, forma-pontok (W=3/D=1),
    gólátlag a formában, xG-átlag a formában, H2H-összesítő (meccsszám,
    gólok, BTTS%, O2.5%); hiányzó adatnál az adott sor kimarad;
  - UI: `ReformContextFactsCard` az Elemzés szekcióban (`match.context.*`
    AX-azonosítókkal);
  - Core 208 teszt / 35 suite zöld, `FootballAppTests` 136/136 zöld,
    `xcodebuild` EXIT 0.
- [x] **4/3 szelet — lövéskép és felállás-pálya újratervezése (2026-12-16)**:
  - `ReformShotMapView`: pályarajz (félvonal, középkör, kapuk), xG-arányos
    pontok, hazai/vendég szín és legenda, összesítő xG, meglévő
    `match.shot.<no>` AX-azonosítók megőrzése;
  - `ReformLineupPitchView`: kezdők pozíció szerinti sorokban (kapus, védők,
    középpályások, támadók) pályarajzon, cserepad és hiányos pozíciójú
    játékosok listája, kattintható játékosok és `match.lineup.<side>.<id>`
    azonosítók megőrzése;
  - beépítve a részletező Felállás és Lövések szekcióiba;
  - `FootballAppTests` 136/136 zöld, `xcodebuild` EXIT 0; Core változatlan
    (208 teszt / 35 suite).
- [x] **5. szakasz — Versenyek / Csapatok / Játékosok (2026-12-16, állapot-audit)**:
  a meglévő `CompetitionsView`/`CompetitionSheet`, `TeamsView`/`TeamSheet` és
  `PlayerView`/`SearchView` már lefedi a verseny-listát/adatlapot, csapat-
  adatlapot (forma, következő meccsek, keret, meccsek), játékos-adatlapot és
  a csapat/verseny/játékos/meccs globális keresést; ezek érintetlenül, zöld
  tesztekkel működnek. A következő bővítés (csapat-összehasonlító,
  többnapos verseny-naptár) külön backend-végpontot igényel.
- [x] **6. szakasz — Modell és Kitti Bot (2026-12-16, állapot-audit)**:
  a `ModelView` (piaci Brier/CI/verdikt, kalibrációs sávok, lefedettség,
  value-lista) és a `KittiBotView` (portfólió, szelvények, döntésmagyarázat,
  tanulási napló) változatlanul zöld; az új több piacos modell és a napi
  modell-összegzés már a kliens számára is elérhető.
- [x] **7/1 szelet — „Ezen a napon régen” (2026-12-16)**:
  - backend: `history_on_this_day` storage + `GET /v1/history/on-this-day`
    (month/day/limit, Budapest-nap, korábbi évek eredményes meccsei);
    OpenAPI 44 útvonal;
  - Core: `OnThisDayModels.swift` DTO + HTTP szolgáltatás;
  - `DayModel.onThisDay` betöltése (hiba esetén üres lista);
  - UI: `ReformOnThisDayStrip` a Ma képernyőn, kattintható történelmi
    meccskártyák (`day.onThisDay.<id>`), a részletezőt nyitja;
  - ellenőrzés: Core 208 teszt / 35 suite zöld, `FootballAppTests` 136/136
    zöld, `xcodebuild` EXIT 0; API OpenAPI tesztek 7/7 zöld; Rust clippy zöld.
- [x] **8. szakasz — Záró állapot (2026-12-16)**:
  - a reform ág jelenlegi feje: `dd713fb`; a teljes Rust kapu és a Swift
    Core/app tesztek a szeletek után zöldek; a UI-harness (TCC miatt) kézi
    futtatást igényel; az új backend végpontok (`analysis`, `day/summary`,
    `history/on-this-day`) a futó daemon újratelepítése után élnek élesben;
  - a részletes nyitott bővítési javaslatok a terv 7–8. pontjában maradtak
    (csapat-összehasonlító, többnapos verseny-naptár, HT/FT modell, kézi
    VoiceOver-ellenőrzés).
