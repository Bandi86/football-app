# Kitti Labor — napi futtatás (2026-12-23)

A Kitti Labor a core Kitti Buttől (`kitti_bot.*` portfólió) független mérés:
külön `kitti_lab.*` séma, lapos tét (1 egység/láb, `stake_unit = 1`), nincs
Kelly, nincs portfólió, nincs edge-kapu. A karok a backtest alap készlete
(`kittybot::lab::default_arms`, 18 kar), a piacok a 7 árazott piac
(`1x2,ou,btts,dc,dnb,home_clean_sheet,away_clean_sheet`; az `odd_even` nincs).

## Táblák

- `kitti_lab.run`: napi futás (helyi nap, `run_date`), modellverzió, `scope`,
  ablak (`date_from`, `date_to`), piacok, `samples`, `matches`, `stake_unit`.
  Egy napon, verzióra és scope-ra egy sor van: `scope = 'all'` (minden piac
  együtt) és piaconként `scope = 'market:<piac>'` (pl. `market:dc`).
- `kitti_lab.arm_result`: karonkénti eredmény a futáshoz (`bets`, `matches`,
  `excluded`, `staked`, `payout`, `profit`, `roi`, 95% CI, `hit_rate`,
  `avg_odds`, `avg_edge`). 2 láb alatt a CI `NULL` (nincs értelmes
  intervallum), nem hamis nulla.

Ugyanarra a `(run_date, model_version, scope)` kulcsra egy új futás felülírja
a régit (tranzakcióban).

## Több modellverzió és piac-szűrt futások (2026-12-23)

- A napi futás minden olyan **produkciós modellverzióra** lefut, amelyik az
  ablakban predikciót ad (a `-bt-` jelölésű hangoló változatok kimaradnak).
  Így a régebbi verzió (pl. `dixon-coles-eb-v1`) a saját történetén is mérődik,
  nem csak a legfrissebb.
- Verziónként egy `all` futás és piaconként egy-egy `market:<piac>` futás
  készül, ugyanazon a betöltött mintán; a piaci árakat a worker egyszer
  tölti be az ablakra, és minden verzió ugyanazt használja. A piac-szűrt
  futás csak az adott piac jelöltjeit pontozza, így a piacok nem keverednek;
  piac-szűrten csak a nem üres karok tárolódnak. A `scope` formátumát a DB
  kényszeríti: `all` vagy `market:%`.
- A karok a `default_arms()` listája (51 kar, benne a `high-odds-3.5-5.0` sáv).
  2026-12-24 óta a készlet stratégia-családokra bomlik: globális karok
  (19), piaconkénti alapmérték mind a 7 piacra, piaconkénti irányok (1x2
  hazai/vendég, ou over/under, btts igen/nem, dnb hazai/vendég, dc három
  kimenetel, clean sheet igen), piaconkénti `edge>=0.05` és favorit
  (`favorites<2.0`) karok, valamint `prob>=0.50` / `prob>=0.65` sávok.
  A 51 kar miatt a `tartsd` verdikt jelölt, nem bizonyított él: akkor erős,
  ha több egymást követő napon is a 0 felett van a CI.

## „5 Best of” (1,50–2,00 odds) — 2026-12-24

A labor egy külön napi stratégiát is mér (`kitti_lab.best_of_*` táblák):
minden nap (a meccsek UTC kickoff-dátuma szerint) a három használt piac
(`1x2`, `ou`, `btts`) `quality='ok'` jelöltjei közül az **1,50 ≤ odds ≤ 2,00** sávba eső, kalibrált
valószínűség szerint legjobb **5 külön meccs** ad egy kombinált szelvényt.
Meccsenként legfeljebb egy láb kerülhet be; ha egy nap nincs legalább 5
érvényes meccs, a nap `no_ticket` (nincs szelvény). A tét lapos: 1
egység/szelvény. A szelvény csak akkor nyert, ha minden láb nyert; egy
vesztes láb → vesztett (payout 0); a void láb (törölt/elhalasztott meccs,
döntetlen DNB, pontos vonal push) 1,00 oddsszal számít; a nyitott láb
nyitott szelvényt ad.

Mért mutatók: tipp-találati arány (nyert / (nyert + vesztett lábak)),
szelvény-siker (nyert / (nyert + vesztett szelvények)), ROI a lezárt
szelvényeken, átlagos kombinált odds. A void lábak nem rontják a találati
arány nevezőjét.

- **Napi worker:** a meglévő laborablakkal (30 nap, tegnapig, `LAB_AT`
  után) verziónként egyszer fut (`worker::best_of`), a `kitti_lab.best_of_run`
  sor létezése a „ma már kész” jel. A core `kitti_bot.*` portfóliót nem
  érinti.
- **Backtest / riport:** `footballctl kitty-bot best-of --from --to
  [--model-version] [--details] [--apply]`; a `lab-report --days N` külön
  „5 Best of” szakaszt ír a legutóbbi futásokról és napokról.
- **Táblák:** `kitti_lab.best_of_run` (napi összesítő futás),
  `best_of_ticket` (`model_version`, `match_date`, státusz, kombinált odds,
  láb-számok, payout/profit, `computed_on`), `best_of_leg` (rangsor, meccs,
  piac, kimenetel, odds, valószínűségek, edge, eredmény, magyarázat).

## Üres futás védelme (2026-12-26)

A 2026-12-25-i „nem hivatkozott” megfigyelés-tisztítás törölte a
`stage.observation.match_odds` sorokat (548 436), ezért a 2026-12-26-i napi
futás 0 mintát látott. A 0 mintás futás korábban felülírta a jó napi
eredményt, a Best of pedig törölte a szelvény-történetet. Javítás:

- `lab_store::store_reports` 0 mintás riportnál `EmptySampleError`-t ad,
  törlés és írás nélkül; a worker `warn`-ol, a hiba-throttle 60 perc múlva
  újrapróbálja, és a nap nem lesz hamisan „kész”.
- `best_of_store::store_run` 0 napos riportnál `EmptyBestOfError`-t ad, így a
  korábbi szelvények megmaradnak; a worker `NoDays` eredménnyel tér vissza.
- Az érintett sorok a CSV-ből visszatöltés után újraszámolódtak: 2026-12-26
  v1 11 920 minta / 1 822 meccs (előtte 0).

## Kar-verdikt

A `tartsd` jelölés 2026-12-26 óta a 51 karra Šidák-korrigált szintet használ
(`VERDICT_Z_CORRECTED = 3.03`, családszint 5%), mert a sima 95%-os CI 51 kar
mellett hamis „tartsd” jelölést ad. A `nyugdíjazd` marad a 95%-os szinten.

## Stratégia-változatok mérése (2026-12-26)

`footballctl kitty-bot best-of --from --to [--model-version] --variants`
ugyanazon a mintán méri egymás mellett a tárolt 5 lábas (1,50–2,00), a 3 lábas
(1,20–1,60) és a napi 1 lábas (1,50–2,00) változatot. Csak kiír, nem tárol; a
napi worker és a `--apply` továbbra is az 5 lábas stratégiát használja.

Mért példa (v1, 2026-11-26 – 12-25, 17 nap): best-of-5 ROI +40,2%, szelvény-
siker 11,8%; best-of-3 ROI +67,0%, siker 64,7%; best-of-1 ROI −1,9%. A 17
szelvény kis minta, ezért ez jelölés, nem bizonyított él.

A `lab-report` a legutóbbi `all` futásból verdiktet is ad karonként:
`tartsd` (a 95% CI a 0 felett), `nyugdíjazd` (legalább 200 láb és a CI a 0
alatt), `figyeld` (kevés minta vagy a CI tartalmazza a 0-t). A lista ROI
szerint csökkenő sorrendben jelenik meg, így a legjobb karok elöl vannak.
Részletek: `docs/decisions/2026-12-23-kitti-labor-kar-dontesi-keret.md`.

A stratégia-készlet 2026-12-24-i bővítése (19 -> 51 kar) a piaconkénti
riportban is látszik: a `market:<piac>` scope-ok a saját piacuk karjait
mutatják, köztük az irányokat és a favorit/edge szűrőket. A labor továbbra
is lapos tét, edge-kapu nélkül mér; nem ad fogadási tanácsot.

## Automatikus napi futás (worker)

A worker ciklusában, a ciklus-lock alatt, a tick és a napi predikció-mérés
után fut:

- **Mikor:** helyi (Europe/Budapest) idő szerint `LAB_AT` (alap 09:00) után
  naponta egyszer. A „kész” állapot a DB-ből jön: a nap csak akkor kész, ha
  minden várt verzióhoz és minden scope-hoz (`all` + 7 `market:*`) van sor a
  mai helyi napra. Ha egy verzió vagy piac kimaradt (megszakadt futás), a
  következő tick csak a hiányzó verziókat pótolja; egy verzió minden scope-ja
  egyetlen tranzakcióban íródik, így félkész verzió nem marad a DB-ben. Hiba
  esetén 60 perc múlva újrapróbál (`FailureThrottle`).
- **Ablak:** gördülő `LAB_WINDOW_DAYS` nap (alap 30), a helyi **tegnapi**
  napig (a mai meccsek még nincsenek lezárva).
- **Verzió:** a legfrissebb rögzített predikció verziója, vagy
  `LAB_MODEL_VERSION`.
- Napló: `napi Kitti Labor kész` (`run_date`, ablak, minta, meccsek, karok,
  `elapsed_ms`); hiba: `worker: napi Kitti Labor hiba, a ciklus folytatódik`.

### Beállítások (`LAB_*`)

| Változó | Alap | Mit tesz |
|---|---|---|
| `LAB_ENABLED` | `true` | `false` = a worker nem futtat labort |
| `LAB_AT` | `09:00` | helyi `HH:MM`, ez előtt nincs futás |
| `LAB_WINDOW_DAYS` | `30` | az ablak hossza napban |
| `LAB_MODEL_VERSION` | üres | nem üres: ezt a verziót méri a legfrissebb helyett |

Az alapértékek a kódban élnek, ezért plugin nélkül is működik. A `.env`-be írt
felülírás csak a daemon újratelepítésekor jut el a daemonhoz.

## Kézi futtatás és visszamenőleges töltés

```bash
set -a; . ./.env; set +a
cd rust
# csak kiírja a táblázatot:
cargo run -q -p footballctl -- kitty-bot lab --from 2026-12-18 --to 2026-12-22
# és el is menti a kitti_lab.* sémába (a nap alap: mai helyi dátum):
cargo run -q -p footballctl -- kitty-bot lab --from 2026-12-18 --to 2026-12-22 \
  --apply --run-date 2026-12-23
```

## Napi összehasonlító riasztás (2026-12-23)

A napi futás után naplóz (csak `warn`, nem ír adatbázist):

- **Kar ROI romlás:** a tegnapelőtti (legutóbbi korábbi) `all` futás és a mai
  `all` futás között, karonként, ha mindkettőben legalább 100 láb van, és a
  ROI legalább 10 százalékpontot romlott. Napló: `Kitti Labor riasztás: kar
  ROI romlott` (`arm`, `previous_roi`, `current_roi`, `drop`).
- **Piac Brier romlás:** a legfrissebb rögzített modellverzió (amelyik az
  ablakban van) utolsó két `analytics.measurement` sora között, piaconként,
  ha mindkettőben legalább 100 minta van, és a Brier legalább 0,02-dal nőtt.
  Napló: `Kitti Labor riasztás: piac Brier romlott` (`market`,
  `previous_brier`, `current_brier`, `increase`).

A ROI-romlás a gördülő 30 napos ablak cseréje miatt is bekövetkezhet (régi
meccsek kiesnek), nem csak új eredmény miatt: a riasztás jelzés, nem ítélet.

Az első napon nincs korábbi futás, ezért nincs riasztás; a mai futás lesz a
holnapi összehasonlítás alapja.

## Riport

```bash
footballctl kitty-bot lab-report --days 5            # napi `all` futások + verdikt (ROI szerint)
footballctl kitty-bot lab-report --days 5 --all-scopes  # minden scope listája
```

## Visszaállítás (migrációk)

- `0058_kitti_lab_best_of.sql`: `DROP TABLE IF EXISTS kitti_lab.best_of_leg,
  kitti_lab.best_of_ticket, kitti_lab.best_of_run;` (majd a migrációs sor
  törlése); a 0058 előtti állapot a `kitti_lab.run` / `arm_result` táblákat
  nem érinti.
- `0057_kitti_lab_scope_check.sql`: `ALTER TABLE kitti_lab.run DROP CONSTRAINT
  IF EXISTS run_scope_format_check;`
- `0056_kitti_lab_scopes.sql`: csak akkor vonható vissza, ha egy napra
  verzióként és scope-onként legfeljebb egy sor van; előbb törölni kell a
  többi sort, utána `ALTER TABLE kitti_lab.run DROP CONSTRAINT
  IF EXISTS run_run_date_model_version_scope_key; ALTER TABLE kitti_lab.run
  DROP COLUMN IF EXISTS scope; ALTER TABLE kitti_lab.run ADD CONSTRAINT
  run_run_date_key UNIQUE (run_date);`
- `0055_kitti_lab.sql`: `DROP SCHEMA kitti_lab CASCADE;` (csak a labor-adatot
  törli, a `kitti_bot.*` portfóliót nem).

## `odd_even` — nincs árforrás (2026-12-23)

A `stage.observation` `match_odds` payloadjában a piacnevek: `1x2`, `ou`, `dc`,
`btts`, `other`, `double_chance`, `home_clean_sheet`, `away_clean_sheet`,
`dnb`, `exact_score`, `total_goals_band`, `handicap`, `ht_1x2`,
`ht_double_chance`. Páros/páratlan (semmilyen néven: `odd_even`, `odd`,
`even`, `paros`, `paratlan`) nincs köztük: 0 találat. A piac ezért marad ki a
laborból; új forrás kell hozzá, nem kód.

## Kalibráció a 4 új piacra (2026-12-23)

Mérés (`dixon-coles-eb-v2-temp-opp-rho`, 2026-12-18 – 12-22, quality=ok,
as_of <= kickoff): a Brier-minimum sigmoid `a ≈ 1.02–1.04`, `b ≈ 0`, a nyers
és az illesztett Brier különbsége < 0.0001 (dc 0.2044, dnb 0.2174, home clean
sheet 0.1916, away clean sheet 0.1615). A minta alapján a helyes kalibráció
az azonosság; a görbét nem illesztjük a rövid mintára.

## Ellenőrzés

```sql
SELECT run_date, model_version, date_from, date_to, samples, matches, stake_unit
  FROM kitti_lab.run ORDER BY run_date DESC LIMIT 5;
SELECT arm, bets, staked, round(roi::numeric*100, 1) AS roi_pct
  FROM kitti_lab.arm_result ORDER BY run_id DESC, arm;
```

A core portfólió érintetlensége: a `kitti_bot.*` táblák sorai nem változnak.

## Visszaállítás

- Kikapcsolás: `LAB_ENABLED=false` a `.env`-ben + daemon újratelepítés.
- Kód: `git revert` a szelet commitjára.
- Táblák: a `kitti_lab` séma önálló; a `DROP SCHEMA kitti_lab CASCADE` csak a
  labor-adatot törli, a `kitti_bot.*` portfóliót nem érinti.
