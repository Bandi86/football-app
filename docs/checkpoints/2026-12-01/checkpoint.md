# 2026-12-01 — checkpoint

## Induló állapot

- A 2026-11-30-i checkpoint zölden zárult (Rust 806 teszt, Core 190/190, app 121/121);
  a README.md a 2026-11-29-i, illetve részben a 11-30-i állapotot tükrözi.
- A munkakönyvtár main ágon, origin/main ahead 5; WIP:
  docs/checkpoints/2026-11-30/checkpoint.md,
  rust/crates/storage/src/repositories/dedupe.rs,
  rust/crates/storage/tests/dedupe_merge.rs,
  scripts/archive/2026-12/corrections-2026-12-01-duplicate-fixture-results.sql (untracked).
- A footballd daemon fut (hu.bandi86.football.v2, pid 11327).

## Mai szelet — tervezés, adatírás nélkül

- [x] Kötelező olvasási sorrend elvégzése (AGENTS.md, README, spec/terv, 11-30 checkpoint, git status).
- [x] A projekt football-app-v2 skill és referenciáinak (gapfill, db-queries, data-ops, roadmap) átolvasása.
- [x] Read-only felmérés: v2 2026-08-01 előtti adatai, v1 lefedettség, név-illesztés,
      tabella-sémák, tárhely, review-/job-állapot.
- [x] Részletes terv leírása: docs/superpowers/plans/2026-12-01-v1-import-2026-08-elott.md.
- [x] A terv döntései rögzítve (felhasználói válasz, 2026-12-01): priorizált hullámok;
      előbb takarítás/külső tár; historikus tabella nem készül; date_only placeholder
      elfogadott; új verseny csak reviewed crosswalkkal.

## Futott ellenőrzések (mért)

- git status --short --branch → ## main...origin/main [ahead 5] + 3 módosított, 1 untracked fájl.
- v2 dev DB (read-only): core.match 314 204; 2026-08-01 előtt 271 763 meccs,
  30 verseny, 270 998 eredmény, gate 215 435 provisional + 56 328 verified / 0 withheld,
  181 659 oddsos meccs; legkorábbi kickoff 1993-07-23; core.standing 38 sor / 12 szezon.
- v1 football_app (read-only): matches 1 474 743; 2026-08-01 előtt 1 423 701 meccs,
  1 401 verseny, 1 410 196 eredmény; 1X2 odds 2 140 134 sor / 230 863 meccs;
  date_only 1 294 872 (91,0 %); standings 134 238 sor / 4 704 szezon.
- Név-illesztés (durva fold): 223 verseny név+ország egyezik (727 796 meccs),
  169 név egyezik de ország eltér (133 052), 1 009 nincs névegyezés (562 853).
  Csapatok: 3 995 / 1 034 / 22 272 (27 301-ből).
- Kapacitás: pg_database_size 9 316 MB; df -h: /System/Volumes/Data 9,9 GiB szabad (96 %).
- launchctl print gui/$(id -u)/hu.bandi86.football.v2 → state = running, pid 11327.
- Takarítási kandidátusok (read-only du -sh): rust/target 20 GB; ~/Library/Caches 3,0 GB;
  Xcode DerivedData 0,9 GB; ~/.cargo/registry 720 MB; FootballAppV2/agent 1,9 GB
  (nyers bizonyíték — nem törlendő).

## Nem ellenőrzött

- A teljes v1-import (canary sem futott): duplikátum-/review-/withheld-számok és a
  tényleges byte/meccs növekedés csak becslés.
- A fenti névegyezési számok durva Unicode-foldon alapulnak, nem reviewed crosswalk.
- Historikus, szezonválasztható tabella nem létezik a v2-ben; az erről szóló döntés nyitott.
- Valódi macOS képek/VoiceOver egy 1993-as meccsel nem készültek.

## Visszaállás

- Nem történt adat- vagy kódmódosítás; a két új dokumentum törlésével a fa visszaáll
  a mai induló állapotába. A WIP és a daemon érintetlen.

## Végrehajtási döntések (rögzítve)

- rust/target (~20 GB) törlése jóváhagyva.
- Canary: először Premier League 1992 (v1#1), majd Chinese Super League 2016
  (v1#218; a Serie D-t a v2-beli 9 csoport-entitás miatt lecseréltük).
- Branch: feat/v1-gapfill-2026-08-elott.

## Következő döntési pont

- A PL-1992 canary eredménye (duplikátumok, review-k, gate, byte-növekedés) után
  döntés a Serie D canaryról és az odds-observed_at kódfixről.

## Handoff

- **SZELET:** TERVEZET (jóváhagyás előtt, adatírás nélkül)
- **VÁLTOZOTT:** 2 új markdown dokumentum
- **FUTOTT:** fenti read-only mérések, mindegyik konkrét számmal
- **NEM ELLENŐRZÖTT:** import, crosswalk, kapacitás, UI
- **KOCKÁZAT:** lásd a terv §5
- **VISSZAÁLLÁS:** dokumentumok törlése
- **KÖVETKEZŐ DÖNTÉSI PONT:** PL-1992 canary eredménye → Serie D + odds-idő fix


## Canary eredmények (futtatott, dev DB)

### Canary 1 — Premier League 1992 (v1#1 → v2 01a1d9dd-…, GB-ENG)

- Dry-run: 461 meccs, 22 csapat, 0 odds, 0 kihagyás.
- Első --apply: +461 meccs (314 204 → 314 665), +461 observation, 0 új review,
  0 új duplikátumcsoport (7 maradt a kiindulásból).
- A v1 1992-es szezon 238 meccse 1992-be, 223 meccse 1993-ba esik; a v2-ben
  mind a 461 a 1992/93 szezon alatt van, 100 % eredménnyel.
- reverify 1992-08-01..1993-05-31: 461 meccs, 0 hiba; 449 verified +
  12 provisional gate.
- integrity 1992-08-01..1993-05-31: verdict OK (duplikátum 0, árva 0,
  withheld 10 — változatlan, pending 2909 — változatlan).
- coverage --competition Premier League --from 1992 --to 1993: 1992/93
  461 meccs, 100 % eredmény, 0 % odds (a v1 2004 előtt nem hordoz oddsot).
- Idempotencia: új --apply → 0 új meccs, 0 új review; az observation-ök
  új capture-ként nőnek (a nyers bizonyíték többszöri rögzítése szándékos).

### Canary 2 — Chinese Super League 2016 (v1#218 → új v2 entitás)

- Dry-run: 299 meccs, 19 csapat, 298 oddsos.
- Új verseny: Chinese Super League, CN, UUID 01a230ae-61b8-7745-bef8-944f350f2f45.
- Első kör: 210/299 meccs; 3 új v1-import review (2 no_exact_match, 1 fuzzy).
  A fuzzy review-t a v1 team_aliases (9790 → Chongqing Liangjiang Athletic)
  alapján identity approve --entity-vel oldottuk fel; a másik kettőt
  identity approve-create-vel, nem approve-create-all-lal (az a dev DB
  többi 2906 review-ját is jóváhagyná).
- Második kör: 0 pending v1-import review; a 299 v1-ID-ból 242 egyedi kanonikus
  meccs — 57 v1-ID duplikált fixture-pár volt (pl. v1-94783 = v1-2726915),
  a materializátor helyesen egy meccsbe vonta őket.
- Eredmény/odds: 242/242 eredmény, 242/242 oddsos, 100 % coverage.
- Odds-as-of: a mai capture-ben a v1 match_odds.observed_at
  (2026-09-29 … 2026-10-30) került a megfigyelésbe, nem a mai importidő —
  a kódfix működik (2 új egységteszt zöld).
- reverify 2016-03-01..2016-11-30: 6713 meccs, 0 hiba;
  integrity: verdict OK; coverage: 242 meccs, 100/100 %.
- Az API /v1/day/1992-08-15 9 meccs, date_only, 2–4 eredmény, verified;
  /v1/day/2016-03-04 26 meccs, exact, odds_forrás „v1 (football_app) import".

### Nem ellenőrzött

- A valódi appban az 1992-es napra való navigáció (a naptár-popover nem
  kínál AX-en közvetlen évszám-bevitelt); az API-válasz és a DTO-k ellenőrizve.
- A teljes Rust-kapu (fmt/clippy/workspace test/build) futása folyamatban.


### Kapu-melléklet: alapellenőrzés

- Az első check-foundation.sh futás piros volt: db-check.sh az ops.validation_rule
  számát 6-nak várta, miközben a 0042_result_status_invariant.sql (11-30) óta
  mind a dev, mind a test DB 7 szabállyal rendelkezik. Javítás:
  scripts/db-check.sh expected_rules=7 (visszafordítható egy sor).
- Újrafuttatás: dev DB OK (66 tábla, 7 szabály, 13 008 663 üzleti sor,
  118 123 worker sor). A teszt DB még szennyezett (0 szabály, 8 üzleti sor),
  ezért a workspace-teszt előtt db-reset.sh szükséges — a futó tesztút után.


### Idegen WIP a branch-en

- A futás közben (09:25) a munkakönyvtárban megjelent egy másik munkafolyamat
  változása: rust/crates/worker/src/tick.rs (evaluate_match_readonly kivonása)
  és rust/crates/worker/examples/gate_dry_run.rs. Ezt nem én írtam, nem érintem,
  nem stagingelem; a saját commitom csak a felsorolt fájlokat tartalmazza.


## Záró kapu (2026-12-01)

- [x] rust/target törlése: 10 GiB → 30 GiB szabad.
- [x] Branch: feat/v1-gapfill-2026-08-elott.
- [x] cargo fmt --all (a saját módosításokra) → OK.
- [x] cargo clippy --workspace --all-targets -- -D warnings → 0.
- [x] cargo test --workspace -- --test-threads=1 (DATABASE_URL + TEST_DATABASE_URL
      betöltve) → TESTS_OK, 0 bukás; benne a 2 új v1_odds-teszt.
- [x] cargo build -p footballd -p footballctl --features obscura → BUILD_OK.
- [x] scripts/db-reset.sh (csak test DB) → 42 migráció alkalmazva.
- [x] scripts/db-check.sh → dev OK (66 tábla / 7 szabály), test OK (66 / 7, 0 üzleti sor).
- [ ] scripts/check-foundation.sh teljes zöld: a cargo fmt --all --check lépés
      egy **idegen, párhuzamos WIP-fájl** miatt piros
      (rust/crates/worker/examples/gate_dry_run.rs, két sort kellene formázni).
      A saját fájljaink formázva vannak; a fájlt nem érintettük.

## Visszaállás (canary adatai)

- A két canary source_id-je ugyanaz a v1-import forrás (01a1e9cc-…); a capture
  azonosítók a raw.capture-ben. Rollback: a 1992/93 és 2016 szezonokhoz tartozó
  stage.observation → fact.provenance → core.match_result → core.match →
  raw.capture/raw.artifact törlése tranzakcióban, valamint a 3 újonnan létrehozott
  csapatentitás (01a230af-cd60-…, 01a230af-cdc1-…, 01a230ae-61b8-…) és a hozzájuk
  tartozó alias/ref/audit sorok. A gate-eket a reverify újraépíti.
