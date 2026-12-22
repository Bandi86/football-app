# A mérés kiterjesztése 9 piacra (2026-12-21)

A Modell oldal 3 mért piacot mutat (1x2, ou, btts), miközben a modell 9 piacra
ad predikciót. Ez a terv megkeresi, hol áll meg a mérés, és lépésekre bontja a
kiterjesztést. Kód még nem változott: ez a döntés-előkészítő dokumentum.

## 1. Mért állapot (dev adatbázis, 2026-12-21)

### 1.1 Mennyi adat van piaconként

| Piac | Predikció (meccs) | Predikció ablaka | Árajánlat a forrásban | Predikció + kickoff előtti ár |
|---|---|---|---|---|
| 1x2 | 8 339 | 2026-10-28 – 12-21 | 249 431 meccs (`fact.odds_quote`) | 8 339 |
| ou | 8 339 | ugyanaz | 56 899 meccs | 8 339 |
| btts | 8 339 | ugyanaz | 11 594 meccs | 8 339 |
| dc | 763 | 2026-12-18 – 12-21 | 11 502 meccs (`research`) | **262** |
| dnb | 763 | 2026-12-18 – 12-21 | 208 meccs (`tipplap`) | **159** |
| home_clean_sheet | 763 | 2026-12-18 – 12-21 | 211 meccs (`tipplap`) | **162** |
| away_clean_sheet | 763 | 2026-12-18 – 12-21 | 210 meccs (`tipplap`) | **161** |
| odd_even | 763 | 2026-12-18 – 12-21 | **0 meccs** | **0** |
| exact_score | 763 | 2026-12-18 – 12-21 | nincs kanonikus piac | 0 |

Az „ár” oszlop a `stage.observation` (`aspect='match_odds'`) kickoff előtti
sorából jön, mert a `fact.odds_quote` záró quote-jainak többsége kickoff UTÁN
íródik (ugyanaz az ok, ami miatt 2026-12-15-én a mérés átállt erre a forrásra).

Két adathiány, amit kód nem tud megoldani:

- **odd_even**: egyik forrásban sincs ilyen piac. A Tippmix `other:*`
  sorai között sincs páros/páratlan árajánlat. Piaci Brier tehát nem lesz;
  csak modell–bázis összehasonlítás lehetséges.
- **dnb, clean sheetek**: csak a `tipplap` forrásból van, ezért ~160 minta
  három nap alatt. A bootstrap CI ekkora mintán széles lesz.

### 1.2 Hol áll meg a mérés — hat pont

| # | Hely | Mit tesz most | Következmény |
|---|---|---|---|
| B1 | `rust/crates/storage/src/repositories/analytics.rs:379` | `p.market IN ('1x2','ou','btts')` | a mérés soha nem kap predikciós sort a többi piacra |
| B2 | `rust/bins/footballctl/src/prediction_measure.rs:260`, `:278` | kimenet-név és tényleges eredmény `match` / `_ => continue` | a dc, dnb, odd_even, clean sheet sorok kimaradnak |
| B3 | `analytics.rs:52` (`observation_market_samples`) | ismert piacok: 1x2, ou, btts; másra üres lista | nincs piaci ár, tehát `brier_market` NULL maradna |
| B4 | `analytics.rs:52` és `ingest::tipplap` | a Tippmix dc-t `double_chance` néven, `1x`/`12`/`2x` kimenettel adja | a tipplap dc-árak elvesznek, pedig 208 meccshez vannak |
| B5 | `rust/crates/api/src/routes/model.rs:205`, `:328` | `top1_hits` `_ => Ok(0)`, kalibráció `_ => 400` | a lista 0 találatot mutatna, a kalibráció hibát adna |
| B6 | `model.rs:75–80`, `:547–559` | a lefedettség DTO-ja 3 fix mező (`pred_1x2`, `pred_ou`, `pred_btts`) | a UI nem látja a többi piac lefedettségét |

A kliens nem blokkol: a `ModelView` a `/v1/model/markets` válaszából dolgozik,
a piac-címkék (dc, dnb, páros/páratlan, kapott gól nélkül) már megvannak.
A `prediction_measure` futtatása ma **csak kézi** `footballctl prediction-measure`
parancs; a daemon nem méri automatikusan.

## 2. Lépések

### E1 — Kimenetel- és eredménytérkép a mérésben (kész, 2026-12-21)

Új tiszta modul: `rust/crates/prediction/src/market.rs` —
`MEASURED_MARKETS` (8 piac), `canonical_outcomes`, `settled`,
`settled_index`, `brier`, `baseline_probabilities`. A `dc` Brierje a három
kiválasztás bináris Brier-jének átlaga (a kiválasztások összege 2, ezért a
többosztályos metrika nem használható); a bázisa 0.5 kiválasztásonként, azaz
0.25. A többi piac a megszokott többosztályos Brier-t kapja.

- Új közös leképezés (a `prediction` crate-ben vagy a measure modulban):
  piac → kanonikus kimenet-sorrend és tényleges eredmény a 90 perces állásból.
  - `dc`: `home_draw` (h≥a), `home_away` (h≠a), `draw_away` (h≤a)
  - `dnb`: `home` (h>a), `away` (h<a)
  - `home_clean_sheet`: `yes` (a=0), `no` (a>0)
  - `away_clean_sheet`: `yes` (h=0), `no` (h>0)
  - `odd_even`: `odd` ((h+a) páratlan), `even` (páros)
- Forrás: a Kitti Bot `settle_leg` szabálya (`rust/crates/kittybot/src/math.rs`
  2026-12-21-i ága) — ugyanaz a definíció, hogy a mérés és a szelvény ne
  mondjon ellentétet.
- Teszt: piaconként 2–3 kézi eset (döntetlen, hazai győzelem, 0:0), és hogy
  az ismeretlen kimenet nem csendben nulla, hanem kizárt minta.

### E2 — A predikciós minta kinyitása (kész, 2026-12-21)

- `analytics::prediction_market_samples` kapott `markets` paramétert
  (`p.market = ANY($4)`), és a sor hozza a `line`-t.
- `prediction_measure.rs`: a kimenet-sorrend és a lejátszott kimenetel a
  `market` modulból jön; a kézi `match` ágak helyett `settled_index`.
- Közben javított hiba: a `DISTINCT ON` az `ou` over/under sorát más vonalról
  is vehette (612/666 meccsnél az összeg nem 1 volt), ezért a Brier kiszűrte
  őket. A minta most a 2,5 vonalra szűr (a mérési szerződés szerint).
- Tesztek: `market` modul 8 egységtesztje; storage-integráció
  (`prediction_samples_cover_the_eight_measured_markets`, 8 piac, 18 sor,
  `exact_score` nélkül, más vonal kizárva).
- Utóellenőrzés (2026-12-21): a `DISTINCT ON` az `as_of`-ot is keverhette
  volna — a fejlesztői táblában 5 833 (meccs, piac, vonal) csoportnak több
  `as_of`-ja van. A minta most egyetlen `as_of`-pillanatból jön: a
  legtöbb kimenetelt adó, majd a legfrissebb kickoff előtti `as_of`
  (`prediction_samples_do_not_mix_as_of` teszt). A mért ablakban nem volt
  kevert csoport, a számok nem változtak (666/503/666, kiszűrve 0).
  A piaci oldal (`observation_market_samples`) már eddig is egy pillanatból
  és egy fogadóirodából vett, ott nincs keveredés.
- Száraz futás (2026-12-18 – 12-21, `dixon-coles-eb-v2-temp-opp-rho`):
  8 piac, 1x2 666 / dc 666 / dnb 503 (163 döntetlen kizárva) / clean
  sheetek 666 / odd_even 666 / ou 666 (0 kiszűrve). Piaci minta még nincs
  a dc/dnb/odd_even/clean sheet piacokon (E3).

### E2 (eredeti feladatleírás)

- `analytics::prediction_market_samples`: a szűrt piac-lista helyett a Kitti Bot
  piac-készlete (`1x2, ou, dc, dnb, odd_even, home_clean_sheet,
  away_clean_sheet`); az `exact_score` kimarad (nincs kanonikus árajánlat).
- A lekérés marad `as_of <= kickoff_at` (nincs jövőbeli információ).
- Teszt: teszt-DB-n egy meccs 9 piaccal → 7 mért piac sora jelenik meg.

### E3 — Piaci ár a de-vighez (kész, 2026-12-21)

- `observation_market_samples` kapja meg a három új kimenet-készletet:
  dc (3 kimenet), dnb (2), clean sheet (2), odd_even (2, `line=0`).
- A Tippmix `double_chance` (`1x`/`12`/`2x`) determinisztikus átnevezése a
  kanonikus `dc`-re (`home_draw`/`home_away`/`draw_away`). Ez piac-alias, nem
  entitás-összevonás, ezért nem esik a fuzzy-merge tilalma alá — de a
  leképezést dokumentálni és tesztelni kell.
- Ha a kimenet-csoport nem teljes, a fair valószínűség NULL, és a mérés a
  nyers implied-re esik vissza (a Kitti Bot 2026-12-15-i szabálya).
- Teszt: dc 3 árból de-vigelt összeg = 1; hiányos csoportnál NULL.

#### E3 megvalósítás (2026-12-21)

- `observation_market_samples`: mind a 8 mért piacot kiszolgálja (dc 3 kimenet,
  dnb/clean sheet/odd_even 2, `line=0`). A `dc` a `double_chance` aliast is
  olvassa; a leképezés (`1x`→`home_draw`, `12`→`home_away`, `2x`/`x2`→
  `draw_away`) a lekérdezésben történik, a régi sorok is számítanak.
- `ingest::tipplap`: a Kétesély `dc` néven, kanonikus kimenettel kerül a
  payloadba; a félidős kétesély marad `ht_double_chance`.
- Új `market::fair_probabilities`: kizáró piacokon Shin, a `dc`-nél a félösszeg
  a normáló, ezért a valószínűségek összege **2** (a terv „összeg=1” sora a
  dc-re tévedés: a Kitti Bot dc-lábai és a modell dc sorai is 2-t adnak).
- **Javított hiba a dc Brierben:** E1-ben a dc pontszám egyetlen igaz
  kiválasztást vett (one-hot y), pedig minden meccsen kettő nyer (1X és 12
  hazai győzelemnél). Emiatt lett a piaci dc Brier 0.32 a 0.25 bázis felett.
  Új `market::outcomes_true` (két igaz elem) és `brier(market, probabilities,
  truth)`; a `settled_index` megmarad.
- Száraz futás (2026-12-18 – 12-21): piaci Brier dc 0.1981, dnb 0.1845, home
  clean sheet 0.1362, away clean sheet 0.1746; odd_even továbbra sincs piaci
  minta (nincs árajánlat). **A modell dc Brierje 0.3202:** a tárolt dc sorok
  összege 1, mert a `prediction_fit.rs` kalibráláskor minden piac-csoportot 1-re
  renormál (a dc-nek 2 kellene).
- Utójavítás (2026-12-21): `calibration::expected_sum` (dc 2, más piac 1) +
  `renormalize_to`; a `prediction_fit.rs` a dc-t 2-re normálja, a többi piac
  normálása változatlan.
- A `prediction-fit` csak kickoff UTÁNI meccsre ír, ezért a mért múltbeli
  sorokat nem tudta újraírni (12-21-re 54 meccs, 1998 sor; a 12-18/19/20
  napra „nincs jövőbeli meccs”). A tárolt dc sorokat a visszajátszható
  `scripts/2026-12-21-dc-probability-scale-fix.sql` állította 2-es összegre
  (714 meccs, 2142 sor; visszaállítás `scale=0.5`).
- Eredmény: dc modell Brier 0.2043 (bázis 0.25 alatt), piac 0.1981; a többi
  piac száma nem változott.
- dc log-loss és találatszám (2026-12-21): a `market::log_loss` a dc-nél
  kiválasztásonkénti bináris átlag (0.3285 → 0.5955); a `market::top1_hit`
  a dc-nél a legvalószínűbb kiválasztás találatát nézi (514/672). A kizáró
  piacok metrikája változatlan. E4-re marad: az API `top1_hits` a 4 új piacon
  még 0, és az `ou` élő száma minden vonalat egyben vesz.

### E4 — API: találatok, kalibráció, lefedettség

#### E4a — `top1_hits` (kész, 2026-12-21)

- `top1_hits` a dc, dnb, odd_even, home/away_clean_sheet piacokra is számol:
  a legvalószínűbb kiválasztás nyerése (dc), illetve a legvalószínűbb kimenetel
  (kizáró piacok), ugyanazzal a döntetlen-szabállyal, mint a mérés.
- Az `ou` csak a `line=2.5` sort veszi (előtte minden vonal legjobb esélyét
  vette: 383 a mért 364 helyett).
- Teszt: `top1_hits_cover_new_markets_and_ou_uses_the_25_line` (2:1-es meccs,
  dc 1, dnb 1, home clean sheet 0, away clean sheet 1, odd_even 0, ou 0).
- A fejlesztői DB-n a lekérdezés a mért számokat adja: dc 514, dnb 329, home cs
  487, away cs 536, odd_even 336, ou 364.
- Nyitva: kalibráció (`calibration`) és lefedettség (`coverage`) a 4 új piacra.

#### E4b — kalibráció és lefedettség (kész, 2026-12-21)

- `calibration`: `actual_expr` a dc, dnb, odd_even, home/away_clean_sheet
  piacokra. A dc-nél a két nyertes kiválasztás is igaz — a kalibráció
  kiválasztásonként számol, ezért ez helyes. Ismeretlen piac marad 400.
- `coverage`: a három fix mező mellé 5 új mező került (`pred_dc`, `pred_dnb`,
  `pred_odd_even`, `pred_home_clean_sheet`, `pred_away_clean_sheet`). A régi
  mezők és a kliens DTO-ja változatlan; a döntés (4. pont) miatt nem a
  soronkénti forma jött be, mert az a kliens és a tesztek átírását kérte volna.
  A SQL három join helyett egy join + `FILTER` (count DISTINCT marad).
- Teszt: `coverage_and_calibration_count_the_new_markets` (coverage 5 új mező
  = 1, dc kalibráció 2/3 találat, dnb/odd_even/clean sheet 0.5, ismeretlen
  piac 400).
- Dev DB (12-18 – 12-21): a napi lefedettség mind a 8 piacon ugyanaz
  (130 / 496 / 36 / 11). A dc kalibráció közel egyenes (0.553 jósolt → 0.551
  tényleges; 0.750 → 0.761).
- A futó daemon még a régi binárist használja; a live válaszhoz újra kell
  telepíteni.

- `top1_hits`: a 4 új piac ága ugyanazzal a feltétellel, mint E1.
- `calibration`: a 4 új piac `actual_expr`-je; ismeretlen piac marad 400.
- `coverage`: a 3 fix mező helyett **piaconkénti sor** (`date`, `market`,
  `predicted`) vagy új mezők. Ez publikus API-változás: a kliens
  `ModelCoverageDTO`-ját is frissíteni kell, ezért külön döntés (lásd 4.).

### E5 — Futtatás és élő ellenőrzés

1. Teszt-DB: migráció nélkül, csak a meglévő sémán; `cargo test -p football-api
   --test model_diagnostics -- --test-threads=1`.
2. Száraz futás a dev DB-n:
   `footballctl prediction-measure --from 2026-12-18 --to 2026-12-21`
   → piaconként kiírt minta, Brier, piac-Brier, bootstrap CI.
3. `--apply`, majd `GET /v1/model/markets` és `GET /v1/model/overview`:
   a mért piacok száma 3 → 7 (odd_even piaci minta nélkül).
4. A Modell oldal újranyitása: a piac-táblázat és a kalibráció-választó
   mutatja-e az új piacokat.

Elfogadási szám: a minta nagyságrendje egyezzen az 1.1 táblázattal
(dc ≈ 262, dnb ≈ 159, clean sheetek ≈ 160, odd_even = 0 piaci minta).

### E6 — Dokumentáció (kész, 2026-12-21)

- `docs/operations/` bejegyzés a mérés futtatásáról és a piac-aliasról.
- Checkpoint: mért piacok száma, minta, verdikt, nem ellenőrzött részek.

Megvalósítás (2026-12-21): `docs/operations/predikcio-meres.md` — futtatás
(száraz és `--apply`), a 8 piac és a minta forrása, a dc/double_chance alias
leépezése és miért összeg 2 (Brier/log-loss/top-1), ellenőrzés SQL-lel és
`/v1/model/markets`-csel, ismert korlátok.

## 3. Amit a kiterjesztés nem old meg

- Az odd_even piaci Brierje forrás híján nem lesz; a verdikt
  `no_market_baseline` marad. Új forrás kell hozzá, nem kód.
- A dnb és clean sheet minta 3 nap alatt ~160: a CI széles, egy hét alatt sem
  lesz szűk. A verdiktet csak akkor szabad komolyan venni, ha a CI nem
  tartalmazza a nullát.
- A mérés továbbra is kézi parancs. Automatikus napi futtatás külön szelet
  (worker job), és launchd/daemon érintése miatt külön döntés.

## 4. Döntési pontok

1. **odd_even**: mérjük modell–bázis alapon (piaci minta NULL), vagy hagyjuk ki
   a mérésből, amíg nincs forrás? Javaslat: mérjük, mert a bázis-verdikt
   önmagában is hasznos, és a UI tudja kezelni a hiányzó piaci Briert.
2. **Lefedettség végpont**: új mezők a régi DTO-ban (kliens kompatibilis,
   de duplikált), vagy soronkénti forma (tiszta, de kliens + teszt változik)?
   Javaslat: soronkénti forma, mert a 9 piacra a fix mezők nem skálázódnak.
3. **Mérési ablak**: a 3 régi piac ablaka 2026-10-28-tól szól, az új piacoké
   2026-12-18-tól. Maradjon piaconként eltérő ablak (helyes, de nem
   összehasonlítható), vagy közös ablak a 12-18 utáni időszakra? Javaslat:
   piaconkénti ablak marad, az oldal a minta méretét is kiírja.
