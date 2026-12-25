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

## Következő döntési pont

1. A `rust/bins/footballctl/src/statsinfo_import.rs` módosítás nem ehhez a
   szelethez tartozik (párhuzamos munka), érintetlen.
2. Commit csak kérésre.
