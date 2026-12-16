# 2026-12-07 — checkpoint

## Induló állapot (mért)

- Branch: `feat/v1-gapfill-2026-08-elott`; utolsó commit `91460d2` (2026-12-06 09:17).
- Working tree: 26 módosított fájl (+1762/−188), összesen 94 git-bejegyzés (köztük
  untracked artifactok, korrekciós scriptek, 12-01…12-03 checkpointok).
- Kapu a jelenlegi fán: `cargo fmt --all --check` **0**, `cargo clippy --workspace
  --all-targets -- -D warnings` **0**, `cargo test --workspace --no-fail-fast
  -- --test-threads=1` (a `.env` betöltésével) **TEST_EXIT=0**.
- Legutóbbi checkpoint: 2026-12-03. A README állapotsora 2026-11-29-i (elavult).
- `footballctl integrity --from 2026-11-29 --to 2026-12-07`: duplikált kickoff 0,
  duplikált fixture 0, feloldatlan cross-source 0, **lejárt scheduled eredmény
  nélkül 234**, **lezárt eredmény nélkül 806**, azonos csapatpár azonos
  pillanatban 0, azonos napon 0, árva provenance 0, aktív ref összevont entitásra 0,
  függő review 10365, withheld gate 1051, failed job 2, nyitott breaker 0 →
  **verdict OK, de ADATHIÁNY**.
- Daemon fut (launchd `hu.bandi86.football.v2`, PID 912); az app fut.
- Nem ez a szelet: a v1 átállás (párhuzamos munka), a VoiceOver-felolvasás.

## Szelet 1: női csapat-entitások

- [x] Kiindulás mérése: **7** meccs nélküli női entitás; **128** `(W)`/Women nevű
  csapat `male/senior` kontextussal (a durva ILIKE-os mérés 103-at adott, a token-alapú
  pontosabb: `W`, `Women`, `Womens`, `női`, `Female` önálló tokenként); **5** névvariáns
  pár: `Australia (W)`, `Colombia (W)`, `Denmark Women`/`Denmark (W)`,
  `Elfsborg W`/`Elfsborg (W)`, `FC Juarez W`/`FC Juárez (W)`.
- [x] Gyökér-javítás: `team_with_name_markers` a canonicalize-ban a linker és a tárolás
  előtt egyesíti a forrás-kontextust a csapatnév markereivel (`merge_name_markers`).
  Új teszt: `team_name_markers_override_the_source_context`;
  `cargo test -p football-ingest --lib canonicalize::` **11/11**, fmt 0, clippy 0.
- [x] Backfill: `scripts/archive/2026-12/corrections-2026-12-07-women-team-context.sql` (tranzakciós,
  idempotens, auditált). Dry-run (`BEGIN…ROLLBACK`): maradék ellentmondás 0.
  Apply: **128 sor**, **128** `team_context_correction` audit-sor; maradék 0.
  Eloszlás: `female/women` 1252 → **1380**, `male/senior` 10372 → **10244**.
- [x] Ország-korrekció: `scripts/archive/2026-12/corrections-2026-12-07-women-national-xx-country.sql`
  (**2 sor**: `Australia (W)` XX→AU, `Colombia (W)` XX→CO; 2 audit). Dry-run egyezik.
- [x] Merge (`identity merge-team --apply`): 5 pár, meccsek 1+0+1+1+1.
  2 szigorú név-egyezés (Australia, Colombia), 3 alias-variáns
  (Denmark, Elfsborg, FC Juárez, bizonyíték-szöveggel). Utána mindnél 0 duplikált meccs.
- [x] Ellenőrzés: `identity duplicates` → **nincs duplikált csapat-entitás**; foldolt női
  névcsoport **0**; `integrity 2026-11-29…12-07` változatlan (0 dup fixture/kickoff/
  cross-source, 0 azonos csapatpár); `/v1/day/2026-10-09` Germany (W)–Australia (W) 4–2
  egyszer; `/v1/day/2026-12-05` Denmark (W)–Zambia 9–0 egyszer.
- [!] Maradt **6** meccs nélküli női entitás (Beleza (W), C-Osaka (W), CE Europa (W),
  Celta Vigo Feminino (W), Saitama (W), Steinkjer (W)) — törlésükre nincs auditált út,
  külön döntés.
- [!] A **2** `female/youth` sort a backfill szándékosan nem érintette (a youth ág ott
  valós lehet).

## Szelet 2: lejárt forrás-hiányok

- [x] Bontás (`integrity 2026-11-29…12-07`, 234 lejárt `scheduled` eredmény nélkül):
  **6** esetben a legfrissebb megfigyelés terminus státuszú **eredménnyel** (pipeline-hiba),
  **217** esetben a legfrissebb megfigyelés is `scheduled`, **11** esetben nincs megfigyelés.
- [x] Forrás-bontás a 234-ből: `v1-import` 123 (ebből 97 kezdés utáni megfigyelés),
  `research` 72 (53), `tipplap` 20 (0), `openfoot` 8 (0), nincs megfigyelés 11.
  A v1/research soroknál a forrás a kezdés után is nyitottat ad → forrás-oldali hiány.
- [x] A 806 lezárt, eredmény nélküli sor osztályozása: 174 `finished`, 632 `awarded`;
  **egyiknél sincs** tárolt terminus megfigyelés eredménnyel → forráshiány (a v1-es
  párhuzamos munka területe), nem pipeline-hiba.
- [x] Gyökérok (a 6 eset maradékaként, DB-szinten **21** érintett meccs): a
  provenance-kiválasztás a legfrissebb megfigyelést jelöli ki, de a státusz/eredmény
  merge a **futás payloadjából** számol. Elavult envelope újrajátszásakor a kettő
  szétválik: a sor `scheduled` marad, miközben a terminus megfigyelés (eredménnyel)
  már tárolva van. Példa: Canon Sportif–Aigle Moungo (12-02), a forrás 12-03 18:05
  óta `finished 1–0`.
- [x] Javítás (S262, `rust/crates/ingest/src/canonicalize.rs`): ha a kanonikus sor
  nyitott, a payload nyitott, de a forrás-kulcs legfrissebb eredményes terminus
  megfigyelése lezárt, akkor a státusz/eredmény abból számol (a merge-szabály
  döntőbíró marad, terminálisból nyitottba nincs visszalépés). A snapshot is az
  effektív státuszt hordozza.
- [x] Teszt-igazolás: unit `stored_result_requires_both_full_time_sides` zöld
  (`cargo test -p football-ingest --lib canonicalize::` **12/12**); integráció
  `stale_scheduled_payload_does_not_lose_the_stored_terminal_result` zöld
  (`canonicalize_fixture` **10/10**, `--test-threads=1`; enélkül a test_pool advisory
  lockja miatt a bináris tesztek holtpontra futnak).

- [x] Adat-helyreállítás: `scripts/archive/2026-12/corrections-2026-12-07-stale-terminal-results.sql`
  (tranzakciós, idempotens, auditált; a tárolt terminus megfigyelésből állítja vissza a
  státuszt/eredményt és a status/result provenance-kijelölést). Dry-run: **21** cél,
  0 maradék; apply: **21** sor + **21** `match_result_from_observation` audit, a
  script záró ellenőrzése **0** maradék.
- [x] `footballctl reverify --from 2026-11-21 --to 2026-12-06`: **6212 meccs, 0 hiba**;
  gate-állapotok: 2813 `verified_publish`, 3396 `provisional_publish`, 3 `withheld`.
- [x] Ellenőrzés: `/v1/day/2026-12-02` Canon Sportif–Aigle Moungo **finished 1–0**,
  `provisional_publish`; `integrity 2026-11-21…12-07` after: 0 duplikált kickoff/fixture,
  0 feloldatlan cross-source, 0 azonos csapatpár, 0 árva provenance.
- [!] A reverify 3 withheld-et hagyott a tartományban: Čelik Zenica–BSK Banja Luka
  (`01a21bb3-…`, canceled + eredmény) és Singapore W–Bangladesh Women
  (`01a2305b-…`, canceled + eredmény) → `RESULT_STATUS_INVARIANT`; Chanmari–Mohammedan
  (`01a2304d-…`, awarded, eredmény nélkül) → `MATCH_RESULT_REQUIRED`. Külön kis szeletek.

## Szelet 3: dedupe a leállított placeholderbe olvaszt (S263)

- [x] Mért esetek: Čelik Zenica–BSK Banja Luka (`01a21bb3-…`) és Singapore W–
  Bangladesh Women (`01a2305b-…`): S229 leállította őket duplikátum-vesztesként, majd
  a S37e autó-dedupe **beléjük** olvasztotta a győztest. A sor `canceled` +
  `duplicate_placeholder` maradt, de eredményt és aktív forrás-refeket hordoz →
  `RESULT_STATUS_INVARIANT` withheld.
- [x] Kód: a `merge_duplicate` (6b lépés) a merge után helyreállítja a túlélőt, ha az
  leállított placeholder volt: átveszi az áldozat státuszát, törli a jelölőt.
  Teszt: `merge_restores_a_canceled_placeholder_survivor`; `dedupe_merge` **7/7**,
  fmt 0, clippy 0.
- [x] Adat: `scripts/archive/2026-12/corrections-2026-12-07-withheld-canceled-rows.sql`:
  Singapore W sor → `finished`, placeholder false (a két forrás 1-5-e marad);
  Čelik hub → a rajta maradt 1-0 eredmény törlése (a 11-28-i testvérsor hordozza).
- [!] A script audit-ága `FOR UPDATE` CTE + literál WHERE mellett 0 sort adott,
  miközben az adatváltozás megtörtént → a hiányzó 2 audit-sort külön pótoltam
  (`match_status_correction`, `duplicate_fixture_result_clear`); a scriptet
  úgy javítottam, hogy az ágak a `before` CTE-re joinoljanak. Tanulság: audit-szám
  minden adat-javítás után ellenőrizendő, a COMMIT csak utána jöhet.
- [ ] `footballctl reverify --from 2026-11-27 --to 2026-12-01` újraszámolás után a
  withheld-ek ellenőrzése.

- [x] Teljes workspace kapu a mai változásokkal: `cargo fmt --all --check` **0**,
  `cargo clippy --workspace --all-targets -- -D warnings` **0**,
  `cargo test --workspace --no-fail-fast -- --test-threads=1` (.env-vel) **TEST_EXIT=0**.

## Szelet 4: 806 lezárt eredmény nélkül + lejárt sorok + failed jobok

- [x] **806 lezárt, eredmény nélkül**: 632 `awarded` / 174 `finished`; forrás szerint
  **800 v1-import**, 1 research, 1 research+v1. Egyiknél sincs tárolt terminus
  megfigyelés eredménnyel → valódi forráshiány; a v1-es rész a párhuzamos v1 munka
  területe (a futó FA Cup import is ezt tölti).
- [x] **234 lejárt `scheduled`**: a 6 terminus-eredményes már javítva (S262).
  A research-forrású **63** esetben a jelenlegi envelope-ot olvastam be:
  **0**-nál van eredmény; **43**-nál a forrás ma is `scheduled`/NS,
  **20** uid már nincs benne az envelope-ban; fájl nem hiányzott. A többi
  forrás: v1-import 123, tipplap 20 (csak meccs előtti adat), openfoot 8,
  11 árva.
- [x] **11 árva meccs** (0 aktív forrás-ref): publikált gate + provenance van rajtuk,
  audit/archívum nélkül. DB-szinten **23 207** ref nélküli meccs van; ebből **229** a
  2026-11-01 utáni (42-nek van ±2 napon belüli iker-sora, 21 demo-id). Kiválasztott
  provenance szerint: soccerway 131, research 75, demo 20, egyéb 3. Külön döntés kell
  (törlés/merge előtt előbb annak eldöntése, hogy a ref nélküli sor legális-e).
- [x] **tipplap failed job** (`01a2304f-…`, 12-01): a tárolt nyers válasz
  `{"desktop":"","mobile":""}` (26 bájt) volt, azaz üres markets oldal. A parser
  szándékosan fail-closed ilyenkor (séma-drift vs. blokkolt oldal), nem hiba;
  aznap 37/38 markets job sikeres. Requeue-nak nincs értelme (az esemény régi).
- [x] **research failed job** (`41abffe2-…`, 12-06 09:12): `No space left on device`.
  Ugyanarra a napra a 10:12…18:12 órás futások mind `done` → feleslegessé vált.
  A lemezen most 10 GiB szabad; a disk-full esemény operatív jelzés.
- [x] **App**: leállítva, újraépítve és telepítve (`INSTALL_EXIT=0`,
  `~/Applications/FootballApp.app`).
- [x] `FootballAppCore` `swift test`: **194/194 zöld**; `FootballAppTests` (unit)
  `xcodebuild test -only-testing`: **XCODE_EXIT=0**.
- [!] `FootballAppUITests` (`./scripts/run-ui-tests.sh`): **32 passed / 9 failed**.
  A `testPrematchMetricsAndHeroFormOddsStrip` izoláltan is determinisztikusan bukik:
  a log szerint a Pre-match fül kattintása után az app újraindult (crash vagy
  layout-hang), „Invalid view geometry: width is infinity” figyelmeztetésekkel.
  A kliens kódja ma nem változott → korábbi hiba. Az app-log szerint:
  `ForEach ... the ID 1X2 favorit occurs multiple times` (a research és a shadow
  modell is ad "1X2 favorit" sort, a nézet a címkét használta ID-ként),
  `No symbol named 'sportsball'`, végtelen szélességű frame-ek.
- [x] Kliens-javítás: `PredictionValidationBlock` ForEach most pozíció-alapú ID;
  `sportsball` → `soccerball`; a lezárt meccs pre-match disclosure alapból nyitott.
  Az újratelt logban a ForEach- és symbol-figyelmeztetések **eltűntek**, az app
  már nem indul újra; a prematch teszt ennél fogva továbbra is bukik (a blokk
  rejtve marad a teszt számára) → teszt-oldali frissítés kell.
- [x] Gyökér: a `DisclosureGroup` a **25b4806** (S238-240) commitban került a
  pre-match tartalom köré, a teszt viszont **cb8c766**-ban (S234) íródott és
  azóta nem frissült → a 9 UI-bukás korábbi teszt–UI drift, nem mai regresszió.
- [!] `testLoadedDaySpeaksTeamsStatusScoreAndPublishState` izoláltan is bukik:
  `filter.missingCompetitionLogo` AX-címkéje "Ligalogó nélkül: 2", a teszt
  "Ligalogó nélkül"-t vár. A `FilterChip` minden chipnél a darabszámot is a
  címkébe teszi → teszt–UI ellentmondás, termékdöntés kell (nem javítottam).

## Szelet 5: UI-tesztek és kliens-akadálymentesség

- [x] **Kártya megnyitása**: a `MatchItemRow` `.onTapGesture` + `.isButton` traint
  kombinációja az AXPress-re nem reagált. Valódi `Button`re cserélve
  (megtartva hover/fókusz/címke) → 5 "a részletező nem nyílt meg" típusú hiba
  megszűnt.
- [x] **Research bélyeg AX-címkéje**: a `match.insight` konténer csak a
  "Sparkle" ikont olvasta. `.accessibilityElement(children: .combine)` +
  explicit `ResearchPresentation.stamp` címke → a teszt időbélyeget lát.
- [x] **Pre-match**: a lezárt meccsek `DisclosureGroup` mögé rejtették az
  adatot; most mindig látható szakasz (VoiceOver és teszt számára is).
- [x] **Filter-címke**: a S100 óta minden chip a számlálót is mutatja — a
  teszt `hasPrefix` ellenőrzésre módosult (a duplikált szűrő tilalma maradt).
- [x] **Kitti Bot Tab-fókusz**: a teszt fix 5 Tab helyett lépésről lépésre
  keresi a fókuszt (a macOS első Tab-je néha az ablaké).
- [x] **Billentyűs megnyitás**: az app megkapta a Return-t és beállította a
  kijelölést, de a teszt a fejléc `match.detail` azonosítóját kereste,
  amely nem szerepelt az AX-fán → a tesztek a stabil
  `match.detail.section.overview` azonosítóra váltak.
- [x] `db-reset.sh` a tesztadatbázisra (11 maradék sor), utána
  `check-foundation.sh` **ZÖLD** mindkét DB-re + workspace tesztek.
- [x] **AppFocus.order**: a Kitti Bot és Modell fülek kimaradtak a billentyű-
  sorrendből (S34 óta fülök) → hozzáadva; a hozzájuk tartozó teszteket frissítettem.
- [x] **Kitti Bot UI-fixture**: a teszt eddig a valódi daemonra várt, de a
  fixture-szerver nem szolgált `/v1/kittibot/*` végpontokat. 4 JSON fixture
  (day/rules/stats/overlap, a DTO-k szerint) + szerver-útvonalak + `run-ui-tests.sh`
  bekötése. A biztonsági-kapu döntés és a 100-as tét így determinisztikusan látszik.
- [x] A Kitti Bot és a Tab-sorrend tesztje izoláltan **zöld**.
- [x] Teljes UI-szuit: `./scripts/run-ui-tests.sh` → **41/41 zöld**, 0 bukás
  (`Test Suite 'All tests' passed`, 360.6 s).
- [x] Teljes Rust kapu: `fmt 0`, `clippy 0`, `cargo test --workspace` **TEST_EXIT=0**;
  `check-foundation.sh` mindkét DB-re zöld (teszt DB reset után 0 üzleti sor).

## Következő döntési pont

- A 23 207 ref nélküli meccs politikája (a 229 friss árva + 42 ikeres eset).
