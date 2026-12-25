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
