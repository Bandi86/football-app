# Kitti Bot — Astra-javaslatok átvétele és a mért gyökérok javítása

Státusz: elfogadott terv (2026-12-15)
Szerző: Hermes + Bandi
Forrás: ChatGPT shared chat „Sportfogadás automatizálása”
(`https://chatgpt.com/share/6b21164a-6aa4-83ed-9cd3-beb504fbe3f5`), 2026-12-15.

## 1. Mit mond Astra, és mi az, amit MÁR ÚGYIS csinálunk

| Astra javaslat | Kitti Bot állapota 2026-12-15 | Teendő |
|---|---|---|
| Ne minden nap fogadj: 0 fogadás is hivatalos döntés | `status=no_bet`, `generate` EXIT=0, 0 szelvény | kész |
| Solo az alap, kombinált külön mérve | `kind=core/experiment`, `theme`, `settlement_leg` | kész |
| Ne a találati arányt maximalizáld, hanem az EV-t | `edge = p_cal - 1/odds`, Kelly-tét | kész |
| Fractional Kelly, nincs chase, nincs veszteség utáni tétnövelés | `KELLY_FRACTION=0.20`, `stake_multiplier` csak csökkent | kész |
| Ne a Hermes legyen a döntéshozó; a predikció determinisztikus | `analytics.prediction` (dixon-coles-eb-v1), a bot csak SQL-t olvas | kész |
| Napi/összesített kockázati limitek, leállás elavult adatnál | `exposure_cap`, `stake_multiplier`, `fresh_hours` | kész |
| Teljes naplózás, reprodukálható döntés | `pick_day.notes`, `pick_leg.reason`, `rule_version` | kész |
| Ne a napi 15 000 Ft-ból indulj; a bankroll és a volumén a kérdés | `docs/STRATEGIA-20261214.md`, `UT-A-33-DOLLARNAPHOZ.md` | részben |
| **A modell legyen kalibrált, és a piaccal versenyezzen (Brier)** | kalibráció kész; **de a piac-Brier mérés OU/BTTS-re a saját Brier-t másolja** | **javítandó** |
| **A value a de-vig FAIR valószínűséghez mérendő, nem a nyers 1/odds-hoz** | **a bot `p_cal - 1/odds`-ot használ (overround ≈ 9–11%)** | **javítandó** |
| A predikció és a fogadás között a modell-vs-piac mérés döntsön | `apply_measurement_safety_gate` csak 1X2-re kap valós piac-Brier-t | a fair-edge javítással együtt |

## 2. A mért gyökérok (2026-12-15, olvasó SQL)

### 2a. A piac-Brier az OU/BTTS sorokon nem piac, hanem a modell saját Brier-e

`analytics.measurement`: 235 sorból 157-nél `brier == brier_market` bitre azonos.
A `footballctl prediction-measure` a `market_probs`-t csak `1x2`-re tölti
(`prediction_measure.rs`: „az OU/BTTS záró piaca nincs a mintában, ezért ott None”),
de a `report_and_store` a hiányzó piaci értéket **a modell Brier-jével helyettesíti**
(`market_brier = if market_count > 0 { … } else { brier }`).
Ezért az OU/BTTS sorok `brier_market` mezője hamis: a modell önmagával van
összehasonlítva, a `difference` és a verdikt pedig ebből számol.

**Hatás:** a `beats_baseline_and_market` verdikt OU-ra/BTTS-re nem bizonyíték;
a `brier_market` alapú riportok félrevezetők. A Kitti Bot kapuja csak 1X2-t olvas,
ott a piaci érték valódi (0.1962 vs 0.2150, 0.1958 vs 0.2150).

### 2b. Az edge a nyers implied-hez van mérve, nem a fair (de-vig) valószínűséghez

A bot `edge = p_cal - 1/odds` (lásd `model.rs::Candidate::edge`).
A záró piacon a mért overround 1X2 ≈ 1.09, OU ≈ 1.10.
A 27 kiválasztott lábon (2026-11-28 … 2026-12-13):

- `model_p` átlag **0.698**, nyers implied **0.476**, záró fair implied **0.447**
- `edge_vs_fair` **+0.269**, `edge_vs_raw` **+0.221**
- **záró piaccal szembeni CLV: a lábak 4%-a (1/23) verte meg a záró oddsot**
  (a lábak átlagosan 1.7%-kal rosszabbak a zárónál)

### 2c. A chosen-edge backtest a záró fair piacon negatív

`/tmp/kitti_astra_diag.py` (olvasó, 1607 sor, 1X2+OU, closing, tan/valid 70/30):

| feltétel | tan ROI | valid ROI |
|---|---:|---:|
| `p_cal - 1/odds` ≥ 0.03 | −2.48% (n=227) | −33.19% (n=98) |
| `p_cal - 1/odds` ≥ 0.05 | +0.17% (n=169) | −42.41% (n=73) |
| `p_cal - fair` ≥ 0.03 | −10.28% (n=319) | −23.82% (n=137) |
| `p_cal - fair` ≥ 0.05 | −4.27% (n=239) | −35.57% (n=103) |

A valid ablak minden sávban negatív. A modell 1X2 Brier-e 0.2144–0.2149 a
záró piac 0.1924–0.1939 mellett, OU-ban 0.2454 vs 0.2350 (tehát a modell ma
**gyengébb a piacnál**). Ez összhangban van a bot `no_bet` státuszával
(2026-12-14/15), és azt jelenti: a tét- és odds-hangolás helyett a modell
és a piac közötti rést kell javítani.

## 3. Amit MOST javítunk (kód, teszt, kapu)

1. **`p_cal - fair` edge a döntéshez** (`model.rs::Candidate` és `math.rs`):
   - a `Candidate` megkapja a `fair_probability` mezőt (a piac devigolt
     valószínűsége; hiányában `1/odds`, azaz visszaesés — nincs kitalált érték);
   - `edge()` innentől `p_cal - fair_probability`;
   - a `fetch_candidates` SQL de-viggel számol ugyanabban a sorban:
     `fair = (1/price) / sum(1/price) OVER (PARTITION BY match_id, market, line)`
     a legfrissebb, `as_of <= kickoff` quote-okból (a quote forrása: ugyanaz
     a sor, mint eddig — a piac a forrás, nem a modell);
   - a `kelly_stake` ugyanúgy a kalibrált p-t használja (a fair p csak az
     edge-küszöbhöz és a rangsorhoz kell).
   - **A küszöb újra-ankorlása:** a fair mérce ~4,5 százalékponttal több
     jelet enged, ezért a `MIN_EDGE` 0.03 → **0.06**. Mérve: a fair 0.06
     ugyanannyi meccset enged, mint a régi nyers 0.03 (12-13: 163 vs 158,
     12-14: 36 vs 36, 12-15: 32 vs 32). A szigor nem lazul, csak a
     mértékegység változik.
2. **A mérési kapu minden piacra valós piac-Briert kap**:
   - `prediction_measure.rs`: ha az adott piacra nincs piaci minta, a
     `brier_market` legyen `None` (a táblában NULL), és a `report_and_store`
     **ne** a modell Brier-jével töltse fel. Az API `verdict` ezt kezelje:
     piaci összehasonlítás nélkül `no_market_baseline` (nem
     `beats_baseline_and_market`).
   - az OU/BTTS piac-minta: a `market_odds_samples` bővítése OU/BTTS
     záró oddsokkal, ihielet a záró quote-ból (a kódban a 1x2 mintát
     követve, piaconként külön sample).
3. **A Kitti Bot a mérési kaput piaconként olvassa** (`last_30d_brier(pool, market)`),
   és ha a modell Brier-je > a piacé, a tétet a meglévő szabály szerint felezi
   — ma csak az 1X2-re történik. Ez a botot a valós piachez köti.

A `RULE_VERSION` ezért emelkedik: `kittybot-2026-12-15.1`.

## 4. Amit NEM csinálunk most (és miért)

- **Nem** cseréljük a modellt XGBoost-ra azon a héten, amikor a diagnostika
  szerint a jelenlegi Dixon–Coles ismét a piac alatt van: előbb mérjük,
  hogy a javított edge-definícióval és a kiterjesztett piac-Brierrel a
  modell milyen állapotban van (ez a 2. pont és a jövő heti szelet).
- **Nem** nyitunk új piacokat (szöglet, lap) a botban: a napi minta és a
  záró piac hiánya miatt ma nem mérhető (Astra is a mérés elsődlegességét
  kéri). A codebase-ben az OU/BTTS záró piac hiánya volt a gyökérok.
- **Nem** emeljük a napi tőkét vagy a Kelly-frakciót. A cél a bankroll
  túlélése és a pozitív várható érték, nem a napi profit.

## 5. Kapu — lefuttatva (2026-12-15)

- `cargo test -p football-kittybot --lib`: **18 passed** (új: `fair_edge_uses_de_vig_probability_and_falls_back_to_implied`)
- `cargo test -p football-storage --test analytics`: **1 passed** (a `NewMeasurement.brier_market: Option<f64>` miatt)
- `cargo clippy -p football-kittybot -p football-storage -p footballctl -p football-api --all-targets -- -D warnings`: **exit 0**
- `cargo fmt --all --check`: **ok**
- `scripts/check-swift.sh`: **199 teszt / 32 suite zöld** (az opcionális `brierMarket`, a `no_market_baseline` verdikt és a tesztek)
- `footballctl prediction-measure --from 2026-11-10 --to 2026-12-14 --model-version dixon-coles-eb-v1-temp-rho --apply`: újraszámolva; **1x2 piac=0.1945**, **btts/ou piac=NULL** (a korábbi hamis, saját Brier-rel egyező érték helyett)
- `footballctl kitty-bot generate --date 2026-12-15`: **0 szelvény, `no_bet`**, `rule=kittybot-2026-12-15.1`, `model_brier=0.2150 market_brier=0.1958 brier_gap_trend=+0.0101`
- `footballctl kitty-bot replay --from 2026-11-28 --to 2026-12-13`: a szabályváltás miatt a replay több napon 1-2 szelvényt ad; ez **szabályváltozás, nem hiba** (a stored sorok a régi `kittybot-2026-12-03.2` szabállyal íródtak)
- Deploy: `footballctl` és `footballd` az `agent/bin`-be (backup: `*.kitti-pre-astra-20261215`), a daemon újraindítva; `/v1/model/markets` → `1x2 beats_baseline_loses_to_market`, `btts no_skill` (NULL piac), `ou no_market_baseline`

## 6. Amit a riportnak tudnia kell

A modell ma **a záró piac alatt van**: 1X2 Brier 0.2149 vs piac 0.1945; OU 0.2404 (piac nélkül
nem hasonlítható); a 27 kiválasztott lábon a záró oddsot csak 1/23 érte el. Ezért a bot
`no_bet` státusza helyes, és a következő lépés nem küszöb- vagy tét-hangolás, hanem a
modell adat-/jellemzőminősége (a Dixon–Coles paraméterezés és a hiányzó pre-match jelek).

