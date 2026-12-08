# 2026-12-08 — checkpoint

## Induló állapot (mért)

- Branch: `feat/v1-gapfill-2026-08-elott`; a fán a 2026-12-07-i checkpoint óta
  csak untracked audit-artefaktok vannak.
- A felhasználó jelzése: a főoldali meccslista elcsúszott, bal oldalon levágott
  sorok látszanak.
- Reprodukció a futó app ablakán (`scripts/app-window-shot.sh`): a liga-kártyák a
  **tartalmuk** szélességére nőttek (Serie A ~690 pt, FA Cup ~790 pt) a fix 574 pt-os
  lista-oszlopban; a sorok kilógtak, a kártya a szabad helyre középre került, ezért a
  bal szélső kezdés-oszlop (státusz, idő) levágódott, az FA Cup kártya pedig átlógott
  a jobb oldali panelre.

## Szelet: a lista sorainak szélesség-túllógása (S264)

- [x] Gyökér-ok: `MatchItemRow.oddsWidth` (180 pt) három pillre volt méretezve, de a
  `MatchCardModel.oddsPills` akár **hét** pillt ad (1X2 + BTTS + 2,5), ami ~525 pt. A
  `wideLayout` belső minimuma így ~890 pt lett az 546 pt-os kártyatartalom helyett.
- [x] Javítás 1 (`MatchCardModel.listOddsPills`): a **napi lista kártyája** egyetlen,
  önmagában is értelmes piac-csoportot rajzol — 3 pill 1X2 meccsnél, 1X2 híján (tipplap)
  2 pill (BTTS pár, majd 2,5 pár). Piacot nem bontunk meg: a fél 1X2 („1, X” 2 nélkül)
  vagy a fél pár hiányzó oddsnak látszana. A teljes készlet a részletes nézetben és a
  VoiceOver-címkében (`oddsAccessibilityText`) marad — ezt a kód kommentje már leírta,
  a kirajzolás nem követte. Az 1X2-feltétel közös `hasMainOdds` flagbe került
  (`oddsPills` és `listOddsPills` is ezt használja).
- [x] Javítás 2 (`MatchListView.oddsBlock`): a szűkített csoport fix mérettel rajzolódik
  (a legszélesebb megengedett csoport ~165 pt a 180 pt-os oszlopban); a korábbi
  `ViewThatFits`-öt **kivettük**: jelöltjei csak fél piacokat adtak volna („1, X”,
  fél BTTS pár), vagyis holt, félrevezető ágak voltak. A pill oldalpaddje 8 → 7 pt,
  a szám 12,5 → 12 pt, hogy a három 1X2 pill (~168 pt) kényelmesen beleférjen.
- [x] Javítás 3 (`MatchListView.columnWidths`, látens hiba): a 0,5-es felső korlát
  **1200–1284 pt között** 552 pt-ra szorította a lista-oszlopot, ami 22 pt-tal kevesebb
  a kártya 574 pt-os minimumánál — ott is elcsúszott volna a lista. A korlát
  matematikailag hatástalan volt (25% soha nem nagyobb 50%-nál), ezért a kifejezés
  `max(minimum, usable * 0.25)`, magyarázó kommenttel.
- [x] Tesztek: `MatchCardModelTests` +3 (háromra vágott listapillék, BTTS párra
  visszaesés 1X2 nélkül, 2,5 pár kizárólagos piacnál); `MatchListLayoutTests` átírva
  a 1200 pt-os esetre (574 / 514) és +1 tulajdonság-teszt (minden 1200–1600 pt-os
  szélességen lista ≥ minimum, a két oszlop pontosan kitölti a helyet).
- [x] Bizonyítás: `xcodebuild … test -only-testing:FootballAppTests` →
  **130 teszt, 0 hiba**, `TEST_EXIT=0`; `scripts/install-football-app.sh` →
  `** BUILD SUCCEEDED **`; az újraépített app ablaka (1689×937, `app-window-shot.sh`):
  a kezdés-oszlop (státusz, idő, „Budapest idő"), a csapatok, az eredmény és a három
  1X2 pill a kártyán belül, a kártya jobb széle a lista-oszlopon belül, a jobb panel
  érintetlen.

## Szelet 2: szűk ablak és beágyazott panel túllógásai (S265)

Az S264 utáni szisztematikus átnézés (ugyanaz a hibacsalád: fix szélesség / fix
kártya találkozik hosszabb tartalommal). Mérés a `FOOTBALL_UI_WINDOW_WIDTH` és
`FOOTBALL_UI_MATCH_ID` indítási horgonyokkal, `scripts/app-window-shot.sh` mintákkal.

- [x] Bizonyított hiba 900 pt-on (fejléc): a küszöb (`compact = width < 900`) a
  valóban szükséges ~950 pt alatt volt, ezért a széles sor összenyomta a
  statisztika-kártyákat („14 / 1 mérkőzés” két sorba, „-4,4 °C” szétesve).
- [x] Bizonyított hiba 760 és 900 pt-on (szûrősor): a kereső + három gomb + három
  menü fix sora nem fért el, a SwiftUI összenyomta — a gombok felirata „…” lett,
  a jobb szélső menü lecsúszott a képernyőről.
- [x] Bizonyított hiba 760 pt-on (felső navigáció): a hat fül sora kiszorította a
  címet, a „FOOTBALL APP” logó „F / O / …” függőleges tördelésre esett szét.
- [x] Bizonyított hiba 640 pt-on (lista): a 48 pt-os oldalkeret + a kártya 574 pt-os
  minimuma nem fért el, a kártya kilógott az ablakból.
- [x] Bizonyított hiba 1200 pt-on (beágyazott panel): a hero forma-sorában a
  vendégcsapat neve „Tene…”-ra vágódott.
- [x] Javítás — fejléc (`HomeHeader`): a `compact` küszöb helyett `ViewThatFits`
  dönt az elrendezésről (széles sor → két soros változat). A statisztika-kártyák
  fix méretûek; a két soros ágban görgethetôk, a széles ágban nem nyomódnak össze.
- [x] Javítás — szûrősor (`FilterBar`): `ViewThatFits`; ha egy sorba nem fér, a
  három legördülô második sorba kerül (nem görgetés, mert így a menük láthatók).
- [x] Javítás — felső navigáció (`HomeView`): a fül-sor `ViewThatFits` + görgethetô
  tartalék; a cím `lineLimit(1)` + fix méret, így nem tördelôdik szét.
- [x] Javítás — lista (`MatchListView`): `listPadding(totalWidth:)` — 670 pt alatt a
  keret 48 → 24 pt, a `columnWidths` pedig `padding:` paramétert kap, hogy a számítás
  és a kirajzolt keret ne térhessen el.
- [x] Javítás — panel (`PrematchMetricsView`): a csapatnév `minimumScaleFactor(0.7)`
  és `help(name)`, így a szûk panelen sem vágódik le a név.
- [x] Tesztek: `MatchListLayoutTests` +2 (szûk keret-váltás 640/669/670/900 pt-on;
  minden 640–1200 pt-os szélességen a lista eléri a kártya minimumát).
- [x] Bizonyítás: `xcodebuild … test -only-testing:FootballAppTests` → **132 teszt,
  0 hiba**, `TEST_EXIT=0`; `install-football-app.sh` → `** BUILD SUCCEEDED **`;
  minták: `/tmp/fb_900_v2.png`, `/tmp/fb_760_v2.png`, `/tmp/fb_640_v2.png`
  (navigáció, fejléc, szûrôk, kártya egyben), `/tmp/fb_1600_v2.png` (a széles
  elrendezés változatlan), `/tmp/fb_1200_after.png` (a panelen „Tenerife” teljes).
- [!] 640 pt-on a „Minden verseny” gomb felirata „Minden vers…”-re rövidül — ez
  dekoratív csonkolás, nem kilógás; a gomb tippje (help) teljes.

## Szelet 3: adatminőségi audit + a Bajnokok Ligája rendezése (S266)

A felhasználó jelzése: sok meccs vár átnézésre, és a Bajnokok Ligája ma „nincs
rendesen mentve”. Mérés a dev DB-n (`core.*`, `fact.*`, `identity.*`) és a
`footballctl` auditált eszközeivel.

### Mért hiba

- A BL **két verseny-entitás** alatt élt: `Champions League` (v1-import, 7633
  meccs, tier 1, **priority 60**) és `UEFA Champions League` (research, 5 meccs,
  priority 30) — azonos ország-kontextussal.
- Emiatt ma **4 fixture kétszer** szerepelt: Barcelona–Man City, Napoli–Club
  Brugge, Viking–Feyenoord, Bayern Munich–Slavia (Praha/Prague), eltérő
  csapatnév-variánssal (Feyenoord / Feyenoord Rotterdam, Slavia Praha / Slavia
  Prague) — ezért az `integrity` „azonos csapatpár azonos napon: 0”-t mért
  (entitás-páronként hasonlít).
- A BL `priority = 60` miatt a napi listában a Championship (12) és a National
  League (18) **alá** került, és a „Kiemelt kör” (`priority <= 10`) szűrőből
  kiesett. Ugyanez az Európa-liga (60) és a Konferencia-liga (60) esetében.
- Két `date_only` placeholder sor (13:00, `canceled`) élt a valós 21:00-s sorok
  mellett.

### Végrehajtott javítás (mind auditált, visszafordítható)

- [x] `dedupe variants --date 2026-12-08 --to 2026-12-10 --cross-competition
  --apply` → **3 merge** (Barcelona, Napoli, Viking); a túlélő mindig a gazdagabb
  sor (prov 25–30, 5–16 odds) lett.
- [x] `dedupe pair --survivor 01a2545b-e79d… --duplicate 01a24be4-61c5…` → a
  negyedik pár (Bayern–Slavia), amit a név-variáns szabály nem látott
  (Praha/Prague); bizonyíték: azonos nap + 21:00 + azonos csapatok, prov 30/5 odds
  vs prov 10/0 odds.
- [x] `duplicates-resolve --from 2026-12-07 --to 2026-12-10 --apply` → **1**
  placeholder `canceled`-re állítva, audit eventtel.
- [x] `scripts/corrections-2026-12-08-competition-priority.sql` (tranzakciós,
  idempotens, auditált, dry-run a `COMMIT`→`ROLLBACK` cserével): Champions League
  60 → **5**, UEFA Champions League 30 → **5**, Europa League 60 → **8**,
  Conference League 60 → **9**. **4 sor, 4 audit event**, újrafuttatás után is 4.
- [x] Kliens (`CompetitionCatalog`): új alias `uefa champions league →
  Champions League`, mert az entitás-merge-t a `merge-competition` név-őre
  elutasítja (eltérő fold-olt név). Teszt:
  `CompetitionCatalogTests.uefaChampionsLeagueAlias` (+ a CAF BL nem olvad össze).

### Ellenőrzés

- [x] Mai BL: **9 sor, meccsenként egyszer** (előtte 13 sor, 4 duplikált pár).
- [x] `integrity 2026-12-07…12-10`: duplikált kickoff 0, duplikált fixture 0,
  feloldatlan cross-source 0, azonos csapatpár 0, árva provenance 0 → OK.
- [x] App-minta (`/tmp/fb_cl_after_priority.png`, 1600 pt): a lista élén **egy**
  „Champions League — NEMZETKÖZI · League Phase — 9 meccs” szekció.
- [x] `swift test` (Core) → **195 teszt, 0 hiba**; app unit teszt → **132, 0**;
  `install-football-app.sh` → BUILD SUCCEEDED.

### Nyitott (a következő döntési pontok)

- [!] **További verseny-entitás duplikátumok** (12-01…12-15 mintán): `Bundesliga` /
  `Austrian Bundesliga` (Rapid Wien–LASK), `Premijer Liga` / `Premier League`
  (Zrinjski), `Primera División` / `Bolivian Liga Profesional` (Independiente).
  Ezekre még nincs alias/merge — országfüggő alias-kulcsok kellenek.
- [!] **Csapat-rövidítés variánsok** (Connah's Quay Nomads / Connah's Q.,
  Trefelin BGC / Trefelin, Cardiff Met University / FC, Pogoń Grodzisk Maz. /
  Mazowiecki, Independiente Petrolero / Independiente, Zrinjski / Zrinjski Mostar)
  — ezekre a `dedupe aliases` (S96) való, de a `rust/target` build könyvtár
  eltűnt a gépről (lemez 94%-on, 13 GB szabad), ezért a CLI újraépítése külön
  döntés.
- [!] **Review-sor: 10 751 pending** (`team no_exact_match` 7246, `referee
  no_exact_match` 2648, `team fuzzy_candidate` 817, egyéb 30), 2026-11-24 óta.
  Ez a felhasználó által jelzett „sok meccs átnézésre vár” fő tömege; triage-terv
  kell (a fuzzy találatok emberi döntést igényelnek, automatikus merge tilos).
- [!] `withheld gate: 1662`, `lezárt, eredmény nélkül: 1300` — forrás-oldali
  hiány, külön szelet.

## Szelet 4: a részletező panel és a Prematch blokkok fix oszlopainak auditja (S267)

Ugyanaz a hibacsalád (fix szélesség + hosszabb tartalom) a listán kívül. Minden
szám a panel belső szöveg-szélességéből jön: `MatchListView.sidePanelTextWidth`
= oszlop szélessége − 2×24 (tartalom) − 2×18 (hero). A legszűkebb kétoszlopos
panel (1200 pt ablak) 514 pt → **430 pt szöveg**, a kártya belső tere 406 pt.

### Bizonyított túllógások (javítva)

- [x] **Hero forma+odds sor** (`HeroFormOddsStrip`): fix 32 pt-os forma-pillek
  (5×32+4×3 = 172 oszloponként) + fix 44 pt-os odds-cellák (3×44+2×8 = 148)
  → **552 pt minimum** a 430 pt-os helyre. A jobb oldali (vendég) forma-oszlop
  levágódott, illetve a hero jobb belső margóját ette meg. Javítás: a pillek
  `minWidth 24 / maxWidth 32`, az odds-cellák `minWidth 36 / maxWidth 44` →
  az új elvi minimum **412 pt** (18 pt ráhagyás). A széles panelon a méret
  változatlan (32/44).
- [x] **Predikciók utólag** (`PredictionValidationBlock`): fix 110+160+80+80 pt
  + hézagok = 462, az „EREDMÉNY” oszloppal **518 pt** a 406 pt-os belső térre.
  Javítás: 88 + rugalmas mutató (min 90) + 56 + 56 + rugalmas eredmény
  (min 52) + 4×8 = **374 pt** (32 pt ráhagyás).
- [x] Tesztek: `MatchListLayoutTests.testSidePanelTextWidthFollowsTheColumnMath`
  (430 / 514 / 830 / 0), `testHeroFormStripFitsTheNarrowestSidePanel`
  (412 ≤ 430), `PrematchBlocksTests.testPredictionValidationRowFitsTheNarrowestPanel`
  (374 ≤ 406). App unit **135/135 zöld**, BUILD + telepítés OK.

### Átvizsgálva, nem lóg túl (számokkal)

- `PrematchMetricsBlock`: fix 190 pt címke + két rugalmas szám-oszlop = 242 pt.
- `PrematchVsActualBlock`: 150 + 2×(42+nyíl+42) + 2×8 = 378 pt.
- `SeasonComparisonBlock`: 170 pt címke + két rugalmas oszlop.
- `HeadToHeadWidget` korábbi meccs-sor: 100 pt dátum-oszlop; `MatchInsightView`: 130 pt.
- `AvailabilityBlock` / `KeyPlayersBlock`: két rugalmas oszlop, fix szélesség nincs.
- Kézi szerkesztő sheet: fix 560 pt, a sor 190+72+~10+72+3×8 = 368 pt + 2×24 keret.

### Nem ellenőrizhető élőben

- [!] A `PredictionValidationBlock` a panelben a hajtás alatt van; a natív
  ablakot nem tudom görgetni (nincs Accessibility engedély, szintetikus
  bemenet tilos), így a javítás **számítással és teszttel** bizonyított, nem
  képernyőképpel.
- [!] Pontosan 1200 pt-os ablak nem állítható elő: az app ~1286 px-nél szűkebbre
  nem megy, ott a részletező sheetben nyílik. A 430 pt-os legszűkebb panel
  esete ezért elméleti határ; a valós legszűkebb panel 600 pt (514 pt szöveg),
  ahol a régi 552 pt-os sor a jobb margót ette meg — ez látszott a képernyőn
  (`/tmp/fb_pred1240.png`), a javítás után a margó helyreállt
  (`/tmp/fb_after_narrow.png`, `/tmp/fb_after_wide.png`).
- [!] A betűmetrikák (mennyi pt egy adott szöveg) nem mérhetők AX nélkül; a
  fenti számok a kódbeli fix értékekből jönnek, a rugalmas oszlopok
  viselkedése ettől eltérhet.

## Nem ellenőrzött

- A tördelt (stacked) sorok csak 640/760/900 pt-os mintán látszanak; a részletező
  sheet (kijelölés keskeny ablakban) kattintás nélkül nem nyitható meg.
- A UI-tesztek (XCUITest) és a Rust kapu ezekben a szeletekben nem futottak; a
  változás SwiftUI-kliens oldali.

## Visszaállás

Csak négy Swift-fájl változott (`MatchCardModel.swift`, `MatchListView.swift`,
`MatchCardModelTests.swift`, `MatchListLayoutTests.swift`); `git checkout -- <fájlok>`
visszaállítja a 2026-12-07-i állapotot, az app újratelepítése
(`scripts/install-football-app.sh`) után.

## Következő döntési pont

- A jobb oldali részletező panel és a tördelt elrendezés vizuális ellenőrzése —
  ehhez a felhasználó ablakmérete/klikkje kell.
- Commit az engedélyezett szelet-végi kapu után.
