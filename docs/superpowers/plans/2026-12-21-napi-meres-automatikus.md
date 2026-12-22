# Terv: napi automatikus predikció-mérés (worker)

Dátum: 2026-12-21. Állapot: **javaslat, jóváhagyás előtt** — kód nem változott.

Cél: a `prediction-measure` (8 piac) naponta egyszer, magától lefusson a
legfrissebb modelverzióra, a meglévő worker ciklusban, új launchd-agent
nélkül. A launchd érintése (telepítés, azaz a daemon újraindítása) külön
döntés marad.

## Kiinduló tények (2026-12-21)

- A mérés kódja a CLI-binben él: `rust/bins/footballctl/src/prediction_measure.rs`.
  A daemon ezt nem tudja hívni.
- A worker ciklus (`football_worker::runner::run_cycle`) egy PostgreSQL
  advisory lockkal (`football-app-v2:worker-cycle:v1`) fut, 60 s-es
  intervallumban. Egy kör = policy-k → job-generálás → tick.
- A `ops.job` sorok forrás-központúak (source_slug, lease, kvóta, robots,
  coverage-slot, publish gate). A mérés nem fetch, nem tartozik egyik
  forráshoz sem.
- Az írás idempotens: `analytics.measurement` egyedi kulcsa
  `(model_version, date_from, date_to, market)`, az `upsert_measurement`
  felülír.
- Mérési idő (30 nap, 8 piac, száraz futás, 2026-12-21):
  `real 10.85 s`, ebből CPU 1 s. A maradék a DB-lekérdezés.
- A `.env` a telepítés pillanatában a `~/Library/Application Support/
  FootballAppV2/agent/env` fájlba másolódik; új változó csak újratelepítéskor
  jut el a daemonhoz.
- A daemon `WORKER_ENABLED=true` értékkel fut (`run.sh` írja be).

## Döntések

### D1 — A mérés logika önálló lib crate-be kerül

Új crate: `rust/crates/measure` (`football-measure`). Tartalma a mostani
`prediction_measure.rs` logikája, de:

- `run(pool, from, to, model_version, apply) -> Result<MeasureReport>`,
  ahol a `MeasureReport` piaconként tartalmazza a számokat (`market`,
  `sample_size`, `brier`, `brier_baseline`, `brier_market`, `log_loss`,
  `top1_hits`, `inputs_hash`, `excluded`);
- nem `println!`, hanem visszaadott adat + `tracing` (a CLI nyomtat, a
  worker naplóz);
- a CLI (`prediction_measure.rs`) csak hívja: a kimenet és a `--apply`
  viselkedése szó szerint marad.

Miért: a bin-kódot a daemon nem tudja meghívni. Az új crate elkerüli azt,
hogy a `storage` a `prediction`-re hivatkozzon (a függőség iránya marad:
measure → storage + prediction).

### D2 — Nem lesz új `ops.job` típus

A mérés a worker ciklusában, a tick **után**, `run_cycle_unlocked`-ban fut
(a ciklus-lock alatt, tehát két folyamat nem futtatja kétszer).
Szempontok: az `ops.job` minden sora forráshoz, lease-hez és kvótához kötött;
egy forrás nélküli job-hoz a scheduler, a tick és a coverage-tábla is
módosulna. A nyereség nulla, a kockázat nem.

A futás a saját, kb. 11 másodperces ideje miatt legfeljebb egy 60 s-es
ticket tol el; ez ritka (napi egyszer) és a lock miatt kiszámítható.
Ha a mérés idővel > 30 s lesz, külön tokio taskra és saját advisory lockra
(`football-app-v2:prediction-measure:v1`) váltunk. Ezt most nem tesszük meg.

### D3 — Mikor fut: naponta egyszer, 08:30 (Europe/Budapest) után

- Az ablak és a dátum a magyar helyi idő szerint számolódik
  (`Europe/Budapest`, ugyanaz, mint a `tick.rs` `PUBLISH_TIMEZONE`-ja).
- A "már futott ma" állapotot **nem** memória, hanem a DB tartja: ha az
  `analytics.measurement`-ben van sor a mai ablakra és a legfrissebb
  `created_at` 20 óránál fiatalabb, a kör kihagyja. Így a daemon újraindítása
  nem futtat kétszer, és a sikertelen futás a következő tickben újrapróbál
  (mert nem keletkezett sor).
- 08:30 helyi: a research catch-up kb. 07:38-kor frissül (lásd `tick.rs`
  `RESEARCH_CATCHUP_DELAY_MINUTES`), a reggeli eredmények addigra beérnek.

### D4 — Milyen ablak: gördülő 30 nap

`from = mai helyi dátum − 29 nap`, `to = mai helyi dátum`.

Miért nem 4 nap (a jelenlegi kézi ablak): 30 napból a score stabilabb, és a
bootstrap CI szűkebb. A gördülő ablakból piaconként naponként egy új sor
keletkezik (napi 8 sor, évi kb. 2900) — ez a `analytics.measurement`
történetét is adja.

Ára: a `/v1/model/markets` és a kalibráció a legfrissebb 30 napos ablakot
mutatja, nem a teljes előzményt. Az ablak az első hónapban ugyanazt adja,
mint a mai kézi mérés (mert csak 12-18 óta van predikció: a 30 napos
lekérdezés 672 meccset adott, ugyanazt, mint a 4 napos).

Alternatíva, amit elvetünk: fix kezdőpont (minden nap ugyanaz a sor
frissül). Előnye az egyetlen sor; hátránya, hogy a szám csendben változik a
növekvő mintával, és nincs időbeli összehasonlítás.

### D5 — Modellverzió: automatikusan a legfrissebb

Ugyanaz a szabály, mint az API `latest_model_version`-jében:
`SELECT model_version FROM analytics.prediction ORDER BY as_of DESC LIMIT 1`.
Így a mérés és a UI mindig ugyanazt a verziót látja. Ha nincs predikció, a
kör naplóz és kilép. Kézi felülírás: `MEASURE_MODEL_VERSION` (üres = auto).

### D6 — Beállítások env-ből, alapértékkel

| Változó | Alap | Mit tesz |
|---|---|---|
| `MEASURE_ENABLED` | `true` | `false` = a worker nem méri |
| `MEASURE_AT` | `08:30` | helyi `HH:MM`, ez előtt nincs futás |
| `MEASURE_WINDOW_DAYS` | `30` | az ablak hossza napban |
| `MEASURE_MODEL_VERSION` | üres | nem üres: ezt méri a legfrissebb helyett |

Az alapértékek a kódban élnek, ezért működik plugin nélkül is. A `.env`-be
írt felülírás csak újratelepítés után jut el a daemonhoz (D9).

### D7 — Naplózás és láthatóság

- Sikeres futás: `tracing::info!(from, to, model_version, elapsed_ms,
  markets = report.len(), "napi predikció-mérés kész")`, piaconként egy
  `debug` sor a mintával és a Brierrel.
- Hiba: `tracing::warn!`, a ciklus folytatódik, a következő tick újrapróbál
  (legfeljebb 1 óránként, hogy egy tartós hiba ne pörögjön 60 s-onként:
  memóriabeli `LAST_MEASURE_FAILURE` időbélyeg a `tick.rs` dedupe-sweep
  mintájára).
- Nincs új tábla, nincs új végpont. A `GET /v1/model/markets` és a
  `/v1/model/overview` a legfrissebb sort mutatja, ahogy most.

### D8 — Tesztek

- `football-measure`: az ablak-számítás (`window(now, days)`) és a jelentés
  szerkezetének egységtesztje.
- `football-worker` integrációs teszt:
  - `MEASURE_AT` előtt nincs futás;
  - utána pontosan egyszer ír, 8 piacra;
  - második tick ugyanabban az ablakban nem ír újra;
  - egy sikertelen futás után a következő tick újrapróbál.
- Visszafejtési egyenértékűség: a refaktor után a CLI száraz futása
  ugyanazt a 8 `inputs_hash`-t adja, mint a refaktor előtt (rögzített
  referencia a mai kimenetből).

### D9 — A launchd érintése: külön döntés

A kód változása önmagában nem telepít. Az élesítés két lépés:

```bash
cd rust && cargo build -p footballd --features obscura
cd .. && ./scripts/install-footballd-agent.sh
```

Ez a meglévő `hu.bandi86.football.v2` agentet **újraindítja** (bootout +
bootstrap), új plist nem keletkezik, és átdobja a `.env`-et. Külön
döntés, mert rövid kiesést okoz (futó fetch-jobok lease-ei elengedődnek).
Amit ma már tudunk: a daemon 14:44 óta a legutóbbi buildet futtatja, tehát az
E4-es végpontok élesítése is ezzel a döntéssel együtt történik meg.

Visszavonás: `MEASURE_ENABLED=false` a `.env`-ben + újratelepítés; a kód
nem kell visszaálljon. A már beírt mérési sorok ártalmatlanok (a kézi
mérés felülírja őket).

## Lépések

| # | Lépés | Kész jele |
|---|---|---|
| M1 | **Kész 2026-12-21.** `rust/crates/measure` crate kiemelése; a CLI átáll | `cargo test -p football-measure` → 3 passed; a teljes CLI kimenet bájtra azonos, a 8 hash ugyanaz |
| M2 | **Kész 2026-12-21.** `MeasureReport` + `tracing`; `println!` a CLI-ben marad | `cargo test -p football-measure` → 3 passed; `RUST_LOG=info` mellett 2 `info`, `RUST_LOG=debug` mellett 8 piac-sor; `RUST_LOG` nélkül a stdout bájtra azonos, a 8 hash ugyanaz |
| M3 | **Kész 2026-12-21.** Worker: `run_cycle_unlocked` hívja a mérést (D3–D6) | `cargo test -p football-worker --test measurement_schedule` → 7 passed; a CLI kimenet bájtra azonos, 8/8 hash |
| M4 | **Kész 2026-12-21.** Naplózás, hiba-throttle (D7) | `FailureThrottle` tiszta állapot, 60 perces várakozás; 9 teszt zöld |
| M5 | **Kész 2026-12-21.** Ellenőrzés: `cargo test -p football-measure -p football-worker`, `cargo test -p football-api --test model_diagnostics -- --test-threads=1`, `cargo fmt --all -- --check`, `cargo clippy --workspace --all-targets -- -D warnings`, teszt-DB ürítés (`db-reset.sh`, `db-check.sh`), dokumentum frissítés (`docs/operations/predikcio-meres.md`) | mind zöld; teszt-DB 0 sor; a doki „Automatikus napi futás” és `MEASURE_*` szakasszal bővült. Megjegyzés: a DB-s worker-tesztek csak `--test-threads=1` mellett futnak le, párhuzamosan megakadnak |
| M6 | **Kész 2026-12-22** (külön jóváhagyással): build + `install-footballd-agent.sh`. Első automatikus mérés 10:31:52 helyi: `napi predikció-mérés kész … date_from=2026-11-23 date_to=2026-12-22 markets=8 empty=0 elapsed_ms=12612`; 8 új sor; a következő tickek nem ismételték | a naplóban 1 mérési sor, 8 új `analytics.measurement` sor, `/v1/model/markets` az új ablakkal |

## Kockázatok

- **A tick lassulása** (D2): kb. 11 s naponta egyszer. Ha a minta nő, a
  bootstrap és a lekérdezés is lassul; a mérés idejét a log rögzíti, 30 s
  felett átállunk külön taskra.
- **A gördülő ablak miatt változik a kijelzett szám** (D4): ez szándékos, de
  a checkpointban rögzített értékek elavulnak. A doki ezt már kimondja a
  `predikcio-meres.md` „Ismert korlátok” szakaszában.
- **A `.env` másolat**: az agent a telepítéskori másolatot használja, ezért
  az env-felülírás nem hat azonnal.
- **Kettős írás**: a ciklus-lock miatt nincs; a kézi `--apply` bármikor
  felülírhatja ugyanazt a kulcsot.

## Nem része ennek a szeletnek

- `analytics.measurement` lejárat/retention.
- Új API-végpont vagy UI-módosítás.
- Automatikus riasztás gyenge eredményre.
- Új launchd-agent vagy más ütemező.
