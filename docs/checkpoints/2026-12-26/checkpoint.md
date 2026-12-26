# Checkpoint — 2026-12-26

## Induló állapot

- Branch: `feat/kitti-labor-backtest`. A munkakönyvtár tiszta volt.
- A 2026-12-25-i „nem hivatkozott” megfigyelés-tisztítás a
  `stage.observation` táblából törölte a történeti `match_odds` sorokat
  (548 436 db), ezért a 2026-12-26-i napi labor 0 mintát mért, a Best of
  0 napot talált, és a `store_run` törölte a szelvény-történetet.
- Felmérés kész: `docs/superpowers/plans/2026-12-26-modell-es-kitti-bot-kovetkezo-szeletek.md`.

## Tervezett szeletek

S1 adat-helyreállítás, S2 üres futás védelme, S3 labor-érvényesség,
S4 modell, S5 Best of változatok, S6 felület. A felhasználó mindet engedélyezte
(„mehet minden sorban”).

## Eredmény

- [x] **S1 — adat-helyreállítás.** A
      `backups/archive-20261225/observation-unreferenced.csv.gz` fájlból a
      `match_odds` sorok visszatöltése a `stage.observation`-ba: 548 436 sor
      beolvasva, 548 030 beszúrva (406 már létezett, a unique kulcson
      kihagyva). Minden `capture_id` és `source_id` létezett (0 hiányzó FK).
      Eredmény: `match_odds` 548 795 sor, 2026-09-29 – 12-26.
- [x] **S1 utómunka — újraszámolás.** A 2026-12-26-i 0 mintás sorok törlése
      után a worker újrafutott: v1 11 920 minta / 1 822 meccs, a Best of
      8 verzióra újraíródott (v1: 17 szelvény, 2 nyert, 15 vesztett,
      tipp-találat 61,4%, ROI +40,2%).
- [x] **S2 — üres futás védelme.** `EmptySampleError` a
      `lab_store::store_reports`-ban, `EmptyBestOfError` a
      `best_of_store::store_run`-ban: 0 minta / 0 nap esetén nincs törlés és
      nincs írás; a worker `warn`-ol, a throttle 60 perc múlva újrapróbál.
      Két új egységteszt (lazy pool, DB nélkül) zöld.
- [x] **S3 — labor-érvényesség.** `arm_verdict` a „tartsd” jelölést 51 karra
      Šidák-korrigált szinten adja (`VERDICT_Z_CORRECTED = 3.03`), a
      „nyugdíjazd” marad 95%-on. Teszt frissítve; élő riport:
      `prob>=0.50` → `nyugdíjazd` (CI felső −2,8%), `prob>=0.65` → `figyeld`.
- [x] **S5 — Best of változatok.** `best_of::StrategyConfig` és `VARIANTS`
      (5 láb / 1,50–2,00; 3 láb / 1,20–1,60; 1 láb / 1,50–2,00),
      `run_backtest_variants`, CLI `--variants` (csak kiír, nem tárol).
      Mért (v1, 11-26 – 12-25, 17 nap): 5 láb +40,2% / 11,8% siker;
      3 láb +67,0% / 64,7%; 1 láb −1,9% / 58,8%. Kis minta → jelölés, nem él.
- [ ] **S4 — modell-javítás:** nyitott, külön szelet.
- [ ] **S6 — felület:** nyitott, külön szelet.

## Kiegészítés — teljes megfigyelés-helyreállítás és db-check javítás

- [x] **S1b — részletes megfigyelések visszatöltése.** Ugyanabból a CSV-ből a
      `match_insight` (110 734), `match_stats` (152 396), `match_events`
      (33 127), `match_team_stats` (980) és `standing` (76) sorok: 297 313
      beolvasva, 294 640 beszúrva (2 673 már létezett), hiányzó FK 0. Eredmény:
      `match_insight` 115 854 (11-23 – 12-26), `match_stats` 152 685
      (11-14 – 12-26), `match_events` 33 669, `match_team_stats` 1 272.
- [x] **db-check drift javítva.** A script 73 táblát várt, a lánc a 0059/0060
      után 75. Emellett a dev DB nem migrációs objektumai (24+1
      `ops.maintenance_audit_log` partíció, `ops.history_audit_fix_log`,
      `ops.match_dedupe_log`) és az ideiglenes `pg_temp_*` táblák most
      kimaradnak a számból. `./scripts/db-check.sh`: dev 75 / test 75, exit 0.
      `./scripts/check-foundation.sh`: exit 0 (első futásban két időzítés-
      érzékeny teszt elhasalt, egyedül és ismételve zöld; a teszt-DB-t
      `db-reset.sh` tisztította).
- [ ] A törölt 1,95 M `match_core` megfigyelés továbbra sincs visszatöltve
      (hely: 10 GB szabad lemez); külön döntés.

## Futott ellenőrzések

- `psql` S1: `staged=548436`, `missing_capture=0`, `missing_source=0`,
  `INSERT 0 548030`, `odds_rows_after=548795`.
- `cargo fmt --all --check` → exit 0.
- `cargo test -p football-kittybot --lib -- --test-threads=1` → 44 passed.
- `cargo test -p football-kittybot --lib store -- --test-threads=1` → 2 passed.
- `cargo build -p footballd --features obscura`, `install-footballd-agent.sh`
  → daemon újraindítva; log: `napi Kitti Labor verzió kész … v1 samples=11920`.
- Élő `kitty-bot best-of --variants` (v1 és a legfrissebb v2) → számok fent.
- `kitty-bot lab-report --days 3` → 152 futás, korrigált verdiktek.

## Nem ellenőrzött / nyitott

- A teljes `cargo test --workspace` a zárás előtt fut; eredménye a következő
  checkpontban (a szelet-csomag nagy volt).
- A visszatöltés csak a `match_odds` sort hozta vissza; a
  `match_insight` (110 734), `match_stats` (152 396), `standing` (159 566),
  `match_events` (33 127) és a törölt `match_core` sorok továbbra is csak a
  CSV-ben és a 11:36-os dumpban vannak. Ezek a meccs-részletező és a Forebet
  megjelenítés miatt külön döntési pont.
- A `forebet-hist-v1` verzió 0 mintás (nincs árazott predikciója); a védőág
  helyesen kihagyja, de a korábbi üres sora 2026-12-25-ről megmaradt.
- S4 és S6 nem indult el.

## Következő döntési pont

1. A teljes megfigyelés-helyreállítás (insight/stats/events/standing) a
   CSV-ből vagy a 11:36-os dumpból?
2. S4 (modell) vagy S6 (felület) legyen a következő szelet?

## S6 — főoldal és meccsrészletező vizuális frissítése

**Munkakönyvtár:** külön `/private/tmp/football-app-v2-ui-refresh` worktree,
`feat/ui-home-match-detail` branch, kiinduló commit `9746c2f`. Az eredeti
`feat/kitti-labor-backtest` munkakönyvtár adatjavító módosításaihoz nem nyúltam.

- [x] A főoldali hét KPI-chipből három maradt; a hatos, fix magas widgetrács
      három alacsony panel lett (nap fókusza, értékjelöltek, adatlefedettség).
      A nyitóképernyőről kikerült a ritkán kitöltött Elo- és piacmélység-kártya.
- [x] A meccsrészletező lapjai egyenként jelennek meg, a scoreboard és a
      tartalom olvasási szélessége korlátozott, a dupla cím megszűnt.
- [x] Élő meccsnél a napi nézetből átadott állás tartalék a később frissülő
      részletező válasza mellé. A 2026-12-26-i Sheffield United–Middlesbrough
      nézetben a lista és a hero is 1–0-t mutatott.
- [x] A magyar feliratok és AX-címkék visszaolvasva; a főoldal, részletező és
      „Elemzés” szekció valódi macOS appban megnyitva.
- [ ] A részletezőben Tab esetén a főoldali rejtett fókuszmodell átadja a
      kezelést a natív fókuszláncnak. A valódi appban a részletező Tab-próbája
      nem adott egyértelmű célvezérlő-fókuszt, ezért teljes billentyűzetes
      hozzáférésként nem igazolt.

**Futott ellenőrzések:**

- `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test`
  (`apps/FootballAppCore`) → **226 teszt, 0 hiba**.
- `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test
  -project apps/FootballApp.xcodeproj -scheme FootballApp -destination
  'platform=macOS' -only-testing:FootballAppTests CODE_SIGNING_ALLOWED=NO`
  → **162 teszt, 0 hiba**, `** TEST SUCCEEDED **`.
- `git diff --check` → exit 0.
- Teljes scheme-próba: a 162 app unit teszt zöld volt, de az UI-runner nem zárt
  le; megszakítottam és a célzott app unit tesztet sikeresen külön lefuttattam.

**Nem ellenőrzött:** VoiceOver felolvasás, teljes Tab-fókuszkör, világos mód és
a keskeny ablak vizuális ellenőrzése. Ezek nem voltak bepipálva. A részletező
1920×1080-as macOS ablakban vizuálisan ellenőrizve; a screenshot az
Áttekintésre korlátozott tartalmat mutatott. A Tab-próba során a felső
navigáció állapota változott, de az AX fókuszjelentés a főablakon maradt.

**Visszaállás:** a szelet UI- és dokumentációs fájljai külön branch-en vannak;
`git revert` a szelet commitján visszaállítja őket.

**Következő döntési pont:** a fennmaradó VoiceOver/Tab/téma ellenőrzés és a
keskeny ablak mérése; az UI-szelet ezek nélkül nem teljesen igazolt.

## S7 — meccs-adatlap bővített információs szerkezete (folyamatban)

- [x] Adatleltár: saját modell/market outcome, Forebet tippek és találati
      mezők, támadó/védekező coverage, események, lövések, lineup/játékosok,
      sérülések, forma, H2H és tabella.
- [x] Három külön rész került a fázisfülek közé: **Bíró**, **Büntetők**,
      **Szögletek**. A bírókártya a rögzített nevet és meccs-lap/fault adatot
      mutatja; a büntetőlap külön kezeli a kihagyott büntetőt és párbajt; a
      szögletlap külön mutatja a mérkőzésértéket és a pre-match átlagot.
- [x] A hiányzó adat nem válik nullává. Nem állítunk bírói szezonstílust és
      nem rajzolunk szöglet-idővonalat, mert ilyen adat nincs a jelenlegi
      klienskontraktban.
- [x] Valódi appablak ellenőrizve. A telepített appfolyamat automatikusan
      újraindult az alap bundle ID-val, ezért a friss worktree build ideiglenes
      egyedi bundle ID-t kapott. A 13 tab megjelent; a live Bolton–Burnley
      meccsen a Büntetők forrás szerinti üres állapota és a Szögletek 5 meccses
      pre-match átlaga látszott. Screenshot: Büntetők kártya 1440×680-on.
- [x] A Bíró tabot is ellenőriztem: bíró hiányakor „Nincs adat” magyarázat
      jelent meg, kitalált név vagy mutató nélkül.
- [x] A rövid tabcímkék magyarosítva: „Modell és piac”, „Meccs előtt”,
      „Források és háttér”; a büntető-szekció a párbaj-score mezőket is kezeli,
      a szögletmintánál nincs hamis 0 elemszám.

**Futott ellenőrzések:**

- `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test`
  (`apps/FootballAppCore`) → **227 teszt, 0 hiba**.
- `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test
  -project apps/FootballApp.xcodeproj -scheme FootballApp -destination
  'platform=macOS' -only-testing:FootballAppTests` → **162 teszt, 0 hiba**,
  `** TEST SUCCEEDED **`.
- Ugyanez külön `-derivedDataPath /private/tmp/football-app-v2-ui-derived`
  útvonallal is → **162 teszt, 0 hiba**, worktree források lefordítva.
- `swift test --filter MatchDetailSectionTests` → **11 teszt, 0 hiba**.
- `git diff --check` → exit 0.

**Nem ellenőrzött:** keskeny ablak és VoiceOver/Tab; a fázisonkénti elrendezés
pre-match és befejezett meccsen. A friss élő nézet és üres állapot ellenőrizve.
Commit/push/merge még nem történt.

### S7 folytatás — modell-előnézet és elérhető szekciók

- [x] A „Meccs előtt” lap külön 1X2 sávkártyán mutatja a saját modellt
      (verzió, quality, rögzítési idő), mellette csak tényleges adat esetén
      jelenik meg a Forebet 1X2. A kezdés utáni rögzítés figyelmeztetést kap.
- [x] Az előzetes összefüggéskártya összekapcsolja az Elo-különbséget,
      tabellahelyet, utolsó öt meccs pontját, gól/xG átlagát és H2H mintát.
- [x] A fül-sor fázissorrendben csak a ténylegesen elérhető szekciókat
      jeleníti meg. Hiányzó adatfrissítés közben az eltűnő aktív fül helyett
      az Áttekintés választódik ki.
- [x] Valódi appban a közelgő Stoke–Wrexham meccsen ellenőriztem a modell
      (42/31/27%), összefüggések és pre-match támadó/védekező, szöglet,
      fegyelmi értékek megjelenését. Az adat nélküli bíró, büntető, esemény,
      felállás és lövés fülek eltűntek.
- [x] Befejezett Western Sydney–Newcastle meccsen ellenőriztem a 4–2,
      félidei 2–1 állást, a várakozás–valóság összevetést, az eseményfeed
      hiányának státuszát, csapatformát és a ligaátlaghoz viszonyított
      támadó/védekező mutatókat.
- [x] Élő Eastleigh–Worthing meccsen ellenőriztem az 1–0 állást, modell
      előnézetet és az eseményfeed hiányának státuszát.
- [x] Tottenham–Bournemouth meccsen a saját modell megjelent; Forebet adat
      nem érkezett, ezért nem jelent meg kitalált vagy üres Forebet-kártya.

**Futott ellenőrzések:**

- `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test`
  (`apps/FootballAppCore`) → **226 teszt, 0 hiba**.
- `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test
  -project apps/FootballApp.xcodeproj -scheme FootballApp -destination
  'platform=macOS' -only-testing:FootballAppTests -derivedDataPath
  /private/tmp/football-app-v2-ui-derived` → **162 teszt, 0 hiba**,
  `** TEST SUCCEEDED **`.
- `git diff --check` → exit 0.

**Nem ellenőrzött:** Forebet snapshotot tartalmazó meccs és VoiceOver/teljes
billentyűzetes fókuszkör. A live és lezárt meccs forrása sem adott
esemény-incidenst, így a tényleges eseménysor működését valódi meccsadaton
nem tudtam igazolni. A statisztika nézetet
1040 px és 950 px széles ablakban ellenőriztem, majd az ablakot
visszaállítottam.

**Git zárás:** a szelet `9da015b` commitja felment a
`feat/ui-home-match-detail` branch-re. Merge nem történt: ez a branch az
`origin/main`-tól 73 commit-tal előrébb van, több független fejlesztést is
tartalmaz, így a `main` célágként való használata nem biztonságos.
## S7 — 2026-12-26 forebet bulk import duplikáció-javítása (12:00)

**Gyökér-ok:** 09:00–09:10 között egy külső forebet történelmi bulk import
közvetlenül a v2 DB-be írt: 229 524 meccs, 7 200 csapat, 417 verseny,
230 553 forebet match-ref — audit, raw observation és provenance nélkül.
A bulk import saját ország-sort hozott létre `GB-EN` (England) és `GB-NI`
(Northern Ireland) kóddal a kanonikus `GB-ENG` / `GB-NIR` mellé, ezért az
identitás-egyeztetés ország eltérés miatt nem találta meg a meglévő
versenyeket/csapatokat. Következmény: 18 duplikált angol/észak-ír verseny
(Championship, EFL Cup, EFL Trophy, FA Cup, FA Trophy, Isthmian League,
League One/Two, National League/North/South, NIFL Championship/Premiership,
NPL Premier Division, Premier League, Premier League 2/Cup, SPL Premier
Division), 46 azonos nevű senior csapat-duplikátum, valamint 233 új
`multiple_candidates` review (összesen 244 pending) a forebet csapat-id-kre.

**Javítás (auditált, visszaállítható):**

- `scripts/archive/2026-12/2026-12-26-forebet-country-and-season-fix.sql`:
  `GB-EN` → `GB-ENG` (54 entitás, 24 verseny, 208 csapat ország-hivatkozás),
  `GB-NI` → `GB-NIR`; a 2 duplikált ország-sor törölve; `country_merge` audit.
  Ugyanekkor a 18 bulk verseny calendar-year szezonjai (2024/2025/2026)
  átcímkézve brit szezoncímkékre (2023/24 … 2026/27) — 9 970 meccs.
  Backup: `ops.backup_20261226_*`.
- `scripts/archive/2026-12/run-2026-12-26-forebet-comp-merges.sh`:
  18 `identity merge-competition --force --apply` a kanonikus (régebbi)
  versenybe; a szezon-ütközők összeolvadtak, a többi szezon és meccs átkerült.
- `scripts/archive/2026-12/run-2026-12-26-forebet-team-merges.sh`:
  46 azonos nevű, azonos kontextusú senior csapat `identity merge-team --apply`.
- `footballctl dedupe fixtures --from 2024-01-01 --to 2026-12-31 --apply`:
  37 auto-merge (2 biztonságos + a merge-ek után előkerült azonos kulcsú párok),
  21 kockázatos pár nyitva maradt.
- Kód: `canonical_country_code` leképezi a `GB-EN` → `GB-ENG`, `GB-NI` →
  `GB-NIR` kódokat; új `0061_country_code_canonical_guard.sql` migráció
  `country_code_canonical_check` CHECK-kel tiltja a két nem kanonikus kód
  újbóli létrehozását (test + dev DB-n alkalmazva).
- Rollback: `scripts/archive/2026-12/rollback-2026-12-26-forebet-bulk-dup-repair.sql`
  + a 64 merge payloadja az `ops.entity_merge_archive`-ban, 37 meccs az
  `ops.dedupe_archive`-ban.

**Futott ellenőrzések:** `cargo test -p football-domain canonical_country_code`
→ 3 passed; `scripts/db-check.sh` → OK (75 tábla, 7 szabály, test DB üres);
`/v1/competitions?date=2026-12-26` → 51 verseny, azonos név+ország
duplikátum 0, a National League North/South egyszer szerepel;
`active_duplicate_name_country_pairs = 0`; 64 entitás merge-elve ma,
67 repair audit esemény.

**Nyitott / nem ellenőrzött:** 244 pending review (233-ban v5 bulk csapat
jelölt) — a következő research futás előtt emberi döntés vagy a bulk
forebet csapat-id-k kanonikus linkelése kell; a hosszú nevű/rövid nevű
csapat-aliasok (pl. Dorking vs Dorking Wanderers) és a 21 kockázatos
fixture-pár külön szelet; a bulk importot futtató külső szkript nem a
repóban van (a DB CHECK most a nem kanonikus GB-kódokat tiltja).

## S8 — 2026-12-26 meccsadat-fázisdiagnózis és árva hivatkozások rendezése

**Induló állapot:** a `football_v2_dev` DB-hez csak olvasó mérés készült.
`core.match` 1 468 874; `core.match_result` 1 443 842; `stage.observation`
match_core 3 284 919 sor / 1 460 010 egyedi forráskulcs. A `finished`
eredménysor nélküli 316 meccsből 215 aktív v1 refhez kapcsolható, de a
forrás `match_core` payloadban egyiknél sincs FT/ET eredmény; a további 101
meccsnek nincs aktív forrásrefje. Nem bizonyított materializálási veszteség,
ezért eredmény nem lett kitalálva.

**Diagnózis:** 187 hiányzó `core.match`-azonosítóra 1 960 `fact.provenance`
sor maradt, és 9 aktív source-ref célzott nem létező meccsre. A kapcsolódó
statisztika, esemény, odds, analitika, publish gate és jegyzet táblákban nem
volt árva meccshivatkozás. A részletes adatok szolgáltatói képessége eltérő;
az odds 249 656 meccshez, meccsstatisztika 127 125-höz, insight 32 213-hoz
állt rendelkezésre méréskor. Ezek nem minden meccsre elvárható mezők.

**Javítás:**

- `scripts/archive/2026-12/2026-12-26-orphan-match-provenance-reconciliation.sql`
  auditba mentette mind a 1 960 provenance sort és a 9 aktív refet, a stale
  provenance sorokat eltávolította, a nem létező célra mutató refeket
  `rejected` státuszba tette; a forrásmegfigyelések változatlanul megmaradtak.
- Visszaállítás: `scripts/archive/2026-12/rollback-2026-12-26-orphan-match-provenance-reconciliation.sql`.

**Ellenőrzés:** dry-run 187 azonosító / 1 960 provenance / 9 ref; apply
`INSERT 187`, `UPDATE 9`, `DELETE 1960`; utóellenőrzés: árva provenance 0,
aktív dangling match-ref 0. A lezárt, eredmény nélküli 316 meccs forrásoldali
hiány maradt; a jelenlegi mérések nem bizonyítják, hogy minden forrás feed
teljes vagy hogy minden adatcsoport minden meccsnél elérhető.

**Nyitott:** a forrásoldali eredménygapekhez meccsenkénti forráskutatás kell;
a match detail API és a kliens megjelenítési fallbackjeit külön kapuval kell
ellenőrizni. A `main` integráció előtt a 75 commitú UI feature branch teljes
Rust/Swift ellenőrzése és a lokális, még nem commitolt Forebet-javítások
szűkített stagingje szükséges.

## Git-integráció és végső kapuk (2026-12-26, 16:43)

A fenti S8 „Nyitott” rész az integráció előtti állapotot rögzíti. A UI és
trends ágakat az integrációs `feat/ui-home-match-detail` branch egyesíti;
ehhez került rá a Forebet és az árva match-ref javítás is. A `main` frissítése
előtt elvégzett ellenőrzések:

- Rust: `cargo test --workspace -- --test-threads=1` zöld; `cargo fmt --all
  --check` zöld; `cargo clippy --workspace --all-targets -- -D warnings`
  zöld.
- macOS app unit tesztek: `xcodebuild test ... -only-testing:FootballAppTests`
  169 passed, 0 failed. A Signals accessibility teszt duplikált mintát adott
  hozzá a `SignalsAX.all` katalógushoz; a tesztjavítás után újrafuttatva zöld.
- UI automatizálási tesztek külön nem igazolhatók: korábbi futás elakadt az
  automation mode bekapcsolásánál; a telepített Xcode és CoreSimulator verziója
  is eltér. A valódi nézetellenőrzés és a unit suite eredménye ettől független.
- A fejlesztői DB-ben a provenance-orphan és aktív dangling match-ref száma 0;
  a 316 hiányzó eredmény forrásoldali gap maradt. A részletes statisztika,
  esemény, lineup, bíró, odds és egyéb fact hiánya szolgáltatói lefedettségtől
  függ, ezért nem tekinthető automatikusan pipeline hibának.

**Integrációs állapot:** a záró tesztjavítás commitja `9288bd5`. A távoli
`main` fast-forward frissítése `ee11868` → `9288bd5` sikeres, a helyi `main`
is ehhez szinkronizálva. A `feat/ui-home-match-detail` távoli branch ugyanitt
áll; az integrációs worktree tiszta. A helyi Kitti ág előző négy commitja már
része volt a `main` történetének; a külön commitolt adatjavítás a mainen a
cherry-pickelt `7e66388` commitban van.
