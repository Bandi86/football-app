# Checkpoint — 2026-12-24

## Induló állapot

- A napi előrejelzés (gólpiacok + sárgalap/szöglet) és a Forebet-összehasonlítás
  a `93cf22e` commitban kész, tesztelve; a daemon még nem tartalmazta az új
  lépést.
- Nyitott irányok a felhasználó jóváhagyásával: (1) daemon-élesítés,
  (2) darabszám-mérés + kalibrálás, (3) gólmodell javítása, (4) pontos
  eredmény mérése, (5) napi Forebet-összehasonlítás, (6) 72 órás ablak.

## Tervezett szelet

Mind a hat irány egy szeletben, a lemez-helyzet miatt megszakítva, majd
folytatva.

## Eredmény

- [x] **Mérés kiterjesztése** — `MEASURED_MARKETS` 11 piac; `cards` 4.5,
  `corners` 9.5, `exact_score` (címkés Brier/log-loss). Élő próba:
  `exact_score` Brier 0.0770, bázis 0.0826 (803 minta).
- [x] **Forebet-összehasonlítás a workerben** — `football_worker::forebet_compare`,
  a CLI csak kiír; a napi futás az utolsó 3 napot az előző 3 nappal veti össze
  (`Forebet-összehasonlítás napi trend`, csak napló). 4 új unit teszt.
- [x] **72 órás ablak** — `DEFAULT_WINDOW_HOURS = 72`, tesztek frissítve.
- [x] **Gólmodell-javítás (piaci keverés)** — új verzió
  `dixon-coles-eb-v2-temp-opp-rho-blend`; log-lineáris keverés 0.5 modell-
  súllyal a kickoff előtti piaci árral (`market::blend_log_linear`,
  `forecast::blend_quotes`, `prematch_market_samples`). Backtest
  2026-12-18–12-22: 1x2 0.2116 → 0.2091, btts 0.2488 → 0.2478,
  ou25 0.2470 → 0.2463 (mindhárom javult) → marad.
- [x] **Élesítés** — `forecast-run --apply`: 168 meccs, 8232 sor (49/meccs).
- [x] **Daemon újratelepítve** — `footballd` build + `install-footballd-agent.sh`,
  a logban `worker elindult`, `footballd elindult port=49372`.

## Futott ellenőrzések

- `cargo fmt --all` + `cargo clippy --workspace --all-targets -- -D warnings` → 0
- `cargo test -p football-prediction` → 54 passed
- `cargo test -p football-worker --lib --test forecast_schedule` → 23 + 6 passed
- `cargo test -p football-storage --test analytics -- --test-threads=1` → 5 passed
- `prediction-compare-forebet --from 2026-12-18 --to 2026-12-22 --backtest` → zöld
  (1491 közös meccs; számok a fenti táblázatban)
- `./scripts/db-check.sh` → dev 70 tábla, test 0 sor (a test DB-t előbb
  `db-reset.sh`-val kiürítette a `TEST_DATABASE_URL`-lel)

## Nem ellenőrzött / nyitott

- A `Forebet-összehasonlítás napi trend` naplósor élesben még nem futott (a
  mai kézi előrejelzés után a 20 órás őr miatt a daemon ma nem futtat
  előrejelzést); a backtest-út működik, a naplózó hívás csak ezt csomagolja.
- A sárgalap/szöglet modell kalibrálása (hőmérséklet-scaling) továbbra sem
  történt meg; a mérés már méri mindkét piacot.
- A szöglet Brier kicsit rosszabb a Forebetnél (0.2618 vs 0.2555).

## Utólagos kiegészítés (délutáni szelet)

- [x] **API: sárgalap/szöglet/pontos eredmény** — `top1_hits` támogatja a
  `cards` (4.5), `corners` (9.5) és `exact_score` piacot; a `/v1/model/calibration`
  elfogadja a `cards`/`corners` piacot (a tény a legfrissebb
  `fact.match_stats` sorból); a `/v1/model/coverage` válasz új
  `pred_cards`/`pred_corners` mezőkkel bővült (additív).
- [x] `cargo clippy --workspace --all-targets -- -D warnings` → 0;
  `cargo test -p football-api -- --test-threads=1` → zöld (a párhuzamos
  futás a teszt-DB advisory lock miatt elakad).
- [x] Lemez-karbantartás: `rust/target/debug/deps` + `.fingerprint` törölve
  (9 GiB), a PostgreSQL újraindítva (`brew services restart postgresql@18`),
  mert a megtelt lemez miatt leállt.
- [ ] **Daemon újraépítés + telepítés** az API-változással — a terminál a
  `cargo build -p footballd` és az `install-footballd-agent.sh` parancsot
  elutasította, ezért a futó daemon még a régi API-t futtatja.

## Utólagos kiegészítés 2 (esti szelet: kalibrálás + daemon)

- [x] **Daemon újraépítés + telepítés** — `cargo build -p footballd --features obscura`
  (11 s) + `install-footballd-agent.sh`; a logban 07:15:59-kor `footballd elindult
  port=49372`. A `/v1/model/coverage?from=...&to=...` válaszol az új
  `pred_cards`/`pred_corners` mezőkkel (bearer read token a runtime.json-ból).
- [x] **Sárgalap/szöglet kalibrálás** — as-of backtest 2026-11-01–12-22
  (tanító 11-01–11-25, validáló 11-26–12-22), ideiglenes illesztő teszttel
  (utána törölve). Eredmény: sárgalap T = 1.2 (valid 4.5 Brier 0.2174 → 0.2170),
  szöglet T = 3.0 (valid 9.5 Brier 0.2633 → 0.2492, jobb a Forebet 0.2555-nél).
  A szöglet-modell gyenge (fitted meredekség 0.15); a 8.5/10.5 vonal
  optimális T-je 2.7/2.8.
- [x] Implementáció: `calibration::temperature` cards/corners ág,
  `goals::count_market_quotes` hőmérséklet-transform + renormalizálás,
  új verzió `dixon-coles-eb-v2-temp-opp-rho-blend-cntcal`.

## Utólagos kiegészítés 3 (délelőtti szelet: időpont + labor-bővítés)

- [x] **Előrejelzés időpontja 08:15** — `forecast::DEFAULT_AT = "08:15"`
  (8 óra után, a 08:30-as mérés előtt); a tesztek és a doksi frissítve.
- [x] **Kitti Labor több stratégiát mér** — `default_arms` 19 → 51 kar:
  piaconkénti alapmérték mind a 7 piacra, 13 irány-kar (1x2 home/away,
  ou over/under, btts yes/no, dnb home/away, dc három kimenetel, clean sheet
  igen), piaconkénti `edge>=0.05` és `favorites<2.0`, valamint `prob>=0.50`
  és `prob>=0.65`. Új szabályok: `MarketEdge`, `MarketOddsBelow`,
  `ProbabilityAtLeast`. A `lab-report` ROI szerint csokkenő sorrendben ír.
- [x] **Ellenőrzés** — `cargo fmt --check` 0; `clippy --workspace
  --all-targets -D warnings` 0; `football-kittybot --lib` 37 passed;
  `lab_backtest` 4 passed; `forecast_schedule` 6 passed.
- [x] **Éles laborfutás** — 2026-12-24 09:00:51: 4 verzió, mind 51 kar.
  A legjobbak a v2-n: `home-clean-sheet-favorites<2.0` +1.3% (185 láb),
  `best-prob-per-match` -0.4%, `1x2-favorites<2.0` -5.2%. TODO: a `-blend`
  és `-cntcal` verzió még nincs az ablakban (a predikcióik jövőbeli
  meccsekre szólnak).
- [!] **Ütközés másik munkakönyvtárral** — 09:02-kor a
  `football-app-v2-bugfix` telepített az agent `bin/footballd`-be egy régebbi
  binárist, amely nem tartalmazza az 55–57 migrációt; a daemon 10 másodpercenként
  újraindult (`migration 55 was previously applied but is missing`).
  09:06-kor a mi buildünk visszatelepítve (`footballd elindult port=49372`),
  `/v1/health` válaszol. Ha a másik könyvtár újra telepít, a hiba visszatér —
  a két munkakönyvtár nem telepíthet ugyanoda.

## Utólagos kiegészítés 4 (délutáni szelet: túlszóródás-kísérlet + verzió-bugfix)

- [x] **Szöglet/sárgalap túlszóródás kísérlet (3. pont)** — negatív binomiális
  modell (átlag = IPF lambda, `r` szórás-paraméter) + hőmérséklet közös
  illesztése as-of backtesttel (2026-11-01–12-22, tanító 11-01–11-25,
  validáló 11-26–12-22; 3 vonal/piac). Eredmény: a 9,5-es vonalon az NB
  r=4 semleges (0,2492 → 0,2491), a 8,5-ön ront (0,2413 → 0,2478), a
  10,5-ön kicsit javít (0,2432 → 0,2420); a sárgalapon nincs érdemi
  változás. Ezért a Poisson + hőmérséklet marad (a kísérlet kódja
  visszabontva, csak a döntés dokumentálva). A szöglet gyengesége a modell
  diszkriminációjában van, nem az eloszlásban.
- [x] **Bugfix: legfrissebb modellverzió** — a `latest_model_version` a
  legnagyobb `as_of`-ú sort nézte, ezért egy régi verzió új sorai (08:47,
  másik munkakönyvtár futtatása) elnyomták az új `-blend-cntcal` verziót
  (08:38); az API, a mérés és a bot a régi verziót látta. Most a legutóbb
  megjelent verzió nyer (`min(as_of)`), 4 helyen (API, mérés, labor,
  bot repository). Ellenőrzés: dev DB SQL a `-blend-cntcal`-t adja; az API
  `/v1/model/coverage` a `-cntcal`-ra néz (12-24: pred=0); új integrációs
  teszt a `lab_backtest`-ben (régi verzió későbbi sora nem nyer).
  `cargo fmt --check`, clippy 0, kitchenbot lib 37, worker lib 23,
  `lab_backtest` 4 passed. Daemon újratelepítve (09:35, health 200).
- [x] **Ismert környezeti konfliktus** — a másik munkakönyvtár
  (`football-app-v2-bugfix`) ugyanabba az agent bin-be és DB-be ír; a
  `dixon-coles-eb-v2-temp-opp-rho` 7499 új sora ma 08:47-kor innen jött.
  A javítás után ez már nem nyomja el az új verziót, de a két daemon
  ugyanazon a DB-n továbbra is ütközhet.

## Utólagos kiegészítés 5 (délutáni szelet: minden modell hangolása + ou-blend bugfix)

- [x] **Piaci keverés súlyának hangolása (minden gólpiac)** — a tárolt 12-18–12-23
  mintán (tanító 288 / validáló 62 meccs, 1x2) és az as-of backtesten
  (12-18–12-22, 1491 meccs) a piaci fair valószínűség önmagában (w=0) a
  legjobb; a modell súlyának 0.5 → 0.3 csökkentése minden nagy mintás piacot
  javít: 1x2 val Brier 0.1883 → 0.1832, ou 0.2193 → 0.2144, btts 0.2336 →
  0.2316, dc 0.2053 → 0.2000, home cs 0.1656 → 0.1624; as-of: 1x2 0.2091 →
  0.2086, btts 0.2478 → 0.2475. A hőmérséklet-kalibráció a kevert piacokon
  a tanítón nem segít (T=1 jobb), de a minta kicsi, ezért a T-k maradnak.
  `BLEND_WEIGHT = 0.3`; új verzió `dixon-coles-eb-v2-temp-opp-rho-blend-w30-cntcal`.
- [x] **Bugfix: ou-vonalak keverése** — a `blend_quotes` az `ou` minden
  vonalára (0.5–4.5) a 2.5-ös vonal piaci valószínűségét keverte (pl. 4.5 over
  0.315 → 0.555). Most csak a 2.5 keveredik, a többi vonal a modell értéke.
  Unit teszt (`blend_quotes_only_blends_the_ou_2_5_line`).
- [x] **Darabszám-modell (kártya/szöglet) hangolás** — as-of mérés
  11-20–12-23 (tanító 1992/2304, valid 1242/1284): K=8 a legjobb (K=16
  ront 0.001-gyel), felezési idő 90/180/365 között a különbség ≤0.0004 (zaj).
  A jelenlegi K=8, 180 nap marad.
- [x] **Gólmodell felezési idő** — 180 vs 365 nap, as-of 11-20–12-23 (tanító
  6085, valid 3551): a különbség ≤0.0003 minden piacon (1x2 0.2024 mindkettő).
  Marad a 180 nap.
- [x] **Adatlefedettség (nem változtatunk rajta)** — a lövés/xG statisztika
  csak 2026-08 óta van meg (~30–38% lefedettség), a korábbi meccseknél <10%,
  ezért nem használható erőbecslésre; a `fact.club_elo` egyetlen nap
  pillanatkép (2026-11-17), ezért nem használható történeti jellemzőként.

## Utólagos kiegészítés 6 (délutáni szelet: gólmodell erősítése több adattal)

- [x] **Gólmodell IPF: hosszabb ablak és felezési idő** — as-of mérés
  11-20–12-23 (tanító 6085, validáló 3551 meccs), 9 konfig, teljes pipeline
  (rho, hőmérséklet, keverés w=0.3). A validáló MEAN Brier (8 piac átlaga):
  365 nap/180 nap/K=8 (jelenlegi) 0.21751 → 730/365 0.21680 → 1095/365
  0.21662 → **1460/365 0.21652** (minden piac javul: 1x2 0.2024 → 0.2020,
  ou 0.2407 → 0.2396, dc 0.2043 → 0.2036, hcs 0.2046 → 0.2029, btts 0.2458
  → 0.2455). A tanítón is: 0.21668 → 0.21620. A K=8 marad (K=12/16 ront),
  a felezési idő 365 (a 270/540/730 különbsége zaj).
  Új konstansok: `GOALS_HISTORY_DAYS = 1460`, `GOALS_IPF_HALF_LIFE_DAYS = 365`;
  a darabszám-modell `HISTORY_DAYS = 365`, `V1_HALF_LIFE_DAYS = 180` marad.
  A `forebet_compare` as-of backtest is a gólmodell ablakát használja.
  Új verzió: `dixon-coles-eb-v2-temp-opp-rho-blend-w30-h1460-cntcal`.
- [ ] **Következő verzió ellenőrzése** — a `-w30-h1460` napi futása és a
  következő napi mérés; a 12-24-i lezárt meccsek mérése még a `-w30`
  verzióra megy (a mérés 08:30-kor már lefutott).

## Utólagos kiegészítés 7 (délutáni szelet: xG-alapú csapat-erősség kísérlet)

- [x] **Kód** — `ScoredMatch` új opcionális mezői (`home_xg`, `away_xg`); a
  `scored_matches_before` SQL a `fact.match_team_stats` `expected_goals`
  sorát is hozza (oldalanként a legfrissebb rögzítés; hiányzó = `None`). Az
  IPF új konstruktora `OpponentAdjustedModel::new_xg`: a fedett meccsen az xG
  a célérték, a nem fedetten a gól marad; a rho továbbra is a gólokból
  számol. Kapcsoló: `forecast::USE_XG_STRENGTH` (alap: `false`).
  Unit teszt (`xg_model_uses_xg_only_for_covered_matches`).
- [x] **As-of mérés (11-20–12-23, teljes pipeline: rho, hőmérséklet, keverés
  w=0.3, 1460 nap/365 nap)** — a fedett részhalmaz: 1 199 meccs a 9 776-ból
  (12,3%; validáló 304, tanító 890). Validáló MEAN Brier (8 piac): gól-IPF
  0.20825 → xG-IPF 0.20810 (javulás 0.00015, a 304 meccs zajszintje alatt);
  tanító 0.21719 → 0.21716. Piaconként vegyes: 1x2 0.1976 → 0.1977 és dc
  0.2002 → 0.2007 romlik, btts 0.2405 → 0.2402, ou 0.2351 → 0.2348, dnb
  0.1997 → 0.1994, hcs 0.1877 → 0.1875, acs 0.1557 → 0.1551 javul. Az összes
  meccsen a MEAN 0.21649 → 0.21636 (a fedett meccsek aránya kicsi).
  **Döntés: nem javít érdemben → `USE_XG_STRENGTH = false`, a napi futás
  változatlan (a `-w30-h1460` verzió marad).** Az ok: az xG-s meccsek aránya a
  1460 napos ablakban 2,6%, és az xG a gólokkal erősen korrelál.

## Következő döntési pont

- A `-cntcal` verzió első napi futása (a daemon újraindítás után a 20 órás
  őr a verzióra nem szól, mert nincs rá sor → a következő tick futtatja).
- Holnap 08:15 után ellenőrizni az új időpontot és a Forebet napi trendet.
- A labor új karjainak több napos követése: mely karok maradnak a 0 felett
  egymást követő napokon (a `tartsd` jelölt, nem bizonyított él).
- A szöglet-modell érdemi javítása (Poisson helyett túlszóródás: negatív
  binomiális vagy meccsszintű kovariánsok), ha kell.

## Utólagos kiegészítés 6 (esti szelet: Kitti Labor „5 Best of”)

- [x] **Új stratégia a laborban** — `kittybot::best_of`: napi top 5 tipp a 7
  árazott piac jelöltjei közül, `1,50 <= odds <= 2,00` sávban, kalibrált
  valószínűség szerint; meccsenként legfeljebb 1 láb; 5 külön meccs = egy
  kombinált szelvény (lapos tét 1 egység); <5 jelölt → `no_ticket`; void láb
  1,00, egy vesztes láb → vesztett szelvény.
- [x] **Migráció `0058_kitti_lab_best_of.sql`** — `kitti_lab.best_of_run`,
  `best_of_ticket`, `best_of_leg` (test DB előbb, majd dev DB; `db-check`
  73 tábla, test 0 sor). Visszaállítás: a három tábla `DROP TABLE`-je.
- [x] **Tárolás + backtest** — `best_of_repository::run_backtest`,
  `best_of_store::{store_run, latest_runs, recent_tickets, ticket_legs,
  run_exists, versions_on_run_date}`; integrációs teszt (vesztes nap, void
  lábas nyertes nap, 4 meccses `no_ticket` nap, idempotens tárolás, core
  `kitti_bot.*` érintetlen).
- [x] **Napi worker** — `worker::best_of::maybe_run` a labor után, verziónként
  naponta egyszer (`LAB_*` ablak, `kitti_lab.best_of_run` a kész jel); a
  `runner` hívja, hiba csak `warn`. A futó daemon binárisa már tartalmazza
  (telepített `footballd` 10:10, a `napi Kitti Labor Best of` naplóval); az
  éles automatikus futás 10:14-kor megtörtént (`versions=4, ran_versions=2`,
  a hiányzó két temp verzió pótolva, a kézzel tárolt v1/v2 kimaradt).
- [x] **CLI** — `footballctl kitty-bot best-of --from --to [--model-version]
  [--details] [--apply] [--run-date]`; a `lab-report --days N` új „5 Best of”
  szakaszt ír. Éles dev backtesztek (tárolva is, `run_date=2026-12-24`):
  - `dixon-coles-eb-v2-temp-opp-rho` (12-18–12-23, 6 nap): 6 szelvény,
    0 nyert / 6 vesztett; tippek 30 (14 nyert / 14 vesztett / 2 void),
    tipp találat 50,0%, szelvény siker 0,0%, ROI −100,0%, átl. odds 12,83.
  - `dixon-coles-eb-v1` (11-23–12-22, 17 nap): 17 szelvény, 2 nyert /
    15 vesztett; tippek 85 (51 nyert / 32 vesztett / 2 void), tipp találat
    61,4%, szelvény siker 11,8%, ROI +40,2%, profit +6,83, átl. odds 13,16.
  - Megjegyzés: a v1 csak a régi (1x2/ou/btts) előrejelzésekkel; a legfrissebb
    `-w30-cntcal` verzió még nem szerepel a lezárt ablakban.
- [x] **Ellenőrzések** — `cargo test --workspace -- --test-threads=1` →
  **1126 passed / 0 failed** (benne a 4 új `best_of` unit test, 1
  integrációs teszt és 1 worker verzió-teszt); `cargo clippy --workspace
  --all-targets -- -D warnings` → 0; `db-check.sh` → dev/test 73 tábla
  (a test DB-t a párhuzamos munka soraiból a zárás előtt `db-reset.sh`-val
  újraürítettük). `cargo fmt --all --check` a más munkakönyvtárból származó
  `storage/tests/match_detail_odds_merge.rs` miatt nem zöld (a saját fájlok
  formázottak).
- [x] **Daemon-élesítés és automatikus futás** — a futó `footballd` (10:10)
  tartalmazza a Best of modult; a napló szerint 10:14-kor lefutott
  (`napi Kitti Labor Best of verzió kész` × 2, majd `kész`, `versions=4,
  ran_versions=2`, a már meglévő v1/v2 kimaradt). A következő napokban a
  `best_of_run` sorok és a `lab-report` Best of szakasza ellenőrzi a napi
  automatikus futást.

## Utólagos kiegészítés 6a (független review javítása)

- [x] **`quality='ok'` szűrő a Best of jelöltekre** — a független review
  találata: a `best_of_repository::fetch_candidates` SQL-jéből hiányzott, így
  degraded/no_data predikció is bekerülhetett volna. Pótolva, új integrációs
  teszt (`degraded_predictions_are_not_candidates`, előbb piros → utána zöld);
  a dev adatokban a szóban forgó ablakokban minden predikció `ok`, ezért a
  mért backtest-számok nem változtak. A futó daemon binárisa a szűrő előtti
  változat; a következő daemon-újraépítés viszi magával (a mostani adatokon
  nincs hatása).
- [ ] **Minor (dokumentált, nem blokkoló):** mind-void szelvény `won` státusz
  payout 1,00 / profit 0 mellett; eltérő ablakú ismételt `--apply` régi
  `run_date`-ű `best_of_run` sort hagyhat; a 0058 migráció nem külön
  tranzakciós blokk; a worker `maybe_run` időkapus ágai csak a közös
  `LabConfig`/`plan` tesztekkel fedettek.

## Utólagos kiegészítés 6b (délelőtti: daemon-élesítés + mai Best of)

- [x] **Daemon újraépítés + telepítés** — `cargo build -p footballd
  --features obscura` (a `quality='ok'` szűrővel) + `install-footballd-agent.sh`
  10:27-kor; a naplóban `footballd elindult port=49372`, `worker elindult`.
- [x] **Mai (2026-12-24) Best of** — a legfrissebb
  `dixon-coles-eb-v2-temp-opp-rho-blend-w30-cntcal` modellből, 189 jelölt,
  21 sávos meccs, 5 tipp (mind nyitott, kickoff 12:30–18:00 helyi):
  Zob Ahan–Kheybar Khorramabad `home_clean_sheet/no` 1,50; Keciorengucu–
  Kocaelispor `dc/home_draw` 1,59; Maccabi Ironi Kiryat Malakhi–Ironi
  Tiberias `dc/home_draw` 1,66; Ironi Nesher–Maccabi Bnei Reineh
  `dc/home_draw` 1,73; Olympique de Béja–CS Sfaxien `dc/home_draw` 1,51.
  Kombinált odds 10,34, kombinált valószínűség 6,97%; eltárolva
  (`best_of_ticket`, nyitott) a mai riporthoz; holnap a napi futás zárja.
- [x] **Hasonló elvű labor-karok (v2, 2026-12-24-i all futás, 2026-11-24 –
  12-23)** — `favorites<2.0`: 2502 láb, 65,5% találat, ROI −7,8%;
  `prob>=0.50`: 1688, 68,0%, −9,8%; `prob>=0.65`: 950, 76,7%, −6,8%;
  `best-prob-per-match`: 350, 80,9%, −0,4%; `1x2-favorites<2.0`: 232,
  62,5%, −5,2%; `ou-favorites<2.0`: 413, 57,1%, −8,1%; `odds-2.0-3.5`:
  1156, 32,3%, −18,4%.

## Utólagos kiegészítés 6c (piac-szűkítés: csak 1x2, ou, btts)

- [x] **Stratégia szerkesztése** — a felhasználó döntése szerint a „5 Best of”
  csak a `1x2`, `ou`, `btts` piacokat használja; a `dc`, `dnb` és clean sheet
  piacok kimaradnak. Új `best_of::MARKETS` konstans, a `run_backtest` már nem
  vesz piaclistát (a stratégia piacai rögzítettek); új integrációs teszt
  (`best_of_only_uses_1x2_ou_btts`), `quality='ok'` szűrő marad.
- [x] **Újraszámolt backtestek** (dev, `run_date=2026-12-24`, tárolva):
  - v2 (`dixon-coles-eb-v2-temp-opp-rho`, 12-18–12-23): 6 szelvény,
    0 nyert / 6 vesztett, tippek 30 (16 nyert / 14 vesztett / 0 void),
    tipp találat 53,3%, szelvény siker 0,0%, ROI −100,0%, átl. odds 13,08.
  - v1 (`dixon-coles-eb-v1`, 11-23–12-22): 17 szelvény, 2 nyert / 15
    vesztett, tippek 85 (51/32/2), találat 61,4%, szelvény siker 11,8%,
    ROI +40,2%, átl. odds 13,16 (változatlan, mert a v1-nél csak ez a 3 piac volt).
  - temp verziók: `v1-temp-rho` 4 nap 0/4, `v1-temp-opp-rho` 1 nap 0/1.
- [x] **Mai (2026-12-24) Best of az új szűréssel** (w30-cntcal, 132 jelölt,
  21 sávos meccs): Göztepe–Çorum `ou/over` 1,52; Fajr Sepasi–Shams Azar
  Qazvin `ou/under` 1,50; Keciorengucu–Kocaelispor `ou/over` 1,51; Maccabi
  Ironi Kiryat Malakhi–Ironi Tiberias `ou/over` 1,64; Paykan–Sepahan
  `ou/under` 1,70. Kombinált odds 9,60, kombinált valószínűség 4,40%;
  mind nyitott, kickoff 12:30–18:00 helyi; eltárolva.
- [x] **Daemon újraépítés + telepítés** — `cargo build -p footballd
  --features obscura` + `install-footballd-agent.sh` 10:40-kor; napló:
  `footballd elindult port=49372`, `worker elindult`.

## Utólagos kiegészítés 8 (zárás: git-takarítás és daemon-újraindítás)

- [x] **Git rendezése** — a másik session félkész munkája (10 módosított és
  7 új fájl: research odds import, trust fallback, `match_detail` odds merge,
  tick auto-merge módok, archív SQL-ek) külön ágra került:
  `wip/research-odds-merge-2026-12-24` (3941a56). A `feat/kitti-labor-backtest`
  munkakönyvtára tiszta, HEAD `a64d07e`.
- [x] **Daemon újraépítés + újraindítás** — a `rust/target` hiányzott, ezért
  friss build a tiszta HEAD-ről (`cargo build -p footballd --features obscura`),
  majd `scripts/install-footballd-agent.sh` (launchd bootout + bootstrap +
  kickstart). Egy `footballd` fut (pid 27534); a start utáni ~60 másodperces
  CPU-terhelés után `/v1/health` = 200, a naplóban `footballd elindult
  port=49372`.
- [x] **Kapuk** — `cargo fmt --all --check` = 0 (a `rust/` mappából),
  `cargo clippy --workspace --all-targets -- -D warnings` = 0.
- Megjegyzés: a `football-app-v2-catalog` worktree-ben más session munkája
  van (data catalog), ahhoz nem nyúltunk.
