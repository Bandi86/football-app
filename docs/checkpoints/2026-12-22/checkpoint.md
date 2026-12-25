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
- [x] F2–F5 + slow statement szelet után: `cargo fmt --all --check` exit 0;
  `cargo clippy --workspace --all-targets -- -D warnings` exit 0;
  `cargo test --workspace -- --test-threads=1` → **1055 passed, 0 failed**
  (152 teszt-binary, köztük az új `merge_fills_missing_forebet_from_victim_insight`
  és `entities_by_normalized_name_matches_canonical_and_team_name_once`);
  `scripts/db-reset.sh` (54 migráció, új 0054) + `scripts/check-foundation.sh`
  exit 0; `scripts/db-check.sh` dev+test OK (68 tábla, 7 szabály).
  Swift változatlan, nem lett újrafuttatva (korábbi mérés: 226 teszt/36 suite zöld).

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

#### F2 — FAR Rabat / AS FAR + CAF Confederations Cup duplikátum (JAVÍTVA)

- Gyökér: a 12-19-i `AS FAR – Azam FC` (`01a28d24-…`, CAF Confederation Cup,
  research:espn) és `FAR Rabat – Azam FC` (`01a29cb5-…`, CAF Confederations
  Cup, research:forebet:2566021) duplikátum: azonos kickoff (12-19 20:00),
  azonos eredmény, de két csapat-entitás (`AS FAR` LY országgal, 7 meccs;
  `FAR Rabat` MA, 622 meccs) és két verseny-entitás (`CAF Confederation Cup`
  100 meccs; `CAF Confederations Cup` 2 meccs, ebből az egyik 12-20
  `Ahly Cairo – Raja Casablanca`).
- Javítás (auditált): `AS FAR` `core.team.country_id` LY→MA
  (`ops.audit_event` `team_context_fix`), majd `identity merge-team
  --via-alias --apply` a `FAR Rabat`-ba (7 meccs, `research:espn:21801` ref,
  alias; `FAR Rabat` 628 meccs, refek `research:fm:102035,research:espn:21801`);
  `Ahly Cairo` XX→EG (`team_context_fix`), majd `merge-team --via-alias
  --apply` az `Al Ahly`-ba (1 meccs, `forebet:3575` ref átmozgatva);
  `CAF Confederations Cup` `merge-competition --force --apply` a
  `CAF Confederation Cup`-ba (2 meccs, 1 ütköző season, 1 alias, 1 ref;
  áldozat 0 meccs, merged; a `--force` csak a fold-olt név-ellenőrzést
  kerülte meg, az ország- és a meccsszám-őr nem sérült: 1 > 0).
- Duplikátumok: `dedupe pair` a 12-19 `FAR Rabat–Azam FC` és 12-20
  `Al Ahly–Raja Casablanca` párra (survivor mindig a helyes, refes sor);
  `ops.dedupe_archive` 2 sor. Ellenőrzés: `integrity --from 2026-12-19
  --to 2026-12-20` → 0 duplikált kickoff/fixture/csapatpár, verdict OK;
  12-19 792, 12-20 624 eredményes meccs.

#### F3 — Premier League 2: U23s vs U21 duplikátumok (JAVÍTVA)

- Gyökér: a forebet 12-21-i ingestje 21 csapatnévből 42 U23s entitást hozott
  létre (senior és youth kontextusú sor névenként), miközben a kanonikus
  forrásokban ugyanezek a klubok `U21` néven léteznek; a youth-korosztály-guard
  miatt a linker nem kötötte őket össze. Összesen 50 új U23s entitás volt
  (42 PL2 + 4 PL Cup + 4 PT Liga Revelação).
- Javítás: 22 entitás kontextusa senior→youth/youth (`team_context_fix`
  audit: 21 senior U23s + `AFC Bournemouth Academy`), majd **51**
  `identity merge-team --via-alias --apply` (21 PL2 klub × 2 U23s entitás +
  Brighton `v1`/livescore variánsok + Bournemouth `fm`/`Academy`/`U23` +
  `West Brom U21` + Charlton/Ipswich/Millwall U23), mind `rc=0`, 0 bukás.
  A 4 PT Liga Revelação U23 (Felgueiras, Moreirense, Penafiel, União Leiria)
  youth/youth maradt, mert nincs azonos kontextusú U21 párjuk.
- Meccs-duplikátumok: 11 `dedupe pair` (Arsenal + 10 PL2 fixture) a gazdagabb
  U21 survivor felé; az áldozatok archívumban, a `forebet` refek a survivorön.
  A `merge_duplicate` `ON CONFLICT (match_id, source_id) DO NOTHING` ága
  miatt a 11 forebet blokk nem került át a survivor meglévő research insight
  sorára; ezeket az archívumból visszaállítottuk (`fact.match_insight.forebet`,
  audit `match_insight_forebet_restore` 11 sor), és a `dedupe.rs`-ben a
  merge mostantól `forebet = COALESCE(meglévő, áldozat)`-ot ír, új
  integrációs teszttel (`merge_fills_missing_forebet_from_victim_insight`).
- Ellenőrzés: `integrity --from 2026-12-18 --to 2026-12-23` → 0 duplikált
  kickoff/fixture/csapatpár, verdict OK (adathiány); PL2/PL Cup meccsek
  12-18: 6 (5 forebet ref, 6 forebet insight), 12-19: 2 (1/2), 12-21: 7
  (6/7), 12-22: 2 (2/2); pending review 2, failed job 0.

#### F4 — Árva `Italian Supercoppa` verseny-entitás (JAVÍTVA)

- Gyökér: a 12-22-i S37e auto-dedupe az `Internazionale – Lazio` duplikátumot
  a `Super Cup` (IT) verseny alá vonta, de az újonnan létrehozott
  `Italian Supercoppa` (`01a29c80-cc03-…`, 0 meccs, ország NULL, 1 season,
  1 alias, 1 ref) árván maradt; az API `/v1/competitions` listájában nem jelent
  meg.
- Javítás: `identity merge-competition --from 01a29c80-cc03-… --into
  01a298e4-290c-… --force --apply` → 0 meccs, 1 ütköző season (2026/27,
  üres áldozat), 1 alias, 1 ref; az áldozat `merged_into_id` a `Super Cup`-ra
  mutat, `ops.entity_merge_archive` + `competition_merge` audit rögzítve.
  A `--force` csak a fold-olt név-ellenőrzést kerülte meg; a meccsszám-őr
  (1 > 0) és az ország-ellenőrzés nem sérült. Az `Internazionale–Lazio`
  (12-22 21:00) a `Super Cup` IT alatt maradt.

#### F5 — Történelmi globális duplikátumok (JAVÍTVA)

- Gyökér: globális `integrity` **FAIL**, `duplicate_kickoff_groups: 434`,
  `duplicate_fixture_groups: 435`; mind a 434 kickoff-csoport 1994–2014
  közötti, csoportonként 2 sor: egy ref nélküli (2026-11-17) és egy
  `v1-import:v1-*` refes (2026-11-19/12-06), azonos verseny/szezon/kickoff/
  csapatok/eredmény. A plusz 1 fixture-csoport a 2023-09-04-i
  `Inter Miami – LAFC` (04:00 vs 07:09 CEST, mindkettő v1-import refes).
- Kockázat: 1 párnál eltért az eredmény (`Hearts – Rangers`, 2004-03-13,
  ref nélküli 0-0 vs refes 1-1); webes ellenőrzés (ESPN, BBC, Rangers,
  Transfermarkt) 1-1-et igazol, ezért a refes `v1-import` sor maradt. A
  `Inter Miami – LAFC` helyes kickoffja 04:00 CEST (02:00 UTC) és eredménye
  1-3 (ESPN/BBC/Transfermarkt); ez a sor maradt, a 07:09-es pár archiválva.
- Javítás: **435** `dedupe pair` (apply-only) a refes/helyes sor felé, 0 bukás;
  `ops.dedupe_archive` 435 új sor (teljes payload, visszaállítási út), a
  túlélőkhöz átkerült a hiányzó provenance/odds/stats, az áldozat refjei
  (a MLS párnál mindkét v1 ref a túlélőn). `core.match` 1,235,214 → **1,234,766**
  (−448: F2 2 + F3 11 + F5 435). Ellenőrzés SQL: `dup_kickoff_groups=0`,
  `dup_date_groups=0`, árva match-ref 0, aktív ref összevont entitáson 0.
- Globális `footballctl integrity` (teljes történeti futás, 55 s):
  `verdict: OK — de ADATHIÁNY`; `duplicate_kickoff_groups=0`,
  `duplicate_fixture_groups=0`, `unresolved_duplicate_fixture_groups=0`,
  `same_pair_same_instant_groups=0`, `orphan_provenance=0`,
  `active_refs_to_merged=0`, `active_match_refs_without_match=0`,
  `failed_jobs=0`, `open_breakers=0`, `pending_reviews=2`,
  `stale_scheduled_without_result=68`, `withheld_gates=2535`.
  A `same_pair_same_day_groups=55` nem blokkoló review-jelzés (a
  `has_hard_failures` nem tartalmazza); mind az 55 „erős” név-közeli
  csoport, évekre bontva: 2007: 1, 2011: 2, 2013: 3, 2015: 18, 2016: 15,
  2019: 3, 2022: 1, 2023: 1, 2025: 2, 2026: 9 — **2026-12: 0**. A 9 db
  2026-os csoport 2026-03…2026-10 közötti (tartalék-csapatok, pl.
  `Banfield` vs `Banfield Res.`, `Gent II`, illetve név-variáns gyanúk:
  `Beerschot VAC` vs `Beerschot`, `Neftçi` vs `FK Neftchi`, `Tomislav` vs
  `Tomislav Donji Andrijevci`, `Chindia Târgoviște` vs `Chindia Targoviste`,
  `Concordia Chiajna` vs `Concordia`, `Brito` vs `Brito FC`). Egyik sem
  érinti a 2026-12-i ablakot; a `dedupe same-day` dry-run csak jelzés,
  nincs automatikus merge.

#### F5 melletti egyéb jelzések (nem blokkoló)

- 12-18…12-22 `integrity`: **OK — de ADATHIÁNY**, 0 cross-source duplikátum,
  0 failed job; a 12-21-i 44 lejárt scheduled eredmény nélkül, 12-22-n 1
  (`Al Rabita Alsilaim – Al Hilal Al Sudani`, 01:00 date_only, forrás szerint
  még scheduled).
- További nyitott, nem automatikusan merge-elendő jelöltek:
  `Asteras Tripolis B` vs `Asteras Tripolis`, `Bari U19 – Frosinone U19` vs
  `Frosinone U20`, `Ponte da Barca – Chaves` vs `Chaves II`, `MAFCO` 12-19/20;
  ezek korosztály/tartalék/forrás-elnevezés miatt külön döntést kérnek.
- Napló: 0 valódi ERROR; a diagnosztika idején 248 `slow statement` WARN
  érkezett a `SELECT e.id AS entity_id…` entitás-keresésre (lásd lent),
  összesen 3930 slow statement; 354 canonicalize WARN és 34 research WARN
  hiányzó detail-fájl (12-15) változatlan.

#### Slow statement — entitás-keresés (JAVÍTVA)

- Gyökér: az `entities_by_normalized_name` SQL-je egy `LEFT JOIN`-olt
  `core.team` mellett `OR`-ral kapcsolta a `fold_name(e.canonical_name)` és
  `fold_name(t.name)` egyezést. A planner nem tudta használni a
  `idx_entity_team_fold_name` / `idx_team_fold_name` indexeket, hanem a
  `kind='team'` entitásokat (26 080 sor) és a teljes `core.team`-et (26 088)
  szkennelte; EXPLAIN ANALYZE (meleg cache) **657,9 ms**, hidegen >1 s
  (248 naplózott slow statement).
- Javítás: a lekérdezés két külön indexelhető ágra bomlik `WITH matches AS
  (canonical UNION team.name)`-szel, majd a találatokat ID alapján joinolja
  vissza; új migráció **0054** `core.idx_entity_kind_fold_name_active (kind,
  identity.fold_name(canonical_name)) WHERE merged_into_id IS NULL` (a
  nem-csapat fajtákhoz is). Új teszt:
  `entities_by_normalized_name_matches_canonical_and_team_name_once` (a
  kanonikus és a `core.team.name` ág találatát, illetve a duplikátum-mentes
  UNION-t ellenőrzi).
- Mérés: EXPLAIN ANALYZE a új lekérdezésre **0,118 ms** (Bitmap Index Scan az
  új indexen + Index Scan az `idx_team_fold_name`-en), 657,9 ms → 0,118 ms.
  A migráció először a teszt-DB-re (`db-reset.sh`, 54 migráció), majd a dev
  DB-re (`sqlx migrate run`) került. Az új `footballd` (sha256 `926fa2ca…`)
  és `footballctl` (`6ead9438…`) telepítve, backup `*.bak-20261222-1005`,
  kickstart után pid 34618.
- Éles ellenőrzés a naplóban: a kickstart (09:05Z) utáni teljes naplószakaszban
  **0** `slow statement` WARN (és 0 `SELECT e.id AS entity_id…`), a worker
  tickek 60 s-onként zöldek (`generated=0 processed=0 blocked=0 failed=0
  deferred=0`); a korábbi 248 entitás-keresés slow statement a telepítés előtti
  időszakból származik.

## Záró ellenőrzés (F2–F5 + slow statement után)

- [x] `footballctl reverify --from 2026-12-18 --to 2026-12-23` → **1935 meccs
  kész, 0 hiba**; gate-állapotok: `verified_publish: 1035`,
  `provisional_publish: 892`, `withheld: 8`.
- [x] Globális `footballctl integrity` → **OK — de ADATHIÁNY** (0/0 hard-fail,
  68 stale scheduled, 2535 withheld, 2 review, 55 same-day review-jelzés,
  0 failed job, 0 nyitott breaker); `/v1/ops/status` (ops token) → 200,
  `verdict: OK`, `computed_at: 2026-12-22T09:10:00Z`, `stale: false`, 0/0,
  `pending_jobs: 16`, `pending_reviews: 2`, `quarantined: 6`, `failed_jobs: 0`.
- [x] `footballctl integrity --from 2026-12-18 --to 2026-12-23` → OK
  (adathiány); napi kanonikus meccsszám (Europe/Budapest, nem canceled):
  12-18 **216**, 12-19 **831**, 12-20 **660**, 12-21 **107**, 12-22 **91**,
  12-23 **25**; `footballctl day` mind a 6 napra rc=0 (12-22 publikálható 85).
- [x] PL2/PL Cup 12-18…12-22: 6/2/0/7/2 kanonikus meccs, forebet insight
  6/2/0/7/2, forebet ref 5/1/0/6/2; `fact.match_insight` 31 445 sor, ebből
  1559 `forebet`; `ops.dedupe_archive` 450 sor a mai napon (435 F5 + 11 F3 +
  2 F2 + 2 S37e auto-dedupe), `ops.entity_merge_archive` 57 sor;
  `core.match` 1 234 766; 68 tábla, 54 migráció.

### Same-day review és javítás (2026-12-22)

- A 2026-12-22-i globális `dedupe same-day` lista **55** csoportjából 42
  bizonyult false positive-nak (különböző csapatok azonos napon, név-variáns
  nélkül); **13** valódi gyanús pár maradt (26 meccs). Mind a 13 pár
  emberi/source-ellenőrzéssel lezárva; a globális lista **42** csoportra
  csökkent (`/tmp/same-day-after.txt`), a 13 javított csapatra 0 találat.
- Belga 3 pár (2011-08-20, 2011-08-27, 2013-08-24): a `Cup` alá tévedt
  footballdata-sorok a valódi `Belgian Pro League` 2011/12 ill. 2013/14
  meccsek (a 2026-12-15-i S331 bleed-move miatt kerültek a Cup alá);
  `dedupe pair` a footballdata-survivorra, majd a
  `2026-12-22-belgian-bleed-revert.sql` visszahelyezte mindhármat
  (`ops.audit_event` 3 `match_competition_reassign`, policy
  `belgian-bleed-revert-2026-12-22`).
- Mervue United: `identity merge-team --via-alias --apply`
  (`Mervue` → `Mervue United`, 2 meccs), 2 `dedupe pair` (a `First Division`
  2013-10-18 és 2013-10-25 sor a helyes; a Premier Division sor a rossz
  versenybesorolású duplikátum, a 2013-10-25-i 3:2-t az extratime.com
  igazolta), majd `kickoff-select` a duplikátum megfigyeléséből 18:45Z exact.
- Tokushima Vortis: `identity merge-team --via-alias --apply`
  (`Tokushima` → `Tokushima Vortis`, 75 meccs); a 2019-12-01 és 2019-12-08
  J2 promotion playoff meccsek a `J2 League` alatt maradtak (a `Japanese J1
  League` sorok tévesek), 2 `dedupe pair` + `kickoff-select` 04:05Z exact.
  A merge első próbáját a 2016-08-27-i Emperor Cup
  `Tokushima Vortis–Tokushima` önmaga elleni sor `match_check` hibája
  blokkolta; a valós ellenfél az akkori FC Tokushima Celeste (2018-tól FC
  Tokushima), ezért a `2026-12-22-tokushima-celeste-relink.sql` auditáltan
  átkötötte a vendég oldalt a meglévő `FC Tokushima` entitásra
  (`ops.audit_event` 1 `match_team_relink`, policy
  `tokushima-celeste-relink-2026-12-22`), utána sikeres lett a merge.
- 2026-os 6 pár: `identity merge-team --via-alias --apply`
  (`Beerschot` → `Beerschot VAC`, `FK Neftchi` → `Neftçi`,
  `Tomislav Donji Andrijevci` → `Tomislav`, `Chindia Târgoviște` →
  `Chindia Targoviste`, `Concordia Chiajna` → `Concordia`,
  `Brito FC` → `Brito`), utána 6 `dedupe pair` (a research exact sorok
  maradtak). A Neftçi merge után egy további azonos-pillanatú duplikátum
  (`Şamaxı–Neftçi 2:3`, 2026-11-01 11:00Z, research exact ← v1 exact) is
  előkerült: 1 `dedupe pair`.
- Összesített hatás: 8 entitás-merge, 14 `dedupe pair` (13 same-day + 1
  Neftçi 11-01); `core.match` **1 234 766 → 1 234 752** (-14), aktív entitás
  **155 067 → 155 059** (-8), `ops.dedupe_archive` **48 974 → 48 988**
  (+14), `ops.entity_merge_archive` **2 581 → 2 589** (+8).
- Ellenőrzés: a 13 érintett napra `dedupe same-day` → „nincs … jelölt”;
  `reverify` a 13 napra **6308 meccs, 0 hiba**; `footballctl integrity` a 4
  érintett ablakra exit 0, 0/0/0 hard-fail (a 2026-08-01…12-22 ablakban 38
  preexisting stale scheduled, 2536 withheld); `dedupe fixtures --from
  2026-08-01 --to 2026-12-31` dry-run: 0 biztonságos pár, 2 meglévő
  kockázatos (`MAFCO–Mighty Wanderers` 12-19/20, `AmaZulu FC–Kruger United`
  12-19/20), 0 merge; SQL hard-fail 0/0/0. A 14 archivált áldozat azonosító
  mindegyike eltűnt a `core.match`-ből.
- Nyitott, külön döntési pont: a belga footballdata/v1 csapat-szétválás
  szélesebb köre (pl. `Lokeren`/`Lokeren Oost-Vlaanderen` 62 pár,
  `Germinal`/`Beerschot VAC` 129 pár, Standard, Lommel, Aalst, Beveren,
  Molenbeek stb.).

### Kockázatos fixture-párok, pending aliasok és szinonima-entitások (2026-12-22)

A same-day review 3 nyitott döntési pontja lezárva:

1. **2 kockázatos dátumon-átnyúló fixture-pár** (külső forrásokkal egyenként
   ellenőrizve):
   - `MAFCO 2:1 Mighty Wanderers` (2026-12-19 12:30Z exact, research/forebet;
     külső: Nyasa Times, Super League of Malawi hivatalos, Global Sports
     Archive) ← v1 `2026-12-20 12:00Z date_only` scheduled placeholder
     (eltérő `season_id` 2026/27 vs 2026 miatt a S319b auto-ellenőrzés
     elutasította, ezért auditált `dedupe pair`).
   - `AmaZulu FC 1:0 Kruger United` (2026-12-20 09:00Z exact, ESPN;
     külső: PSL hivatalos matchcentre, SuperSport „rescheduled clash”,
     BBC, FotMob — a 12-19-es forebet `postponed`sort időzítették át) ←
     research `2026-12-19 16:00Z postponed` sor; `dedupe fixtures --apply
     --review-note`.
2. **4 téves S86 híd-pending alias elutasítása** (a linker csak `reviewed`
   aliast használ, így élő kárt nem okoztak, de hamis név-jelölést hagytak):
   `Brito` ← `Farense`, `Lokeren` ← `KV Oostende`, `Lokeren` ←
   `Verbroedering Geel`, `Lokeren Oost-Vlaanderen` ← `KSV Temse`.
   Auditált `2026-12-22-pending-alias-reject.sql` (4 `alias_reject` audit).
3. **6 szinonima-entitás összevonása** (a 6 korábbi merge után megmaradt
   eltérő ellenfél-entitású átfedések megszüntetésére; minden pár külső
   forrással igazolva):
   - `Anderlecht II ← RSCA Futures` (hivatalos Pro League / RSCA:
     „Anderlecht II vs Genk II” = „RSCA Futures vs Jong Genk”, 14 meccs)
   - `KRC Genk II ← Genk U23` (ugyanaz a tartalékcsapat; a `Genk U23`
     `core.team` `youth/youth` kontextusát a
     `2026-12-22-genk-u23-context-fix.sql` auditáltan `senior/senior`re
     javította, mert a reviewed alias és a Challenger Pro League is senior)
   - `SSU Poli Timişoara ← ASU Politehnica Timisoara` (2021-es átalakulás:
     FRF aviz 3453/2021, UPT Senatus 103/2021, 20 meccs)
   - `Metaloglobus Bucharest ← FC Metaloglobus Bucuresti` (angol/román
     névváltozat, 17 meccs)
   - `Qəbələ ← FK Qabala` (azer/angol átírás, 28 meccs)
   - `CSM Resita ← CSM Reşiţa` (a `CSM Reșița` már reviewed alias volt a
     túlélőn; 124 meccs; az integrity `same_pair_same_instant_groups=1`
     jelzéséből került elő)
   A merge-ek után `dedupe fixtures` 43 + 12 (2015/2016 Europa League
   Qəbələ) biztonságos párt és 1 felülvizsgált kockázatos párt archivált,
   plusz 3 kézi `dedupe pair` (MAFCO, Cupa României / Cup Grp. A
   keresztverseny-duplikátum, CSM Resita–Metaloglobus 11-21); összesen
   **59 meccsmerge** (56 `dedupe fixtures` + 3 `dedupe pair`).

- **Összesített hatás**: `core.match` **1 234 752 → 1 234 693** (-59),
  aktív entitás **155 059 → 155 053** (-6), `ops.dedupe_archive`
  **48 988 → 49 048** (+59 jelen szelet + 1 párhuzamos dedupe),
  `ops.entity_merge_archive` **2 589 → 2 595** (+6). Globális `dedupe same-day`: **42** csoport (változatlan, a 6 merge
  csapataira 0 találat). SQL hard-fail **0/0/0**; `reverify` 47 érintett napra
  **23 032 meccs, 0 hiba** (+ 2026-11-21: 1002 meccs, 0 hiba);
  `footballctl integrity` a 2015-09-01…2016-12-31 és 2026-08-01…12-22
  ablakokra exit 0, 0/0/0 hard-fail, `same_pair_same_instant_groups=0`,
  `same_pair_same_day_groups=0` a 2026-os ablakban (2015–16-ban 23
  preexisting név-alapú csoport, a 36 lejárt scheduled és 2536 withheld
  változatlan adathiány).

## Visszaállítás

- F1 adatjavítások: két összevonás archiválva az `ops.entity_merge_archive`-ban
  (survivor `01a298e4-d9d7-…`, duplicate `01a298cd-aa7e-…` és
  `01a29cd1-6958-…`); a két country-változás (RW→SD) `ops.audit_event`
  (`team_context_fix`) soraiban; a review-döntések a `review_queue` soraiban.
- F2–F4 adatjavítások: `ops.entity_merge_archive` (57 mai sor: 55 `team_merge`
  + 2 `competition_merge`, köztük `FAR Rabat`, `Al Ahly`, `CAF Confederation
  Cup`, `Super Cup`, a PL2 U23s→U21 párok és a `Italian Supercoppa`) és a
  hozzájuk tartozó `ops.audit_event` sorok; a country-változások
  (`team_context_fix`: `AS FAR` LY→MA, `Ahly Cairo` XX→EG, 22 U23s
  senior→youth); a `dedupe pair` archívumok az `ops.dedupe_archive`-ban
  (payload: match/gate/result/provenance/odds/stats/insight/source_ref).
  Az archívumból visszaállítható a meccs + a refek + az insight; a
  meccsszám-változás (`core.match` 1 235 214 → 1 234 766) a 435 F5 + 11 F3 +
  2 F2 áldozat törléséből adódik.
- F3 forebet pótlás: a 11 érintett meccs `fact.match_insight.forebet` blokkja
  az archívumból visszaállítva (`fact.match_insight.forebet` 1548 → 1559,
  `match_insight_forebet_restore` audit 11 sor); a kód-visszaállítás a
  `dedupe.rs` `COALESCE` sorának reverte (a pótlás adat, nem kód).
- F5: a 435 áldozat teljes payload-ja az `ops.dedupe_archive`-ban; visszaállítás
  `dedupe pair`-ral létrehozott meccsek újraimportja az archívumból (a
  sorszintű `dedupe_archive.payload` tartalmazza a meccset és minden gyermekét),
  a `v1-import` refek a survivoron maradnak.
- Slow statement: a 0054 migráció visszaállítása
  `DROP INDEX core.idx_entity_kind_fold_name_active;` (csak olvasási
  teljesítmény, adatot nem módosít), a `identity.rs` SQL-változás reverte.
- Kód visszaállítás: `git revert` a linker-javító commitra (`c9182d1`) + az
  F2–F5/slow statement kód-commitra; az előző binárisok visszamásolása a
  `*.bak-20261222-1005` (és `*.bak-20261222-0919`) backupból; a migráció
  visszavonása a fenti `DROP INDEX`-szel. Megjegyzés: a `dedupe.rs` forebet
  `COALESCE` javítás a telepített binárisokban igazolhatóan benne van
  (`SET forebet = COALESCE(fact.match_insight.forebet, EXCLUDED.forebet)`
  string 1-1 találat; `footballctl` sha256 `6ead9438…`, 10:05-ös build);
  a `footballd` a párhuzamos measure munkával (commit `76686b6`) 10:44-kor
  újra lett építve (`0873ddf0…`), ebben is benne van ugyanez a string.
- A napi teszt-sorok: a hibás `time_window`-ú job (`39235f56-…`) törölve; a
  catchup-utasítások (`d14d3ae1-…`, `b93dcd24-…`) `done` állapotban
  maradnak (a `time_window` csak a unique kulcs, a cél-napot az entity_key
  adja). `ops.job` failed = 0.
- Same-day 2026-12-22: a 14 `dedupe pair` payload az `ops.dedupe_archive`-ban,
  a 8 entitás-merge az `ops.entity_merge_archive`-ban van; a 3 belga
  verseny-visszaállítás a
  `scripts/archive/2026-12/rollback-2026-12-22-belgian-bleed-revert.sql`, a
  2016-os Emperor Cup ellenfél-relink a
  `rollback-2026-12-22-tokushima-celeste-relink.sql` szkripttel vonható
  vissza (mindkettő az `ops.audit_event` policy + old_row soraira támaszkodik).
- Kockázatos fixture-párok, pending aliasok és szinonima-entitások: az 59
  `dedupe pair` / `dedupe fixtures` merge az `ops.dedupe_archive`-ban, a 6
  entitás-merge az `ops.entity_merge_archive`-ban archivált; a 4 pending alias
  elutasítása a
  `scripts/archive/2026-12/rollback-2026-12-22-pending-alias-reject.sql`, a
  `Genk U23` kontextusjavítás a
  `rollback-2026-12-22-genk-u23-context-fix.sql` szkripttel vonható vissza.

## Következő döntési pont

1. A fenti 5 nyitott pont (F2–F5 + slow statement) lezárva; a globális
   `integrity`/`ops/status` **OK** (0 hard-fail); a `41ec983` push kész
   (`origin/feat/forebet-research-integracio`), a WIP fájlok érintetlenek.
2. A same-day review 13 valódi párja és a belőle nyíló 3 döntési pont lezárva:
   2 kockázatos fixture-pár (MAFCO, AmaZulu), 4 téves pending alias, 6
   szinonima-entitás + 60 fixture-pár merge; globális `dedupe same-day` 42
   false positive csoport, SQL hard-fail 0/0/0, 23 032 újraellenőrzött meccs
   0 hibával. További nyitott, külön döntési pont a belga footballdata/v1
   csapat-szétválás szélesebb köre (`Lokeren`/`Lokeren Oost-Vlaanderen`,
   `Germinal`/`Beerschot VAC`, Standard, Lommel, Aalst, Beveren, Molenbeek
   stb.).
3. Nem blokkoló, emberi review-t érdemlő jelzések: a maradék 42 `same-day`
   false positive csoport, `Asteras Tripolis B` vs `Asteras Tripolis`,
   `Frosinone U19/U20`, `Ponte da Barca – Chaves II`, 2015–16-ban 23
   név-alapú same-day csoport, a 36 lejárt scheduled és 2536 withheld gate
   adathiány. A `dedupe.rs` forebet `COALESCE` javítás a telepített
   binárisokban benne van. A szelet `b434b4d` commitja pusholva
   (`origin/feat/forebet-research-integracio`), a párhuzamos `a01e479`,
   `9f60e53` commitok is felkerültek az originra; a WIP fájlok érintetlenek.

## 2026-12-25 — Teljes adatrendszer-katalógus, napi naplózás és API (feat/data-catalog-ops)

Branch: `feat/data-catalog-ops` (külön worktree, alap: `da8f4ff`).

### Induló állapot

- [x] A napi névváriáns dedupe (2e95384) már automatizálva a workerben;
  a felhasználó kérése: országonként hány liga/bajnokság/kupa és szezon van,
  meccsszám ligánként, hiányos/hibás meccsek láthatók legyenek, naplózva és
  API-n lekérdezhetően.

### Megvalósítás

- [x] `db/migrations/0059_data_catalog_log.sql`: `ops.data_catalog_log`
  (napi „pillanatkép” ország/verseny/szezon szinten, darabszámokkal és 10
  hiányjelzővel, természetes kulcs: nap + szint + azonosító).
- [x] `rust/crates/storage/src/repositories/data_catalog.rs`:
  - `snapshot(filter, apply)` — ország/verseny/szezon aggregátumok
    (`CatalogCounts`), a meccs-szintű tények egyszeri ideiglenes táblába
    (`catalog_base`) számolva; a forráslista az aktív match-refekből
    (`identity.source_entity_ref`), nem a 4 GB-os provenance-ből.
  - `issues(filter, kind)` — tételes hibás/hiányos meccslista.
  - `record_log_tx` — idempotens naplózás.
- [x] `rust/crates/api/src/routes/data_catalog.rs`: `GET /v1/ops/data-catalog`
  és `GET /v1/ops/data-catalog/issues` (ops token, szűrők: ország, verseny,
  dátum, kind, limit), OpenAPI-ban (50 útvonal) + api tesztek.
- [x] `rust/bins/footballctl/src/main.rs`: `footballctl data-catalog`
  (dry-run alapból, `--apply` naplóz, `--json` gép-olvasható; alap limit 5000).
- [x] `docs/operations/data-catalog.md`: definíciók, API, CLI, tábla.
- [x] `rust/crates/storage/tests/connection.rs`: 73 → **74 tábla** az 0059-cel.

### Mért állapot (2026-12-25, dev DB)

- [x] Teljes katalógus: **171 ország, 1 067 verseny, 5 000+ szezon,
  1 234 667 meccs (1 211 261 lezárt)**. Hiányok: eredmény 392, kezdés nélküli
  `date_only` 12 777, lejárt `scheduled` 861, withheld 2 543, odds 961 983,
  csapatstat 1 192 087, esemény 1 181 694, duplikátum-gyanú 0.
- [x] `footballctl data-catalog --apply`: **1 238 sor** naplózva
  (`data_catalog_log`: 171 ország + 1 067 verseny, a versenysorok meccsszáma
  pontosan a teljes 1 234 667).
- [x] Élő API ellenőrzés: `/v1/ops/data-catalog?country=HU` (18 130 meccs,
  9 verseny, 82 szezon) és `/v1/ops/data-catalog/issues?country=HU&kind=stale_scheduled`
  (2 sor) 200 OK.

### Ellenőrzések

- [x] Test DB: `scripts/db-reset.sh` (59 migráció), `cargo fmt --all --check`,
  `cargo clippy --workspace --all-targets -- -D warnings`,
  `cargo test --workspace -- --test-threads=1`: **1119 passed / 0 failed**.
- [x] Dev DB: `sqlx migrate run` → 0059 alkalmazva; `footballd` +
  `footballctl` újraépítve és telepítve (`*.bak-20261225-catalog`), daemon
  újraindítva (pid 54233, 0 migration hiba).
- [x] Lemezhely: a worktree-targetek `cargo clean`-je után 16 GiB szabad.

### Visszaállítás

- [x] `git revert` a commitra; a migráció visszaállítása:
  `DROP TABLE IF EXISTS ops.data_catalog_log` + a `_sqlx_migrations` 0059 sora.
## 2026-12-23-i folytatás — Gabon/Ciprus re-ingest utáni javítások

Branch: `feat/forebet-research-integracio` (`0cf0e82`); a párhuzamos
`feat/kitti-labor-backtest` (`fe6ed28`) és a
`2026-12-20-nb1-women-2026-27-mlsz-prep.sql` WIP érintetlen.

### Induló állapot

- [x] 2026-12-23 reggeli research ingest: **175 új entitás, 110 új meccs**;
  kezdeti SQL hard-fail **0/0/0**, `ops.job` failed 0; `footballctl integrity
  --from 2026-12-01 --to 2026-12-23` exit 0 (0/0/0 hard-fail, 50 stale
  scheduled, 2537 withheld).
- [x] A re-ingest felszínre hozta a Ciprus-versenyek és csapatok
  duplikátumait, valamint a Gabon `US Oyem` → `Oyem AC` téves kötést és a
  `Lozo Sport FC` szétválást.

### Elvégzett javítások

- [x] **Ciprus – 5 csapat-merge** (`identity merge-team --via-alias --apply`):
  `Ypsonas` → `Krasava Ypsonas FC` (3 meccs), `Krasava` → `Krasava Ypsonas
  FC` (2 meccs), `Krasava Ypsonas` → `Krasava Ypsonas FC` (120 meccs),
  `Aris` → `Aris Limassol` (1 meccs), `Karmiotissa Pano Polemidion` →
  `Karmiotissa` (2 meccs).
- [x] **Ciprus verseny-merge** (`identity merge-competition --force --apply`):
  `1st Division` → `Cyprus League` (32 meccs átmozgatva, 1 ütköző season, 12
  standing + 66 csapat-stat eldobva az archívumba, 2 alias, 2 ref; survivor
  105 meccs, 1 szezon).
- [x] **6 review jóváhagyva** (`identity approve`): forebet:4307 → Al Najma,
  forebet:4319 → Club Africain, forebet:9344 → FC Libreville (alias
  `FC 105 Libreville` reviewed), forebet:16302 → Vitesse FC, forebet:8623 →
  Gala Fairydean Rovers, openfoot `team_krasava_ypsonas_cypr` → Krasava
  Ypsonas FC; **1 elutasítva**: tipplap `mainz`.
- [x] **Research re-ingest**: `scripts/research-sync.sh --enqueue-only
  2026-12-23` discovery job (`8d2d6ea8-…`) `done`, 5 kimaradt forebet
  fixture létrejött, pending review 0.
- [x] **Gabon verseny-merge** (`--force --apply`): `Championnat National D1`
  (`01a298e5-b326-…`) → `Championnat: Division 1` (`01a220db-18be-…`), 2 meccs
  átmozgatva, 1 ütköző season, 1 standing archívumban, 1 alias, 1 ref;
  utána a survivor a 2 dedupe után **34 meccs, 1 szezon**.
- [x] **Lozo csapat-merge** (`merge-team --via-alias --apply`): `Lozo Sport
  FC` (`01a298e5-bbc8-…`, forebet:13238) → `Lozo` (`01a220db-1f73-…`,
  livescore:225140); 1 meccs, 2 alias, 1 ref, 1 tabella; bizonyíték a
  research 2026-12-22 `fb2568270`.
- [x] **Gabon auditált relink SQL**:
  `scripts/archive/2026-12/corrections-2026-12-23-gabon-oyem-lozo.sql`
  (policy `gabon-oyem-lozo-relink-2026-12-23`, dry-run majd `-v apply=true`,
  rc=0): reviewed `US Oyem` alias (`und`, GA/male/senior/senior) +
  `research:forebet:13227` team ref (`manual_review`, active) a `Union
  Sportive d'Oyem` (`01a220db-1b49-…`) entitásra, és a Lozo entitáson maradt
  pending `Lozo` alias (`01a29e87-042f-…`) elutasítása. Audit:
  `identity_alias_add`, `identity_ref_link`, `alias_reject`. **Gyökér**: a
  linker 4. lépése a `fold_name_without_club_tokens` kulccsal (`US`/`AC`
  levágása után mindkettő `oyem`) kötötte a `US Oyem` forebet csapatot az
  `Oyem AC` entitásra; a reviewed alias most a 3. lépésben megelőzi.
- [x] **2 Gabon fixture `dedupe pair`** (rc=0):
  - `01a2a199-64fa-7488-bb3f-4917c93c8b24` (survivor, livescore:1923316 +
    forebet:2568265, FC Libreville–Union Sportive d'Oyem) ←
    `01a2a1e0-6d66-7205-a876-665241eb4b3f` (forebet:2568265,
    FC Libreville–Oyem AC);
  - `01a298e5-bbd6-7284-b238-65c6e1382d46` (survivor, 12-22 14:30Z,
    finished 3-0, HT 1-0, forebet:2568270 + livescore:1923306, Cercle Mberi
    Sportif–Lozo) ← `01a2a199-634f-732f-8719-9b2a496d2ff5` (12-23 scheduled,
    livescore:1923306).
- [x] **Összesített hatás**: `core.match` **1 234 803**, aktív entitás
  **155 202**, `ops.dedupe_archive` **49 053**, `ops.entity_merge_archive`
  **2 621**, `merged_entities` 3368, pending review **0**; a 2 Gabon dedupe
  survivor meccs refs ellenőrizve, a 2 duplicate törölve, `Oyem AC` meccsei
  érintetlenek.

### Ellenőrzések

- [x] `reverify` a merge-ek archív `match_ids` + a 2 survivor alapján
  meghatározott **140 érintett UTC-napra**: mindegyik **0 hiba** (2026-12-22
  és 12-23 külön is zöld).
- [x] `dedupe fixtures --from 2026-12-22 --to 2026-12-23` dry-run: 0 csoport,
  0 biztonságos, 0 kockázatos, 0 merge; a 140 érintett napra naponkénti
  dry-run: mindenhol 0 csoport.
- [x] `footballctl integrity --from 2026-08-28 --to 2026-12-23`: exit 0,
  `OK — de ADATHIÁNY`, 0/0/0 hard-fail (duplikált kickoff/fixture/feloldatlan
  cross-source 0, same-instant 0, same-day 0, árva provenance 0, aktív ref
  összevont entitásra 0, aktív match-ref meccs nélkül 0, pending review 0,
  failed job 0, nyitott breaker 0), 50 stale scheduled, 2536 withheld.
- [x] `footballctl integrity-check match-refs`: 0, exit 0.
- [x] SQL hard-fail: `active_refs_to_merged=0`, `active_match_refs_without_match=0`,
  `orphan_provenance=0`.
- [x] Közvetlen DB-ellenőrzés: `forebet:13227` pontosan 1 aktív ref a Union
  Sportive d'Oyem-en; Lozo refek (`forebet:13238`, `livescore:225140`) a Lozo
  entitáson; Lozo aliasok: `Lozo` reviewed + rejected, `Lozo Sport FC`
  reviewed (und/en); `Championnat: Division 1` 34 meccs / 1 szezon, a 12-22-i
  survivor finished 3-0 / HT 1-0; a 12-23-i survivor scheduled 14:30Z
  `livescore:1923316 + forebet:2568265`.

### Visszaállítás

- Csapat/verseny merge-ek: az `ops.entity_merge_archive` payload-ja
  (survivor/duplicate, átmozgatott `match_ids`, aliasok, refek, tabellák).
- Gabon relink: `scripts/archive/2026-12/rollback-2026-12-23-gabon-oyem-lozo.sql`
  (a policy 3 audit sorára támaszkodva törli az aliast/refet és visszaállítja
  a pending `Lozo` aliast; alapból dry-run, `-v apply=true` ír).
- A 2 Gabon fixture dedupe: az `ops.dedupe_archive` payload-ja tartalmazza a
  duplicate sor teljes állapotát és a hozzá tartozó refeket.

### Nyitott pontok

- A cross-day `date_only` exact-páros maradék jelöltek (2026-11-15, 12-03,
  12-04, 12-05, 12-20, 12-21) és a belga footballdata/v1 csapat-szétválás
  szélesebb köre továbbra is külön döntési pont.
- A globális (teljes történetre vetített) `footballctl integrity` ebben a
  körben nem futott (~20 perc); helyette a 2026-08-28…12-23 ablak és a
  célzott SQL/match-ref ellenőrzések futottak.

## 2026-12-23-i folytatás II — maradék 32 cross-day `date_only` placeholder cancel

Branch: `feat/forebet-research-integracio` (`4b72eb7`); a párhuzamos
`feat/kitti-labor-backtest` és a WIP fájl érintetlen.

### Induló állapot

- [x] 32 maradék cross-day `date_only` placeholder (`scheduled`, múltbeli,
  eredmény nélkül, aktív `v1-*` match-ref, nincs odds/insight), amelyeknek
  ugyanabban a versenyben+szezonban volt exact párja ≤10 napon belül:
  12 AFCON Qualification (11-15), 2 Paraguay (11-15), 2 Ecuador (11-29),
  1 Liga Portugal 2 (11-30), 5 Qatar Stars League (12-03/04/05), 2 Ghána PL
  (12-04), 1 dél-afrikai PSL (12-05), 3 (12-06: Liga 3, NPFL, Liga Portugal 2),
  3 (12-20: PSL, Liga Portugal 2 ×2), 1 holland Eerste Divisie (12-21).

### Elvégzett javítások

- [x] `scripts/archive/2026-12/2026-12-23-dateonly-crossday-remaining-cancel.sql`
  (dry-run `cel_osszesen=32`, majd `-v apply=true`, rc=0): mind a 32 sor
  `status='canceled'`, `duplicate_placeholder=true`, 32 `ops.audit_event`
  (`duplicate_fixture_cancel`, `batch=dateonly-crossday-remaining-2026-12-23`,
  `old_row` + `winner_id` + `dday` + `policy`):
  - **28 `date-only-crossday-finished-2026-12-23`** (dday −7…+2): 14 későbbre
    dátumozott placeholder lejátszott exact pár mellett (dday −2…−7), 12 AFCON
    (11-15 placeholder a 11-13-i fordított és a 11-17-i azonos irányú lejátszott
    exact visszavágó között), 2 Ghána (12-04 placeholder, 11-29-i elavult
    `scheduled` exact + 12-06-i lejátszott exact pár mellett);
  - **4 `date-only-crossday-upcoming-2026-12-23`** (dday +3): Orlando Pirates–
    Stellenbosch FC (exact 12-08 `postponed`), Durban City–Chippa United
    (exact 12-23 17:30 `postponed`), Portimonense–Lusitania Lourosa (exact
    12-23 18:00 `scheduled`), Tondela–Benfica B (exact 12-23 20:15 `scheduled`)
    — utóbbi kettő exact párja 12-23 06:31/06:32-kor jött létre, ezért maradt ki
    a 12-22-i upcoming scriptből.
- [x] Bizonyíték (DB + külső forrás):
  - AFCON: a 12 placeholder napján (11-15) egyik csapatnak sincs exact meccse;
    a két valódi láb 11-13 és 11-17, mindkettő `finished` azonos eredménnyel
    (1:1, 0:0, 0:1, 2:0, 1:2, 2:1, 1:1, 0:0, 1:3, 0:1, 0:2, 0:0);
  - Paraguay 11-15 placeholder: Luqueño–2 de Mayo exact 11-09 22:30 `finished`
    3:0; Sportivo San Lorenzo–Rubio Ñú exact 11-09 20:00 `finished` 2:2;
  - Ecuador 11-29: Delfín–Orense 11-27 19:00 0:3, Deportivo Cuenca–Manta 11-27
    21:30 3:0 (exact `finished`); Liga Portugal 2 11-30: Sporting CP B–Amarante
    11-28 18:00 2:1; Liga 3 12-06: AD Marco 09–Varzim 12-04 20:00 1:1; NPFL
    12-06: Kun Khalifat–Nasarawa United 12-04 15:00 0:0; Liga Portugal 2 12-06:
    Leixões–Feirense 12-04 18:00 0:1; Eerste Divisie 12-21: PSV II–FC Eindhoven
    12-18 19:00 1:2;
  - Qatar 12-03/04/05: a placeholderek az előző (11-27…29-i) forduló azonos
    párosításainak (`finished` 0:2, 1:0, 1:2, 2:2, 2:2) másolatai; a 12-03…05-i
    valódi fordulóban a csapatok más ellenfelekkel játszottak (Shamal–Al-Arabi,
    Al Ahli Doha–Al-Sadd, Al-Shahaniya–Al-Gharafa, Al-Sailiya–Al-Duhail,
    Qatar–Al-Wakrah, Lusail SC–Al-Rayyan);
  - Ghána 12-04: Asante Kotoko–Hearts of Oak exact 12-06 17:00 `finished` 2:0
    (Flashscore/PredictStats/pulse.com.gh), Heart of Lions–Vision FC exact
    12-06 15:00 `finished` 1:0 (WorldFootball/Facebook GPL eredmény);
  - jövőbeli/aktuális exact pár: Portimonense–Lusitania Lourosa és Tondela–
    Benfica B 2026-12-23 18:00/20:15 (BTFStats, telefootball, NTSportLab);
    Orlando Pirates–Stellenbosch 2026-12-08 `postponed` (The South African /
    nowinsa.co.za); Durban City–Chippa United exact 12-23 17:30 `postponed`
    (openfoot + espn ref).
- [x] **Összesített hatás**: `core.match` **1 234 803** (változatlan); a 32 sor
  `canceled` + `duplicate_placeholder=true`; a cross-day `date_only`
  placeholder keresés találata **0**; `ops.dedupe_archive` **49 053**,
  `ops.entity_merge_archive` **2 621** változatlan.

### Ellenőrzések

- [x] `reverify` a 9 érintett napra: 11-15 **588**, 11-29 **678**, 11-30
  **140**, 12-03 **129**, 12-04 **238**, 12-05 **806**, 12-06 **654**,
  12-20 **659**, 12-21 **105** meccs, **3997 meccs / 0 hiba** (a 12-05/06/20/21
  napokon 1/1/2/5 preexisting `MATERIAL_SOURCE_CONFLICT` withheld, nem a mostani
  változás).
- [x] `dedupe fixtures --from 2026-11-01 --to 2026-12-23` dry-run: 0 csoport,
  0 biztonságos, 0 kockázatos, 0 merge.
- [x] `footballctl integrity --from 2026-11-01 --to 2026-12-23`: exit 0,
  `OK — de ADATHIÁNY`, **0/0/0 hard-fail** (duplikált kickoff 0, duplikált
  fixture-csoport 0, feloldatlan cross-source 0, same-instant 0, same-day 0,
  árva provenance 0, aktív ref összevont entitásra 0, aktív match-ref meccs
  nélkül 0, pending review 0, failed job 0, nyitott breaker 0), 49 stale
  scheduled, 2536 withheld, 3491 eredményhiány miatt visszatartva.
- [x] `footballctl integrity-check match-refs`: 0, exit 0.
- [x] Közvetlen DB-ellenőrzés: a 32 célából 32 `canceled` +
  `duplicate_placeholder=true`; 32 `duplicate_fixture_cancel` audit esemény
  (28 finished + 4 upcoming policy); a 32 placeholder old_row `scheduled`,
  `duplicate_placeholder=false`; remaining cross-day placeholder 0.

### Visszaállítás

- `scripts/archive/2026-12/rollback-2026-12-23-dateonly-crossday-remaining-cancel.sql`
  (a `batch=dateonly-crossday-remaining-2026-12-23` audit `old_row` alapján
  visszaállítja `status` + `duplicate_placeholder` + `updated_at` mezőket;
  új `duplicate_fixture_cancel_reverted` auditot ír; visszaállítható sorok:
  32).

### Nyitott pontok

- Belga footballdata/v1 csapat-szétválás szélesebb köre (`Lokeren`/`Lokeren
  Oost-Vlaanderen`, `Germinal`/`Beerschot VAC`, Standard, Lommel, Aalst,
  Beveren, Molenbeek stb.) — külön döntési pont.
- Ghána: a 3. 12-04-i placeholder (`Medeama`–`Karela United`, `v1-2606044`)
  csapatnév-szétválás miatt (`Medeama` vs `Medeama SC`) nem volt azonos
  entitású exact párral; a 9 db 11-29-i elavult exact `scheduled` sor
  (`fm:5975113`…`5975121`) cross-day exact duplikátum a 12-05/06-i lejátszott
  meccsek mellett — külön team-split/dedupe szelet. Hasonló név-szétválások:
  `Qatar`/`Al-Shamal`/`Al-Ahli` vs `Shamal`/`Al Ahli Doha`.
- Globális (teljes történetre vetített) `footballctl integrity` (~20 perc)
  nem futott ebben a körben; a 2026-11-01…12-23 ablak + célzott SQL/match-ref
  ellenőrzések futottak.

## 2026-12-23-i folytatás III — belga footballdata/v1 csapat-szétválás elemzése (read-only, döntési pont)

### Induló állapot

- A 12-23-i előző két szelet (Ciprus/Gabon javítások, 32 cross-day placeholder
  cancel) után nyitott pont maradt a belga `footballdata` (2026-11-17) és a
  `v1-import` (2026-12-06) réteg csapat-szétválása. Ez a szelet read-only
  elemzés: nem módosított adatbázist, nem volt merge/cancel/ref-változás.
- Cél: páronként eldönteni, mely entitások ugyanazok a klubok (merge-jelöltek)
  és melyek külön klubok (megtartandók), a `Beveren`/`KSK Beveren` bonyolult
  esetét leválasztva.

### Elemzés

- Két generációs import réteg van ugyanarra a belga történelmi adatra:
  - `footballdata` (2026-11-17): rövid nevek, football-data.co.uk slugok
    (`aalst`, `germinal`, `lokeren`, `standard`, `beveren`, `lommel-sk`,
    `molenbeek`); a meccseken nincs saját match-ref, a proveniencia
    observation-szinten él (`footballdata-<dátum>-<home>-<away>`).
  - `v1-import` (2026-12-06): hosszú nevek, `v1t-*` source ID-k; a meccsein
    `v1-import:v1-<id>` match-ref (`exact_external_id`, 0 ref nélküli meccs).
    A futás a footballdata meccsek egy részéhez match-ref-et rendelt (pl.
    `Germinal` 222/472, `Lokeren` 541/642, `Standard` 470/578, `Lommel`
    888/925, `Aalst` 125/164, `RWD Molenbeek` 705/710), a többit új sorként
    hozta létre a hosszú nevű csapatokkal (`Beerschot VAC` 1535, `Eendracht
    Aalst` 431, `Lokeren Oost-Vlaanderen` 1014, `Standard Liège` 1973,
    `KFC Lommel` 126 stb.) — ahol a két oldal ugyanarra a napra esik és az
    eredmény egyezik, valódi duplikátum-pár keletkezik.
- **6 azonos klub, merge-jelölt pár** (shared date / azonos eredmény, DB-ből):
  - `Aalst` (footballdata, 164 meccs, 1997–2002) ↔ `Eendracht Aalst`
    (v1, 431 meccs, 1960–2023): 16 shared date, 16 azonos eredmény;
    ellenfél azonos vagy névvariáns.
  - `Germinal` (472, 1997–2013) ↔ `Beerschot VAC` (1535, 1960–2027): 157
    shared date, 157 azonos eredmény; mind a 101 eltérő ellenfél névvariáns
    (`Aalst` vs `Eendracht Aalst`, `Standard` vs `Standard Liège` stb.).
    A `Germinal` a Germinal Ekeren 1997-es Beerschot VAC-val egyesülése
    utáni név (Germinal Beerschot), a v1 `Beerschot VAC` a teljes
    klubtörténetet fedi (a 2026-12-22-i `Beerschot`→`Beerschot VAC` merge
    után a jelenlegi csapatot is).
  - `Lokeren` (642, 1996–2026) ↔ `Lokeren Oost-Vlaanderen` (1014, 1974–2027):
    62 shared date, 61 azonos eredmény; 1 valódi eltérés (2019-08-24:
    `Lommel–Lokeren 4:0` a footballdata oldalon vs `Heist–Lokeren
    Oost-Vlaanderen 0:4` a v1 oldalon). Ide tartozik a v1 `Sporting Lokeren`
    (30 meccs, 7 szezon, Europa League 1976/77–2014/15): a KSC Lokeren
    európai kupaszereplése, ugyanaz a klub (a `KSC Lokeren` már 2026-12-20-án
    beolvadt a `Lokeren Oost-Vlaanderen`-be).
  - `Standard` (578, 1995–2015) ↔ `Standard Liège` (1973, 1973–2027): 66
    shared date, 66 azonos eredmény. A másik `Standard` entitás (v1t-7188,
    0 meccs) nem érintett.
  - `Lommel` (925, 1995–2027; 2026-11-21-én `Lommel SK` beolvadva) ↔ `KFC
    Lommel` (126, 1992–2002): 16 shared date, 16 azonos eredmény.
  - `RWD Molenbeek` (710, 1973–2026) ↔ `Molenbeek` (66, 1997–2002): 6 shared
    date, 6 azonos eredmény; a `Molenbeek` a footballdata rövid neve az RWD
    Molenbeekre.
- **Külön klubok, nem merge:** `Eendracht Aalst Lede` (24, v1t-19424),
  `Lutlommel` (19, v1t-12205), `Daring Club Molenbeek` (0), `Jeunesse
  Molenbeek` (1), `Beerschot VA` (0, `footballdata:beerschot-va`).
- **`Beveren` ↔ `KSK Beveren`: nem egyszerű merge, az entitás kevert.**
  - `Beveren` (footballdata név, 1076 meccs): 1995–2007 394 meccs (footballdata
    observation 328 + 329 v1-import match-ref) a KSK Beveren adatai; 2007-07-01
    – 2010-07-01 111 meccs, mind v1-import (v1t-4735, a Waasland-Beveren/Red
    Star Waasland Challenger Pro League meccsei); 2010-07-01 után 571 meccs
    (566 v1-import + 90 footballdata observation), a Waasland-Beveren
    2010 utáni meccsei. A `Waasland-Beveren` research entitás 2026-12-20-án
    beolvadt a `Beveren`-be.
  - `KSK Beveren` (v1, 1065 meccs): 1967–2010 (Pro League 907, Challenger 108,
    EL 26, Cup 18, CL 6), a történelmi KSK Beveren; mellette 2025–2026-ban 5
    nyári kupa/alsóbb osztályú meccs.
  - A két entitás között **7 direct meccs** van (mind 2026-12-06-i created):
    2005-11-12 Cup `Beveren–KSK Beveren 0:1`, 2007-11-14 `KSK Beveren–Beveren
    3:0`, 2008-04-02 `Beveren–KSK Beveren 1:0`, 2008-12-20 `KSK Beveren–Beveren
    2:1`, 2009-05-03 `Beveren–KSK Beveren 2:1`, 2009-09-19 `KSK Beveren–Beveren
    1:2`, 2010-02-06 `Beveren–KSK Beveren 2:0` — bizonyítja, hogy a 2007–2010-es
    `Beveren` (Waasland-Beveren) és a `KSK Beveren` két külön csapat volt
    ugyanabban a ligában.
  - 105 shared date, ebből 46 azonos eredmény (1995–2007, duplikátumok) és 59
    eltérő (mind 2007–2010, mert két külön csapat más ellenféllel).

### Döntési pont

- [ ] A 6 azonos klub pár merge-je külön, auditált szeletben: előbb a csapat-
  merge-ek (`identity merge-team --via-alias --apply`, javasolt túlélő a
  gazdagabb v1/hosszú nevű entitás: `Eendracht Aalst`, `Beerschot VAC`,
  `Lokeren Oost-Vlaanderen` a `Sporting Lokeren`-nel is, `Standard Liège`,
  `Lommel`, `RWD Molenbeek`), majd kötelező `dedupe fixtures` dry-run /
  `--apply`, `reverify`, `integrity`. A merge-ek sorrendje számít: az
  ellenfél-névvariánsok miatt a duplikátum-felismerés csak az összes merge
  után teljes.
- [ ] A `Beveren`/`KSK Beveren` szétválasztása külön, nagyobb szelet: a
  `Beveren` entitás 2010-07-01 előtti (KSK Beveren) és utáni (Waasland-Beveren)
  meccseinek szétválasztása, a 2007–2010-es 111 v1-import meccs és a 7 direct
  meccs miatt nem merge.
- A klubtörténeti megfeleltetés (Germinal→Beerschot, Beveren szétválás) itt
  ismert klubtörténet + DB-bizonyíték; a merge-ek előtt külön forrásellenőrzés
  javasolt.

### Visszaállítás

- Nincs adatváltozás (read-only elemzés), nincs rollback.

## 2026-12-23-i folytatás IV — belga footballdata/v1 csapat-merge-ek (7 áldozat) + dedupe

Branch: `feat/forebet-research-integracio` (`f1aeeda`); a párhuzamos
`feat/kitti-labor-backtest` és a WIP fájl érintetlen.

### Induló állapot

- [x] A folytatás III read-only elemzése 6 azonos klub párt (7 áldozat entitás)
  azonosított a 2026-11-17-i `footballdata` és a 2026-12-06-i `v1-import` réteg
  között; a `Beveren`/`KSK Beveren` szétválasztás külön szelet marad.

### Elvégzett javítások

- [x] 7 `identity merge-team --via-alias --apply` a javasolt túlélőkkel (a
  bizonyíték-szöveg a 2026-12-23-i elemzés számaival; mind `reviewed/import`
  alias a túlélőn, `eldobva 0` minden kategóriában):
  - `Aalst` → `Eendracht Aalst` (164 meccs, 0 cancel, 10 lehetséges
    duplikátum, 1 ref, 1 asset);
  - `Germinal` → `Beerschot VAC` (472 meccs, 62 lehetséges duplikátum, 2 alias,
    1 ref);
  - `Lokeren` → `Lokeren Oost-Vlaanderen` (643 meccs [1 canceled], 61 lehetséges
    duplikátum, 2 alias, 1 ref, 2 asset);
  - `Sporting Lokeren` → `Lokeren Oost-Vlaanderen` (30 meccs, 0 lehetséges
    duplikátum, 1 ref);
  - `Standard` → `Standard Liège` (578 meccs, 66 lehetséges duplikátum, 1 alias,
    1 ref, 1 asset);
  - `KFC Lommel` → `Lommel` (126 meccs, 16 lehetséges duplikátum, 1 alias,
    1 ref);
  - `Molenbeek` → `RWD Molenbeek` (66 meccs, 6 lehetséges duplikátum, 1 ref).
- [x] `dedupe fixtures --from 1958-01-01 --to 2027-12-31` dry-run:
  **229 fixture-csoport, 229 biztonságos pár, 2 kockázatos** (dátumon-átnyúló
  Europa League: `Halmstad–Benfica` 2000-09-13 exact / 09-14 date_only és
  2000-09-27 exact / 09-28 date_only), 0 merge. Majd `--apply`: **231 merge**
  (229 biztonságos + 2 S319b dátumon-átnyúló), kockázatos 0.
- [x] **Összesített hatás**: `core.match` **1 234 803 → 1 234 572** (−231),
  ebből kanonikus (nem canceled) 1 227 492; `ops.dedupe_archive`
  **49 053 → 49 284** (+231); `ops.entity_merge_archive` **2 621 → 2 628**
  (+7). A 7 áldozat entitás mindegyikén `merged_into_id` kitöltve; áldozatra
  mutató `core.match` 0, aktív `source_entity_ref` 0, `identity.alias` 0. A
  túlélők élő meccsszámai a merge-ek után: `Beerschot VAC` 1883, `Eendracht
  Aalst` 579, `Lokeren Oost-Vlaanderen` 1617, `Lommel` 1035, `RWD Molenbeek`
  770, `Standard Liège` 2485.

### Ellenőrzések

- [x] `dedupe fixtures --from 1958-01-01 --to 2027-12-31` dry-run az apply
  után: **0 csoport, 0 biztonságos, 0 kockázatos, 0 merge**.
- [x] `footballctl integrity-check match-refs`: 0, exit 0.
- [x] `reverify` az érintett napokra (az áldozati csapatok meccseinek napjai a
  provenance-ból + a 2026-12-23 08:40 utáni `dedupe_archive` survivor napjai:
  1256 nap, 1976-09-14…2026-12-23):
  **197 509 meccs kész, 0 hiba**, 0 WARN/FAIL sor (`reverify` naponta hívva,
  10:10:45–10:22:11).
- [x] globális `footballctl integrity --json` (teljes történelem): exit 0,
  **0 hard-fail** (duplikált kickoff 0, duplikált fixture-csoport 0, feloldatlan
  cross-source 0, same-instant 0, árva provenance 0, aktív ref összevont
  entitásra 0, aktív match-ref meccs nélkül 0, pending review 0, failed job 0,
  nyitott breaker 0); `stale_scheduled_without_result` 49, `withheld_gates`
  2541, `same_pair_same_day_groups` 42 (ismert, nem hard-fail), hiányzó
  finished eredmény 0.

### Visszaállítás

- A 7 merge és a 231 dedupe az `ops.entity_merge_archive` (7 új sor payloadja)
  és az `ops.dedupe_archive` (231 új sor, a duplikátum meccs teljes payloadjával)
  alapján visszafordítható; külön rollback szkript ebben a szeletben nem
  készült. A 2 S319b dátumon-átnyúló pár a `note`-ban `S319b` jelöléssel
  szerepel.

### Nyitott pontok

- [ ] `Beveren`/`KSK Beveren` szétválasztása külön, nagyobb szelet: a
  `Beveren` entitás 2010-07-01 előtti (KSK Beveren) és utáni (Waasland-Beveren)
  meccseinek szétválasztása; a 2007–2010-es 111 v1-import meccs és a 7 direct
  meccs miatt nem merge.
- [ ] Ghána `Medeama`/`Medeama SC`, katari név-szétválások (`Qatar`/`Al-Shamal`/
  `Al-Ahli` vs `Shamal`/`Al Ahli Doha`) és a 9 db 11-29-i elavult exact
  `scheduled` sor (a folytatás II nyitott pontjai).

## 2026-12-24-i folytatás V — `Beveren` / `KSK Beveren` szétválasztás (auditált relink)

Branch: `feat/forebet-research-integracio` (`ebe0d2e` alapján, külön worktree);
a párhuzamos `feat/kitti-labor-backtest` és a WIP fájlok érintetlen.

### Induló állapot és döntés

- [x] A folytatás III/IV read-only elemzése igazolta: a `Beveren`
  (`01a1e9e6-e7d9-7594-ad61-0c6e6db9e46f`) a jelenlegi klub (KV Red Star
  Waasland 2004–2010 → Waasland-Beveren 2010–2022 → SK Beveren 2022+), a
  `KSK Beveren` (`01a24b4b-268d-7087-92d3-3fc90d684fb1`) a történelmi klub
  (stamnummer 2300, 1935–2010, 2022-től amatőr újraélesztés). Nem merge,
  szétválasztás. A 7 direct meccs (2005-11-12 Cup + 6 Challenger 2007–2010) és
  a KSK entitáson lévő 5 amatőr 2025–2026-os kupameccs valódi meccs, marad.
- [x] Kiinduló állapot: `core.match` 1 234 639, `ops.dedupe_archive` 49 285,
  `ops.entity_merge_archive` 2 628, `Beveren` 1076, `KSK Beveren` 1065,
  direct meccs 7, policy audit 0.

### Elvégzett javítások

- [x] `scripts/archive/2026-12/corrections-2026-12-23-beveren-ksk-split.sql`
  (policy `beveren-ksk-split-2026-12-23`, dry-run → `-v apply=true`):
  - **326 sor** `home_team_id`/`away_team_id` relink `Beveren` → `KSK Beveren`:
    321 Belgian Pro League (1995-08-16…2007-05-19) + 5 fd-only Challenger sor,
    amelyek fd megfigyelése `Belgian Pro League` (2004-09-12, 2005-12-10,
    2006-04-22, 2006-12-16, 2007-02-10); az 5-nél `competition_id` →
    `Belgian Pro League` és `season_id` → 2004/05, 2005/06, 2006/07.
    Mind a 326 sorhoz `match_team_relink` audit `old_row`-ral.
  - **2 mellékcsatolt fd Pro League megfigyelés** (2005-02-05 3:1,
    2006-02-04 1:1) 10 `fact.provenance` sorának `subject_id` áthelyezése a
    Red Star Waasland Challenger sorról a KSK ugyanazon napi Pro League
    sorra (2 `provenance_subject_relink` audit `old_rows`-szal).
  - **2005-01-15-i szennyezett provenance**: `Club Brugge–Beveren` Pro League
    eredménye 0:1 → 3:1 (fd `club-brugge/beveren 3:1` + v1
    `v1t-1361/v1t-4612 3:1` alapján; `match_result_fix` audit `old_row`-ral);
    a v1 `Excelsior Virton–Beveren` Challenger 0:1 megfigyelés
    (`01a25ac1-0818-70b7-9893-27ccc8888162`, 5 provenance sor) leválasztása és
    új kanonikus sor létrehozása (`138b054b-20eb-4181-8381-438ffb2589eb`,
    Challenger Pro League 2004/05, date_only, 0:1; `match_split_create` +
    `provenance_subject_relink` audit).
  - `v1t-4735` (`Beveren`) `manual_review` source_entity_ref pótlása
    (`identity_ref_link` audit).
  - Összesen **332 policy audit sor**; visszaállítás:
    `scripts/archive/2026-12/rollback-2026-12-23-beveren-ksk-split.sql`.
- [x] `dedupe fixtures --from 1995-01-01 --to 2007-12-31` dry-run: **36
  fixture-csoport, 36 biztonságos pár, 0 kockázatos** (34 + 2 azonos
  verseny/szezon/csapatpár/nap). `--apply` (a `--review-note` nélküli szigorú
  `same_fixture_identity` út 10-et merge-elt és 26-ot kihagyott, majd az
  alap `--apply` a maradék 26-ot): **összesen 36 merge**, survivor a
  footballdata exact sor, áldozat a v1 `date_only` sor; mind az
  `ops.dedupe_archive`-ban.

### Ellenőrzések

- [x] `dedupe fixtures --from 1995-01-01 --to 2007-12-31` dry-run az apply
  után: **0 csoport, 0 biztonságos, 0 kockázatos, 0 merge**.
- [x] `footballctl integrity-check match-refs`: 0 aktív match-ref meccs nélkül,
  exit 0.
- [x] `reverify` az érintett 328 napra (1995-08-16…2007-05-19):
  **44 749 meccs kész, 0 hiba**.
- [x] globális `footballctl integrity --json` (teljes történelem): exit 0,
  **0 hard-fail** (duplikált kickoff 0, duplikált fixture-csoport 0,
  feloldatlan duplikátum 0, same-instant 0, hiányzó finished eredmény 0,
  árva provenance 0, aktív ref összevont entitásra 0, aktív match-ref meccs
  nélkül 0, nyitott breaker 0); `stale_scheduled_without_result` 66,
  `withheld_gates` 2541, `same_pair_same_day_groups` 42 (ismert),
  `pending_reviews` 3, `failed_jobs` 2 (a párhuzamos daemon napi ciklusa
  közben keletkezett, nem ebből a szeletből).

### Végeredmény és visszaállítás

- [x] `Beveren` **1076 → 751** (−326 relink + 1 új Challenger sor),
  `KSK Beveren` **1065 → 1355** (+326 − 36 dedupe), direct meccs **7 → 7**;
  `core.match` 1 234 639 → 1 234 609 (a daemon közben 5 új meccset vett fel),
  `ops.dedupe_archive` 49 285 → 49 322 (+36 + 1 daemon),
  `ops.entity_merge_archive` 2 628 (változatlan). A két entitás 1995–2007-es
  átfedése 0, `v1t-4735` ref aktív a `Beveren` entitáson; a `core.standing`
  (1 sor), `fact.season_team_stats` (11 sor) és `core.player_team_spell`
  (360 sor) mind a jelenlegi 2026/27-es `Beveren` szezoné, változatlan.
- [x] Visszaállítás: a `beveren-ksk-split-2026-12-23` audit 332 sorából
  (`old_row` / `old_rows` / `new_row`) a
  `rollback-2026-12-23-beveren-ksk-split.sql` minden írást visszaállít; a 36
  dedupe az `ops.dedupe_archive` 36 új sorából.

### Nyitott pontok

- [ ] Ghána `Medeama`/`Medeama SC`, katari név-szétválások
  (`Qatar`/`Al-Shamal`/`Al-Ahli` vs `Shamal`/`Al Ahli Doha`) és a 9 db 11-29-i
  elavult exact `scheduled` sor (a folytatás II nyitott pontjai).

## 2026-12-24-i folytatás VI — kódbugok + elmúlt hét teljességi javításai

Branch: `feat/forebet-research-integracio` (`688709c` alapján, külön worktree);
a párhuzamos `feat/kitti-labor-backtest` WIP érintetlen.

### Induló állapot

- [x] `pending_reviews` 3 (forebet fuzzy), `failed_jobs` 2 (research séma-drift),
  12 db 11-29-i elavult exact `scheduled` sor, Ghána `Medeama`/`Medeama SC`
  és Katar `Al Ahli Doha`/`Al-Ahli`, `Shamal`/`Al-Shamal` név-szétválások,
  12-18..12-24-i 7 napos teljesség ellenőrzése.

### Kódbugok javítva (TDD)

- [x] `rust/crates/ingest/src/research.rs`: `Competition.round` csak
  `Option<String>`-et fogadott, a 2026-12-22/23-i research envelope azonban
  számként (`11`, `16`) adta → `ParseError::SchemaDrift` és 2 elhalt discovery
  job. Új `de_string_or_number_opt` mind a szöveges, mind a numerikus
  fordulócímkét elfogadja; regressziós teszt
  (`numeric_competition_round_is_accepted_as_label`, előbb piros, utána zöld).
- [x] `rust/bins/footballctl/src/result_fill.rs`: a 0:0 írása feltétel nélkül
  tiltott volt, így a több független forrással igazolt 0:0 is hiány maradt.
  Most 0:0 csak akkor írható, ha a kötelező `note` legalább 2 forrás URL-jét
  tartalmazza; 2 unit teszt (egy URL → tiltott, két URL → engedélyezett).

### Adatjavítások (auditálva)

- [x] 3 pending forebet review jóváhagyva (`forebet:1643` → `Maccabi Ahi
  Nazareth`, `forebet:6088` → `Al Jazeera Amman`, `forebet:6103` → `Al Arabi
  Irbid`); `pending_reviews` **3 → 0**.
- [x] 3 `identity merge-team --via-alias --apply` (mind `eldobva 0`):
  `Medeama SC` → `Medeama` (17 meccs, 1 alias, 1 ref, 11 szezon-stat, 2 asset),
  `Al Ahli Doha` → `Al-Ahli` (2 meccs, 2 ref), `Shamal` → `Al-Shamal`
  (2 meccs, 1 ref); `dedupe fixtures` utána 0 biztonságos pár.
- [x] 12 db 2026-11-29-i elavult exact `scheduled` sor eredménye pótolva
  (`footballctl result-fill --apply`, 10 nem-0:0 + 2 kétforrásos 0:0;
  források: ModernGhana + hivatalos GPL Matchweek 13, FotMob + Global Sports
  Archive, ESPN + FC Dynamo hivatalos, AFREEQUE + KenyaFootballData;
  12 `manual_match_edit` audit + reverify).
- [x] `PSV (női)–Feyenoord (női)` 2026-12-20: 1:0 pótlása (`result-fill
  --apply`; PSV hivatalos + FotMob + ESPN).
- [x] `scripts/archive/2026-12/corrections-2026-12-24-stale-week-status-fix.sql`
  (policy `stale-week-2026-12-24-status-fix`, 3 `old_row` audit):
  `União de Leiria–Felgueiras 1932` és `East Bengal FC–Northeast United FC`
  → `postponed` (hivatalos klubközlemény / Sofascore + LVScore); a
  `Kasetsart–Muang Thong United` 12-21-i tükrözött exact `scheduled` sor →
  `canceled` + `duplicate_placeholder` (a valódi meccs 12-20 exact finished
  3:2, `01a298c1-d8e4-7260-8603-e1aec85cfb22`). Rollback:
  `rollback-2026-12-24-stale-week-status-fix.sql`.
- [x] `scripts/archive/2026-12/corrections-2026-12-24-research-schema-drift-requeue.sql`
  (policy `research-schema-drift-requeue-2026-12-24`, 2 `old_row` audit):
  a 2 séma-driftes failed research discovery job `failed` → `pending`;
  `failed_jobs` **2 → 0**. Rollback:
  `rollback-2026-12-24-research-schema-drift-requeue.sql`.

### Elmúlt egy hét (2026-12-18…12-24) teljességi mérése

- [x] Research napi envelope: 2204 egyedi `uid` (238/867/680/110/94/144/88
  meccs naponta) → **2204 aktív kanonikus `source_entity_ref`, 0 hiányzó meccs**.
- [x] Offline információ-importok dry-run (`research-match-link`,
  `match-insight-import`, `incident-import`, `team-stats-import`,
  `player-import`): **0 írt sor** — minden letöltött információ már be van
  töltve. A `match-insight-import` 10 `livescore:*` fájlt kihagy
  („nincs kanonikus meccs-ref”), de ezek a kanonikus meccsek más forrásból
  már rendelkeznek `match_insight` + `odds_quote` adattal.
- [x] Lezárt, eredmény nélküli meccs a 7 napon: **0**. A maradék 20 lejárt
  `scheduled` sor mind `S317_unresolved_result` editorial hold alatt áll
  (nem kitalált eredmény / hamis `postponed`); 12-18..12-24 `withheld` gate 8.

### Ellenőrzések

- [x] `cargo fmt --all --check` exit 0; `cargo clippy --workspace --all-targets
  -- -D warnings` exit 0; `cargo test -p football-ingest --test research`
  17/17; `cargo test -p footballctl --bin footballctl zero_zero` 2/2;
  `cargo build -p footballd --features obscura` + `cargo build -p footballctl`
  exit 0.
- [ ] Teljes `cargo test --workspace` ezen az ágon: a `football_v2_test` DB-n
  az 55–57 migráció már alkalmazva van (a `feat/kitti-labor-backtest` ágról),
  ezért itt `VersionMissing(55)` — a teljes workspace kaput a kompatibilis
  `feat/kitti-labor-backtest` ágon kell futtatni, és onnan telepíteni a
  futó daemon binárisát.

### Visszaállítás és nyitott pontok

- [x] Visszaállítás: a 3 merge az `ops.entity_merge_archive`, a review-k az
  `identity.review_queue`, a 13 eredmény az `ops.audit_event`
  (`manual_match_edit`), a 3 státusz és a 2 job a fenti 2 rollback SQL alapján.
- [ ] A 20 S317-hold alatti sor közül a v1 `v1t-163` (`Chaves` vs `Chaves II`,
  `Ponte da Barca` 12-20) és `Lusitano Évora 1911` vs `Lusitano Ginasio
  Clube` kontextus-kérdése külön szelet; a daemon újraindítása a friss
  `footballd` binárissal és a 2 requeue-olt job feldolgozásának ellenőrzése.

## 2026-12-24-i folytatás VII — `Chaves II` és `Lusitano Évora 1911` kontextusjavítás

Branch: `feat/forebet-research-integracio` (`e292be6` alapján, külön worktree);
a párhuzamos `feat/kitti-labor-backtest` WIP érintetlen.

### Induló állapot

- [x] A folytatás VI nyitott két kontextus-kérdése: a v1 `v1t-163`
  (`Campeonato de Portugal Prio` 2026/27 `Ponte da Barca–Chaves` 12-20
  `date_only`) valójában a `Chaves II`, valamint a `Lusitano Évora 1911`
  és `Lusitano Ginasio Clube` két entitás ugyanazt a Liga 3-as klubot
  fedi le ±1–2 napos forrás-eltolással; továbbá a `feat/kitti-labor-backtest`
  ágon a `connection.rs` teszt 68 táblát várt az 55–57 migrációk után (70 van).

### Elvégzett javítások

- [x] `scripts/archive/2026-12/corrections-2026-12-24-chaves-ii-cdp-relink.sql`
  (policy `chaves-ii-cdp-relink-2026-12-24`, dry-run → `-v apply=true`,
  24 `match_team_relink` audit `old_row`-ral; rollback:
  `rollback-2026-12-24-chaves-ii-cdp-relink.sql`): a `v1t-163` által
  bizonyított 24 `Campeonato de Portugal Prio 2026/27` sor csapatoldala
  `Chaves` → `Chaves II` (`01a24a32-1334-7222-afe4-2bbae07c76f1`).
  Bizonyíték: 2026-08-16 Os Limianos 3:1 GD Chaves B / Chaves II
  (SportyTrader, DiadeJogo, SoccerAssociation, FootyStats, BadB Stats),
  2026-08-23 Chaves II 1:0 Rebordosa, 2026-09-06 Vinhais 1:2 Chaves II,
  2026-09-13 Chaves II 1:0 Celoricense, 2026-12-20 Ponte da Barca 0:2
  Chaves II (`research:forebet:2511893`). A `Chaves` főcsapat 2007–2013-as
  `Campeonato de Portugal Prio` szezonjai és a 2026-os Liga Portugal 2 /
  Portugal Cup meccsei változatlanok.
- [x] `identity merge-team --via-alias --apply`:
  `Lusitano Ginasio Clube` → `Lusitano Évora 1911` (14 meccs, 4 alias,
  3 ref, 1 tabella, 20 játékos-spell, mind `eldobva 0`). A két entitás
  2026/27-es meccsei ugyanazokat a fordulókat fedték le ±1–2 napos
  v1/research dátumeltéréssel (pl. 10-09/10-11 Santarém 3:0, 10-24/10-25
  Oliveirense 2:2, 11-01 Vitória de Sernache 0:1, 12-05/12-06 Caldas 2:2,
  12-19/12-20 Louletano 1:0).
- [x] `dedupe fixtures --from 2026-08-01 --to 2027-05-01 --apply` **5 merge**
  (2 biztonságos + 3 S319b dátumon-átnyúló), majd 2 `dedupe pair` a
  fennmaradó ±1–2 napos párokra: **összesen 7 merge**
  (6 Lusitano + 1 `Ponte da Barca–Chaves II` 12-20 `date_only` áldozat).
- [x] `rust/crates/storage/tests/connection.rs` (a
  `feat/kitti-labor-backtest` ágon): 68 → **70 tábla**, indoklással
  (`0055`: `kitti_lab.run`, `kitti_lab.arm_result`).

### Ellenőrzések

- [x] `dedupe fixtures --from 2026-08-01 --to 2027-05-01` dry-run:
  **0 csoport / 0 biztonságos / 0 kockázatos**.
- [x] `footballctl integrity-check match-refs`: 0 aktív match-ref meccs nélkül.
- [x] `reverify` az érintett 36 napra (2026-08-08…2026-12-31):
  **19 639 meccs kész, 0 hiba**.
- [x] Végeredmény: 2026/27-es `Campeonato de Portugal Prio`-ban `Chaves`
  0, `Chaves II` **24** meccs (12 hazai + 12 vendég); `Lusitano Évora 1911`
  **213** meccs (20 a 2026/27-es ablakban), `Lusitano Ginasio Clube` 0.

### Visszaállítás és nyitott pontok

- [x] Visszaállítás: `rollback-2026-12-24-chaves-ii-cdp-relink.sql`,
  `ops.entity_merge_archive` (1 sor) és `ops.dedupe_archive` (7 sor).
- [ ] Következő pont: hiányzó odds/statisztika okainak forrás-onkénti
  végigkövetése (MCP / Hermes / SearXNG / research / tipplap / statsinfo),
  hogy a rendszer hogyan rakja össze az adatokat és van-e összerakási bug.

## 2026-12-24-i folytatás VIII — odds/statisztika összerakási hibák (forrás-térkép + javítás)

Branch: `feat/forebet-research-integracio` (`25f0af2` alapján, külön worktree).

### Pontról pontra: melyik forrásból mi jön, hogyan rakja össze a rendszer

Áramlás: `ops.source_policy` → `scheduler::generate_jobs` → `tick::process_job`
(fetch → `raw.artifact` → `stage.observation`) → `NormalizedDay::grouped_from_observations`
(kapcsolás: **`source_record_key == match_core.source_record_key`**) →
`Canonicalizer::materialize` (`fact.*`) → `verify_and_publish`
(verification + publish gate + odds trust) → API/kliens
(determinista preferencia: `ORDER BY trust_state DESC` + `COALESCE(max(price))`).

| Forrás | `stage.observation` aspect | Kulcs | Kanonikus tábla | Ütemezés |
|---|---|---|---|---|
| research napi envelope | `match_core`, `team_identity`, `match_environment`, `match_referee` | `m.uid` → `identity.source_entity_ref('match', m.uid)` + `fact.provenance` (5 core mező) | `core.match` | live, 60 perc slot + napi catchup |
| research `detail:<uid>` | `match_odds`, `match_stats`, `match_team_stats`, `match_events`, `match_insight`, `match_link` | `m.uid` (szigorú egyezés) | `fact.odds_snapshot/quote`, `fact.match_stats`, `fact.match_team_stats`, `fact.match_incidents`, `fact.match_insight` | csak a napi envelope `wants_detail` meccseire |
| tipplap day + `markets` | `match_core`, `match_odds` (1x2 + 7 piac) | `tipplap-{event_id}` → aktív match-ref | `fact.odds_snapshot/quote` (`write_market_odds`, gate nélkül) | 360 perc; markets csak aznapi linkelt ID-kra |
| footballdata CSV | `match_core`, `match_stats`, `match_referee`, `match_odds` | `footballdata-{date}-{home}-{away}` | `fact.match_stats`, `fact.odds_snapshot/quote` (B365/Avg/Max…) | discovery 1440 perc |
| statsinfo.co | **nincs observation** (CLI-only, nem SourceAdapter) | `statsinfo:{gid}` ref | `fact.match_stats`, `fact.match_team_stats`, `fact.match_incidents`, `fact.match_player_stats`, `fact.match_lineups` | nincs worker-job; feed jelenleg **HTTP 502** |
| fotmob / soccerway / openfoot | csak `match_core`, `team_identity` | — | **nem ír odds/stats táblát** | fotmob/soccerway disabled, openfoot 1440 perc |

**MCP / Hermes kereső:** nem vesz részt adatpótlásban. A SearXNG + Magnitude
kizárólag az `/v1/ai/ask` emberi kérdés-válasz útvonal (`rust/crates/ai/src/agent.rs`,
`rust/crates/api/src/routes/ai.rs`); a `worker` crate nem függ `football_ai`-tól.
Az MCP szerverek (uf-mcp, scrapling, browse) nincsenek bekötve a kanonikus
anyagosítási láncba.

### Mért adathiány (2026-12-18…12-24, 1888 lezárt meccs)

- Forrás-oldali: `fact.odds_quote` 506, `fact.match_team_stats` 521,
  `fact.match_stats` 558 meccsen. A tipplap 12-24-i napi odds feed 2834 sorból
  csak **14 meccsre** ad árat; a research 3366 detail JSON-ból **517**-nek van
  `markets` blokkja; a statsinfo.co feed 502-t ad.
- **Összerakási bug (nem forrás-oldali):** a 2026/12-es `_ls` (livescore) és
  `_fb` (forebet) detail fájlokban **105 `team_statistics` és 226 `odds.markets`
  blokk** van, és mind a 226-hoz / 105-höz kanonikus `source_entity_ref` tartozik
  (100%), mégis kimaradtak a kanonikus táblákból.

### Három kódbug javítva (TDD)

- [x] `rust/bins/footballctl/src/team_stats_import.rs`: a fájlszűrő csak
  `_espn`/`_fm` fájlokat engedett át, kizárva a `_ls`/`_fb` `groups` formátumú
  statisztikákat (a `team_stats_rows()` már támogatja a `groups`-t). Új
  `is_detail_file()` + regressziós teszt → `team-stats-import --apply`
  12-01..12-24: **402 meccs / 17 810 stat sor**, ebből 105 korábban kimaradt
  (7 napos `match_team_stats` lefedettség **521 → 532**).
- [x] Új `rust/bins/footballctl/src/research_odds_import.rs` +
  `ResearchOddsImport` CLI: a `_ls`/`_fb` fájlok `odds.markets` szótárát
  kanonikus `1x2`/`btts`/`dc`/`ou` quote-okká alakítja, kizárólag stabil
  `source_entity_ref` alapján, napi tranzakció + audit
  (`research-odds-import-2026-12-24`). 2 unit teszt. `--apply`
  12-01..12-24: **226 meccs / 2885 quote** (`LiveScore` 2865, `Forebet` 20).
- [x] `rust/crates/storage/src/repositories/trust.rs`: `load_match_odds`
  bookmaker-preferenciája csak `default/B365/Avg/Max` volt, így a research
  LiveScore/Forebet záróárak láthatatlanok maradtak a trust/gate és odds-panel
  számára. Új `ODDS_BOOKMAKER_PRIORITY` + `canonical_odds_expr()` (régi sorrend
  megtartása, `LiveScore`/`Forebet` fallback), 1 unit teszt.

### Ellenőrzések és nyitott pontok

- [x] `cargo fmt --all --check`, `cargo clippy --workspace --all-targets -- -D
  warnings`, `cargo build -p footballd --features obscura`, `cargo build -p
  footballctl`: exit 0; célzott tesztek: `footballctl` bináris új tesztjei
  3/3, `football-storage --lib` új teszt 1/1.
- [ ] A teljes workspace kapu ezen az ágon `VersionMissing(55)` (test DB 55–57),
  a daemon binárisát a `feat/kitti-labor-backtest` ágról kell telepíteni.
- [ ] Forrás-oldali hiány marad: tipplap napi odds szűködése (14 meccs),
  statsinfo.co 502, valamint a `trust.rs` `ops.source_trust` research odds
  osztálya (a `provisional` → `verified` átmenet a forrás-trust policy döntése).

## 2026-12-24-i folytatás IX — napi részletes meccsadatok (keret, játékosstat, lövés, esemény)

Branch: `feat/forebet-research-integracio` (`f178f01` alapján, külön worktree).

### Induló mérés (2026-12-18…12-24, research detail JSON ↔ kanonikus DB, csak `source_entity_ref`-es meccsek)

| JSON blokk | JSON+ref | DB | Hiány | Fő ok |
|---|---:|---:|---:|---|
| `events` → `fact.match_incidents` | 1582 | 1570 | 12 | fájlszűrő (`_espn` csak) |
| `team_statistics` → `fact.match_team_stats` | 400 | 400 | 0 | a VIII. blokk javította |
| `lineups` → `fact.match_lineups` | 405 | 306 | 99 | fájlszűrő (`_fm`/`_espn` csak) |
| `player_statistics` → `fact.match_player_stats` | 89 | 24 | 65 | fájlszűrő (`_fm`/`_espn` csak) |
| `shotmap` → `fact.match_shots` | 51 | 11 | 40 | fájlszűrő (`_fm`/`_espn` csak) |
| `weather` → `fact.match_environment` | 1995 | 1994 | 1 | forrás-oldali/import-kihagyás |
| `referee` → `fact.match_official` | 34 | 34 | 0 | — |

### Két újabb fájlszűrő bug javítva (TDD)

- [x] `rust/bins/footballctl/src/player_import.rs`: `is_player_detail_file()`
  `_fm`/`_espn` (+ `fm-`/`espn-`) mellé `_ls`/`_fb` (+ `ls-`/`fb-`) – a research
  LiveScore/Forebet fájlok ugyanabban a sémában hordozzák a `lineups`,
  `player_statistics`, `shotmap` blokkokat. 1 új unit teszt (előbb piros).
  `player-import --from 2026-12-01 --to 2026-12-24 --apply`:
  **3708 fájl / 2755 játékosentitás / 27 623 lineup / 218 139 játékos-stat /
  1418 lövés / 27 623 tagság sor**.
- [x] `rust/bins/footballctl/src/incident_import.rs`:
  `is_incident_detail_file()` `_espn` mellé `_fm`/`_ls`/`_fb` (+ prefixek);
  a `choose_document()` továbbra is csak `espn:` UID-nál olvassa a gazdagabb
  nyers fájlt, így nem írja felül az ESPN eseményeket. 1 új unit teszt.
  `incident-import --from 2026-12-01 --to 2026-12-24 --apply`:
  **3333 fájl / 1583 meccs / 16 509 esemény** (forrásonkénti teljes csere).

### Ellenőrzések és végső lefedettség

- [x] JSON→DB maradék 12-18..24: `events` **0**, `team_statistics` **0**,
  `shotmap` **0**, `referee` **0**; `lineups` **29** (mind üres ESPN keret:
  `starters: []`, `substitutes: []`, `status: reported` — forrás-oldali hiány),
  `player_statistics` **1** (`espn:401930669`: a `player_statistics` elemekben
  nincs `team_id`, a `player_import.rs` nem találgat oldalt),
  `weather` **1** (`forebet:2537194`).
- [x] 7 napos kanonikus fedettség (előtte → utána): `match_lineups`
  **347 → 415**, `fact.match_player_stats` **290 → 355**, `fact.match_shots`
  **11 → 49**, `fact.match_incidents` **1545 → 1558**; `match_insight` 1879,
  `match_environment` 1753, `match_team_stats` 532, `match_stats` 558,
  `odds_quote` 506 (1888 lezárt meccsből).
- [x] `cargo fmt --all --check`, `cargo clippy --workspace --all-targets -- -D
  warnings`, `cargo build -p footballd --features obscura`, `cargo build -p
  footballctl`: exit 0; 2 új unit teszt zöld.

### Korrekció a VIII. blokk trust-diagnózisához

- [x] A `Provisional` odds-trust állapot **nem** `ops.source_trust` ürességből
  adódik: `group_by_provider` a `provider = None`-t önálló csoportnak veszi,
  így `research`, `tipplap`, `footballdata` 3 független csoport; az
  `ODDS_TOLERANCE_DEFAULT = 0.0` mellett a független bookmakerek záróárai
  eltérnek (pl. `footballdata` B365 2.00/3.70/3.50 vs `research` LiveScore
  2.00/3.80/3.40), tehát a `Provisional` a helyes kiértékelés. Trust policy
  módosítás nem történt.

### Visszaállítás és nyitott pontok

- [x] Visszaállítás: `git revert` a két fájlszűrő commitjára; a tömeges
  offline importok auditáltak (`ops.audit_event`, forrásonkénti teljes csere),
  visszafordításuk a következő research ciklussal / `ops.audit_event`
  alapján lehetséges.
- [ ] Forrás-oldali maradék: 29 üres ESPN keret, 1 `team_id`-nélküli
  `player_statistics` blokk, 1 hiányzó `weather`, tipplap napi odds szűködése
  (14 meccs), statsinfo.co HTTP 502; ezek nem összerakási hibák.

## 2026-12-24-i folytatás X — képességkatalógus + képesség-alapú összehangolás (uf-mcp)

Branch: `feat/forebet-research-integracio` (`329b433` alapján, külön worktree).

### A tegnapi MCP rendszer és a két kimeneti csatorna

- `~/.config/opencode/opencode.json` → `uf-mcp`
  (`/Users/susleczandras/Documents/Code/uf-mcp`, `python -m uf_mcp`,
  Camoufox/Scrapling, 20 `uf_*` tool: `uf_status`, `uf_sources`, `uf_day`,
  `uf_match`, `uf_gaps`, `uf_gap_plan`, `uf_forebet`, `uf_odds`,
  `uf_research_match`, `uf_player_dossier`, `uf_news`, `uf_transfers`,
  `uf_live`, `uf_verify_table`, `uf_fetch`, `uf_web_search`, ...).
- **1) Detail csatorna (már bejut a v2-be):** `raw/details/*.ufmcp.json` /
  `forebet-*.json` / `livescore-*.json` (`object: uf_mcp_detail`,
  `source: sofascore`) 16 mezőjét
  `FootballResearch/docs/api-export.py:_merge_ufmcp_detail` pótlja a
  `api/v1/matches` kimenetbe, **csak a hiányzókat**; ezeket a v2 CLI-importjai
  feldolgozzák.
- **2) Odds csatorna (eddig kimaradt):** `raw/odds-YYYY-MM-DD.json`
  `by_match` gyűjteménye (`sources`: `tipplap`, `football-data-fixtures`,
  `espn`, `betexplorer`, `uf-mcp:sofascore`; 12-24-én `uf-mcp`:
  `outbox_files=15`, `outcomes_added=6`, `conflicts=3`). A v2
  `ResearchAdapter` nem olvassa ezt a feedet.

### Képességkatalógus (dokumentáció)

- [x] `docs/operations/forras-kepesseg-katalogus.md`: forrásonként ×
  adatcsoportonként pontosan mi mit ad (meccsalap, eredmény, keret/játékos,
  esemény, csapatstat, matchstat/xG, shotmap, időjárás/venue, bíró, odds,
  insight), milyen formában, ütemezéssel és korláttal; a v2 két írási útja;
  keresztforrásos kiegészítési táblázat és javítási sorrend.

### Két képesség-alapú összehangolási javítás (TDD)

- [x] `rust/crates/storage/src/repositories/match_detail.rs`: az odds LATERAL
  egyetlen `odds_snapshot`-ot választott `(trust_state='verified' DESC,
  source_id)` szerint → 226 többforrásos meccsből 156-on 6607 quote / 3044
  piac esett ki a kijelzésből. Új szabály: a metaadatot a leggazdagabb
  snapshot adja (`verified > market_count > captured_at > source_id`), a 7
  kanonikus piac értéke pedig **minden forrás quote-jaiból összefogódik**
  (`closing` preferenciával, bookmaker-sorrend `default > B365 > Avg > Max >
  bármelyik`). Új integrációs teszt:
  `rust/crates/storage/tests/match_detail_odds_merge.rs` (előbb piros).
  Élő API `/v1/match/01a1e9e9-...` ellenőrzés: **7/7 piac** megjelenik
  (`home/draw/away/btts_yes/btts_no/over25/under25`), `odds_source=tipplap`.
- [x] `rust/bins/footballctl/src/research_odds_import.rs`: új
  `parse_feed_entries()` / `is_odds_feed_file()` / `persist_quotes()` — a
  `raw/odds-YYYY-MM-DD.json` `by_match` bejegyzései is bekerülnek stabil
  `source_entity_ref` alapján (`bookmaker` = `bookmakers[0]`, fallback
  `sources[0]`), napi tranzakció + `research_odds_import` audit.
  Új unit teszt (előbb piros). `research-odds-import --from 2026-12-18 --to
  2026-12-24 --apply`: **2199 fájl / 989 meccs / 13 256 quote / 864 írt
  meccs**; a 7 napos `fact.odds_quote` **19 725 quote / 31 bookmaker /
  10 152 egyedi piac-meccs kombináció** (korábban 5213 a kijelzésben).

### Ellenőrzések

- [x] `cargo fmt --all --check`, `cargo clippy --workspace --all-targets -- -D
  warnings`, **`cargo test --workspace -- --test-threads=1`: 1125 passed /
  0 failed** (a `feat/kitti-labor-backtest` ágon, 58 migrációval);
  `research_odds_import` 3/3, `match_detail_odds_merge` 1/1.
- [x] `scripts/archive/2026-12/verify-2026-12-24-capability-coverage.sql`
  (read-only) lefut: forrásonkénti fedettség + keresztforrásos egyedi
  kiegészítések (`lineups` 42, `match_stats` 133, `match_team_stats` 131,
  `odds` 30, `incidents` 1) + 10 152 összeállított piac.
- [x] `footballd` + `footballctl` frissítve (`*.bak-20261224-1030`), daemon
  újraindítva (`kickstart -k`, pid 98174, migration hiba nélkül).

### Visszaállítás és nyitott pontok

- [x] Visszaállítás: `git revert` a két kód-commitra; az odds-import
  `ops.audit_event` (`research_odds_import`) + `fact.odds_quote` ON CONFLICT
  frissítés, a következő research ciklus újraírja.
- [ ] Forrás-oldali maradék: 29 üres ESPN keret, 1 `team_id`-nélküli
  `player_statistics`, 1 `weather`, tipplap odds visszaesése, statsinfo.co
  502, FotMob 403; az `uf-mcp` `uf_gaps`/`uf_gap_plan` célzott hívása
  külön szelet lehet a konkrét hiányzó meccsekre.

## 2026-12-24-i folytatás XI — statsinfo 502 diagnózis + duplikátumok újravizsgálata

Branch: `feat/forebet-research-integracio` (`2339b57` alapján, külön worktree).

### statsinfo.co 502 — átmeneti upstream/CloudFront hiba

- [x] A korábban mért `Error: statsinfo letöltés sikertelen: ... (HTTP 502)`
  (2026-12-20 feed) **átmeneti** volt: 2026-12-24-én a
  `https://d3skketn98dcjt.cloudfront.net/apiv3/feed/1/2026-12-{18..24}/?o=dt`
  mind a **7 nap HTTP 200**-t ad (`server: nginx/1.18.0`,
  `x-powered-by: PHP/7.0.33`, `x-cache: Miss from cloudfront`), valós JSON
  tartalommal. A `statsinfo_import.rs` lezárt napokra cache-el, így a kvóta
  nem ég, 502 esetén a régi cache marad.
- [x] `statsinfo-import --from 2026-12-18 --to 2026-12-24` dry-run:
  **7 nap / 2241 feed-meccs / 1016 befejezett / 516 linkelt / 0 új sor** —
  a statsinfo adatok már teljesek a kanonikus DB-ben (`match_stats` 244,
  `match_team_stats` 241, `incidents` 112, `lineups` 42 meccs), az 502 nem
  okozott adatvesztést.

### Duplikátumok: három gyökér, 57 auditált merge

- [x] **2026-12-24 jordán duplikátum** (`dedupe same-day` találta):
  `Al-Jazeera–Al-Arabi` (`research:livescore:1919985`, `Pro League` JO) vs
  `Al Jazeera Amman–Al Arabi Irbid` (`research:forebet:2567497`,
  `Premier League` JO). Gyökér: a 12-24-i forebet review approve két új
  entitást hagyott jóvá már létező jordán klubokra (`Al Jazeera Amman` =
  `Al-Jazeera`, `Al Arabi Irbid` = `Al-Arabi` JO), és a research:forebet
  külön verseny-entitást használt. Javítás: 2 `identity merge-team
  --via-alias --apply` (eldobva 0) + `dedupe pair` (túlélő a prov=35-ös
  livescore sor).
- [x] **2026-12-23/24 albán cross-day duplikátum** (`dedupe variants
  --allow-loose --cross-competition` találta): `FC Dinamo City–Tirana`
  (`v1-2619382`, 12-23 `date_only`) vs `FC Dinamo City–KF Tirana`
  (`research:livescore:1836801` + `forebet:2518691` + `openfoot`, 12-24
  `exact`). Gyökér: `Tirana` (`v1t-4228`, 623 meccs) vs `KF Tirana`
  (`research:fm:10029`, 16 meccs) entitás-szétválás + v1 1 napos eltolás.
  Javítás: `merge-team --via-alias --apply` + `dedupe pair`.
- [x] **2026-12-01…12-14 névváriáns duplikátumok**: a napi
  `dedupe variants --allow-loose --cross-competition --apply` ciklus
  **55 valódi duplikátumot** vont össze (pl. `Gent II–Virton` /
  `Excelsior Virton`, `Jezero–Otrant` / `Otrant-Olympic`, `Werder
  Bremen–Leverkusen`, `Primera Federación` és `Superliga`/`Liga II`
  névváriáns párok), amelyeket a `dedupe fixtures` (azonos
  `competition_id` + csapat-ID) és a `dedupe same-day` nem látott.

### Ellenőrzések

- [x] 2026-12-01…12-24 mind a 24 napra `dedupe variants --allow-loose
  --cross-competition` és `dedupe same-day` dry-run: **0 maradék nap**.
- [x] `dedupe fixtures --from 2026-11-01 --to 2026-12-24`: **0 csoport**.
- [x] `integrity --from 2026-11-01 --to 2026-12-24`: duplikált kickoff 0,
  duplikált fixture 0, feloldatlan cross-source 0, azonos pillanat 0,
  azonos nap 0, árva provenance 0, failed job 0;
  `eredményhiány miatt visszatartva` **3495 → 3472**, `lejárt scheduled`
  **65 → 64**.
- [x] `reverify` az érintett 16 napra: **7660 meccs, 0 hiba**.

### Visszaállítás

- [x] `ops.entity_merge_archive` (3 új sor) és `ops.dedupe_archive`
  (57 új sor, teljes duplikátum payload-lal) alapján visszafordítható.

## 2026-12-24-i folytatás XII — névváriáns dedupe automatizálása a workerben

Branch: `feat/forebet-research-integracio` (`d3d1f02` alapján, külön worktree).

### Probléma

A `tick.rs::auto_dedupe_day` már futtatott `variant_duplicate_groups_between(...,
true)`-t, de az `auto_merge_pair(..., true)` a **szigorú**,
`cross_competition = false` ágon ellenőrzött (`is_strict_variant_same_match`),
és csak az adott UTC-napra keresett. Ezért a 12-01…12-24-i 55 névváriáns +
2 jordán/albán keresztverseny duplikátumot kézzel kellett
`dedupe variants --allow-loose --cross-competition --apply`-val összevonni.

### Javítás (TDD)

- [x] `rust/crates/worker/src/tick.rs`: új `AutoMergeMode` enum
  (`Exact`, `LooseVariantCrossCompetition`); `auto_merge_pair` a loose módban
  `dedupe::is_variant_same_match(..., true)`-t hív (ugyanaz a biztonsági őr,
  mint a CLI `--allow-loose --cross-competition`: azonos normalizált
  verseny-ország, csapat-kontextus, ≤12h / `date_only` ≤36h, tükrözött
  eredmény-védelem).
- [x] `auto_dedupe_day` névváriáns ága: **±1 napos ablak**
  (`date.pred()..date.succ()`) és a CLI-vel azonos túlélő-sorrend
  (`has_result > exact kickoff > has_odds > provenance_count > verified gate >
  competition_priority > created_at`).
- [x] Új integrációs teszt:
  `tick::tests::auto_merge_loose_variant_across_competitions` (két külön
  verseny azonos országgal, `FC Dinamo City`/`Dinamo City` +
  `KF Tirana`/`Tirana`, `date_only` vs `exact`, 1 napos eltérés →
  `AutoMerge::Merged`; előbb piros, utána zöld).

### Ellenőrzések és telepítés

- [x] Tiszta ágon `cargo fmt --all --check` és `cargo clippy -p football-worker
  --all-targets -- -D warnings`: exit 0; `cargo test --workspace
  -- --test-threads=1`: **1128 passed / 0 failed** (a
  `feat/kitti-labor-backtest` ágon, 58 migrációval).
- [x] `footballd` újraépítve és telepítve (`*.bak-20261224-1045`), daemon
  újraindítva (`kickstart -k`, pid 12069, `worker elindult`, migration hiba
  nélkül).

### Visszaállítás

- [x] `git revert` a kód-commitra; az automatikus merge-ek az
  `ops.dedupe_archive`-ban auditáltak.
