# Checkpoint — 2026-11-29

## Induló állapot és tervezett szelet

- A stabil bázis a `docs/checkpoints/2026-11-28/checkpoint.md`, branch `main`,
  HEAD `57d65fa`, `origin/main`-től 83 committal előre. Munkaterület tiszta.
- Felhasználói kérés: (1) a szokásos adatbázis- és teljes csekk tegnapra és
  ma, (2) a felhasználó által látott 48 nyitott / 14 idő nélküli / 82
  elmaradt meccs rendezése és ellenőrzése, (3) utána folytatás a hibajavítás
  és a további oldalak funkcióival.
- A napi check a detektorral `ops.issue`-t ír (S170) — ez a megszokott,
  auditált művelet; kanonikus adatot csak a dokumentált S216 útján írtunk.

## Záró eredmény

### Reggeli csekk — mért adatok

- [x] `daily-check.sh 2026-11-28` első futás: **EXIT=0 / ZÖLD**.
  906 meccs: 764 `finished`, 60 `scheduled`, 82 `postponed`. Hiányok:
  `missing_kickoff 15`, `open_past 48`, `missing_team_logo 196`,
  `missing_competition_logo 679`, `missing_odds 558`, `withheld 1`.
  Integritás: `verdict OK — de ADATHIÁNY`, duplikátum 0, lejárt scheduled
  eredmény nélkül **62**, reverify 913 meccs / 0 hiba; 1315 hiányjel rögzítve.
- [x] `daily-check.sh 2026-11-29` első futás: **EXIT=1 / PIROS**.
  Új kemény hiba: **2 feloldatlan cross-source duplikátum**
  (`unresolved_duplicate_fixture_groups=2`), 11-28-on még 0 volt.
- [x] Teljes kapu: `cargo test --workspace -- --test-threads=1` →
  **771 passed / 0 failed / 131 csomag**, `FAILED` 0, `panic` 0;
  `cargo fmt --all --check` → 0; `cargo clippy --workspace --all-targets
  -- -D warnings` → 0; `git diff --check` → 0.
- [x] Daemon `/v1/health`: OK (127.0.0.1:49372). Tipplap: 183 linkelt mai
  esemény, markets 61 done / 0 failed / 0 pending.

### A három felhasználói kategória — read-only vizsgálat

- [x] **82 elmaradt (11-28):** mind a 82-nek van `fact.provenance` sora,
  egyiknek sincs eredménye. A `postponed` státusz forrásadat, nem kézi
  revízió (`docs/operations/postponed-audit.md`); az eredeti kezdési idő
  marad, új időpontot csak a forrás adhat. **Nem írtunk át státuszt.**
- [x] **48 nyitott (11-28):** mind `scheduled`, `exact` kezdés, 28 versenyen
  szórva (főleg alsóbb ligák, ifjúsági és női meccsek). Linkelt
  obszervációkban **0** eredmény-irányú adat — a forrás nem adott eredményt.
  AGENTS.md §6: eredményt nem találunk ki; a 48 már `ops.issue`-ként
  rögzítve, a kliens `VÁRHATÓ` / `Lejárt, nyitott` jelzéssel mutatja.
  Egy mintánál a forrás `postponed ↔ scheduled` között ingadozik
  (Biesheim–Racing Besançon), de eredményt ott sem ad.
- [x] **14–16 idő nélküli (11-28):** `kickoff_precision='date_only'`;
  a forrás maga is `00:00Z` placeholder-t küld (Liga MX `5th ranked –
  4th ranked` stb.), 7 sorhoz van obszerváció, de valódi pontos idő nincs
  köztük. A kliens `időpont egyeztetés alatt` jelenít meg (S148).
  **Nem írtunk át kezdési időt.**

### A kemény hiba javítása (S216, audited)

- [x] A két csoport a dokumentált paraguayi mintát követi: `2 de Mayo –
  Nacional` és `CD Recoleta – Luqueño`, egy `date_only` placeholder sor
  (01:00+01, `Division Profesional: Clausura`) + egy `exact` sor
  (21:00+01, `Paraguayan Primera`), mindkettő `postponed`.
- [x] `duplicates-resolve --from 2026-11-29 --to 2026-11-29` (dry-run):
  2 pár, semmit nem írt. `--apply`: **2 csoport, 2 sor `canceled`re**,
  2 `ops.audit_event` (`cli`, `duplicate_fixture_cancel`,
  `deterministic-id-rule`, `winner_id` a pontos sor). A két `exact` sor
  változatlan maradt `postponed`-ként.
- [x] Újra mérve: integritás 11-29 → `unresolved_duplicate_fixture_groups=0`,
  a verdict nem FAIL; `daily-check 2026-11-28` **EXIT=0 ZÖLD**,
  `daily-check 2026-11-29` **EXIT=0 ZÖLD**.

### S228 — a visszaaktiválódás gyökérokának tartós javítása

- [x] **Gyökérok:** a két `date_only` sort már 11-27 21:15-kor is
  `canceled`re állítottuk, de ma reggel újra `postponed` volt.
  `canonicalize.rs::merge_status` ugyanis szándékosan engedi a
  `canceled → postponed` átmenetet (S90), így a S216 sorait a következő
  ingest visszaélesztette.
- [x] **Migráció `0041_duplicate_placeholder_guard.sql`:** additív
  `core.match.duplicate_placeholder boolean NOT NULL DEFAULT false` oszlop.
  Előbb a teszt DB-re (`db-reset`: 41 migráció), zöld kapu után a dev DB-re
  (`sqlx migrate run`: `Applied 41`) — adatot nem törölt.
- [x] **Storage:** a `duplicates-resolve` a leállított sorokat megjelöli;
  a már `canceled`, de nem jelölt régi sorokat is utólag védi. Új teszt:
  `legacy_canceled_placeholder_gets_protection_flag`.
- [x] **Ingest:** `merge_status_guarded` a megjelölt sorokra minden
  forrásstátuszt befagyaszt; a sima `merge_status` és az S90 útja a többi
  meccsre változatlan. Új pure egységteszt + valódi `materialize`-alapú
  integrációs teszt (a védett sor `postponed` javítás után is `canceled`).
- [x] **Éles adat:** globális dry-run 5 sort mutatott (3 a 11-25-i paraguayi
  esetből + a mai 2), 0 aktív duplikátum. `--apply` → **5 sor megjelölve**,
  5 `ops.audit_event` (`duplicate_fixture_cancel`). A pontos `exact`
  győztes sorok érintetlenek.
- [x] **Dokumentáció:** `docs/operations/2026-11-27-data-bug-audit.md` 6. szakasz.
- [x] **Végső kapu (mért):** `check-foundation` EXIT=0 (dev 66 tábla /
  12 896 996 üzleti sor; test 66 / 0 üzleti sor) · `cargo test --workspace
  -- --test-threads=1` **774 passed / 0 failed / 131 csomag**, FAILED 0,
  panic 0 · `clippy -D warnings` 0 · `fmt --all --check` 0 ·
  `build --features obscura` 0 · `git diff --check` 0.
- [x] **Újracsekk:** `daily-check 2026-11-28` és `2026-11-29` egyaránt
  **EXIT=0 ZÖLD**; integritás 11-25…11-29: duplikátum 0, `verdict OK`.
  (Egy köztes futásnál a daemon health-check 5 mp-es timeoutot adott, de az
  API végpontok válaszoltak; újrafuttatáskor mindkét csekk zöld.)

### Visszaállás (S216 alkalmazás)

- `UPDATE core.match SET status='postponed', updated_at=now() WHERE id IN
  ('01a21ea3-3516-7161-9e6e-d556fe66b1ac',
   '01a21ea3-3520-7484-bf3c-3c1b23ad39cb')` — a két audit esemény
  (`01a22646-52aa…`, `01a22646-52ab…`) `detail` mezőjében a `winner_id`
  megvan. Törlés nem történt, más sor nem változott.

## S229 — exact–exact cross-source duplikátumok (felhasználói jelzés)

- [x] **Lelet:** a korábbi kemény szabály csak a `date_only` placeholderes
  csoportokat mérte. A felhasználó által felsorolt esetek (Etoile Matoury–
  Fleury 91, Sloga Doboj–Radnik, Colón–Deportivo Moron, francia kupa-párok,
  Prva Liga / 1st League, női barátságosok) mind **két `exact` sor**, külön
  versenyentitással. Összesen **22 ilyen csoport** a DB-ben, ebből 12 az
  elmúlt 14 napban; a 15 két-eredményes csoportban a két végeredmény
  **mindenhol egyezik** (0 konfliktus).
- [x] **Integritás:** az `unresolved_duplicate_fixture_groups` most minden
  `>1 versenyes` csoportot mér (a `date_only` feltétel eltávolításával), így ezek
  is kemény hibát jeleznek.
- [x] **Determinisztikus győztes (S229):** `date_only` sosem nyer; előnyben
  az eredményt hordozó sor, majd az országkódos verseny (`XX`/ország nélküli
  felett), végül az alacsonyabb UUID. A vesztesek `canceled` + jelölt,
  audit eventtel — nem törlés, nem fuzzy merge. 4 új storage-teszt.
- [x] **Éles:** globális dry-run 27 jelölt (teljes történelem); a felhasználói
  esetek miatt a `2026-11-25..2026-11-29` ablakra szűkítettük:
  **17 sor → 17 audit event**. A két `exact` győztes sor mindenhol érintetlen.
- [x] **Kapu (mért):** `check-foundation` 0 (dev 66 / 12 900 058 sor,
  test 66 / 0) · workspace **776 passed / 0 failed**, FAILED 0, panic 0 ·
  clippy 0 · fmt 0 · build 0 · diff 0 · integritás 11-25…11-29: duplikátum **0**,
  `OK — de ADATHIÁNY` · `daily-check 11-28` és `11-29` **EXIT=0 ZÖLD**.
- [ ] **Nem érintett:** a globális dry-run további ~10 régi (11-25 előtti)
  jelöltje — külön szelet/döntés, a mostani ablak csak az észlelt eseteket
  rendezte.

## S229b — névvariáns entitások és az általuk felszínre hozott duplikátumok

- [x] **Bizonyítékos entitás-merge (7 pár):** az `identity merge-team
  --via-alias` kötelező bizonyíték-szöveggel, dry-run után — áldozat →
  túlélő: Hertha Wels → WSPG Wels (pending alias `FC Hertha Wels`),
  Rapid Wien 2 → Rapid Wien II (pending alias), Macara → CSD Macará,
  Kapfenberg → Kapfenberger SV, ASK Voitsberg → Voitsberg,
  SKN St. Pölten → St. Pölten, Colon Santa FE → Colón. Mind azonos
  kontextusú (ország/nem/kor), nem fuzzy; a merge az archívumba és auditba
  kerül, az áldozat neve reviewed aliasként a túlélőre.
- [x] Az `identity duplicates` a merge után: **nincs duplikált
  csapat-entitás**.
- [x] **Felszínre került duplikátum:** a merge-ek 7 azonos versenyű (osztrák
  2. Liga) párt tettek láthatóvá, amikor a csapat-ID-k egyeztek. A
  `duplicates-resolve` kiterjesztése (S229b: a verseny-szám feltétel
  elhagyása) + új storage-teszt. A 6 két-eredményes pár eredménye egyezett.
- [x] **Éles:** globális dry-run 17 pár → `--apply` **17 sor / 17 audit event**
  (a 7 osztrák + 10 korábbi történelmi pár). Biztonsági mérés: 16 párnál
  mindkét oldalon volt eredmény, **eltérő eredmény 0** — adatvesztés nincs.
- [x] **Kapu (mért):** `check-foundation` 0 · workspace **777 passed /
  0 failed** · clippy 0 · fmt 0 · build 0 · diff 0 · integritás 11-25…11-29:
  duplikátum kickoff 0, fixture 0, cross-source 0, `OK` · mindkét
  `daily-check` **EXIT=0 ZÖLD**.
- [ ] **Nem érintett:** az `XX`/ország nélküli entitások (pl. `Liga de Quito`
  EC helyett XX, `Colón (Santa Fe)` XX, `SV Kapfenberg` XX) — a merge
  kontextus-ellenőrzése ezeket kizárja; ezek a C szelet (árva ország) részei.
  Ugyanígy a női VB/barátságos XX-párok.

## S229c — árva ország / XX entitások maradékai

- [x] A felhasználó által jelzett `Sloga Doboj – Radnik Bijeljina`
  „nemzetközi" sora a `Premijer Liga` (ország nélkül) alatt volt;
  az A szeletben a kanonikus `Premier League [BA]` sor javára leállításra
  került. A versenynek 2 sora van, mindkettő `canceled` — **nincs aktív
  megjelenített sor**.
- [x] Két további, kanonikus-ID alapú csoportosítás elől kimaradt XX-duplikátum:
  `Deportivo Moron – Colón (Santa Fe)` (`date_only`, XX) és
  `CSD Macará – Liga de Quito` (XX) — mindkettő elavalt, eredmény nélküli,
  és egy-egy lezárt/eredményes pár duplikátuma. Tudatos, auditált revízióval
  `canceled` + `duplicate_placeholder=true` (2 `ops.audit_event`,
  `winner_id` a kanonikus sor). Törlés nem történt.
- [x] A női barátságosok / VB-párok duplikátumai az A szelet rendezése után
  **0**-ra csökkentek; a többi XX-entitás (pl. `SV Kapfenberg` barátságosai)
  külön napokon lévő, nem duplikátum sor.
- [x] Integritás 11-25…11-29: duplikátum 0 / `OK`; `daily-check 11-28` és
  `11-29` egyaránt **EXIT=0 ZÖLD**.
- [ ] A teljes DB-ben továbbra is ~150 aktív meccs van ország nélküli
  versenyben — ezek többsége legitim nemzetközi kupa (AFC, CONCACAF, Euro
  selejtezők), nem hiba; páronkénti felülvizsgálat külön szelet.

## S230/S231 — görgő, Home-billentyű és a kezdési idő visszaállítása

- [x] **S230 (görgő):** a `MatchListView` `ScrollView`-je most
  `.scrollIndicators(.visible)`-t használ, van egy determinisztikus
  `match.list.top` anchor a lista tetején, és a **Home** billentyű
  (KeyCode 115) a gazdából érkező `scrollTopToken` változtatásával
  `proxy.scrollTo(..., anchor: .top)`-ot indít. Egy overlay gombot
  kipróbáltunk, de eltávolítottuk, hogy ne vegye el a kártya-kattintásokat.
- [x] **S231 (felhasználói jelzés):** a `kickoffColumn` a `dayLabel`-t („nov. 29.")
  írta ki minden `exact` meccsnél az idő helyett, mert a `dayLabel`
  minden sorhoz nem üres. Most az idő az elsődleges (`match.timeDisplay`),
  a dátum csak tartalék; `date_only` esetén változatlanul „időpont egyeztetés alatt".
  Az API-ban a `kickoff_at`/`kickoff_precision` mindenhol megvolt —
  ez kizárólag kliens-oldali megjelenítési hiba volt.
- [x] **Tesztek (mért):** az új `testHomeKeyReturnsToTopWithoutBreakingCards`
  **passed (3,3 mp)**; az S231 AX-címke-ellenőrzése a teljes harnessben
  átment (a `testLoadedDay…` csak a 85. sorban bukott, nem az új 39.-ben).
  Core `swift test` zöld; app unit **115 teszt / 0 hiba**; app build tiszta.
- [x] **A/B — 6 PIROS NEM REGRESSZIÓ:** a UI-harness a bázison (a UI
  változtatások nélkül) is **34 tesztből 6 hibával** futott; a mi
  változatunkon 35/7, a 7. a saját új tesztünk volt (azóta javítva).
  A 6 közül 5 az S220 óta a modális `match.detail`-t várja, miközben
  széles ablaknál a jobb panel jelenik meg; 1 pedig a `Ligalogó nélkül`
  szűrő számlálóját várja címke nélkül. Ezek nem a mai szeletből erednek.
- [ ] **Nem ellenőrzött:** a tényleges görgő-vizuális viselkedés és az
  AX-fa olvasása a futó appból — a harness termináljának nincs
  Accessibility/Screen Recording joga (`ax-press`, `app-window-shot`
  üres/képtelen). A Home-teszt és a fixture-harness fedi a logikát.

## S232 — hosszabb backtest és `rho` illesztés (pénteki hátralék 1/3)

- [x] **Gyökérok a korábbi 146 mintás méréshez:** a CLI kimenetét
  `| head -2`-vel vágva a folyamat SIGPIPE-t kapott, és a predikciók
  egy része nem íródott. Újra, fájlba irányítva: 5 napra
  **1277 minta** (150 helyett) — ez a valódi 5 napos backtest.
- [x] **`fit_rho` (tiszta Rust, 3 új teszt):** momentum-módszer a 0:0
  és 1:1 cellákból, `[-0,2; 0,2]` korláttal, `V1_MIN_RHO_SAMPLES=200`
  és `-0.05` fail-closed fallbackel. A CLI opcionális `--fit-rho`
  kapcsolója külön `-rho` modellverziót ír, így a régi mérések
  összehasonlíthatók maradnak. Illesztett érték: **-0,0151**.
- [x] **Mérés (rögzítve `analytics.measurement`-ben):** fix rho 1X2 Brier
  **0,2100**, illesztett **0,2097**; piac **0,2021** mindkettőnél.
  btts 0,2556/0,2557, ou 0,2398/0,2398 — az illesztés gyakorlatilag
  súlytalan, és a modell 1X2-n továbbra is **rosszabb a piacnál**.
  A shadowban döntése változatlan; nem aktiválunk modellt.
- [x] **Kapu:** fmt 0 · clippy 0 · build 0 · `check-foundation` 0 ·
  predikció egységtesztek **26/0** · teljes workspace egy futásban
  **756 passed / 1 failed** — az időzítés-érzékeny worker lock-teszt
  izoláltan **5/5 zöld** (flaky, nem regresszió).
- [ ] Fennmaradó pénteki tételek: S9 AI-gomb, 25/75 widget-lezárás.

## S9 — helyi AI gomb és API-végpont (pénteki hátralék 2/3)

- [x] **API:** új `POST /v1/ai/ask` (Ops jogosítás, üres/500 karakteres
  kérdés-korlát), válasz `answer` + `sources` + `model` + `steps`.
  A `football-ai` crate tool-hurokja fut a daemonban; a kliens nem hív
  Magnitude/SearXNG-t közvetlenül. OpenAPI 29 → **30 útvonal**.
- [x] **Kliens:** `AiModels.swift` + `HTTPAiService` (Core, tesztelve),
  `AiView.swift` (kérdés, válasz, modellnév, forráslinkek), és a
  felső sáv `nav.ai` gombja.
- [x] **Tesztek (mért):** API auth/üres-kérdés **2/2**, Core dekódolás
  zöld, app unit **115/0**, új UI-teszt (`testAiButtonOpensSheet`)
  **passed (4 mp)**; teljes Rust workspace **783 passed / 0 failed**,
  clippy 0, fmt 0, build 0, `check-foundation` 0, diff 0.
- [x] **Éles:** daemon + app újratelepítve; `/v1/health` 200.
  `POST /v1/ai/ask` ops tokennel **200** — modell `lfm3-1.7b`,
  **3 keresési lépés, 10 forrás**, magyar válasz; read tokennel **401**.
- [ ] **Nem ellenőrzött:** a kliensből indított teljes kérés-válasz ciklus
  valódi macOS-en (a UI-teszt csak a lap megnyitását fedi, a
  fixture-szerver nem szolgálja ki az AI végpontot).

## S233 — Meccsrészletező új infoarchitektúrája (csak ez a terület)

- [x] **Kutatás/inspiráció:** FotMob, Sofascore, ESPN meccslapjai — közös
  minta: a két csapat címere + eredmény/kezdési idő a legnagyobb elem,
  és a bevezető csak utána jön; a jövőbeli meccsnél nem hamis 0:0, hanem
  nagy kezdési idő szerepel. A `swiftui-macos-client` skill (Theme,
  akadálymentesség, Swift 6, kapu) végig alkalmazva.
- [x] **Hero elöl:** új `MatchHeroHeader` — verseny/szezon/forduló +
  publikációs pill + státusz, két 46 pt-es csapatcímér kattintható névvel,
  ELO/helyezés, középen nagy eredmény vagy HH:mm kezdés, stadion/időjárás.
  A régi `ScoreboardHero` kikerült a betöltött nézetből; az `IntroBlock`
  az ellenőrzési sáv után került.
- [x] **8 görgethető szekció:** Áttekintés · Események · Egymás ellen ·
  Statisztika · Felállás · Lövések · Odds · Research. A H2H, forma és
  következő meccsek külön szakaszba kerültek, nem az Események alá.
- [x] **Új blokkok:** `SeasonComparisonBlock` (csak nem-null mezők,
  „–" a hiányra, forrás + pillanatkép idő) és `HeadToHeadSummaryBlock`
  (S221 `h2h_summary`, minden szám mellett coverage). A shadow predikció
  kiemelt kártya „NEM ELLENŐRZÖTT · SHADOW MODELL" jelzéssel.
- [x] **Egységes kártya:** `DetailSectionCard` ikonos címsorral, forrás-
  vagy figyelmeztető megjegyzéssel; minden blokk saját AX-azonosítót és
  magyar címkét kap. `reduceMotion` és Theme-színek tisztelete megmaradt.
- [x] **Tiszta formázás a Core-ban:** `DetailPresentation.seasonRows` és
  `.h2hMetrics` + 4 új teszt (hiány vs. nulla, coverage, üres bemenet).
- [x] **Kapu (mért):** Core **9/0** (új suite is), app unit **115/0**,
  build tiszta; új UI-teszt (`testMatchDetailHeroComesBeforeIntro…`)
  **passed (5,4 mp)**; teljes harness 26 tesztből 5 régi, A/B-vel
  bázison is reprodukált hibával — az új tesztek zöldek.
- [x] **Valódi macOS ellenőrzés (megoldódott az ablakpozíció és a jogok): az
  app ablaka korábban x=-2286-on volt; `System Events`-zel {80,80}-ra
  helyezve, majd `screencapture -x` és `ax-probe` már működött.
  `FOOTBALL_UI_MATCH_ID=…` közvetlen indítással a Everton–Liverpool
  részlete: `/tmp/fb-detail-direct.png` — a hero elöl van a két 46 pt-es
  címerrel, nagy `13:00` kezdéssel, verseny/forduló Ütemezett + ellenőrzött
  jelekkel, ELO-val és stadionnal; a bevezető lejjebb került.
  `ax-press "Egymás ellen"` után `/tmp/fb-h2h.png` — az összesítő
  13 gól / BTTS 60% / over2,5 60% / szöglet-lap 10,80–4,00, mind
  coverage-számlálóval és magyar magyarázó lábléccel.
  Az AX-fában mind a 8 szekcióButton azonosítható (`match.detail.section.*`).

## S234 — pre-match metrikák, forma és 1X2 a heroban

- [x] **Gyökérok a „források nem működnek" jelzésnek:** a kiválasztott
  jövőbeli meccshez nincs `fact.match_link` sor (4787 sor van globálisan,
  de ehhez az ID-hez 0) és nincs research `insight` sem — ez adatlefedettség,
  nem renderelési hiba; a panel ezt őszintén jelzi, nem talál ki linket.
- [x] **Hero sáv:** az utolsó 5 meccs W/D/L + eredmény chipjei a két
  csapatnál, középen az 1X2 odds számok (pl. 4,50 / 3,80 / 1,75) —
  `match.detail.hero.formOdds`, AX-címkék minden chiphez.
- [x] **Backend:** új `home_prematch`/`away_prematch` a `/v1/match` válaszban;
  tiszta `football_domain::prematch::summarize_prematch` (3 teszt) a
  lejátszott meccsekből: összes/átlag gól, összes/átlag xG, lövés,
  kapura lövés, szöglet, sárga/piros lap, szabálytalanság, BTTS/over/
  clean-sheet %. A statisztikai átlagok `with_stats/matches` coverage-t
  hordanak; a hiány `null`/`–`, nem 0. Az xG SQL NUMERIC → float8 cast
  kellett (500-as hiba javítva).
- [x] **Új „Pre-match" fül:** csoportosított kétoszlopos tábla (Gólok,
  Támadás, Védekezés, Fegyelmi, Trend) + „PASSZOK · NINCS ADAT" magyarázat
  — a forrás nem ad csapat-szintű passzadatot, nem becsülünk.
- [x] **Kapu (mért):** Rust **786/0**, clippy 0, fmt 0, build 0,
  `check-foundation` 0; Core **10/0** (új `prematchRows` teszt), app unit
  **115/0**; új UI-teszt (`testPrematchMetricsAndHeroFormOddsStrip`)
  **passed (8 mp)**; kontrakt-fixture 73 kulcs, Rust+Swift round-trip zöld.
- [x] **Valódi macOS:** `/tmp/fb-s234-loaded.png` — Everton form
  L 0:4 / W 3:1 / W 1:0 / W 3:1 / L 0:2, középen 4,50 / 3,80 / 1,75,
  Liverpool W 3:0 / W 4:0 / D 1:1 / D 1:1 / W 3:1.
  `/tmp/fb-s234-prem.png` — a Pre-match tábla minden csoportja olvashatóan,
  coverage-számlálóval és a passzhiány őszinte jelzésével.

## S235 — tárhely, header-összeolvadás és duplikáció-mentes rend

- [x] **Tárhely:** a `rust/target/debug/incremental` 9,1 GB build-cache
  és a régi saját screenshotok törlése → szabad hely **3,5 GB → 9,8 GB**.
  Forrás, adat, konfiguráció nem lett törölve; a cache újragenerálódik.
- [x] **Két widget egy headerbe:** a `metaGrid` teljesen kikerült;
  verseny/szezon/forduló, státusz, publikációs jel, címerek, nevek,
  helyezés/ELO, nagy eredmény vagy kezdés, teljes idő, jv., stadion,
  időjárás és statisztika-forrás **mind egy blokkban, egyszer**.
- [x] **Duplikációk:** a `FormStrip` kikerült az „Egymás ellen" részből
  (a forma a hero-ban van); az 1X2 az Odds blokkból (`showOneXTwo: false`);
  a bevezető csak `preview_hu` esetén jelenik meg; a belső címsorok a
  három pre-match blokkból kikerültek (a kártya címe már ott van).
- [x] **Szekciórend:** Áttekintés → Pre-match → Események → Egymás ellen
  → Statisztika → Felállás → Lövések → Odds → Research; szezon-
  összehasonlítás a Pre-match alá került, ahol a többi mutató is van.
- [x] **Adatleltár:** `docs/operations/match-detail-data-inventory.md`
  mért lefedettséggel (preview 88/27 035, injuries 2 881, season 24 048,
  assists 0, match_team_stats 0) és a „miért nincs" magyarázatokkal.
- [x] **Kapu (mért):** build tiszta; Core **10/0**, app unit **115/0**;
  a módosított hero- és pre-match UI-tesztek **passed**; valódi macOS
  kép `/tmp/fb-merged-header.png` — egyetlen nagy header, duplikáció nélkül.

## Nem ellenőrzött / fennmaradó kockázat

- [ ] A 48 / 16 / 82 kategóriára **nem** futott külső webes keresztellenőrzés
  (a 11-27-i audit mintái alapján a forrásban nincs eredmény; ezúttal csak
  a DB obszervációit néztük).
- [ ] A SwiftUI klienst ma nem építettük újra és nem indítottuk; AX/képi
  ellenőrzés nem készült. A tényleges VoiceOver-hang továbbra is SKIP.
- [ ] 2894 függő identitás-review, 7 withheld gate — nem a mai szelet része.
- [x] **Éles telepítés (felhasználói engedéllyel):** a régi bináris
  mentve `footballd.pre-s228` néven (SHA `d5a1a3f7`), majd
  `scripts/install-footballd-agent.sh` → az agent bináris SHA `d9e7305c`
  (megyezik a repo builddel). A daemon új PID-del fut (**17053**),
  `/v1/health` 200 (az indulás ~15 mp-et vett igénybe; előtte a health
  000-t adott). Az 5 védett sor státusza `canceled` + `duplicate_placeholder=t`,
  5 audit esemény, újabb duplikátum-esemény nincs.

## S235 — kiterjedt hibafeltárás és az első javítások

- [x] **Audit:** `docs/operations/2026-11-29-bug-audit.md` — súlyosság
  szerinti táblázat, mért adatokkal. P0 nincs; 4 P1/P2 hiba javítva,
  a többi sorrendezve.
- [x] **P1-1 pre-match hiány = 0:** mért 124 963 `fact.match_stats` sorból
  118 908 xG NULL (95,2%), 5 378 lövés NULL. A storage `unwrap_or(0)` és a
  domain számítás helyett most `Option` mezők + mezőnkénti coverage
  (`xg_matches`, `shots_matches`, `corners_matches`, `cards_matches`,
  `fouls_matches`); a UI a sor saját coverage-ét írja. Fixture + Swift DTO
  frissült.
- [x] **P1-2 `date_only` hamis óra:** a hero alatt megjelent a placeholder
  tárolt ideje. Új `DetailPresentation.kickoffDisplay` (Core, tesztelt):
  `–:–` + „időpont egyeztetés alatt” + dátum óra nélkül.
- [x] **P1-3 elavult élő:** a részletező `MatchCardModel.isLiveNow`-t
  használ, 6 órán túli `live` sornál `result_pending` címke.
- [x] **P1-4 `date_only` szerkesztés:** a 868 db 00:00Z placeholdert
  hordozó sor eddig 400-at kapott; a validáció most a 00:00Z és 12:00Z
  helyőrzőt is elfogadja, más időt nem. Új domain-teszt.
- [x] **Kapu (mért):** `cargo fmt --all --check` 0 · `clippy --workspace
  --all-targets -- -D warnings` 0 · `cargo test -p football-domain
  -p football-storage -- --test-threads=1` 0 (prematch 5/5, contract
  round-trip zöld) · Swift Core **172/172** · app **115/115**.
- [x] **Integritás:** 11-27…11-29 `OK — de ADATHIÁNY`, duplikátum 0;
  `ops.job` 255 done / 4 pending / 0 failed; 0 nyitott breaker.
- [ ] **Nem ellenőrzött:** a javított számítás az éles daemonon nem fut
  (a telepített bináris régi; újratelepítés külön döntés); valódi macOS
  kép/AX a hero új szövegéről nem készült; a teljes UI-harness nem futott.
- [ ] **Nyitott:** P2-1 kliens/API naphatár-időzóna, P2-3 H2H coverage,
  P2-4 production `expect()`, P2-5 `.env` nélküli workspace-teszt,
  P2-7/P2-8 adat, P3-k — részletek és sorrend az auditban.

## Következő döntési pont

- A daemon-telepítés **megtörtént** (külön felhasználói engedéllyel);
  ellenőrizve: health 200, védett sorok `canceled`, mindkét `daily-check`
  EXIT=0 ZÖLD, integritás 11-25…11-29 `OK`.
- Következő: a jóváhagyott S222–S227 pre-match részletező terv folytatása,
  illetve más konkrét hiba/oldal a felhasználó döntése szerint.
- Visszaállás a telepítésre: az `agent/bin/footballd.pre-s228` visszamásolása
  `agent/bin/footballd` névre, majd `launchctl kickstart -k gui/$UID/hu.bandi86.football.v2`.
  A kód és a séma ettől függetlenül `git revert`-tel visszaállítható; az
  `0041` oszlop elhagyása nem kötelező hozzá.

## S236 — A P2/P3 javítási kör (2026-11-29)

- [x] **P2-1 naphatár:** új `DayBoundary` (Europe/Budapest) a Core-ban; a
  `HTTPDayService`, a `DayModel` léptetése, a `HomeHeader` és a
  `MonthCalendar` ezt használja. Tesztek: Budapest 23:30Z → másnap,
  nap-léptetés a határon.
- [x] **P2-3 H2H coverage:** `corners_matches`, `cards_matches` a Rust
  DTO-ban (xG-t a H2H nem jelenít meg); `with_stats` bármely oldal bármely
  statisztikáját nézi, a
  coverage a mezőpár mindkét oldali meglétét. Swift egyedi dekódoló a régi
  payloadhoz; a sor a szűkebb `min(corners, cards)` coverage-et írja.
- [x] **P2-4 `expect()`:** `edit.rs` (szerializáció → `AppError::internal`),
  `canonicalize.rs` (team-hint, egyetlen elem), `scheduler.rs`
  (`NaiveTime::MIN`), `openfoot.rs` (mérgezett mutex `into_inner`),
  `normalized.rs` (`anyhow::bail!`), `duplicate_fix.rs`/`day.rs` (üres
  csoport → `continue`).
- [x] **P2-5 teszt-harness:** a `test_support` a repo `.env`-jéből olvas, ha
  nincs `TEST_DATABASE_URL`; a párhuzamos teszt-binárisokat Postgres
  advisory lock sorosítja (korábban egymás alól trunkáltak).
- [x] **P2-7 adat + kód:** minden linkelt `research` obszerváció `date_only`
  volt, a kanonikus sor mégis `exact` — a híd csak a státuszt írta. S236
  szabály: hídnál `exact → date_only`, csak 00:00Z helyőrzőnél. A két sor
  auditált `PUT /v1/match/{id}/edit`-tel `date_only` lett (12:00Z, mert a
  futó daemon a 12:00Z-t várja); audit:
  `01a22704-4732-704d-bdf0-a538f7d17827`, `01a22704-477b-77c1-83a7-75a1da6c76a9`.
- [x] **P2-8:** felmérés és triázs-sorrend
  (`docs/operations/2026-11-29-open-data-backlog.md`): 205 lejárt nyitott
  meccs (177 scheduled, 28 live), 2 894 review (2 663 no_exact_match, 207
  fuzzy, 24 multiple), 8 withheld (4 anyagi konfliktus, 3 külföldi csapat,
  1 duplikátum). Adat nem változott.
- [x] **P3-1/P3-2/P3-3:** README 2026-11-29 (307 383 lezárt, withheld 8,
  `OK — de ADATHIÁNY`, 173/173 + 116/116); `sourceLabel` magyar forrásnevek
  a hero/adatlap/tabella note-ban; a becsült forrás-slot címke.
- [x] **Kapu (mért, 2026-11-29):** `cargo fmt --all --check` 0 ·
  `clippy --workspace --all-targets -- -D warnings` 0 ·
  `cargo test --workspace -- --test-threads=1` 0 (**132 tesztbináris**,
  `.env` export nélkül is) · Swift Core **173/173** · app **116/116** ·
  `git diff --check` 0.
- [ ] **Nem ellenőrzött:** a futó daemon binárisa 11:19-kor épült, a mai
  javítások nélkül; újratelepítés (launchd) külön döntés. Képi/AX ellenőrzés
  nem készült; a teljes UI-harness nem futott. A 205/2 894/8 hátralék nincs
  remediálva.
- [ ] **Nyitott:** P2-2 (megjelenítési időzóna jelölése), P2-6 (`scoreText`
  FT→ET jelölés nélkül), valamint a `competition_timezone='UTC'` adatszelet
  (95 241 meccs / 133 verseny).
