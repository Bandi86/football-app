# 2026-12-20 — Meccs-részletező javítás és átrendezés (Kispest–Győr tabella)

## 1. Induló állapot

- Git: `main` @ `a037bb4`; a nap elején 10 nem követett SQL script a
  `scripts/archive/2026-12/` alatt (a 12-20-i hajnali rutin maradéka, nem ez a szelet).
- A felhasználói jelzés: a meccs-részletező oldal zsúfolt és hibás; az NB I
  2026-12-20-i Honvéd (Kispest-Honvéd) – Győri ETO meccsen a **Tabella adat hibás**,
  és az egész oldal átrendezést kér.
- Mért gyökér okok:
  1. a tabella csak a `round_label`-lel jelölt meccseket számolta; az NB I
     2026/27-ben 19 lezárt meccsnek nincs címkéje (v1-import), így hiányoztak;
  2. két klub duplikált entitáson élt: `Honvéd` vs `Kispest-Honvéd`, és
     `Puskás` vs `Puskas FC Academy` / `Puskás Akadémia` — a tabella 14 sort
     mutatott 12 helyett, a Honvéd 1 meccsel szerepelt;
  3. a `dc` (kétesély) piac overroundja és valószínűségei rosszul számolódtak
     (a három nem kizáró kimenetel összegét 1-nek véve: 126,1% overround);
  4. a H2H BTTS%/O2.5% százalékpontot még 100-zal szorozta (4000%);
  5. a részletező tetején dupla kontextus-sáv, fix magasságú, levágott
     KPI-kártyák, szekciócímek nélküli összefolyó blokkok és szűk
     piac-sorok (függőlegesen tördelt „nincs piaci összevetés”).

## 2. Elvégzett javítások

### 2.1 Backend

- `fetch_competition_standings`: a `labelled` szűrő törölve — minden érvényes,
  lezárt szezonmeccs számít, akkor is, ha a `round_label` hiányzik.
- `standings_slice`: legfeljebb 20 csapatos liga teljes tabelláját adja vissza
  (nincs kimaradó helyezés a két csapat között); nagyobb ligánál marad a
  két csapat környéki szelet.
- `match_analysis`: új `market_probability_and_overround` — a kétesély
  (dc) piacnál a félösszeg a normáló és az overround alapja (3 kimenetel
  esetén); hiányos dc-csoportnál `None`, nem kitalált szám.
- Tesztek: `standings_include_finished_matches_without_round_label`,
  `small_league_returns_the_full_table`, `large_league_slice_covers_both_teams_neighbourhoods`,
  3 új `probability_tests` (dc félösszeg, exkluzív piac, hiányos dc).

### 2.2 Adat (auditált entitás-merge-ek, `--apply`)

- `Honvéd ← Kispest-Honvéd` (2 meccs, 3 alias, 2 ref)
- `Puskás ← Puskas FC Academy` (2 meccs, 3 alias, 1 eldobott, 3 ref)
- `Puskás ← Puskás Akadémia` (1 meccs, 2 ref)

Mind a `footballctl identity merge-team --via-alias` útján, archívum:
`ops.entity_merge_archive`; `merge utáni duplikált meccsek: 0`.

Mért NB I 2026/27 tabella a merge + query-javítás után: 12 csapat,
Győri ETO 2. (18 meccs, 34 pont), Honvéd 9. (17 meccs, 17 pont);
a mai `Honvéd – Győri ETO` API-válasz: `home_position 9`, `away_position 2`,
`table_slice` 12 sor, `dc` overround 13,06%, `market_probability`
(1X 57,8%, 12 73,1%, X2 69,1%).

### 2.3 Kliens (meccs-részletező)

- `MatchDetailContent`: a dupla kontextus-sáv törölve; minden szekció (az
  Áttekintés kivételével) nagy, ikonos címet kap; a Tabella-kártya teljes
  szélességben, a verseny/szezon megnevezésével jelenik meg; az üres állapot
  címe „Nincs adat” (nincs dupla cím).
- `MatchDetailWidgets/StandingsSlice`: teljesebb, olvasható tabella — GÓL
  (lőtt:kapott) oszlop, színes gólkülönbség, a két érintett csapat színes
  sávval/háttérrel, soronkénti akadálymentes összefoglaló.
- `MatchDetailHero`: nagyobb címer, helyezés-pirula és Elo-pirula, törhető
  csapatnév, a kezdés nem ismétlődik a lejátszatlan meccsnél, egységesebb
  keret.
- `ReformMatchKpiStrip`: nincs fix 84 pt-os magasság/levágás; a magyarázó
  sorok két sorig törhetnek; a csapatnevek zsugorodnak; a tabella-kártya
  külön sorban mutatja a két helyezést; a BTTS% helyes formázást kapott.
- `ReformComponents`: a piac-kártyák rács-minimuma 340 pt; a kimenetel-sor
  kompakt (modell „–” ha nincs modell, piac %, legjobb odds, rövid edge
  chip; nincs függőleges szövegtördelés); a modell-eltérés fejléc magyar.
- `MatchDetailSheet`: a fejléc cím nagyobb, egyszerűbb tipográfia.
- `PrematchBlocks/IntroBlock`: bevezető hiányában nincs ismételt meccs-fejléc.
- `AnalysisContextFacts` + `AnalysisDisplay.percentPoints`: a H2H BTTS%/O2.5%
  nem szorzódik 100-zal (40% → nem 4000%).
- `TeamMetricsView`: „Advanced csapatmetrikák” → „Fejlett csapatmutatók”.

## 3. Futtatott ellenőrzések

- [x] `./scripts/check-foundation.sh` → **exit 0** (a teszt-DB
  `db-reset.sh`-val ürítve; `cargo fmt --check`; domain+storage tesztek
  egy szálon zöldek; clippy `-D warnings` zöld).
- [x] `cargo test -p football-storage --test competition_query -- --test-threads=1`
  → 7/7 zöld (ebből az új címke nélküli teszt).
- [x] `cargo test -p football-storage --test match_detail_extras -- --test-threads=1`
  → 2/2 zöld.
- [x] `cargo test -p football-storage --lib table_slice_tests` → 3/3 zöld.
- [x] `cargo test -p football-storage --lib probability_tests` → 3/3 zöld.
- [x] `cargo clippy -p football-storage --all-targets -- -D warnings` → exit 0.
- [x] `swift test` (`apps/FootballAppCore`) → **226 teszt / 36 suite zöld**.
- [x] `xcodebuild test -only-testing:FootballAppTests` → **160 teszt, 0 bukás**.
- [x] `./scripts/install-football-app.sh` + `./scripts/install-footballd-agent.sh`
  (helyi app és daemon újraépítve/telepítve), `/v1/health` 200.
- [x] Élő API: `/v1/match/01a29226-77e8-7706-960d-8f1cc96d9054` →
  Honvéd (9.) – Győri ETO (2.), 12 soros NB I tabella.
- [x] Valódi macOS kliens: a meccs megnyitva, Áttekintés / Elemzés /
  Statisztika nézet képernyőmentése ellenőrizve; a tabella 12 soros és
  helyes, a két csapat kiemelt, a BTTS 40%, a kétesély overround 13,1%.

## 4. NEM ELLENŐRZÖTT

- A többi meccs-részletező szekció (Események, Felállás, Lövések, Odds,
  Research) és a keskeny ablakú sheet-változat kézi ellenőrzése.
- A UI-tesztek (`./scripts/run-ui-tests.sh`) nem futottak (TCC/automation
  engedély kell hozzá); az AX-azonosítók megmaradtak.
- `footballctl audit --from 2026-12-20 --to 2026-12-20` 11 találatot mutat
  (túlnyomórészt a hajnali research napi duplikátumok, pl. USM Alger,
  UTA Arad, Zakynthos), ezek nem ehhez a szelethez tartoznak.

## 5. Visszaállás

- Kód: `git revert` az erre a szeletre készülő commitra.
- Adat: a 3 entitás-merge visszafordítható az `ops.entity_merge_archive`
  payloadból (survivor/duplicate entitás, mozgatott meccsek/aliasok/refek).
- Daemon/app: a korábbi bináris visszatelepíthető a repó előző commitjából
  (`install-footballd-agent.sh`, `install-football-app.sh`).

## 6. Handoff / következő döntési pont

- **SZELET:** meccs-részletező javítás + átrendezés (NB I tabella gyökér
  javítás, kétesély-számítás, kliens átrendezés) — **ZÖLD**.
- **VÁLTOZOTT:** 15 kód- és tesztfájl (lásd git diff), ez a checkpoint;
  3 auditált entitás-merge az adatbázisban; a helyi app és daemon újraépítve.
- **KÖVETKEZŐ DÖNTÉSI PONT:** a többi részletező-szekció (Odds/Research/
  Felállás/Lövések) vizuális ellenőrzése és a keskeny ablakú nézet; a napi
  research duplikátumok (11 találat) rendezése külön rutin.

## 7. Utólagos javítás — NB I tabella hitelesítés (2026-12-20, felhasználói jelzés)

A felhasználó képernyőmentése a 2026/27-es NB I tabellát mutatta; jelezte,
hogy a tabella hibás / „nincs kalibrálva”, és csapat is hiányozhat. Vizsgálat:

- **A képen látható sorok száma valós, de a sorrend hibás:** a képen Paks
  (27 pont, +2) megelőzi a Vasast (+6) és az Újpestet (+3), az MTK (-14)
  a Kisvárdát (-6) — ez győzelemszám szerinti rendezés, nem a hivatalos
  pont → gólkülönbség → lőtt gól sorrend. A mieink (API) jó sorrendben adják.
- **A korábbi javításom túl sokat számolt:** a 2026-11-18-i Ferencváros–
  Győri ETO 0–3 nem hivatalos NB I-meccs. Egy 2026-11-18-i `tipplap`
  felvitel volt, amit 11-21-én `manual-ui` eredménnyel zártak le; a
  hivatalos 2026/27-es NB I sorsolás 198 aktív meccse (12 csapat × 33)
  nem tartalmazza (Fradi–Győr hivatalos: 09-03 Győr–Fradi 0–3, 11-21
  Fradi–Győr 1–3, 03-13 Győr–Fradi). Ez a sor Fradit 19, Győrt 18
  meccsesre és Győrt 34 pontosra (2. hely) torzította — ezért volt rossz
  az első javítás utáni állapot.
- **Hiányzó csapat osztálya:** a tabella csak azokat a csapatokat mutatta,
  amelyeknek volt érvényes lezárt eredménye; ha egy csapatnak még 0 lezárt
  meccse volt, kimaradt (pl. több ligában). Mostantól a szezon sorsolásában
  szereplő összes csapat bekerül (0 lejátszott meccsel, 0 ponttal a végén).
- **Elavult pozíciók a napi listában:** a `fetch_day` a `core.standing`
  research-pillanatképből vette a helyezést (NB I: 2026-11-27..29-i
  állapot, Győr 1. hely), miközben a meccs-részletező már számolt tabellát
  használt. Most a napi lista is a lezárt szezonmeccsekből számol, ugyanazzal
  a szabállyal, csak a nap ablakában érintett verseny-szezonokra.

### 7.1 Elvégzett változtatások

- Adat: `scripts/archive/2026-12/2026-12-20-nb1-manual-extra-match-cancel.sql`
  (`-v apply=true`) → a 11-18-i meccs `canceled`, `match_result` törölve,
  `ops.audit_event` (`match_cancel_manual_duplicate`, `old_row` +
  `old_result`). Aktív NB I-meccs: **198**. Visszaállítás:
  `scripts/archive/2026-12/rollback-2026-12-20-nb1-manual-extra-match-cancel.sql`.
- `fetch_competition_standings`: a szezon összes csapata a sorsolásból
  (`season_teams` + `LEFT JOIN standing_calc`, `COALESCE`), canceled
  továbbra sem számít, rendezés pont → gólkülönbség → lőtt gól → név.
- `fetch_day`: `day_window` + `season_positions` CTE a lezárt eredményekből;
  a `core.standing` joinok törölve.
- Tesztek: `standings_include_zero_played_teams_and_ignore_canceled_results`,
  `standings_tiebreak_uses_goal_difference_not_wins`; a `day_row_includes_display_fields`
  most a számolt pozíciót (1/2) várja a tárolt 8/6 pillanatkép helyett.

### 7.2 Hitelesített NB I 2026/27 tabella (API, 2026-12-20)

| # | Csapat | M | GY | D | V | LG:KG | GK | P |
|---|---|---|---|---|---|---|---|---|
| 1 | Ferencváros | 18 | 10 | 6 | 2 | 30:14 | +16 | 36 |
| 2 | Debrecen | 18 | 9 | 5 | 4 | 38:26 | +12 | 32 |
| 3 | Győri ETO | 17 | 8 | 7 | 2 | 31:20 | +11 | 31 |
| 4 | Vasas | 18 | 7 | 6 | 5 | 31:25 | +6 | 27 |
| 5 | Újpest | 18 | 7 | 6 | 5 | 30:27 | +3 | 27 |
| 6 | Paks | 18 | 8 | 3 | 7 | 34:32 | +2 | 27 |
| 7 | Puskás | 17 | 8 | 1 | 8 | 24:25 | -1 | 25 |
| 8 | Zalaegerszeg | 17 | 5 | 3 | 9 | 21:27 | -6 | 18 |
| 9 | Honvéd | 17 | 4 | 5 | 8 | 19:28 | -9 | 17 |
| 10 | Kisvárda | 17 | 3 | 7 | 7 | 15:21 | -6 | 16 |
| 11 | MTK | 17 | 4 | 4 | 9 | 23:37 | -14 | 16 |
| 12 | Nyíregyháza | 18 | 4 | 3 | 11 | 23:37 | -14 | 15 |

Független egyezés: a nyilvános 2026/27-es NB I tabellák (PitchLab, Tribuna,
MatchPulse, nb1.hu 18. forduló előtti állás) ugyanezeket a számokat adják;
a 12 csapatos mezőny teljes (nincs hiányzó csapat).

### 7.3 Futtatott ellenőrzések

- [x] `cargo fmt --all --check` → 0.
- [x] `cargo clippy -p football-domain -p football-storage --all-targets -- -D warnings` → 0.
- [x] `cargo test -p football-storage --test competition_query -- --test-threads=1`
  → **9/9 zöld** (2 új teszt).
- [x] `cargo test -p football-storage --test day_query -- --test-threads=1` → **8/8 zöld**.
- [x] `cargo test -p football-storage --lib table_slice_tests` → **3/3 zöld**.
- [x] `cargo build -p footballd --features obscura` → 0; `install-footballd-agent.sh` → 0,
  `/v1/health` 200.
- [x] API: `/v1/competition/01a1ed5a-eb3f-73b3-9770-6f2dac1a74e4?date=2026-12-20`
  → 12 sor, fenti táblázat, 0,25 s.
- [x] API: `/v1/day/2026-12-20` → 0,27 s; Honvéd 9. – Győri ETO 3.;
  Kisvárda 10. – MTK 11.; `include=all`: Puskás 7. – Zalaegerszeg 8.
- [x] API: `/v1/match/01a29226-77e8-7706-960d-8f1cc96d9054` → Honvéd 9. – Győri ETO 3.,
  12 soros `table_slice`.

### 7.4 NEM ELLENŐRZÖTT

- A közös teszt-DB-t egy párhuzamos `cargo test --workspace` folyamat fogta
  (advisory lock), ezért a fenti tesztek külön, ideiglenes adatbázison
  (`football_v2_test_buffy`, utána törölve) futottak; a teljes
  `check-foundation.sh` / `cargo test --workspace` ebben a körben nem futott.
- A kliens ablak képernyőmentése ebben a körben nem készült (a kód nem
  változott, csak a daemon API-válasza); a felhasználó által küldött képen
  látható felület nem a repó klienséé (ratingsávok/formapöttyök/zónacímkék
  nincsenek benne a kliensben) — annak rendezését a saját frontendjében kell
  javítani, az API mostantól a helyes sorrendet és pozíciókat adja.
