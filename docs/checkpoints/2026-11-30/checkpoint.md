# 2026-11-30 — checkpoint

## Induló állapot

- A 2026-11-29-i kör zölden zárult (Core 173/173, app 116/116, Rust kapuk).
- Nyitott P2-1 maradék: a kliens egyes nap-kulcsot képző helyei még a gép
  időzónáját használták, miközben az API Europe/Budapest napot értelmez.
- Commit/push nem történt; a munkakönyvtár a 11-29-i WIP-et tartalmazza.

## Mai szelet

- [x] **P2-1 nap-kulcs egységesítése.**
  - `DayBoundary.dateKey(for:using:)` az egyetlen formázó út;
    `HTTPDayService.formatDate` ezt delegálja.
  - `HTTPTeamService`, `HTTPCompetitionService` alapnaptára `DayBoundary.calendar`.
  - `OpsFormatting.dateKey` és `summaryDateOptions` Budapest-napot használ
    (az API `/v1/ops/summary?date=` is így értelmezi).
  - `HomeView.liveMatchCount` → `DayBoundary.isToday`; `MonthCalendar`
    hónapcím-formázó → `DayBoundary.timeZone`.
  - Új tesztek: `DayBoundaryTests` (naphatár, tavaszi/őszi óraátállítás,
    `isToday`, ops-napkulcs) és
    `HTTPDayServiceTests.teamAndCompetitionServicesUseTheBudapestDayKey`.
- [x] **P2-2 időzóna-jelölés a részletezőben.** A `KickoffDisplay` `zoneLabel`
  mezőt kapott: a hero középső oszlopa (új, 9 pt sor) és az adatlap „Időpont”
  sora kiírja, melyik időzóna szerinti az óra — Budapesten „Budapest idő”,
  másutt „helyi idő (IANA)”. A napfejléc Budapest-napja és a gép helyi idejű
  kezdés így nem keverhető össze. Teszt:
  `DetailPresentationTests.testKickoffTimeNamesItsDisplayTimeZone`
  (13:00 Budapest / 04:00 Los Angeles, a felirat nem öröklődik). Core 179/179,
  app 116/116. Nem érinti a `competition_timezone='UTC'` adatot (külön szelet).
- [x] **P2-6 hosszabbítás-jelölés.** Új Core `ScoreDisplay`: ET-nél a 120. perc
  állása + „hosszabbítás után” (büntetőknél „büntetők után”), rendes
  játékidőnél jelzés nélkül. A hero és a napi kártya közös szabályt használ;
  a hero korábbi `homeFt ?? homeEt` visszaesése megszűnt. Tesztek:
  `ScoreDisplayTests` (5) + `MatchCardModelTests` kiegészítés. Core 184/184,
  app 116/116.
- [x] **P2-3 H2H coverage befejezése.** A `with_stats` már mindkét oldalt nézi
  (a 11-29-i WIP-ben), de a `cards_matches` csak a sárga párt kérte számon,
  miközben a `cards_avg` négy mezőből számol. Most a coverage a
  `cards_avg` nevezője: sárga és piros mindkét oldalon. Új teszt:
  `cards_coverage_matches_the_average_denominator`; a
  `away_only_stats_do_not_inflate_coverage` a lap-coverage-et is ellenőrzi.
  Mellékesen a WIP `kittybot/src/math.rs` orphan doc-commentje javítva
  (`clippy::empty_line_after_doc_comments`, a workspace-clippy blokkolta).

## Futott ellenőrzések (mért)

- `TZ=America/Los_Angeles swift test` (FootballAppCore): **179/179 zöld**.
- `TZ=Pacific/Kiritimati swift test` (FootballAppCore): **179/179 zöld**.
- `TZ=America/Los_Angeles xcodebuild test … -only-testing:FootballAppTests`:
  **116/116 zöld**.
- `TZ=Pacific/Kiritimati xcodebuild test … -only-testing:FootballAppTests`:
  **116/116 zöld**.
- Kontrollmérés: `TZ=… swift /tmp/tzcheck.swift` → `TimeZone.current` a futásban
  `America/Los_Angeles`, illetve `Pacific/Kiritimati` volt, tehát a tesztek
  valóban más gépidőzónában futottak.

### P2-3 kapuk

- `cargo fmt --all --check` → **0**.
- `cargo clippy --workspace --all-targets -- -D warnings` → **0**.
- `cargo test -p football-storage --lib` → **62/62 zöld** (benne 4 H2H-teszt).

### Kittybot kapu (2026-11-30, zárás)

- **Köztes mérés — piros kapu (a kittybot-javítás előtt):**
  `cargo test --workspace --no-fail-fast -- --test-threads=1` →
  **131 tesztbináris zöld, 781 teszt passed**, **1 target piros**:
  `football-kittybot --lib` (7 passed / **3 failed**).
  - Bukó tesztek: `math::tests::selection_respects_odds_window_and_unique_matches`
    (`assertion failed: !slips.is_empty()`), `math::tests::high_odds_shortlist_still_finds_three_to_five_combination`
    („két alacsony oddsú láb nélkül a sáv üres lenne”),
    `math::tests::theme_slips_include_draw_and_same_match_combinations`
    (`themes=[]`).
  - **Kiváltó ok:** a kittybot WIP a `MIN_EDGE`-et 0.05 → **0.10**-re emelte, és a
    kiválasztás `Candidate::edge()`-ét a piaconkénti **kalibrált**
    valószínűségre állította (`sigmoid(a*logit(p)+b)`), miközben a három teszt a
    régi, 0,05-ös, kalibrálatlan fixpontokkal dolgozott. Példa:
    `1x2/home 1.90 @ p=0.60` kalibráltan ≈0,516 → edge **−0,010**, tehát a szűrő
    kiejti; az OU-lábak a `cp ≥ 0,55` piac-kapun is elakadtak.
  - **Visszaállítási út (a piros állapotra):**
    `git checkout 9b7271f^ -- rust/crates/kittybot/src/math.rs
    rust/crates/kittybot/src/model.rs rust/crates/kittybot/src/repository.rs`
    — ezzel a teljes kittybot-szelet visszakerül a 2026-11-30.2 előtti
    állapotba (0,05-ös küszöb, kalibráció nélkül, a régi tesztek zöldek).
    A zöld állapot a **9b7271f** commit; a piros mérés csak történeti adat,
    a jelenlegi fa nem abban az állapotban van.
- **Mérés (read-only, 21 nap valós jelöltjein):** a 0,10-es kalibrált edge nem
  terméketlen: 1X2-nél 7 851 lábból **969 (12,3%)** éri el (max edge 0,364),
  OU-nál 4 151-ből 87 (2,1%); a napi minősülő meccsek száma 11-25…11-29 között
  24–119. 11-28-ra konkrét 2-lábas példa: 4,59 kombinált odds, 0,261 edge.
  **2026-11-30-ra viszont csak 1 minősülő meccs van** (részben eltelt nap),
  abból nem lesz 2-lábas szelvény.
- **Döntés (9b7271f commit, más szelet):** a küszöb visszaállt **0,05-re**, a
  kalibráció és a biztonsági kapuk maradtak; az indoklás a kódban: 0,10-del a
  mai napon nincs szelvény, 0,05-tel 3 meccsen van pozitív edge-ű láb.
- A három korábban bukó tesztet az új szabályra írták át (kalibráltan pozitív
  lábak; BTTS-téma helyett `draw` + `home_over`, „nincs BTTS láb” állítással);
  az állítások nem lazultak, csak a fixture-ök igazodtak a szabályhoz.
- Teljes kapu a commitolt állapoton: `cargo test --workspace --no-fail-fast --
  --test-threads=1` → **EXIT=0, 132 tesztbináris zöld, 795 teszt, 0 bukás**;
  `cargo clippy --workspace --all-targets -- -D warnings` → **0**;
  `cargo fmt --all --check` → **0**.

### 1. tétel — állapot–eredmény invariáns (`RESULT_STATUS_INVARIANT`)

Új validációs szabály + új issue-kód, **adatírás nélkül** (csak read-only SQL
mérés és kód).

- **Mért állapot (2026-11-30):** 23 `canceled` meccs rögzített góllal
  (a 11-29-i audit 19-et mért: azóta 4 új ingest jött), 1 `finished` meccs
  jövőbeli kezdéssel (`2026-11-30 20:45` Budapest). Élő (`live`/`halftime`)
  részeredmény nem hiba, ezért a szabály ott nem tüzel.
- **Szabály:** `football_domain::result_status_findings` — lezárt
  (`finished`/`awarded`) meccs jövőbeli kezdéssel → blocker a `kickoff_at`
  mezőn; nem lezárt (`scheduled`/`confirmed`/`postponed`/`canceled`/`abandoned`)
  meccshez rögzített eredmény → blocker a `status` mezőn. A
  `VerificationEngine`-ben `ResultStatusInvariantRule` néven fut, a
  `default_rules()` része.
- **Issue-kód:** `IssueCode::ResultStatusConflict` → `result_status_conflict`
  (label: „Állapot–eredmény ellentmondás”), a napi detektor (`detect_day`)
  `Hard` súllyal adja ki, `{status, kickoff_at, has_result}` részletekkel.
- **Rule set:** `verification-1.3` → **`verification-1.4`** (worker, footballctl,
  identity fallback). Seed: `db/migrations/0042_result_status_invariant.sql` +
  `test_support`.
- **Kliens:** `IssueCode.resultStatusConflict` (dekódolás + kulcs), magyar
  label, és a hiány-szűrő listájában is megjelenik.
- **Döntés — mit mutat a részletező törölt meccsnél:** a végeredmény csak
  `finished`/`awarded` státusznál érvényes (`DetailPresentation.resultIsFinal`).
  Törölt/elhalasztott/félbeszakadt meccsnél a hero **nem a pontszámot**
  mutatja, hanem a kezdést és a magyarázatot (`voidResultNote`: „Törölt meccs —
  a rögzített gólszám nem érvényes eredmény.”, ugyanígy elhalasztott /
  félbeszakadt szöveggel), a félidő/hosszabbítás/tizenegyes chipek pedig
  elrejtve. A szerkesztő „Eredmény” blokkja eddig is csak lezárt meccsnél látszott.
  Teszt: `testVoidResultStatusesAreNotFinal`, `testVoidResultNoteExplainsTheStatus`
  (FootballAppCore, 11/11 zöld a suite-ban); `xcodebuild build` **BUILD
  SUCCEEDED**. A lista kártyája továbbra is mutathatja a törölt meccs gólját —
  ez tudatosan kimaradt ebből a szeletből.
- **Tesztek:** domain 6 egységteszt (49/49 zöld), verification 3 integrációs
  teszt (7/7), detektor 2 DB-teszt (törölt meccs góllal; jövőbeli kezdésű
  `finished`, `missing_result` nélkül).
- **Kapu:** `cargo test --workspace --no-fail-fast -- --test-threads=1` →
  **EXIT=0, 132 tesztbináris zöld, 806 teszt, 0 bukás**; clippy `-D warnings` →
  **0**; `cargo fmt --all --check` → **0**; Core `swift test` **184/184**;
  FootballApp `xcodebuild build` → **BUILD SUCCEEDED**.
- **Közben javított fixture-hiba:** a `trust_e2e` / `identity_e2e` fixture a
  lezárt meccset fixen `16:00Z`-re írta, ezért 16:00Z előtti futáskor maga a
  fixture volt „jövőbeli kezdésű finished” — az új szabály helyesen blokkolta.
  A kickoff most a `now`-hoz relatív (`now-2h` lezárt, `now-1h` tükörpár), az
  1 órás dedupe-távolság megtartva; az állítások változatlanok.
- **Visszaállás:** a szabály törlése a `default_rules()`-ból és a domain-
  függvény; a `rules/mod.rs` `ResultStatusInvariantRule` blokk; az
  `IssueCode::ResultStatusConflict` ágak; a detektor blokk; a
  `0042_result_status_invariant.sql` (DB-ben `DELETE FROM ops.validation_rule
  WHERE rule_key='RESULT_STATUS_INVARIANT'`); a verzió vissza `1.3`-ra; Swift:
  a `resultStatusConflict` ágak és a szűrőlista-elem.

### A 23 publikált meccs javítása (törölt duplikátumok maradék eredménye)

- **Mérés (2026-12-01 08:31 CET):** a publikált (verified/provisional) gate-eken
  **23** meccs esett volna `withheld`-be: mind `canceled` + gólérték, `validity=valid`.
  A tegnapi „jövőbeli kezdésű finished” meccs (Ashton United–Warrington 0–1)
  kezdése azóta elmúlt, ezért az ma már nem konfliktus. Publikált gate összesen:
  **313 971**, ebből 23 érintett (0,007%).
- **Ok:** mind a 23 a S229 `duplicate_fixture_cancel` vesztes sora; a nyertes
  fixture `finished` és **ugyanazt az FT-t** hordozza. 21 esetben a nyertes sor
  él, 2 argentin sorban (`01a220da-12f4…`, `01a220da-12f9…`) a nyertes későbbi
  `match_dedupe_merge` miatt megszűnt, a sor maradt a kanonikus fixture — ott
  nem az eredmény a felesleg, hanem a `canceled` státusz elavult.
- **Javítás:** `scripts/archive/2026-12/corrections-2026-12-01-duplicate-fixture-results.sql`
  (tranzakciós, idempotens, régi értékre illeszkedő): 21 `core.match_result`
  törlés (`duplicate_fixture_result_clear` audit, teljes régi eredmény JSON-nal)
  + 2 `canceled → finished` (`external_source_correction` audit). Rollback a
  script fejlécében (az audit `old_result`-jából visszaállítható).
- **Eredmény (futott):** a script `INSERT 0 21` + `INSERT 0 2`, ismételt futásra
  `INSERT 0 0` (idempotens); a withheld-lekérdezés **0 / 0**, a 21 sornál nincs
  eredmény, a 2 sornál `finished` + FT, audit 21 + 2.
- **A script friss szemű átvizsgálása (futott):** 20 ID (a közben merge-elt
  `01a20d21…` kivéve), a régi értékre illesztés join-alapú (`canceled` +
  gólérték, illetve `canceled` + teljes FT), az audit a teljes régi sort tárolja
  (`to_jsonb`), a rollback `jsonb_populate_record` + `EXISTS` guard + `ON
  CONFLICT (match_id) DO NOTHING` (a megszűnt meccsre nem ír, kétszer futva sem).
  Ellenőrzés: idempotens újrafuttatás `0 + 0`; round-trip tranzakcióban
  (rollback → rollback újra → script → `ROLLBACK`): **20 + 2**, majd `0 + 0`,
  végül `0 + 2`, a DB érintetlen; a visszaállított minta `0-2 valid`.
- **MATERIAL date_only-álkonfliktus lezárva a 3 érintett meccsen (futott):**
  a precízió-tudatos kickoff-összevetés (két `exact` → 120 perc, egyébként
  ±24 óra) a Győri ETO–Nyíregyházán már korábban élt; a két Liga MX Femenil
  playoff-meccs gate-je viszont **elavult** volt (2026-11-16, research
  `03:10Z`/`01:00Z` ismeretlen precízióval vs soccerway `12:00Z` `date_only`,
  eltérés 11 óra / 8 óra 50 perc). `reverify 2026-11-15…16` (648 meccs, 0 hiba)
  után mindhárom meccs **`verified_publish`, `blockers=[]`**. Megjegyzés: a két
  Liga MX sor `kickoff_precision`-je továbbra is `exact`, holott a forrásai
  nem pontosak — külön adatminőségi pont.
- **TBD placeholder nem külföldi csapat (futott):** a
  `FOREIGN_TEAMS_DOMESTIC_COMPETITION` szabály hiányzó adatként kezeli a
  placeholder csapatneveket (`is_placeholder_team_name`), és nem tüzel, ha
  valamelyik oldal placeholder; az ingest `team_country_id` is `NULL`-t ad a
  placeholder nevekre (a verseny-ország fallback nem írja felül). Mért eset:
  Serie B [BR] TBD Home/TBD Away (US kóddal) `withheld` → **`provisional_publish`,
  `blockers=[]`** (reverify 2026-11-28, 906 meccs, 0 hiba); a
  `FOREIGN_TEAMS_DOMESTIC_COMPETITION` withheld 5 → **4** (maradék: 4 LaLiga 2
  sor). Teszt: `placeholder_teams_are_missing_data_not_foreign` (kontrollal:
  valós külföldi pár továbbra is blokkol); verification lib 20/20,
  ingest teszt EXIT=0, clippy 0, fmt 0.
- **Al Zawraa–Al Talaba kickoff-döntés (futott):** `01a1f824-8e62-7003-8c56-
  a15dd0ea208f` — a research (és a tipplap) 15:30Z értéke kiválasztva
  (`kickoff-select`, a döntés a 2026-11-24-i research megfigyelésre mutat,
  audit `kickoff_selection` / `manual-kickoff-1.0`). A nyitott `match` konfliktus
  `resolved_manual`, a gate `withheld` → **`verified_publish`**, `blockers=[]`
  (reverify 2026-11-19…20, 373 meccs, 0 hiba). Az openfoot 11:15Z-e (14:15
  bagdadi) forrásoldali adat: az adapter offset-tudatos RFC3339-et parsol, a
  14 iraki összevetett meccsből 11 pontosan egyezik, és a 4ó15 nem valós
  időzóna-eltolás — nem pipeline-hiba.
- **Kanadai MLS-klubok országa + cross-border kivétel (futott):**
  `scripts/archive/2026-12/corrections-2026-12-01-mls-canadian-teams-country.sql` (auditált,
  idempotens, rollbackkel) US → CA állította a Toronto FC-t, a CF Montréalt és
  a Vancouver Whitecapsot (3 sor, `team_country_correction`). A
  `FOREIGN_TEAMS_DOMESTIC_COMPETITION` szabály új
  `competition_member_countries` kontextus-mezőt kapott: ha mindkét csapat a
  cross-border liga tagországa (MLS: US+CA), nem tüzel; a harmadik ország
  (pl. MX) továbbra is blokkol. A lista a
  `football_domain::identity::cross_border_member_countries`-ból jön, mindkét
  betöltő (`tick.rs`, `footballctl`) ezt használja. Reverify 2026-09-03,
  09-16…17, 10-10, 11-07: a két Canadian Championship meccs `withheld` →
  `provisional_publish` (blockers=[]), az MLS kanadai derbik nem blokkoltak.
  Tesztek: 2 domain + 2 rules teszt zöld; domain+verification és worker
  tesztek EXIT=0; clippy 0; fmt 0.
- **`MATERIAL_SOURCE_CONFLICT`: ismeretlen precízió sem anyagi (futott, P1):** a
  `SourceMaterialValues.kickoff_precision` most `Option<KickoffPrecision>`; a
  hiányzó/érthetetlen payload-jelölés `None` (ismeretlen), nem `Exact`. A
  szabály csak akkor használ 120 perces küszöböt, ha **mindkét** forrás `exact`;
  `date_only` vagy ismeretlen → ±24 óra. A fixture adapter mostantól kiírja a
  `kickoff_precision` mezőt (alapértelmezés `exact`), így a
  `conflict_pipeline` konfliktus-fixture továbbra is valódi eltérést mutat. Új
  teszt: `unknown_precision_does_not_conflict_with_exact_kickoff` (17 rules
  teszt zöld). verification EXIT=0, ingest EXIT=0, clippy 0, fmt 0.
- **Győri ETO–Nyíregyháza kickoff-kiválasztás (futott):** új, auditált útvonal
  `footballctl kickoff-select` (storage `repositories::kickoff::select_kickoff`):
  a nyertes megfigyelés kickoffját a meccs sorára alkalmazza, átállítja a
  kiválasztott provenance-sort, lezárja a nyitott kickoff/match konfliktust és
  auditál. A meccsen a v1 `date_only` 12:00Z helyőrző helyett a research
  **15:30Z (exact)** lett kiválasztva; `reverify 2026-08-02` után a gate
  **verified_publish**, `blockers=[]`; a `MATERIAL_SOURCE_CONFLICT` withheld-ek
  száma 4 → **3**. Tesztek: `kickoff_selection` 2/2 (kiválasztás + konfliktus
  lezárás + idempotencia; idegen megfigyelés/üres indok elutasítva).
- **`MATERIAL_SOURCE_CONFLICT` precízió-tudatos (futott):** a kickoff-összevetés
  `date_only` (12:00Z helyőrző) oldalnál napos (±24 óra) tűrést használ, két
  `exact` forrásnál marad a 120 perces küszöb. A forrásértékek `kickoff_precision`
  mezőt kaptak (`SourceMaterialValues`). 4 új unit-teszt (date_only vs exact nem
  konfliktus; exact vs exact igen; >24 óra date_only igen; eredményeltérés nem
  maszkolódik). Valós adat: a 3 ismert date_only withheld (Győri ETO, 2× Liga MX)
  az új szabállyal **0 finding** mellett `verified_publish` lenne; a 2 132
  publikált date_only-vs-exact meccsen **0** MATERIAL blokkoló.
- **`merge_duplicate` insight-rés javítva (futott):** a `fact.match_insight` FK-ja
  CASCADE, ezért a merge eddig elveszítette az áldozat insightját. Most a merge
  ① archiválja (`ops.dedupe_archive.payload->'match_insight'`), ② átmozgatja a
  túlélőre (`ON CONFLICT (match_id, source_id) DO NOTHING` — a túlélő saját
  insightje marad). Tesztek: `merge_moves_and_archives_match_insight`,
  `merge_carries_over_the_only_match_insight`; `dedupe_merge` **6/6 zöld**,
  `cargo test -p football-storage` **41/41 zöld**, clippy 0, fmt 0.
- **2026-10-30 duplikátum-pár feloldása (futott):** `footballctl dedupe pair`
  (`01a20d21…` canceled → survivor `01a1f834-808a…`), audit
  `match_dedupe_merge`, archívum `ops.dedupe_archive` (match/gate/result/provenance/
  odds/source_ref), majd `reverify` a napra: a nyertes **`provisional_publish`,
  blokker nélkül**, a napon `withheld` = **0**. Mellékesen kiderült, hogy a
  `merge_duplicate` a `fact.match_insight` sort nem viszi át és nem archiválja
  (FK CASCADE), ezért a napra `match-insight-import --apply` visszatöltötte
  (161 → 162 insight, a nyertesnél 1) — a merge kódjában ez nyitott rés.
- **Kapu-újraértékelés (futott):** `footballctl reverify` a 16 érintett napra,
  **0 hiba**. A 23 javított sorból **22 publikált**, 1 `withheld` — de nem az
  invariáns miatt: a 2026-10-30-i duplikátum-párnál (`01a20d21…` törölt sor és
  `01a1f834-808a…` nyertes) a `DUPLICATE_NATURAL_KEY` fogja mindkettőt, mert a
  S229 csak cancel-, nem merge-el. `RESULT_STATUS_INVARIANT` blokkoló gate:
  **0** az egész DB-ben. Az újraértékelés emellett 3 `FOREIGN_TEAMS_DOMESTIC_COMPETITION`
  és 1 `MATERIAL_SOURCE_CONFLICT` `withheld`-et hozott felszínre (korábbi, 1.1/1.3
  rule set mellett publikált gate-ek) — ezek nem ehhez a szelethez tartoznak,
  külön döntést igényelnek.

### Állapot–eredmény invariáns: egy definíció, két fogyasztó

- **Hiba:** a `detect_day` a `core.match_result` sor puszta létezését nézte
  (`r.match_id IS NOT NULL`), a verifikációs szabály viszont bármilyen kitöltött
  gólmez őt. Egy üres eredmény-sor így hamis `result_status_conflict` jelet
  adhatott a detektorban, miközben a szabály nem tüzelt.
- **Egy definíció:** a domain `result_has_value` (van-e bármilyen gólérték) és
  `result_is_claimed` (gólérték + nem `void`/`abandoned` érvényesség) predikátuma
  az igazság; a `detect_day` SQL-je ezt tükrözi (8 gólmez ő + `validity IN
  ('valid','awarded')`), a sor létezése nem számít.
- **Érvényesség a pillanatképben:** `MatchResultSnapshot.validity:
  StoredResultValidity` (`valid`/`void`/`awarded`/`abandoned`), a `reverify_match`
  a `core.match_result.validity`-ból tölti (ismeretlen érték → `valid`), a
  forrásból származó eredmény mindig `valid`. A `void` sor gólszámai
  adminisztratív nyomok, nem eredmény; a félbeszakadt meccs megmaradt
  részeredménye (`abandoned`) szintén nem.
- **Nem blokkol tévesen:** `awarded` státusz + eredmény lezárt státusz, csak a
  jövőbeli kezdés ág terjed ki rá; `validity = 'void'`/`'abandoned'` sor nem
  tüzel; `awarded` érvényesség viszont igen (adminisztratív eredmény).
- **Mérés (dev DB):** 308 028 eredmény-sor, ebből **0 üres**; a gate-elt napokon
  a nem lezárt meccsek között **23 `canceled` + gólérték** (mind `valid`),
  `abandoned`/`awarded` + eredmény **0**, `void`/`abandoned` érvényesség **0** —
  a szigorítás ma nem változtat a jelzésen, csak a hamis pozitív lehetőségét
  szünteti meg.
- **Tesztek (futott):** domain `void_or_abandoned_validity_is_not_a_claimed_result`,
  `awarded_validity_on_a_canceled_match_is_still_a_conflict`; storage
  `detector_ignores_an_empty_result_row`, `detector_respects_a_void_result`,
  `detector_respects_an_abandoned_result` + a meglévő canceled/jövőbeli kezdés
  esetek.

### Kezdés-oszlop jelölése (FT / ET / 11-ES / MEGÍTÉLT)

- A napi lista kezdés-oszlopa eddig minden lezárt meccsnél fixen „FT”-t írt,
  holott a pontszám hosszabbításnál a 120. perc állása, a megítélt meccs pedig
  külön ág.
- **Egy szabály:** `ScoreDisplay.finishLabel(status:display:decidedBy:)` —
  a `decided_by` (`ft`/`et`/`pens`) az elsődleges forrás, ha van; különben a
  kijelzett `ScoreDisplay.Kind` (`regular`/`extraTime`/`penalties`) dönt.
  Eredmény: `FT` / `ET` / `11-ES`, `awarded` státusznál `MEGÍTÉLT`; nem lezárt
  meccsnél `nil`. A kártya `finishLabel`-je a kliens-oldali `decidedBy`-t adja
  át, a `phaseLabel` lezárt ága is ezt használja, a lista nézete ezt írja ki
  (5+ karakteres jelölésnél 9,5 pt, hogy beférjen a 76 pt-os oszlopba).
- **Teszt (futott):** `swift test` a FootballAppCore-on → **190/190 zöld**,
  benne `kindFollowsTheDisplayedScore`, `finishLabelFollowsTheResultKind`
  (FT / ET / 11-ES / MEGÍTÉLT / `nil` nem lezártnál / `FT` eredmény nélkül) és
  `decidedByOverridesTheScoreKind` (a `decided_by` elsőbbsége).
  App-oldali `MatchCardModelTests.testFinishedLabelFollowsTheResultKind` a
  repóban van, de **nem futott le** (lásd lent).

### Kártya dátum-felirata a DayBoundary napjához

- A napi kártya `dayLabel`/`timeLabel` eddig a gép időzónáját használta
  (`TimeZone.current`), miközben a lista Budapest-nap szerint csoportosít —
  nem budapesti gépen a kártya más napot írt, mint a csoport fejléce.
- **Javítás:** új Core-segédek a `DayBoundary`-n (`shortDayLabel` „dec. 1.”,
  `clockLabel` „HH:mm”, opcionális `timeZone` paraméterrel), a
  `MatchCardModel.dayLabel`/`timeLabel` alapértéke `DayBoundary.timeZone` lett,
  és a kártya a Core formázót használja (a saját, `.current`-es formatterek
  törölve). Így a nap és az óra ugyanahhoz a Budapest-naphoz tartozik, mint a
  csoportfejléc.
- **Teszt (futott, két időzónában):** `cardLabelsFollowTheBudapestDayInTwoZones`
  (2026-11-30T23:30Z → Budapest „dec. 1.” / 00:30, Los Angeles „nov. 30.” /
  15:30) és `cardLabelsAgreeWithTheGroupingDay`; `swift test` **188/188**
  `TZ=Europe/Budapest` (alap), `TZ=America/Los_Angeles` és
  `TZ=Pacific/Kiritimati` alatt is; `xcodebuild build` **BUILD SUCCEEDED**.

### Kapu-ellenőrzés (kittybot, ismételt mérés)

- A fa állapota: `MIN_EDGE = 0.05` (a 0,10-es emelést a 9b7271f commit mérése
  túl szigorúnak találta a mai napra), a kalibráció és a szűrők a helyükön; a
  három egykori bukó teszt már a kalibrált szabályra írt fixture-ökkel fut
  (`calibrated_edge_shortlist_still_finds_combination`,
  `theme_slips_include_draw_and_home_over_but_no_btts`,
  `selection_respects_odds_window_and_unique_matches`).
- **Mérés (read-only, `fact.odds_quote` + `analytics.prediction`, a legfrissebb
  ár/láb):** kalibrált edge ≥ 0,10 mellett 1X2-n **319 láb / 308 meccs**
  (max edge 0,362), OU-n 24 láb / 24 meccs (max 0,329). Napi bontásban az
  utolsó napokon 11-29: 85, 11-28: 103, 11-27: 62, 11-26: 23, 11-25: 36
  minősülő meccs — tehát a szigorúbb küszöb mellett is keletkezik szelvény;
  a „nincs elég láb” csak a mai (részben eltelt) napra igaz.
- **Teljes kapu:** `cargo test --workspace --no-fail-fast -- --test-threads=1`
  → **EXIT=0, 132 tesztbináris zöld, 806 teszt, 0 bukás**; kittybot lib 14/14.
- **Mellékes megfigyelés:** az `analytics.market_line` tábla **0 soros**
  (a kittybot nem ezt használja, hanem a `fact.odds_quote`-ot, ami 3,09 M sor /
  193 985 meccs), ezért az ebből számolt lefedettségi riportok elavultak.

### Kártya kezdés-felirat időzóna-jelölése

- A napi kártya órája (a DayBoundary-szelet után) Budapest-napon jár, de a
  kártya nem mondta meg, melyik időzóna — a hero és az adatlap viszont igen.
- **Javítás:** `DayBoundary.kickoffZoneLabel` (a meglévő
  `DetailPresentation.kickoffZoneLabel(DayBoundary.timeZone)`-ra épül, tehát
  ugyanaz a szöveg: „Budapest idő”), a `MatchCardModel.kickoffZoneLabel`
  `date_only`-nál `nil`; a `MatchListView` kezdés-oszlopa a pontos idő alatt
  (lezárt kártyánál az idő után) kiírja 8 pt-os, 0,7-re zsugorodó felirattal,
  `match.zone.<id>` AX-azonosítóval.
- **Teszt:** Core `cardKickoffZoneLabelNamesBudapest` (a hero/adatlap
  megnevezésével egyezik, Los Angelesre „helyi idő (America/Los_Angeles)”)
  → `swift test` **189/189**; app `testKickoffZoneLabelNamesTheDisplayZone`
  → `FootballAppTests` **121/121**, `** TEST SUCCEEDED **`; build szintén zöld.


## S237 — Research-blokk láthatóvá tétele (mecc részletek, 2026-11-30 délután)

- [x] **Probléma:** a Research szekcióban a legtöbb adat (tabella-pillanatkép,
  H2H-streak, szurfolói voksok, fogadási piacok, helyszín) egy összecsukott
  `DisclosureGroup` mögött volt — a felhasználó nem látta, mi van a forrásban.
  A szezonstatisztika pedig a Pre-match blokban is megjelent (duplikáció).
- [x] **Megoldás:** új `MatchInsightView` — minden blokk látható, jól tagolt
  `DetailSectionCard`, saját magyar címkével és AX-azonosítóval. A research
  predikció, tabella-pillanatkép, streak, voksok, piacok és helyszín külön
  kártya; a számított tartalom szövegben is jelölve marad.
- [x] **Tiszta formázás:** új Core `ResearchPresentation` + 8 teszt —
  forrásidő magyar formátumban (a „Research · Research" duplikáció javítva),
  tabella-sor, streak, voks, piac-összefoglaló, helyszín. Hiány mindenhol
  „–"/„nincs rögzített …", soha kitalált 0.
- [x] **Duplikáció:** a szezonstatisztika kikerült a Research-blokkból (csak a
  Pre-match fülben van); a használaton kívüli 3,3 KB-os `metaGrid` és `gridRow`
  törölve a részletezőből.
- [x] **Kapu (mért):** Core **31/31**, app unit **122/122**, új UI-teszt
  (`testResearchCardsAreVisibleWithoutExpanding`) **TEST SUCCEEDED**, build
  tiszta. Valódi macOS: `/tmp/fb-research-final1.png` — Nottingham Forest–
  Chelsea meccsen minden kártya olvashatóan, kibontás nélkül látszik.
- [x] **Tárhely:** a 11-29-i takarítás (9,1 GB build-cache + régi képek) után
  7,4 GB szabad; ezt a szelet nem növelte érdemben (Swift-only, Rust cache-t
  nem írtuk újra).

## S238–S240 — meccsrészletező: header, adaptív rend, H2H és predikciók

- [x] **Header belső rendeztettsége:** a csapatoldalak fix 240 pt-esek,
  közöttük rugalmas térköz — a pontszám garantáltan középen marad. A meta-
  chipek két sorba törnek, nem vágódnak le a panel szélén.
- [x] **Félidő a headerben:** új Core ScoreBreakdown + 4 teszt — a nagy
  döntő eredmény alatt „Félidő 1–0", hosszabbításnál a 120' állás,
  tizenegyesnél mindhárom szám. A két külön chip eltűnt.
- [x] **Adaptív sorrend:** lezárt meccsnél Események → Statisztika →
  Felállás → Lövések → H2H → Odds → Research → Pre-match (összecsukva);
  jövőbelinél a Pre-match elöl. A pre-match adatok háttérbe kerülnek,
  ahol már van tényleges meccsadat.
- [x] **Várakozás vs. valóság:** új Core PrematchComparison + 3 teszt és
  PrematchVsActualBlock — az öt mecces átlag és a lezárt meccs tényleges
  gól/xG/szöglet értéke egymás mellett, coverage-szal, hiány „–".
- [x] **H2H egy widget:** az összesítő és a meccslista egybeolvasztva
  HeadToHeadWidget-be, új vizuális hierarchiával; a két régi komponens törölve.
- [x] **Predikciók utólag:** új Core PredictionValidation + 2 teszt és
  PredictionValidationBlock — a research és a shadow modell külön sorban,
  jelzett vs. tény értékekkel (talált / nem talált / eltérés), csak lezártnál.
- [x] **Szezon-összehasonlítás:** csoport és győzelmi arány sorokkal bővült.
- [x] **Kapu (mért):** Core 40/40, app unit 122/122, új UI-teszt
  (testFinishedMatchHeaderComparisonAndH2HWidget) TEST SUCCEEDED, build
  tiszta. Valódi macOS: /tmp/fb-s238-final.png — szimmetrikus
  3–2 / FT / Félidő 1–0 header, két sorba rendezett meta, összehasonlító
  blokk. A daemon új binárissal fut, health 200.

## S241 — összehasonlító tábla és H2H widget gazdagítása

- [x] **Összehasonlító tábla:** a „Várakozás vs. valóság" most három
  oszlopos, fejléc sorral (MUTATÓ | hazai | vendég), minden mutatónál
  „várt → tény" értékpárral. Új sorok: lövés, kapura lövés, sárga lap,
  szabálytalanság — a Core PrematchComparison bővítésével (3 teszt zöld).
- [x] **H2H widget:** meccsenkénti kiegészítő sor xG/szöglet/lap adatokkal,
  csak akkor, ha a forrás rögzítette — így az összesítő és a meccslista
  egy widgetben, de meccsenként is van részlet.
- [x] **Kapu (mért):** Core 40/40, app unit 122/122, UI-teszt
  testFinishedMatchHeaderComparisonAndH2HWidget TEST SUCCEEDED (most
  legalább 5 összehasonlító sort és 2 H2H meccset ellenőriz), build tiszta.
  Valódi macOS: /tmp/fb-s241-compare.png (rendezett háromoszlopos tábla),
  /tmp/fb-s241-h2h.png (H2H meccsenkénti szöglet/lap sorokkal).

## S242 — játékosstatisztika és meccsstatisztika rendezése

- [x] **Játékosstatisztika:** a három korábbi külön widget (nyers tábla,
  scorecard, H2H-skála) egy kártyába került, Tábla / Scorecard / Skála
  váltóval — egyszerre csak egy nézet látszik, de mindhárom elérhető marad.
  A régi match.playerstat.row.* AX-azonosítók megmaradtak (alap nézet Tábla).
- [x] **Meccsstatisztika:** saját kártya, a forrás a kártya fejlécén;
  a belső duplikált Statisztika és FELÁLLÁS címek eltűntek.
- [x] **Kapu (mért):** Core 40/40, app unit 122/122, UI-teszt
  testMatchDetailShowsLineupsPlayerStatsAndShots TEST SUCCEEDED, build tiszta.
  Valódi macOS: /tmp/fb-s242-lineups.png — rendezett kétoszlopos felállás.

## S243 — meccsrészletező végső vizuális rendezése

- [x] **Predikció-ellenőrzés:** oszlopos tábla (FORRÁS | MUTATÓ | JELZETT |
  TÉNY | EREDMÉNY), színes eredmény-jelzéssel, szöveges magyarázattal.
- [x] **Következő meccsek és tabella:** mindkettő egységes
  DetailSectionCard-ba, duplikált belső címek és külön hátterek eltűntek.
- [x] **Research piacok:** 8 helyett 12 piac, kimenetel-pillkékkel,
  olvashatóbb csoportosítással; minden piac saját AX-címkével.
- [x] **Kapu (mért):** Core 40/40, app unit 122/122, két érintett UI-teszt
  TEST SUCCEEDED, build tiszta.

### A meccsrészletező aktuális állapota (befejezett szelet)

- Egyetlen nagy, szimmetrikus header: címerek, eredmény + félidő + ET/11-es
  egy blokkban, csapatok, forma, 1X2, idő/jv./stadion/időjárás.
- Adaptív szekciórend: lezártnál meccsadatok elöl, pre-match összecsukva.
- Összehasonlító tábla, egységes H2H, kártyás statisztika/felállás/
  játékosstatisztika, predikció-utólag ellenőrzés, látható research-kártyák.
- Minden adat forrással/coverage-szal, hiány „–" vagy „nincs rögzített …".

## S244 — verseny-adatlap bővítése (átlépés a liga részletekre)

- [x] **Új Core CompetitionPresentation** + 3 teszt: gól/meccs, BTTS%,
  hazai/döntetlen/vendég arány, eredményes meccs darab; csapat-pontok
  (3/1/0) és előjeles gólkülönbség a saját mérlegből. Hiány „–", nem 0.
- [x] **Verseny fejléc:** a hat fix szám helyett görgethető, 8 mutatós sor
  (Meccs, Gól, Gól/meccs, BTTS, hazai/D/vendég %, eredményes). Magyarázó
  sor: a fejléc csak ellenőrzött publikáció, a Meccsek fül mindent mutat —
  a korábban zavaró 29 vs 40 eltérés így értelmezhető.
- [x] **Csapatlista:** Pont és GK oszloppal bővült a meglévő M/GY/D/V/GÓL
  mellett; minden érték a csapat saját adatából számolva.
- [x] **Kapu (mért):** Core 43/43, app unit 122/122, UI-teszt
  testCompetitionSheetSections TEST SUCCEEDED, build tiszta. Valódi macOS:
  /tmp/fb-comp-detail.png — Serie A adatlap bővített fejléccel.

## S245 — játékosadatlap rendezése

- [x] **Új Core PlayerPresentation** + 3 teszt: fellépések száma, átlag
  értékelés (csak rögzített ratingekből), rögzített gólok/lapok,
  statKey szerinti átlag meccsszámmal. Hiány „–", nem kitalált 0.
- [x] **Játékosadatlap:** összesítő fejléc (ország magyar megnevezéssel),
  majd négy egységes kártya: csapattagság, fellépések, szezonátlag,
  események. A nyers statisztika-lista helyett statKey szerint
  csoportosított átlag — kevesebb duplikáció, több információ.
- [x] **Kapu (mért):** Core 46/46, app unit 122/122, UI-teszt
  testSearchTeamResultOpensTheEntity TEST SUCCEEDED, build tiszta.
- [ ] **Nem ellenőrzött:** a játékosadatlap vizuális képe — az AX-kereső
  sheet nem nyílt meg megbízhatóan a futtató környezetben; az AX-azonosítók
  és a UI-teszt fedik a tartalmat.

## S246 — csapatadatlap profi szintre hozása

- [x] **Új Core TeamPresentation** + 2 teszt: pont (3/1/0), győzelem/döntetlen/
  vereség arány, gól/meccs, kapott gól/meccs, előjeles gólkülönbség. Hiány „–".
- [x] **Csapatfejlék:** a hat fix szám helyett görgethető, 8 mutatós sor;
  a logófeltöltő gomb megmaradt. Ország magyar megnevezéssel, nemzetközi
  csapatnál „Nemzetközi".
- [x] **Forma, következő meccsek, keret:** mindhárom egységes
  DetailSectionCard-ba, duplikált belső címek és külön hátterek nélkül.
- [x] **Kapu (mért):** Core 48/48, app unit 122/122, UI-teszt
  testCompetitionTeamRowsOpenTeamSheet TEST SUCCEEDED — ez a verseny →
  csapat → játékos navigációs láncot is ellenőrzi. Build tiszta.

## S247 — AX-link javítás és csapatfejlék-rendezés

- [x] **Meccs → csapat/verseny navigáció:** a hero teamSide korábban
  children: .combine -val elnyelte a gyermek gomb AX-azonosítóját, ezért a
  match.detail.link.home.team / .away.team link eltűnt az AX-fából és a
  testMatchDetailEntityLinksOpenSheets piros lett. A cimer viseli most az
  összevont oldal elemet (hero.home / hero.away megmarad), a játékosnév
  külön gombként hordozza a link azonosítóját — mindkét azonosító elérhető.
- [x] **Csapatfejlék:** a görgethető mutató-sor a HStack-ben összenyomódott és
  a logófeltöltő gomb rányomódott az utolsó mutatóra. Két sorra bontva:
  felső sor logó + név + ország/Elo + feltöltő, alsó sor teljes szélességű,
  görgethető mutató-sor. A vizuális sorrend (cimer → név → mutatók) változatlan.
- [x] **Kapu (mért):** Core 48/48, app unit 122/122, négy UI-teszt
  (testMatchDetailEntityLinksOpenSheets, testCompetitionTeamRowsOpenTeamSheet,
  testTeamSquadOpensPlayer, testFinishedMatchHeaderComparisonAndH2HWidget)
  TEST SUCCEEDED, build tiszta, git diff --check tiszta.
- [ ] **Nem ellenőrzött:** a javított csapatfejlék képe — a lezárt meccsről
  megnyitott csapatlap és a mögötte lévő meccslap kettős sheetként van jelen,
  a screencapture a meccslapot mutatja; az AX-fa (team.detail = DEBRECEN,
  Keret, team.metrics) és a UI-teszt fedi a tartalmat.

## S248 — Kitti Bot: döntési átláthatóság és gazdagabb szelvénykártyák

- [x] **Kliens bug:** a szelvény sorában harmadik értékként a statusz szerepelt
  „odds NYITOTT" felirattal — ez eltunt. A kártya most negyedik KPI-csompeben
  mutatja a kombinalt oddsot, tetet, kifizetest es eselyt.
- [x] **Piac ertelmezese:** a leg DTO-ban ott volt a line (2.5), de nem
  jelent meg. Uj KittiBotPresentation.marketLabel emberi nyelvre forditja:
  „ou under 2.5" helyett „2,5 gol alatt (under)", 1X2/BTTS hasonloan.
  A „Miert erre a piacra?" kibontoban a szerver reason mezője van
  strukturálva (modell, nyers p, kalibralt p, odds, edge, forrasok szama).
- [x] **A 100-as tet rejtelye:** a szabaly MIN_STAKE=200, de a mai napon
  100 lett a tet. Az ok a mérési biztonsági kapu: az 1X2 modell Brier-e
  rosszabb a piacinál, ezert stake_multiplier=0.5 (200 × 0.5 = 100) es
  max_slips=1 — ez felulirja a nyeres utani emelesiagat is (portfolio 6257,
  last_profit 1757). A felhasznalo dontese szerint a kockazati logika
  VALTOZATLAN maradt, csak lathatova tettuk: uj decisionPanel az aktiv ag
  magyarazataval, Brier-ertekkel, es a tet szamitasanak 6 lepesevel.
- [x] **Szerver:** a pick_day.notes (mar eredetileg tartalmazta a donesi
  lancot) es az 1X2 Brier-ertek bekerult a BotDay DTO-ba. Uj
  decision_notes mezo a kliensen custom decoderrel — regi daemon valaszai
  is befoladnak, ilyenkor a magyarazat ures, nem dekodolasi hiba.
- [x] **Kapu (mért):** Core 54/54 (6 uj KittiBotPresentation teszt),
  app unit 122/122, build tiszta, cargo check --workspace tiszta,
  git diff --check tiszta.
- [x] **Formátum-egységesítés:** a régi KPI-k az angol tizedesvesszőt
  használták (14.3%), az új döntési panel a magyart (14,3%) — a View
  formátumozói most a Core KittiBotPresentation-t hívják, mindenhol magyar.

- [x] **Utánkövetés (felhasználói engedéllyel):** az akadt teljes
  cargo test --workspace leállítva (49 perc, 0% CPU — adatbazis/lock varakozas).
  Célzottan cargo test -p football-kittybot --lib: 14/14 zöld, benne
  measurement_gate_halves_stake_when_model_loses_to_market — ez igazolja
  a 100-as tet mogotti biztonsagi kaput. A friss daemon telepitve, health 200,
  a valodi API visszaadja a decision_notes mezőt. A friss app telepitve,
  valodi macOS kép: /tmp/fb-kitti-v2.png — lathato a „Miert igy dontott?"
  panel, a „MERESI BIZTONSAGI KAPU" badge, a magyarazat, a tét-szorzó ×0,50
  es a negy KPI-csompe.
- [ ] **Nem ellenőrzött:** a teljes cargo test --workspace nem futott le
  (adatbazis-/lock-várakozás miatt leállítottuk); a KittiBot UI-tesztet
  instabil AX-navigáció miatt nem hagytuk a kapuban.

## Nem ellenőrzött

- **App-hosted XCTest (korábban blokkolt, azóta lefutott):** a délelőtti
  próbálkozásoknál a runner nem csatlakozott (0 teszteset), de a későbbi,
  párhuzamos szelet nélküli futásnál **121/121 zöld** lett
  (`-only-testing:FootballAppTests`), benne a korábban nem futott
  `testFinishedLabelFollowsTheResultKind` és az új
  `testKickoffZoneLabelNamesTheDisplayZone`.
- A lista-oszlop és az időzóna-felirat vizuális megjelenése (8 pt-os, 0,7-re
  zsugorodó felirat a 76 pt-os oszlopban) nincs szemmel ellenőrizve.
- A fejléc/naptár vizuális megjelenése nem lett megnézve (nincs UI-screenshot).
- A futó daemon régi bináris; a nap-kulcs javítás kliensoldali, API-változás
  nem történt.

## Visszaállás

- `git checkout -- apps/FootballAppCore/Sources/FootballAppCore/DayBoundary.swift
  apps/FootballAppCore/Sources/FootballAppCore/HTTPDayService.swift
  apps/FootballAppCore/Sources/FootballAppCore/TeamService.swift
  apps/FootballAppCore/Sources/FootballAppCore/CompetitionService.swift
  apps/FootballAppCore/Sources/FootballAppCore/OpsFormatting.swift
  apps/FootballApp/HomeView.swift apps/FootballApp/HomeHeader.swift`
- Az új tesztfájl (`DayBoundaryTests.swift`) és a `HTTPDayServiceTests`
  kiegészítés törlése/visszaállítása külön.

## Következő döntési pont

- P2-2 időzóna-felirat, P2-6 `scoreText` FT→ET jelölés, illetve a
  `competition_timezone='UTC'` adat (95 241 meccs / 133 verseny) kezelése.
