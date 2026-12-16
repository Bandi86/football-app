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
- [x] `scripts/archive/2026-12/corrections-2026-12-08-competition-priority.sql` (tranzakciós,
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

## Szelet 5: a maradék verseny-entitás duplikátumok (S268)

Három bizonyított pár, országfüggő aliasszal és meccs-szintű dedupe-pal.

### Mért entitások

| verseny | entitás | ország | meccs |
|---|---|---|---|
| `Bundesliga` | 01a1d9dd-05da… | DE | 14528 |
| `Austrian Bundesliga` | 01a1fedc-c787… | AT | 91 |
| `Premijer Liga` | 01a1fb68-2acc… | BA | 1831 |
| `Premier League` | 01a1fa06-1e24… | BA | 80 |
| `Primera División` | 01a1fb4a-3792… | BO | 2140 |
| `Bolivian Liga Profesional` | 01a236ef-6e47… | BO | 2 |

### Kliens-aliasok (országfüggő, `CompetitionCatalog`)

- [x] `("bundesliga", "AT", "Austrian Bundesliga")` — a német Bundesliga (DE) érintetlen.
- [x] `("premier league", "BA", "Premijer Liga")` — az angol/walesi Premier League érintetlen.
- [x] `("bolivian liga profesional", "BO", "Primera División")` — a CL/CR/ES Primera División érintetlen.
- [x] Tesztek: `austrianBundesligaAlias`, `bosnianPremierLeagueAlias`,
  `bolivianLigaProfesionalAlias` (negatív esetekkel). Core `swift test` → **198 zöld**.

### Meccs-szintű dedupe

Scan (dry-run): `dedupe variants --date 2026-12-01 --to 2026-12-15
--cross-competition` → 20 névvariáns-csoport, 0 merge. A három név szerinti párt
és az osztrák Altach-párt a scan **nem** látta (LASK / LASK Linz,
SC Rheindorf Altach / SCR Altach eltérő normalizálás), ezért kézi `dedupe pair`
lett, kifejezett túlélővel (a helyes verseny-entitásnál marad a sor):

| pár | túlélő | áldozat | eredmény |
|---|---|---|---|
| Rapid Wien–LASK (AT) | Austrian Bundesliga `01a244e7` | Bundesliga DE `01a244e8` | merge kész |
| Altach–Salzburg (AT/AT) | `01a23fc1` (prov 145) | `01a24b62` (prov 5) | merge kész |
| Zrinjski–Borac (BA) | Premijer Liga `01a250fe` | Premier League BA `01a23573` | merge kész |
| Independiente–The Strongest (BO) | Primera División `01a24f33` | Bolivian Liga `01a2545c` | merge kész |

- [x] Ellenőrzés: mind a négy túlélő `finished`, **van eredménye és oddsa**, a
  provenance összeolvadt (135 / 65 / 100), a négy áldozat sora **0 találat**
  (archiválva), 4 merge audit-esemény.
- [!] A `dedupe pair` **közvetlenül ír**, nincs `--apply` kapcsolója; a dry-run
  szerepét a `dedupe variants` scan töltötte be. Ezt a felhasználói „dry-run
  után apply” kéréshez képest jelezni kell.
- [x] ~~A Zrinjski–Borac sornál a két forrás eltérő kezdést adott (17:00 vs 20:30);
  a merge a túlélő 17:00-ját tartotta meg.~~ **Megoldva 2026-12-09:** 9/13
  megfigyelés a 20:30 helyit igazolta, a sor 19:30Z-ra javítva — lásd a
  „S275 kiegészítés” szakaszt.

### Záró integritás (2026-12-01…12-15)

`duplikált kickoff 0 · duplikált fixture 0 · feloldatlan cross-source 0 · azonos
csapatpár azonos pillanatban 0 · azonos csapatpár azonos napon 0 · árva provenance 0`
→ verdict: **OK — de ADATHIÁNY** (függő review 10636, withheld 1723, lezárt
redmény nélkül 1361, **failed job 2** — ez a szelet nem érinti, de új).

## Szelet 6: csapat-rövidítés variánsok auditált rendezése (S269)

A kért hat pár. Fontos tanulság: a `dedupe aliases` (S96) ezekre **nem**
alkalmazható — a szabály „pontosan az egyik oldalon azonos csapat-entitás”
horgonyt kér, a Connah's/Trefelin pároknál viszont **mindkét** oldal névvariáns.
A dry-run (12-01…12-15) 4 csoportot adott, egyik sem a kért pár
(Amed SFK/Amedspor, Queen of the South/Queen of Sth, OB/Odense Boldklub,
Atletico Madrid W/Atlético de Madrid).

Helyette az auditált alias-út: `identity merge-team --via-alias` — az áldozat
neve **reviewed aliasként** rögzül a túlélőn (`identity.alias`, method `import`,
`cli:s26e`), utána a fixture-ök merge-elnek.

### Elvégzett entitás-merge-ek (7)

| áldozat | túlélő | meccs |
|---|---|---|
| Connah's Q. | Connah's Quay Nomads | 1 |
| Holywell | Holywell Town | 9 |
| Trefelin | Trefelin BGC | 1 |
| Cardiff Metropolitan | Cardiff Met University | 1 |
| Pogoń Grodzisk Maz. | Pogoń Grodzisk Mazowiecki | 135 |
| Zrinjski Mostar | Zrinjski | 19 |
| Independiente Petrolero | Independiente (BO) | 29 |

- `Cardiff Met FC` → `Cardiff Met University`: az entitás **már** merge-ölt volt,
  a tool ezt elutasítja; a teamsor a fixture-merge miatt vált feleslegessé.
- `Holywell → Holywell Town` a Connah's párhoz kellett (mindkét oldal variáns).

### Fixture-merge-ek (5)

- `dedupe matches --date 2026-12-04 --apply` → 2 csoport: Connah's Quay Nomads–
  Holywell 3-0 (a prov 100-as sor maradt) és Trefelin BGC–Cardiff Met University
  0-1.
- `dedupe pair`: Trefelin BGC–Cardiff Met FC (0-1) → University sor; I Liga
  Pogoń–Odra Opole (a 12-05 13:00 `date_only` helyőrző a lejátszott 15:30-as
  sorba); Premijer Liga Velež–Zrinjski (a 12-05 13:00 helyőrző a 12-06-i sorba).

### Ellenőrzés

- [x] 2026-12-04 Cymru Premier: **3 → 2 sor** (Connah's Quay Nomads–Holywell
  Town 3-0, Trefelin BGC–Cardiff Met University 0-1).
- [x] 2026-12-05 I Liga: 1 Pogoń-sor (1-2) a helyőrző helyett.
- [x] `identity.alias`: 7 új reviewed alias a mai merge-ekből (ellenőrizve).
- [x] `integrity 2026-12-01…12-15`: duplikált kickoff 0, duplikált fixture 0,
  feloldatlan cross-source 0, azonos csapatpár (pillanat/nap) 0, árva provenance 0,
  **aktív ref összevont entitásra 0** → OK — de ADATHIÁNY (review 10636,
  withheld 1725, failed job 2).
- [!] A `dedupe aliases` által talált 4 csoport (Amed, Queen of the South,
  OB/Odense, Atlético W) **nincs** alkalmazva — nem volt a kérésben; a következő
  szelet jelöltje.
- [!] A 12-04/12-05 listaképet nem néztem meg (az appot nem lehet napot léptetni
  AX nélkül); az adatot SQL-ből és integritásból ellenőriztem.

## Szelet 7: pending review triage — terv és első lépés (S270)

Kiindulás: 10 604 pending (team 7 939 / referee 2 665). A bontás mérve a
`identity.review_queue` + `core.team`/`core.entity` dumpból, Python-foldolással
(NFKD, ékezet- és írásjel-normalizálás), kontextus-tudatosan (country_code,
gender, branch, age_group).

### Bontás (10 554 sor a mérés pillanatában)

| # | ok / konfidencia | db | forrás | kezelés |
|---|---|---|---|---|
| A | pontos foldolt név **+ azonos kontextus** | 60 | v1 56, openfoot 4 | **kötegelt kapcsolás** (`identity approve --entity`) |
| A2 | pontos név, **eltérő kontextus** (U23/U21 vs senior) | 52 | v1 38, research 13 | emberi |
| B | új entitás, legjobb hasonlóság < 0.70 | 5 167 | v1 5 105 | **kötegelt létrehozás** (scoped) |
| C | új entitás, 0.70–0.85 | 1 448 | v1 1 427 | kötegelt, ellenőrzött chunk |
| D | új entitás, 0.85–0.95 | 371 | v1 358 | emberi |
| E | új entitás, ≥ 0.95 (szinte duplikátum) | 21 | v1 19 | emberi (alias-merge jelölt) |
| F | referee, nincs névegyezés | 2 665 | research 2 661 | kötegelt létrehozás, külön döntés |
| G | fuzzy, 1 jelölt, ≥ 0.90 | 171 | v1 95, research 69 | emberi |
| H | fuzzy, 1 jelölt, 0.55–0.90 | 542 | v1 383, research 141 | emberi |
| I | fuzzy, 1 jelölt, < 0.55 | 12 | research 7 | emberi (elutasítás) |
| J | több jelölt | 35 | research 22 | emberi |
| K | foreign entitás hazai kontextusban | 10 | research 10 | emberi |

Összeg: 10 554 = 60 + 52 + 5 167 + 1 448 + 371 + 21 + 2 665 + 171 + 542 + 12 + 35 + 10.
**Kötegelve biztonságos: 60 (kapcsolás) + 6 615 (B+C) + 2 665 (F). Emberi: 1 214.**

### Biztonsági határvonal — mérve, nem feltételezve

- A fuzzy köteg **tilos** automatikusan merge-elni: a 171 G-sor pl. `Lincoln Red
  Imps FC U19`, `Dundee United B`, `Heart of Midlothian B` — ezek B/U19 csapatok,
  senior entitásba merge-elve adatot rontanának. Ugyanez a 21 E-sor
  (`Police`, `Zalaegerszegi`, `Baník Lehota p.Vtáčnikom`) — ezek szinte biztosan
  ugyanaz az entitás, de a név rövidítés, ezért emberi döntés kell.
- A `identity approve` **kontextus-őre** maga is véd: a 60 A-sorból csak 1 ment
  át (`Concórdia`), 59-et `A kontextus nem egyezik a jelölt entitás
  kontextusával.` hibával utasított el (a DB-beli csapat youth/branch kontextusa
  tér el a review-sor senior kontextusától). Ez nem hiba, hanem a kívánt védelem:
  ezek a sorok **nem** kapcsolhatók, hanem hiányzó (senior) entitást vagy emberi
  döntést igényelnek.
- A `approve-create-all` **nem** használható a B/C kötegre: szűretlen, minden
  pending sort létrehozna (benne a 21 E + 371 D duplikátumgyanúsat és a
  referee-ket). Helyette scoped chunk kell (forrás + verseny/ország).

### Elvégzett első lépés (A-köteg)

- 51 sor `identity approve <id> --entity <canonical>` — pontos foldolt név +
  azonos kontextus; megjegyzés: `S270 triage A: pontos foldolt név + azonos
  kontextus ('X' = 'Y', CC)`.
- 59 sor elutasítva a kontextus-őr által → átkerül az emberi sorba (A2-vel
  együtt 111 sor).
- Ellenőrzés: `identity.review_queue` pending 10 604 → 10 511 (a csökkenés
  nagyobb része a közben futó `football-v1-bootstrap-driver --revisit --apply`
  és `football-v1-auto-driver` munkája, `decided_by='cli'`); a jóváhagyottak
  között megjelentek a saját `S270 triage A:` megjegyzésű sorok.

### Terv (fázisok)

1. **A/A2 lezárás** — A kész (51). A2 + az elutasított 59: senior entitás
   létrehozása `approve-create`-tal (ha a forrás senior csapatot jelöl) vagy
   elutasítás indoklással. Emberi, ~111 sor.
2. **B+C köteg (6 615)** — scoped chunkok: `(source, competition/ország)`,
   chunkonként `identity duplicates` dry-run → `approve-create` batch →
   `integrity` ellenőrzés. A már futó v1 bootstrap driverrel **nem** duplikálni:
   előbb annak állapotát kell nézni (ugyanazokat a v1 sorokat dolgozza fel).
3. **F referee (2 665)** — külön döntés: referee-entitás létrehozása alacsony
   kockázat (nincs kontextus, nincs jelölt), de a `match.referee` láncot
   ellenőrizni kell; javasolt 500-as chunkok + `integrity`.
4. **Emberi sor (1 214 + 59)** — export CSV-be (reason, proposed_name, candidate,
   hasonlóság, forrás, kontextus), majd döntés soronként: `identity approve`,
   `identity merge-team --via-alias`, vagy `identity reject --reason`.
   Fuzzy auto-merge továbbra is tilos.

## Szelet 8: verseny-duplikátumok — országfüggő megoldás lezárása (S271)

Cél: a három bizonyított pár (Bundesliga/Austrian Bundesliga,
Premijer Liga/Premier League BA, Primera División/Bolivian Liga Profesional)
auditált megoldása, teszttel.

### Döntés: alias, nem entitás-merge

- `identity merge-competition` dry-run mindhárom páron elutasít:
  `a két verseny fold-olt neve eltér: "Premijer Liga" != "Premier League"`
  (BO: `"La Liga"/"Primera División" != "Bolivian Liga Profesional"`).
  A `--force` csak a meccsszám-őrt kerüli meg, a név-őrt nem.
- Ezért a megoldás országfüggő alias (S268, `CompetitionCatalog.aliases`).
- Részletes indoklás és visszaállítási út:
  `docs/decisions/2026-12-08-verseny-duplikatum-alias.md`.

### Adatoldal

- **AT:** a DE `Bundesliga` alatt **0** osztrák csapatú meccs maradt (S268
  fixture-merge lezárta) — nincs további teendő.
- **BA:** a `Premier League` (BA) 79 meccse alatt **18 pontos duplikátum** volt a
  `Premijer Liga` soraival (azonos nap + csapatpár). `dedupe pair` ×18, a
  kanonikus verseny sorát tartva → utána **0** duplikátum a két entitás között.
  Meccsszám: `Premijer Liga` 1830 (változatlan), `Premier League` BA 79 → 61.
- **BO:** 1 meccs (`ABB–Real Tomayapo`, 2026-11-28), nem duplikátum → csak
  alias; nincs adatmozgatás.

### Ellenőrzés

- [x] `swift test` (FootballAppCore): **198/198** zöld; a szűrt futás külön
  igazolja a három alias-tesztet (osztrák/bosnyák/bolíviai) + a negatív
  eseteket (`német nem`, `angol érintetlen`, `chilei key != base`).
- [x] BA duplikátum-lekérdezés a dedupe után: `dup_left = 0`.
- [x] Friss ablak `integrity 12-01…12-15`: duplikált kickoff 0, duplikált
  fixture 0, azonos csapatpár (pillanat/nap) 0.
- [!] `integrity 08-01…11-30`: `duplikált fixture-csoport 4`, `azonos csapatpár
  azonos napon 80` — **nem** e szelet terméke: a visszamaradó backlog más
  verseny-párokból jön (`Division Profesional/Clausura` 68 pár,
  `1. Division/1. Divisjon` 64, `Conference League/Qualification` 60,
  `J. League/Japanese J1 League` 53). Ugyanaz az osztály, más szelet.
- [!] A 2 friss feloldatlan cross-source pár (szlovák `1. Liga` 13:00 vs
  `Nike liga` 15:30, 2026-12-05) a futó ingest driverekből jött, nem ehhez a
  szelethez tartozik.

## Szelet 9: verseny-független azonos-napos duplikátum-detektor (S272)

Cél: a duplikátum-detektor lássa a foldolt/prefix csapatnevet és a
verseny-független, azonos nap + azonos csapatpár esetet — a mai 4 BL-párral mint
regressziós teszttel, **automatikus merge nélkül**.

### Mi hiányzott

- `duplicate_groups` (szigorú): azonos kickoff + azonos csapat-azonosító.
- `variant_pair`: verseny-kompatibilitás + 12 órás ablak + `names_likely_same`.
- `integrity` „azonos csapatpár azonos napon”: SQL-ben csak a **foldolt kanonikus
  név pontos** egyezése — a prefix („Feyenoord” / „Feyenoord Rotterdam”) és a
  fordított városnév („Slavia Praha” / „Slavia Prague”) kimaradt, ezért mért 0-t
  a 4 valódi BL-duplikátumra.

### Megvalósítás

- `storage::dedupe::same_day_pair_confidence` + `same_day_pair_groups`:
  napra bontva, union-finddel, **verseny-entitástól függetlenül**;
  - `Strong`: azonos csapat-id, vagy mindkét név fold/prefix/token-részhalmaz
    egyezése (`names_likely_same`);
  - `Weak`: az egyik név egyezik, a másik csak a **vezető** megkülönböztető
    tokent osztja (fordított városnév), generikus szavak (state, city, united,
    real, …) és tartalék-jelölők („2”, „II”, „B”) kizárva;
  - a kontextus (gender/age_group/branch) mindkét orientációban ellenőrzött,
    az azonos csapat-id is csak egyező kontextussal erős;
  - a `canceled` sorok kimaradnak; az azonos verseny + azonos kickoff a szigorú
    út hatásköre marad (nincs dupla jelzés).
- `integrity`: az „azonos csapatpár azonos napon” számláló ezt a detektort
  használja (a régi pontos-fold SQL helyett) → érzékenyebb, ezért nagyobb szám.
- CLI: új `dedupe same-day --date [--to]` — **csak jelzés, nincs `--apply`**, a
  merge továbbra is `dedupe variants` / `dedupe pair` / emberi review.

### Regressziós teszt (a mai 4 BL-pár)

`same_day_pair_finds_four_champions_league_pairs`: Barcelona–Man City (azonos
id) `Strong`; Napoli–Club Brugge `Strong`; Viking–Feyenoord / Feyenoord
Rotterdam `Strong`; Bayern–Slavia **Praha / Prague `Weak`** (fordított oldallal
is). Negatív teszt: más nap, eltérő korosztály (U19), független nevek → `None`.

### Ellenőrzés

- [x] `cargo test -p football-storage --lib` → **65/65 zöld**.
- [x] `cargo clippy -p football-storage -p footballctl --all-targets -D warnings`
  → tiszta; `cargo fmt --all --check` → tiszta.
- [x] `cargo build -p footballctl` → OK (a bináris futtatható, külön célkönyvtár
  nem kellett).
- [x] `dedupe same-day --date 2026-12-08 --to 2026-12-10` → **0 jelölt** (a mai
  BL-párok már rendezve, nincs téves jelzés).
- [x] `dedupe same-day --date 2026-08-08 --to 2026-08-16` → **78 csoport**
  (69 erős, 9 gyenge), merge 0; a gyenge minták valósak (Sparta Praha/Prague,
  Slavia Praha/Prague, Livyi Bereh/Bereg).
- [x] `integrity 2026-12-01…12-15`: „azonos csapatpár azonos napon” 0 → **14**
  (szándékos érzékenyítés; nem kemény hiba, a verdikt változatlan).

### Korlát / nem ellenőrzött

- [~] A fordított városnév csak `Weak` jelzés: a `dedupe variants --apply` továbbra
  sem fogja összevonni (helyes), a döntés emberi / `dedupe pair`.
- [!] A nagyobb (08–11) tartomány teljes futása nem készült el (a tool O(n²) a
  napon belül); a jelzés erőssége a heti ablakon bizonyított.

## Szelet 10: a napi feed szabálya + integrációs teszt (S273)

Cél: dokumentálni, milyen szabály dönti el, melyik meccs kerül a napi feedbe
(státusz, `kickoff_precision`, időzóna-határ), és DB-ből számoló integrációs
teszttel bizonyítani, hogy a feed száma ebből kijön.

### Dokumentáció

- `docs/operations/2026-12-08-napi-feed-szabaly.md`: a 8 szűrő sorrendben
  (helyi nap Europe/Budapest, `status <> 'canceled'`, publikált gate a napra,
  gate-állapot, editorial hold, `PLAYED_DATE_ONLY_GUARD`, helyettesítő
  csapatnevek, S215 utólagos dedupe), a mérési SQL és a korlátok.

### A 12-08-i 147 vs 139 eltérés

- DB (helyi nap, minden státusz): **146–147**, ebből **8 `canceled`** — mind a
  National League 13:00-s (időjárás miatt leállított) fordulója.
- Feed (`/v1/day/2026-12-08`): **138–139**, mert a `canceled` sorok S216 óta nem
  jelennek meg.
- A delta tehát pontosan a 8 leállított sor; nincs más szűrő-eltérés (a gate,
  a hold és a helyőrző-szűrő ma 0 sort visz el).

### Teszt

- `rust/crates/storage/tests/day_feed_rule.rs`: 9 szándékos sor (normál,
  canceled, editorial hold, withheld gate, gate nélküli, elavult dátum-helyőrző,
  12-08 00:30 BP határ, 12-09 00:30 BP határ, TBD csapatnév) → a feed **2** sor,
  és a DB-ből függetlenül számolt érték ugyanaz.

### Ellenőrzés

- [x] `cargo test -p football-storage --test day_feed_rule` → **1/1 zöld**.
- [x] `cargo clippy -p football-storage --all-targets -- -D warnings` → tiszta.
- [x] Élő egyezés: `curl /v1/day/2026-12-08` → **138** sor; a SQL-es szűrő-
  lánc ugyanezt adja (146 → 138).

### Korlát / nem ellenőrzött

- [!] A 147/139-es mérés a felhasználó korábbi pillanatképe; most 146/138 (a nap
  sorai a futó ingest miatt mozognak), a delta mindkét esetben 8.
- [!] A `postponed` szándékosan bent marad; ha ez nem kívánt, termékdöntés kell.

## Szelet 11: prioritás-sávok és az „ismeretlen” szenzor (S274)

Cél: a sávok és az „ismeretlen” besorolás dokumentálása, valamint a BL 5 / EL 8
/ UECL 9 politika-megfelelésének igazolása.

### Dokumentáció

- `docs/operations/2026-12-08-prioritas-savok.md`: sávtábla (mérés +
  meccsszám), a szenzor leírása (research → tier 0/priority 30; soccerway → 50;
  tipplap → kihagyás; kupa → 40; 60 = ismert, de nem rangsorolt; 70 = utánpótlás/
  női; 100 = default), és a 5/8/9 igazolása.

### Mérés

- Sávok most: **30 → 710** (707 tier0), **60 → 276**; a felhasználói 719/264
  ugyanez korábbi pillanatban.
- A 30-as sáv 289 606 meccset tart (~40%) — a szenzort mindig meccsszámmal kell
  olvasni, nem önmagában.

### A 5/8/9 igazolása

- [x] Sorrend jó: BL 5 → hazai mag 6 → EL 8 → UECL 9 → másodosztály 12/13.
- [x] Ütközés nincs: 5/8/9 sávon csak a UEFA versenyek ülnek (7 és 10 üres).
- [x] Mindhárom a kiemelt körön belül (`<= 10`), ez szándékolt.
- [!] **Tartósság:** a DB-ben most csak a UECL 9 maradt; `Champions League` 60,
  `Europa League` 60, `UEFA Champions League` 30 — az ingest visszaírta a forrás
  értékét (`priority = COALESCE($4, priority)`). A javítás helye a
  `competitions.rs` szótár, nem az SQL.

## Szelet 12: 1 órás kezdési-idő eltolás — auditált javítás (S275)

A felhasználó jelzése: az appban a meccsek kezdése 1 órával el van tolva. A
képernyőkép a 2026-12-07-i napot mutatta (Sevilla–Málaga 20:00, Venezia–Sassuolo
17:30, Fiorentina–Cagliari 19:45).

### Mért hiba és gyökérok

- A research nyers JSON-ja (FootballResearch/2026/12/07/matches.json) és **minden**
  rögzített forrás (research/ESPN, livescore, footballdata, openfoot, tipplap)
  ugyanazt a UTC pillanatot tartja: Sevilla–Málaga 20:00Z, azaz
  **21:00 Budapest**. A hivatalos klub-oldal is 21:00 CET-t ír.
- A core.match sora viszont 19:00Z (20:00 Budapest) volt. Az oka egy
  2026-12-06 09:05:14-i match_date_revision audit-esemény: a
  "to = 2026-12-07 20:00:00+01" helyi idővel írt értéket a timestamptz
  oszlopba, így a +01 óra **másodszor** került beszámításra (télen 1, nyáron
  2 óra lenne a hiba). Ugyanaz a köteg négy meccset érintett:
  Sevilla–Málaga, Venezia–Sassuolo, Fiorentina–Cagliari, Alverca.
- A kiválasztott provenance már ekkor is a helyes research megfigyelés volt;
  a név-variáns (S37c) összevonás után a kanonikus sor adatait a friss
  forrás nem írta felül, ezért a hibás érték több napig megmaradt.

### Végrehajtott javítás

- [x] footballctl kickoff-select a négy meccsre, a saját provenance-láncukban
  lévő research megfigyeléssel, indoklással. Mind a négy +60 perc delta:
  19:00Z→20:00Z, 16:30Z→17:30Z, 18:45Z→19:45Z, 19:15Z→20:15Z.
  A parancs tranzakcióban állítja a kickoffot, a provenance-jelet és az
  audit-eseményt (kickoff_selection, 4 új sor).

### Ellenőrzés

- [x] DB (UTC + Budapest): Sevilla 20:00Z / 21:00, Venezia 17:30Z / 18:30,
  Fiorentina 19:45Z / 20:45, Alverca 20:15Z / 21:15 — mind exact.
- [x] Élő API /v1/day/2026-12-07: ugyanez a négy UTC idő; a napi gaps
  missing_kickoff 3, open_past 7, missing_result 0, withheld 1.
- [x] integrity 12-06…12-09: duplikált kickoff 0, duplikált fixture 0,
  azonos csapatpár pillanatban 0, árva provenance 0 — a verdiktet a
  **feloldatlan cross-source duplikátum 3** rontja el, ami a futó ingestből
  származó, e szeletet megelőző adathiány (S271/S272), nem a kickoff-
  revízió mellékhatása.
- [x] Audit: 4 kickoff_selection esemény az elmúlt 15 percben.

### Nem ellenőrzött / kockázat

- [!] A hibás revíziót író eszköz nincs a repóban (a match_date_revision
  szöveg sehol nem szerepel a kódban vagy a telepített agentben), ezért a
  **kiváltó ok tartós megakadályozása** külön szelet: kickoff-értékek
  ellenőrzése a kijelölt megfigyelés ellen, auditált javítási úttal.
- [!] A 12-06-i tartományban további 30 exact eltérés van a kijelölt
  megfigyeléstől (30/60/120 perc és napi váltások), de ezeknek nincs
  hibás revízió-auditjuk; forrásonként külön eldöntendők, nem lettek írva.

### S275 kiegészítés: Zrinjski–Borac kezdés (2026-12-09)

A 2026-12-08-i merge-ek után ennél a sornál a v1-import 17:00 helyi ideje maradt
kiválasztva, a finished research megfigyelés viszont 20:30 helyit mond.

- [x] **Érintett sor:** `01a250fe-cf45-7311-aa76-502b03980c16`, Premijer Liga,
  Zrinjski – Borac Banja Luka, 2026-12-02, `finished`.
- [x] **Mért arány:** 13 kickoff-megfigyelés — **9/13 a 20:30 helyi (19:30Z)**
  mellett (openfoot 2 + research 7, ebből 1 `finished`, a 2026-12-03-i),
  **4/13 a 17:00 helyi (16:00Z)** mellett (mind `v1-import`, `scheduled`).
- [x] **Régi → új idő:** `2026-12-02T16:00:00Z` (17:00 helyi) →
  `2026-12-02T19:30:00Z` (20:30 helyi); a `kickoff_precision` `exact` →
  `exact` (nem változott).
- [x] **Audit-esemény:** `kickoff_selection`,
  id `01a25a44-8883-7472-b741-e9b6aa610611`, actor `cli`, 2026-12-09 11:06:10,
  policy `manual-kickoff-1.0`, győztes megfigyelés
  `01a23ac7-f3fa-74e3-9fc1-b62200dacc3b` (research); a `detail` tartalmazza a
  `old_kickoff_at` / `new_kickoff_at` / `old_precision` / `new_precision` /
  `reason` mezőket.
- [x] **Ellenőrzés:** a DB-sor `2026-12-02 20:30+01`, `exact`, `finished`, a
  kiválasztott kickoff-provenance forrása `research`.
- [x] **Visszaállítási út:** ugyanazzal az auditált paranccsal a régi értékre,
  például
  `footballctl kickoff-select --match-id 01a250fe-cf45-7311-aa76-502b03980c16
  --observation-id 01a254cf-0ae6-76ca-8d26-b8fdc3578f16 --reason "visszaállítás"`
  (a 16:00Z-s v1-import megfigyelés, 2026-12-08); az új `kickoff_selection`
  esemény rögzíti a visszaállítást, a régi érték pedig az előző esemény
  `detail.old_kickoff_at` mezőjében is megmarad.

## Szelet 12b: azonos-napos duplikátum-detektor és integrity-kapu (S275)

A 12. szelet (S275) kezdési-idő javítása közben derült ki, hogy az integrity
nem látja a két verseny-entitás alatt futó azonos-napos duplikátumokat (a négy
BL-eset). Ez a szelet ezt a hiányt zárja le; a kezdési-idő javítását nem
érinti.

- [x] **Detektor:** `storage::dedupe::same_day_pair_groups` — azonos napon,
  verseny-entitástól függetlenül jelöl csapatpár-egyezést foldolt név, név-előtag
  és város-token alapján. Az `integrity::report` ezt a
  `same_pair_same_day_groups` mezőn keresztül adja ki. **Nem** hoz létre merge-t,
  és nem FAIL: a `has_hard_failures` nem számol vele, review-jelzés marad.
- [x] **Teszt:** `rust/crates/storage/tests/same_day_integrity.rs`, 2 tokio-teszt
  a `football_v2_test` sémán:
  - `integrity_sees_prefix_and_flipped_city_name_duplicates_without_merge` —
    a prefix (`Viking` / `Viking FK`) és a fordított városnevű
    („Slavia Praha” / „Slavia Prague”) pár megjelenik a mutatóban
    (`PairConfidence::Strong`), a két entitás id-je viszont **külön marad**
    (`assert_ne!`) — a detektor nem olvaszt.
  - `integrity_does_not_merge_across_days_or_contexts` — más nap vagy más
    kontextus nem ad találatot (nincs túljelölés).
- [x] **Kapuk mérése (2026-12-09):** `cargo fmt --all --check` → exit 0;
  `cargo clippy --workspace --all-targets -- -D warnings` → exit 0;
  `cargo test -p football-storage -- --test-threads=1` → **236 passed, 0 failed,
  0 ignored**, exit 0, 45 teszt-bináris. A 2 detektor-teszt
  (`same_day_integrity`) mindkét futás-szálon zöld.
- [!] **Mérési módszer:** az első futás (párhuzamos szálakkal) a
  `assets_import` binárisban megakadt: két kapcsolat ugyanarra a tanácsadó
  zárra várt (`pg_advisory_lock`), és 24 percig nem haladt. A zár a teszt-DB
  folyamat-szintû sorosítására való (`test_support::serialize_test_db`); a
  megakadt kapcsolatokat leállítottam, majd `--test-threads=1` kapcsolóval
  futtattam újra — így minden zöld. A soros futás lassabb.
- [!] **Nem ellenőrzött:** teljes `cargo test --workspace` ebben a szeletben
  nem futott (a kérés a storage-kapura szólt); a 236-os szám csak a storage
  crate-re igaz.
- [!] A teszt és az `integrity.rs` módosítása **még nincs verziózva**:
  `?? rust/crates/storage/tests/same_day_integrity.rs`,
  `M rust/crates/storage/src/repositories/integrity.rs`. Commit csak külön
  kérésre.

## Szelet 13: timeline / gólszerzők visszatöltése (S276)

- [x] Gyökér: a research `matches/**/*.json` régi ESPN-exportja a gólokhoz
  `type: null`-t ír, a v2 `incident_payload` pedig elutasította a NULL típust;
  a nyers ESPN detailben a teljes idővonal `keyEvents[]` alatt van, amit
  szintén nem olvasott. Decemberben 12-04 óta 0 meccshez volt esemény.
- [x] Új `ingest::research_events`: a NULL típusú, perc+player sorokból gól,
  a `keyEvents`-ből gól/lap/csere/kihagyott büntető, ESPN `header` alapján
  hazai/vendég oldal; hosszabbítás (`90'+5'`) minutes 95. Az ismeretlen
  típus és a perc nélküli „ghost” sor kimarad. 4 új egységteszt.
- [x] Új CLI: `footballctl incident-import --from … --to … [--apply]` —
  hálózat nélkül, stabil `espn:<id>` source-refen keresztül, forrásonkénti
  DELETE+INSERT, audit eventtel, alapból dry-run.
- [x] Visszatöltés 12-04…12-08: dry-run 439 fájl / 329 meccs / 5361 esemény,
  apply után 329 írt sor. Napok: 12-04 802, 12-05 2314, 12-06 1640,
  12-07 554, 12-08 51 esemény; típusok: 2924 csere, 1370 kártya, 1036 gól,
  31 kihagyott büntető. Az import háromszor futott a minute-javítás miatt;
  idempotens (987 audit esemény összesen).
- [x] Ellenőrzés: a Burgos–Cádiz API-válasza 21 esemény (7 gól, kártyák,
  cserék, 92/93/95. perc), az élő app AX-fája mindezt magyar címkékkel
  olvassa. `cargo test -p football-ingest`: 78 lib + 15 integrációs zöld.

## Szelet 14: lejárt nyitott és idő nélküli meccsek (S277)

- [x] A 12-07-i 7 lejárt nyitott sor közül 6-nak a research napi JSON-ja
  `finished` eredményt tart (pl. Real España 2–1, Once Caldas 0–1,
  Guadalajara 1–1, Chanmari/Nagaland fordított orientációban 3–2); a
  kanonikus sorok mégis `scheduled`ek voltak, mert az ESPN source-ref hiányozott.
- [x] Két pár valójában duplikátum: Alajuelense–Cartaginés és
  Esteghlal–Neftchi — `dedupe pair` a gazdagabb, lezárt sorral (70 provenance,
  odds, eredmény) mint túlélő; 2 merge audit-esemény.
- [x] Négy meccs auditált kézi szerkesztéssel (API `/v1/match/{id}/manual-result`,
  ops token, forrás=helyi research JSON + ESPN uid): státusz `finished`,
  eredmény rögzítve, 4 audit esemény. Egy további (Aveley–Enfield)
  `postponed` az Enfield Town hivatalos fixture-change alapján (12-14-re
  ütemezve), szintén auditáltan.
- [x] Mért eredmény a 12-07-i feedben: `open_past 7 → 1`,
  `missing_kickoff 3 → 2`, `missing_result 0`. Az app AX-fája:
  „Lejárt, nyitott: 1”, „Idő nélkül: 2”, „Befejezett: 98”, „Elhalasztott: 2”.
- [!] Visszamaradt: Oita Trinita–Roasso Kumamoto (barátságos; sem a research,
  sem a külső oldalak nem adnak eredményt — nem találunk ki), és 2 `date_only`
  sor, ahol a forrás csak dátumot ismer. A mai nap 16 idő nélküli és néhány
  elavult sora hasonló, forrás-oldali hiány; tömeges „kitalálás” tilos.

## Szelet 15: a maradék kezdési-idő eltérések auditja (S278)

- [x] A 12-06…12-10 tartomány 30 további exact eltérését végignéztem:
  mindegyiknél **két külön forrásérték** él a provenance-ban és nincs hibás
  revízió-audit — ezek források közötti vita, nem egyszerű konverziós hiba.
- [x] Két kivétel: az AEL Limassol sor tudatos, auditált külső korrekció
  (`external_source_correction`, CFA program), ezt nem szabad felülírni;
  a Hibernian–Rangers viszont újabb 1 órás hiba — a Rangers hivatalos
  oldala 20:00 GMT-t, az ESPN/footballdata/tipplap 20:00Z-t ír, a DB 19:00Z-t
  tartott. `kickoff-select` → 20:00Z, audit eseménnyel.
- [!] A többi 30 párnál nincs egyértelmű külső bizonyíték; nem került írásra.

## Szelet 16: az események magyar feliratai (S279)

- [x] `DetailPresentation.incidentDetailText`: a nyers `Goal`, `Own Goal`,
  `Yellow Card`, `Red Card`, `Substitution`, `Penalty - …` értékeket
  magyarra képezi; ismeretlen érték változatlan marad. A VoiceOver és az
  idővonal-sorok ezt használják, az adatban a nyers forrás-szöveg marad.
- [x] Új Core-teszt; `swift test` 198/198 zöld, app unit 135/135 zöld,
  `install-football-app.sh` BUILD SUCCEEDED, app újraindítva.
- [x] Élő AX: „5. perc, vendég, Gól, Borja Vázquez, Gól”, illetve
  „25. perc, hazai, Kártya, Oier Luengo, Sárga lap”.

## Kapuk és visszaállás (S275–S279)

- [x] `cargo fmt --all --check` EXIT 0; `cargo clippy --workspace --all-targets
  -- -D warnings` EXIT 0; `cargo test --workspace -- --test-threads=1` EXIT 0
  (137 tesztbináris zöld, 0 hiba); `scripts/db-reset.sh` +
  `scripts/check-foundation.sh` EXIT 0 (dev és test DB egyaránt OK).
- [x] Ugyanaz a `cargo test --workspace` első futása `search_contract`nál
  SIGKILL-t kapott (lemez 95%-on); külön újrafuttatva 1/1 zöld, a teljes
  újrafuttatás is zöld volt — átmeneti erőforrás-hiány, nem kódhiba.
- Visszaállás: a kód `git checkout --`-vel visszaállítható; az adatrevíziók
  (kickoff-select, manual edit, dedupe merge, incident_import) mind audit
  eseményt írtak, az események `ops.audit_event.detail` mezőjéből
  visszaolvashatók. A `dedupe pair` áldozatai az `ops.dedupe_archive`-ban
  archiválva vannak; az események forrás szerint újratölthetők.
## Szelet 17: fordulócímke és szöveges bevezető visszaállítása (S280)

A felhasználó jelzése: a Serie A fejléc alatt korábban ott volt a
fordulószám, a meccsrészletezőben pedig szöveges bevezető — mindkettő eltűnt.

- [x] Forduló — mért ok: a Serie A 12-04…12-06-i meccsein van `Round 14`,
  a 12-07-i kettőnél `NULL`; a research napi JSON `competition.round` mezője
  üres, az UI pedig S208 óta nem találgat számot. Külső ellenőrzés
  (OneFootball Matchday 14, kisskiss.it 2026-12-07 "quattordicesima
  giornata") egyértelműen ugyanaz a forduló.
- [x] Új CLI `footballctl round-label --date --competition --round --reason
  [--apply]`: dry-run alapból, soronkénti tranzakció + `round_label_revision`
  audit esemény (régi és új értékkel). 2 jelölt / 2 írt sor a 12-07-i Serie A-ra.
- [x] Bevezető — mért ok: az S235 refaktor a `Bevezető` kártyát csak akkor
  rajzolta, ha volt `preview_hu`; pedig az `IntroBlock` már akkor is tudott
  ténysort + "A forrás nem adott szöveges bevezetőt." üzenetet, csak a
  kártya volt eltüntetve. Most minden meccsnél megjelenik, a
  "Generált — nem ellenőrzött" figyelmeztetés csak valódi preview-nál.
- [x] Ellenőrzés: az app képernyőképén a `Serie A / OLASZORSZÁG · 14. forduló`
  fejléc, az AX-fában a `match.detail.block.intro.card` (`Bevezető`) csoport
  jelen van; a kártya órája és a meccsadatok változatlanok.
- [x] Kapuk újra: fmt 0, clippy 0, workspace test EXIT 0 / 137 zöld bináris,
  Core 198/198, app 135/135, install BUILD SUCCEEDED.
- [!] A bevezető kártya az alsó panelben van; AX-vel igazolt, képernyőképen
  görgetés nélkül nem látható (nincs AX-scroll a harnessben).

## Szelet 18: Meccs-központ — közös szekció-leíró és őszinte üres állapotok (S281)

A felhasználó az 1. irányt választotta (egységes Meccs-központ), azzal a
kötéssel, hogy a már jó részeket nem szabad elrontani vagy törölni.

- [x] Új Core modell `MatchDetailSection` (9 szekció: áttekintés, pre-match,
  események, egymás ellen, statisztika, felállás, lövések, odds, research).
  Innen jön a fül-sor címe/ikonja, a görgetési horgony és az AX-azonosító —
  korábban a nézetben volt egy privát másolat, ami el tudott szakadni.
  2 új Core-teszt (stabil azonosítók, egyedi kulcsok, magyar üres szövegek).
- [x] Minden szekció most megjelenik: ha nincs adat, `DetailSectionEmptyState`
  rajzolódik „Nincs adat” jelöléssel és konkrét magyar magyarázattal. Nincs
  néma kihagyás, de nem kitalált adat sem. A meglévő tartalom változatlanul
  épül fel (`renderedSection` csak az üres ágat adja hozzá).
- [x] A Bevezető a hero közvetlen utánára került (a verifikáció elé); a
  kártya és az IntroBlock változatlan, csak a sorrend lett olvashatóbb.
- [x] Megőrzött blokkok ellenőrzése AX-fával: `block.intro`, `block.comparison`,
  `block.availability`, `block.keyplayers`, `block.table`, `block.stats`,
  `block.h2h`, `block.next`, `block.validation`, `block.prediction`,
  `block.prematch` mind jelen; a Burgos–Cádiz 21 eseménysora érintetlen.
- [x] Üres állapotok élőben: a Venezia–Sassuolónál pontosan `empty.lineups`,
  `empty.shots`, `empty.research` — ahol a forrás tényleg nem ad adatot.
- [x] Kapuk: Core 198/198 (új szűrt futás 2/2), app unit 135/135, install
  BUILD SUCCEEDED; valódi képernyőkép `/tmp/fb_center_redesign.png`,
  AX-probe a fül-sor 9 azonosítójára és az üres állapotokra.
- [!] Ez az első szelet a Meccs-központban: a vizuális tokenek és a ragadós
  fejléc, illetve a többi nézet (Versenyek/Csapatok/Üzemeltetés) még nem
  egységesített. Nem lett semmi törölve vagy átnevezve a meglévő blokkok közül.

## Szelet 19: kompakt kontextus-sáv a Meccs-központban (S282)

- [x] A fül-sor alá, a görgetőn kívülre került egy mindig látható sáv:
  verseny · ország · forduló (ha van) | eredmény vagy kezdés | státusz.
  A hero, a verifikáció, a bevezető és minden blokk változatlan maradt —
  a sáv csak azt pótolja, hogy görgetés közben elveszik a meccs azonosítója.
- [x] Új Core címke AccessibilityLabels.matchDetailContextLabel + 1 teszt;
  a sáv VoiceOver-szövege innen jön, a hiányzó fordulót nem olvassa fel.
- [x] date_only meccsnél nem jelenik meg hamis óra: a sáv a
  kickoffDisplay.gridText-et használja (dátum + "időpont egyeztetés alatt").
- [x] Ellenőrzés: 1600 pt-on a Burgos–Cádiz context-sáv LaLiga 2 · SPANYOLORSZÁG,
  4 – 3 · Lezárt; 1200 pt-on (FOOTBALL_UI_WINDOW_WIDTH=1200, valódi
  process) ugyanaz a sáv sorrendben, nincs levágás vagy átlógás.
  A 21 timeline-sor és a meglévő blokkok AX-azonosítói változatlanok.
- [x] Kapuk: Core 199/199, app unit 135/135, install BUILD SUCCEEDED.
- [!] Az AX-probe a sávot a szülő home.sidepanel azonosító alatt mutatja
  (a címke: LaLiga 2, Spanyolország, 4 – 3, Lezárt); a saját
  match.detail.context-bar azonosító nem külön AX-csomópontként jelenik meg.
  UI-tesztben ezért a szülő címkéjét érdemes használni.

### S282 kiegészítés — keskeny ablakok

- [x] 760 pt (sheet) és 640 pt (sheet): a kontextus-sáv mindkettőn teljesen
  látszik (LaLiga 2 / SPANYOLORSZÁG · 4 – 3 · Lezárt), nincs levágás,
  nincs átlógás; a fül-sor vízszintesen görgethető maradt.
- [x] Két futó app-példány okozta AX/screenshot eltérést tisztáztam:
  `pkill -f ...FootballApp` után egyetlen, 640 pt-os processzel mértem újra.

## Szelet 20: közös üres-állapot szövegek és tokenek (S283)

- [x] Új Core modell `ListEmptyState` (meccsek/versenyek/csapatok),
  külön magyar cím, részlet, SF Symbol és stabil AX-azonosítóval; 1 teszt.
  Korábban a Versenyek és a Csapatok is a „Nincs meccs ezen a napon.”
  szöveget használta — ez volt a legszembeötlőbb nézeti logikai hiba.
- [x] `EmptyStateView` most a közös modellt kapja parameterként; alapértelmezett
  értéke a meglévő napi-listás szöveg, így a főoldal UI-tesztje
  (`Nincs meccs ezen a napon.`) változatlanul működik.
- [x] Üzemeltetés: a hiányjel-üres állapot literál `.secondary` színe és 8/24 pt
  értékei helyett `AppTheme` tokenek és a Core-ból jövő magyar címke.
- [x] Ellenőrzés: a Versenyek és Csapatok nézet valódi képernyőképen
  (`/tmp/fb_competitions.png`, `/tmp/fb_teams2.png`) betölt, listása van,
  nincs átlógás; Core 199/199 (új szűrt futás 1/1), app unit 135/135,
  install BUILD SUCCEEDED.
- [!] A keresési eredmény üres állapotát nem sikerült AX-szövegezéssel
  kiváltani (a harness nem tud szöveget írni a keresőbe); a szövegek és
  azonosítók Core-tesztje, illetve a nézetek betöltése igazolt.

## Szelet 21: közös fül-sáv a részletező nézetekhez (S284)

- [x] Új Core modell `DetailTabItem` (cím, opcionális ikon/darabszám,
  letiltott állapot) + 4 teszt: ismeretlen darabszámnál nincs jelvény,
  ismert 0 viszont valódi 0-ként jelenik meg, a VoiceOver-címke
  a számot csak ismert esetben mondja. Ez a projekt adat-szabálya a
  fül-jelvényekre vetítve: a hiány nem nulla.
- [x] Új `DetailTabStrip` app-komponens: vízszintesen görgethető chipek,
  opcionális ikonnal és darabszámmal, kiválasztott/letiltott állapottal.
  A kiválasztás jelentését a szülő adja: a Meccs-központban görgetés,
  a Verseny-adatlapon tartalomváltás.
- [x] A Meccs-központ fül-sora erre állt át, a meglévő AX-azonosítók
  (`match.detail.section.<név>`, `match.detail.sections`) változatlanok,
  a kinézet pixelre ugyanaz (chip, borostyán kiemelés, 32 pt magasság).
- [x] A Verseny-adatlap fül-sora ugyanezt használja, most ikonokkal
  (Meccsek/Tabella/Csapatok/Szezonok) és megtartott darabszámokkal;
  a meglévő `competition.tab.<név>` azonosítók változatlanok,
  új konténer: `competition.tabs` („Verseny szekciók”).
- [x] Ellenőrzés: Core 199/199 (új szűrt futás 4/4), app unit 135/135,
  install BUILD SUCCEEDED; élő AX: mind a 9 meccs-fül a régi azonosítóval,
  21 timeline-esemény, Verseny-adatlap 4 füle darabszámmal
  (Meccsek 45, Tabella 90, Csapatok 10, Szezonok 31); valódi
  képernyőképek a Meccs-központról és a Verseny-adatlapról.
- [x] Az új app-fájl (`DetailTabStrip.swift`) felvéve a Xcode-projektbe
  (PBXBuildFile + PBXFileReference + csoport + Sources fázis).

## Szelet 22: egységes szekció-sorrend a Meccs-központban (S285)

- [x] Új Core API: `MatchDetailSection.ordered(for: .upcoming/.live/.finished)`
  + `Phase` enum, 4 új teszttel (mind a 9 szekció pontosan egyszer,
  fázisonkénti első és utolsó elemek, live == finished).
- [x] Rendezési elv: rúgás előtt a pre-match kontextus vezet
  (overview, prematch, h2h, odds, research, majd a meccs-adatok),
  rúgás után az események (overview, events, stats, lineups, shots,
  h2h, odds, research, prematch). A Pre-match utólag a végére kerül.
- [x] A fül-sor és a görgethető tartalom is ebből az egy listából dolgozik;
  korábban a fülek fix enum-sorrendben voltak, a tartalom viszont
  ettől eltért, és élő meccsnél az események a pre-match mögé estek.
- [x] A lezárt meccs tartalmi sorrendje változatlan (overview, events,
  forma-sor, stats, lineups, shots, h2h, odds, research, prematch);
  csak a fül-sor rendje követte. A kezdés előtti meccsnél a Pre-match
  a 2. szekció lett, a meccs-adatok mögötte sorakoznak.
- [x] Ellenőrzés: Core 199/199, app unit 135/135, install BUILD SUCCEEDED;
  élő AX: lezárt Burgos–Cádiz fül-sor = tartalom-sorrend
  (events → stats → lineups → shots → h2h → odds → research → prematch),
  kezdés előtti Preston–Portsmouth fül-sor = tartalom-sorrend
  (prematch → h2h → odds → research → events → stats → lineups → shots);
  a 21 timeline-esemény és a meglévő AX-azonosítók változatlanok.

## Szelet 23: a fül-sáv követi a görgetést (S286)

- [x] A szekciók felső élét `PreferenceKey` + `GeometryReader` méri a görgető
  koordináta-terében; a fül-sáv kijelölése a legutóbbi elért szekcióra vált,
  így görgetés közben is látszik, hol jár a felhasználó. Koppintásra továbbra
  is a kiválasztott szekcióra ugrik.
- [x] A tiszta logika a Core-ban: `MatchDetailSection.active(in:tops:threshold:)`
  + 4 teszt (nincs mérés → első; küszöb feletti utolsó nyer; hiányzó mérés
  nem nyer; a küszöb pontosan elérve számít).
- [x] Ellenőrzés: Core 199/199 (MatchDetailSection suite 10/10), app unit
  135/135, install BUILD SUCCEEDED; élő AX: valódi görgő-esemény után a fül
  `h2h`-ra váltott (a görgetősáv értéke 0 → 0,646), koppintásra az
  `Események` fül lesz kiválasztott (`AXSelected = true`).
- [!] A görgő-esemény küldése a harnessből nem determinisztikus (egyes
  futásoknál nem érkezik meg az apphoz); a sikeres görgetéses ellenőrzés
  egyszer lefutott, a logika viszont unit-tesztekkel determinisztikusan
  lefedett. A scrollbar AX-értékének állítása mozgatja a képet, de nem
  váltja ki a SwiftUI preference-frissítését, ezért az nem alkalmas kapu.

## Szelet 24: a MatchDetailSheet monolit szétbontása (S287)

- [x] A 1443 soros `MatchDetailSheet.swift` négy felelős fájlra bomlott,
  kódváltoztatás nélkül: `MatchDetailSheet.swift` (161 sor: MatchDetailPane,
  MatchDetailSheet, DetailOverlay), `MatchDetailContent.swift` (665: a
  szekciózott tartalom, üres állapot, kontextus-sáv), `ManualResultSheet.swift`
  (356: manuális eredmény-szerkesztő; a `ManualEditTarget` láthatósága
  private → internal), `MatchDetailWidgets.swift` (261: StandingsSlice,
  FormStrip, NextMatchesStrip).
- [x] Ellenőrzés: Core 199/199, app unit 135/135, install BUILD SUCCEEDED;
  élő AX: 9 szekció-fül, 21 timeline-esemény és minden blokk-azonosító
  (`block.intro`, `block.h2h`, `block.prematch`, …) változatlan.

## Szelet 25: közös üres állapotok és design-tokenek a Verseny/Csapat adatlapokon (S288)

- [x] A `ListEmptyState` három új esettel bővült (tabella, csapatok, szezonok,
  valamint a csapat-meccslista), a meglévő magyar szövegek megtartásával;
  a teszt 6 helyett 7 esetre bővült.
- [x] A CompetitionSheet három egyedi stílusú, AX-azonosító nélküli üres
  állapota helyett a közös `EmptyStateView` jelenik meg (stabil
  `empty.state.*` azonosítókkal); a TeamSheet meccslistája szintén.
- [x] Nyers `.system(size:)` betűméretek és azonos padding-értékek helyett
  a közös `AppTheme`/`Font` tokenek (21 cserecsoport a CompetitionSheetben,
  6 a TeamSheetben), pontos méret- és súlymegfeleléssel.
- [x] Ellenőrzés: Core 199/199, app unit 135/135, install BUILD SUCCEEDED;
  valódi képernyőképek: Verseny-adatlap (LaLiga 2) és Csapat-adatlap (Eibar)
  változatlan megjelenéssel.
- [!] Az új üres állapotok valós adattal nem triggerelhetők (a versenyhez van
  tabella és csapat, a csapathoz van meccs), ezért ott csak a Core-teszt és a
  fordítás igazolt; a keresési találat szövegei korábban is csak tesztből voltak
  ellenőrizhetők.

## Szelet 26: duplikátumok és hiányok gyökér-oka + teljes adatrendezés (S289)

Két gyökér-okot azonosítottam a kódban, mindkettőt javítottam és teszteltem.

- [x] **Gyökér-ok 1: forrás-rekord nem volt folytonos.** A forrás ugyanazt a
  rekordot napokon át frissíti (kickoff-eltolás); az identitás-keresés csak
  azonos pillanatra/napra keresett, ezért második kanonikus meccs keletkezett.
  Javítás a `canonicalize.rs`-ben: a `source_record_key` korábbi kanonikus
  párja elsőbbséget kap (`MatchLink::Continuation`), csapatpár-egyezéssel
  védve, a kanonikus adatok felülírása nélkül.
- [x] **Gyökér-ok 2: date_only helyőrző vs exact sor.** A research napi
  placeholdere (13:00) más napra esett, mint a valódi exact sor, ezért a
  natural-key nem talált. Javítás: ±2 napos exact↔date_only összekapcsolás,
  egyértelműségi guardokkal (több exact jelöltnél nem linkel; exact↔exact
  párt ez a szabály nem olvaszt össze). A korábban dokumentált S261-es terv.
- [x] Új regressziós tesztek: `dual_date_placeholder.rs` (átírva szigorúra) és
  új `source_record_continuity.rs` (forrás-rekord folytonosság, 24h eltolt
  kickoff, a valódi idő nem mozdul). Külön tesztbinárisba kerültek, mert a
  teszt-harness tanácsadói zárat tart a teszt-DB-n, így egy binárison belül
  két DB-teszt holtpontra fut (ezt mértem: advisory lock wait).
- [x] **Adatrendezés auditált merge-ekkel** (`dedupe pair`, minden áldozat
  teljes tartalma az `ops.dedupe_archive`-ban maradt): 39 pár azonos
  forrás-rekorddal, 12 date_only helyőrző a pontos párja mellett, 9 további
  pár dokumentált bizonyítékkal (közös forrás-kulcs vagy azonos csapatpár
  egymást követő napokon, ellentmondó eredmény nélkül).
- [x] `reverify --from 2026-11-25 --to 2026-12-09`: 4929 meccs, 0 hiba.
- [x] Mért állapot: a 2026-11-20 utáni duplikátum-párok száma **60 → 0**
  (bármely pontossággal, 26 órás ablakban), a dec. 7–9 közötti párok is 0-ra
  csökkentek.
- [x] Kapuk: `cargo fmt --all --check` EXIT 0; `cargo clippy --workspace
  --all-targets -- -D warnings` EXIT 0; `cargo test --workspace --
  --test-threads=1` **864/864 zöld** (138 tesztbináris).
- [x] További auditált rendezés a detektorokkal: `dedupe aliases --apply`
  7 csoport (2+1 kör, azonos pillanatú ikerpár azonos eredménnyel, csapat-
  entitás merge is), `duplicates-resolve --apply` 1 helyőrző, `dedupe pair`
  32 date_only helyőrző a pontos párja mellett, `dedupe variants --apply`
  40 névvariáns-csoport. A same-day jelöltek száma 67 → 36 (a maradékok
  eredményt hordozó párok, ezek emberi döntést kérnek).
- [!] Friss `footballctl integrity` (a 60 páros merge után, a későbbi
  alias/variáns rendezés előtt): duplikált kickoff-csoport 0, duplikált
  fixture-csoport 5, feloldatlan cross-source duplikátum 168, lejárt scheduled
  eredmény nélkül 1005, lezárt eredmény nélkül 1901, azonos csapatpár azonos
  pillanatban 142, azonos napon 1002, árva provenance 0, függő review 4643,
  withheld gate 2473, failed job 3, nyitott breaker 0 → **verdict: FAIL**.
  Ezek túlnyomórészt történelmi, teljes-adatbázisos hátralékok (a teljes
  archívum), nem a mai napok; a közelmúlt ablakát a fenti eszközök rendezték.
- [!] **Gyökér-ok 3 (részben rendezve): csapatnév-variánsok külön entitást
  kapnak** (pl. Sparta Praha / Sparta Prague), ezért a helyőrző nem linkel a
  valódi sorra. Az alias/variáns merge-ek ezt a közelmúltban rendezték, de a
  review-queue 4643 elemű hátraléka és a történelmi duplikátumok maradnak.
- [!] A nyitott, elmúlt meccsek (601; ebből 436 date_only) nagy része valódi
  forrás-hiány, nem duplikátum: a dec. 1 utáni 242 helyőrző közül csak 61-nek
  van ±2 napon belül hasonló nevű exact jelöltje; a többire nincs se idő, se
  eredmény a forrásokban (nem találunk ki adatot).
- [!] Egy lezárt meccs eredmény nélkül (I League, Chanmari–Mohammedan): a
  kanonikus státusz `awarded`, a legfrissebb forrás-megfigyelés viszont
  `canceled`. A monoton státusz-merge terminálisból terminálisba nem lép vissza;
  a feloldás termékdöntés.
- [!] A futó daemon még a régi binárist futtatja: a gyökér-ok javítása csak
  a daemon újratelepítése után él (launchd-telepítés = külön döntés).

- [x] A daemon újratelepítve (`scripts/install-footballd-agent.sh`, launchctl
  bootstrap + kickstart, PID 83251): a javítás élesben fut. A daemon-logban
  közvetlenül látszanak a „forrás-rekord folytonosság: a meglévő kanonikus
  meccshez linkelve (S289)” bejegyzések valós ingestnél.
- [x] További 10 pár merge-elve, ahol mindkét sor azonos eredményt hordozott
  (azonos napi csapatpár, több bizonyítékú sor maradt). A same-day jelöltek
  száma ezzel 36 → 26; a maradék 15 párnál az eredmény eltér, 9-nél vegyes
  (emberi döntés), ezekhez nem nyúltam.
- [x] A Chanmari–Mohammedan eset megmagyarázva: a `manual-ui` emberi döntés
  állította `awarded`-re 2026-12-03-án, később a forrás `canceled`-et mond;
  a monoton merge szándékosan nem írja felül az emberi döntést. Nem hiba,
  a feloldás a felhasználói felületen lehetséges.

- [x] További 9 azonos pillanatú ikerpár merge-elve (azonos kickoff, csak az
  egyik oldalon eredmény) — a same-day jelöltek száma ezzel **67 → 20**
  (18 erős, 2 gyenge). A maradék 20 mind ütköző kezdésű vagy eredményű pár
  (főleg UEFA Youth League U19 és egy ukrán pár), ezek emberi döntést kérnek.

- [x] A maradék 20 jelölt egyenkénti átnézése több forrással: 15 pár
  ifjúsági (U19) és felnőtt meccs **különböző verseny** alatt — ezek NEM
  duplikátumok, csak a verseny-független detektor jelölte őket. 5 valódi
  duplikátum merge-elve: 2 azonos kickoff+eredménnyel verseny-entitások között
  (Bournemouth–Brighton, Colón–Tristán Suárez, Atlético Nacional–Santa Fe),
  1 ifjúsági csapat-entitás (Milano U19), 1 kezdés-egyeztetés (Dynamo Kyiv:
  manual-ui + research 11:00 UTC nyert a v1 16:00 ellenében).
- [x] Végső állapot: a detektor 16 jelöltje mind különböző versenyű pár
  (hamis pozitív), valódi duplikátum a 2026-11-20 utáni ablakban 0.
- [x] Lemez: 711 MB szabad → 13 GiB (`cargo clean` 13 GiB, Xcode DerivedData
  és a Core .build törlése után; a footballctl újraépült).

- [x] Egyenkénti ellenőrzés után a 20 jelöltből 15 ifjúsági/felnőtt hamis
  pozitív (különböző verseny), 5 valódi duplikátum merge-elve. Maradék valódi
  duplikátum a 2026-11-20 utáni ablakban: **0**.
- [x] Eredmény-pótlás: 550 nyitott elmúlt meccsből csak 12-nek volt tárolt
  eredmény-megfigyelése; ebből 8 auditáltan pótolva (`result-fill`), 1 elutasítva
  (0:0 nem írható: „a hiány maradjon hiány”), 3 ellentmondó forrás-eredmény
  miatt kihagyva. A többi 538 valódi forrás-hiány (401 date_only).
- [x] Globális `duplicates-resolve --apply`: 179 helyőrző duplikátum leállítva
  audit eventtel; ismételt dry-run: 0.

- [x] **Záró `footballctl integrity`: verdict OK — de ADATHIÁNY (exit 0).**
  duplikált kickoff-csoport 0, duplikált fixture-csoport 5 → **0**,
  feloldatlan cross-source duplikátum 168 → **0**, azonos csapatpár azonos
  pillanatban 142 → 18, azonos napon 1002 → 816, árva provenance 0, aktív ref
  összevont entitásra 0. Adathiányként marad: lejárt scheduled eredmény nélkül
  952, lezárt eredmény nélkül 1953 (történelmi archívum), függő review 4435,
  withheld gate 2547, failed job 3, nyitott breaker 0.

- [x] Történelmi duplikátum-hátralék átvizsgálása: 24 ifjúsági BL-ikerből 19
  merge-elve (5 kihagyva: eltérő ESPN esemény-azonosító, más-más eredmény),
  45 azonos versenyű azonos-napos csoport mind merge-elve (éjféli helyőrző a
  valódi kezdés mellett), 25 különböző versenyű csoport merge-elve egyező
  eredménnyel; 27 pár eredmény-ütközés miatt emberi döntésre vár.
- [x] A globális same-day detektor teljes történetre futtatva 27 perc után sem
  végzett (naponkénti lekérdezés 138 évre), ezért leállítva; ugyanez az
  osztályozás közvetlen SQL-ből készült (foldolt nevek, verseny-egyenlőség).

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

## Szelet 26: 197 azonos-napi duplikátum-merge és 87 kickoff-javítás (2026-12-09, S281-köteg)

Ez a szakasz a 2026-12-09-i nagyszabású adatváltozást rögzíti. A futás a
`football_v2_dev` DB-n történt, `actor = cli`, a köteg jelölője a note/reason
előtag: `S281:`. A bejegyzés azért ebben a fájlban van, mert a 12-09-i munka
aktív checkpointja ez; külön `2026-12-09/` mappa nem készült.

### Duplikátum-merge (197 pár)

- [x] **197 azonos-napi duplikátum** összeolvasztva: azonos csapatpár + nap +
  eredmény, a jelölt a 2026-08-01..11-30 ablakból. Idő: 11:26:43–11:34:08 UTC,
  egy actor, 197 különböző túlélő (páronként 1 túlélő + 1 áldozat).
- [x] Megoszlás a note szerint: `jleague` 90, `conf` 77, `division` 23,
  `clausura` 5, `Conference League / Qualification` 1, `Lyn–Sogndal`
  (00:00Z helyőrző sor) 1.
- [x] Minden áldozat teljes előtte-állapota az `ops.dedupe_archive`-ban van
  (197 sor, ugyanabban az időablakban, `note LIKE 'S281:%'`). Az áldozat
  `core.match` sora törlődött: ellenőrizve, `core.match`-ben **0** olyan sor van,
  amelynek id-je szerepel a köteg `duplicate_id`-jai között.
- [x] A payload kulcsai és a forrás-táblák (mind a 197 sorban mind a 9 kulcs
  megvan): `match`→`core.match`, `result`→`core.match_result`,
  `gate`→`ops.publish_gate`, `provenance`→`fact.provenance`,
  `odds_snapshot`→`fact.odds_snapshot`, `odds_quote`→`fact.odds_quote`,
  `stats`→`fact.match_stats`, `match_insight`→`fact.match_insight`,
  `source_ref`→`identity.source_entity_ref`.
- [x] Audit: `ops.audit_event` `match_dedupe_merge` **197** esemény, a detail
  `{"note": "S281: …", "duplicate_id": "<áldozat>"}`, a `subject_id` a túlélő.
  Példa: archive `01a25a57-5685-74b7-aefe-8bc70eb5edcd` (túlélő
  `01a25141-702b-700b-bd8f-43e42db7eb86`, áldozat `01a21319-2c43-740e-b5d2-ef081125f3df`).
- [x] A merge a gyerek-sorokat (provenance, gate, eredmény, stat, insight, odds,
  source_ref) a túlélőre mozgatja; az összevont pároknál a kickoff-ot a következő
  pont javította.

### Kickoff-javítás (87 esemény a kampányablakban)

- [x] A merge-ek után 86 soron a helyőrző idő maradt (a merge a rosszabb
  pontosságú kickoffot tartotta meg), ezért `footballctl kickoff-select` futott
  `reason LIKE 'S281:%'` indoklással. Ebből **82** a `date_only` (12:00Z)
  helyőrző eset, **4** az `exact` helyőrző eset.
- [x] A 87. javítás a kampányablakon belüli kézi eset: Zrinjski–Borac
  (11:06:11, `S275`: 16:00Z → 19:30Z), ezt a „S275 kiegészítés” szakasz
  részletezi.
- [x] Két további kickoff-esemény 12:29:03-kor, `S266:` indoklással, a kötegen
  kívül van (a mai összes `kickoff_selection` 89).
- [x] Minden esemény detail-je visszaállítható: `old_kickoff_at`,
  `new_kickoff_at`, `old_precision`, `new_precision`,
  `winner_observation_id`, `policy = manual-kickoff-1.0`. Példa: 2026-08-06
  12:00Z → 17:00Z, `date_only` → `exact`.

### Visszaállítási út

- **Merge**: nincs CLI undo. Páronként, egy tranzakcióban:
  1. az áldozat sora visszaírva a payloadból
     (`jsonb_populate_record(NULL::core.match, payload->'match')`), majd
  2. a gyerek-sorok visszaírva a fenti kulcs→tábla megfeleltetés szerint
     (a `payload->'…'` tömbök elemei), végül
  3. a merge által a **túlélőre másolt** gyerek-sorok törlése (a
     `merge_duplicate` logikája:
     `rust/crates/storage/src/repositories/dedupe.rs`, ~878–1100. sor), hogy ne
     maradjon duplikált provenance/eredmény.
  Új `ops.audit_event` (`match_dedupe_merge` visszafordítás) kötelező hozzá.
- **Kickoff**: `UPDATE core.match SET kickoff_at = detail->>'old_kickoff_at',
  kickoff_precision = detail->>'old_precision' WHERE id = subject_id`, majd új
  `kickoff_selection` audit-esemény a visszaállítás indokával. A
  `kickoff-select` nem állítja vissza a régi értéket, mert mindig egy megfigyelést
  választ ki.
- **Kockázat**: a 197 áldozat visszaírása a túlélő gyerek-sorainak kézi
  tisztítását igényli; a sorrend (áldozat vissza, túlélőről a másolat törlése)
  nem cserélhető fel, különben a provenance/eredmény duplikálódik.

### Nem ellenőrzött

- Az app napi listáit nem néztem meg a merge-ek után (nincs UI-ellenőrzés),
  és az ingest következő futása nem futott le, így azt sem láttam, hogy a
  törölt áldozatok helyett a túlélő jelenik meg minden listában.
- A 197 pár egyedi tartalmi helyességét nem ellenőriztem pártonként; a köteg
  feltétele (azonos csapatpár + nap + eredmény) és a 0 visszamaradt áldozat-sor
  az igazolt rész.

### 2026-12-09: 8 azonos-napi duplikátum (Serie A, Eerste Divisie, NIFL, Challenge League)

A felhasználó „5 duplikált fixture-csoportot” nevezett meg ezekben a
versenyekben. A mérés **8 csoportot** adott ugyanebben a körben (Serie A ×3,
Eerste Divisie ×1, NIFL Premiership ×1, Challenge League ×3), és mind a 8
valódi duplikátum volt, ezért mind a 8 lezárva.

Bizonyíték pártonként: a `research` forrás (`9e6c3677…`) pontos, `exact`
kezdést ad (pl. 18:15Z), a `v1-import` forrás (`01a1e9cc…`) helyőrző időt
(00:00 helyi = 22:00Z előző nap, vagy 12:00Z `date_only`), eredmény mindkét
oldalon azonos, insight/stat csak a research soron. Túlélő = research sor.

| verseny | nap (helyi) | pár | túlélő | áldozat |
|---|---|---|---|---|
| Serie A | 08-18 | Internacional–Remo | `01a212d7…` | `01a24591…` |
| Serie A | 09-08 | Vitoria–Gremio | `01a2125b…` | `01a24592-01c8…` |
| Serie A | 09-15 | Bahia–Remo | `01a21237…` | `01a24592-0377…` |
| Eerste Divisie | 08-07 | Vitesse–Waalwijk | `01a21317-6a3f…` | `01a24577…` |
| NIFL Premiership | 08-07 | Cliftonville–Crusaders | `01a21317-8ea4…` | `01a2501a…` |
| Challenge League | 08-07 | Aarau–Stade Nyonnais | `01a21317-6846…` | `01a245af-9ac7…` |
| Challenge League | 08-07 | Etoile Carouge–Xamax | `01a21317-6877…` | `01a245af-9af0…` |
| Challenge League | 08-07 | Wil–Winterthur | `01a21317-6810…` | `01a245af-9ab2…` |

- [x] Merge: `footballctl dedupe pair` × 8, note
  `2026-12-09: azonos-napi duplikátum; a v1-import helyőrző időpontú sora az
  áldozat, a football-data pontos idejű sora a túlélő.`
  Audit-id: `01a25aad-5482…`, `-5525…`, `-55c5…`, `-566c…`, `-571d…`,
  `-57b9…`, `-5856…`, `-58f8…`.
- [x] Ellenőrzés: áldozat-sor `core.match`-ben **0**; `ops.dedupe_archive` **8**
  új sor (8 különböző áldozat), `match_dedupe_merge` audit **8**; a túlélők
  kickoffja változatlan (`exact`), provenance összevonva (5+10=15, illetve
  5+50=55), eredmény 1, insight 1, aktív ref 2, gate 1; maradék csoport a négy
  versenyben **0**; árva provenance **0**, törölt meccsre mutató aktív ref a
  kötegből **0**.
- [x] Visszaállítás: ugyanaz, mint a Szelet 26 merge-nél (`ops.dedupe_archive`
  payload + `ops.audit_event`); kickoff-visszaállítás nem kell, mert a túlélő
  ideje nem változott.
- [!] Miért nem látta eddig a napi integritás: a `duplicate_fixture_groups`
  **UTC-nap** szerint csoportosít, a v1 helyőrző sor viszont 00:00 helyi idő =
  22:00Z előző nap, ezért más UTC-napra esett, mint a valódi sor.
- [!] A mai integritás-riport szerint **5** további hard-fail csoport maradt
  (nem ezekben a versenyekben): I Liga ×4 (Pogoń Grodzisk Mazowiecki négy
  meccse) + Second Division (Al Mesaimeer–Umm Salal). Ezek javítása külön
  döntés.
- [!] Őrült, de nem a szeletből való: **11** aktív forrás-ref mutat nem létező
  meccsre (soccerway ×10, espn ×1, `01a1fb…`/`01a20d…` id-k). Ez a merge-ek
  előtt is fennállt, a mai köteg nem érintette.

### Nem ellenőrzött (duplikátum-kör)

- Az app napi listáit nem néztem meg a 8 merge után; azt sem ellenőriztem, hogy
  a törölt áldozatok helyett a túlélő jelenik-e meg a felületen.

### 2026-12-09: UEFA klubversenyek prioritása a DB-ben (BL 5, EL 8, UECL 9)

A szótár-javítás (`competitions.rs` ENTRIES) megvolt, de a DB-ben a régi
forrás-érték maradt, mert a futó daemon a régi binárison írja a prioritást.

- [x] `core.competition.priority`: Champions League **30 → 5**, Europa League
  **60 → 8**. Conference League már **9** volt, nem kellett írni.
- [x] Audit: 2 `competition_priority_revision` esemény (subject: a verseny
  entitása), detail: `competition`, `old_priority`, `new_priority`, `matches`
  (7814 / 12036), `reason`, `evidence` (a szótár ENTRIES sora).
- [x] Ellenőrzés olvasással: CL 5 (tier 0), EL 8 (tier 1), UECL 9 (tier 1).
- [x] Visszaállítás: `UPDATE core.competition SET priority = <old>` a régi
  értékkel (30 / 60), új `competition_priority_revision` audit mellett.
- [!] A futó daemon a régi binárison fut, ezért a következő ingest a forrás
  prioritását (30/60) visszaírhatja. Tartós javításhoz újra kell telepíteni a
  daemont (`scripts/install-footballd-agent.sh`), és ez külön jóváhagyás kell.
- Nem ellenőrzött: az app/API lista válasza token nélkül nem kérdezhető le,
  ezért a felületet nem láttam.

### 2026-12-09: RJ1 reject-sorok szétválasztása (safe / doubtful)

Az RJ1 döntés szövege („a jelölt a(z) <cc> ország versenyeiben szerepel”) akkor
biztonságos, ha a javasolt név és a jelölt neve **ugyanaz a klub**. Ha a név
város- vagy klubszóban tér el (Bay FC vs Tampa Bay Sun FC, Lok Leipzig vs Lok
Stendal), a reject nem bizonyított.

- [x] 172 RJ1 sor; 171 sorhoz van jelölt entitás (1 sor már `approved`:
  Birmingham City U21, nem érintett).
- [x] Szabály: normalizált név (ékezet, klubtípus-szavak, évszám, zárójeles
  ország/év jelölő nélkül) azonos → **safe**; ha plusz szó van, akkor safe csak
  akkor, ha a közös alapnév az országban egyetlen senior klubra illik; eltérő
  szó → **doubtful**. Kézi felülbírálat a klubtípus-rövidítésekre (ASD, FKS,
  MSK, RC, City, BG, Hapoel, Neon, Sportivo).
- [x] Eredmény: **142 safe** (maradt `rejected`, nem írtam rájuk) és
  **29 doubtful**. Példa doubtfulra: Lok Leipzig/Stendal, Bay FC/Tampa Bay Sun,
  Gimnasia Concepción/Chivilcoy, San Martín Formosa/Tucumán, Mumbai FC/Mumbai
  City, Sarpsborg FK/Sparta Sarpsborg, Rio Branco állami jelölők, Häcken II.
- [x] A 29 doubtfulból **27 visszanyitva** `pending`-re (`review_reopen` audit,
  detail: `code=RJ1`, `proposed_name`, `candidate_name`, `difference`).
- [x] **A 2 blokkolt doubtful sor megoldva** (2026-12-09): a délutáni
daemon két azonos kulcsú pending ikersort nyitott (`Bengaluru United FC`
  `01a25aad-9a1f-…`, `San José`  `01a25abc-e58f-…`). Az ikersorok teljes
  sora `review_superseded` auditba került (`deleted_row`), majd törölve lettek;
  a két ismert sor (`01a25982-359b-…`, `01a24b16-5456-…`) `review_reopen`-nal
  `pending` lett, a döntés-irány pedig `review_decision_revision`-nal: Bengaluru
  → **link** a létező `Bengaluru United` (IN) entitáshoz, San José →
  **approve-create**. Ellenőrzés: mind a 29 doubtful sor `pending`, 0 hiányzó sor.
  Visszaállás: az ikersorok visszaszúrása a `review_superseded.deleted_row`
  JSON-ből, a két sor visszaállítása `rejected`-re új audit mellett.

### 2026-12-09: RJ2/RJ3/RJ4 névkülönbség-vizsgálat

Ugyanaz a szabály, mint az RJ1-nél (klubtípus-szó/évszám nélkül azonos név →
safe; város- vagy klubszó-eltérés → doubtful).

- [x] 196 RJ2/RJ3/RJ4 sor: **113 safe**, **83 doubtful** (66 csapat, 17 bíró).
- [x] A 66 kétes csapatsorból **15 újranyitva** `pending`-re (`review_reopen`
  audit, detail: `code`, `proposed_name`, `candidate_name`, `difference`):
  pl. `St. Patrick's Athletic` / `… U19`, `New Zealand` / `New Zealand U17`,
  `Ireland (W)` / `Northern Ireland (W)`, `Medina United FC` / `United FC`,
  `Shanghai Port FC` / `Port FC`, `AS Bamako` / `AS Réal Bamako`,
  `Shabab Al Ahli` / `Al Ahli`, `Real Murcia Imperial` / `Real Murcia`,
  `Cultural Leonesa II` / `Cultural Leonesa`.
- [x] 1 sor (`New Zealand`) pending ikersora miatt blokkolt volt: az ikersor
  `review_superseded` audittal (teljes sor JSON) törölve, a régi sor nyílt meg.
- [x] A többi 51 csapatsor safe (klubtípus-előtag: PFK/MFK/OKS/MKS/SV/US,
  város-utótag: Pula, Berlin, Varna, Maputo, vagy szórend-csere).
- [!] **17 bíró-sor** (`Alan Dale` / `A Dale`, `Andrew Kitchen` / `R Madley`,
  …) nem tartozik a város/klubszó szabályhoz; külön döntés kell (egyesek
  ugyanaz a személy kezdőbetűvel, mások más bíró). Érintetlenül `rejected`.
- [x] Ellenőrzés: a 196 sorból 167 `rejected`, 15 `pending` (a visszanyitottak),
  14 korábban `approved`.
- [x] Visszaállítás: a 15 sor visszaállítása `rejected`-re új `review_reopen`
  audit mellett; az ikersor a `review_superseded.deleted_row`-ból visszaszúrható.

### 2026-12-09: RJ1 kétes sorok döntése (29 sor)

Döntés soronként (bizonyíték: meglévő entitások, város/klubszó):

- [x] **16 approve-create** (különböző klub): 1. FC Lok Leipzig, Bay FC (W),
  FC VSS Košice, Mumbai FC, Häcken II (női), RKSV Nuenen II (W), Roi Et United FC,
  San José, San Martín de Formosa, Sarpsborg FK (×2), South Carolina State,
  Texas A&M, Udon United, Unión Mar del Plata, Gimnasia y Esgrima de Concepcion.
- [x] **5 link** (meglévő entitás): Bengaluru United FC → Bengaluru United;
  Coton Sport Ouidah → Coton Sport (BJ); Gokulam Kerala FC → Gokulam FC;
  Juventud Unida Univ. → Juventud Unida Universitario; Santa Cruz RN → Santa Cruz de Natal.
- [x] **6 sor döntve**: Coton Sport Ouidah (link), Häcken II (női) (approve-create),
  RKSV Nuenen II (W) (approve-create), St Helens (link), São Raimundo (link),
  Zielona Góra (link) — bizonyíték: csak egy klub létezik az adott városban/országban.
- [!] **4 bizonytalan, pending maradt**: Fort Wayne (×2), Nuova Igea Virtus,
  Universidad San Carlos.
- [x] **4 sor a klub már létezett entitásként → link/merge**: Bengaluru United FC
  (már korábban linkelve), Roi Et United FC (új entitás merge-elve a meglévő
  Roi Et United-ba), San Martín de Formosa (merge-elve San Martín Formosa-ba),
  St. Thomas (FL) (linkelve a meglévő St. Thomas men's entitásra).
  Az Roi Et és San Martín merge `--via-alias` audit mellett, `ops.entity_merge_archive`.
- [x] Ellenőrzés: 21 `approved`, 8 `pending`; 16 `identity_approve_create`-szerű
  új entitás + 5 link audit.
- [x] Visszaállítás: az `approved` sorok visszaállítása `pending`-re új audit
  mellett; az új entitások az `ops.entity_merge_archive`-ból / entity táblából
  nyomon követhetők.
- [x] Visszaállítás: a 27 sor visszaállítása `rejected`-re ugyanazzal a
  döntéssel (`S266` note), új `review_reopen` audit mellett.

### 2026-12-09: Al Ain (Uae) kontextus-bizonyíték

- [x] A review-sor (`01a24f33-5674…`) **nem pending**: 13:13:52-kor `approved`
  lett, kontextusa `country_code = AE`, a forrásrekord a létező `Al-Ain` (AE)
  entitáshoz kapcsolódik.
- [x] A megfigyelés (openfoot `b1d05214`, `team_al_ain_uae_asia`,
  `01a24f32-ecec…`, 2026-12-07) saját payloadjában a `country_code` **üres**,
  ezért az ország bizonyítéka más rekordokból jön: ugyanazon forrás
  `team_al_ain_unit` megfigyelései (AE), a v1-import `v1t-26155` (AE), az
  openfoot `ls_uae1` (UAE Pro League) meccskulcsok, valamint a cél-entitás
  `Al-Ain` (AE): 4 aktív ref, 523 meccs UAE versenyekben.
- [x] Az új `review_context_evidence` audit-esemény rögzíti a fenti
  bizonyítéklistát (13:29:58).
- [!] `approve-create` **nem** futott: új `Al Ain (Uae)` entitás duplikálná a
  létező `Al-Ain` (AE)-t (0 ilyen nevű entitás van most).

### 2026-12-09: RJ1 doubtful sorok → approve-create irány

A 29 doubtful RJ1 sor átvizsgálása után a döntés-irány megváltozott ott, ahol a
név bizonyíthatóan más klubra utal.

- [x] **19 sor** új döntés-iránya `approve-create` (`review_decision_revision`
  audit: `old_decision=reject`, `new_decision=approve-create`, `code=RJ1`,
  `proposed_name`, `candidate_name`, `evidence`). Ebből 18 `pending`,
  1 (`San José`, `01a24b16-…`) `rejected` maradt, mert van `pending` ikersora
  (`uq_review_pending`); a döntés auditja ettől függetlenül rögzítve.
- [x] Bizonyíték típusa: más város/állam a névben (Leipzig/Stendal,
  Concepción/Chivilcoy, Santa Cruz RN/Santa Cruz), más klubszó
  (Mumbai FC/Mumbai City, Sarpsborg FK/Sparta Sarpsborg, Unión/Kimberley),
  klub vs egyetem (Fort Wayne/Purdue Fort Wayne, South Carolina State/South
  Carolina, Texas A&M/East Texas A&M), régi/új klub (FC VSS Košice/FC Košice,
  Nuova Igea Virtus/Igea Virtus).
- [!] **4 sor**: a javasolt klub már létezik entitásként, ezért ezekre nem
  `approve-create` kell, hanem kapcsolás: `Bengaluru United FC` → `Bengaluru
  United` (IN, 6 meccs), `Roi Et United FC` → `Roi Et United` (TH, 54),
  `San Martín de Formosa` → `San Martín Formosa` (AR, 21), `St. Thomas (FL)` →
  `St. Thomas` (US, 19).
- [!] **6 sor** maradt nyitott (nem bizonyítható más klub): `Coton Sport Ouidah`
  (a jelölt is BJ), `Häcken II (női)`, `RKSV Nuenen II (W)` (tartalékcsapat),
  `São Raimundo`, `Zielona Góra` (valószínűleg ugyanaz a klub), `St Helens`
  (a forrás-versenyek rögbi ligák).
- [x] Entitás ebben a lépésben **nem** készült; a létrehozás a következő
  végrehajtási lépés.
- [x] Visszaállítás: a 19 sor visszaállítása `reject`-re új
  `review_decision_revision` audittal (old/new fordítva).

### 2026-12-10: RJ1 maradék sorok külső bizonyítékkal (7 sor)

Minden döntéshez külső forrás (klubtörténet, székhely, bajnokság), nem csak a
DB-ben látható név. Mind a 7 sor döntve, 0 nyitva.

- [x] **Fort Wayne (×2, US)** → `approve-create`, új entitás
  `01a25ede-624a-75b2-a070-6f748c23591b` (`Fort Wayne`, US): a Fort Wayne FC
  2019-ben alakult,
  2021–2025 USL League Two, 2026-tól USL League One (fortwaynefc.com,
  Wikipedia). Nem azonos a Purdue Fort Wayne egyetemi csapattal (a jelölt).
  A két sor ugyanarra az entitásra került (a második `approve-create` újra
  használta a meglévőt).
- [x] **Nuova Igea Virtus (IT)** → `link` a meglévő `Igea Virtus`
  (`01a1f398-e53e…`): ugyanaz a klub (Barcellona Pozzo di Gotto, 1946),
  2022-ben vette fel az „ASD Nuova Igea Virtus” nevet (nuovaigeavirtus.it,
  Wikipedia).
- [x] **São Raimundo RR (BR)** → `approve-create`, új entitás
  `01a25ede-6429-739c…` (`São Raimundo RR`, BR): São Raimundo EC, Boa Vista,
  Roraima, 1963.01.02. Külön klub a São Raimundo AM-tól (Manaus, 1918).
- [x] **Zielona Góra II (PL)** → `approve-create`, új entitás
  `01a25ede-650b-731e…` (`Zielona Góra II`, PL): a Lechia Zielona Góra II
  tartalékcsapata (IV liga lubuska / III liga). Külön csapat a Lechia
  Zielona Góra-tól; ilyen nevű entitás nem volt.
- [x] **St Helens (GB) HELYESBÍTVE** → nem St Helens Town, hanem
  **FC St. Helens** (`01a21300-4304…`). A `v1t-14718` forrásrekord FA Kupa-
  eredményei pontosan az FC St Helens meccsei (Emley 0-1 idegenben 2024.08.04;
  Glossop North End 1-1 és 3-1, Atherton Laburnum Rovers 0-2 2025-ben).
  A St Helens Town 2022-ben a Liverpool County Premierbe esett, nem volt FA
  Kupában. A korábbi jegyzet („nincs külön St Helens FC”) téves volt: az FC
  St Helens 2014-ben alakult. Változás: `identity.source_entity_ref`
  `v1t-14718` entity_id átírva, `identity_ref_relink` audit (old/new,
  bizonyíték-URL-ek), a review-sor jegyzete javítva. A döntés `approved` marad.
- [x] **Universidad San Carlos** → `approve-create`, új entitás
  `01a25ee0-393f-74db…` (`Universidad San Carlos`, GT), a kontextus javítása
  után. Bizonyíték a forrás-versenyből és -meccsekből: a `v1t-24990` 20 meccse
  a 2017-es guatemalai Primera División (2. osztály) Apertura, Grupo B
  idénye; mind a 10 ellenfél guatemalai klub (Mictlán, Aurora, Mixco, Carchá,
  Sansaré, Comunicaciones II, Sacachispas, Quiriguá, Chiantla, Jocotán).
  A v1 verseny-bucket (`tournaments.id=122`, „Liga Profesional Argentina”)
  kevert gyűjtő (54 AR, 15 GT, 10 CU, 8 NI csapat), ezért az „AR” címke nem
  bizonyíték. Meccs-egyezés: a v1 2017-09-16-i `1-0 Jocotán` eredménye pontosan
  a DCA 2017-09-16-i tudósítása („Universidad de San Carlos superó a Jocotán
  1-0 en el Revolución”), a 2017-11-13-i liguilla-párosítás (Chiantla–USAC)
  szintén egyezik. A valódi klub az Universidad de San Carlos (USAC),
  Guatemalaváros. Nem a costa rica-i AD San Carlos (Ciudad Quesada, 1965),
  ezért nem link. A `CR → GT` kontextus-javítás `review_context_evidence`
  auditban (old/new, bizonyíték); ezután futott az `identity_approve_create`.
  A döntés-jegyzet és egy második `review_context_evidence` audit a
  verseny-bizonyítékot is rögzíti.
- [x] Ellenőrzés (2026-12-10 08:35): mind a 4 sor `approved`, 0 `pending`
  ebből a körből; az új entitás országa GT; a `v1t-24990` ref az új entitásra
  mutat; a review-sor audit-lánca: `identity_reject` (korábbi) →
  `review_reopen` → `review_decision_revision` → `review_context_evidence` →
  `identity_approve_create`.
- [x] Visszaállítás: a 4 új entitás törlése / a 2 link (Nuova Igea Virtus,
  St Helens) visszaállítása `review_reopen` + `review_decision_revision`
  audittal; a St Helens ref
  visszaírása a `identity_ref_relink` audit `old_entity_id`-jével, új audit
  mellett; az Universidad San Carlos sor kontextusának visszaírása CR-re a
  `review_context_evidence` audit `old_value`-jével, új audit mellett.

### 2026-12-10: 11 árva aktív match-forrás-ref lezárása

11 `identity.source_entity_ref` sor (`entity_kind='match'`, `status='active'`)
olyan meccs-azonosítóra mutatott, amely nem létezik a `core.match`-ben:
soccerway 10, research/ESPN 1. Ellenőrzés: `not exists (select 1 from core.match …)`
→ 11 sor, forrásonként 10 + 1.

Honnan maradtak:

- [x] **8 soccerway ref** (2026-11-21 01:01-es ingest): algériai Ligue 1
  „1. divízió” (DZ) hamis, `postponed`, `date_only` fixture-ökre mutattak.
  A meccseket ugyanaznap 15:06-kor törölte a `dedupe` (S78: „research hamis
  fixture, a valós forduló 25/11–01/12”), a teljes meccs-sor az
  `ops.dedupe_archive.payload`-ban van. A ref-sorok aktívak maradtak.
- [x] **2 soccerway ref** (2026-11-21 09:42, S68c): a meccs-sor téves
  csapatokkal (senior a U17 helyett) készült, ezért törölve; a helyes U17
  fixture megmaradt (`Serbia U17–Honduras U17` 13:30+01,
  `Tanzania U17–Costa Rica U17` 14:00+01). A két ref a törölt id-n maradt.
  A megfigyelések kickoffja (12:30Z, 13:00Z) és versenye („U17-es VB”)
  pontosan a megmaradt meccsekre illik.
- [x] **1 research/ESPN ref** (2026-11-24 15:25): `espn:401928183`, törölt
  (`canceled`) U-21 barátságos meccs két `TBD` placeholdercsapattal
  (2026-10-03). Kanonikus meccs nem készült, és nincs `dedupe_archive` sor sem.

Döntés és végrehajtás (egy tranzakció, 11 audit-esemény):

- [x] **2 relink**: a két S68c-es soccerway ref a megmaradt U17 meccsre került
  (`match_ref_relink` audit: `old_entity_id`, `new_entity_id`, `old_row`,
  bizonyíték). Ellenőrzés: mindkét célmeccs létezik, a ref `active`.
- [x] **9 lezárás**: 8 hamis algériai fixture + 1 canceled TBD meccs refje
  `rejected` lett (`match_ref_close` audit: `missing_match_id`, `old_status`,
  `new_status`, teljes `old_row`, ok).
- [x] **Ellenőrzés**: `entity_kind='match' and status='active' and nincs
  core.match` → **0**; a 9 lezárt sorból 9 `rejected`, 0 `active`;
  audit: `match_ref_relink` 2, `match_ref_close` 9.
- [x] **Visszaállítás**: a 2 relink visszaírása a `match_ref_relink` audit
  `old_entity_id`-jével, új audit mellett; a 9 lezárás visszaállítása
  `status='active'`-ra a `match_ref_close` audit `old_row`-jából, új audit
  mellett. A 8 törölt (hamis) meccs sora az `ops.dedupe_archive.payload`-ból
  szúrható vissza, ha valaha kellene.
- [!] Nem ellenőriztem: a jövőbeli ingest viselkedését arra az esetre, ha a
  forrás újra küldi ugyanezeket a rekordokat. A `rejected` ref a
  `(source_id, entity_kind, source_entity_id)` egyedi kulcs miatt bent marad,
  ezért a sor újra nem nyílik meg automatikusan.

### 2026-12-10: Universidad San Carlos — reviewed alias

- [x] Új reviewed alias a `Universidad San Carlos` (GT) entitáson:
  `Universidad de San Carlos` (`identity.alias` id `30925d45-c12a…`,
  `lang=und`, `country_code=GT`, `gender=male`, `age_group=senior`,
  `branch=senior`, `status=reviewed`, `method=manual_review`).
- [x] Ok: a források a pontos nevet használják (DCA 2017: „Universidad de San
  Carlos”); a kanonikus név a rövidített forrás-alak. Így a későbbi források
  pontos néven is illeszkednek.
- [x] Audit: `identity_alias_add` (teljes sor + ok + bizonyíték).
- [x] Ellenőrzés: az alias foldja `universidaddesancarlos`, a kanonikusé
  `universidadsancarlos` — külön kulcs; nincs más entitás ugyanezzel a folddal.
- [x] Visszaállítás: `DELETE FROM identity.alias WHERE id='30925d45-c12a…'`
  új audit mellett (a sor az `identity_alias_add` audit `row` mezőjében megvan).

### 2026-12-10: cargo test -p football-ingest (korábban nyitott ellenőrzés)

- [x] `cargo test -p football-ingest -- --test-threads=1` → **EXIT=0**:
  230 teszt, 0 failed, 0 ignored (33 teszt-bináris + doc-tests).
- [x] Lemezállapot a futás előtt: 10 Gi szabad, „No space left on device” nem
  jelentkezett.
- [x] Megjegyzés: a `--test-threads=1` a storage/identity advisory lock miatt
  kell; a futás háttérben, naplóval történt (`/tmp/ingest_test.log`).

### 2026-12-10: nem létező entitásra mutató aktív refek (team/player/referee/competition)

- [x] Ellenőrzés: `entity_kind in ('team','player','referee','competition') and
  status='active' and not exists (core.entity)` → **1 találat** (research,
  `espn:132938`), 0 player/referee/competition.
- [x] Ok: a ref `entity_id`-ja a **review-sor azonosítója** volt
  (`01a1fb68-d4f4-71d3-…`), nem entitás. Ugyanezt a review-sort 2026-11-21
  12:06-kor `identity_approve_create` hagyta jóvá, és létrehozta az
  `01a1fdc9-36e5-746a-b041-95196715247d` (`RFC Liege`, BE) entitást. A régi
  id-hoz nem tartozott entitás, és nincs merge-archív bejegyzés sem.
- [x] **Javítás relinkkel**: a ref az `RFC Liege` (BE) entitásra mutat;
  audit `identity_ref_relink` (old/new id, old_row, ok, bizonyíték).
- [x] Ellenőrzés: a négy típusra a nem létező entitásra mutató aktív ref → **0**;
  a ref `active`, a cél `RFC Liege`.
- [x] Visszaállítás: az `entity_id` visszaírása a `identity_ref_relink` audit
  `old_entity_id`-jével, új audit mellett.

### 2026-12-10: tiszta név-változat párok reviewed aliasként (S287)

- [x] Felmérés (újraépítve, mert a korábbi lekérdezés nem maradt meg): csapat
  review-sorok (approved + pending), ahol a forrásnév zárójeles ország/jelölő
  levágása után foldolva egyezik a klub nevével. Jelölős (U17/W/női/Res./II/old)
  és évszámos zárójeles párok kizárva → **112 pár** (84 döntött + 28 nyitott).
- [x] Biztonsági szűrők: ország egyezés (XX = ismeretlen, GB-alrégió = GB);
  női cél férfi névrokonnal (Leverkusen, Hong Kong) és évszámos defunct zárójel
  (RFC Seraing 1904-1996, Rotor Volgograd 1929-2005) **nem** kapott aliast.
- [x] Apply: **93 új** reviewed alias (`lang='und'`, ország a kanonikus ISO2,
  XX → NULL, GB-WLS → GB; gender/age_group/branch a csapatról), 15 párnak már
  volt aliase. Audit: 93 `identity_alias_add` sor,
  `detail.batch='alias-backfill-2026-12-10'`, `reviewed_by` ugyanez.
- [x] Ellenőrzés: a 112 páros felmérésben **109 fedett, 3 alias nélkül**
  (Leverkusen, RFC Seraing (1904-1996), Rotor Volgograd (1929-2005)).
  Összevont entitásra mutató új alias: 0; egy entitáson belüli duplikált fold: 0.
- [x] Visszaállítás: `DELETE FROM identity.alias WHERE
  reviewed_by='alias-backfill-2026-12-10' AND status='reviewed';` + `identity_alias_remove`
  audit sorok ugyanazzal a batch-jelöléssel.
- [!] Nem ellenőrzött: valódi ingest-tel nem futtattam újra a neveket, csak a
  linker alias-lekérdezését mímeltem SQL-lel (1 entitás találat).

### 2026-12-10: rossz team-refek javítási terve (S288)

- [x] Besorolás (dry-run, olvasás): **647** téves hivatkozás (mind `soccerway`)
  + **251** metaadat-hiba (főleg `research`). A téves hivatkozás bontása:
  A 285 / B 229 (1 jelölt) → relink; C 10 + E 11 (több jelölt) → kézi;
  D 79 (magyar név, senior alias + markerszám) → relink; F 33 (nincs cél) →
  kézi, alias vagy lezárás.
- [x] Terv lefektetve: `docs/superpowers/plans/2026-12-10-team-ref-repair.md`
  (szabályok, idempotencia, audit-nevek, visszaállítás, nyitott kérdések).
- [!] Végrehajtás **nem** indult; adat nem változott. A tervhez tartozó script
  még nem készült el.

### 2026-12-10: merge-őr, auditált ref-lezárás, új integritás-mutató (S289)

- [x] `dedupe::merge_duplicate`: új őr `survivor == duplicate` → hiba
  (`… survivor = duplicate`), tranzakció előtt; nincs írás.
- [x] Új `dedupe::close_match_refs(tx, match_id, reason)`: az aktív match-refek
  `rejected`-re zárása, refenként `match_ref_close` audit
  (`subject_kind='source_entity_ref'`, detail: match_id, source_id,
  source_entity_id, reason). A `merge_duplicate` a törlés előtt hívja.
- [x] Új integritás-mutató `active_match_refs_without_match`
  (`kind='match'`, `status='active'`, nincs `core.match`); része a
  `has_hard_failures()`-nek, megjelenik a CLI-ben és az API `OpsIntegrity`-ben.
- [x] Tesztek: `merge_duplicate_rejects_identical_survivor_and_duplicate`,
  `close_match_refs_rejects_active_refs_and_writes_audit`,
  `orphan_match_ref_is_hard_failure_until_closed`.
- [x] FUTOTT: `cargo test -p football-storage --test dedupe_merge --test integrity
  -- --test-threads=1` → **13 passed, 0 failed** (9 + 4);
  `cargo clippy -p football-storage -p football-api -p footballctl --all-targets
  -- -D warnings` → EXIT=0; `cargo fmt --all --check` → EXIT=0;
  `./scripts/db-check.sh` → OK (dev 66 tábla, teszt 0 üzleti sor).
- [!] A munkakönyvtárban más, nem ehhez a szelethez tartozó módosítások is
  vannak (apps/*, identity, ingest); ezekhez nem nyúltam tartalmilag.
  A `cargo fmt --all` a teljes workspace-t formázta.
- [x] Visszaállítás: a három fájl érintett hunkjainak visszavétele
  (`dedupe.rs`, `integrity.rs`, a két tesztfájl, `main.rs`, `ops.rs`).

### 2026-12-10: fail-closed lezárt match-refre az ingestben (S290)

- [x] `canonicalize`: a fixture feldolgozása előtt megnézi a
  `(source_id,'match',source_match_id)` refet. Ha `rejected`: a fixture
  **kimarad**, nem jön létre és nem módosul meccs, a ref `rejected` marad.
  Audit: `match_ref_rejected_skip` (subject: a ref, detail: source_code,
  source_entity_id, reason), naponta egyszer refenként.
- [x] A match-ref upsert `DO UPDATE` ága `WHERE source_entity_ref.status='active'`
  feltételt kapott: a lezárt (rejected) sort újraküldés nem nyitja vissza.
- [x] Teszt: `rejected_match_ref_skips_fixture_and_stays_rejected`
  (`tests/canonicalize_fixture.rs`): nincs új meccs, a meccs `round_label`
  őrszem nem változik, a ref `rejected`, az audit 1 sor két futás után.
- [x] FUTOTT: `cargo test -p football-ingest -- --test-threads=1` →
  **231 passed, 0 failed** (EXIT=0, `/tmp/ingest_failclosed.log`);
  `cargo clippy -p football-ingest --all-targets -- -D warnings` → EXIT=0;
  `cargo fmt --all --check` → EXIT=0; `./scripts/db-check.sh` → OK
  (dev 66 tábla, teszt 0 üzleti sor).
- [x] Visszaállítás: a `canonicalize.rs` két hunkjának és a tesztnek a
  visszavétele.

### 2026-12-10: rossz team-ref párok klaszter-terve (S291, csak felmérés)

- [x] Friss mérés: 647 rossz (marker-ütköző) team-ref, 84 senior célentitás,
      234 forrásnév. Ifjúsági jelölő → senior: 645 sor **130 klaszterben**
      (1–5 sor/klaszter). Egyetlen youth jelölt: 127 klaszter; két jelölt:
      3 klaszter. „Női" találat csak 2, mindkettő hamazpozitív
      (`Hà Nội FC`, `Công An Hà Nội` — a `n[oő]i` minta).
- [x] Terv beírva: `docs/superpowers/plans/2026-12-10-team-ref-repair.md`
      §10 (F1 relink 127 klaszter, F2 döntés 3 klaszter, F3 entitás-létrehozás
      csak jóváhagyással, F4 regex-javítás).
- [x] Adatváltozás **nem** történt; a dry-run és az apply külön jóváhagyást kér.

### 2026-12-10: integritás-mutató a napi kapuba (S292)

- [x] Ellenőrizve, hogy az S289 három eleme a kódban van:
      `dedupe::merge_duplicate` őr (`survivor == duplicate` → hiba,
      `dedupe.rs` ~928), `close_match_refs` (~882) hívva a
      `DELETE FROM core.match` előtt (~1153), és
      `IntegrityReport.active_match_refs_without_match` (`integrity.rs:48`,
      `has_hard_failures`-ben, `footballctl integrity`, `OpsIntegrity`).
- [x] Új: `scripts/check-foundation.sh` a `db-check.sh` után futtatja a
      mutató célzott lekérdezését (ugyanaz az SQL, mint `integrity.rs:191`).
      Ha > 0: `HIBA: N aktív match-ref nem létező meccsre mutat`, EXIT=1.
- [x] FUTOTT: `./scripts/check-foundation.sh` → **EXIT=0**, a naplóban
      `OK: aktív match-ref meccs nélkül = 0` (`/tmp/gate_s289.log`),
      `cargo test -p football-storage --test dedupe_merge --test integrity`
      → 9 + 4 passed; `./scripts/db-check.sh` → OK (dev 66 tábla,
      50 224 827 sor; teszt 0).
- [x] A predikátum pozitív ága: szintetikus árva refre a lekérdezés `1`-et ad.
- [ ] Nem futtatott: a teljes `footballctl integrity` a dev DB-n >10 perc
      (nagy táblák), ezért a kapu a célzott lekérdezést használja. A két SQL-t
      együtt kell tartani.

### 2026-12-10: lezárt match-ref védelem — kapu-futtatás (S293)

- [x] A kód ellenőrizve: `canonicalize.rs` ~392–430 a `rejected` refre
      kihagyja a fixture-t (`match_ref_rejected_skip`, napi egy audit), ~759
      az upsert `DO UPDATE` ága `WHERE source_entity_ref.status='active'`.
- [x] Teszt: `rejected_match_ref_skips_fixture_and_stays_rejected` →
      `cargo test -p football-ingest --test canonicalize_fixture` 11 passed.
- [x] `./scripts/check-foundation.sh` → **EXIT=0**: dev/teszt db-check OK,
      `OK: aktív match-ref meccs nélkül = 0`, 51 teszt-binary,
      **319 passed, 0 failed** (`/tmp/gate_s290.log`).
- [x] Teszt-DB a futtatás után újraépítve (`db-reset.sh`), `db-check.sh` OK.

### 2026-12-10: rossz team-ref dry-run (S294, csak olvasás)

- [x] Dry-run: 127 egyjelöltes klaszter, **630 ref** relinkelhető 127 youth
      entitásra; 3 kétjelöltes klaszter (Faroe Islands U19, Lithuania U19,
      Ukraine U19) 15 sorral — ezek duplikált youth entitások, nem relinkelhetők.
- [x] 7 klaszternél országkód-hiány (`XX`) az egyik oldalon; a relinket nem
      blokkolja, külön adatpótlás.
- [x] Beírva: `docs/superpowers/plans/2026-12-10-team-ref-repair.md` §10.7.
- [x] Adatváltozás nem történt (csak SELECT).

### 2026-12-10: alias-kör újraellenőrzése + Alashkert duplikátum (S295)

- [x] A 108-as alias-kör változatlan: 93 új reviewed alias, 93 `identity_alias_add`
      audit sor, batch `alias-backfill-2026-12-10`. Az apply újrafuttatása
      **nem** írt új sort (batch továbbra is 93).
- [x] Lefedettség: 112 pár → 109 fedett, 3 szándékos kivétel (Leverkusen,
      RFC Seraing (1904-1996), Rotor Volgograd (1929-2005)).
- [x] Új megállapítás: az `Alashkert` / `Alashkert FC` pár nem alias-kérdés,
      hanem **entitás-duplikátum**: két entitás, két forrás-család
      (`openfoot`+`v1-import` vs `research fm:`/`livescore:`). Alias nem oldja
      meg; merge döntés kell (survivor: `Alashkert`, 426 meccs; áldozat:
      `Alashkert FC`, 17 meccs, országkód ARM vs AM).
- [x] Adatváltozás: nincs (az apply 0 sort szúrt be).

### 2026-12-10: FOREIGN_TEAMS_DOMESTIC_COMPETITION blokkok csoportosítása (S296, csak olvasás)

- [x] Jelenleg **230** `withheld` publish-gate sor hordozza ezt a blokkolót
      (`ops.validation_finding`: 42 506 blocker sor, ez a futásonkénti összeg).
- [x] Csoportosítás (meccs): **V verseny-hozzárendelés 57** (LaLiga 2 [ES] 54,
      Primera B [CO] 3 — más ország ligájának meccsei a versenyben);
      **T csapat-ország rossz 132** (11 verseny; pl. Rabat Ajax [NL],
      Zejtun Corinthians [BR], Penn [GB], Kiyovu Sports [GB]);
      **L valódi cross-border 40** (1. Liga Classic CH: LI klubok 16,
      Premier League SG: JP/MY 9, USL: CA tartalékcsapatok 16) — ezeknél az
      adat helyes, a szabály túl szigorú.
- [x] Javítás nem történt (csak SELECT-ek).

### 2026-12-10: játékvezető-review csoportosítás (S297, csak olvasás)

- [x] 2 648 `pending` referee-review sor, mind `no_exact_match`, mind a
      2 648 név egyedi (fold után is). Forrás: research 2 644, footballdata 4.
- [x] Ország: csak 4 sornál van (`GB-SCT`); a többi 2 644 `context` üres.
      A 1 195 létező referee-entitásnak **egyiknél sincs ország**.
- [x] Egyértelmű feloldás: **0 sor** — nincs egyetlen létező referee sem
      azonos (fold) névvel, és vezetéknév-egyezés sincs (0 sor).
- [x] Következmény: ezek nem „melyik entitásra mutat" esetek, hanem új
      játékvezetők. Feloldásuk entitás-létrehozás (audittal), nem alias/relink.
- [x] Javítás nem történt (csak SELECT-ek).

### 2026-12-10: „19 ref team sor nélkül” ellenőrzés (S298, csak olvasás)

- [x] A mérés helyes kulcsa a `core.team.entity_id`, nem a `core.team.id`.
      A 21 689 team sorból **17** olyan, ahol `team.id <> team.entity_id`.
- [x] `team.entity_id` szerint: **0** olyan team-entitás van, amelynek nincs
      team sora; és **0** aktív team-ref mutat ilyen entitásra.
- [x] A 16 érintett (hermes/research, `espn:*` és `fm:*`) entitás mind
      rendelkezik team sorral: `gender='female'`, `branch='women'`,
      `age_group='senior'`, országgal (AL, AU, BO, CN, CO, DO, SE, GR, LI, MW,
      GB-NIR, PE, SM, KR, TH, UY). A 16 csapat **56 meccsen** szerepel.
- [x] Javítás nem történt: nincs mit javítani. Ref lezárása kárt okozna.

### 2026-12-10: „más csapatra mutató" team-ref szabály + lista (S299, csak olvasás)

- [x] Szabály (nem hasonlóság): országkód-eltérés (ISO-2, GB-kezeléssel) **és**
      név-token diszjunkció (kisbetű, ékezet le, 2+ karakteres tokenek,
      generikus tokenek nélkül).
- [x] Mérés: 24 849 aktív team-ref review-sorral. Csak név-token: 815 sor /
      217 entitás. Csak ország: 128 sor. **Mindkettő: 395 sor, 101 entitás,
      136 pár.**
- [x] Lista: `docs/superpowers/plans/2026-12-10-different-team-refs.md`
      (136 sor, ref-id mintával, a szabály SQL-jével).
- [x] Adatváltozás nem történt.

### 2026-12-10: team-mezők javítása névjelölő alapján (S300, FUTOTT)

- [x] Hiba: a névben U17/U19/… vagy W/Women jelölő, de a `core.team` sorban
      `age_group='senior'`, illetve `gender`/`branch` nem illik hozzá.
      Dry-run: **246 team sor** (253 aktív ref), 4 változás-típus:
      162 male senior→youth, 72 female senior→youth, 11 female youth branch
      youth→women, 1 male youth senior→youth.
- [x] Apply egy tranzakcióban: 246 UPDATE + 246 `team_attribute_correction`
      audit sor (`batch='team-marker-fix-2026-12-10'`, `detail.old/new`,
      `entity_name`). Nincs találgatás: csak a név jelölőjét követi.
- [x] Ellenőrzés: maradt ellentmondás **0**; audit **246**; `age_group`:
      senior 19 959, youth 1 851 (+234); ismételt futás `0 / INSERT 0 0 /
      UPDATE 0` (idempotens); `./scripts/db-check.sh` OK.
- [x] Visszaállítás: az audit `detail.old` mezőiből batch szerint.

### 2026-12-10: G osztály — team-mezők névjelölőből, scriptelve (S301)

- [x] A javítás végleges, újrafuttatható scriptje:
      `scripts/archive/2026-12/corrections-2026-12-10-team-markers.sql`.
      Tartalmazza a dry-run szakaszt, az auditot és a visszaállítási SQL-t.
- [x] 2026-12-10-i futás (S300): **246 team sor**, 246
      `team_attribute_correction` audit sor, `batch='team-marker-fix-2026-12-10'`,
      253 aktív ref érintett.
- [x] Ismételt futás a scripttel: `javitando_team_sor = 0`, `INSERT 0 0`,
      `UPDATE 0`, maradt ellentmondás **0** → idempotens.
- [x] `./scripts/db-check.sh` → OK (dev 66 tábla, 50 285 268 sor; teszt 0).

### 2026-12-10: visszaállított meccsek jelölése az archívumban (S302, FUTOTT)

- [x] Dry-run: **4 archív sor** jelöl olyan meccset töröltnek, ami ma él:
      2 `S37c` (01a1fa06-8279…, 01a1fc04-fab1…) és 2 `S78`
      (01a1fe6d-c1de-7b68…, 01a1fe6d-c1de-7c18…).
- [x] Apply: `note` végére „[visszaállítva 2026-12-10: a meccs él, ez a sor
      csak történet]”, soronként `dedupe_archive_mark_restored` audit
      (`batch='archive-restored-2026-12-10'`, `old_note`).
- [x] Ellenőrzés: jelöletlen élő archív sor **0**; ismételt futás
      `0 / INSERT 0 0 / UPDATE 0`; `db-check.sh` OK.
- [x] Script: `scripts/archive/2026-12/corrections-2026-12-10-archive-restored.sql`.
- [ ] Külön megállapítás: további **6** archív sor (`S96` 4, `S97` 2)
      `duplicate_id`-je ma is él — ezek automatikus dedupe sorok, nem kézi
      visszaállítások. Nincs jelölve, külön döntés kell.

### 2026-12-10: kézi törlések auditjának id-pótlása (S303, FUTOTT)

- [x] Meglévő események kiegészítve `match_ids` listával: S72 (2 id),
      S78 algériai (21 id), S78 TBD (1 id). S68c: a meglévő `removed` tömb
      `match_ids` néven is elérhető (2 id).
- [x] Hiányzó események pótolva: **S73** (2 id) és **S74** (5 id),
      `match_wrong_fixture_removed`, `detail.batch`, `backfilled='2026-12-10'`.
- [x] 5 `audit_detail_backfill` sor (ki mit kapott).
- [x] Ellenőrzés: audit id-szám = archív id-szám minden batch-nél
      (S68c 2/2, S72 2/2, S73 2/2, S74 5/5, S78 22/22). Ismételt futás
      `UPDATE 0 / INSERT 0 0`. `db-check.sh` OK.
- [x] Script: `scripts/archive/2026-12/corrections-2026-12-10-audit-backfill.sql`.

### 2026-12-10: A/B relink dry-run (S304, csak olvasás)

- [x] Szabály: markeres forrásnév senior/férfi célon, egy jelölt markeres
      entitás. Ref-re összevonva (nem sorra) mérve.
- [x] Eredmény: 649 markeres sor → **161 ref**; ebből **149 relinkelhető**
      (146 A, 3 B), **12 kétjelöltes** (kézi). 129 különböző új entitás.
      89 sornál a mostani és az új entitás országa eltér.
- [x] A terv 285/229-es számai sorokra vonatkoznak; ref-re összevonva 149.
- [x] Lista: `docs/superpowers/plans/2026-12-10-ab-relink-dryrun.md`.
- [x] Adatváltozás nem történt.

### 2026-12-10: három kimaradt alias-pár döntése (S305, FUTOTT)

- [x] **Leverkusen** → `Leverkusen N`: reviewed alias, női hatókörrel
      (`gender='female'`, `branch='women'`, `country_code='DE'`), mert a
      forrás-sor női kontextusú, és a férfi alias külön hatókörben van.
      Beszúrva: 1 alias + 1 `identity_alias_add` audit
      (`batch='alias-review-2026-12-10'`).
- [x] **RFC Seraing (1904-1996)**: nincs alias, a review-sor `pending` marad
      (más korszak, az alias összemosná).
- [x] **Rotor Volgograd (1929-2005)**: nincs alias, `pending` marad (ua.).
- [x] Ismételt futás: `INSERT 0 0` — idempotens. `db-check.sh` OK.
- [x] Script: `scripts/archive/2026-12/corrections-2026-12-10-alias-three-pairs.sql`.

### 2026-12-10: női jelölő szóhatárra szűkítése (S306, kód)

- [x] `domain::identity::name_markers`: a magyar `női` jelölőt **nyers,
      ékezetes** alakban keresi. A foldolt `noi` megszűnt, mert ütközött a
      vietnámi `Nội` szóval (`Hà Nội`, `Công An Hà Nội`).
- [x] `W`/`Women`/`Womens`/`Female` változatlan (foldolva is egyedi).
- [x] Teszt bővítve: `Hà Nội FC`, `Công An Hà Nội` → nincs jelölő.
- [x] Eredmény a review-neveken: 1407 → **1405** találat; a 2 eltérés
      `Ha Noi FC` és `Cong An Ha Noi`.
- [x] Adat nem sérült: a két entitás `gender=male`, `branch=senior`, a
      review-sorok kontextusa is `male/senior`.
- [x] `cargo test -p football-domain --lib` 53 passed; `clippy -D warnings`
      domain/identity/ingest tiszta; `fmt` tiszta.
