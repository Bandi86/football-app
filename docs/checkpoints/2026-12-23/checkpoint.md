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

- [x] Az alapértelmezett piaclista: `1x2,ou,btts,dc,dnb,odd_even,
  home_clean_sheet,away_clean_sheet`.
- [x] `ArmRule::Market(market)` + 5 piac-kar (`market-dc`, `market-dnb`,
  `market-odd-even`, `market-home-clean-sheet`, `market-away-clean-sheet`).
- [x] Új integrációs teszt (`lab_backtest_binds_dc_and_dnb_markets`): dc a
  Tippmix `double_chance` aliasával és dnb; a `market-dc` 3 láb / 2.70 payout,
  a `market-dnb` 2 láb / 1.80 payout, az `odd_even` 0 láb.
- [x] `cargo fmt --all --check` exit 0; `cargo clippy -p football-kittybot -p
  footballctl --all-targets -- -D warnings` exit 0; `cargo test -p
  football-kittybot -- --test-threads=1` → **33 passed, 0 failed** (30 unit +
  2 `lab_backtest` + 1 `settle_lessons`); `./scripts/db-check.sh` exit 0
  (test DB 0 sor).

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

## Következő döntési pont

1. Az eredmény alapján: engedjük-e napi labor-futtatásba a karokat (külön
   `kitti_lab.*` séma, lapos tét), és mely karok kapjanak nagyobb keretet?
2. Az `odd_even` piac árforrásának beszerzése (jelenleg 0 láb).
3. A magas odds kar csökkentése/tiltása a laborban a mért -28…-59% ROI alapján,
   vagy maradjon referencia-mérceként?
