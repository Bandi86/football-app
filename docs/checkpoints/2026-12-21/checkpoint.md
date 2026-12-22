# 2026-12-21 — Kitti Bot felülvizsgálat, döntés-magyarázat, tanulságok, design (K1–K4)

## 1. Induló állapot

- Git: `main`, 2 commit előrébb az origin-nál; a munkakönyvtárban a
  12-20/21-i adat-rutin SQL-jei (nem ehhez a szelethez).
- Kérés: a forrásbővítés után vizsgáljuk felül és bővítsük a Kitti Botot,
  vonjunk le tanulságokat, és javítsuk a design-t.
- Mért kiindulás (olvasó SQL): 16 szelvény, 14 ledger-nap, 17 tanulság-sor;
  utolsó két szelvény (12-18, 12-19) vesztes; 12-20/12-21 `no_bet`;
  a modell 9 piacot számol, a bot csak 1x2/ou-t használt.
- Terv: `docs/superpowers/plans/2026-12-21-kitti-bot-felulvizsgalat-es-bovites.md`.
  A felhasználó döntése: sorrend mindegy, design csak a Kitti Bot oldal,
  piacbővítés csak kísérleti módban.

## 2. Elvégzett munka

### K1 — döntés-magyarázat és tanulási napló

- `SelectionNotes` + `select_slips_detailed` (math.rs): a kiesés okai
  darabszámban (edge, odds-sáv, nem core piac, tiltott piac, átment, pool,
  kombináció, legjobb edge).
- `generate_day`: a `decision_notes` új kulcsai (`pool`, `rej_edge`,
  `rej_odds`, `rej_market`, `rej_non_core`, `rej_special`, `passed`,
  `combos`, `best_edge`); `stake_pct` negatív nulla javítva.
- `generate_day`: minden nap kap tanulság-sort (`scope='döntés'`), a
  `no_bet` is — a szűk keresztmetszet megnevezésével (ma: 10 láb átment,
  0 kombináció → kombinált sáv).
- `settle_day`: a láb-szintű sablon helyett piaconkénti 30 napos
  összesítés (láb, találat, arány, átlag edge, átlag odds, fedezeti pont).
- Integrációs teszt erre: `rust/crates/kittybot/tests/settle_lessons.rs`
  (valódi teszt-DB, lezárt lábakból; lásd a 3. pont mérését).

### K2 — edge-egységesítés

- A kombinált (`home_over`) piac fair mércéje a két láb fair
  valószínűségének szorzata; a kombinált edge is ehhez mérődik.
- Az `ah` kikerült a jelölt-SQL-ből (nincs modell rá).
- `RULE_VERSION`: `kittybot-2026-12-21.1`.

### K3 — kísérleti piacok (experiment only)

- A jelölt-SQL most a `dc`, `dnb`, `odd_even`, `home_clean_sheet`,
  `away_clean_sheet` piacokat is hozza; a core szelvény továbbra is csak
  1x2/ou (`is_core_market`).
- Kísérleti módban legfeljebb 2 egypiaci szelvény, fél Kelly-vel,
  `experiment` jelöléssel; a `theme` a CHECK miatt `mixed`, a piacot az
  `experiment_reason` mondja meg (nincs migráció).
- `settle_leg`: dc/dnb/clean_sheet/odd_even elszámolás a 90 perces
  eredményből.

### K4 — Kitti Bot oldal design

- `KittiBotView` újraírva az `AppTheme` nyelvvel: kártya-sugár,
  hajszálvonal, display számok, kapitális címkék.
- Állapot-sáv: állapot + mért magyarázat + kiesési chipek.
- KPI-sáv (portfólió kiemelve), döntési panel 4 oszlopos tény-ráccsal
  (kombináció, legjobb edge), portfólió-görbe rácsvonalakkal, min/max és
  dátum-tartománnyal.
- Szelvény-szűrő (Mind/Nyitott/Lezárt), eredmény-színezés, szelvényenkénti
  P/L sor, tanulság-kártyák, napló drawdown-értékkel.
- A meglévő AX-azonosítók megmaradtak (`kittibot.slip.*`,
  `kittibot.decision`, `kittibot.leg.why.*`, „Tét számítása: 100”).
- `KittiBotPresentation`: kiesési tények, állapot-magyarázat,
  `slipResult`, új piac-címkék (dc/dnb/odd_even/clean sheet),
  „nyers implied” a félrevezető „piac” helyett.

## 3. Futtatott ellenőrzések

- [x] `cargo test -p football-kittybot --lib` → **21 passed** (3 új teszt).
- [x] `cargo clippy -p football-kittybot --all-targets -- -D warnings` → exit 0.
- [x] `cargo fmt --all --check` → ok.
- [x] `./scripts/check-foundation.sh` → exit 0.
- [x] `swift test` (FootballAppCore) → 226 swift-testing + az XCTest esetek
  zöldek, köztük 6 új Kitti Bot prezentációs teszt.
- [x] `xcodebuild test -only-testing:FootballAppTests` → **160 teszt, 0 bukás**,
  `** TEST SUCCEEDED **`.
- [x] Élő generálás (dev DB, új CLI):
  `footballctl kitty-bot generate --date 2026-12-21` → 0 szelvény,
  `rule=kittybot-2026-12-21.1`, notes:
  `candidates=150 … rej_edge=39 rej_market=65 rej_non_core=36 passed=10 combos=0 best_edge=0.2456`.
- [x] Tanulság-sor élőben: „no_bet: 150 jelölt … — a legjobb edge 24.6%”,
  next_action a kombinált sávról (nem a küszöb csökkentéséről).
- [x] `kitty-bot replay --from 2026-12-13 --to 2026-12-19` (olvasó):
  12-16 stored=0 → replay=1; a többi nap egyezik (szabályváltozás).
- [x] Valódi macOS kliens: az app újraépítve/telepítve, a Kitti Bot nézet
  megnyitva; a képernyőmentésen az állapot-sáv a helyes okkal, a KPI-sáv,
  a döntési panel és a görbe az új designnal látszik.
- [x] `cargo test -p football-kittybot --test settle_lessons` → **1 passed**:
  1X2 (2 láb, 2 talált, 100%, fedezeti pont felett), OU (1 láb, 0 talált,
  fedezeti pont alatt), a 30 napon kívüli láb kimarad, a `döntés`-sor
  változatlan, a ledger 5200 → 5200 (400 tét, 400 kifizetés).
- [x] Teszt után a teszt-DB üres: `kitti_bot` 6/6 tábla 0 sor, a teszt
  saját `core` seed-lánca is törölve (`core.match/team = 0`),
  `./scripts/db-check.sh` → `üzleti sorok: 0`; a teszt többszöri
  újrafuttatása zöld.

## 4. NEM ELLENŐRZÖTT

- K3 kísérleti szelvény élesben: ma nincs experiment-nap (a portfólió az
  induló érték alatt van, `experiment=false`), ezért csak unit teszt fedi.
- A `settle_day` új, összesített tanulság-SQL-je éles (dev) adaton nem
  futott: ma nincs új lezárás. A teszt-DB-s integrációs teszt fedi.
- A Kitti Bot oldal alsó része (szűrő, szelvény-kártyák, tanulságok,
  átfedés, napló) képernyőn nem lett megnézve — a mai napon nincs szelvény.
- `./scripts/run-ui-tests.sh` nem futott (TCC/automation engedély kell).
- A daemon (launchd) nem lett újratelepítve: a futó `/v1` API a régi
  binárist futtatja, de a DB-ből olvas, ezért a kliens a friss notes-t
  kapja. A telepítés külön döntés.

## 5. Visszaállás

- Kód: `git revert` a szelet commitjára (még nincs commit).
- Adat: a 2026-12-21-i `pick_day.notes` és a `scope='döntés'` tanulság-sor
  újragenerálható; a régi állapot a `footballctl kitty-bot generate`-nel
  visszaáll (a régi szabállyal a régi binárisból).
- App: az előző bináris újratelepíthető a repó előző commitjából.

## 6. Képernyős ellenőrzés 12-19-i szelvényes napon (2026-12-21, folytatás)

A felhasználó kérésére a Kitti Bot oldal 2026-12-19-re megnyitva (szelvényes,
lezajlott nap), a teljes oldal végiggörgetve.

### Mért hibák és javítások

1. **Portfólió napló rendezetlen volt** (12-19, 12-09, 12-13, 12-18, …): a
   szerver nem dátum szerint adja a ledger-sorokat, a nézet pedig
   változatlan sorrendben vágta le 11 sorra. Javítva: a nézet dátum
   szerint csökkenő sorrendbe teszi, így a legfrissebb nap van felül, és
   egyezik a görbe utolsó pontjával.
2. **Tanulságok duplikáltan jelentek meg** (ugyanaz a scope többször, a
   régi sablon-szöveggel). Javítva: a nézet scope szerint csoportosít;
   egy kártyán a findingek és a különböző next_action-ök egyszer.
3. **A Mind/Nyitott/Lezárt szűrő kiválasztott állapota alig látszott.**
   Javítva: a kiválasztott chip borostyán hátteret és szöveget kap.

### Ellenőrzött működés (képernyőn)

- [x] 12-19: állapot-sáv „Lezárva”, 1 szelvényből 0 nyert, napi −475.
- [x] Szelvény-kártya: „VESZTETT” chip, 4,48 odds, 475 tét, 0 kifizetés,
  29,1% esély, két láb (Beveren–Mechelen 1 @1,95; Forfar–Dumbarton 1
  @2,30), lábanként „nem talált”, „Tét számítása: 475 → miért?”.
- [x] Szűrő: „Nyitott” → „Ebben a szűrőben nincs szelvény”; „Lezárt” →
  a szelvény látszik; a kiválasztott chip borostyán.
- [x] Tanulságok: egy 1x2 kártya, két finding, egy next_action.
- [x] Napló: 12-19 → 12-18 → 12-13 → 12-09 … sorrend, drawdown piros
  20% felett.
- [x] `xcodebuild test -only-testing:FootballAppTests` → **160 teszt, 0 bukás**,
  `** TEST SUCCEEDED **` (a javítások után újraépítve).

### Nem ellenőrzött

- A régi napok tanulság-szövege angol mezőneveket tartalmaz (tárolt adat a
  régi szabályból); az új elszámolás magyar, mérőszámos szöveget ír.
- `run-ui-tests.sh` továbbra sem futott (TCC engedély).

## 7. A napi generáló CLI telepítése (2026-12-21)

A napi Kitti Bot generálás a telepített CLI-vel fut:
`~/Library/Application Support/FootballAppV2/agent/bin/footballctl`.
A friss build (a `kittybot-2026-12-21.1` szabály és a kiesési
diagnosztika) oda került.

- Előtte: 2026-12-18 13:50, sha256 `218b69f5…`.
- Telepítve: `rust/target/debug/footballctl`, sha256 `1e9375de…`
  (a telepített és a repó bináris hash-e egyezik).
- Biztonsági másolat: `footballctl.bak-20261221-1112` ugyanabban a
  mappában.
- A `footballd` daemon is frissítve lett (lásd a 7.1 szakaszt).

### Ellenőrzés a telepített binárissal

- [x] `agent/bin/footballctl kitty-bot generate --date 2026-12-21`
  (az agent `env`-jével és `DATA_DIR`-jével) → 0 szelvény.
- [x] A notes tartalmazza: `rule=kittybot-2026-12-21.1`, `pool=10`,
  `rej_edge=39`, `rej_odds=0`, `rej_market=65`, `rej_non_core=36`,
  `passed=10`, `combos=0`, `best_edge=0.2456`.
- [x] A nap tanulság-sora a kiesési darabszámokkal íródott.

### 7.1 A `footballd` daemon telepítése (2026-12-21, folytatás)

- Build: `cargo build -p footballd --features obscura` →
  sha256 `0949fae2…`.
- Régi bináris: 2026-12-21 10:16, sha256 `85d114ea…`.
- Biztonsági másolat: `footballd.bak-20261221-1115`.
- Telepítve `agent/bin/footballd`, `launchctl kickstart -k
gui/$UID/hu.bandi86.football.v2` → exit 0, a folyamat fut
  (pid 35507, az `agent/bin/footballd` útról).
- [x] `GET /v1/health` (127.0.0.1:49372) → **200**, `{"status":"ok"}`.
- [x] `GET /v1/kittibot/rules` → `rule_version=kittybot-2026-12-21.1`.
- [x] `POST /v1/kittibot/generate?date=2026-12-21` → **200**, `no_bet`,
  0 szelvény; a notes tartalmazza: `passed=`, `rej_edge=`, `rej_odds=`,
  `rej_market=`, `combos=`, `best_edge=`.

### Visszaállítási út

1. Korábbi CLI visszaállítása:
   `cp "$HOME/Library/Application Support/FootballAppV2/agent/bin/footballctl.bak-20261221-1112" \
      "$HOME/Library/Application Support/FootballAppV2/agent/bin/footballctl"`
   (majd `chmod 755`). Ellenőrzés: `shasum -a 256` → `218b69f5…`.
2. Korábbi daemon visszaállítása:
   `cp "$HOME/Library/Application Support/FootballAppV2/agent/bin/footballd.bak-20261221-1115" \
      "$HOME/Library/Application Support/FootballAppV2/agent/bin/footballd"`,
   `chmod 755`, majd
   `launchctl kickstart -k gui/$UID/hu.bandi86.football.v2`.
   Ellenőrzés: `shasum -a 256` → `85d114ea…`, `GET /v1/health` 200.
3. Adat: a 12-21-i `pick_day.notes` és a `döntés` tanulság-sor a régi
   binárissal újragenerálható (a szelvény nem változott: 0).

## 7.2 Modell oldal — felülvizsgálat és bővítés (M1–M4)

Terv: `docs/superpowers/plans/2026-12-21-modell-oldal-felulvizsgalat.md`.

### Talált és javított hibák

1. `GET /v1/model/coverage`: `count(*)` három predikció-JOIN mellett →
   2026-12-19-re 29 778 a valós 514 helyett. Javítás: `count(DISTINCT m.id)`.
2. `GET /v1/model/value-bets`: az edge a nyers `1/odds`-hoz mért, nem a fair
   (de-vig) piachoz, és a lejátszott meccsek is bekerültek. Javítás: Kitti Bot
   de-vig szabály (kanonikus kimenet-készlet, hiányos csoportnál visszaesés a
   nyers implied-re), `m.kickoff_at > now()`, a Kitti Bot piac-készlete.
3. A forrásrekordra való kemény JOIN 232 árajánlatból 3 jelöltet hagyott;
   most `LEFT JOIN`, üres `source_url`, ha nincs valódi forrás-link.

### Ellenőrzés

- [x] `cargo test -p football-api --test model_diagnostics -- --test-threads=1`
  → 2 passed (lefedettség nem sokszoroz, fair edge 0.103, lejátszott meccs
  kimarad). A teszteket sorban kell futtatni: a `test_pool` közös
  tesztadatbázist használ.
- [x] `cargo fmt --all --check` és `cargo clippy -p football-api --all-targets
  -- -D warnings` → tiszta.
- [x] `scripts/check-swift.sh` → 226 teszt, 36 suite, 0 hiba (új
  `ModelPresentationTests`: 5 teszt).
- [x] `xcodebuild test -only-testing:FootballAppTests/ModelViewTests` →
  4 teszt, `TEST SUCCEEDED`.
- [x] Daemon újratelepítve (backup `footballd.bak-20261221-1201`, sha256
  `0949fae2…`), új sha256 `fe922800…`, `launchctl kickstart -k` exit 0,
  `/v1/health` 200.
- [x] Élő válaszok: coverage 12-18..12-21 → 142 / 514 / 342 / 2;
  value-bets → 45 jelölt, a legnagyobb edge 27.6%, fair és nyers külön.
- [x] Képernyős ellenőrzés az új appbuilddal: állapot-sáv („RÉSZBEN”),
  modell–piac–bázis sávok, kalibrációs görbe + sáv-táblázat, lefedettségi
  arányok, value bet kártyák magyar címkékkel. A képernyőn néztem meg:
  a Modell fül a 13-ig futó buildből, 2026-12-21 12:11–12:12.

### Nem ellenőrzött

- A kalibrációs görbe csak az 1X2 piacon néztem meg; a BTTS/OU váltás
  működését nem.
- A value bet kártyák forrás-linkjei közül egyiket sem nyitottam meg.
- A 6 nem mért piac (dc, dnb, odd_even, clean sheetek) mérése továbbra sem
  készül el; a modell oldal ezekre nem ad verdiktet.

### 7.3 — Hol áll meg a mérés a 6 piacon (felmérés)

Terv: `docs/superpowers/plans/2026-12-21-meres-kiterjesztese-9-piacra.md`.

- [x] Mért adatállapot (dev DB, olvasó SQL): a modell 763 meccsre ad
  dc/dnb/odd_even/clean sheet predikciót (csak 2026-12-18 – 12-21), a
  1x2/ou/btts 8 339 meccsre. Kickoff előtti ár a 763-ból: dc 262, dnb 159,
  home_clean_sheet 162, away_clean_sheet 161, odd_even **0**.
- [x] Hat blokkoló pont azonosítva: `prediction_market_samples` piac-szűrő
  (`analytics.rs:379`), a mérés kimenet/eredmény `match` ága
  (`prediction_measure.rs:260`, `:278`), a piaci minta lekérés üres
  visszatérése (`analytics.rs:52`), a Tippmix `double_chance` név/​kimenet
  eltérése, az API `top1_hits`/`calibration`/`coverage` fix 3 piaca.
- [x] Adathiány kimondva: odd_evenhez egyik forrásban sincs árajánlat, ezért
  ott piaci Brier nem lesz; dnb és clean sheet csak a tipplap forrásból van
  (~160 minta / 3 nap).
- [x] Döntési pontok a terv 4. pontjában (odd_even mérése, lefedettség
  végpont formája, piaconkénti ablak). Kód még nem változott.

### 7.4 — Mérés kiterjesztése, E1–E2 (kész)

- [x] E1: `rust/crates/prediction/src/market.rs` — kanonikus kimenetek,
  `settled`/`settled_index` a Kitti Bot elszámolásával egyezően, piac-szintű
  Brier (a dc-nél a három kiválasztás bináris Brier-átlaga, bázis 0.25).
  8 egységteszt: `cargo test -p football-prediction market` → 12 passed.
- [x] E2: `prediction_market_samples` `markets` paraméterrel + `line` mező;
  a mérés a `market` modult használja, a kézi `match` ágak helyett.
- [x] Mellékes hiba javítva: az `ou` minta a 2,5 vonalra szűr (előtte
  612/666 meccsnél over és under más vonalról jött, ezért 530 minta
  kimaradt).
- [x] `as_of`-keveredés ellenőrizve és egyértelműre szűrve: a fejlesztői
  táblában 5 833 (meccs, piac, vonal) csoportnak több `as_of`-ja van, ezért
  a minta most egyetlen kickoff előtti `as_of`-pillanatból jön (a legtöbb
  kimenetelt adó, majd a legfrissebb). Új teszt:
  `prediction_samples_do_not_mix_as_of`. A mért ablakban nem volt kevert
  csoport, ezért a számok nem változtak.
- [x] `prediction_measure.rs` a lekérést csak egyszer futtatja: a második
  `prediction_market_samples` hívás helyett a már megkapott `rows_all`-t
  használja. A száraz mérés mind a 8 piacon ugyanazt adta (minta, kiszűrve,
  Brier, `inputs_hash`).
- [x] Tesztek: `cargo test -p football-storage --test analytics
  -- --test-threads=1` → 3 passed (új: 8 piac, 18 sor, más vonal kizárva);
  `cargo fmt --all -- --check` és `cargo clippy --workspace --all-targets
  -- -D warnings` tiszta.
- [x] Száraz futás (nem `--apply`): 2026-12-18 – 12-21, 8 piac; 1x2 666,
  dc 666, dnb 503 (163 döntetlen kizárva), clean sheetek 666, odd_even 666,
  ou 666, kiszűrve 0. Piaci Brier csak 1x2/ou/btts piacon van (E3).

### 7.5 — E3: piaci ár a de-vighez (kész)

- [x] `observation_market_samples` a 8 mért piacra; a `dc` a Tippmix
  `double_chance` aliast is olvassa (`1x`/`12`/`2x` → `home_draw`/`home_away`/
  `draw_away`). Teszt: `market_samples_cover_dc_dnb_and_alias`.
- [x] `tipplap.rs`: a Kétesély `dc` + kanonikus kimenet; félidő `ht_double_chance`.
  Teszt: `double_chance_is_the_canonical_dc_market`. `cargo test -p
  football-ingest --lib tipplap` → 17 passed.
- [x] `market::fair_probabilities`: dc-nél a félösszeg a normáló (összeg 2).
  `cargo test -p football-prediction market` → 15 passed.
- [x] Javított hiba: a dc Brier one-hot y-jel számolt (csak egy igaz
  kiválasztás), ezért a piac 0.32 > 0.25 bázis lett. Most `outcomes_true` +
  `brier(.., truth)`; a dc pontszám két igaz kiválasztással számol.
- [x] Száraz futás: dc piac 0.1981, dnb 0.1845, home cs 0.1362, away cs 0.1746;
  odd_even piaci minta nélkül (nincs forrás-ár).
- [x] Javítva az író: `calibration::expected_sum(market)` (dc 2, más piac 1)
  és `renormalize_to`; a `prediction_fit.rs` kalibrálás után a dc-t 2-re, a
  többi piacot változatlanul 1-re renormálja. Teszt:
  `cargo test -p football-prediction calibration` → 4 passed.
- [x] `prediction-fit --apply --calibrate --fit-rho` a 4 napra: 12-18/19/20
  „nincs jövőbeli meccs” (a parancs csak kickoff utáni meccsre ír), 12-21-re
  1998 sor, 54 meccs; ezeken a dc összeg már 2. A mért múltbeli sorokat a
  parancs nem tudja újraírni.
- [x] Ezért a tárolt dc sorok visszaállítása visszajátszható revízióval:
  `scripts/2026-12-21-dc-probability-scale-fix.sql` (alapból száraz futás,
  `-v apply=1` ír; visszaállítás `-v apply=1 -v scale=0.5`; őr: csak
  összeg=1 meccseket érint, a kickoff előtti `as_of`-ot nézi). Futtatva:
  2142 sor (714 meccs), így 768/770 meccs dc összege 2. A maradék 2 meccs
  `as_of`-ja kickoff UTÁN van, ezért a mérés eleve kizárja őket.
- [x] Száraz mérés: **dc modell Brier 0.2043** (< 0.25 bázis), piac 0.1981.
  A többi piac száma bitre ugyanaz (1x2 0.2054 / 666, ou 0.2466 / 666,
  btts 0.2473 / 666, dnb 0.2166 / 503, clean sheetek 0.1943 és 0.1610 /
  666, odd_even 0.2499 / 666, piaci minta nélkül).

### 7.6 — Mérés rögzítése és API-ellenőrzés (kész)

- [x] `prediction-measure --apply` (2026-12-18 – 12-21,
  `dixon-coles-eb-v2-temp-opp-rho`): 8 mérési sor íródott. dc 0.2043 /
  piac 0.1981, dnb 0.2166 / 0.1845, home cs 0.1943 / 0.1362, away cs 0.1610 /
  0.1746, odd_even 0.2499 piaci minta nélkül.
- [x] `GET /v1/model/markets` (élő daemon, 8 piac): a dc, dnb és a két clean
  sheet `brier_market` értéke szám, az odd_even `brier_market: null` és
  `verdict: no_skill`. A dc verdikt `beats_baseline_loses_to_market`.
- [ ] **E4-re marad:** a négy új piacon `top1_hits: 0` (a végpont még nem
  számolja). Az `ou` `top1_hits` élőben 378, a tárolt Wilson 360-ból jön —
  a két számítás nem egyezik. A dc `log_loss` (0.3285) nem értelmezhető,
  mert a dc valószínűségek összege 2.

### 7.7 — dc log-loss és találatszám (kész)

- [x] `market::log_loss(market, probabilities, truth)`: a dc-nél a három
  kiválasztás **bináris** log-lossának átlaga (mint a Brier); kizáró piacokon
  a régi `metrics::log_loss`. A dc log-loss 0.3285 → **0.5955**.
- [x] `market::top1_hit`: a dc-nél a legvalószínűbb **kiválasztás** találata
  számít (a dc-nél ketten nyernek, ezért a régi „az első igaz index a maximum”
  félrevezető volt). A kizáró piacokon a régi viselkedés marad.
- [x] Új mérés (672 minta; 6 meccs eredménye azóta beérkezett): 1x2 0.2051 /
  top1 329, ou 0.2463 / 364, btts 0.2472 / 366, dc 0.2039 / **514**, dnb 0.2162
  / 329 (509), home cs 0.1934 / 487, away cs 0.1617 / 536, odd_even 0.2500 /
  336. A dc top1 76.5%, de ez három kiválasztásból a legjobb, nem hasonlítható
  a kétkimenetelű piacokhoz.
- [ ] **E4-re marad:** az API `top1_hits` a 4 új piacon 0 (nem számolja). Az
  `ou` élő találatszám 383, a mért 364 — az API a gólszám minden vonalát
  egyben veszi (`max(probability)` vonal-szűrő nélkül).

### 7.8 — E4a: API találatszám (kész)

- [x] `top1_hits` a dc, dnb, odd_even, home/away_clean_sheet piacokra is
  számol; az `ou` csak a 2,5 vonalat veszi.
- [x] `cargo test -p football-api --test model_diagnostics -- --test-threads=1`
  → 3 passed (új: `top1_hits_cover_new_markets_and_ou_uses_the_25_line`).
  `cargo fmt --all -- --check` → 0, `cargo clippy --workspace --all-targets
  -- -D warnings` → 0.
- [x] A dev DB-n a lekérdezés a mért számokat adja: dc 514, dnb 329, home cs
  487, away cs 536, odd_even 336, ou 364.
- [x] Daemon újraindítva (`cargo build -p footballd --features obscura` +
  `scripts/install-footballd-agent.sh`, új PID 58346, 14:44). Az élő
  `/v1/model/markets` (49372) most valódi találatszámot ad: dc 514, dnb 329,
  odd_even 336, home clean sheet 487, away clean sheet 536, ou **364**
  (a 2,5 vonal). A 1x2 329, a btts 366 változatlan.
- [x] E4b: `calibration` `actual_expr` a dc, dnb, odd_even, home/away
  clean sheet piacokra (ismeretlen marad 400); `coverage` 5 új mezőt ad
  (`pred_dc`, `pred_dnb`, `pred_odd_even`, `pred_home_clean_sheet`,
  `pred_away_clean_sheet`), a régi mezők és a kliens DTO változatlan. A SQL
  egy join + `FILTER` a három join helyett.
- [x] Teszt: `cargo test -p football-api --test model_diagnostics
  -- --test-threads=1` → 4 passed (új: `coverage_and_calibration_count_the_new_markets`).
  `cargo fmt --all -- --check` → 0, `cargo clippy --workspace --all-targets
  -- -D warnings` → 0.
- [x] Dev DB (12-18 – 12-21): a napi lefedettség mind a 8 piacon ugyanaz
  (130 / 496 / 36 / 11 meccs). A dc kalibráció közel egyenes (0.553 jósolt →
  0.551 tényleges, 0.750 → 0.761).
- [ ] A futó daemon a régi binárist használja; a `/v1/model/coverage` és
  `/v1/model/calibration` új mezőit/piacait csak újratelepítés után adja.

### 7.9 — E6 dokumentáció (kész)

- [x] `docs/operations/predikcio-meres.md`: a `prediction-measure` futtatása
  (száraz és `--apply`, a 4 kapcsoló), a 8 mért piac és a minta forrása, a
  dc/double_chance piac-alias és a miértje (összeg 2, bináris Brier/log-loss,
  top-1), ellenőrzés SQL-lel és `/v1/model/markets`-csel, ismert korlátok.
- [x] A dokumentum a futó kódot írja le: a kapcsolók a `main.rs`-ből, a
  kimenet szövegei („nincs piaci minta”, „kiszűrve”) a `prediction_measure.rs`-ből.

### 7.10 — M1: football-measure crate (kész)

- [x] Új crate `rust/crates/measure` (`football-measure`): a mérés logikája
  a CLI-binből ide került. Nincs `println!`; `run()` a `MeasureOutcome`
  listát adja vissza. A CLI (`prediction_measure.rs`) csak nyomtat.
- [x] Bizonyíték: a `prediction-measure --from 2026-12-18 --to 2026-12-21
  --model-version dixon-coles-eb-v2-temp-opp-rho` teljes kimenete a
  refaktor előtt és után bájtra azonos (`diff` üres), a 8 `(piac, hash)` pár
  ugyanaz (1x2, away_clean_sheet, btts, dc, dnb, home_clean_sheet,
  odd_even, ou).
- [x] `cargo test -p football-measure` → 3 passed; `cargo fmt --all --
  --check` → 0; `cargo clippy --workspace --all-targets -- -D warnings` → 0.
- [ ] M2–M6: jelentés + tracing, worker-hívás, naplózás, ellenőrzés,
  launchd-döntés.

### 7.11 — M2: tracing a football-measure-ben (kész)

- [x] A crate naplóz: `info` a futás indulásakor és végén (piacok száma,
  `elapsed_ms`, ablak, verzió, `apply`), `debug` piaconként (minta,
  kiszűrve, Brier, bázis, piaci Brier, log-loss, top-1), `debug` a minta
  nélküli piacra. A `tracing` függőség hozzáadva a crate-hez.
- [x] Bizonyíték: `RUST_LOG=info` → 2 sor (`indul`, `kész … markets=8
  elapsed_ms=4029`); `RUST_LOG=debug` → 8 `piaconként kész` sor.
- [x] `RUST_LOG` nélkül a CLI stdout bájtra azonos a refaktor előtti
  kimenettel (`diff` üres), a 8 `(piac, hash)` pár ugyanaz.
- [x] `cargo test -p football-measure` → 3 passed; fmt → 0;
  clippy `--workspace --all-targets -- -D warnings` → 0.
- [ ] Megfigyelt korlát: a footballctl globális naplója stdoutra megy,
  ezért `RUST_LOG` beállítása mellett a napló a kimeneti adatok közé
  keveredik. Ez a szelet nem változtatta meg a CLI globális naplózását.

### 7.12 — M3: napi mérés a worker ciklusában (kész)

- [x] `rust/crates/worker/src/measurement.rs`: `MeasureConfig` (`MEASURE_*`),
  tiszta `plan()` őr (helyi 08:30, 20 órás újrafutás-védelem, gördülő 30
  nap), `latest_model_version()`, `maybe_run()` (`apply=true`).
- [x] `runner.rs`: a tick után hívja; a hiba `warn`, a ciklus folytatódik.
- [x] `Cargo.toml`: `football-measure` + `chrono-tz`.
- [x] Teszt: `cargo test -p football-worker --test measurement_schedule` →
  7 passed (téli/nyári helyi idő, 08:30 határ, 30 és 1 napos ablak,
  20 órás őr, `disabled`, egyedi `MEASURE_AT`).
- [x] A CLI kimenete bájtra azonos (`diff` üres), a 8 hash ugyanaz.
- [x] Az őr SQL-je a dev DB-n fut: legfrissebb verzió
  `dixon-coles-eb-v2-temp-opp-rho`; legutóbbi mérés 18:29 órával ezelőtt,
  tehát azonnal `AlreadyRan`, kb. 1,5 óra múlva esedékes.
- [x] `cargo fmt --all -- --check` → 0; `clippy` → 0; a daemon
  `--features obscura` buildje → 0 (telepítés nélkül).
- [ ] A `maybe_run` DB-ágát (tényleges írás) nem futtattam: az írás a dev DB-t
  módosítaná. Ellenőrizve csak az őr két lekérdezése.
- [ ] M4: hiba-throttle és a naplózás finomítása; M5: kapuk; M6: telepítés.

### 7.13 — M4: hiba-throttle (kész)

- [x] `FailureThrottle` a `measurement.rs`-ben: tiszta állapot, `allows()`,
  `record_failure()`, `clear()`. Hiba után 60 percig nincs újabb próba
  (`FAILURE_RETRY_MINUTES`); siker után a throttle törlődik. Folyamat-szintű
  `Mutex`, méreg (poison) esetén nem blokkol.
- [x] `maybe_run`: throttle-ellenőrzés a DB-munka előtt; hiba után
  `failure_record`, siker után `failure_clear`. Új eredmény: `Throttled`.
- [x] Teszt: `cargo test -p football-worker --test measurement_schedule` →
  9 passed (új: `a_failure_throttles_the_retry`, `a_success_clears_the_throttle`).
- [x] `cargo fmt --all -- --check` → 0; `cargo clippy --workspace
  --all-targets -- -D warnings` → 0 (egy `needless_borrow` hiba javítva);
  a daemon `--features obscura` buildje → 0.
- [x] A CLI kimenet továbbra is bájtra azonos.
- [ ] A throttle élő folyamatban (tick-hiba után) nem futott le; csak a
  tiszta állapot tesztelt.
- [ ] M5: kapuk és dokumentum-frissítés; M6: telepítés (külön döntés).

### 7.14 — M5: kapuk és dokumentum (kész)

- [x] `cargo test -p football-measure` → 3 passed.
- [x] `cargo test -p football-worker -- --test-threads=1` → minden cél zöld
  (15, 4, 9, 14, 16, 11, 8, 4, 15, 5, 5, 0 passed), `WORKER_EXIT=0`.
  Megfigyelés: párhuzamos futásnál (alapértelmezett threads) az
  `identity_e2e` DB-tesztjei megakadtak; `--test-threads=1` mellett 0,58 s.
- [x] `cargo test -p football-api --test model_diagnostics --
  --test-threads=1` → 4 passed.
- [x] `cargo fmt --all -- --check` → 0; `cargo clippy --workspace
  --all-targets -- -D warnings` → 0.
- [x] `./scripts/db-reset.sh` → 53 migráció lefutott; `./scripts/db-check.sh`
  → dev DB érintetlen (68 tábla, 7 szabály), teszt DB 0 üzleti és 0 worker sor.
- [x] `docs/operations/predikcio-meres.md`: új „Automatikus napi futás”
  szakasz (idő, ablak, verzió, dupla futás elleni őr, hiba-throttle, napló)
  és a `MEASURE_*` táblázat; a „kézi parancs” korlát helyett az új
  viselkedés. A szöveget visszaolvastam.
- [x] M6 (2026-12-22): build + `install-footballd-agent.sh`, a launchd-agent
  újraindult (PID 15219, indulás 09:22:09 helyi idő). A telepített bináris
  sha256-ja azonos a buildelttel
  (`8aba6313f3a6a8cf127f1cab9abd8a5df28d7a2d62a3f9a8dfe82666d8d2d51c`).
- [x] Élő API: `/v1/model/coverage?from=2026-12-21&to=2026-12-21` a 8 piac
  mezőjét adja (`pred_dc`, `pred_dnb`, `pred_odd_even`, `pred_home_clean_sheet`,
  `pred_away_clean_sheet`), tehát az új kód fut. A napló: `worker elindult`,
  60 s-es tickek hibák nélkül.
- [ ] Az első automatikus mérés még nem futott le: a 20 órás őr szerint a
  legutóbbi mérés 13:30:53Z-kor volt, tehát 09:30:53Z (10:30:53 helyi) után
  esedékes. Várható naplósor: `napi predikció-mérés kész`.
- [x] 2026-12-22 10:31:52 helyi: az első automatikus mérés lefutott.
  Napló: `napi predikció-mérés kész model_version=dixon-coles-eb-v2-temp-opp-rho
  date_from=2026-11-23 date_to=2026-12-22 markets=8 empty=0 elapsed_ms=12612`.
  8 új `analytics.measurement` sor (11-23 – 12-22). A további 60 s-es tickek
  nem ismételték (a naplóban 1 mérési sor), tehát a napi őr működik. A
  `/v1/model/markets` a 8 piacot az új ablakkal mutatja.
- [x] Az agent 09:46-kor újratelepítve (PID 24460, sha
  `87562d47…` = a friss builddel), így az őr javítása és az env-kezelés él.

### 7.15 — Code review + footballctl napló stderr-re (kész)

- [x] Friss szemű review a mai változásokon (measure crate, tracing, napi
  őr, throttle). Nyitott megfigyelések a checkpoint végén; kódjavítás
  egyikhez sem történt, mert a felhasználó csak a naplózást kérte.
- [x] `footballctl` naplója stderr-re került (`main.rs`
  `.with_writer(std::io::stderr)`).
- [x] Bizonyíték: `RUST_LOG` nélkül a stdout bájtra azonos (stderr 0 bájt);
  `RUST_LOG=info` mellett a stdout **továbbra is bájtra azonos**, a 2 naplósor
  a stderr-re ment; a 8 hash ugyanaz.
- [x] `cargo fmt --all -- --check` → 0; `clippy --workspace --all-targets
  -- -D warnings` → 0; build default és `--features obscura` → 0.

### 7.16 — Őr javítása üres futásra + env-kezelés (kész)

- [x] Üres futás: ha minden piac minta nélküli (vagy 0 jelentés készül), a
  mérés lefutottnak számít. `MeasureOutcome::Ran` új `empty` mezőt kapott;
  a memóriabeli `EMPTY_RUN_AT` időbélyeget a tiszta `latest_run(db, memória)`
  választja a DB-beli mellé (a későbbi nyer). A napló ilyenkor
  `napi predikció-mérés lefutott, nincs mérhető minta`.
- [x] `MeasureConfig::from_lookup(lookup)` tiszta parsolás (nincs `std::env`),
  a második érték a magyar figyelmeztetések listája. `from_env()` ezt hívja,
  és a figyelmeztetést folyamatonként egyszer naplózza (`WARNED`).
- [x] `MEASURE_ENABLED` kis- és nagybetűtől független (`FALSE`, `Off`, `No`
  is kikapcsol).
- [x] Teszt: `cargo test -p football-worker --test measurement_schedule` →
  14 passed (új: `an_empty_run_counts_as_ran`, `config_defaults_without_env`,
  `enabled_is_case_insensitive`, `invalid_time_and_window_fall_back_with_one_warning`,
  `valid_values_are_used`).
- [x] `cargo fmt --all -- --check` → 0; `clippy` → 0; daemon
  `--features obscura` build → 0.
- [ ] A telepített agent a 09:22-es binárist futtatja (sha eltér a friss
  buildtől), ezért a javítások élesben csak újratelepítés után élnek.

### 7.17 — Riasztás Brier-romlásra (kész)

- [x] `football-measure::alerts(&MeasureReport)` → `Vec<MarketAlert>`:
  `AlertReference::Baseline` ha `brier > brier_baseline`, `Market` ha
  `brier > brier_market`. Szigorú összehasonlítás, `MIN_ALERT_SAMPLE = 100`
  alatt nincs riasztás.
- [x] A worker a napi mérés után piaconként `warn` sort ír, és a `kész` /
  `nincs mérhető minta` info sor `alerts` mezőt kap.
- [x] Teszt: `cargo test -p football-measure` → 5 passed (új:
  `alerts_fire_when_worse_than_baseline_or_market`,
  `alerts_need_a_margin_a_market_reference_and_a_sample`).
- [x] `cargo fmt --all -- --check` → 0; `clippy` → 0.
- [x] A mai 11-23 – 12-22 ablakra a szigorú szabály 6 riasztást adna:
  1x2, btts, dc, dnb, home_clean_sheet, ou (mind a piaci Brierrel szemben);
  bázisnál rosszabb egyik piac sem, `odd_even`-nél nincs piaci minta.
- [x] 2026-12-22 10:39: agent újratelepítve (PID 40360, sha
  `e7785f6c…` = a friss builddel), tehát a riasztó kód él.
- [ ] A riasztás naplósora még nem látható: a mai mérés 10:31-kor lefutott,
  a 20 órás őr 2026-12-23 06:31:52-ig tart, a `MEASURE_AT` 08:30 miatt a
  következő napi mérés 2026-12-23 ~08:31 helyi időben várható. Várható
  napló: 6 `WARN napi mérés riasztás` sor (1x2, btts, dc, dnb,
  home_clean_sheet, ou) és `napi predikció-mérés kész … alerts=6`.

### 7.18 — MEASURE_ALERT_MARGIN (kész)

- [x] `football-measure::alerts(report, market_margin)`: a piaci Brierrel
  szembeni riasztás csak akkor szól, ha `brier - brier_market > margin`.
  `DEFAULT_ALERT_MARGIN = 0.02`. A bázis-összehasonlítás marad szigorú.
  Negatív vagy nem véges ráhagyás 0-ként viselkedik.
- [x] `MeasureConfig.alert_margin` a `MEASURE_ALERT_MARGIN` változóból
  (0–1; hibás érték = alap + figyelmeztetés). A `warn` sor `margin` mezőt
  is kap. A `MeasureConfig` `Eq` derive-ja kikerült (f64 mező miatt).
- [x] Teszt: `cargo test -p football-measure` → 6 passed (új:
  `market_alert_respects_the_margin`); `cargo test -p football-worker
  --test measurement_schedule -- --test-threads=1` → 15 passed (új:
  `alert_margin_parses_and_rejects_bad_values`).
- [x] `cargo fmt --all -- --check` → 0; `clippy` → 0.
- [x] A mai 11-23 – 12-22 ablakra 0.02 ráhagyás mellett 2 riasztás
  maradna: dnb (0.0378), home_clean_sheet (0.0525); bázisnál rosszabb
  egyik sem.
- [x] 2026-12-22 10:44: agent újratelepítve (PID 41838, sha
  `0873ddf0…` = a friss builddel): a ráhagyás és az 1-et elutasító
  szigorítás élesben van.
- [ ] A ráhagyás hatása a naplóban (2 riasztás a 6 helyett) a következő napi
  mérés után, 2026-12-23 ~08:31-től látható.

### 7.19 — MEASURE_ALERT_MARGIN tartomány egységesítése (kész)

- [x] A validáció most `0 ≤ érték < 1` (`0.0..1.0`), tehát az `1` (és `1.0`)
  érvénytelen: alapérték + figyelmeztetés. A doki táblázata és a riasztás
  bekezdése ugyanezt írja.
- [x] Teszt: `cargo test -p football-worker --test measurement_schedule
  -- --test-threads=1` → 15 passed (a teszt most `1`, `1.0`, `1.5`,
  `-0.1`, `abc`, `""` értékekre elutasítást és `0.99` elfogadást vár).
- [x] `cargo fmt --all -- --check` → 0; `clippy` → 0.

#### Review megfigyelések (prioritás szerint)

1. **Közepes:** ha mind a 8 piac minta nélküli (`Empty`), a futás nem ír
   sort, a napi őr `max(created_at)`-ja régi marad, ezért a mérés 60 s-enként
   újrafut (~11 s / kör). Javaslat: a „lefutott” állapot memóriabeli
   időbélyeggel is, ha 0 jelentés készült.
2. **Kicsi:** `MEASURE_ENABLED` csak kisbetűs `false`/`0`/`no` értéket vesz
   észre; `FALSE`/`Off` → engedélyezett.
3. **Kicsi:** hibás `MEASURE_AT` / `MEASURE_WINDOW_DAYS` esetén a `warn`
   minden körben (60 s) ismétlődik.
4. **Kicsi:** két `MeasureOutcome` típus él (worker döntés vs measure
   jelentés); a workeré `DailyMeasureOutcome` néven világosabb lenne.
5. **Kicsi:** `latest_model_version` `ORDER BY as_of DESC` döntetlennél
   nem determinisztikus (az API-ban is így van); `, model_version`
   tiebreak segítene.
6. **Info:** a kézi `prediction-measure --apply` is frissíti a
   `created_at`-ot, ezért aznapi automatikus futást elnyomhatja.
7. **Teszt-rés:** a `maybe_run` DB-ága és a `MeasureConfig::from_env`
   (közvetlen `std::env`) teszt nélkül van; lookup-closure-ra bontással
   tesztelhető lenne.

### Nem ellenőrzött (7.4)

- `--apply` még nem futott, tehát az `analytics.measurement` tábla nem
  tartalmaz új piacot; az API és a Modell oldal továbbra is 3 mért piacot mutat.
- A piaci ár (de-vig) a dc/dnb/odd_even/clean sheet piacokra az E3 feladata.

## 8. Handoff / következő döntési pont

- **SZELET:** Kitti Bot K1–K4 (döntés-magyarázat, tanulságok, fair edge,
  kísérleti piacok, Kitti Bot oldal design) — **ZÖLD** a fenti kapukkal.
- **MODELL OLDAL (M1–M4):** `rust/crates/api/src/routes/model.rs`,
  `rust/crates/api/tests/model_diagnostics.rs` (új), `ModelModels.swift`,
  `ModelPresentation.swift` (új) + tesztek, `ModelView.swift`, a modell-terv
  és ez a checkpoint.
- **VÁLTOZOTT:** `rust/crates/kittybot/src/{math,repository}.rs`,
  `apps/FootballApp/KittiBotView.swift`,
  `apps/FootballAppCore/Sources/FootballAppCore/KittiBotPresentation.swift`,
  a prezentációs tesztek, `rust/crates/kittybot/tests/settle_lessons.rs`
  (+ `Cargo.toml` dev-dependency), a felülvizsgálati terv és ez a checkpoint.
- **MÉRÉS-KITERJESZTÉS:** csak felmérés és terv készült
  (`docs/superpowers/plans/2026-12-21-meres-kiterjesztese-9-piacra.md`);
  kód nem változott, a 6 piac mérése továbbra sem fut.
- **KÖVETKEZŐ DÖNTÉSI PONT:** K5 (teljes app design) külön program;
  a daemon újratelepítése külön döntés; a K3 éles mérése az első
  experiment-napon; a kezelőfelület alsó részének kézi ellenőrzése egy
  olyan napon, ahol van szelvény.

## 9. Forebet → FootballResearch → v2 integráció (2026-12-21)

Terv: `docs/superpowers/plans/2026-12-21-forebet-research-integracio.md`;
design: `docs/superpowers/specs/2026-12-21-forebet-research-integracio-design.md`.

### Elvégzett munka

- **FootballResearch bridge**: `docs/forebet_source.py` + `docs/forebet-import.py`
  (forebet.db read-only; budapesti kickoff-dátum szerinti kosár; napi
  `raw/forebet-day.json`; 10 piac egységes `markets` a `market_picks`/`hits`
  precedenciával; idő/flag mezők; `refresh_day` minden api-exportnál).
- **Research merge** (`docs/api-export.py`, backup `.bak-20261221-forebet`):
  ország- és dokumentált verseny-alias mapping
  (`docs/forebet-competition-aliases.json`), meccs-egyeztetés a meglévő
  fixture/gender szabályokkal, stabil uid link-térkép
  (`YYYY/MM/DD/forebet-links.json`), státusz/eredmény mátrix
  (`forebet_result_conflicts`), `forebet_unresolved`, `no_result → unknown`
  stale kezelés, `source_ids.forebet`/`coverage.forebet`, attribution, top-level
  `forebet` blokk + hiánypótlás a meglévő szekciókba (forma, H2H, sérültek,
  tabella/standings, események, időjárás, venue; az `odds` érintetlen).
  `docs/api-schema.py` (backup `.bak-20261221-forebet`) bővítve.
- **v2**: migráció `0053_match_insight_forebet.sql`
  (`fact.match_insight.forebet jsonb`); `research_insight::SECTIONS` +
  `insight_payload` + `link_payload`; `match_insight` upsert/fetch_json;
  `dedupe.rs` insight-átmozgatás; `match_insight_import` minden napi detail
  JSON-t feldolgoz; kliens `ForebetInsightModels` + `ForebetPresentation` +
  `MatchInsight.forebet` + `ForebetInsightView` a pre-match szekcióban,
  `sourceLabel("forebet")`, `MarketDisplay` forebet kulcsok.
- **Adat**: FootballResearch export 12-18…12-22:
  - 12-18: 230 meccs (forebet 206, forebet-only 94, 1 unresolved, 0 conflict)
  - 12-19: 846 meccs (forebet 715, forebet-only 321, 6 unresolved, 4 conflict)
  - 12-20: 667 meccs (forebet 631, forebet-only 309, 0 unresolved, 2 conflict)
  - 12-21: 105 meccs (forebet 89, forebet-only 41)
  - 12-22: 88 meccs (forebet 82, forebet-only 48)
  - `api-schema.py --validate`: **16645/16645** dokumentum átmegy.
  - v2 12-20: 403 → **650** kanonikus meccs; 290/309 forebet-only
    materializálódott; `fact.match_insight.forebet` 523 meccsen (627 insight
    sorból); a hiányzó 19 forebet meccs oka a meglévő identitás-szabály:
    forebet-csapat fuzzy/többjelölt review-ban (22 fuzzy + 4 multiple
    pending review a 12-20-i futás idején), a meccs a review döntéséig kimarad.
    3 v1 `date_only` placeholder + forebet pár a `dedupe variants
    --allow-loose --cross-competition --apply`-jal merge-elve (3 merge).
  - v2 12-20 `integrity`: **OK — de ADATHIÁNY** (0 cross-source, 0 same-pair
    azonos napon, 0 azonos pillanat, 25 lejárt scheduled, 0 lezárt eredmény
    nélkül, 2532 withheld gate, 0 failed job). `dedupe matches/variants/
    fixtures` 12-20: 0 további duplikátum.
  - 12-18/19/22 v2 backfill jobok a futó daemonon még feldolgozás alatt
    (a backfill-day 10 perces várakozása a 12-20-nál lejárt, a job folytatódott
    és befejeződött; a scriptet kézzel folytattuk: match-insight-import).
- **Teszt / ellenőrzés**:
  - [x] research unittest: `docs.test_forebet_source` 6, `..._merge_helpers` 5,
    `..._daily_merge` 10, `..._detail` 4 → **25 passed**.
  - [x] `cargo fmt --all --check` tiszta; `cargo clippy --workspace
    --all-targets -- -D warnings` tiszta; `cargo test --workspace --
    --test-threads=1` (`.env` betöltve) → **EXIT=0**.
  - [x] `./scripts/check-foundation.sh` (db-reset után) → **exit 0**.
  - [x] Swift Core `swift test` → **226 swift-testing** + ForebetInsightTests
    5 XCTest zöld; `xcodebuild test -only-testing:FootballAppTests` →
    **162 teszt, 0 bukás** (`TEST SUCCEEDED`).
  - [x] Új footballd példány izolált HOME-mal, 127.0.0.1:49373-on (a futó
    launchd daemon érintése nélkül): `GET /v1/match/{id}` a
    Stellenbosch–Mamelodi meccsre `insight.forebet`-et ad (11 piac, 4 forma
    blokk, 22 H2H sor, tabella, sérült); `GET /v1/day/2026-12-20` → 620
    publikálható meccs (a napi feed nőtt, a forebet-only sorok megjelennek).

### NEM ELLENŐRZÖTT / nyitott

- A futó launchd `footballd` még a régi bináris: a live 49372 API nem ad
  `insight.forebet`-et, amíg a daemon nincs újratelepítve/restartolva (külön
  döntés). Ezért a **valódi macOS app képernyős ellenőrzése nem történt meg**;
  az app build + unit tesztek zöldek, az API-t izolált új footballd-del
  ellenőriztük.
- 12-18/12-19/12-22 v2 backfill jobok a daemonon feldolgozás alatt; ezek
  lefedettsége és integritása a jobok befejezése után ellenőrizendő.
- 26 forebet-csapat pending review-ban (22 fuzzy, 4 többjelölt) → 19 forebet
  meccs még nem kanonikus a v2-ben; a döntés a meglévő review-folyamaté.
- A visszatöltött napok forebet tippjei `prediction_captured_after_kickoff=true`
  jelölést kapnak; as-of kalibrációs mérésre nem használhatók, mérés nem készült.
- `scripts/backfill-day.sh` 10 perces worker-várakozása nem elég egy 600+
  meccses forebet naphoz (a job tovább fut); a script jövőbeli használatához
  hosszabb timeout vagy inkább közvetlen job-várakozás javasolt.
### 9.1 Független review és javítás (2026-12-21)

A friss reviewer **BLOCK** verdiktje után egy javító kör készült (RED→GREEN
tesztekkel); a 9. szakasz fenti számait a 9.1-es végleges számok váltják:

- **C1 korosztály-guard**: a forebet matching (`_age_group_mismatch_row`)
  kizárja a senior ↔ U19/U23/Primavera párosítást; a gyenge 1 órás
  másodlagos szabály forebetnél nem él (`_forebet_same_fixture`), csak a
  mindkét oldalon ≥0,82 hasonlóság vagy a szigorú alias-szabály. A 12-19-i
  téves U19→senior merge-ek (Palermo U19, Padova U19, Perugia U19) megszűntek,
  a senior sorok forebet blokkja a helyes senior forebet meccsé; a 3 U19 meccs
  külön `forebet:<id>` sorként és kanonikus meccsként él.
- **I1/I2/I6**: ambiguous forebet sor nem kerül be új sort a jelöltek mellé;
  a link-térkép csak bővül (kulcs nem íródik át, eltűnő cél → unresolved,
  nincs új sor); két forebet sor nem claimelheti ugyanazt a meglévő sort
  (`claimed`, reason a `forebet_unresolved`-ben). A link-térkép kulcsa a bare
  forebet `match_id` (dokumentált).
- **I3**: uid-stabil sor megőrzi a forebet `detail_status="ok"`-t, a
  `detail_uid` alól olvassa az oddsot/raw detailt, és a `source_ids.livescore`
  a `detail_uid`-ből jön; normál merge-nél is `detail_status="ok"` lesz, ha a
  forebet detail megvan.
- **I4**: a `market_picks` a hivatalos a `pick`/`prob_split`/`predicted_score`
  körben (a detail csak fallback); a `"-"`/`"_"` placeholderek `null`-lá
  válnak. A 12-22-i `ou25 [100,0]` hiba megszűnt (pick-row 55/45).
- **I5**: a H2H `computed_summary`/`streaks` `_team_key`-alapú névegyeztetést
  használ; ha egy sor sem egyezik, `null` (nem hamis `[0,0,0]`).
- **I7**: a snapshot a forebet.db saját duplikátumait kiszűri
  (`dropped_duplicates`: 12-20: 2512076/2512168 párból 1 eldobva; 12-18:
  2568294/2568607 párból 1 eldobva), így a napi kimenetben 0 forebet-duplikátum.
  A snapshot `SNAPSHOT_VERSION=2`-t hordoz, a `refresh_day` verzióváltásnál
  újragenerál.
- **I8/M5**: a kliens `marketSummary` kiírja a tényleges értéket
  (`talált · 2-1` / `nem talált · 0-1`), a szám-formázás 2 tizedesig trimmingel.
- **M1**: ismeretlen típusú vagy perc nélküli forebet esemény kimarad.
- A stale `deep_merge`-ből maradt `source_ids.forebet` a napi kimenetben
  nullázva (ha a sor nem forebet-forrású).

Végleges mért állapot (javítás után, link-térkép újragenerálva):

- Research napi sorok: 12-18 **238** (forebet 205, forebet-only 102, unres 1,
  conf 0); 12-19 **865** (719/340, unres 5, conf 1); 12-20 **680**
  (630/322, unres 0, conf 1); 12-21 **114** (89/50); 12-22 **92** (82/52).
  Forebet-duplikátum a kimenetben 0/nap; stale `source_ids.forebet` 0;
  `api-schema.py --validate`: **16700/16700**; research unittest: **35 passed**.
- v2 kanonikus meccs: 12-18 **212** (144→212), 12-19 **821** (533→821),
  12-20 **651** (403→651), 12-21 **107** (74→107), 12-22 **89** (26→89).
  `fact.match_insight.forebet`: 12-18 153, 12-19 688, 12-20 521 (629 insight
  sorból), 12-21 69, 12-22 77.
- forebet-only materializálódás: 93/102, 322/340, 304/322, 43/50, 50/52;
  a kimaradók a meglévő identitás-review miatt (57 pending: 51 fuzzy,
  5 többjelölt, 1 foreign_entity_in_domestic_context).
- `dedupe variants --allow-loose --cross-competition --apply`: 12-19 5 merge
  (4 JFL + FAR Rabat v1 placeholder pár), 12-20 3 merge (JFL v1 placeholder);
  utána `dedupe variants` dry-run 0 naponta.
- `integrity` 12-18…12-21: **OK — de ADATHIÁNY** (0 cross-source, 0 azonos
  csapatpár azonos napon/pillanatban, 0 lezárt eredmény nélkül; lejárt
  scheduled 4/7/24/1, withheld 2532); 12-22: **OK**.
- Új javítás-tesztek: research 10 új regressziós teszt (összesen 35); Swift
  ForebetInsightTests bővítve (5 XCTest), `check-swift.sh` 226 swift-testing
  zöld.

### 9.2 Daemon-telepítés, review-lezárás és appos ellenőrzés (2026-12-21 este)

- **Daemon + CLI telepítés** (a futó launchd agent frissítése, felhasználói
  kérésre): `cargo build -p footballd --features obscura` →
  sha256 `7cf534ccdcb3b6940b1ad9a1d58523c93a2a38ee398a27e16d4730664846da2e`;
  `cargo build -p footballctl` → sha256 `d788c14f3816e32ebf9e3eff5ba085c9ed9b4bf22ccac95653cd9549c689ddd4`.
  Backup: `footballd.bak-20261221-1500` (`ca9b5e24…`),
  `footballctl.bak-20261221-1500` (`1e9375de…`). Telepítve az
  `agent/bin/` alá, `launchctl kickstart -k gui/$UID/hu.bandi86.football.v2`
  → exit 0, pid 60718, `GET /v1/health` 200.
  - [x] Live API: `GET /v1/match/01a26449-…` (Stellenbosch–Mamelodi) →
    `insight.forebet` (11 piac, 4 forma blokk, 22 H2H sor, tabella, sérült);
    `GET /v1/day/2026-12-20` → 622 meccs.
  - [x] `research.rs`: a `u23` bekerült a youth névmarkerek közé
    (`team_context_with_name`/`team_context`); teszt
    `u23_team_name_is_youth_context` zöld; fmt/clippy tiszta; a két U23
    forebet csapat (Aston Villa U23s, West Brom U23s) youth kontextussal
    oldódott fel, majd `identity merge-team --via-alias --apply`-jal az
    Aston Villa U21 / West Brom U21 entitásba olvadt (1-1 meccs, 0 duplikátum).
- **Review-lezárás** (57 research pending review → **0**):
  - 48 approve (név-variáns / ismert azonos klub; pl. Al Ahli Manama→Al Ahli,
    Celta de Vigo B→Celta Fortuna, GD Chaves B→Chaves II, Dubba Al Fujairah→
    Dibba Al Fujairah, SG Sonnenhof→Sonnenhof Großaspach, Dong Thap FC→
    Đồng Tháp, ISPE/Police Tero/Uttaradit/Waterhouse FC→a nagyobb entitás),
  - 7 approve-create (külön csapat: Hoffenheim II W, Hapoel Ihud Bnei Jatt,
    Ittihad Al Ramtha, Real Unión II, Santa Clara II, SS Reyes II,
    UCAM Murcia B), 2 reject (U23s, majd youth kontextussal újraoldva és
    merge-elve), 1 további Al Hilal Al Sudani (SD) approve a sudani entitásra.
  - 5+1 `forebet-review-fix` / `forebet-alhilal-fix` discovery job a friss
    daemonnal; utána `match-insight-import --from 2026-12-18 --to 2026-12-22
    --apply` → **2134** insight sor írva.
  - [x] Minden forebet-only meccs kanonikus: 12-18 102/102, 12-19 340/340,
    12-20 322/322, 12-21 50/50, 12-22 52/52 (a DB-ben 1-1 extra forrás-ref a
    korábban merge-elt duplikátumokra mutat, ugyanarra a kanonikus meccsre).
  - [x] Végső v2 kanonikus meccs: 12-18 **220**, 12-19 **836**, 12-20 **664**,
    12-21 **112**, 12-22 **90**. `fact.match_insight.forebet`: 162 / 704 / 540 /
    75 / 79 (a 12-19-i 1 duplikátum-merge után). Pending research review: **0**.
  - [x] `integrity` 12-18…12-22: **OK — de ADATHIÁNY** (12-22 OK; 0 cross-source,
    0 azonos csapatpár azonos napon/pillanatban, 0 failed job); a 12-19-i FAR
    Rabat duplikátum a `dedupe variants --allow-loose --cross-competition
    --apply`-jal merge-elve.
- **Valódi macOS app ellenőrzés**:
  - `scripts/install-football-app.sh` → BUILD SUCCEEDED, app telepítve;
    a kliens újraindítva; 2026-12-21, Chinland FC–Shan United meccs
    részletező → Pre-match fül → „Forebet előrejelzés” kártya látszik:
    „Forebet · rögzítve 2026.12.21. 10:47”, „Nem ellenőrzött előrejelzés”,
    PIACOK (1X2: Tipp 2 · 12/17/1 · várható 1-2 · Forebet szorzó 1.11,
    Pontos eredmény, Over/Under 2.5 …). Képernyőmentés: `/tmp/forebet-prematch.png`.
  - [x] `db-reset.sh` + `db-check.sh`: dev OK, teszt DB 0 üzleti sor.

### Visszaállítás

- FootballResearch: `docs/api-export.py.bak-20261221-forebet`,
  `docs/api-schema.py.bak-20261221-forebet`; a `raw/forebet-day.json` és
  `forebet-links.json` fájlok törölhetők, `api/v1` a régi scripttel
  újragenerálható.
- v2: `ALTER TABLE fact.match_insight DROP COLUMN IF EXISTS forebet;` és a
  szelet commitjának revertje; a forebet-only új sorok listázhatók
  (`identity.source_entity_ref` source=`research`, `source_entity_id` like
  `forebet:%`), eltávolításuk külön auditált lépés.
