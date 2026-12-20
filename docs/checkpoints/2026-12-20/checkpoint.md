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
