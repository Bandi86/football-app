# 2026-11-28 — checkpoint

## Induló állapot és tervezett szelet

- `main`: `cece562`, preview: `cdf57a8`; a futó app a preview-ból készült.
- Tervezett apró szelet: reggeli gyors ellenőrzés (tegnapi nap + integritás +
  lemez), majd a kijelölt meccs teljes részletezésének beágyazása a főoldal
  jobb oldali paneljébe (S220). A kijelölés nélküli panel tartalma majd később
  jön — most csak egyértelmű üres állapot.

## Záró eredmény

### Reggeli gyors csekk

- [x] `daily-check.sh 2026-11-27`: **EXIT=0 / ZÖLD**; detektált hiányjelek
  362 (missing_logo 182, open_past 131, missing_odds 49), rögzítve audit nélkül
  rendezve. Tipplap 238 linkelt esemény, markets 59 done / 0 failed.
- [x] `ops.job`: failed **0** (a tegnap nyitott kérdés — a `daily-check` csak
  az előző napot nézte — most reads: minden napon 0 failed).
- [x] `integrity --from 2026-11-27 --to 2026-11-28`: `verdict: OK`,
  duplikátum 0, failed job 0, nyitott breaker 0.
- [x] Lemez: reggel 1,4 GB szabad volt a párhuzamos worktree-k `rust/target`
      könyvtárai miatt; a felesleges build-artifactok törlése után **25 GB**.
      Forrás, adat vagy konfiguráció nem lett törölve.
- [x] Daemon `/v1/health`: OK.

### S220 — jobb oldali meccsrészletező panel

- [x] **Kijelölés → panel:** a bal oldali kártyára kattintva a teljes
      meccsrészletező a jobb panelben jelenik meg; nem nyílik új ablak/sheet.
      A régi modalis sheet továbbra is él keskeny ablaknál (< 1200 pt),
      ahol nincs jobb panel.
- [x] **Egyetlen forrás:** a `MatchDetailSheet` tartalma átkerült a közös
      `MatchDetailPane`-be; a sheet és a beágyazott panel is ezt rajzolja.
      Így a betöltés, a hibaállapot, a szekciók és a kapcsolódó lapok
      (szerkesztés, láncolt meccs, csapat, verseny, játékos) egy helyen vannak.
      AX-azonosítók (`match.detail`, `match.detail.sections`, …) megmaradtak.
- [x] **Térkihasználás:** a panelek számára a tartalom szélessége nem az
      860 pt-es sheet-korlát (a panel `contentMaxWidth: nil`), így a részlet
      kitölti a ~1200 pt-es jobb oldalt. A sheet változatlan maradt.
- [x] **Kijelölés nélkül:** ideiglenes, egyértelmű üres állapot
      (`home.detail.empty`): „Válassz meccset…". A későbbi tartalom egy
      helyen, a `MatchDetailPanel.emptySelection` részben cserélhető.
- [x] **Mérés — valódi macOS ellenőrzés:** az app újratelepítve, újraindítva.
      Üres panel: `/tmp/fb-panel-empty.png`; kattintás a Leeds–Coventry
      kártyára → teljes részlet a panelben (`match.detail.section.*` AX-elemek
      jelen vannak): `/tmp/fb-panel-detail2.png`; másik meccsre kattintva
      azonnal vált (Manchester United–Brentford): `/tmp/fb-panel-second.png`;
      „Bezárás" → üres állapot: `/tmp/fb-panel-closed2.png`; széles tartalom:
      `/tmp/fb-panel-wide2.png`.
- [x] **Kapuk:** app build 0, app unit **TEST SUCCEEDED**; a teljes 15 perces
      XCUITest-harness **nem futott** (felhasználói döntés). Branch
      `feat/home-detail-sidepanel` pusholva, preview `c0fd3f2`-re merge-elve
      és pusholva.

### Visszaállás (S220)

- `git revert` a `feat/home-detail-sidepanel` commitjára, illetve a preview
  merge-jére; a kijelölés és az üres állapot kódja külön is visszaállítható.
  Adatot a szelet nem ír.

## S221–S227 — Részletes pre-match terv (dokumentáció, kód nélkül)

- [x] A felhasználó kérésére **először terv készült**, kód nem változott:
      `docs/superpowers/specs/2026-11-28-meccs-elonezet-melyseg-design.md` és
      `docs/superpowers/plans/2026-11-28-meccs-elonezet-melyseg.md`.
      A fejléc, a szűrők, a bal lista és a 25/75 arány változatlan marad.
- [x] **Adatfelmérés (read-only, konkrét számokkal):** a research/DB alapján
      `preview_hu` **88/27 035**, sérülések **2 881/27 035**, `season_stats`
      24 048/27 035 — de `average_rating` csak **22**, `possession_pct` **22**,
      `assists` **0**, `clean_sheets` **149** sor; `rank_label`/`goals_per_game`
      ~1 040/1 914 oldalon teljes. H2H gólok + `match_id` rendelkezésre áll,
      `fact.match_stats` 21 473/55 041 meccsre tartalmaz szöglet/lap/xG-t —
      ezért a H2H-összesítés számolható, de `coverage` jelzéssel.
- [x] **Kifejezett hiányok rögzítve:** nincs Sofascore-adapter/oszlop és
      megbízható szezonális góllövőlista; a „kezdhet-e" csak forrás szerinti
      szerep (kezdő/kispad/sérült/ismeretlen), nem megerősített kezdő.
      Ezeket a terv **nem ígéri**, nem tölti ki nullával vagy becsléssel.
- [x] A terv 7 szeletre bont (S221 adatszerződés → S227 integráció), minden
      szelet külön branch + commit + magyar AX/képi ellenőrzés; teljes
      XCUITest-harness továbbra sem része a kapunak.
- [x] Magyar szöveg ellenőrizve: CJK/replacement karakter **0** a két új
      dokumentumban.

## S221 — Adatszerződés a pre-match panelhez (jóváhagyva)

- [x] **Döntés:** a felhasználó az S221-gyel indított, UI még nem változott.
- [x] **Rust/storage:** `HeadToHeadEntry` 8 opcionális mutatóval bővült
      (szöglet, sárga/piros lap, xG) a `fact.match_stats` legfrissebb sorából;
      új `H2HSummary` (matches, with_stats, total_goals, btts_pct, over25_pct,
      corners_avg, cards_avg) a meglévő H2H-listából számolva — ott `null`, ahol
      nincs alapadat. `NextMatchEntry` `home_logo`/`away_logo` mezőkkel bővült.
      A régi mezők változatlanok; a kontrakt-fixture 70 → 71 kulcs.
- [x] **Swift/Core:** `MatchDetail.h2hSummary`, `HeadToHeadEntry` új mezői,
      `NextMatchEntry` logói, `InsightSeasonStat` 8 korábban dekódolatlan mező
      (clean_sheets, assists, possession_pct, average_rating, points,
      goal_difference…). Mind opcionális, régi payload-ek dekódolhatók maradnak.
- [x] **Tesztek:** Rust workspace **0 failed**, clippy 0, fmt 0; új egységtesztek
      a H2H-számolásra (BTTS 33,3%, over 33,3%, szögletátlag 10,0, lapátlag 3,0)
      és a hiány-esetre (`with_stats=0` → minden átlag `null`). Core **167/167**,
      app unit **TEST SUCCEEDED**. Teljes XCUITest-harness nem futott.
- [x] **Élő ellenőrzés:** daemon újraépítve/telepítve, `/v1/health` OK;
      Leeds–Coventry meccsen `/v1/match` 71 kulcs, `h2h_summary`:
      **5 meccs, 5 stattal, 13 gól, BTTS 60%, over2.5 60%, szögletátlag 9,8,
      lapátlag 4,8**; az első H2H-sor 3–8 szöglettel és 2–1 sárga lappal;
      a következő meccs mindkét logóval. Az adatot a szelet nem írta.
- [x] Branch `feat/match-preview-contract` @ `5dfa456` pusholva, preview
      `ba98a83`-re merge-elve. Az app binárisa nem lett cserélve (nincs UI-változás).

### Visszaállás (S221)

- `git revert 5dfa456`; a DTO-mezők opcionálisak, a régi fixture és a régi app
      továbbra is működik. Adatot a szelet nem írt.

## Következő döntési pont

- A felhasználónak jóvá kell hagyni az S221–S227 tervet, illetve döntenie kell
  arról, hogy a ritka mezők (preview, sérülés, rating) hiánya esetén a
  „nincs adat" üzenet elfogadható-e, vagy új forrás kell (Sofascore **nem**).
- Mi jelenjen meg a jobb panelben, ha nincs kijelölt meccs (napi összefoglaló,
  kedvencek, valami más)? A felhasználó ezt később dönti el.
- Nyitva marad: 2876 függő review, a `daily-check` napközni failed-job
  ellenőrzésének kiterjesztése, predikció shadowban, S9 AI-gomb. VoiceOver skip.

# Checkpoint — 2026-11-28

## Induló állapot

- A napi stabil bázis a `feat/ops-triage-console` ágon lévő
  `79273b62ce5f949cc18daf919d55d9cf11729ca1` commit volt.
- A felhasználó az Üzemeltetés oldal triage-first újragondolását és az O0–O9
  biztonsági sorrendjét jóváhagyta. O0 már a bázisban van; a mai szelet O1:
  worker singleton, lease fencing és atomi kvóta.
- Izolált worktree:
  `/Users/susleczandras/Documents/Code/football-app-v2-ops-o1-worker-fencing`,
  branch `feat/ops-o1-worker-fencing`.
- A `football_v2_dev` adatbázis és a futó daemon read-only maradtak. Nem futott
  dev migráció, launchd-telepítés, daemon-újraindítás vagy éles forrásbetöltés.
  A tesztmunkát kizárólag a `football_v2_test` adatbázis érintette.

## O1 — Worker singleton, lease fencing és atomi kvóta

### Végrehajtott változások

- [x] `0033_worker_fencing.sql`: additív, tranzakciós migráció; `lease_token`,
      partial unique index, token/státusz constraint és `reserved` ledger outcome.
- [x] Domain: `JobLease`, `LeasedJob`, `FetchOutcome::Reserved`.
- [x] Storage: fenced claim/heartbeat/requeue/complete/coverage API-k; a régi
      tokentelen completion/requeue/coverage API-k eltávolultak.
- [x] Atomikus reservation: policy-sorzár, saját aktív lease ellenőrzése, napi
      attempt count, utolsó attempt, quota/min-delay gate és `reserved` ledger
      ugyanabban a tranzakcióban.
- [x] Breaker: sorzáras állapotátmenetek, egyetlen half-open probe, veszteségmentes
      failure-count és felhasználatlan probe felszabadítása.
- [x] Worker: poolon kívüli PostgreSQL session singleton lock, heartbeat loop,
      fenced tick, fenced coverage/completion/requeue és közös daemon/CLI kör.
- [x] A `footballctl worker tick` most ugyanazt a singleton `run_cycle` belépést
      használja, mint a daemon; nincs közvetlen tick bypass.
- [x] A half-open probe kvóta-, delay-, lease- és reservation hibaágakon visszaadása,
      hogy a blokk nem fogyassza el a következő tick próbáját.

### Commitlánc

- `a1fce12` — `docs(O1): worker singleton, fencing és kvóta terv`
- `d8a9e8b` — `feat(O1): lease token és fenced job véglegesítés`
- `8c4ecbd` — `feat(O1): atomi fetch reservation és fail-closed kvóta`
- `c28188d` — `fix(O1): zárolt breaker-átmenetek és egyetlen probe`
- `c15d616` — `feat(O1): singleton worker kör, heartbeat és fenced tick`

Mind az öt commit elérhető az `origin/feat/ops-o1-worker-fencing` ágon.

### Érintett fájlok

- `db/migrations/0033_worker_fencing.sql`
- `docs/superpowers/plans/2026-11-28-uzemeltetes-o1.md`
- `rust/bins/footballctl/src/main.rs`
- `rust/crates/domain/src/policy.rs`
- `rust/crates/storage/src/repositories/worker.rs`
- `rust/crates/storage/tests/worker_repos.rs`
- `rust/crates/storage/tests/worker_schema.rs`
- `rust/crates/worker/src/breaker.rs`
- `rust/crates/worker/src/coverage.rs`
- `rust/crates/worker/src/lease.rs`
- `rust/crates/worker/src/lib.rs`
- `rust/crates/worker/src/quota.rs`
- `rust/crates/worker/src/runner.rs`
- `rust/crates/worker/src/scheduler.rs`
- `rust/crates/worker/src/tick.rs`
- `rust/crates/worker/tests/quota_breaker.rs`
- `rust/crates/worker/tests/scheduler.rs`
- `rust/crates/worker/tests/tick_e2e.rs`
- `rust/crates/worker/tests/worker_loop.rs`

### Piros regressziós bizonyítékok

- [x] Singleton/heartbeat teszt első futása exit `101`: a még privát `run_cycle`
      és a `lease` modul/API hiányzott.
- [x] Párhuzamos half-open probe teszt valódi piros volt: 12 párhuzamos `allow`
      közül 12 probe engedélyezett, várt 1; `0 passed / 1 failed`.
- [x] Párhuzamos breaker failure-count teszt valódi piros volt: 10 párhuzamos
      `on_failure` után `failure_count=1`, várt 10; `0 passed / 1 failed`.
- [x] Kvótablokk utáni half-open E2E teszt valódi piros volt: a breaker `half_open`
      maradt, várt `open`; `0 passed / 1 failed`.
- [x] A javítások után a célzott tesztek zöldek lettek, és a teljes worker-suite
      **73 passed / 0 failed / 0 ignored**.

### Valódi párhuzam és race-fedezet

- [x] Napi budget: valódi `tokio::sync::Barrier` + PostgreSQL policy-sorzár;
      a párhuzamos reservation-ök nem lépték túl a napi kvótát.
- [x] Min-delay: valódi Barrier + zárolt policy tranzakció; a `reserved` sor crash
      után is fogyasztja a kvótát és a min-delay óráját.
- [x] Half-open breaker: valódi Barrier; a javítás után 12 közül pontosan 1 probe
      engedélyezett.
- [x] Failure-count: valódi Barrier; 10 párhuzamos hiba után pontosan 10 számolódott.
- [x] Singleton: külön, poolon kívüli kapcsolat tartja a production lock nevét;
      a zárolt kör nem generál és nem dolgoz, feloldás után a kör fut.
- [x] Heartbeat: valós PostgreSQL lease renew és elvesztett ownership jelzés.

### Teljes kapu (friss, `c15d616` felett)

- [x] `./scripts/db-reset.sh` → exit `0`; 33 migráció alkalmazva.
- [x] `./scripts/check-foundation.sh` → exit `0`.
- [x] `cargo test --workspace -- --test-threads=1` → **965 passed / 0 failed /
      0 ignored**, 168 tesztcsomag-eredet; a foundation és workspace ismétlése
      szerint ez a teljes napló összesítése.
- [x] `cargo clippy --workspace --all-targets -- -D warnings` → exit `0`.
- [x] `cargo fmt --all --check` → exit `0`.
- [x] `cargo build -p footballd -p footballctl --features obscura` → exit `0`.
- [x] `git diff --check` → exit `0`.
- [x] A teljes kapu kimenetében `FAILED=0`, `panic:=0`, `error:=0`, `warning:=0`.

### Teszt-adatbázis invariánsok (read-only ellenőrzés)

- [x] `_sqlx_migrations`: version `33`, description `worker fencing`, success `t`.
- [x] `ops.job.lease_token`: `uuid` oszlop létezik.
- [x] `idx_job_lease_token`: unique partial index, `WHERE lease_token IS NOT NULL`.
- [x] `fetch_ledger_outcome_check`: `reserved` érték engedélyezett.
- [x] Fennmaradó `leased` job: `0`.
- [x] Token nélküli `leased` job: `0`.
- [x] `reserved` ledger sor: `0`; aktuális lease nélküli `reserved` sor: `0`.

### Magyar szöveg és repo-tisztaság

- [x] A bázis `79273b6` és HEAD közötti 19 O1-fájl CJK/kelet-ázsiai és
      `U+FFFD` szkennelése: **0 találat**.
- [x] A stagingot csak a fenti O1-fájlok alkották; titok, `.env`, nyers adat,
      dump vagy generált fájl nem került be.
- [x] A fő checkout idegen untracked `scripts/archive/2026-11/corrections-2026-11-27.sql` fájlját
      nem olvastuk, nem futtattuk, nem módosítottuk és nem töröltük.

### Független review

- [ ] A nem író `general-purpose` ellenőr verdiktja és finding-jei.

### Nem ellenőrzött / fennmaradó kockázatok

- [ ] A `football_v2_dev` 0033 migrációja és a futó daemon új binárisra állítása
      külön, explicit döntés; ezért O1 éles üzemeltetési viselkedése nem próbáltuk ki.
- [ ] A tényleges forrásvédelmi hálózati kérések, robots cache és éles kvótatekintés
      nem változott; a teszt DB és fixture/wiremock források bizonyítják a logikát.
- [ ] A branch záró FF merge akkor hajtható végre, ha a célág az O1 branch őse;
      az aktuális helyi `feat/ops-triage-console` külön commitje miatt ez még nem
      vizsgált véglegesen.

### Visszaállítás

- A kódszeletek fordított sorrendben visszavonhatók:
  `git revert c15d616`, majd `c28188d`, `8c4ecbd`, `d8a9e8b`.
- A `0033_worker_fencing.sql` séma a kód visszaállítása után használatlanul
  maradhat; nem töröl adatot, ezért nem szükséges lecsökkenteni vagy eldobálni.
- A teszt DB a `scripts/db-reset.sh`-vel visszaállítható. A dev DB-t és a futó
  daemont a visszaállítás nem érinti.

## Következő döntési pont

- O1 független review zárása, esetleges Critical/Important javítás és ismételt kapu.
- Utána O2: tranzakcionális audit, actor, idempotencia és Read/Ops history
  szétválasztás; a dev DB és daemon átállítása továbbra is külön engedély.
