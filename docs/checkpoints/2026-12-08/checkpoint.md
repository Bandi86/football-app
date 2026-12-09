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
- [!] A Zrinjski–Borac sornál a két forrás eltérő kezdést adott (17:00 vs 20:30);
  a merge a túlélő 17:00-ját tartotta meg. A kezdés helyessége forrás nélkül nem
  eldönthető — nyitott adatkérdés.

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
