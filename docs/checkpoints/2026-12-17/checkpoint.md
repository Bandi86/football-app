# 2026-12-17 — Napi checkpoint

## 1. Induló állapot

- Git: `main` @ `6a9c5d7`; daemon futott, API 200, de az `/v1/ops/status`
  integritás verdikt **FAIL** volt (1 feloldatlan cross-competition duplikátum,
  3 pending review, 2540 withheld gate).
- Audit szerint 12 nyitott javítási pont: P0 integritás/review/gate-ek,
  Segunda Federación extra entitások, 49 nullid mismatch, 211 stale scheduled,
  hiányzó fixture-ök, forrás team-ID nemi konfliktusok, vegyes tisztítás,
  team-stats backfill, logóhiány, research link/xG/UI.

## 2. Végrehajtott szeletek

- [x] P0-1 Mineros Potosi–ABB: Bolivian Liga Pro/Rel competition merge +
  dedupe pair; integritás FAIL → OK.
- [x] P0-2 3 pending ESPN review: Lion City Sailors, CD FAS, Rajasthan United
  team-merge + approve; pending review 3 → 0.
- [x] P0-3 19 elavult DUPLICATE_NATURAL_KEY + 4 üres gate reverify-val
  eltűnt; 4 régi source_conflict issue lezárva; withheld 2540 → 2516.
- [x] P1-4 Segunda Federación 5×18 csapat + Liga MX Femenil XX gyűjtőverseny
  és női csapatok tisztítása; 0 azonos versenyű duplikátum; Linares 12
  Primera B CL sor editorial hold alatt.
- [x] P1-5 49 nullid sor: 7 rendezve, 42 dokumentált diszpozíció
  (`ops.audit_20261217_nullid_disposition`).
- [x] P1-8 forrás team-ID nemi konfliktusok: 362 audit sor rögzítve;
  research/tipplap adapter context derivation javítva + tesztek (91 zöld).
- [x] P1-9 üres szellemversenyek: LaLiga EA Sports és Copa de la Reina Women
  merge, Primera División Femenina üres 2026/27 szezon törölve; 161 → 159
  üres szezon. 6 tipplap quarantined slot dokumentálva.
- [x] P2-10 2026-11-21..30 team_statistics backfill a nyers objektumtárból:
  170 meccs / 8437 sor.
- [x] P2-12 research link dry-run dokumentálva (6791 nincs pár); logó exact
  dry-run 0 jelölt; xG és UI manuális ellenőrzés nyitott.
- [ ] P1-6 211 stale scheduled: forrásadat-hiány, tárolt eredmény nélkül nem
  javítható.
- [ ] P1-7 hiányzó fixture-ök (LaLiga 2 25, Primera Fed 53, League One 1):
  forrásadat-hiány.
- [x] P2-10 kiegészítés: a teljes 2026-08..12 raw detail készletből 14 319
  meccs / 753 883 team_statistics sor backfilltelve; a team_stats_import most
  a FotMob `_fm` fájlokat is olvassa (integrációs teszt zöld).
- [x] P2-11 kiegészítés: 4 286 csapat- és 9 versenylogó importálva a v1
  assets-manifestekből; 2026/27 logó nélküli csapatok 4 641 → 3 919.
- [x] P1-6 backfill próba: 2026-12-13 hálózati backfill lefutott, a 82 stale
  meccs változatlan; a források ezekre nem szolgáltatnak eredményt.
- [x] P1-7 LaLiga 2 (24 Celta Fortuna meccs) és League One (1 meccs)
  hiányzó fixture pótolva ESPN fixture-fill-lel: LaLiga 2 462/22, League One
  552/24; audit `ops.audit_20261217_missing_fixture_import`.
- [x] P1-6 eredmény-pótlás további forrásokból (LiveScore + OpenFoot):
  80 meccs feldolgozva (65 auditált edit, 15 duplikátum-merge); stale scheduled
  211 → 131; audit `ops.audit_20261217_stale_result_backfill`.
- [ ] P1-6 maradék 131 stale scheduled (főleg nem fedett alsóbb/regionális
  ligák), a Primera Federación 53 hiányzó fixture-je és a Primera Federación
  team_statistics továbbra is forrásadat-hiány.

## 3. Ellenőrzés

- `footballctl integrity`: **OK — de ADATHIÁNY** (hard hiba 0; stale 211;
  withheld 2516; failed job 0; breaker 0).
- `/v1/health`, `/v1/day/2026-12-17`, `/v1/ops/status`: 200; ops verdict OK.
- `cargo fmt --all --check`: OK.
- `cargo test -p football-ingest --lib`: 91 passed / 0 failed.
- `cargo test -p footballctl --test team_stats_import`: 1 passed / 0 failed.
- `cargo clippy -p football-ingest --all-targets -- -D warnings`: OK.
- `cargo clippy -p footballctl --all-targets -- -D warnings`: OK.
- Teljes workspace kapu: külső, párhuzamosan módosított
  `crates/api/tests/issues_contract.rs` miatt piros; nem a mi szeletünk.

## 4. Következő döntési pont

- Forrás-újragyűjtés (hálózati backfill) engedélyezése a 211 stale scheduled
  és a hiányzó fixture-ök pótlására; hálózat nélkül ezek nem javíthatók.
- A külső, párhuzamos API/UI módosítások lezárása után a teljes workspace
  kapu újrafuttatása.


## 5. Üzemeltetés oldal újratervezése — U1+U2 (önálló folytatás)

### Induló állapot

- Az audit (`docs/operations/2026-12-17-uzemeltetes-oldal-audit.md`) és a
  terv (`docs/superpowers/plans/2026-12-17-uzemeltetes-oldal-ujratervezes.md`)
  elkészült; a felhasználó az U1–U5 terv minden pontját jóváhagyta, saját
  ütemezéssel ("Mindegy te döntőd el a sorrendet de a lényeg minden pont
  legyen meg.").
- Kiinduló élő állapot: `/v1/ops/status` elavult `ops.integrity_cache` miatt
  hamis FAIL; `/v1/issues` cursor/facets/q/sort/subject_label nélkül; nem
  volt `/v1/ops/sources`.
- Külső, párhuzamos módosítások (`footballctl/team_stats_import.rs`,
  `team_stats_import.rs` teszt, `scripts/import-v1-manifest-logos.py`) nem
  részei ennek a szeletnek, nem lettek érintve/commitolva.

### U1 — Gyors győzelmek és őszinte verdikt

- [x] A1 backend: `ops.integrity_cache` esemény-alapú invalidálás
  (`mark_integrity_cache_stale`, `computed_at = to_timestamp(0)`) minden
  merge/dedupe/manual/kickoff/issue-írás után; 300 s TTL; a
  `/v1/ops/status` válasz `as_of`, `integrity.computed_at`, `stale`,
  `failed_checks` (gépi kulcs + magyar magyarázat) mezőkkel; a FAIL oka
  listázva. Unit/integrációs tesztek: `storage/tests/integrity_status.rs`
  (2 új teszt), `api/tests/routes.rs`, `api/tests/issues_contract.rs`.
- [x] Kliens: verdikt-hero (OK/DEGRADED/FAIL/STALE) magyar magyarázattal,
  `Frissítve` és `Integritás számolva` idővel, elavult cache esetén STALE;
  a számláló-kártyák a helyes fülre/szűrőre visznek; alapértelmezett
  `openOnly = true` külön kapcsolóval a megoldott sorokhoz; a felső sáv
  (verdikt, kiemelt teendők, számlálók, fülek) fixen látható, a részletes
  panelek fülön, saját görgetéssel; az összefoglaló kompakt egysoros sáv.
- [x] `scripts/db-check.sh`: elvárt táblaszám 66 → 67 (a 0050 migráció
  `ops.integrity_cache` táblája).

### U2 — Emberi hiánylista és források

- [x] A2 backend: `/v1/issues` `q`, `sort` (recent/oldest/severity),
  `subject_kind`, `competition_id`, `cursor` (`v1:<sort>:…`), `as_of`,
  `facets` (by_code/by_severity/by_source), `total` a cursor/offset előtti
  teljes találatszám; 128 KB-os válaszplafon (16 KB metaadat-budget);
  hibás cursor → 400. SQL join: hazai–vendég, verseny, kezdés, státusz →
  `subject_label`. Tesztek: `api/tests/issues_notes.rs`
  (cursor/facet/search/sort/size-cap), `issues_contract.rs`.
- [x] A3 backend: `GET /v1/ops/sources` gazdag forrás-egészség (policy,
  kvóta `daily_budget` null ha nincs keret, attempts_today, remaining_quota,
  breaker részletek, last_success/last_error/last_attempt, 24h quota/breaker
  blokkok, coverage bontás, latest_quarantined_at, pending_jobs, next_job_at);
  router + OpenAPI; teszt: `api/tests/ops_sources.rs`.
- [x] Kliens: Teendők panel keresőmező (350 ms debounce + submit), súlyosság
  és rendezés választó, kódcsipek facet-számlálóval, kódonként csoportosított
  lista emberi tárgynévvel, cursor-alapú „Továbbiak betöltése”; Források fül
  a `/v1/ops/sources` alapján (utolsó siker/hiba, latency, méret, „nincs
  napi keret”, breaker részletek, lefedettség, következő futás) hiba- és
  üres állapottal.
- [x] Fixture-ök: `ops-issues.json`, `ops-issues-next.json`,
  `ops-issues-empty.json`, `ops-sources.json`; `ui-fixture-server.py`
  (`--ops-sources-fixture`, `--issues-next-fixture`, query-szűrés szimuláció);
  `run-ui-tests.sh` frissítve; új célzott UI tesztek (keresés, chip/facet,
  lapozás, gazdag forrás-egészség); Core és app unit tesztek.

### Ellenőrzés (futtatott parancsok és eredmények)

- `cargo fmt --all --check` → EXIT=0.
- `cargo clippy --workspace --all-targets -- -D warnings` → EXIT=0.
- `cargo test --workspace -- --test-threads=1` → EXIT=0; 952 teszt
  átment, 0 bukott (144 `test result: ok` sor). Megj.: a
  `football-worker --test worker_loop::lock_connection_loss_stops_cycle_before_delayed_fetch_finishes`
  egy korábbi párhuzamos futásban időzítésre bukott; célzott és
  `--test-threads=1` futtatásra zöld.
- `./scripts/db-reset.sh` (a .env betöltésével) → EXIT=0, teszt-DB üres;
  `./scripts/check-foundation.sh` → EXIT=0.
- `swift test` (FootballAppCore) → 71 teszt, 0 bukás (EXIT=0).
- `xcodebuild test -project apps/FootballApp.xcodeproj -scheme FootballApp
  -destination 'platform=macOS' -only-testing:FootballAppTests` → 142 teszt,
  0 bukás, TEST SUCCEEDED.
- `xcodebuild build-for-testing …` → TEST BUILD SUCCEEDED (az UI teszt
  cél is lefordul).
- **Valódi macOS ellenőrzés** (fixture-szerver + DerivedData app, `FOOTBALL_APP_RUNTIME_FILE`):
  AX-lekérdezéssel igazolva a verdikt-hero (`DEGRADED`, magyar magyarázat,
  Frissítve/Integritás számolva), a 6 számláló, a fülek, a keresőmező, a
  facet-számlálós chipek; „Továbbiak betöltése” után megjelent a 3. (második
  lapos) hiányjel; az `identity_review` chip szűrt; a Források fülön a
  `research` („nincs napi keret”, utolsó siker/hiba, karantén 1, következő
  futás) és `footballdata` („10/25 ma · maradék 15”, breaker nyitva, HTTP
  503) sorok a várt magyar címkékkel; a forrás-sorok saját AX-azonosítót
  kaptak (`ops.source.research`, `ops.source.footballdata`). Képernyőkép:
  `/tmp/opencode-ops-u2-fixed.png`, `/tmp/opencode-ops-sources-u2.png`.
- **SQL teljesítmény:** a nyitott jelekre (4918 sor) a teljes join+rendezés
  `EXPLAIN (ANALYZE, BUFFERS)` futásideje **75,980 ms** a fejlesztői DB-n
  (a válaszplafon és a limit miatt a kliens csak 50 sort kap).
- **Nem ellenőrzött:** a célzott XCUITest-futtatás ebben a környezetben nem
  indult el (`Timed out while enabling automation mode` — a 2026-11-20 óta
  dokumentált TCC/automation környezeti hiba, nem kódhiba); a keresőmezőbe
  való gépelés valódi appban (AXPress nem támogatott szövegmezőn) nem volt
  manuálisan reprodukálható, ezt app unit tesztek fedik. A futó daemon a
  régi binárist futtatja (launchd-telepítés külön döntés), így az élő
  `/v1/issues` és `/v1/ops/sources` végpontok HTTP-mérése még nem történt.

## 6. Üzemeltetés oldal újratervezése — U3 (önálló folytatás)

### Induló állapot

- U1+U2 commitolva (`afeabb8`); a terv U3 pontjai: A4 audit feed bővítés,
  A5 tranzakciós resolve indoklással, kliens inspector/műveletek/audit.

### Backend

- **A4 — `GET /v1/ops/audit`:** cursor-alapú (keyset) lapozás
  (`v1:<created_at_micros>:<id>`), `actor`/`action`/`subject_kind`/
  `subject_id`/`from`/`to` és `cursor` szűrők; válasz `entries`,
  `count`, `total`, `has_more`, `next_cursor`, `as_of`; a `detail`
  allowlistelt (`ops_audit::sanitize_detail`: csak skalár, string max 200
  karakter; az `idempotency_key`/`payload_hash`/`old_row`/`evidence`
  megmarad). Csak ops token.
- **A5 — `POST /v1/issue/{id}/resolve`:** kötelező `reason` JSON body és
  `Idempotency-Key` fejléc (max 200 karakter, vezérlőkarakter tilos);
  payload-hash (`issue_resolve:v1:` + issue_id + reason); a változás, az
  `issue_resolved` audit-esemény és az integritás-cache invalidálása
  egyetlen tranzakcióban commitol. `pg_advisory_xact_lock` sorosítja az
  azonos kulcsú kéréseket; `SELECT ... FOR UPDATE` a jelen; ugyanaz a
  kulcs más payloadra 409 `IDEMPOTENCY_CONFLICT`, más kulccsal már
  megoldott jelre 200 `changed=false`, `reused=true`, nincs új audit.
  Az actor a hitelesített tokenből jön (`auth::Principal` → `ops`/`read`),
  soha nem a kliens payloadjából. Audit-beszúrás hibájára megerősített
  rollback-teszt (trigger).
- **Tesztek:** `storage/tests/issues_notes.rs` (12), `api/tests/audit_feed.rs`
  (4 új), `api/tests/ops_summary.rs` (4) — zöldek.

### Kliens

- **Inspector sheet:** a hiányjelre kattintva megjelennek a részletek (kód,
  súlyosság, emberi tárgynév, forrás, első/utolsó látás, állapot, megoldás
  időpontja, allowlistelt `detail` magyar címkékkel), az idővonal, és
  meccs tárgynál a „Meccs megnyitása” gomb (a `HomeView`
  `routeStack = [.match(id)]`).
- **Resolve lap:** csak megerősítő sheetből, kötelező indoklással; busy
  állapot, validációs és szerverhiba megjelenítése; a lista csak
  visszaigazolt 200 válasz után frissül; ismételt próbánál a kulcs
  változatlan, indoklás változásakor új generálódik.
- **Audit panel:** tárgy/actor/action/időszak szűrők, Szűrők törlése,
  emberi akciócímkék és `detail`-sorok, cursoros „Továbbiak betöltése”,
  `n / total` számláló.
- Core DTO/formázás/AX-címkék, fixture-ök (`ops-audit.json`,
  `ops-audit-next.json`), fixture-szerver GET szűrés/cursor és POST
  resolve-hibaszimuláció; app unit és Core tesztek bővítve.

### Valódi macOS ellenőrzés (AX-probe + képernyőkép)

- Fixture-szerver + DerivedData app (`FOOTBALL_APP_RUNTIME_FILE`,
  `FOOTBALL_UI_WINDOW_WIDTH=1400`), üzemeltetés fül megnyitva:
  - inspector megnyílt, látható a leírás, a részletek („Forrás: research”),
    az idővonal és a „Meccs megnyitása”; a gombra kattintva a
    `home.route.title` „Útvonal: Meccs” lett, majd Vissza a listára;
  - resolve lap üres indoklással: „Az indoklás megadása kötelező.”; a lap
    nyitva maradt; indoklással a lap bezárult;
  - audit fül: emberi akciócímke („Kézi meccsszerkesztés”), emberi detail
    („Megjegyzés: odds kézi ellenőrzés · Mező: kickoff_at”), „Továbbiak”
    után a második oldal eseménye megjelent; actor=ui szűrő csak az
    illeszkedő sort hagyta; Szűrők törlése visszahozta a listát;
  - szerverhiba (500) esetén a lap nyitva maradt „A szerver hibát adott.
    Próbáld újra.” üzenettel, Mégse bezárta.
- Képernyőképek: `/tmp/opencode-u3-inspector.png`,
  `/tmp/opencode-u3-openmatch.png`, `/tmp/opencode-u3-resolve-sheet.png`,
  `/tmp/opencode-u3-resolve-error.png`, `/tmp/opencode-u3-resolve-done.png`,
  `/tmp/opencode-u3-audit.png`, `/tmp/opencode-u3-audit-more.png`,
  `/tmp/opencode-u3-resolve-fail.png`.

### Ellenőrzés (futtatott parancsok)

- `cargo fmt --all --check`: OK.
- `cargo clippy --workspace --all-targets -- -D warnings`: OK.
- `cargo test --workspace -- --test-threads=1`: **957 passed / 0 failed**
  (benne `audit_feed` 4, `ops_summary` 4, `issues_notes` 12,
  `integrity_status` 2).
- `./scripts/db-reset.sh` + `./scripts/check-foundation.sh`:
  **OK** (db-check: 67 tábla; 355 passed / 0 failed).
- `swift test` (`apps/FootballAppCore`): **218 teszt / 35 suite passed**.
- `xcodebuild test -only-testing:FootballAppTests`: **147 passed / 0 failed**
  (xcresult: 2026-12-17 10:21:32; a Swift-források utolsó módosítása előtte
  történt). Az ismételt futtatás 10:36-kor a teszt-host indításánál (XCTest
  kapcsolat nélkül, „Test Suite” sor nélkül) beragadt; ez környezeti, nem
  teszt-eredmény.
- `xcodebuild build-for-testing`: **TEST BUILD SUCCEEDED** (10:36).

### Nem ellenőrzött / kockázat

- A célzott XCUITest-futtatás az ismert környezeti hiba
  (`Timed out while enabling automation mode`) miatt nem fut le; az új UI
  tesztek a build-for-testingben lefordulnak, a viselkedést valódi appon
  AX-probe + képernyőkép igazolta.
- A futó `footballd` régi bináris (launchd-telepítés külön döntés), ezért
  az élő adatbázison a végpontok HTTP-mérése a fixture-szerverrel történt;
  a 25 GB-os dev DB érintetlen.
- A resolve indoklása és a payload-hash a jelenlegi séma szerint az audit
  `detail`-jében és advisory lockkal valósul meg (nincs migráció).

### Következő döntési pont

- U4 indítása: read-only rendszer-egészség aggregátum és az Adatminőség /
  Rendszer-egészség panelek. A hiányjel-detektor futtatása továbbra is
  külön döntés; a napló-rész csak külön jóváhagyással kerülhet be.

## 7. Adatminőségi javítás — FlashScore eredmények és Primera fixture-ök (2026-12-17)

### Változások

- **FlashScore renderelt oldalak (Obscura, robots-tisztelő fetch):**
  89 további stale eredmény-pótlás auditált `PUT /v1/match/{id}/edit`
  úton (62 + 18 + 9), stale scheduled **131 → 69 → 51 → 42**.
  Az audit táblában 153 `result_backfill` + 15 `dedupe_into_existing` sor;
  az egyik Andorra-duplikátumot a napi automatikus dedupe később a lejátszott
  CF Esperanca–Penya 3–0 sorba olvasztotta.
- **Primera Federación fixture-pótlás:** a FlashScore Primera RFEF Group 1/2
  fixtures oldaláról 40 hiányzó fixture bekerült (`ingest-fixture`,
  research source ID-k); a 2026/27 szezon így **747 meccs / 40 csapat**.
  Csapatonként 25 csapat 38 meccs, 11 csapat 37, 1 csapat 36, 2 csapat 34,
  1 csapat 33 → még 13 későbbi (2027-04-18 utáni) fixture hiányzik.
- **Precízióhiba javítása:** `From<&FixtureSource>` eddig minden
  `kickoff_precision`-t `exact`-ra írt; most `m.kickoff_precision`-t
  másol. A 40 új sorból 37-et `date_only`-ra javítottam.
  `ops.audit_20261217_primera_fixture_import` (40 sor: 3 exact, 37 date_only).
- Visszaállás:
  `scripts/archive/2026-12/rollback-2026-12-17-primera-fixture-import.sql`.

### Ellenőrzés

- `cargo fmt --all --check`: OK.
- `cargo test -p football-ingest --test normalized`: **5 passed / 0 failed**.
- `cargo clippy -p football-ingest --all-targets -- -D warnings`: OK.
- `footballctl integrity`: **OK — de ADATHIÁNY**; stale scheduled **42**;
  withheld gate 2516; failed job 0; nyitott breaker 0; duplikált
  kickoff/fixture/cross-source 0.

### Maradék 42 stale lezárása

- 4 további FlashScore név-variáns találat (Lokeren, Como W, Cavese, Mafra)
  után a maradék 38-ból:
  - 13 eredmény-pótlás (JFL hivatalos 8, azerbajdzsáni Premyer Liqa 3,
    mianmari M-League 1, kambodzsai Premier League 1);
  - 22 átütemezés valós jövőbeli időpontra (FlashScore fixtures, JFL,
    klubok hivatalos fixtures oldalai, Transfermarkt, Southern League);
  - 1 orientációjavítás + eredmény (Stotfold 1–0 Aylesbury United; a
    LiveScore-forrás fordított orientációját hivatalos Southern League adat
    alapján javítottuk);
  - 1 postponed (Kudrivka–Shakhtar Donetsk, UPL hivatalos: 2027 tavasz, dátum
    később);
  - 1 canceled (Tipplap hibás nembesorolású fiktív Frauen-Bundesliga sora:
    Bremen–Leverkusen N; a valódi férfi Bundesliga-meccs 0–3 finished).
- Audit: `ops.audit_20261217_stale_result_backfill` **157 result_backfill +
  15 dedupe_into_existing**; `ops.audit_20261217_stale_repair_batch` (38 sor);
  `ops.audit_event` `stale_repair_summary`; déli orientáció:
  `ops.audit_20261217_southern_orientation_fix`.
- Eredmény: **lejárt scheduled eredmény nélkül 0**; integritás **OK**.

### Primera Federación 13 maradék fixture

- A FlashScore fixtures oldal 200 soros limitjéig görgetve, majd a Dep. Fabril,
  Real Madrid B, Villarreal B és Cacereno csapat-fixtures oldalairól pótoltam
  a 2027-04-18..2027-05-23 közötti 13 hiányzó `date_only` fixture-öt
  (`ingest-fixture`, research source ID-k).
- Eredmény: Primera Federación 2026/27 **760 meccs / 40 csapat**, minden
  csapatnak **38 meccse**.
- Audit: `ops.audit_20261217_primera_fixture_import_final` (13 sor),
  `ops.audit_event` (`missing_fixture_import`, policy
  `flashscore-fixture-fill-primera-final-20261217`).
- Visszaállás:
  `scripts/archive/2026-12/rollback-2026-12-17-primera-fixture-import-final.sql`.

### FlashScore xG és csapatstatisztika — Primera Federación

- Ingyenes, renderelt FlashScore statisztika aloldal (`/summary/stats/?mid=...`)
  használható a Primera Federación meccseihez is; új importer:
  `scripts/import-flashscore-stats.py` (dry-run/apply, manifest + HTML mappa).
- Eredmény: **319/319** lezárt Primera Federación 2026/27 meccs importálva;
  `fact.match_stats` 319 sor (xG 319/319), `fact.match_team_stats`
  **21 690 sor**. A liga korábban 0% xG/statisztika volt, most 100%.
- API-ellenőrzés mintameccsen: Racing de Ferrol–Cacereno 1–1 →
  `home_xg=2.06`, `away_xg=0.93`, 20/8 lövés, 3/2 kaput talált;
  `/v1/match/{id}/team-stats` `flashscore` forrás, 68 sor.
- Audit: `ops.audit_20261217_flashscore_primera_stats` (319);
  `ops.audit_event` `flashscore_stats_import`.
- Visszaállás:
  `scripts/archive/2026-12/rollback-2026-12-17-flashscore-primera-stats.sql`.

### Napi research automatizálás

- Új script: `scripts/research-maintenance.py`; a `scripts/research-sync.sh`
  (amit a Hermes órás `v2-research-sync-hourly.sh` hív) minden futáskor
  meghívja `--apply`-val, a discovery job után, nem fatálisan.
- **Stale eredmények óránként:** LiveScore nyilvános napi feedből szigorú
  párosítással (azonos orientáció, mindkét név >= 0.82, egyértelmű találat,
  <= 10 nap, 4 napos duplikátumvédelem) auditált API-edittel pótol; ha nincs
  stale, hálózat nélkül kilép.
- **Primera FlashScore napi szinkron:** a két csoport eredményoldaláról pótolja
  az új eredményeket, az új lezárt meccsekhez pedig xG-t/csapatstatisztikát
  importál a FlashScore stats oldalról; naponta egyszer fut markerrel.
- Mért: dry-run 58 Primera esemény, 0 figyelmeztetés, 0 hiányzó stats;
  apply 8,1 s; a `research-sync.sh --enqueue-only` 0,24 s alatt lefutott,
  discovery job létrejött, marker skip működött; LiveScore 2026-12-13:
  465 lezárt esemény. A részletes jelentés:
  `~/Library/Logs/FootballAppV2/research-maintenance-last.json`.
- Nyitva marad: többi liga 2026-12-i xG-je és a nem Primera-os hiányzó
  fixture-ök automatizálása (FlashScore slug/team-map általánosítás).

### Több jelentős liga napi FlashScore szinkron

- Új `scripts/flashscore-leagues-sync.py` + `scripts/flashscore-leagues.json`:
  13 jelentős liga (PL, Championship, League One, La Liga, LaLiga 2, Serie A,
  Serie B, Bundesliga, 2. Bundesliga, Ligue 1, Ligue 2, Eredivisie,
  Primeira Liga) napi eredmény- és xG/csapatstatisztika szinkronja; a
  `research-maintenance.py` hívja óránként, saját napi markerrel.
- Backfill: **359 újabb lezárt meccs** FlashScore statisztikával; teljes
  FlashScore statisztika **678 meccs** (319 Primera + 359 liga),
  `fact.match_team_stats` **46 102 sor**, audit 678 sor.
- 2026-12-es xG a 13 ligában: **283/300 (94,3%)** lezárt meccs; a maradék 17
  főleg korai decemberi ablakon kívüli meccs vagy adateltérés/duplikátum
  figyelmeztetés (nem lett kitalált adat).
- Ellenőrzés: `research-maintenance.py --apply --skip-stale` 0,12 s,
  marker skip; `footballctl integrity` **OK**; stale 0.
- Visszaállás:
  `scripts/archive/2026-12/rollback-2026-12-17-flashscore-primera-stats.sql`
  (az audit tábla minden FlashScore stats sort tartalmaz).

### A 17 decemberi xG-találat zárása

- `scripts/flashscore-leagues-sync.py` új `--since` opciója segítségével
  15 aktív meccshez pótolta a FlashScore xG-t/statisztikát; a 17-ből 2 sor
  duplikátum fixture volt.
- Adattisztítás: `identity merge-team --via-alias --apply`
  (TSV Eintracht Braunschweig → Braunschweig, Karlsruher SC → Karlsruhe);
  6 ellenőrzött `dedupe pair` (2. Bundesliga Braunschweig–Karlsruhe és három
  Ligue 2 placeholder/férfi-női duplikátum, valamint Montpellier–Red Star,
  Reims–Sochaux placeholder sorok) — mind `footballctl` audit/archív úton.
- Eredményjavítás: Granada–Girona 3–1 → **0–0** (LiveScore 1811189 +
  FlashScore; conflict resolved manual, reverify `verified_publish`);
  Karlsruhe–Holstein Kiel 2–1 → **0–1** (LiveScore 1813417 + FlashScore).
- Összesítés: FlashScore stats audit **693 sor**, `fact.match_team_stats`
  **47 122 sor**, 693 xG-s meccs; a 13 liga 2026-12-i lefedettsége
  **298/298 (100%)** (2 duplikátum törlés után).
- Ellenőrzés: `footballctl integrity` **OK**; stale 0; failed job 0;
  breaker 0. A 2026-12-13-i reverify egy meglévő, külön kezelendő
  Dreams FC–Asante Kotoko SC conflictot tett láthatóvá (withheld 2516→2517).

### Következő döntési pont

- A még logó nélküli csapatok felmérése, valamint a ghánai Premier League
  Dreams FC–Asante Kotoko SC nyitott forráskonfliktusának rendezése;
  a napi automatikus FlashScore szinkron innentől a 13 ligát és a Primera
  Federaciónt folyamatosan frissíti.

## 8. Üzemeltetés oldal újratervezése — U4 (önálló folytatás)

### Induló állapot

- Git: `main` @ `5d27689` (ahead 8); U1–U3 lezárva, a dev DB érintetlen,
  a futó `footballd` a régi bináris (pid 18171).

### Backend — read-only rendszer-egészség

- [x] `storage::repositories::ops_system::snapshot`: aggregátum (daemon
  indulás + uptime, worker utolsó tick / függő, lefoglalt, hibás job /
  következő futás, DB méret + meccs/csapat/hiányjel/audit szám,
  publikálási kapu megoszlás a `publish_gate.blockers` jsonb
  `jsonb_typeof = 'array'` védelemmel, withheld okok `rule_key` szerint
  `count(DISTINCT match_id)`, blocker nélküli withheld külön). Nincs
  migráció.
- [x] `GET /v1/ops/system` (Ops scope; 401 read tokennel), `api::telemetry`
  (`OnceLock` started_at/uptime; a worker tick-hook a `run_loop_with_tick_hook`
  `LoopControl` structszal, a `footballd` adja át), OpenAPI path + sémák
  (48 útvonal); `api/tests/ops_system.rs` és `storage/tests/ops_system_counts.rs`
  az üres DB nullái, a nulla vs. ismeretlen és a kulcs szerinti bontás
  ellenőrzésére.

### Kliens — Rendszer és Adatminőség panelek

- [x] `OpsSystemModels.swift`, `OpsService.system()`, `OpsFormatting`
  (`count` ezres csoportosítás, `bytes` GB-ig, `uptime`, `relativeAge`,
  `gateStateLabel`, `withheldReasonLabel`), `AccessibilityLabels`
  (`ops.system*`, `ops.quality.withheld*`), `OpsModel.SystemState` +
  `loadSystem()` (load / refreshLoop / refreshAll és resolve utáni
  frissítés).
- [x] `OperationsView`: a Rendszer fül valódi panel (daemon, worker +
  következő futások, adatbázis, publikálási kapu + withheld okok +
  blocker nélküli), betöltés/hiba/„Újrapróbálás” + status-fallback; az
  Adatminőség panel a hard hibák és az adathiány szétválasztása mellett
  a withheld okok bontását is mutatja; nincs aktív „Újraszámítás” gomb
  (nincs jóváhagyott recompute végpont).
- [x] Fixture: `ops-system.json`, `ui-fixture-server.py`
  (`--ops-system-fixture` + `/v1/ops/system`), `run-ui-tests.sh`
  frissítve, `ops-status.json` `withheld_gates` 2540-re igazítva a
  fixture-ök konzisztenciájához.
- [x] Tesztek: Core `OpsModelsTests` (null vs. 0, hiányzó mezők,
  formázás), app `OpsModelTests` (StubService `system()`, `loadSystem`
  siker/hiba, resolve utáni frissítés — 3 új teszt), 2 célzott XCUITest a
  Rendszer panelre és az Adatminőség withheld bontásra.

### Valódi macOS ellenőrzés (AX-probe + képernyőkép)

- Fixture-szerver (`--ops-system-fixture`) + Debug app
  (`FOOTBALL_APP_RUNTIME_FILE=/tmp/opencode-runtime.json`,
  `FOOTBALL_UI_WINDOW_WIDTH=1400`); Üzemeltetés → Rendszer fül:
  - „Daemon fut, PID 4242, indult 2026. nov. 20. 10:00, uptime 3 óra”;
    worker „függő job 1, lefoglalt 0, hibás 1, utolsó tick 2026. nov. 20.
    12:59, következő futás 2026. nov. 20. 13:30”; következő futások
    research 13:30 / footballdata 14:00; adatbázis „25,0 GB, meccs
    1 235 657, csapat 25 554, hiányjel 4 918, audit esemény 158 692”;
    kapu „ellenőrzött 18 230, ideiglenes 145, visszatartva 2 540,
    karanténban 3”; withheld okok „Lezárt meccshez hiányzik az érvényes
    eredmény: 2 516”, „Blocker nélküli withheld: 24”.
  - Adatminőség fül: „Nincs kemény integritáshiba.” + adathiány sorok,
    „Withheld publikációs kapu 2 540”, alatta ugyanaz a withheld bontás;
    az AX-fában nincs „Újraszámítás” gomb (0 találat).
  - A vizuális ellenőrzés kiszűrt egy hibát: a PID SwiftUI lokalizált
    számformázással „4 242”-ként jelent meg; `Text(verbatim:)` javította,
    újraépítés után „PID 4242”.
- Képernyőképek: `/tmp/opencode-u4-system-final.png`,
  `/tmp/opencode-u4-quality-final2.png`,
  `/tmp/opencode-u4-system-scrolled3.png`.

### Ellenőrzés (futtatott parancsok)

- `cargo fmt --all --check`: OK.
- `cargo clippy --workspace --all-targets -- -D warnings`: OK (a worker
  `too_many_arguments` javítása `LoopControl` structszal).
- `cargo test --workspace -- --test-threads=1`: **959 passed / 0 failed**
  (benne api `ops_system` 1, storage `ops_system_counts` 1, openapi 3).
- `cargo test -p football-api --test openapi -- --test-threads=1`: OK
  (48 dokumentált útvonal).
- `./scripts/db-reset.sh` + `./scripts/check-foundation.sh`: **OK**
  (db-check: dev 67 tábla / 55 930 550 üzleti sor, test 67 tábla / 0 sor;
  356 passed / 0 failed).
- `swift test` (`apps/FootballAppCore`): **221 teszt / 35 suite passed**.
- `xcodebuild build-for-testing`: **TEST BUILD SUCCEEDED**.
- `xcodebuild test-without-building -only-testing:FootballAppTests`:
  **150 passed / 0 failed** (2026-12-17 11:14:05).

### Nem ellenőrzött / kockázat

- A célzott XCUITest-futtatás továbbra sem fut le az ismert környezeti
  hiba (`Timed out while enabling automation mode`) miatt; a 2 új UI teszt
  a build-for-testingben lefordul, a viselkedést AX-probe + képernyőkép
  igazolta.
- A futó `footballd` régi bináris (pid 18171); az új tick-hookos bináris
  launchd-vel történő telepítése külön döntés. Az élő `/v1/ops/system`
  HTTP-mérés a fixture-szerveren történt, a dev DB érintetlen.
- A napló-rész (log tail) továbbra sem készült el, külön jóváhagyást
  igényel; az „Újraszámítás” gomb nincs bekötve, mert nincs jóváhagyott
  recompute végpont.

### Következő döntési pont

- U5 záró simítás: pollozás optimalizálás, utolsó jó adat megőrzése,
  reduced motion, keskeny ablak, Tab-kör, VoiceOver-címkék; a teljes
  magyar szövegkészlet visszaolvasása; célzott UI tesztek + valódi macOS
  ellenőrzés; teljes kapu-sor.

## 9. Üzemeltetés oldal újratervezése — U5 záró simítás (önálló folytatás)

### Induló állapot

- Git: `main` @ `df48f48` (ahead 9); U1–U4 zárva, a dev DB érintetlen,
  a futó `footballd` a régi bináris (pid 18171). Ez a szelet kizárólag
  kliensoldali (Rust és DB nem változott).

### Pollozás, életciklus és utolsó jó adat

- [x] Core `OpsPollingPolicy`: aktív nézetben a statusz és az összefoglaló
  mindig, a részletes panelek közül csak a kiválasztott fül erőforrása
  (Adatminőség → rendszer-aggregátum); háttérben/inaktívban üres lista;
  60 s alapköz. Tesztek: `OpsPollingPolicyTests` (5 új).
- [x] `OpsModel`: erőforrásonkénti in-flight deduplikáció
  (`*InFlight` + `*ReloadPending` a paraméterezett listákhoz, a futó kör
  az új szűrővel/dátummal újrakér); `refreshActive()`, `refreshActiveTab()`
  (fülváltáskor azonnal betölt, ha még nincs vagy elavult),
  `refreshLoop()` csak aktív életciklusban fut; `refreshAll()` látható
  `isRefreshing` visszajelzéssel; hiba esetén az utolsó jó adat megmarad
  (`state == .loaded`), az erőforrás `*RefreshError`-ja és `is*Stale`
  jelzi az elavultságot; `loadMore` hiba nem dobja el a listát.
- [x] `OperationsView`: `scenePhase`-vezérelt `.task(id:)` (háttérben
  leáll, aktiváláskor újraindul), fülváltási azonnali betöltés, kézi
  frissítés gomb (`ops.refresh`) letiltva futás közben (reduced motion
  esetén pörgő ikon nélkül), diszkrét elavult-sávok
  (`ops.stale.status|summary|issues|sources|system|audit|quality`,
  `.retry` gombbal) az utolsó jó adat fölött; a statusz-sáv megjelenése
  csak reduced motion nélkül animált.

### Elrendezés, akadálymentesség, fókusz

- [x] Keskeny ablak (< 900 pt): `GeometryReader` + kompakt 20 pt
  margó, összecsukható fejléc (`ViewThatFits`), adaptív rácsok a
  teendő-kártyáknak, számlálóknak, adatminőség-számlálóknak, `ViewThatFits`
  a szűrő- és auditszűrő-sorokra és az összefoglaló sávra, forrás-sorok
  tördelése, inspector/resolve sheet minWidth 420/380.
- [x] Determinisztikus natív Tab-kör az Üzemeltetés fülön: a `HomeView`
  nem fogyasztja el a Tab/Return/Enter billentyűt ezen a fülön, a
  navigációs fülök `focusable(selected == .ops)`, az Ops-vezérlők
  explicit `.focusable()`-ek (scope, refresh, kártyák, fülek, chipek,
  pickerek, kapcsoló, sorok, gombok). Escape zárja az inspectort.
- [x] Magyar szövegkészlet visszaolvasása AX-dumpból minden fülön: a
  korábban jóváhagyott domain-kifejezések (identity review, withheld,
  breaker, coverage slot, Blocker nélküli withheld) maradtak; az új
  frissítés/elavultság szövegek helyesek.

### Valódi macOS ellenőrzés (fixture-szerver + Debug app, AX-probe + képernyőkép)

- Szűk ablak (`FOOTBALL_UI_WINDOW_WIDTH=820`, 820×680): az AX-fában
  megvan és kattintható az `ops.scope`, `ops.refresh`, verdikt, mind az
  öt fül; a kereső, rendezés, „csak megoldatlan" látható; a 6 számláló
  egy sorba rendeződik. Képernyőkép: `/tmp/opencode-u5-narrow3.png`.
- Tab-kör élő mérés (820 pt): 1–6 navigációs fül → 7 `ops.scope` →
  8 `ops.refresh` → 9 teendő-kártya → 10–15 számlálók → 16–20 fülek →
  21 `ops.summary.date` → 22 kereső → 23–25 chipek → 26 súlyosság →
  27 rendezés → 28 „csak megoldatlan" → 29–31 issuesorok + resolve gomb →
  vissza a navigációra; a ciklus determinisztikus és teljes.
- Escape: inspector megnyílt (`ops.issue.detail`), Escape után eltűnt.
- Fülváltási azonnali betöltés (1400 pt): Források fül előtt
  `ops.source.research` 0 találat, kattintás után 1.5 s-on belül 1;
  Rendszer („Daemon fut, PID 4242… uptime 3 óra"), Adatminőség (withheld
  2 516) és Audit (szűrők + sorok) azonnal betöltöttek.
  Képernyőkép: `/tmp/opencode-u5-system-wide.png`.
- Elavult adat: fixture-szerver leállítása + `ops.refresh` → a verdikt
  (DEGRADED) és az adatok megmaradtak, fölöttük
  „Az állapot frissítése nem sikerült: Nem érhető el a helyi API. Fut a
  daemon? Az utolsó ismert adat látható." + `Újrapróbálás`
  (`ops.stale.status|summary|issues`); szerver újraindítása + retry
  után a sávok eltűntek. Képernyőkép: `/tmp/opencode-u5-stale.png`.

### Ellenőrzés (futtatott parancsok)

- `cargo fmt --all --check`: OK.
- `cargo clippy --workspace --all-targets -- -D warnings`: OK.
- `cargo test --workspace -- --test-threads=1`: **960 passed / 0 failed**
  (Rust-kód nem változott ebben a szeletben, regressziós futás).
- `./scripts/db-reset.sh` + `./scripts/check-foundation.sh`: **OK**
  (dev 67 tábla / 55 931 579 üzleti sor / 173 441 worker sor; test
  67 tábla / 0 sor; 356 passed / 0 failed).
- `swift test` (`apps/FootballAppCore`): **226 teszt / 36 suite passed**
  (5 új `OpsPollingPolicyTests`).
- `xcodebuild build-for-testing`: **TEST BUILD SUCCEEDED** (a
  `FootballAppUITests` új keskenyablak-tesztje is lefordult).
- `xcodebuild test-without-building -only-testing:FootballAppTests`:
  **160 passed / 0 failed** (2026-12-17 11:42:23; 10 új
  `OpsModelTests` eset). Egy korábbi, párhuzamos terhelés alatti futás
  a meglévő `testAuditFilterChangeResetsCursorAndReloads` teszten
  időzítési verseny miatt bukott (50 `Task.yield` nem volt elég), ezért
  a teszt `waitUntil` segédet kapott (5 ms-os lépések, 2 s timeout);
  az ismételt teljes futás zöld.

### Nem ellenőrzött / kockázat

- A célzott XCUITest-futtatás továbbra sem fut le az ismert környezeti
  hiba (`Timed out while enabling automation mode`) miatt; a 3 új UI
  teszt (U4 2 + U5 keskeny ablak) a build-for-testingben lefordul, a
  viselkedést AX-probe + képernyőkép igazolta.
- A Reduce Motion tényleges rendszerbeállítással nem lett kipróbálva
  (a rendszerbeállítás módosítása nélkül); a kód `accessibilityReduceMotion`
  esetén kihagyja a pörgő ikont és a saját animációt.
- A VoiceOver tényleges hangja továbbra is emberi ellenőrzés (spec 17.8).
- A futó `footballd` régi bináris; a launchd-vel történő telepítés külön
  döntés. A 25 GB-os dev DB érintetlen.

### Következő döntési pont

- U1–U5 lezárva. Nyitva maradt, külön döntést igénylő pontok: a napi
  hiányjel-detektor futtatása, a napló-rész (log tail), a launchd
  telepítés, valamint a teljes UI-suite futtatása a TCC-automation
  helyreállása után.

## 10. statsinfo.co forrás beépítése — statisztika-enrichment (2026-12-17)

### Induló állapot

- A user talált egy oldalt (`https://statsinfo.co/stats/all/1/?guid=…`):
  felmérni, beépíteni a v2-be, kezelni a csapatneveket, megtervezni a
  mentést (hova, mikor, milyen sűrűn).

### API-leltár (mért)

- `https://d3skketn98dcjt.cloudfront.net/apiv3/` — nyílt JSON API,
  **nincs auth, nincs Cloudflare** (a `statsinfo.co` SPA mögötte van
  Cloudflare-en, a CDN nem); `robots.txt` → 404.
- Végpontok: `feed/1/{YYYY-MM-DD}/` (napi meccslista, 97–1472 meccs),
  `game/1/{id}/` (stats 24–33 kulcs, `events`, `periods`, `pstats`,
  `lu1/lu2`, `sub1/sub2`), `competition/1/` (909 liga, 174 ország,
  157 női), `competition/1/{id}/`, `team/1/{id}/`, `player/1/{id}/`,
  `standings/1/{id}/`, `h2h/1/{a}/{b}/` — mind `?o=dt`.
- Visszamenőleg: 2025-05-10 ✓ (1472 meccs), 2023-12-15 ✓, 2021 = 0.
- `feed` `compId` ≠ `competition` `listId` (PL 15 vs 26) — a liga nevét
  a `game` `compName` / `compCountryName` adja.
- A `pstats` fix 22-oszlopos tömbből áll (játékosonként); az oszlopok
  teljes jelentése nem bizonyított → Fázis 2.

### Csapatnév-kezelés

- `fold_name` → `identity.alias` (reviewed) + `core.team.name` →
  nem- és **ország-kontextus** (`compCountryName` → `countries::
  by_english_name`) → pontosan 1 entitás; 0/többes = fail-closed.
  (Az „Everton” névhez chilei csapat is tartozik; ország nélkül 2 jelölt.)

### Beépítés

- Új modul: `rust/crates/ingest/src/statsinfo.rs` — parser + 8 egységteszt.
- Új CLI: `footballctl statsinfo-import --from --to [--apply] [--limit]`
  (`bins/footballctl/src/statsinfo_import.rs`, 2 teszt): letölt, cache-el
  (`data/statsinfo/YYYY/MM/DD/`), linkel, `fact.match_stats`-ba xG-t és
  24 kanonikus csapatstatot ír, `fact.match_team_stats`-ba a teljes
  `stats` listát, `identity.source_entity_ref` (`statsinfo:<game_id>`) +
  `ops.audit_event`; alapból dry-run, `ON CONFLICT DO NOTHING` idempotens.
- `match_detail.rs`: forrás-preferencia `research` → **statsinfo** →
  understat (a statsinfo adja az xG-t is, a `research` mögött marad).
- Ütemezés: `scripts/v2-imports.sh` (óránkénti `v2-data-guardian.sh`)
  hívja `--apply`-val; a feed a helyi CET-napot fedi (UTC 08:30→02:00),
  a befejezett meccs game-doc-ja cache-elt (nem változik).
- Telepített bináris cseréje (`agent/bin/footballctl`) staging + xattr +
  codesign mintával.

### Ellenőrzés

- `cargo fmt --all --check` OK; `cargo clippy --workspace --all-targets
  -- -D warnings` OK (exit 0); `cargo test --workspace -- --test-threads=1`
  **969 passed / 0 failed**; `footballctl integrity` exit 0 (verdict OK —
  de ADATHIÁNY, hard hiba 0).
- Éles verifikáció: 4 nap (12-13..12-16) → 285 `statsinfo:*` ref,
  **189 `fact.match_stats` (89 xG-vel)**, 5134 `fact.match_team_stats`
  sor. PL 12-13: 5/5 linkelt, 4/5 xG-vel.
- `/v1/match/{id}`: `stats_source: statsinfo`, `home_xg 1.65` /
  `away_xg 1.42`, `home_shots 12` / `away_shots 17`.

### Nyitva / Fázis 2

- `pstats` oszlopok teljes jelentése; `lu1/lu2/sub1/sub2` →
  `fact.match_lineups`; `events` → `fact.match_incidents`
  (`statsinfo::map_event` készen); licenc/ToS tisztázás (whitelabel
  termék, nincs ToS link az API-n) — user döntése; visszamenőleges
  backfill 2025-05-10..2023 (`--from/--to`, `--limit`-tel).

