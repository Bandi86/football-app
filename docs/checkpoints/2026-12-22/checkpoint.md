# 2026-12-22 — teljes rendszerellenőrzés és bughunt (Forebet integráció után 1 nappal)

Branch: `feat/forebet-research-integracio`, kiinduló HEAD: `55c33bc`.
Cél: a 2026-12-21-i Forebet-integráció + daemon-telepítés utáni első teljes
napi ciklus, API, kliens, adatminőség és kapu-lánc ellenőrzése; talált hibák
rögzítése, a biztonságosan javítható hibák javítása.

## Induló állapot

- `hu.bandi86.football.v2` launchd szolgáltatás: `state = running`, pid **917**,
  `footballd` a telepített binárisból.
- macOS kliens: `FootballApp` pid **420**, `~/Applications/FootballApp.app`.
- Mentett állapot (2026-12-21): 12-21 112–113 kanonikus meccs, 12-22 90–91,
  `fact.match_insight.forebet` feltöltve, 0 forebet review.
- Lemez: 8,1 GiB szabad az induláskor; a Rust/Swift kapuk után 5,5 GiB.

## Mért eredmények

### Napi automatikus folyamat (2026-12-22 reggel)

- Research discovery + catchup (12-15…12-21) + 12-22 napi szinkron lefutott;
  12-22 research napi fájl 93 sor, ebből 73 forebet-származású (51 forebet-only);
  12-23 research 73 sor (forebet még nincs benne).
- Kanonikus meccsszám (Europe/Budapest nap): 12-18 **220**, 12-19 **836**,
  12-20 **663**, 12-21 **113**, 12-22 **91**, 12-23 **25**.
- `fact.match_insight.forebet` lefedettség: 12-18 162/220, 12-19 703/836,
  12-20 540/663, 12-21 75/113, 12-22 **78/91**, 12-23 0/25.
- Forebet-származású research UID-k kanonizálása: 12-20 630/630, 12-21 89/89,
  12-22 73/73 — **0 hiányzó**.
- `ops.job`: összesen 3032 done, 43 cancelled, 17 pending (mind a 12-22-i
  későbbi órás slot), **0 failed**; az `ops/status` szerint 2 függő review
  (tipplap „Mainz”, openfoot „Krasava Ypsonas FC”), 0 nyitott breaker.

### API füstteszt (élő, 127.0.0.1:49372)

| Végpont | Eredmény | Idő |
|---|---|---|
| `GET /v1/health` | 200 `{"status":"ok"}` | 4 ms |
| `GET /v1/day/2026-12-22` | 200, 85 meccs (a 91 DB-sorból 6 `date_only` scheduled eredmény nélkül S317 szerint rejtett), 78 forebet insight | 67–114 ms |
| `GET /v1/day/2026-12-21` | 200, 101 meccs | 243 ms |
| `GET /v1/day/2026-12-23` | 200, 2 meccs (23 `date_only` scheduled rejtett) | — |
| `GET /v1/match/{id}` (12-22, forebet-os) | 200, `insight.forebet` jelen van (11 piac, forma, H2H, tabella stb.) | 62 ms |
| `GET /v1/search?q=Arsenal` | 200, 16 találat | 131 ms |
| `GET /v1/team/{id}` | 200, részletek + 4 kapcsolódó meccs | 178 ms |
| `GET /v1/teams` | 200, teljes lista (110 KB) | 326 ms |
| `GET /v1/competitions?date=2026-12-22` | 200, 30 verseny, az árván maradt „Italian Supercoppa” nem jelenik meg | — |
| `GET /v1/ops/status` (ops token) | 200 | 128 ms |

A `read_token`-nel kért `/v1/ops/status` 401 — elvárt (ops token kell).
A napi API-szám és a DB-szám eltérése nem hiba: a `fetch_day` S317 szűrője
a `date_only` és eredmény nélküli sorokat rejti; `include=all` mellett is ez a
szándékolt viselkedés.

### Kapuk

- [x] `cargo fmt --all --check` → exit 0.
- [x] `cargo clippy --workspace --all-targets -- -D warnings` → exit 0.
- [x] `scripts/check-swift.sh` → **226 teszt, 36 suite, 0 hiba**, exit 0.
- [x] `cargo test --workspace -- --test-threads=1` (`.env` betöltve) →
  **1048 passed, 0 failed**, exit 0. (Az első, env nélküli futás egyetlen
  bukása a `migrated_test_database_is_reachable` volt `TEST_DATABASE_URL`
  hiánya miatt — környezeti hiba, nem kód; a teszt env-vel külön is zöld.)
- [x] `scripts/db-reset.sh` (csak `TEST_DATABASE_URL`, 53 migráció) +
  `scripts/check-foundation.sh` → **exit 0**; `scripts/db-check.sh`:
  dev OK (68 tábla, 7 szabály), test OK (0 üzleti sor, 0 worker sor).
- [x] Új linker-tesztek: `foreign_country_active_ref_is_trusted_without_domestic_namesake`,
  `foreign_country_ref_opens_review_when_domestic_namesake_exists`;
  `cargo test -p football-identity --test linker -- --test-threads=1` →
  **23 passed, 0 failed** (a két új teszt javítás előtt piros volt).

### Talált hibák és javítások

#### F1 — Al Hilal Al Sudani: két entitás + ismétlődő review (JAVÍTVA, majd a catchup újranyitotta → linker-bug javítva)

- Gyökér: a `forebet:7533` forrás-ID két ország versenyében szerepel
  (12-18 ruandai Premier League, 12-22 szudáni Premier League). A 12-21-i
  lezárás után két entitás maradt: RW (`01a298cd-aa7e-…`) és SD
  (`01a298e4-d9d7-…`); az aktív `forebet:7533` ref az SD-re mutatott.
- Első javítás (09:05): RW ghost country RW→SD (audit `team_context_fix`),
  majd `merge-team --via-alias --apply` az SD entitásba (1 meccs + 1 standing
  átmozgatva); a pending review elutasítva. Utána egyedül az SD entitás maradt
  (2 meccs), ref rajta.
- **A 09:14-i catchup-2026-12-18 ismét létrehozta a duplikátumot**: új RW
  entitás `01a29cd1-6958-7784-bf13-7354477d6ced` (0 meccs, 1 alias, 1 ref),
  és a `forebet:7533` refet erre mozgatta; a create-on-miss review
  (`01a29cd1-694c-…`) automatikusan `approved` lett. A 12-18-i meccs a SD
  entitáson maradt (S289).
- Kódbeli gyökér: `linker.rs` S318 `skip_ref` blokkja `context_matches`-szel
  döntött, amely az ORSZÁGOT is összeveti. A 12-18-i sor kontextusa RW, az
  aktív ref entitása SD → `skip_ref = true`; mivel az RW-ben nincs azonos
  nevű entitás (a ghostot összevontuk), a S259 `force_review` nem lépett,
  így a linker `NotFound` → `create_on_miss` → új csapat keletkezett.
  Ugyanez minden olyan stabil forrás-ID-nál duplikál, amely más országú
  versenysorban fordul elő.
- Javítás: az S318 `skip_ref` csak a nem/korosztály/ág kontextust nézi
  (ország nélkül); az ország-ütközést a S259 `force_review` kezeli továbbra
  is (ha van hazai azonos nevű entitás, review nyílik és nem linkel a
  külföldire). Két új integrációs teszt
  (`foreign_country_active_ref_is_trusted_without_domestic_namesake`,
  `foreign_country_ref_opens_review_when_domestic_namesake_exists`) javítás
  előtt piros, utána zöld; a linker teljes suite 23/23 zöld.
- Adatjavítás a második entitásra: RW→SD country (`core.team` +
  `identity.alias`, audit `team_context_fix`), majd `merge-team --from
  01a29cd1-… --to 01a298e4-… --via-alias "forebet:7533 Al Hilal Al Sudani
  (RW->SD, azonos klub / sudani Premier League, 2026-12-22 catchup)" --apply`
  → **0 meccs, 1 ref átmozgatva, 1 alias eldobva**, victim merged.
- Telepítés: új `footballd` (sha256 `8aba6313f3a6a8cf…`) és `footballctl`
  (a telepített példány a linker-javítással épült) az agent binbe, backup
  `*.bak-20261222-0919`; `launchctl kickstart -k` → fut (útközben a daemon
  egyszer újraindult, pid 15219, nincs hiba a naplóban).
- **End-to-end igazolás**: a javított daemonnal egy új catchup-2026-12-18
  job (`time_window=2026-12-23`, hogy a unique kulcs ne ütközzön) lefutott
  (`done`, attempts=2 a daemon-restart miatti reclaim miatt, failed=0):
  - nem jött létre új Al Hilal entitás (3 sor összesen: 1 élő SD 2 meccsel,
    2 merged),
  - a `forebet:7533` ref az SD entitáson (`01a298e4-d9d7-…`),
  - pending review maradt **2** (tipplap Mainz, openfoot Krasava — nem forebet),
  - 12-18 kanonikus **220**, forebet insight **162** (változatlan), failed job 0.

#### F2 — FAR Rabat / AS FAR + CAF Confederations Cup duplikátum (NYITOTT)

- A 12-19-i `AS FAR – Azam FC` (`01a28d24-…`, CAF Confederation Cup,
  research:espn) és `FAR Rabat – Azam FC` (`01a29cb5-…`, CAF Confederations
  Cup, research:forebet:2566021) duplikátum: azonos kickoff (12-19 20:00),
  azonos eredmény, de két csapat-entitás (`AS FAR` LY országgal, 7 meccs;
  `FAR Rabat` MA, 622 meccs) és két verseny-entitás (`CAF Confederation Cup`
  100 meccs; `CAF Confederations Cup` 2 meccs, ebből az egyik 12-20
  `Ahly Cairo – Raja Casablanca`).
- Az `integrity` 12-19: `azonos csapatpár azonos napon: 1`; a 12-19-i
  checkpoint §9.2 „merge-elve” állítás ezt a párt nem fedi (a lapon a
  duplikátum továbbra is látható).
- `dedupe variants --date 2026-12-19 --allow-loose --cross-competition`
  dry-run felismeri, de a survivor a rossz országú `AS FAR` sor lenne; a
  `merge-competition` a két név eltérése miatt elutasítja. Javaslat külön
  szeletre: előbb az `AS FAR` csapat + `CAF Confederations Cup` verseny
  auditált összevonása a helyes entitásokba, utána a fixture merge.
- Egy másik 12-19/20-as pár: `MAFCO – Mighty Wanderers` 12-19 finished
  (`01a298d6-…`) vs 12-20 scheduled (`01a2603f-…`), azonos csapatpár,
  különböző szezon-sor; a `dedupe variants` dry-run jelzi.

#### F3 — Premier League 2: U23s vs U21 duplikátumok (NYITOTT)

- A forebet 12-21-i ingestje 21 csapatnévből **42 U23s entitást** hozott
  létre (egy senior, egy youth kontextusú sor névenként; többnek 0 meccse
  van), miközben a kanonikus forrásokban ugyanezek a klubok `U21` néven
  léteznek (pl. Arsenal U21 96 meccs). A youth-korosztály-guard miatt a
  linker nem kötötte őket össze, és a review-kból approve-create lett.
- A 12-16…12-24 ablak PL2 meccsein **4 valódi duplikált fixture** van
  (`Burnley U21 – Middlesbrough U21` 12-18, `Liverpool U21 – Aston Villa U21`
  12-19, `Leicester U21 – Chelsea U21` 12-21, `Sunderland U21 – Fulham U21`
  12-21; mindegyik mellett forebet `U23s` pár). A `dedupe aliases` dry-run
  csak a Liverpool/Aston Villa párt találja meg; a többi névvariáns a
  hasonlósági küszöb alatt marad.
- Javaslat: külön szelet, mert összevont csapat- és meccs-döntések sora
  (előbb a 42 U23s entitás konszolidálása a meglévő U21 entitásokba, utána a
  4 fixture merge; a 12-21-i „2 U23 merge-elve” állítás csak 2 névre igaz).

#### F4 — Árva `Italian Supercoppa` verseny-entitás (NYITOTT)

- A 12-22-i S37e auto-dedupe az `Internazionale – Lazio` duplikátumot a
  `Super Cup` (IT) verseny alá vonta, de az újonnan létrehozott
  `Italian Supercoppa` (`01a29c80-cc03-…`, 0 meccs, ország NULL, 1 season,
  1 alias, 1 ref) entitás árván maradt. Az API `/v1/competitions` listájában
  nem jelenik meg. Törlés/merge külön jóváhagyást igényel (visszafordíthatatlan
  művelet; a `merge-competition` a névkülönbség miatt elutasítja).

#### F5 — Egyéb adatminőségi jelzések (NYITOTT)

- 12-18…12-22 `integrity`: **OK — de ADATHIÁNY**, 0 cross-source duplikátum,
  0 failed job; a 12-21-i **44** lejárt scheduled eredmény nélkül, 12-22-n
  **1** (`Al Rabita Alsilaim – Al Hilal Al Sudani`, 01:00 date_only,
  forrás szerint még scheduled).
- A `dedupe variants`/`dedupe aliases` további jelöltjei a 12-16…12-24
  ablakban: `Asteras Tripolis B` vs `Asteras Tripolis` (12-21, azonos
  kickoff/eredmény), `Bari U19 – Frosinone U19` vs `Frosinone U20` (12-19),
  `Ponte da Barca – Chaves` (date_only scheduled 12-20) vs `Chaves II`
  (finished 16:00, 12-20), `MAFCO` 12-19/20; ezek egy része valós
  korosztály/tartalék különbség vagy forrás-elnevezés, ezért nem
  automatikusan merge-elendő.
- Globális `integrity` / `/v1/ops/status`: **FAIL**, `duplicate_kickoff_groups:
  434`, `duplicate_fixture_groups: 435`; mind a 434 csoport 1994–2014 közötti
  történelmi v1-import sor (a 2026-12-i ablakban 0). A napi riportok ettől
  függetlenül zöldek; ez külön történelmi adósság.
- Napló: 0 valódi ERROR (a nap egyetlen ERROR sora a saját kézi
  catchup-teszt jobom `time_window` hibája volt, a teszt-sor törölve);
  43 `slow statement` WARN (`SELECT e.id AS entity_id…` entitás-keresés),
  354 canonicalize WARN (frozen státusz/névvariáns/ismeretlen bíró),
  34 research WARN hiányzó detail-fájl (12-15).

## Visszaállítás

- F1 adatjavítások: két összevonás archiválva az `ops.entity_merge_archive`-ban
  (survivor `01a298e4-d9d7-…`, duplicate `01a298cd-aa7e-…` és
  `01a29cd1-6958-…`); a két country-változás (RW→SD) `ops.audit_event`
  (`team_context_fix`) soraiban; a review-döntések a `review_queue` soraiban.
- Kód visszaállítás: `git revert` a linker-javító commitra + előző
  `footballd`/`footballctl` visszamásolása a `*.bak-20261222-0919` backupból.
- A napi teszt-sorok: a hibás `time_window`-ú job (`39235f56-…`) törölve; a
  catchup-utasítások (`d14d3ae1-…`, `b93dcd24-…`) `done` állapotban
  maradnak (a `time_window` csak a unique kulcs, a cél-napot az entity_key
  adja). `ops.job` failed = 0.

## Következő döntési pont

1. F2/F3/F5 duplikátum-konszolidáció (előbb FAR/CAF, majd U23s→U21) külön
   szeletként, dry-run + auditált merge-ekkel.
2. F4 árva `Italian Supercoppa` törlése/merge-elése (jóváhagyás kell).
3. A `slow statement` (entitás-keresés) indexelése külön teljesítmény-szelet.
4. A `footballctl` telepített példányának szinkronizálása a legfrissebb
   builddel, ha a következő kód-szelet úgyis újraépít (a lényegi linker-fix
   már benne van).
