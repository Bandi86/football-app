# Predikció-mérés (11 piac)

A `prediction-measure` parancs a rögzített predikciókat hasonlítja össze a
lejátszott eredményekkel és a piaci árral, piaconként. A mérés csak olvas a
kanonikus táblákból; `--apply` nélkül nem ír.

A mérés naponta magától is lefut a worker ciklusban (lásd „Automatikus napi
futás”). A kézi parancs ugyanazt a kódot hívja, és felülírja ugyanazokat a
sorokat.

## Előfeltételek

- `.env` a repó gyökerében (`DATABASE_URL`).
- A mérendő modellverzió sorai már benne vannak az `analytics.prediction`
  táblában, és a meccsekhez van `core.match_result`.
- A mérés a repó `rust/` workspace-éből fut:

```bash
cd rust
set -a && . ../.env && set +a
```

## Futtatás

Száraz futás (nem ír, csak kiírja a számokat):

```bash
cargo run -q -p footballctl -- prediction-measure \
  --from 2026-12-18 --to 2026-12-21 \
  --model-version dixon-coles-eb-v2-temp-opp-rho
```

Írás az `analytics.measurement` táblába (piaconként egy sor; a
`(modellverzió, ablak, piac)` kulcs miatt ismételhető):

```bash
cargo run -q -p footballctl -- prediction-measure \
  --from 2026-12-18 --to 2026-12-21 \
  --model-version dixon-coles-eb-v2-temp-opp-rho --apply
```

- `--from` / `--to`: a kickoff (UTC) dátuma, mindkét végpont beleértve.
- `--model-version`: a mért verzió. Alapérték `market-shin-v1`; ilyenkor a
  parancs a piaci oddsot önmagával méri, nem a modellt.
- `--apply`: nélküle minden szám csak a kimenetre kerül.
- A napló (tracing) a stderr-re megy, az adatkimenet a stdout-ra. Így a
  `--from`/`--to` eredmény csővezetékbe (`| grep`, `| jq`) is tiszta marad,
  és `RUST_LOG` beállítása mellett sem keveredik bele naplósor.

## Automatikus napi futás

A daemon worker ciklusa naponta egyszer, a tick után lefuttatja a mérést
(`apply`-jal). Nincs új launchd-agent: a már futó daemon csinálja.

- **Mikor:** helyi (Europe/Budapest) idő szerint `MEASURE_AT` után egyszer.
- **Ablak:** gördülő `MEASURE_WINDOW_DAYS` nap, a helyi mai napig.
- **Verzió:** a legutóbb megjelent rögzített predikció verziója
  (`min(as_of)` legkésőbbi; ugyanaz, mint az API-nál). 2026-12-24 óta a
  legnagyobb `as_of`-ú sor nem dönt, mert egy régi verzió új sorai (pl.
  kézi futtatás) így nem nyomják el az új verziót. Ha van predikció, de
  nincs mért sor, az első kör mér.
- **Dupla futás ellen:** ha az `analytics.measurement`-ben a verzióra van
  20 óránál fiatalabb sor, a kör kihagyja. Az újraindítás így nem futtat
  kétszer.
- **Hiba után:** 60 percig nem próbálkozik újra, hogy egy tartós hiba ne
  pörögjön percenként. Siker után a várakozás törlődik.
- **Napló:** `napi predikció-mérés kész` (`markets`, `empty`, `alerts`,
  `elapsed_ms`) a `~/Library/Logs/FootballAppV2/footballd.log` fájlban.
  Piaconként `debug` sor van.
- **Riasztás:** ha egy piac Brierje nagyobb a bázisnál (`brier >
  brier_baseline`), vagy a piaci Brierrel szemben a `MEASURE_ALERT_MARGIN`
  ráhagyásnál többel rosszabb (`brier - brier_market > margin`), a napló
  `WARN` sort ír: `napi mérés riasztás: a piac rosszabb a bázisnál` vagy
  `… a piaci Brierrel szemben`, a `market`, `reference`, `brier`,
  `reference_brier`, `margin`, `sample_size` mezőkkel. Szigorú
  összehasonlítás: egyenlőség nem riaszt. A ráhagyás alapértéke 0.02
  (a modell várhatóan kicsit rosszabb a piacnál). Érvényes érték 0-tól 1
  alattig; az 1 vagy a fölötte lévő, a negatív és a nem szám érték hiba: az
  alapérték marad, és a napló figyelmeztet. `MEASURE_ALERT_MARGIN=0` a régi
  szigorú szabályt adja. A bázis-összehasonlításra a ráhagyás nem
  hat. 100 meccs (`MIN_ALERT_SAMPLE`) alatt nincs riasztás, mert a
  különbség ott zaj. Ha nincs piaci minta (`odd_even`), csak a
  bázis-összehasonlítás fut.

### Beállítások (`MEASURE_*`)

| Változó | Alap | Mit tesz |
|---|---|---|
| `MEASURE_ENABLED` | `true` | `false` = a worker nem mér |
| `MEASURE_AT` | `08:30` | helyi `HH:MM`, ez előtt nincs futás |
| `MEASURE_WINDOW_DAYS` | `30` | az ablak hossza napban |
| `MEASURE_MODEL_VERSION` | üres | nem üres: ezt méri a legfrissebb helyett |
| `MEASURE_ALERT_MARGIN` | `0.02` | ráhagyás a piaci Brierrel szembeni riasztáshoz; érvényes: 0 ≤ érték < 1; `0` = szigorú |

A `.env` a telepítés pillanatában az agent saját env-fájljába másolódik,
ezért a módosítás csak újratelepítés után hat:

```bash
cd rust && cargo build -p footballd --features obscura
cd .. && ./scripts/install-footballd-agent.sh
```

Ez a lépés a meglévő launchd-agentet újraindítja (rövid kiesés), új plist
nem keletkezik.

## Mit mér

Tizenegy piac: `1x2`, `ou` (2,5 vonal), `btts`, `dc`, `dnb`, `odd_even`,
`home_clean_sheet`, `away_clean_sheet`, `cards` (4,5 vonal), `corners`
(9,5 vonal), `exact_score`.

- A sárgalap és a szöglet ténye a `fact.match_stats` legfrissebb sora
  (`home_yellow + away_yellow`, `home_corners + away_corners`); hiányzó
  statisztikánál a minta kimarad (`kiszűrve`), nem nulla. Nincs hozzá piaci
  ár, ezért a `piac` érték `nincs piaci minta`.
- A pontos eredmény kimenetele dinamikus (top 10 + `other`), ezért címkés
  úton mér (`market::labeled_brier`, `labeled_log_loss`): a Brier a
  kimenetelek átlagos négyzetes hibája, a bázis egyenletes 1/k (k = a
  kimenetelek száma). A valódi eredmény címkéje `H-A`, ha nincs a top 10-ben,
  akkor `other`. Piaci ár nincs hozzá.

Piaconként a kimenet:

- `minta`: hány meccsre volt teljes a predikció és az eredmény.
- `kiszűrve`: hiányos kimenet-csoport, tolódás (push), vagy nincs eredmény.
- `Brier` / `bázis`: a modell pontszáma és a „nincs információ” bázis.
- `piac`: a kickoff előtti de-vigelt piaci ár Brierje. `nincs piaci minta`,
  ha arra a piacra nincs ár a `stage.observation` sorokban.
- `top-1`: hány meccsen a legvalószínűbb kiválasztás nyert.
- `hash`: a bemenetek ujjlenyomata (változatlan bemenetnél változatlan).

A minta forrása a `stage.observation` (`aspect='match_odds'`): meccsenként a
legkésőbbi kickoff előtti sor, azon belül egy fogadóiroda. Ugyanaz a meccs
soha nem kever két pillanatot.

A sárgalap és szöglet esély hőmérséklet-kalibrált (`cards` T = 1.2,
`corners` T = 3.0, `dixon-coles-eb-v2-temp-opp-rho-blend-w30-h1460-cntcal`). A régebbi
`-blend` verzió sorai kalibrálatlan Poisson-os értékek.

## A dc / double_chance piac-alias

A kétesély a mérésben **`dc`** néven szerepel, kanonikus kimenetekkel:

| Jelentés | Kanonikus kimenetel | Tippmix régi név |
|---|---|---|
| hazai vagy döntetlen | `home_draw` | `1x` |
| hazai vagy vendég | `home_away` | `12` |
| döntetlen vagy vendég | `draw_away` | `2x` / `x2` |

- 2026-12-21 óta a Tippmix adapter `dc` néven, kanonikus kimenettel írja a
  stage payloadba. A korábbi sorokban a régi `double_chance` név és az
  `1x`/`12`/`2x` kimenet marad.
- A mérés olvasáskor mindkettőt elfogadja: a `dc` piac lekérdezése a
  `double_chance` sort is megnézi, és a kimeneteket determinisztikusan a
  kanonikus névre képezi. Ez piac-alias, nem entitás-összevonás; a leképezés
  fix, találgatás nincs.
- Ha egy meccsnél mindkét név szerepel, a kanonikus `dc` élvez elsőbbséget.

### Miért összeg 2 a dc-nél

A kétesély három kiválasztása nem kizáró: minden meccsen **kettő** nyer
(hazai győzelemnél az `home_draw` és a `home_away`). Ezért:

- a modell dc sorai és a piaci fair valószínűségek összege 2 (`market::fair_probabilities` a félösszegre normál a piacon);
- a Brier a három kiválasztás **bináris** Brierjének átlaga (bázis kiválasztásonként 0.5, azaz 0.25);
- a log-loss ugyanígy kiválasztásonkénti bináris átlag;
- a top-1 találat a legvalószínűbb **kiválasztás** nyerése.

A kizáró piacokon (`1x2`, `ou`, `btts`, `dnb`, clean sheet, `odd_even`) a
szokásos többosztályos Brier és log-loss érvényes, összeg 1 mellett.

## Ellenőrzés a futás után

```sql
SELECT market, sample_size, brier, brier_market, log_loss
  FROM analytics.measurement
 WHERE model_version = 'dixon-coles-eb-v2-temp-opp-rho'
 ORDER BY created_at DESC;
```

Az API a legfrissebb mérést mutatja: `GET /v1/model/markets` (Bearer read
token a `~/Library/Application Support/FootballAppV2/runtime.json` fájlból).
A futó daemon csak újratelepítés után adja az új kódot:

```bash
cd rust && cargo build -p footballd --features obscura
cd .. && ./scripts/install-footballd-agent.sh
```

## Ismert korlátok

- `odd_even`: egyik forrásban sincs árajánlat, ezért a piaci Brier `NULL`
  marad, a verdikt `no_skill` vagy `no_market_baseline`.
- `dnb` és a clean sheet piacok árát csak a Tippmix adja, ezért a minta
  kisebb, mint az 1x2-é; a bootstrap CI széles.
- A napi futás a daemon új telepítése után indul el; a kézi parancs
  bármikor használható mellette.
- A napi futás a worker cikluson belül, a ciklus-lock alatt fut, ezért a
  mérés ideje alatt más worker-kör nem indul.
- A dc piac fair valószínűsége a félösszegre normált implied esély; ha a
  három ár nem teljes, a mérés `nincs piaci minta`-ként kezeli, nem talál ki
  számot.

Kapcsolódó: `docs/superpowers/plans/2026-12-21-meres-kiterjesztese-9-piacra.md`,
`docs/operations/tipplap.md`, `docs/checkpoints/2026-12-21/checkpoint.md`.
