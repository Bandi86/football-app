# Kitti Labor — napi futtatás (2026-12-23)

A Kitti Labor a core Kitti Buttől (`kitti_bot.*` portfólió) független mérés:
külön `kitti_lab.*` séma, lapos tét (1 egység/láb, `stake_unit = 1`), nincs
Kelly, nincs portfólió, nincs edge-kapu. A karok a backtest alap készlete
(`kittybot::lab::default_arms`, 18 kar), a piacok a 7 árazott piac
(`1x2,ou,btts,dc,dnb,home_clean_sheet,away_clean_sheet`; az `odd_even` nincs).

## Táblák

- `kitti_lab.run`: napi futás (`run_date` egyedi, helyi nap), modellverzió,
  ablak (`date_from`, `date_to`), piacok, `samples`, `matches`, `stake_unit`.
- `kitti_lab.arm_result`: karonkénti eredmény a futáshoz (`bets`, `matches`,
  `excluded`, `staked`, `payout`, `profit`, `roi`, 95% CI, `hit_rate`,
  `avg_odds`, `avg_edge`). 2 láb alatt a CI `NULL` (nincs értelmes
  intervallum), nem hamis nulla.

Ugyanarra a `run_date`-ra egy új futás felülírja a régit (tranzakcióban).

## Automatikus napi futás (worker)

A worker ciklusában, a ciklus-lock alatt, a tick és a napi predikció-mérés
után fut:

- **Mikor:** helyi (Europe/Budapest) idő szerint `LAB_AT` (alap 09:00) után
  naponta egyszer. A „már futott ma” állapot a DB-ből jön: ha van
  `kitti_lab.run` sor a mai helyi napra, a kör kihagyja. Hiba esetén 60 perc
  múlva újrapróbál (`FailureThrottle`).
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
