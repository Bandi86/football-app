# 2026-12-23 — Kitti Labor: backtest-motor (első szelet)

Branch: `feat/kitti-labor-backtest` (a `feat/forebet-research-integracio` `0cf0e82`-ről).
Döntés: a core Kitti Bot változatlan; mellé **külön Kitti Labor** kerül, ahol a
cél nem a profit, hanem a mérés (sok láb, minden piac, magas odds, több
stratégia-kar). Első szelet: olvasó backtest-motor a 3 régi piacra.

## Induló állapot

- `git status`: tiszta branch `feat/forebet-research-integracio` (ahead 2),
  egy nem követett SQL a `scripts/archive/2026-12/` alatt.
- Mérve (dev DB): a `dixon-coles-eb-v2-temp-opp-rho` 1x2/ou/btts predikció
  2026-12-18 – 12-22 (770 meccs); a `dixon-coles-eb-v1` 2026-11-27 – 12-13
  (4 674 meccs); kickoff előtti `match_odds` megfigyelés 2026-11-20 óta fed.
- A modell minden mért piacon a piac alatt van (2026-12-15/21 mérések), ezért
  a core bot `no_bet` — kevés adat keletkezik; ezért kell a külön labor.

## Mi készült (szelet)

- [x] `docs/superpowers/plans/2026-12-23-kitti-labor-backtest.md` — terv.
- [x] `rust/crates/kittybot/src/lab.rs` — tiszta mag: 14 kar (all-flat,
  edge>=0.03/0.05/0.08/0.10, best-edge-per-match, best-prob-per-match,
  high-odds>=3.5/5.0, high-odds>=3.5 & edge>=0.03, favorites<2.0,
  odds-2.0-3.5, longshots>=4.0, draw-hunt), lapos tét, 90 perces elszámolás,
  push/ismeretlen kizárva, ROI + 95% CI (normál közelítés), 8 egységteszt.
- [x] `rust/crates/kittybot/src/lab_repository.rs` — olvasó adatbetöltés:
  `prediction_market_samples` + `observation_market_samples` + devig
  (`market::fair_probabilities`), `latest_model_version`, `run_backtest`.
  Semmit nem ír, a `kitti_bot.*` táblákat nem érinti.
- [x] `footballctl kitty-bot lab --from --to [--model-version] [--markets]` —
  táblázatos riport.
- [x] `rust/crates/kittybot/tests/lab_backtest.rs` — seedelt lezárt meccs,
  1x2 predikció, kickoff előtti `match_odds`, várt kar-eredmények; a teszt
  végén kiüríti a seed-táblákat (test-DB 0 sor).

## Mért eredmények (élő, olvasó futás a dev DB-n)

### `dixon-coles-eb-v2-temp-opp-rho`, 2026-12-18 – 12-22 (1637 jelölt, 328 meccs)

| kar | tét | találat% | ROI | CI95 | átl.odds |
|---|---:|---:|---:|---|---:|
| all-flat | 1637 | 42.0% | -13.4% | [-19.0%, -7.8%] | 2.67 |
| edge>=0.10 | 209 | 21.5% | -27.1% | [-47.9%, -6.4%] | 5.41 |
| best-prob-per-match | 328 | 53.7% | -8.6% | [-18.9%, +1.8%] | 1.90 |
| high-odds>=3.5 | 284 | 16.5% | -28.3% | [-47.5%, -9.0%] | 5.54 |
| high-odds>=5.0 | 93 | 6.5% | -59.2% | [-91.3%, -27.0%] | 8.56 |
| favorites<2.0 | 736 | 59.0% | -5.8% | [-11.6%, 0.0%] | 1.63 |
| draw-hunt | 261 | 21.8% | -20.4% | [-39.4%, -1.4%] | 3.90 |

### `dixon-coles-eb-v1`, 2026-11-27 – 12-13 (9922 jelölt, 1805 meccs)

| kar | tét | találat% | ROI | CI95 | átl.odds |
|---|---:|---:|---:|---|---:|
| all-flat | 9922 | 41.4% | -10.7% | [-13.1%, -8.2%] | 2.68 |
| edge>=0.10 | 1430 | 25.4% | -9.5% | [-19.3%, +0.3%] | 4.77 |
| best-prob-per-match | 1805 | 53.1% | -3.5% | [-8.7%, +1.6%] | 2.03 |
| high-odds>=3.5 | 1960 | 19.0% | -13.8% | [-22.4%, -5.3%] | 5.17 |
| high-odds>=5.0 | 627 | 11.3% | -20.5% | [-39.2%, -1.8%] | 7.65 |
| favorites<2.0 | 4368 | 57.1% | -8.1% | [-10.5%, -5.7%] | 1.65 |
| draw-hunt | 1702 | 25.5% | -8.7% | [-16.4%, -1.1%] | 3.90 |

**Következtetés:** minden kar negatív ROI-jú; az `all-flat` a ház-margin
(~-11…-13%), ami a motor helyes kalibrációját jelzi. A magas odds vadászat
kifejezetten rossz (-28% a friss ablakban, -59% 5.00 felett). A legjobb
edge-sávok sem nyernek a piac ellen; a `best-prob-per-match` és az
`edge>=0.10` (v1) CI-je tartalmazza a nullát, tehát nem bizonyított edge.
A labor ettől még nem haszontalan: most már van eszköz, amivel stratégiát
lehet mérni, és a core bot ezt nem érinti.

## Futtatott ellenőrzések

- [x] `cargo fmt --all --check` → exit 0.
- [x] `cargo clippy -p football-kittybot -p footballctl --all-targets -- -D warnings` → exit 0.
- [x] `cargo test -p football-kittybot -- --test-threads=1` → **31 passed, 0 failed**
  (29 unit + 1 `lab_backtest` + 1 `settle_lessons`), exit 0.
- [x] `./scripts/db-check.sh` → dev OK (68 tábla, 7 szabály), test OK (0 üzleti sor, 0 worker sor), exit 0.
- [x] Élő olvasó futás: `footballctl kitty-bot lab` a fenti két ablakra, exit 0.

## Nem ellenőrzött / nyitott

- `cargo test --workspace` teljes futás nem készült (a változás csak a kittybot
  cratet és a CLI-t érinti; a két érintett crate tesztje zöld).
- Swift kliens és daemon nem változott, nem lett újratelepítve (a parancs CLI-oldali).
- Napi labor-futtatás, `kitti_lab.*` táblák, a 4 új piac (dc, dnb, odd_even,
  clean sheet) bekötése és a core portfóliótól való teljes szétválasztás külön szelet.
- A minta a legfrissebb modellnél rövid (5 nap); a v1 ablak hosszabb, de régi modell.

## Visszaállítás

Csak új fájlok + egy CLI-variant; `git revert` a szelet commitjára. Adatbázis
nem változott, a `kitti_bot.*` táblák és a core portfólió érintetlenek.

## Kiegészítés (délután) — a 4 új piac bekötése és mérése

- [x] Az alapértelmezett piaclista: `1x2,ou,btts,dc,dnb,home_clean_sheet,
  away_clean_sheet` (az `odd_even` a felhasználó kérésére egyelőre kimarad).
- [x] `ArmRule::Market(market)` + 4 piac-kar (`market-dc`, `market-dnb`,
  `market-home-clean-sheet`, `market-away-clean-sheet`).
- [x] Új integrációs teszt (`lab_backtest_binds_dc_and_dnb_markets`): dc a
  Tippmix `double_chance` aliasával és dnb; a `market-dc` 3 láb / 2.70 payout,
  a `market-dnb` 2 láb / 1.80 payout; az `odd_even` kar nincs.
- [x] `cargo fmt --all --check` exit 0; `cargo clippy -p football-kittybot -p
  footballctl --all-targets -- -D warnings` exit 0; `cargo test -p
  football-kittybot -- --test-threads=1` → 33 passed, 0 failed (első kör);
  `./scripts/db-check.sh` exit 0.

### Mért eredmény — mind a 8 piac, 2026-12-18 – 12-22 (v2 modell)

2 681 jelölt, 328 meccs. A régi karok a teljes 8-piacos poolon; az új piac-karok:

| kar | tét | találat% | ROI | CI95 | átl.odds |
|---|---:|---:|---:|---|---:|
| all-flat (8 piac) | 2681 | 48.3% | -15.8% | [-19.7%, -11.9%] | 2.31 |
| best-prob-per-match | 328 | 74.1% | +1.5% | [-6.8%, +9.8%] | 1.58 |
| market-dc | 642 | 66.7% | -14.6% | [-19.5%, -9.8%] | 1.36 |
| market-dnb | 134 | 33.6% | -45.1% | [-59.2%, -31.1%] | 2.14 |
| market-odd-even | 0 | - | - | - | - |
| market-home-clean-sheet | 134 | 50.0% | -23.6% | [-39.4%, -7.9%] | 2.35 |
| market-away-clean-sheet | 134 | 50.0% | -12.9% | [-33.1%, +7.4%] | 2.58 |
| high-odds>=3.5 | 362 | 15.2% | -33.3% | [-50.0%, -16.6%] | 5.35 |
| high-odds>=5.0 | 117 | 6.8% | -56.6% | [-86.1%, -27.2%] | 8.05 |

- Az `odd_even` piacra nincs árajánlat egyik forrásban sem (`stage.observation`
  payload: 0 találat a 12-18 – 12-22 ablakban) → a kar 0 láb; forrás kell, nem kód.
- A dc/dnb/clean sheet piacokra nincs mért kalibráció, a `calibrated_probability`
  ott azonosság (az edge tehát nyers modell-p − fair p).
- Továbbra is minden érdemi kar negatív; a `best-prob-per-match` +1,5%-a
  CI-je tartalmazza a nullát, nem bizonyított edge.

## Kiegészítés (este) — második futtatás és bugfixek

A laborfuttatás két hibát mutatott ki; mindkettő javítva, teszttel.

### Bugfix 1 — DNB döntetlen void (nem vesztes mindkét oldalon)

- A dnb döntetlen korábban `Some(false)` volt (mindkét kimenetel veszít),
  pedig a Draw No Bet döntetlennél visszaadja a tétet. Javítva:
  `prediction::market::settled` → `None` (void, kizárva a mintából);
  `kittybot::math` új `leg_is_void` + `settlement_legs` void lábként (1.00
  odds) számolja, a `settle_leg` void magyarázatot ad; az API dnb-kalibrációja
  kizárja a döntetleneket. Új tesztek: `market.rs` (dnb döntetlen None),
  `math.rs` (`dnb_draw_is_void_and_refunds_the_stake`), API
  (`dnb_calibration_excludes_draws`).
- Hatás a mérésre: `market-dnb` −45,1% → −18,5% (a 46 döntetlen meccs 92
  lába void, kimarad).

### Bugfix 2 — piaci minta-fedés (`observation_market_samples`)

- A lekérdezés a meccs **legfrissebb** megfigyelését vette, függetlenül a
  piac-tartalomtól; egy későbbi research 1x2 megfigyelés elrejtette a korábbi
  tipplap dnb/clean-sheet árat. Ablak-mérés: dnb 218 → 78, home clean sheet
  225 → 78, away clean sheet 220 → 78, dc 381 → 225 meccs.
- Javítva: a legkésőbbi olyan megfigyelés nyer, amelyik tartalmazza a kért
  piacot. Új storage-regressziós teszt
  (`later_observation_without_the_market_does_not_hide_an_earlier_price`).
- Hatás: a labor jelöltjei 2 681 → 4 139; a piac-karok fedése: dc 915 láb,
  dnb 238, home clean sheet 338, away clean sheet 334.

### Mért eredmény — 2. futtatás (7 piac, 2026-12-18 – 12-22, v2 modell)

4 139 jelölt, 328 meccs, 92 void (46 dnb döntetlen).

| kar | tét | találat% | ROI | CI95 | átl.odds |
|---|---:|---:|---:|---|---:|
| all-flat | 4047 | 49.7% | -14.0% | [-17.2%, -10.9%] | 2.27 |
| edge>=0.05 | 1001 | 35.2% | -21.1% | [-29.0%, -13.2%] | 3.32 |
| best-prob-per-match | 328 | 82.6% | +1.4% | [-5.0%, +7.7%] | 1.35 |
| high-odds>=3.5 | 554 | 15.3% | -33.8% | [-47.0%, -20.5%] | 5.12 |
| high-odds>=5.0 | 177 | 6.8% | -59.1% | [-81.7%, -36.4%] | 7.39 |
| draw-hunt | 328 | 24.1% | -12.2% | [-29.6%, +5.2%] | 3.90 |
| market-dc | 915 | 66.7% | -14.4% | [-18.5%, -10.3%] | 1.36 |
| market-dnb | 238 | 50.0% | -18.5% | [-29.9%, -7.0%] | 2.19 |
| market-home-clean-sheet | 338 | 50.0% | -18.6% | [-29.2%, -8.0%] | 2.30 |
| market-away-clean-sheet | 334 | 50.0% | -15.4% | [-27.5%, -3.2%] | 2.59 |

- Ellenőrzés: `cargo fmt --all --check` exit 0; `cargo clippy -p
  football-prediction -p football-storage -p football-kittybot -p football-api
  -p footballctl --all-targets -- -D warnings` exit 0; `cargo test -p
  football-prediction -p football-kittybot -- --test-threads=1` → 31 + 2 + 1
  passed; `cargo test -p football-storage --test analytics` → 5 passed;
  `cargo test -p football-api --test model_diagnostics` → 5 passed;
  `./scripts/db-reset.sh` + `./scripts/db-check.sh` → dev OK, test OK (0 sor),
  exit 0 (az API-teszt után a test-DB 13 sort hagyott, a reset törölte).
- Nem futtatott: teljes `cargo test --workspace`; a telepes daemon/API a régi
  binárist futtatja (a lab parancs CLI-oldali, a javított mérési SQL a
  következő daemon-telepítésig nem él).

## Következő döntési pont

1. Az eredmény alapján: engedjük-e napi labor-futtatásba a karokat (külön
   `kitti_lab.*` séma, lapos tét), és mely karok kapjanak nagyobb keretet?
2. Az `odd_even` piac szünetel (nincs ára); ha később lesz forrás, visszakerül.
3. A magas odds kar csökkentése/tiltása a laborban a mért -34…-59% ROI alapján,
   vagy maradjon referencia-mérceként?

## Este 2 — napi Kitti Labor futtatás (`kitti_lab.*`)

- [x] `db/migrations/0055_kitti_lab.sql`: `kitti_lab.run` + `kitti_lab.arm_result`
  (lapos tét kényszer: `stake_unit = 1`), külön séma, core `kitti_bot.*`
  érintetlen. Dev DB: `sqlx migrate run` → `Applied 55/migrate kitti lab`;
  test DB: `db-reset.sh` → 70 tábla.
- [x] `rust/crates/kittybot/src/lab_store.rs`: `run_daily` + `store_report`
  (tranzakció, naponkénti felülírás), `STAKE_UNIT = 1`;
  `lab::DEFAULT_LAB_MARKETS` (7 árazott piac).
- [x] `rust/crates/worker/src/lab.rs` + `runner.rs`: napi futás a worker
  ciklusban (helyi 09:00 után, `kitti_lab.run` mai sor az őr, gördülő 30 nap
  a tegnapi napig, 60 perces hiba-throttle, `LAB_*` env).
- [x] `footballctl kitty-bot lab ... --apply [--run-date]`.
- [x] `scripts/db-check.sh` (70 tábla, `kitti_lab` sorok az üzleti összegben),
  `scripts/db-reset.sh` (`DROP SCHEMA kitti_lab`), `test_support` truncate.
- [x] Tesztek: `tests/lab_backtest.rs` új
  `daily_lab_run_stores_arms_in_kitti_lab_and_leaves_core_portfolio_alone`
  (18 kar, `staked = bets`, 1 lábas CI NULL, `kitti_bot.*` 0 sor, napi
  felülírás); `worker/tests/lab_schedule.rs` 6 teszt.
- [x] Éles kézi próba (`--apply --run-date 2026-12-23`): 1 `run` sor,
  18 `arm_result` sor, 4139 minta, 328 meccs; core portfólió 134 → 134.
- [x] Ellenőrzés: fmt exit 0; clippy (`-p football-kittybot -p football-worker
  -p footballctl --all-targets -- -D warnings`) exit 0; `cargo test -p
  football-kittybot -- --test-threads=1` → 31 + 3 + 1 passed;
  `cargo test -p football-worker --test lab_schedule` → 6 passed;
  `db-reset.sh` + `db-check.sh` → dev 70 tábla, test 0 sor, exit 0.
- [x] Daemon újratelepítés (2026-12-23 10:39 helyi, külön felhasználói
  kérésre): `cargo build -p footballd --features obscura` (`Finished dev`,
  exit 0) + `./scripts/install-footballd-agent.sh` → `agent telepítve és
  elindítva: hu.bandi86.football.v2`, `state = running`, pid 41358. A kézi
  próba `2026-12-23` sora előtte törölve (saját teszt-sor), hogy az első
  automatikus futás lefusson.
- [x] Első automatikus futás: `2026-12-23T09:40:26Z INFO football_worker::lab:
  napi Kitti Labor kész run_date=2026-12-23 date_from=2026-11-23
  date_to=2026-12-22 model_version=dixon-coles-eb-v2-temp-opp-rho markets=7
  samples=4139 matches=328 arms=18 elapsed_ms=10941`. A következő tickek nem
  ismételték (naplóban 1 sor, 0 lab/tick hiba); DB: `kitti_lab.run` 1 sor,
  `kitti_lab.arm_result` 18 sor, minden kar `staked = bets` (lapos tét),
  core portfólió 134 → 134.


## Este 3 — Kitti Labor follow-up 1–7

- [x] 1. Több modellverzió: `0056_kitti_lab_scopes.sql` (`scope` oszlop,
  `(run_date, model_version, scope)` egyedi kulcs); `lab_repository::production_model_versions_in_window`
  (`-bt-` nélkül); `lab_store::run_daily_scopes`; worker verziólistás futás.
- [x] 2. Kar-döntési keret: `lab::arm_verdict` + `docs/decisions/2026-12-23-kitti-labor-kar-dontesi-keret.md`.
- [x] 3. Kalibráció (dc, dnb, clean sheet): mérés v2 12-18 – 12-22 (n=2409 /
  1214 / 1606 / 1606): a ≈ 1.02–1.04, b ≈ 0, Brier-nyereség < 0.0001 →
  azonosság; `math::is_new_measured_market` + teszt.
- [x] 4. `high-odds-3.5-5.0` kar (19 kar); a régi sávok megmaradnak.
- [x] 5. `footballctl kitty-bot lab-report --days N` (futáslista + legutóbbi
  `all` futás karjai verdikttel).
- [x] 6. Piac-szűrt futások (`scope = market:<piac>`).
- [x] 7. `odd_even`: nincs árforrás (dev DB payload piacnevek: 1x2, ou, dc,
  btts, other, double_chance, home_clean_sheet, away_clean_sheet, dnb,
  exact_score, total_goals_band, handicap, ht_1x2, ht_double_chance; 0 találat
  páros/páratlanra) — dokumentálva, nem kód.
- [x] Élő próba (CLI): v1 `all` futás 2026-12-23 (11 883 minta, 1815 meccs),
  v2 `all` futás újraszámolva 19 karral (4139 / 328); `lab-report --days 5`:
  v2-n 13 `nyugdíjazd`, 6 `figyeld`, 0 `tartsd`; v1-en 13 / 6 / 0.
- [ ] Nem történt meg: a daemon újratelepítése (a futó daemon a 10:39-i
  binárist futtatja; a több verziós, scope-os napi futás a következő
  telepítésig nem él élesben).


## Este 4 — 8. pont (napi összehasonlító riasztás) + daemon-élesítés

- [x] `lab::roi_regressions` (≥ 10 százalékpont romlás, ≥ 100 láb mindkét
  futásban) és `lab::brier_regressions` (≥ 0,02 növekedés, ≥ 100 minta);
  `lab_store::previous_all_run`, `latest_all_run_on_date`; worker
  `emit_alerts` a napi futás után (`warn`, hiba nem állítja meg a futást).
  Tesztek: 2 új egységteszt (35 lib teszt zöld).
- [x] Daemon újratelepítve 11:11 helyi (build + `install-footballd-agent.sh`,
  bináris hash egyezik: `7f01ebafaa30525b…`). Első futás 11:14:
  `napi Kitti Labor kész … versions=4 runs=32 arms=19 samples=18134
  elapsed_ms≈45000`; `kitti_lab.run` 32 sor (4 × 8 scope), `arm_result` 608
  sor, core portfólió 134 sor; a következő tickek nem ismételték; riasztás nem
  ment ki (nincs korábbi napi futás).
- [x] Ellenőrzés: fmt exit 0; clippy (`-p football-kittybot -p football-worker
  -p footballctl --all-targets -- -D warnings`) exit 0; `cargo test -p
  football-kittybot -- --test-threads=1` → 35 + 4 + 1 passed; `cargo test -p
  football-worker --test lab_schedule` → 6 passed; `db-reset.sh` +
  `db-check.sh` → dev 70 tábla, test 0 sor, exit 0.
- [ ] Nem ellenőrzött élesben: riasztás tényleges kiváltása (a mai futás az
  első baseline; holnaptól van összehasonlítás); a futás költsége kb. 45 s/tick
  naponta egyszer.


## Este 5 — az őr és a tárolás javítása (review 1. és 3. találat)

- [x] Napi őr: a nap csak akkor kész, ha minden várt verzióhoz és scope-hoz
  (`all` + 7 `market:*`) van sor (`worker::lab::day_complete`,
  `expected_scopes`, `version_complete`); a tick csak a hiányzó verziókat
  pótolja. Az idő-döntés (`plan`) tiszta marad; új `window()` segéd.
- [x] Tárolás: `lab_store::store_reports` egy verzió minden scope-ját EGY
  tranzakcióban írja (félkész verzió nem marad); `store_report` ennek
  egyelemű wrappere; `run_daily_scopes` ezt használja.
- [x] Teszt: `scoped_runs_cover_all...` a mai napra (`Utc::now`) ír és
  `recent_runs(3)`-at hív (dátum-független); új `day_is_complete_only_when_every_version_and_scope_is_present`
  a worker tesztekben (7 passed).
- [x] Ellenőrzés: fmt exit 0; clippy exit 0; `cargo test -p football-kittybot
  -- --test-threads=1` → 35 + 4 + 1 passed; `cargo test -p football-worker
  --test lab_schedule` → 7 passed.
- [ ] Nem történt meg: a daemon újratelepítése (a futó daemon még a régi őrrel
  fut; a javítás a következő telepítésig nem él élesben).


## Este 6 — a review maradék találatainak javítása (2, 4–15)

- [x] 2/8. Brier-riasztás: a legfrissebb rögzített verzió (amelyik az ablakban
  van), a mérések SQL-ben párosítva (`prev_*`/`curr_*`).
- [x] 4. Migráció-visszaállítások dokumentálva (0055–0057), a már alkalmazott
  0056 fájl változatlan (checksum).
- [x] 5. `run_daily` törölve, `resolve_version` + `run_daily_scopes` /
  `run_scopes_for_version`.
- [x] 6. `market:*` scope-nál csak a nem üres karok tárolódnak.
- [x] 7. A riasztás a friss `run_id`-t kapja, a karok egy lekérdezéssel
  (`run_arms_many`); `latest_all_run_on_date` törölve.
- [x] 9. `ScopedRun`, `SCOPE_ALL` konstans, `is_market_scope`, bindolt scope.
- [x] 10. `recent_runs(pool, days, today)` — a CLI a helyi mai napot adja át.
- [x] 11. `lab-report` alapból csak `all` futások, `--all-scopes` a többi.
- [x] 12. Összesítő napló: `samples_sum`, `matches_sum`.
- [x] 13. Piaci árak egyszeri betöltés: `fetch_market_prices` +
  `fetch_samples_with_prices`.
- [x] 14. Riasztás szemantikája dokumentálva (gördülő ablak).
- [x] 15. `0057_kitti_lab_scope_check.sql` (scope CHECK), dev és test DB-re
  alkalmazva (`Applied 57`).
- [x] Ellenőrzés: fmt exit 0; clippy exit 0; `cargo test -p football-kittybot
  -- --test-threads=1` → 35 + 4 + 1 passed; `cargo test -p football-worker
  --test lab_schedule` → 7 passed; `cargo build -p footballd --features
  obscura` exit 0; `db-reset.sh` + `db-check.sh` exit 0; `lab-report --days 3`
  élőben lefutott.
- [ ] Nem történt meg: a daemon újratelepítése (a futó daemon a reggeli
  binárist futtatja; az új őr, az árak egyszeri betöltése és a riasztás-
  javítások a következő telepítésig nem élnek élesben).


## Este 7 — daemon-élesítés (új őr, árak egyszeri betöltése, riasztás-javítások)

- [x] Build + `install-footballd-agent.sh` 11:55 helyi: `agent telepítve és
  elindítva`, `state = running` (pid 50248), a bináris hash egyezik
  (`159bfaa0f946d840…`).
- [x] A pótlás éles próbája: a mai napból a `dixon-coles-eb-v1` 8 scope-ja
  megmaradt, a 3 másik verzió sorait töröltem. A következő tick
  (10:56:44Z): `napi Kitti Labor kész … versions=4 ran_versions=3 runs=24
  arms=19 samples_sum=6251 matches_sum=644 elapsed_ms=11775` — a kész v1-et
  kihagyta, a 3 hiányzó verziót pótolta. A következő tickek nem ismételték
  (1 `kész` sor, 3 verzió-sor).
- [x] `kitti_lab.run`: 32 sor (4 verzió × 8 scope), `arm_result`: 366 sor;
  `market:dc`: v2 10 nem üres kar, a dc-adat nélküli verzióknál 0 kar;
  core portfólió 134 sor. Hiba/riasztás nem volt (nincs korábbi napi futás).
- [x] `db-reset.sh` + `db-check.sh` exit 0 (dev 70 tábla, test 0 sor).
- Megjegyzés: a futás ideje 45 s → 11,8 s (3 verzió, egyszeri árbetöltés).

## Este 8 — saját előrejelzés minden meccsre + Forebet-összehasonlítás

- [x] Gólpiacok: a `GoalsModel` (Dixon–Coles + IPF + rho + kalibrálás) a
  `football-worker::forecast` modulba került; a `prediction-fit` CLI ugyanazt
  használja (a kimenet és a modellverzió változatlan).
- [x] Darabszám-piacok: sárgalap (3.5/4.5/5.5) és szöglet (8.5/9.5/10.5) a
  Poisson + ellenfél-korrigált (IPF) modellből, `fact.match_stats` as-of
  adatból (365 nap, 180 napos felezési idő, K=8); új storage lekérdezés
  `count_matches_before` (meccsenként a legfrissebb stats-sor, hiányzó érték
  kimarad).
- [x] Napi automatikus futás: worker tick után, mérés előtt, `FORECAST_*` env
  (alap 06:00 helyi, 48 órás ablak, 20 órás őr, 60 perces hiba-throttle).
  Új storage lekérdezés: `forecast_matches` (nem terminális, kickoff a
  cutoff és a cutoff+ablak között).
- [x] Kézi CLI: `footballctl forecast-run [--hours N] [--apply]`.
- [x] Forebet-összehasonlítás: `footballctl prediction-compare-forebet
  --from --to [--details] [--backtest]` — piaconként közös meccs, tipp-
  egyezés %, átlag|Δp|, lezárt, saját/Forebet Brier, top-1 találat. Csak
  olvas; a `--backtest` naponta as-of újraszámol.
- [x] Tesztek: `cargo test -p football-prediction` → 51 passed;
  `cargo test -p football-worker --lib --test forecast_schedule` → 19 + 6
  passed; `cargo test -p footballctl --bin footballctl prediction_compare`
  → 3 passed; `cargo test -p football-storage --test analytics --
  --test-threads=1` → 5 passed.
- [x] Kapuk: `cargo fmt --all --check` exit 0; `cargo clippy --workspace
  --all-targets -- -D warnings` exit 0; `./scripts/db-check.sh` exit 0 (dev
  70 tábla, test 0 sor).
- [x] Élő próba: `forecast-run` dry-run 111 meccs (111 predikált, 111
  sárgalap, 111 szöglet, 3,5 s); `forecast-run --apply` 110 meccs, 5390 sor
  (49 sor/meccs: 37 gólpiac + 6 sárgalap + 6 szöglet); a tárolt összehasonlítás
  a 12-23…12-25 ablakban 69 közös meccset talált (cards 61, corners 60).
- [x] As-of backtest 2026-12-18…12-22, 1492 közös meccs:
  1x2 Brier 0.2116 vs Forebet 0.2076; btts 0.2488 vs 0.2608; ou25 0.2470 vs
  0.2638; exact_score top-1 11.0% vs 9.6%; cards (n=314) 0.2071 vs 0.2254
  (top-1 69.7% vs 66.2%); corners (n=323) 0.2623 vs 0.2559 (top-1 53.6% vs
  51.7%).
- [ ] Nem történt meg: a daemon újratelepítése (a futó daemon még nem
  tartalmazza a napi előrejelzés-lépést); a `forecast-run --apply` kézzel
  futott.
- Megjegyzés: a `football-storage` analytics teszt párhuzamos
  (`--test-threads` alap) futásnál a meglévő `test_pool` miatt elakad;
  `--test-threads=1`-gyel zöld. Ez nem ehhez a szelethez tartozik.

## Trend-tábla backend (2026-12-23, külön branch: `feat/trends-board`)

A FootyLab „Trends → Streaks” ötletéből: read-only `GET /v1/trends` streak
board a következő napokban játszó csapatokra. Külön worktree-ben készült
(`../football-app-v2-trends`), mert a fő munkakönyvtárban közben más
(félidejű) változtatások jelentek meg; azokhoz nem nyúltunk.

- [x] `docs/superpowers/specs/2026-12-23-trends-board-design.md` és
  `docs/superpowers/plans/2026-12-23-trends-board.md`.
- [x] `rust/crates/storage/src/repositories/trends.rs`: 8 tábla (`result`,
  `over25`, `under25`, `btts`, `clean_sheet`, `first_half_goal`, `ht_lead`,
  `ht_ft`), a legfrissebb elöl értékelt sorozat, `known`/`sample`/`hits`,
  as-of cutoff (Europe/Budapest nap vége), csak `finished` + `valid` FT
  eredmény, következő meccs ablaka, verseny-szűrő, limit; 6 unit teszt.
- [x] SQL: a történetet csapatonkénti `CROSS JOIN LATERAL … LIMIT $4`
  kéri le az `idx_match_home_team_kickoff` / `idx_match_away_team_kickoff`
  indexekről (dev DB, 2026-12-23, 593 csapat): 1 369 ms → **71,6 ms**
  (a következő meccsek lekérdezése 2,6 ms).
- [x] `rust/crates/api/src/routes/trends.rs` + route az `api/lib.rs`-ben,
  OpenAPI path + `TrendsResponse`/`TrendBoard`/`TrendRow` sémák (49 útvonal),
  read scope, paraméter-validálás (400), 401 token nélkül.
- [x] `rust/crates/api/tests/trends.rs`: seedelt DB-n eredmény-sorozat,
  over/under, BTTS, clean sheet, hiányzó HT (`known` < `sample`), HT/FT
  kombináció, cutoff utáni és `void` eredmény kizárása, limit, verseny-szűrő,
  üres jövőbeli nap; `openapi.rs` 48 → 49 és a storage `connection.rs`
  elavult táblaszám-várakozása 68 → 70 (0055 óta 70 tábla).
- [x] Futtatott ellenőrzés: `cargo fmt -p football-storage -p football-api` exit 0;
  `cargo clippy -p football-storage -p football-api --all-targets -- -D warnings`
  exit 0; `cargo test -p football-storage -p football-api -- --test-threads=1`
  minden teszt zöld (trends unit 6, API trends 1, openapi 7, storage lib 88,
  connection 1; 0 failed).
- [ ] Nem ellenőrzött: teljes workspace kapu és `cargo fmt --all --check`; a futó daemon/bináris még nem
  tartalmazza a végpontot (nincs telepítés); a SwiftUI Trendek-nézet
  következő szelet; élő HTTP válaszidő a daemonon nem mért.
- Visszaállítás: csak új fájlok + 5 érintett fájl egy soros módosításai;
  `git revert` a szelet commitjára. Adatbázis-séma nem változott.


## Trend-tábla kliens (2026-12-23, `feat/trends-board`)

- [x] `apps/FootballAppCore/.../TrendsModels.swift`, `TrendsPresentation.swift`,
  `TrendsService.swift`: `/v1/trends` DTO-k, magyar szövegek (sorozat, minta,
  chip, következő meccs, akadálymentességi címke) és HTTP-kliens (date opcionális,
  window/days/limit, 400 szerverüzenet, 401/500/decoding hibák).
- [x] `apps/FootballApp/TrendsView.swift`: új „Trendek” fül (a Modell után),
  vízszintes tábla-választó 8 táblával, ranglistás sorok (csapat, sorozat-címke,
  következő meccs + helyi idő, verseny, minta/known, sorozat-chip-ek), üres
  tábla és betöltés/hiba állapot; AppFocus Tab-sorrend `.tab(.trends)`.
- [x] `apps/FootballApp/AppFocus.swift` + `HomeView.swift`: `.trends` tab és
  pill (`nav.tab.trends`); `AppFocus.order` hét fül.
- [x] Fixture: `tests/fixtures/ui/trends.json` + `scripts/ui-fixture-server.py`
  `--trends-fixture` (`/v1/trends`) + `scripts/run-ui-tests.sh` loaded szerver;
  új UI-teszt `testTrendsBoardShowsStreaksAndSwitchesBoards`, a Tab-sorrend
  tesztje kiegészítve a Trendek füllel.
- [x] Tesztek: Core `swift test` → XCTest **91** (új TrendsModelsTests 4) +
  Swift Testing **226** zöld; app `xcodebuild test -only-testing:FootballAppTests`
  → **166** teszt zöld (új TrendsViewTests 4).
- [x] Valódi macOS ellenőrzés: a Debug app a fixture-szerverre
  (`FOOTBALL_APP_RUNTIME_FILE`) mutatva elindult, `ax-press` „Trendek” lap;
  AX-fa: 8 tábla-gomb és `Team A, 3× Győzelem, 5 meccs, következő: vs Opp 1,
  12. 27. 18:00, Comp One, sorozat: Gy Gy Gy V D`; „Over 2.5” váltás után
  a sor, „Under 2.5” után „Ebben a táblában nincs aktív sorozat.” A két
  képernyőkép mentve (`/tmp/trends-view.png`, `/tmp/trends-empty.png`).
- [ ] XCUITest futtatás: a runner `Timed out while enabling automation mode`
  hibával elbukott (kétszer, a futó app bezárása után is) — környezeti/TCC
  ok, nem a nézet; a build és a UI-tesztek fordultak, a viselkedést AX-szel
  kézzel ellenőriztük. A teljes UI-suite nem futott.
- [ ] Nem ellenőrzött: a telepített app/daemon még nem tartalmazza a
  változást; `install-footballd-agent.sh` / app-telepítés külön lépés.
- Visszaállítás: `git revert` erre a commitra; adatbázis nem változott.


## Gólablakok (Best Goal Windows) (2026-12-23, `feat/trends-board`)

A FootyLab fotó „BEST GOAL WINDOWS · NEXT 24H” sávjából: a következő órák
meccseinek legvalószínűbb 15 perces gólsávja a kanonikus gólidőzítésből.

- [x] `docs/superpowers/specs/2026-12-23-goal-windows-design.md`.
- [x] `rust/crates/storage/src/repositories/goal_windows.rs`: 6 ablak
  (0–15 … 76–90+), csapatonként utolsó 20 esemény-adatos meccs, minimum 5
  minta, meccsenként egy preferált esemény-forrás (`research` előbb, hogy a
  kettős forrás ne duplázzon), `finished` + `valid` + nem hosszabbításos
  meccsek, `lift_pct` a meccs 6 ablakos átlagához mérve; 5 unit teszt.
- [x] `GET /v1/goal-windows?at&hours&limit` route + OpenAPI (50 útvonal),
  read scope, 400 validáció, `at` alapból most; `api/tests/goal_windows.rs`:
  seedelt DB-n dupla forrású gól egyszer számol, void/hosszabbítás/at utáni
  meccs kizárva, kevés mintás meccs skipped, száraz 1 órás ablak üres,
  401/400; `openapi.rs` 49 → 50.
- [x] Dev DB mérés (2026-12-23, 105 következő meccs): következő-meccs
  lekérdezés 2,7 ms, csapat-gólidőzítés lekérdezés 231,8 ms (hideg, 105
  meccs / ~200 csapat, 20 meccses ablak).
- [x] Kliens: `GoalWindowsModels/Presentation/Service` (DTO, magyar szövegek,
  visszaszámlálás, HTTP-kliens), a `TrendsView` tetején „Legjobb gólablakok ·
  következő 24 óra” kártya a top 3 meccsel (páros, ablak, lift, countdown,
  verseny), külön gólablak-hibaállapot; fixture `tests/fixtures/ui/goal-windows.json`
  + `--goal-windows-fixture` a fixture-szerveren; UI-teszt assertion
  kiegészítve.
- [x] Tesztek: Rust `cargo test -p football-storage --lib repositories::goal_windows`
  → 5 passed; `cargo test -p football-api --test goal_windows` → 1 passed;
  `cargo test -p football-api --test openapi` → 7 passed; clippy
  (`-p football-storage -p football-api --all-targets -- -D warnings`) exit 0.
  Swift Core: 95 XCTest + 226 Swift Testing zöld (új GoalWindowsModelsTests 4);
  app unit: 166 zöld; `xcodebuild` UI-test target fordult.
- [x] Valódi macOS ellenőrzés fixture-ön: Trendek fül → AX-fában
  „Team A – Team B, 31–45' ablak, +275% emelés, 2ó 0p múlva, Comp One, minta 5/5”
  és a második gólablak-sor; képernyőkép `/tmp/trends-goal-windows.png`.
- [ ] XCUITest futtatás továbbra sem indult (`Timed out while enabling automation
  mode`); a teljes UI-suite nem futott. Daemon/app telepítés nem történt.
- Visszaállítás: `git revert` a szelet commitjára; séma nem változott.


## Napi részletes áttekintő (Daily Report) (2026-12-23, `feat/trends-board`)

A felhasználó kérdéseire rögzített döntések alapján
(`docs/superpowers/specs/2026-12-23-daily-report-design.md`,
`docs/superpowers/plans/2026-12-23-daily-report.md`).

- [x] `rust/crates/storage/src/repositories/daily_report.rs`: a nap összes
  meccse + 41 fő `(piac, vonal, kimenet)` tábla (1x2, ou 0.5–4.5, btts, dc,
  dnb, clean sheet, odd/even, cards 3.5/4.5/5.5, corners 8.5/9.5/10.5,
  ht_1x2), minden napi meccsel (hiány = `null`), **Átlag %** =
  `(modell + Forebet)/2` (vagy a rendelkezésre álló egyik) szerint csökkenően;
  legjobb elérhető odds kimenetenként forrással; de-vig **fair piac %** mindig
  egyetlen koherens könyvárus-pillanatképből (forrás jelölve); dinamikus
  extra szekció (exact score, HTFT, double chance, ázsiai hendikep stb.);
  `-bt-` modellverziók kizárva. 6 unit teszt.
- [x] `daily_report_html.rs`: önálló CSS-es, magyar, sötét témájú HTML riport
  (napi meccslista + fő/extra táblák, hiány = `–`, HTML-escape, atomikus írás),
  2 unit teszt.
- [x] `GET /v1/report/daily/{date}` (read scope, OpenAPI 51 útvonal) +
  `rust/crates/api/tests/daily_report.rs`: seedelt DB-n ellenőrzi a teljes
  meccslistát, 41 fő táblát, Átlag %-ot, koherens fair %-et és a tőle eltérő
  legjobb odds forrását, `-bt-` kizárást, csonka piac `null` fair %-ét,
  extra táblákat, 400/401.
- [x] Worker: `crate::daily_report::maybe_run` 08/12/16 Budapest, fájl-mtime
  őrrel, atomikus írás, hiba nem állítja meg a tick-et; 3 unit teszt.
  CLI: `footballctl daily-report --date YYYY-MM-DD [--out PATH]`.
- [x] Kapuk: `cargo fmt --all --check` exit 0; `cargo clippy
  -p football-storage -p football-api -p football-worker -p footballctl
  --all-targets -- -D warnings` exit 0; `cargo test -p football-storage
  -p football-api -p football-worker -p footballctl -- --test-threads=1`
  minden teszt zöld (92 teszt-bináris, 0 failed).
- [x] Éles próba a dev DB-n (`footballctl daily-report --date 2026-12-23`):
  **137 meccs (odds 30 / modell 91 / Forebet 101), 41 fő + 47 extra tábla**,
  2,4 MB HTML, futási idő **0,65 s**;
  `~/Library/Application Support/FootballAppV2/reports/2026-12-23.html`.
  Ellenőrizve: „1X2 · Hazai győzelem” első sora Ross County–Montrose
  (Átlag 65,4% = modell 62,8 + Forebet 68,0; fair 82,8% research;
  legjobb odds 1.13 research), nincs dupla `%`.
- [ ] Nem ellenőrzött: a futó daemon még a régi binárist futtatja, így az
  automatikus 08/12/16 generálás a következő `install-footballd-agent.sh`
  telepítésig nem él; a 12-24-i és későbbi napokon még nincs Forebet/odds
  (forrásoldali lefedettség). A kliensben nem készült külön nézet a riporthoz.
- Visszaállítás: új modulok + bekötések; `git revert` a szelet commitjára.
  Séma nem változott; a generált HTML a felhasználói adatkönyvtárban van.


## Jelzések — reggeli, meccs előtti Top lista az app-ban (2026-12-23)

A felhasználó pontosítása: nem utólagos riport, hanem minden nap reggel az
adott nap **még el nem kezdődött** meccseire vonatkozó, piaconként/kimenetenként
szűrhető „Top jelzés” lista **az app-ban**
(`docs/superpowers/specs/2026-12-23-signals-design.md`).

- [x] `GET /v1/signals` (read scope, OpenAPI 52 útvonal): a napi áttekintő
  egyetlen adatforrásából válogat; alap `upcoming_only=true` (`kickoff > most`),
  `limit=5` (1–50), `Átlag %` = `(modell + Forebet)/2` csökkenő sorrend.
  Szűrők: `date`, `market`, `line`, `outcome`, `competition_id`, `min_avg_pct`,
  `require` (none|both|model|forebet), `upcoming_only`; válasz `signals[]` +
  `facets` (piacok, kimenetek, versenyek darabszámmal).
- [x] `rust/crates/api/tests/signals.rs`: jövőbeli/múltbeli meccs szétválasztás,
  piac+vonal+kimenet+min. %+verseny+require szűrés, limit, Átlag % rendezés,
  400/401; `openapi.rs` 51 → 52.
- [x] Kliens: `SignalsModels/Presentation/Service` (DTO, magyar szövegek,
  HTTP-kliens), új `SignalsView` + „Jelzések” fül (`nav.tab.signals`) az
  `AppTheme` nyelvén: dátum-navigáció, „Csak előre” kapcsoló, piac- és
  kimenet-chipek (köztük Kártyák O/U 3.5–5.5, Szögletek O/U 8.5–10.5),
  Top 5/10/20, min. Átlag % (nincs/≥50/60/70), verseny-menü, ranglistás
  jelzés-kártyák modell/Forebet/fair piac/odds oszlopokkal, magyar AX-címkék.
- [x] Fixture `tests/fixtures/ui/signals.json` + `--signals-fixture` a
  fixture-szerveren (piac/kimenet/limit/min. %/verseny szerinti szűréssel),
  új UI-teszt `testSignalsViewShowsTopPreMatchSignalsAndFilters`, a Tab-sorrend
  tesztje kiegészítve a Jelzések füllel; új Core (4) és app (3) teszt.
- [x] Kapuk: `cargo fmt --all --check` exit 0; `cargo clippy
  -p football-storage -p football-api -p football-worker -p footballctl
  --all-targets -- -D warnings` exit 0; Rust tesztek 0 failed (új signals API
  + openapi tesztek zöldek). Core `swift test`: **99 XCTest + 226 Swift
  Testing** zöld. `xcodebuild build`: **BUILD SUCCEEDED**.
- [x] Valódi macOS ellenőrzés fixture-ön: „Jelzések” fül → AX-fában
  `1. Kártyák Over 4.5, Team A – Team B, 20:45, Comp One, Átlag 75.0%, Modell
  70.0%, Forebet 80.0%, Fair piac –, Legjobb odds –`; „Szögletek” chipre
  kattintva csak `1. Szögletek Over 9.5, Team C – Team D …` maradt.
  Képernyőképek: `/tmp/signals-view.png`, `/tmp/signals-corners.png`.
- [ ] XCUITest és app unit-test runner e környezetben megakadt a rendszer
  `com.apple.linkd.autoShortcut` szolgáltatás hibája miatt (4 próba, mind
  build után a runner-indításnál függött be); az új app-tesztek fordultak,
  a viselkedést AX-szel és képernyőképpel kézzel ellenőriztük.
- [ ] A futó daemon még a régi binárist használja, így a `/v1/signals` végpont
  élesben a következő `install-footballd-agent.sh` után érhető el; a kártya/
  szöglet piacokhoz jelenleg nincs odds-forrás (`–`), csapat-/játékos-szintű
  sárga lap nincs az adatbázisban.
- Visszaállítás: `git revert` a szelet commitjaira; séma nem változott.


## Szöglet-/piacadatok javítása és validáció (2026-12-23)

A felhasználó kérése: a szögletlefedettség bővítése és annak ellenőrzése, hogy
az adatok más piacokon is helyesen számolnak-e.

- [x] **Hibajavítás a Forebet-feldolgozásban** (`daily_report.rs`):
  a `cards`/`corners`/`ou25` soroknál a hiányzó `line` + `[0,0]` `prob_split`
  helyőrzőket korábban alapértelmezett vonalra (4.5/9.5) írtuk 0%-kal. Most
  `forebet_split_valid` elutasítja a nem ~100%-os összeget és a vonal nélküli
  sorokat; új regressziós unit teszt.
- [x] **Tényleges lefedettségbővítés érvényes adattal** (2026-12-23, dev DB):
  a modell 91 meccsre ad szöglet-/kártyaelőrejelzést; a valid Forebet 4.5 kártya
  és 9.5 szöglet sorok bevonásával `cards:4.5:over` és `corners:9.5:over`
  **121/137 meccsen** van valószínűség (ebből 61/60 meccsen modell + Forebet
  átlag), szemben a korábbi hamis 0%-os sorokkal. `corners:8.5:over` továbbra
  is csak modell (91/137), mert a Forebet csak 9.5-ös vonalon ad szögletet.
- [x] **Piac-validációs audit:** `rust/crates/storage/src/repositories/market_validation.rs`,
  `GET /v1/report/validation/{date}` (OpenAPI 53 útvonal) és
  `footballctl market-check --date YYYY-MM-DD`. Ellenőrzi:
  - modell-valószínűségek tartománya és piac-összege (1.0; `dc` átfedő pároknál
    helyesen 2.0),
  - Forebet `prob_split` összege (~100% ±2) és kötelező vonal,
  - odds-piacok koherens pillanatkép-fedettsége,
  - lezárt meccseken (7 nap) a Forebet `hit` egyezése a kanonikus eredménnyel,
    szöglet- és kártyastatisztikával (kanonikus `fact.match_stats` sor
    determinisztikusan választva, kártya = sárga + piros).
- [x] Tesztek: storage 2 unit + daily_report 1 regressziós; API integrációs
  `market_validation.rs` 1 teszt (hibás összeg jelzése, `[0,0]` kizárása,
  lefedettségszámlálók); fmt/clippy/Rust tesztek zöld.
- [x] **Éles audit** (`footballctl market-check --date 2026-12-23`, 3,3 s):
  **0 modellhiba**; 21 Forebet `[0,0]`/vonal nélküli helyőrző kizárva
  (10 kártya, 11 szöglet); odds koherens pillanatkép 30/91 (1x2),
  26/91 (ou), 24/91 (btts), kártya/szöglet odds 0; hit-eltérés az elmúlt
  7 napon: 1x2 3/1482, btts 1/1482, ou25 1/1482, kártyák 15/301,
  szögletek 12/311 (források közötti valódi eltérések, figyelmeztetésként
  jelezve, nem elnyomva).
- [ ] A **szögletmodell本身** bővítése (több liga/meccs predikciója, XF felé)
  nem ebben az ágban történt: a fő munkakönyvtárban párhuzamosan futó forecast
  munka módosítja a `prediction`/`worker` modulokat, azokba diszjunkt írási
  hatókör miatt nem nyúltunk. A modellbővítés összeolvasztás vagy egyeztetés
  után kapcsolható be.
- Visszaállítás: `git revert` a szelet commitjára; séma nem változott.
