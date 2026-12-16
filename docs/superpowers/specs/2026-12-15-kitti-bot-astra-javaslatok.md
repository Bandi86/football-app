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


## 7. További mérések és javítások (2026-12-15, folytatás)

### 7.1 Mérés: a modell kalibráltsága és a piac alatti helyzete
Záró fair p-hoz mérve (1X2 n=5502, OU n=3128, `dixon-coles-eb-v1`):
- 1X2: nyers modell Brier **0.2143**, a bot kalibrálása (**0.2135**) alig javít,
  a piac fair **0.1919**.
- OU: nyers **0.2456**, kalibrált **0.2419**, piac fair **0.2334**.
- A kalibrációs tábla szerint a modell a magas p-sávban (0.5<) túlbecsül
  (0.5–0.6: 46.8% tény vs 54.3% modell), az alacsonyban alulbecsül.
  A blend-keresés (w_model 0…1, 0.1 lépés) 1X2-nél ~0.1-es modellsúlyt
  hozna ki jónak — azaz a piac majdnem mindent visz.

### 7.2 Mérés: fair-edge backtest minden sávban negatív
`MIN_EDGE` mellett a tan/valid split (fair p-hoz mérve) minden sávban
negatív ROI-t ad (valid −23.8% … −35.6%), a kiválasztott 27 lábon a záró
fair-t csak 1/23 érte el. A `no_bet` tehát nem a küszöb hibája.

### 7.3 Mérés: nyitó oddsok, mint időben használható ár
Opening quote-okkal (a napkorai döntéshez ez az egyetlen időben elérhető ár):
1X2 + OU, 430 láb, flat **ROI −14.6%**; odds-sávok szerint −10% … −31%.
A nyitó ár a záróhoz képest gyengébb, nem javítja a döntést.

### 7.4 Mérés: bajnokság-scoped bázis (verseny-ligaátlag)
Heti cutoffos, súlyozott újraszámolás; a verseny saját bázisa + K=4 shrunk
csapat-erő. Brier 1X2: globális **0.2075** vs scoped **0.2081** (n≈3600),
OU-ban sem jobb. **Nem épül be** — a ligánkénti bontás nem javít.

### 7.5 Mérés: xG-alapú illesztés
Ugyanaz az empirical-Bayes képlet xG-vel (nem góllal), 2026-11-01..11-30,
n=579 meccs, 1X2:
- gól-modell **Brier 0.2106**
- xG-modell **0.2069** (javulás −0.0037)
- piac **0.1966**
A javulás valós de kis minta és az xG-lefedettség 40% alatti. **Nem épül
be addig**, amíg az xG-betöltés nincs napi szinten lefedve.

### 7.6 Az xG-lefedettség állapota (blokk)
- `understat` forrás: utolsó meccs **2026-05-24**, nincs jelen.
- `research` forrás: xG-os sorok 5610 (nov), 608 (dec), de a **kickoff**
  szerint az utolsó xG-os meccs **2026-11-30** — decemberben 985 sor, 0 xG.
- `footballdata` xG: 0 sor (a `home_xg: null` van a kódban).
- A research-envelope-ban nincs xG mező (`xg`, `xG`, `expected_goals`
  keresésre 0 találat), tehát a forrás nem is szállítja.
Teendő: xG-szállító (Understat/FootyStats/API-Football) bekötése vagy a
napi gyűjtő bővítése; addig az xG-javítás nem él.

### 7.7 Javítás: a napi jelöltpool csak jövőbeli meccs
`fetch_candidates` nem szűrt `kickoff_at > now()`-ra: 12-15-én 131 jelöltből
10 már elkezdődött (Adelaide 09:30, Chanmari 11:30), 12-03-án egy láb
(Gornik Leczna 12:00) a 16:22-es generate előtt indult.
`only_future` paraméter: napi `generate` true, `replay` false.
12-15: 131 → 121 jelölt, `no_bet` maradt.

### 7.8 Javítás: replay a valós drawdownnal
A `replay` `config_for(portfolio, 0, 0)`-t hívott, ezért a csökkentő ágak
sosem léptek be. Most a ledgerből olvas (előző napi closing, drawdown).
Mérés 12-04..12-09: 12-07 `stored=1/0` → `replay=1/836.84`, többi nap
változatlan.

### 7.9 Nyitott megfigyelés: záró oddsok időbélyege
A `fact.odds_snapshot` **egy sor** (match, source) — a záró quote-ok
snapshotja tipikusan kickoff **után** íródik (12-13-i meccs closing ára
12-14 07:37-kor). A 12-15-ös mérésig nincs rá bizonyíték, hogy ez az árat
is megváltoztatja (Sarıyer 2.24 és Reggiana 2.05 ugyanaz, mint a tárolt
láb-odds), de a `captured_at` kickoff előtti ellenőrzése a closing mérésnél
indokolt. Ez nyitott kérdés, **nem javított**.

### 7.10 Nyitott megfigyelés: `ledger` szakadás
12-09: 3857.96 → 12-13: **10000.00**, `kittybot-2026-12-13.reset-v2`
szabállyal — ez szándékos reset (a régi kísérlet lezárása, új 10 000-ról),
nem hiba; a napi riportban a reset jelölendő.

## 8. Modell-hangolási kísérletek (mind negatív, 2026-12-15)

Célmeccsek: 2026-11-20..12-14 záró 1X2 piaccal; cutoff 11-20; history 400 nap.
Metrika: 1X2 multiclass Brier (három kimenet négyzetes hibájának összege).

| kísérlet | brier | megjegyzés |
|---|---|---|
| alap (K=4, HL=180, s=1.0) | 0.6238 | n=3350 |
| hőmérséklet s=1.1..2.0 | 0.6256…0.6598 | **romlik** — a lambdák szórása nem hiányzik |
| K=1 / 2 / 3 / 4 / 6 / 8 / 12 / 16 | 0.6350 / 0.6289 / 0.6257 / 0.6238 / 0.6222 / **0.6219** / 0.6228 / 0.6243 | K=8 a legjobb, +0.0019 |
| HL=60 / 120 / 180 / 240 / 365 (K=4) | 0.6224 / 0.6225 / 0.6238 / 0.6250 / 0.6265 | 60–120 nap kicsit jobb |
| K=8 + HL=120 | **0.6214** | a legjobb kombináció, +0.0024 |
| piac fair (ugyanazon sorok) | **0.5861** | a piac még 0.035-tel előrébb |

Következtetés: a paraméter-hangolás mindössze ~0.002–0.004 Brier-t ad, a piaccal
szembeni rés viszont ~0.037. A modell nem hangolási, hanem **információs** hiányban
szenved. Ezért a K/HL értékeket **nem** állítottuk át (a nyereség a bizonytalanság
alatt van, és szabályváltozás lenne), hanem a következő lépés az új jellemző/adat.

### 8.1 Amit kipróbáltunk és elvetettünk (mind mérve)
- **Shots-on-target és shots mint xG-proxy**: 1X2 Brier 0.2143 / 0.2189 vs gól-modell
  0.2113 (n=2682) — rosszabb, elvetve.
- **PPG (forma) jel**: kétszer mérve, 120 és 150 napos ablakon (14064, ill.
  13169 meccs). A ROI a ppg-különbség sávjaiban nem monoton: a közepes
  sávok −2…−6%, a szélek +1.8% és +6.4% (n=96–2095 sávonként, a szélső
  sávokban n≤199) — a minta nem konzisztens, nincs stabil edge, elvetve.
- **Nyitó ár mint korai döntési ár**: ugyanazon meccseken open vs close fair drift
  ±0.3 százalékpont sávonként, a nyitó áron mért ROI −16%…+3% (n=2164) — elvetve.
- **Bajnokság-scoped bázis**: 0.2075 vs 0.2081 — elvetve.
- **xG-alapú illesztés**: 0.2106 → 0.2069 (n=579), de xG napi betöltés nincs
  (lásd 7.6) — blokkolt, nem él.

### 8.2 Apró, tényleges javítások ebben a körben
- `prediction-measure` minta: `as_of <= kickoff_at` szűrés + dedupe (21 lookahead
  sor volt: 1x2 9, ou 6, btts 6). Újramérve 512 → 509 sor; 1x2 0.2145 / piac 0.1945.
- `fetch_candidates`: `only_future` (napi generate), `replay` false.
- `replay`: valós ledger drawdown + előző napi profit a `config_for`-hoz.
- OU/BTTS záró piaci quote **van** (1617 OU / 1429 BTTS kulcs); a `market_odds_samples`
  SQL csak 1X2-t olvas — a következő lépés a piac-minta kiterjesztése, hogy a
  verdikt OU/BTTS-re se legyen NULL.

## 9. Teljes mintás mérés: miért volt 9.4%-os a piaci minta? (2026-12-15)

**Az eddigi piac-mérés torzított volt.** A `fact.odds_snapshot` egy sor
(match, source), a záró quote `captured_at`-ja jellemzően kickoff UTÁN van,
ezért a „kickoff előtti snapshot" szűrés a 9791 lezárt meccsből csak **922-t
(9.4%)** fedett. A minta a nagy ligákra tolódott (Championship 70, National
League 55, League Two 51, Serie B 51, PL 41…), és a legfrissebb záró árat
nem is látta.

**A jó forrás a `stage.observation` (aspect='match_odds')**: időbélyeges
sorozat meccsenként (payload `{"quotes":[{market,outcome,line,phase,price,
bookmaker}]}`), benne 1x2 + ou2.5 + btts. 2026-12-01..12-14 között 1408
lezárt meccsnek van kickoff ELŐTTI match_odds sora; ebből 1363-nak van
predikciója is. A mérés a legkésőbbi kickoff előtti payloadot veszi,
bookmakerenként devigel, és átlagol.

| piac | n | modell Brier | piac Brier | gap |
|---|---|---|---|---|
| 1x2 | 1291 | 0.6451 | 0.5788 | **+0.0663** |
| ou 2.5 | 871 | 0.4781 | 0.4624 | **+0.0157** |
| btts | 845 | 0.5092 | 0.4816 | **+0.0277** |

(1x2 három-kimenetes összegzett Brier; a 8. szakasz 3350-es mintája ugyanezzel
a metrikával 0.6238 vs piac 0.5861 volt.)

**Következtetés:** nagy, nem-torzított mintán a modell mindhárom piacon
szignifikánsan a piac alatt van. A `no_bet` helyes. A következő építési lépés
nem küszöb, nem hangolás, hanem: (1) a piac-minta forrásának átállítása a
`stage.observation` match_odds-ra (ez adja a 10x-es lefedettséget és a
korábbi időpontokat), (2) ezután új jellemzők/adat (xG-betöltés) a modellbe.
A (1) önmagában még nem javítja a modellt, de a mérést hitelesíti.

### 9.1 Beépítve: a piaci minta forrása már a `stage.observation`
- Új repository `observation_market_samples(from, to, market)`: a legkésőbbi
  KICKOFF ELŐTTI `match_odds` payloadból, a legtöbb quotet adó bookmakertől,
  a megfelelő kimenetek szorzói (1x2: home/draw/away; ou 2.5: over/under;
  btts: yes/no). 12-01..12-14: 1334 / 905 / 876 meccs (előtte 1x2: 922 a
  `fact.odds_quote`-ból; ou/btts piac: NULL).
- A `prediction-measure` piaconként devigel Shin-nel, és mindhárom piacra
  beállítja a piaci Briert. Újramérve 11-10..12-14 (n=509):

| piac | modell | piac | verdikt |
|---|---|---|---|
| 1x2 | 0.2145 | 0.1922 | beats_baseline_loses_to_market |
| ou | 0.2406 | 0.2263 | beats_baseline_loses_to_market |
| btts | 0.2470 | 0.2358 | no_skill (CI átfedi a 0-t) |

- A régi `market_odds_samples` (1X2, `fact.odds_quote`) megmaradt a
  `market-shin-v1` baseline-méréshez (az a modell a piac saját Shinnel
  devigelt valószínűsége, ezért 1x2-re kell).
- Ezután a `generate` notes-ában a `market_brier` továbbra is 1X2 (az a
  biztonsági kapu bemenete), de az `analytics.measurement` mindhárom
  piacra valódi piaci Brier-t tartalmaz.

## 10. 2026-12-16 — MODELLJAVÍTÁS: ellenfél-korrigált (IPF) erőbecslés

A betting-challenge elemzése (DOCS §4y/§4z) megmutatta: a jelenlegi
`fit_lambdas` erőbecslés minden csapatot a ligaátlagba zsugorít. A mérés:
a modell 1X2 valószínűségeinek szórása (SD 0.0935) kevesebb mint fele a
piacénak (0.2276); a logit-meredekség 0.10-0.30 (a kellő 1.0 helyett).

### Gyökér-ok
A `RateBucket::shrunk` K=4 priorja csak a csapat SAJÁT góljait számolja;
egy jó csapat erős ellenfelek ellen szerzett góljai ugyanannyit érnek,
mint gyengék ellen. A védelem a kapott gólokból jön, de az erősség-kapcsolat
(ellenfél erőssége) hiányzik.

### Megoldás
`OpponentAdjustedModel` (fit.rs): iteratív arányos illesztés (IPF).
  várható_home = base_home * atk_home[h] * def_away[a]
  várható_away = base_away * atk_away[a] * def_home[h]
A felváltva javított erősségek a megfigyelt gólokhoz illeszkednek (8 kör,
k=8 prior). A drága rész cutoffonként EGYSZER (a meccsenkénti újraszámolás
10+ perc volt 579 meccsnél, most 5 s/nap).

### Mérés (naponkénti as-of fit, ugyanaz a minta)
15 nap (2026-12-01..15), 3474 meccs, 3 kimenet:
  EB (K=4)        1X2 Brier 0.2139
  IPF (k=8)       1X2 Brier 0.2080   (-0.0059)
  IPF + temp      1X2 Brier 0.2076
  piac fair       1X2 Brier 0.1927

November (2026-11-22..30, n=563, hivatalos mérés):
  IPF+temp 0.2079  vs  piac 0.1993  (különbség -0.0144, CI [-0.0199, -0.0089])

Kísérletek amik NEM segítettek:
- xG a gólok helyett: 0.2044 -> 0.2041 (0.0003); a dec 0 xG miatt elvetve.
- half-life 90/180/270 és k=4/8/16: 0.2044-0.2057 (érzéketlen, marad a 180/8).
- a régi EB + temp: 0.2139 (az IPF nélkül a kalibráció sem segít).

### Beépítés
- `prediction-fit --opp` (új) — most `--no-opp` a kikapcsoló, az IPF az
  ALAPÉRTELMEZETT (a napi 08:45-ös cron `--fit-rho --calibrate` hívása így
  automatikusan az új modellverziót írja: `...-temp-opp-rho`).
- Kapuk: football-prediction 32/32, clippy -D warnings, fmt OK.
- deploy: footballctl -> agent/bin (backup footballctl.kitti-pre-opp-20261216).

### Hátra
A modell még mindig a piac ALATT van (0.2080 vs 0.1927). A következő
lépés: a gólmodell valószínűségi felülvizsgálata (a Brier-gap nagy része
a kalibrációé), vagy olyan bemenet, ami a piacon kivulrol jon (sérülés,
forma) — az xG-ből mérhetően nem jon many extra.

### 11. 2026-12-16 — mi van még a modellben? (utánamérés)

Az IPF bevezetése után a következő lépések mind mérve lettek (naponkénti
as-of fit, ugyanaz a minta):

| kísérlet | eredmény | döntés |
|---|---|---|
| xG a gólok helyett (nov) | 0.2044 -> 0.2041 | elvetve (dec: 0 xG) |
| liga-specifikus bázis (kc=10/30/100) | 0.2048 -> 0.2045 | elvetve (zaj) |
| Platt-kalibráció per kimenet (train 12-01..10, valid 12-11..14) | valid 0.2051 -> 0.2041 | **+0.001**, gyenge; nem épült be |
| hőmérséklet per kimenet | 0.2051 -> 0.2049 | nincs |
| half-life / k sweep | 0.2044-0.2057 | érzéketlen (180/8 marad) |
| sérülés-jel | 0 pre-match sor (mind kickoff UTÁN), dec 0 | **lookahead**, nem használható |
| FA/Kupa típusú kiugró ligák | liga-gólátlag szór (2.31 vs 3.46) | a liga-bázis sem segített |

### A legfontosabb eredmény: a modell-eltérés a piaccal szemben NEGATÍV

`corr(model_p − market_p, y − market_p)` 2026-12-01..15, mindhárom piac:
  1x2 −0.0300 (t=−1.85), btts −0.0103, ou −0.0267
Vagyis amikor a modell „eltér" a piactól, az inkább ROSSZABB, mint a
piac. Nincs a piacon túli információ. A >0.05 eltérésű sávban (n=1080):
hit 0.204 vs piac 0.219. Ez lezárja a „csak a kalibrációt kell hangolni"
út: hiába hangoljuk a görbét, ha a görbe a piacén kívül nem tud
mást mondani.

### A BTTS/OU piacok rosszabbak, mint az 1X2

Ugyanaz a minta: 1x2 gap 0.0123, btts 0.0199, ou 0.0171. A BTTS/OU a
gólmodellből (Poisson + rho) származik, a 1x2-nél sokkal többet veszít
a gólmodell hibájából. A `rho` a fit-elt érték (−0.0246) vs a fix −0.05:
a mérés szerint nincs különbség (btts 0.2472 vs 0.2464; ou 0.2396 vs 0.2407).

### Következtetés

A modell jelenleg a piac ALATT van mindhárom piacon (1x2 0.2075 vs 0.1952;
btts 0.2485 vs 0.2286; ou 0.2440 vs 0.2269), és a modell-eltérés a piac
hibájával negatívan korrelál. A további javítás csak ÚJ BEMENETTEL lehetséges
(olyan, ami nincs az árban) — a rendelkezésre álló adatokban ilyen nincs:
  - xG: részleges (2026-08..11), hatás 0.0003
  - sérülés: csak kickoff után rögzített (lookahead)
  - forma/tabella: az ellenfél-korrekció részben absorbálja
Ami marad: a piaccal szembeni edge-keresés más úton (pl. árválasztás,
in-play), nem a pre-match modell finomhangolása.

### 12. 2026-12-16 — AZ xG ELTŰNÉSÉNEK GYÖKÉR-OKA (két hiba)

A user jelezte: „hogy lehet 0 az adat? a research működik, a JSON-ok
bekerülnek az adatbázisba". A vizsgálat két külön hibát talált.

**1. A FotMob 403 (külső):** 2026-12-09 óta a www.fotmob.com Cloudflare
Turnstile-t ad (`{"code":"TURNSTILE_SILENT"}`), API-ra és a HTML-re is.
Még a valódi böngésző (obscura) is 403-at kap. A FotMob az xG EGYETLEN
forrása — az ESPN boxscore NEM tartalmaz xG-t. Ezért az xG 2026-11-30
után 0. Ez külső, nem kódhiba (a research pipeline helyesen írja ki a
`source_unavailable` + `http_status: 403` jelzést 219 napja).

**2. A mi hibánk: az ESPN-formájú team_statistics ELDOBVA.**
A FotMob elvesztése után csak az ESPN megy, aminek a team_statistics
formája MÁS:
  `{"home":[{name,label,displayValue}],"away":[...]}`
míg a `DetailDoc.team_statistics` csak a FotMob-os
  `{"groups":[{items:[{key,title,home,away}]}]}`
formát ismerte. Az ESPN-nél a `groups` üres lett -> `stats_observation`
None -> **2026-12-01 óta egyetlen match_stats observation sem készült**.
Vagyis nem csak az xG, hanem a lövések/szögletek is eltűntek a v2-ből.

**Javítás (df42e21):**
- `TeamStatistics` kapott `home`/`away: Vec<EspnStat>` mezőket;
- `team_stats_from_espn()`: totalShots, shotsOnTarget, wonCorners,
  yellowCards, redCards, foulsCommitted, expectedGoals (ha az ESPN adja);
- `int_text()`: az ESPN `displayValue` szöveges szám (`"23"`);
- `stats_observation`: ha `groups` üres, de `home`/`away` nem -> ESPN-út;
- 2 új teszt (ESPN-format és FotMob-groups regresszió).

**Eredmény:** a 14 hiányzó decemberi napra (12-01..12-15) visszatöltve:
`fact.match_stats` 12-01..12-15 = 1006 sor (970 shot-tal), előtte 0 a
12-03..12-15 sávban. A teljes decemberi hónap: 1006 sor / 970 shot.
Az xG továbbra is 0 (a FotMob a külső forrás).

**Hátra (nem javított):**
- A FotMob API/HTML blokkolt (Turnstile) — nincs kód-szintű megkerülő;
  a meccsoldal `__NEXT_DATA__` is üres statisztikát ad (csak élőben tölti).
- Az ESPN xG-je nincs a boxscore-ban — ha kell, más forrás (pl. Understat
  — de az üres héj, SofaScore 403, FBref 403; lásd FORRASOK-KATALOGUS).

### 13. 2026-12-16 — A NAPI AUTOMATA LÁNC HELYREÁLLÍTÁSA (4 hiba, ami csendben üresen hagyta a v2-t)

A user: „Ilyen súlyos hibák ne legyenek többet… a háttérben önműködő javító".
A vizsgálat 4 külön hibát talált, mindegyik ugyanabba az irányba:
a napi lánc zöld volt, de a fact-táblák üresek maradtak.

**Hiba 3 — a két offline import nem volt cronban.**
A worker csak az observationöket írja (`match_core`, `match_stats`,
`match_events`, `match_odds`, `match_insight`). A
`fact.match_insight`, `fact.match_lineups`, `fact.match_player_stats`,
`fact.match_shots` két KÜLÖN CLI-ból jön:
`footballctl match-insight-import --apply` és `footballctl player-import
--apply`. Ezeket csak a kézi `scripts/backfill-day.sh` hívta — SEMELYIK
cronban nem voltak. Ezért 2026-12-03 óta 0 sor.

**Hiba 4 — az ESPN-fájlokat a szűrő kihagyta.**
Mindkét import fájlszűrője csak a `*_fm.json` / `fm-*` nevet ismerte.
2026-12-01 óta (FotMob 403) csak `..._espn<id>.json` létezik →
`match-insight-import` 0 fájlt talált.

**Hiba 5 — az ESPN játékos-statisztika eldobva.**
`research_players.rs` `parse_espn()` beolvasta a `rosters[].roster[].stats`
mezőt (totalGoals, totalShots, shotsOnTarget, goalAssists, saves,
foulsCommitted, yellowCards, redCards, appearances…) de SOHA nem írta be
a `player_statistics` listába (mindig `None`). A játékos-statisztika az
egyetlen helyen maradt: a nyers JSON-ban.

**Hiba 6 — az archíváló a feldolgozás előtt törölt.**
`football-research-archive.py` csak azt nézte, hogy a nap minden
`natural_key`-je ott van-e a `stage.observation`-ben, majd törölte a
nyers/API fájlokat. Azt nem ellenőrizte, hogy a downstream importok
(insight, player-stats) lefutottak-e. Ezért a 12-01..12-09 napok
archívba kerültek és az eredetik törlődtek, mielőtt az importok
lefutottak volna.

**Javítások:**
- `research_players.rs`: `EspnRosterPlayer.stats` + `espn_stat_value()`
  + `parse_espn` kitölti a `player_statistics`-t (commit `33f7f09`).
- `match_insight_import.rs` / `player_import.rs`: szűrő `_espn` +
  `espn-` előtagra is.
- `scripts/v2-imports.sh`: a két import (ma+tegnap) + SQL-kapu
  (finished/insight/lineup/player_stats; WARNING ha 0).
- `~/.hermes/scripts/v2-gap-guardian.py`: 10 lezárt nap ellenőrzése a 4
  kötelező fact-táblára; hiány → helyi újraimport (csak ahol van
  research JSON); match_stats hiány → discovery job.
- `~/.hermes/scripts/v2-data-audit.py`: napi lefedettségi JSON
  (`api/v1/data-audit/<év>/<hó>/<nap>.json`), ESPN-meccsref a nevező
  (csak azokra várható ESPN-statisztika).
- `football-research-archive.py`: csak akkor archivál, ha a nap
  insight + player-stats SORAI is megvannak.
- Cron `d79a589eaf3c` „V2 adat-őr": `35 8-18 * * *`, script
  `v2-data-guardian.sh`.

**Visszatöltés (mind a 15 decemberi nap):**
- player-import: 2026-12-01..15 → 575 862 sor, 443 826 lineup-sor
- match-insight: 1 189 sor (12-01..15)
- match_stats: 1 420 sor shot-tal (a 12-16-i ESPN-parser javítás után)
- 12-01..12-09 a `archive/research-202612DD.tar.zst`-ből visszafejtve
- `v2-data-audit`: 12-13, 12-14, 12-15 = `verdict=ok`

**Ami továbbra sem megoldott (külső):**
- xG: a FotMob 403 (Turnstile) mind a 3 útvonalon (API, HTML,
  data.fotmob.com match-detail); az ESPN boxscore nem ad xG-t.
  A `data.fotmob.com/stats/<league>/season/<id>/expected_goals.json`
  (ligánkénti játékos-xG) 200-at ad, de csak a top-ligákra, és
  league/season-ID térkép kellene hozzá — nincs bekötve.
- A liga-tabella (`core.standing`) csak 38 sor, 2026-11-11-i; az ESPN
  `/standings` és a FotMob liga-oldal adja, de nincs import-út.
