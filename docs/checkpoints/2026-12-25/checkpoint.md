# Checkpoint — 2026-12-25

## Induló állapot

- Branch: `feat/kitti-labor-backtest`, HEAD `df6f9fd`. A munkakönyvtárban 3
  módosított Swift fájl volt (`HomeHeader.swift`, `HomeView.swift`,
  `MatchListView.swift`) egy másik munkafolyamatból — nem nyúltunk hozzá.
- `./scripts/daily-check.sh` első futása PIROS: `/v1/day/2026-12-24` timeout;
  ismételt futásra zöld (a hiba nem volt reprodukálható).
- `footballd.log`: 0 ERROR, csak `slow statement` WARN-ok és 2
  névváltozás-őr WARN (`forebet:6096`, `forebet:3578`).

## Tervezett szelet

Bughunt: a research forrás csapat-kulcs névtér hibájának javítása.

## Eredmény

- [x] **Gyökér-ok** — a research napi dokumentum egyesített meccsén a
  csapat-ID-k annak a forrásnak a névteréből jönnek, amelyik az alaprekordot
  adta, nem mindig az `uid` prefixéből. Mérve (2026-12-21..24 napi
  dokumentumok): a `forebet:` uid-ú, más forrással is egyesített 14 meccsből
  13 a livescore, 1 az espn névteret használta (pl. `forebet:2520669`
  csapatai `livescore:6096` = Avenir de La Marsa és `livescore:4556` =
  Club Africain; a valódi `forebet:6096` = Buqa'a Amman).
- [x] **Kód** — `rust/crates/ingest/src/research.rs`: új `SourceIds`
  (serde) és `team_source_prefix`; a `forebet:` uid-ú, livescore/espn
  forrással is egyesített meccs csapat-kulcsa a tényleges forrás prefixét
  kapja (`livescore:` / `espn:`), a forebet-only meccs marad `forebet:`.
  A `source_home_id` / `source_away_id` payload is a javított kulcsot kapja.
- [x] **Regressziós teszt** — `rust/crates/ingest/tests/research.rs`
  `merged_forebet_record_uses_the_team_id_source_namespace` (livescore és
  espn névtér, forebet-only változatlan, hibás `forebet:6096` nincs).
- [x] **Adattisztítás** — `scripts/archive/2026-12/2026-12-25-research-team-key-namespace-fix.sql`
  (dry-run + apply): 26 hibás `team_identity` observation törölve (archív
  `ops.audit_event.detail.old_observation`, 0 FK-hivatkozás), a hibás
  `forebet:6096` pending review elutasítva. Rollback:
  `scripts/archive/2026-12/rollback-2026-12-25-research-team-key-namespace-fix.sql`.
  Mérve: hibás obs maradék 0, pending review 5 → 4, audit sor 27.

## Futott ellenőrzések

- `cargo fmt --all --check` → exit 0
- `cargo clippy -p football-ingest --all-targets -- -D warnings` → exit 0
- `cargo test -p football-ingest --test research` → 17 passed / 0 failed
- `cargo check -p footballd -p footballctl` → exit 0
- `psql ... -f scripts/archive/...-fix.sql` dry-run → `cel_observation 26 / cel_review 1`
- `psql ... -v apply=true -f ...` → INSERT 0 26, DELETE 26, INSERT 0 1, UPDATE 1
- ellenőrző SQL → `remaining_wrong_obs=0`, `pending_reviews=4`, `audit_rows=27`
- rollback dry-run → `observation_cleanup 26`, `review_reject 1` (nem írt)
- `./scripts/db-check.sh` → dev OK (73 tábla, 7 szabály); a test DB nem
  migrációs állapotban lévőnek jelzett (74 tábla, migration 59 „data catalog
  log” a párhuzamos `football-app-v2-catalog` worktree-ből, 10 üzleti sor) —
  nem ehhez a szelethez tartozik, a test DB-t nem nyitottuk meg.

## Nem ellenőrzött / nyitott

- A futó `footballd` még a régi adaptert tartalmazza: a javítás csak a
  következő build + `install-footballd-agent.sh` után él. A következő
  research-importnál kell látni, hogy a `livescore:6096` / `espn:7085`
  team_identity megfigyelések megjelennek, és nincs névváltozás-őr WARN.
- A 4 maradék pending review (forebet:3480, 21822, 1525, 8787) valódi
  fuzzy névvariáns döntés, nem ehhez a hibához tartozik.
- A `daily-check` első futásának `/v1/day/2026-12-24` timeoutja nem volt
  reprodukálható (ismételt futás zöld, a hívás 0,07–0,11 s).

## Daemon-élesítés és élő ellenőrzés

- [x] **Build + telepítés** — `cargo build -p footballd --features obscura` →
  exit 0 (28 s); a régi bináris mentve:
  `agent/bin/footballd.bak-20261225-20261225-0948`;
  `scripts/install-footballd-agent.sh` → `agent telepítve és elindítva`,
  `/v1/health` 200, telepített `footballd` 09:48.
- [x] **Élő import-próba** — a 12-23-i napi dokumentum újraimportja
  discovery jobbal (`bugfix-2026-12-23-095225`, status done, 0 hiba).
  Eredmény: a `forebet:2520669` match_core új megfigyelése `source_home_id
  livescore:6096`, `source_away_id livescore:4556`; új team_identity
  megfigyelés `livescore:6096` (Avenir de La Marsa) és `livescore:4556`
  (Club Africain) 09:52:18-kor. Az új import naplójában 0
  „csapatnév-váltás bizonyíték nélkül” WARN (az utolsó ilyen a régi
  daemonból 07:31), új review nem nyílt (pending maradt 4).

## Friss szemle (2026-12-25, később)

- [x] **Adapter-hatókör ellenőrzés** — az összes elérhető api/v1 daily
  dokumentum `source_ids` mintái: `espn|('espn')` 22172,
  `espn|('espn','forebet')` 272, `fm` 17853, `forebet|('espn','forebet')` 1,
  `forebet|('forebet')` 1109, `forebet|('livescore','forebet')` 13,
  `livescore|('livescore')` 5500, `livescore|('livescore','forebet')` 681.
  Nincs `espn`+`livescore` kombináció, így a `livescore` → `espn` prioritás
  mindenhol helyes; a `forebet:` hibrid esetek száma 14 (13 livescore +
  1 espn), egyezik a javítással. Az `fm:` rekordok csapat-ID-i a fotmob
  névtérben vannak (nem érintettek).
- [x] **Rollback SQL hiba javítva** — a rollback `apply` ága két hibás
  utasítást tartalmazott (`SELECT * FROM jsonb_populate_record(...) FROM ...`
  szintaxis; `record ->> text` a review-visszaállításban). Javítva
  `CROSS JOIN LATERAL jsonb_populate_record(...)` + jsonb mezőkiosztás;
  tranzakciós próba (COMMIT helyett ROLLBACK): `INSERT 0 26`, `UPDATE 1`,
  `DELETE 27`, a `forebet:6096` review visszaáll `pending`-re, utána rollback
  → az adatbázis változatlan (pending 0, audit 27 sor). A rollback dry-run
  továbbra is zöld.
- [x] **4 fuzzy forebet review eldöntve (jóváhagyva, forrás-bizonyítékkal)**:
  1. `forebet:3480` „Ind Santa Fe” → **Santa Fe** (01a1f823-9350-70a5-93d0-8027ed68ecad):
     Forebet 2567670 (Primera A, 2026-12-17, Atlético Bucaramanga–Ind Santa Fe
     1-3); EFE/BBC 2026-12-17: Independiente Santa Fe 1-3 Bucaramanga (bajnok).
  2. `forebet:21822` „Verona U19” → **Hellas Verona U19**
     (01a25b32-ed4f-70a0-8423-7378e9d0642e), nem Chievo Verona U19: Forebet
     Primavera 1 2026-12-17 (2521043, Sassuolo U19 0-0) és 2026-12-21 (2521055,
     Lazio U19 1-1); sassuolocalcio.it, Transfermarkt, 365Scores ugyanezeket a
     meccseket Hellas Verona U19-hez kötik.
  3. `forebet:1525` „Pretoria University” → **University of Pretoria**
     (01a23573-c9c8-7037-b64a-72cc0a450329): Forebet 2519785 (National First
     Division, 2026-12-17, Cape Town City–Pretoria University); amatuks.com,
     Wikipedia, PSL: University of Pretoria F.C. (AmaTuks) az NFD-ben.
  4. `forebet:8787` „Quwa Al Jawiya” → **Al Quwa Al Jawiya**
     (01a1f398-e50c-73fa-97eb-2e97359c7ef5): Forebet 2563906 (Iraq Stars League,
     2026-12-25, Shorta Baghdad–Quwa Al Jawiya); a kanonikus fixture ugyanaz
     (livescore:1871319, Al Shorta–Al Quwa Al Jawiya, 2026-12-25 12:00).
  Eredmény: `identity.review_queue` pending 0 (approved 33422, rejected 2237);
  4 aktív `source_entity_ref` (`forebet:3480/21822/1525/8787`); 4 új reviewed
  `manual_review` alias („Ind Santa Fe”, „Verona U19”, „Pretoria University”,
  „Quwa Al Jawiya”).

## Bughunt — első kör (2026-12-25, commit után)

- `git commit` `de0ea03` (5 fájl: adapter, teszt, 2 SQL, checkpoint); a
  párhuzamos Swift fájlok és a `statsinfo_import.rs` érintetlen.
- **Ellenőrzött, tiszta:** `cargo clippy --workspace --all-targets -- -D warnings`
  exit 0; `./scripts/daily-check.sh` ZÖLD (0 failed job, 0 pending review,
  API health 200); `footballctl integrity` (globális) OK — de ADATHIÁNY
  (0/0 kemény hiba, 35 lejárt scheduled, 2543 withheld);
  `/v1/ops/status` 200 (16 pending job mind jövőbeli slot, 0 leased,
  6 quarantined coverage slot, integritás cache frissítés működik);
  ma 0 ERROR a naplóban; 71 slow statement (max 6,73 s).
- **Talált adatdefektusok (még nincs javítva, külön szelet):**
  1. **Placeholder csapatok kanonikus meccsekben** — inaktív `TBD Home`,
     `TBD Away`, `5th ranked`, `4th ranked` entitások 6 research-meccsben,
     közülük 4 `verified_publish` gate-tel (Coupe de France 11-28
     `TBD Home–Stade de Reims` ugyanabban a pillanatban, mint a valódi
     `Charleville–Reims`; NCAAW 11-27 `TBD Home–TBD Away`; Liga MX QF
     11-25/28 `5th ranked–4th ranked`; női barátságos 11-29
     `Indonesia–TBD Away`). A napi feed elrejti őket, de a
     `/v1/match/{id}` 200-at ad rájuk. 6 aktív ref (fm:1, fm:2,
     fm:1000022854, fm:1000022855, espn:131554, espn:131556) mutat az
     inaktív placeholder csapatokra.
  2. **Profil nélküli verseny-entitásra mutató aktív refek** — 6 ref
     (`Liga II|ROM`, `Liga II|ROU` → 2a0b409c; `World Cup U17 - I/J/K/L|INT`)
     olyan competition entitásra mutat, amelyhez nincs `core.competition`
     sor. Az integrity `active_refs_to_merged` ezt nem számolja.
  3. **Integritás-riport eltérés (szándékos, de félrevezető)** — CLI
     `same_pair_same_day_groups: 42`, `/v1/ops/status` 0 (a gyors riport
     kihagyja a történeti keresést). A 42 csoport mind történeti.
- **Következő döntési pont:** a placeholder meccsek forrás-bizonyítékos
  rendezése (valódi csapatpár pótlása vagy placeholder sor canceled +
  gate visszavonás) és a profi nélküli competition refek tisztítása;
  valamint új integritás-ellenőrzés placeholder/inaktív csapatú
  publikálható meccsekre.

## Placeholder és verseny-ref tisztítás + gyökér-ok (2026-12-25, 10:00 után)

- [x] **Gyökér-ok javítva** — `football_domain::identity::is_placeholder_team_name`
  eddig csak a `4th/5th ranked` alakot ismerte; a fotmob a Liga MX
  negyeddöntő mind a 8 párosát `1st…8th ranked` néven hozza. Mostantól
  bármely `Nth ranked` (számjegy + st/nd/rd/th + `ranked`) placeholder; új
  egységtesztek (1st–8th ranked, negatív kontrollok). A canonicalize
  placeholder-guardjai ezt használják, így a jövőben nem keletkezik
  placeholder csapat/meccs.
- [x] **Adattisztítás** — `scripts/archive/2026-12/2026-12-25-placeholder-match-and-ref-cleanup.sql`
  (dry-run + apply, 24 audit sor) és rollback
  (`rollback-2026-12-25-placeholder-match-and-ref-cleanup.sql`, tranzakciósan
  próbálva: 4 meccs, 4 eredmény, 4 gate, 1 hold, 1 ref, 1 meccs-csapat,
  6+6 ref/alias, 6 verseny-ref visszaáll, audit törölve; utána rollback).
  Eredmény:
  - 4 placeholder meccs canceled + duplicate_placeholder (Coupe de France
    TBD Home–Stade de Reims = duplikátum, valódi Charleville–Reims 0-2;
    Liga MX QF 5th/4th ranked 2 fantom sor; NCAAW TBD–TBD fantom);
    match_result / publish_gate / editorial_hold archiválva törölve;
  - `espn:401934478` match-ref rejected (valódi sor él);
  - Indonesia–Bhutan (W) 2-0 (2026-11-29): away TBD Away → Bhutan (W)
    (`01a2260e-93ca-7434-931c-d0333b31c007`), RRI/Global Sports Archive/
    Foot Mercato bizonyíték; `/v1/match/{id}`: Indonesia 2-0 Bhutan;
  - 6 placeholder csapat-ref (fm:1, fm:2, fm:1000022854, fm:1000022855,
    espn:131554, espn:131556) és 6 placeholder alias rejected;
  - `Liga II|ROM`/`Liga II|ROU` ref → valódi Liga II entitás (9cc45b64);
    `World Cup U17 - I/J/K/L|INT` ref → kanonikus World Cup U17 (01a1fa03).
  Mérve: aktív ref inaktív csapatra 0, profi nélküli verseny-ref 0, nem
  leállított placeholder meccs 0; ismételt dry-run 0/0/0/0/0/0.
- [x] **Daemon-élesítés** — `cargo build -p footballd -p footballctl --features obscura`
  exit 0 (18 s); régi bináris mentve `footballd.bak-20261225-placeholder`,
  `install-footballd-agent.sh` → agent újraindítva 10:02, health 200.
- [x] **Új pending review-k** — a 10:52–10:53-i import 6 új forebet fuzzy
  review-t nyitott (forebet:1118 Académica Coimbra, 4770 Cardiff Met, 20348
  Ostia Mare Lidocalcio, 892 Willem II Tilburg, 29335 Benghazi Al Jadida,
  2857 Bali United Pusam) — forrás-bizonyítékos döntésük külön döntési pont.

## Következő döntési pont

1. A 6 új forebet fuzzy review eldöntése forrás-bizonyítékkal.
2. A `rust/bins/footballctl/src/statsinfo_import.rs` módosítás nem ehhez a
   szelethez tartozik (párhuzamos munka), érintetlen.
3. Commit csak kérésre (a mai placeholder/ref javítás és a checkpoint
   bughunt-bekezdése nincs commitolva).

## Zárás — git-rendezés és branch-merge (2026-12-25, délután)

- [x] Két ág összefésülve a `feat/kitti-labor-backtest` ágba (majd push):
  `feat/data-catalog-ops` (`e39f694`, adatrendszer-katalógus + naplózás + ops API)
  és `feat/forebet-research-integracio` (`2e95384`, belga adatjavítások,
  odds/statisztika összerakási fixek, automatikus napi névváriáns dedupe);
  a két szöveges konfliktus (README, checkpoint) kézi feloldással, mindkét
  oldal megtartásával. Merge commitok: `ed3055e`, `9ad5dd0`.
- [x] Worktree-takarítás: `football-app-v2-auto`, `football-app-v2-catalog`
  eltávolítva; marad a fő worktree (`feat/kitti-labor-backtest`) és a
  `feat/trends-board` worktree. `wip/research-odds-merge-2026-12-24` megtartva
  (tartalmilag lefedve a `feat/forebet-research-integracio` ágon).
- [x] A `footballd`/`footballctl` a merge utáni kódból újraépítve és
  telepítve (`*.bak-20261225-merge`), a daemon újraindítva (pid 80211).
  `cargo fmt --all --check`, `cargo clippy --workspace --all-targets -- -D
  warnings` exit 0; `cargo test --workspace -- --test-threads=1`:
  **1132 passed / 0 failed**.
- [x] Élő API ellenőrzés: `/v1/ops/data-catalog?country=HU` (18 130 meccs),
  `/v1/ops/data-catalog/issues?country=HU&kind=missing_result` (2 sor) 200.
- [x] `footballctl data-catalog --apply`: **1 238 sor** a mai
  `ops.data_catalog_log`-ba (171 ország, 1 067 verseny; a versenysorok
  meccsszáma 1 234 666). `integrity` 12-18..12-24: 0 hard-fail,
  6 függő review (a 10:52-i forebet fuzzy review-k, külön döntési pont).

## Forebet-illeszkedés: 6 függő review + automatikus napi audit és nyomvonal (2026-12-25, délután)

- [x] **6 függő forebet csapat-review jóváhagyva** forrás-bizonyítékkal
  (`footballctl identity approve`):
  - `forebet:1118` Académica Coimbra → Académica de Coimbra (2026-12-18
    Académica–AVS 0:0, research:espn:3698);
  - `forebet:20348` Ostia Mare Lidocalcio → Ostia Mare (Sambenedettese–Ostia
    Mare 0:1, research:livescore:3859);
  - `forebet:2857` Bali United Pusam → Bali United (Bali United–PSIM
    Yogyakarta 3:2, research:espn:17733);
  - `forebet:29335` Benghazi Al Jadida → Al Jadida (Al Batnan–Al Jadida 2:1,
    research:livescore:417787; Transfermarkt: Benghazi Al-Jadida SC,
    BetExplorer: Al Jadida);
  - `forebet:4770` Cardiff Met → Cardiff Met University (Cardiff Met
    University–Connah's Quay Nomads 2:3, research:livescore:2820);
  - `forebet:892` Willem II Tilburg → Willem II (Telstar–Willem II 2:0,
    v1t-150/footballdata:willem-ii).
  Mind a 6 `manual_review` team-ref + reviewed alias lett; függő review 0.
- [x] **Automatikus napi forebet-illeszkedés audit** (a worker 30 perces
  sweepjében, ma és tegnap): `rust/crates/storage/src/repositories/forebet_audit.rs`
  + `0060_forebet_alignment_log.sql`.
  - ellenőrzi: `unlinked` match-ref, `canceled_match`, `date_only_kickoff`,
    `pending_team_review`, `missing_forebet_insight`;
  - napló: `ops.forebet_alignment_log` (napi soronkénti kép),
    `ops.issue` (`forebet_alignment` warning a meccsen, `identity_review` a
    függő forebet review jelölt csapatán; megszűnéskor `resolved_at`),
    `ops.audit_event` (`forebet_alignment_audit`), worker `tracing::warn!`.
  - `ops.issue` kódbővítés: `forebet_alignment` (és a hiányzó
    `result_status_conflict` pótlása); domain `IssueCode::ForebetAlignment`.
  - `issues detect` most a nem-UUID `source_entity_id`-jű review-kat is
    naplózza (`identity_review` a jelölt csapaton) — eddig a `forebet:…`
    review-k teljesen láthatatlanok voltak az issue-listában.
- [x] CLI `footballctl forebet-audit [--date] [--apply] [--json]` és API
  `GET /v1/ops/forebet-audit?date=YYYY-MM-DD` (ops token; OpenAPI 51 útvonal),
  dokumentáció: `docs/operations/forebet-alignment.md`.
- [x] Mért állapot (`--apply`, dev DB):
  - 2026-12-25: 1 121 forebet rekord, linkelt 1 121, unlinked 0, hiányzó
    insight 108, lemondott 3, date_only 21, függő csapat-review 0, problémás
    sor 131 → 1 121 naplósor;
  - 2026-12-24: 1 056 rekord, linkelt 1 056, hiányzó insight 159, lemondott 3,
    date_only 21, problémás 182 → 1 056 naplósor;
  - nyitott `ops.issue`: `forebet_alignment` 223 (a két nap egyedi meccsei),
    `identity_review` 0 (a 6 review jóváhagyva).
- [x] **Worker sweep teljesítményhiba javítva** (a forebet audit bevezetése
  után derült ki: a daemon 100% CPU-n állt, a tick nem fejeződött be):
  a `variant_duplicate_groups_between` páros ciklusa páronként hívta a
  `normalize_name`-et (`cross_competition_compatible` → `age_marker` /
  `name_marks_womens`), a hétvégi napokon (±1 napos ablak ~1700 sor) ez percig
  tartott. Most a név-kontextust (`VariantCtx`: ország-kulcs, nem, korosztály-
  jelölő, női jelölő, branch) soronként egyszer számoljuk, és a ciklus csak a
  36 órás kickoff-ablakot nézi. Mérve: `dedupe variants --date 2026-12-20
  --cross-competition` 0.99s (előtte percek); a worker tick a 8 napos dedupe
  sweep + 2 napos forebet audittal ~12s alatt lefut (log: `worker tick kész`),
  a daemon nyugalomban 0% CPU.
- [x] Ellenőrzések: `scripts/db-reset.sh` (60 migráció), `cargo fmt --all
  --check`, `cargo clippy --workspace --all-targets -- -D warnings`,
  `cargo test --workspace -- --test-threads=1`: **1134 passed / 0 failed**
  (új: storage `forebet_audit` integrációs teszt, API `forebet_audit` teszt);
  dev DB-n 0060 alkalmazva; `footballd`/`footballctl` újraépítve és telepítve
  (`*.bak-20261225-forebet` ill. `-forebet2`), daemon újraindítva; élő API
  `/v1/ops/forebet-audit?date=2026-12-25` 200 (1121 rekord / 131 probléma);
  a worker logban mindkét napra `forebet illeszkedés problémák` WARN sor.
