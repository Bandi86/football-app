# Kitti Labor — backtest-motor (2026-12-23)

Státusz: jóváhagyott első szelet (külön labor, a core bot változatlan).
Kapcsolódó: `docs/superpowers/plans/2026-12-21-kitti-bot-felulvizsgalat-es-bovites.md`,
`docs/superpowers/plans/2026-12-21-meres-kiterjesztese-9-piacra.md`.

## 1. Döntés

A Kitti Bot cél-orientált (csak pozitív edge-re fogad) része marad a `kitti_bot.*`
séma és portfólió. Mellé **külön Kitti Labor** kerül, ahol a cél nem a profit,
hanem a mérés: sok szelvény/láb, minden piac, magas odds, több stratégia-kar
(arm), és utólagos összehasonlítás. A labor nem ír a core portfólióba.

Első szelet: **olvasó backtest-motor** a 3 régi piacra (1x2, ou 2.5, btts),
mert csak ezekhez van hosszabb történelmi predikció + kickoff előtti ár.
A napi labor-futtatás és a többi piac (dc, dnb, odd_even, clean sheet) külön
szelet, amikor a kar-keretrendszer már bevált.

## 2. Miért most

- A modell minden mért piacon a piac alatt van (1x2 Brier 0.645 vs piac 0.579,
  ou 0.478 vs 0.462, btts 0.509 vs 0.482), ezért a core bot helyesen `no_bet`.
- Emiatt viszont naponta szinte semmi adat nem keletkezik; a stratégiák
  összehasonlítása nem lehetséges.
- Mérve (dev DB, 2026-12-23): `dixon-coles-eb-v2-temp-opp-rho` 1x2/ou/btts
  predikció 2026-12-18 – 12-22 (770 meccs); a régebbi `dixon-coles-eb-v1`
  2026-11-27 – 12-13 (4 674 meccs). A `stage.observation` kickoff előtti
  `match_odds` sor 2026-11-20 óta fed (3 688 meccs).
- A backtest-motor `--model-version` paramétert kap, így a régi verzióval
  hosszabb ablak mérhető, az újjal a friss.

## 3. Karok (széles alapkészlet, 3 régi piac)

Minden láb fix, lapos tét (1 egység), nincs edge-kapu a laborban; az edge
jellemző. A karok:

| Kar | Szabály |
|---|---|
| `all-flat` | minden jelölt (piac × kimenetel), alap-etanol |
| `edge>=0.03`, `>=0.05`, `>=0.08`, `>=0.10` | kalibrált edge a fair piac felett (küszöb) |
| `best-edge-per-match` | meccsenként a legnagyobb edge-ű jelölt |
| `best-prob-per-match` | meccsenként a legvalószínűbb (kalibrált) jelölt |
| `high-odds>=3.5`, `>=5.0` | magas odds vadászat |
| `high-odds>=3.5 & edge>=0.03` | magas odds pozitív edge-dzsel |
| `favorites<2.0` | alacsony odds (favorit) sáv |
| `odds-2.0-3.5` | középső odds-sáv |
| `longshots>=4.0` | hosszú odds sáv |
| `draw-hunt` | csak 1x2 döntetlen |
| `market-dc`, `market-dnb`, `market-odd-even`, `market-home-clean-sheet`, `market-away-clean-sheet` | piaconkénti alapmérték a 2026-12-23-án bekötött piacokra (csak az adott piac minden kimenetele) |

## 4. Mérési szerződés

- Bemenet as-of: `analytics.prediction` `as_of <= kickoff_at`, `quality='ok'`,
  ou csak `line=2.5` (`prediction_market_samples`), kickoff előtti
  legkésőbbi `match_odds` megfigyelés (`observation_market_samples`), egy
  fogadóiroda, de-vig Shin / dc félösszeg (`market::fair_probabilities`).
- Elszámolás a 90 perces állásból (`prediction::market::settled`), push
  (`ou` pontos vonal) és ismeretlen kimenetel **kizárva**, nem csendben nulla.
- Kar-mutatók: `bets`, `matches`, `staked`, `payout`, `profit`,
  `roi = profit/staked`, `hit_rate`, `avg_odds`, `avg_edge` (kalibrált - fair),
  95% CI a tét-enkénti hozam normál közelítésével (`±1.96·SE`), `excluded`.
- Bemenet: `football-storage` analytics lekérdezései + `football-prediction`
  `market` modul; a számítás tiszta `kittybot::lab` modulban (DB nélkül).

## 5. Fájlok

- `rust/crates/kittybot/src/lab.rs` — tiszta kar-definíció, kiválasztás, pontozás, riport.
- `rust/crates/kittybot/src/lab_repository.rs` — olvasó adatbetöltés + `run_backtest`.
- `rust/crates/kittybot/src/lib.rs` — modulok exportja.
- `rust/crates/kittybot/Cargo.toml` — `football-storage`, `football-prediction` függőség.
- `rust/bins/footballctl/src/main.rs` — `footballctl kitty-bot lab --from --to [--model-version] [--markets]`.
- `rust/crates/kittybot/tests/lab_backtest.rs` — integrációs teszt (seedelt meccs, predikció, match_odds).
- `rust/crates/kittybot/src/lab.rs` tesztjei — tiszta egységtesztek.

## 6. Kapu

- `cargo fmt --all --check`
- `cargo clippy -p football-kittybot -p footballctl --all-targets -- -D warnings`
- `cargo test -p football-kittybot -- --test-threads=1`
- Élő (olvasó) futás a dev DB-n: `footballctl kitty-bot lab --from 2026-12-18 --to 2026-12-22`
  és a régi modellel `--model-version dixon-coles-eb-v1 --from 2026-11-27 --to 2026-12-13`.
- Nem kell migráció (csak olvasás), a core `kitti_bot.*` táblák érintetlenek.

## 7. Visszaállítás

Csak új fájlok + egy CLI-variant; `git revert` a szelet commitjára. Adatbázis
nem változik, a core bot és portfólió sértetlen.

## 8. Következő döntési pont

1. A backtest eredménye alapján mely karok menjenek napi labor-futtatásba,
   és milyen keret (lapos tét, napi láb-szám, bankroll) kell hozzá.
2. Napi labor táblák + futtatás (külön `kitti_lab.*` séma, core portfólió nélkül).
3. Az `odd_even` piac árforrása hiányzik (nincs árajánlat egyik forrásban sem):
   a `market-odd-even` kar 0 láb; új forrás kell hozzá, nem kód.

## 9. 2026-12-23 kiegészítés — a 4 új piac bekötése, futtatás és bugfixek

- Az alapértelmezett piaclista a CLI-ben a 7 árazott piac:
  `1x2,ou,btts,dc,dnb,home_clean_sheet,away_clean_sheet`. Az `odd_even`
  egyelőre kimarad (nincs rá piaci ár, a felhasználó kérésére); a generikus
  `ArmRule::Market` és a mögöttes támogatás megmarad.
- Új `ArmRule::Market(market)` és négy piac-kar (`market-dc`, `market-dnb`,
  `market-home-clean-sheet`, `market-away-clean-sheet`).
- A dc/dnb/clean sheet piacokra nincs mért kalibráció, ezért a
  `calibrated_probability` ott azonosság (nem kitalált érték).
- **Bugfix 1 — DNB döntetlen void.** A dnb döntetlent korábban mindkét oldal
  veszteségeként számolta a mérés és a szelvény (`settled("dnb",…,1,1) ==
  Some(false)`). A Draw No Bet valójában döntetlennél visszaadja a tétet:
  `prediction::market::settled` most `None`-t ad (void, kizárva a mintából);
  `kittybot::math` `leg_is_void` + `settlement_legs` void lábként (1.00 odds)
  számolja, a `settle_leg` void magyarázatot ad; az API dnb-kalibrációja
  kizárja a döntetleneket. Új tesztek mindhárom helyen.
- **Bugfix 2 — piaci minta-fedés.** Az `observation_market_samples` a meccs
  legfrissebb megfigyelését vette, függetlenül attól, hogy tartalmazza-e a
  kért piacot; így egy későbbi, csak 1x2-t tartalmazó research-megfigyelés
  elrejtette a korábbi tipplap dnb/clean-sheet árat (az ablakban dnb 218 → 78,
  clean sheet 225/220 → 78, dc 381 → 225 meccs). Most a legkésőbbi olyan
  megfigyelést veszi, amelyik tartalmazza a kért piacot; új storage-regressziós
  teszt (`later_observation_without_the_market_does_not_hide_an_earlier_price`).
- **Primer mérés** 2026-12-18 – 12-22 (`dixon-coles-eb-v2-temp-opp-rho`,
  7 piac): 4 139 jelölt, 328 meccs, 92 void (46 dnb döntetlen). `all-flat`
  4 047 láb (−14,0% ROI); `market-dc` 915 láb (−14,4%), `market-dnb` 238
  (−18,5%), `market-home-clean-sheet` 338 (−18,6%), `market-away-clean-sheet`
  334 (−15,4%). Minden kar negatív ROI-jú; a `best-prob-per-match` +1,4%-a
  CI-je a nullát tartalmazza.

## 10. 2026-12-23 este — napi Kitti Labor futtatás (`kitti_lab.*`)

- **Migráció `0055_kitti_lab.sql`**: új `kitti_lab` séma két táblával:
  `kitti_lab.run` (napi futás, `run_date` egyedi, modellverzió, ablak,
  piacok, `samples`, `matches`, `stake_unit = 1` kényszerrel) és
  `kitti_lab.arm_result` (karonkénti eredmény; a CI 2 láb alatt `NULL`).
  A core `kitti_bot.*` táblák érintetlenek.
- **`kittybot::lab_store`** (`run_daily`, `store_report`, `STAKE_UNIT = 1`):
  backtest + tranzakciós tárolás; ugyanarra a napra a korábbi futás
  felülíródik. A `kittybot::lab::DEFAULT_LAB_MARKETS` a 7 árazott piac.
- **Worker (`worker::lab`)**: a napi predikció-mérés után, a ciklus-lock
  alatt fut. Helyi 09:00 (`LAB_AT`) után naponta egyszer; a „már futott ma”
  állapot a `kitti_lab.run` mai sora; gördülő 30 napos ablak a tegnapi napig;
  hiba-throttle 60 perc. Env: `LAB_ENABLED`, `LAB_AT`, `LAB_WINDOW_DAYS`,
  `LAB_MODEL_VERSION` (alapok a kódban). A karok a `default_arms()` 18 karja,
  lapos tét, edge-kapu nélkül.
- **CLI**: `footballctl kitty-bot lab ... [--apply] [--run-date YYYY-MM-DD]`.
- **Éles kézi próba** (dev DB, `--apply --run-date 2026-12-23`, ablak
  2026-12-18 – 12-22): `kitti_lab.run` 1 sor (`dixon-coles-eb-v2-temp-opp-rho`,
  4139 minta, 328 meccs, 7 piac, `stake_unit = 1.0000`), `arm_result` 18 sor;
  a core portfólió sorai 134 → 134 (nem változott).
- **Kapu**: `cargo fmt --all --check`; `cargo clippy -p football-kittybot -p
  football-worker -p footballctl --all-targets -- -D warnings`;
  `cargo test -p football-kittybot -- --test-threads=1` (31 + 3 + 1 passed);
  `cargo test -p football-worker --test lab_schedule` (6 passed);
  `./scripts/db-reset.sh` + `./scripts/db-check.sh` (dev 70 tábla, test 0 sor).
- **Élesítés (2026-12-23 10:39 helyi)**: build + `install-footballd-agent.sh`
  (külön felhasználói kérésre); az első automatikus futás 10:40:26 helyi:
  `napi Kitti Labor kész run_date=2026-12-23 … samples=4139 matches=328
  arms=18 elapsed_ms=10941`; 1 `run` sor, 18 `arm_result` sor, a következő
  tickek nem ismételték, a core portfólió 134 sor maradt.
- Üzemeltetési útmutató: `docs/operations/kitti-labor.md`.


## 11. 2026-12-23 késő este — follow-up 1–7

1. **Több verzió + hosszabb minta.** Migráció `0056_kitti_lab_scopes.sql`:
   `kitti_lab.run.scope` (`all` / `market:<piac>`) és egyedi kulcs
   `(run_date, model_version, scope)`. A worker most minden produkciós
   verzióra lefut (`-bt-` nélkül; `lab_repository::production_model_versions_in_window`),
   `lab_store::run_daily_scopes` egy `all` és piaconként egy piac-szűrt futást
   tárol. Élő próba: v1 (11-23 – 12-22) 11 883 minta / 1815 meccs, v2 4 139 /
   328.
2. **Kar-döntési keret.** `lab::arm_verdict`: `bets < 200` vagy CI a 0-t
   tartalmazza → `figyeld`; CI felső < 0 → `nyugdíjazd`; CI alsó > 0 →
   `tartsd`. Döntési dokumentum:
   `docs/decisions/2026-12-23-kitti-labor-kar-dontesi-keret.md`.
3. **Kalibráció a 4 új piacra.** Mérve (v2, 12-18 – 12-22): a ≈ 1.02–1.04,
   b ≈ 0, Brier-nyereség < 0.0001 → a kalibráció azonosság marad
   (`math::is_new_measured_market` + teszt).
4. **Magas odds sáv bontása.** Új kar `high-odds-3.5-5.0` (19 kar); a régi
   `high-odds>=3.5` és `high-odds>=5.0` megmarad összehasonlításra. Élő v2:
   3.5–5.0 sáv −21,9% (377 láb), 5.0+ −59,1% (177 láb, `figyeld`).
5. **Riport.** `footballctl kitty-bot lab-report --days N`: a tárolt futások
   listája és verciónként a legutóbbi `all` futás karjai verdikttel
   (`lab_store::recent_runs`, `latest_all_runs`, `run_arms`).
6. **Piac-szűrt futás.** `scope = market:<piac>` futások (lásd 1. pont).
7. **`odd_even` árforrás.** Ellenőrizve a dev DB `stage.observation`
   `match_odds` payloadján: nincs páros/páratlan piac egyik néven sem
   (0 találat); a piac kimarad, új forrás kell hozzá.

- **Élesítés:** a futó daemon még a 10:39-i binárist futtatja (a scope-os
  napi futás és a több verzió a következő daemon újratelepítésig nem él);
  a CLI-vel élőben lefutott a v1 és v2 `all` futás és a `lab-report`.
- **Kapu:** fmt, clippy (`-p football-kittybot -p football-worker
  -p footballctl --all-targets -- -D warnings`), `cargo test -p
  football-kittybot -- --test-threads=1` (33 + 4 + 1), `cargo test -p
  football-worker --test lab_schedule` (6), `db-reset.sh` + `db-check.sh`.


## 12. 2026-12-23 — 8. pont (napi összehasonlító riasztás) és daemon-élesítés

- **Riasztás.** `kittybot::lab::roi_regressions` és `brier_regressions`
  (tiszta függvények, tesztekkel): kar ROI romlás ≥ 10 százalékpont, legalább
  100 láb mindkét futásban; piac Brier növekedés ≥ 0,02, legalább 100 minta
  mindkét mérésben. A worker a napi futás után naplózza (`Kitti Labor
  riasztás: kar ROI romlott` / `piac Brier romlott`); hiba esetén a futás
  folytatódik.
- **Daemon-élesítés** (11:11 helyi): build + `install-footballd-agent.sh`; az
  új bináris hash-e egyezik (`7f01ebafaa30525b…`). Az első futás a 11:14-es
  tickben: `napi Kitti Labor kész … versions=4 runs=32 arms=19 samples=18134`;
  verziók: `dixon-coles-eb-v1` 11 883 / 1815, `dixon-coles-eb-v1-temp-rho`
  1 790 / 266, `dixon-coles-eb-v1-temp-opp-rho` 322 / 50,
  `dixon-coles-eb-v2-temp-opp-rho` 4 139 / 328. `kitti_lab.run` 32 sor (4
  verzió × 8 scope), `kitti_lab.arm_result` 608 sor (32 × 19), core portfólió
  134 sor. A következő tickek nem ismételték. Riasztás nem ment ki (nincs
  korábbi napi futás).
- **Költség:** a teljes napi futás kb. 45 s (4 verzió × 8 scope), a tick
  ennyivel lassabb naponta egyszer.


## 13. 2026-12-23 — a review további találatainak javítása (2, 4–15)

- **2. Legfrissebb verzió a Brier-riasztáshoz:** `latest_model_version`,
  visszaesés a verziólista utolsójára; a mérések SQL-je most két mérési
  sort párosít (`prev_*`/`curr_*`), nincs Rust-oldali szétválasztás (8. pont).
- **4. Migrációk visszaállítási útja:** az üzemeltetési doki „Visszaállítás”
  szakasza leírja az 0055–0057 visszavonását (a már alkalmazott 0056 fájl nem
  változott, hogy a checksum egyezzen).
- **5. Egy napi futtató:** `run_daily` törölve; `resolve_version` +
  `run_daily_scopes`/`run_scopes_for_version`; a CLI és a tesztek ezeket
  használják.
- **6. Kevesebb sor piac-szűrten:** `market:*` scope-nál csak a nem üres
  (`bets > 0` vagy `excluded > 0`) karok tárolódnak.
- **7. Kevesebb lekérdezés a riasztásnál:** a frissen tárolt `all` futás id-jét
  a worker átadja (`fresh_all_runs`), a karok egy lekérdezéssel jönnek
  (`run_arms_many`, `run_id = ANY($1)`); a `latest_all_run_on_date` törölve.
- **8. Brier-párosítás SQL-ben** (lásd 2. pont).
- **9. Típusos scope:** `ScopedRun { scope, run_id, report }`, `SCOPE_ALL`
  konstans, `is_market_scope`, a SQL is bindolja a `scope = 'all'` értéket.
- **10. `recent_runs` ablaka:** `today: NaiveDate` paraméter (a CLI a helyi
  mai napot adja át), nincs rejtett DB-óra.
- **11. Riport:** alapból csak az `all` futások listája, `--all-scopes`
  kapcsoló a teljes listához; a fejléc mutatja az összes és az `all` futások
  számát.
- **12. Összesítő napló:** `samples_sum`/`matches_sum` (verziókon át
  összegzett, jelölése egyértelmű), a verziós sorban a verzió saját száma.
- **13. Költség:** a piaci árak (`fetch_market_prices`) egyszer töltődnek be
  az ablakra, verzióként csak a predikciók jönnek
  (`fetch_samples_with_prices`).
- **14. Riasztás szemantikája:** a doki kimondja, hogy a ROI-romlás a gördülő
  ablak cseréje miatt is lehet.
- **15. Scope CHECK:** `0057_kitti_lab_scope_check.sql`:
  `scope = 'all' OR scope LIKE 'market:%'`.
- **Ellenőrzés:** fmt, clippy (`-p football-kittybot -p football-worker
  -p footballctl --all-targets -- -D warnings`), `cargo test -p
  football-kittybot -- --test-threads=1` (35 + 4 + 1), `cargo test -p
  football-worker --test lab_schedule` (7), `db-reset.sh` + `db-check.sh`,
  `cargo build -p footballd --features obscura`.
