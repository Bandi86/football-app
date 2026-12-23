# Előrejelzés minden közelgő meccsre és összehasonlítás a Forebettel

2026-12-23 óta a worker napi előrejelzést ír minden közelgő meccsre, és külön
paranccsal összevethető a Forebet saját tippjeivel. Minden szám as-of: a
becslés a cutoff (a futtatás ideje) ELŐTT lezárt meccsekből készül.

## Piacok és modell

Egy modellverzió: `dixon-coles-eb-v2-temp-opp-rho`.

- **Gólpiacok** (a meglévő motor): 1x2, btts, ou 0.5–4.5, dc, dnb, odd_even,
  home/away clean sheet, pontos eredmény (top 10 + other). Dixon–Coles +
  ellenfél-korrigált (IPF) erőbecslés + illesztett rho + hőmérséklet-kalibrálás.
- **Sárgalap**: over/under 3.5, 4.5, 5.5. **Szöglet**: over/under 8.5, 9.5,
  10.5. Poisson-eloszlás a csapatok ellenfél-korrigált (IPF) várható
  darabszámából (`fact.match_stats.home_yellow/away_yellow`,
  `home_corners/away_corners`), 365 napos ablak, 180 napos felezési idő,
  `K = 8`. A hiányzó statisztika kimarad, nem nulla.

A sorok az `analytics.prediction` táblába kerülnek (`quality = ok`,
`as_of = cutoff`, `inputs_hash` a bemenetek ujjlenyomata).

## Automatikus napi futás

A worker ciklusa a tick után, a napi mérés ELŐTT futtatja.

- **Mikor:** helyi (Europe/Budapest) idő szerint `FORECAST_AT` után egyszer
  (alap 06:00).
- **Ablak:** a mostani időponttól `FORECAST_WINDOW_HOURS` óra (alap 48); csak
  a nem terminális státuszú meccsek (`finished`/`postponed`/`cancelled`/
  `awarded` kimarad).
- **Dupla futás ellen:** ha a verzióra van 20 óránál fiatalabb
  `analytics.prediction` sor, a kör kihagyja. Hiba után 60 percig nem
  próbálkozik újra.
- **Napló:** `napi előrejelzés kész` (`cutoff`, `until`, `matches`,
  `predicted`, `skipped`, `written`, `cards`, `corners`, `elapsed_ms`).

| Változó | Alap | Mit tesz |
|---|---|---|
| `FORECAST_ENABLED` | `true` | `false` = a worker nem jelez előre |
| `FORECAST_AT` | `06:00` | helyi `HH:MM`, ez előtt nincs futás |
| `FORECAST_WINDOW_HOURS` | `48` | előretekintő ablak órában (1–240) |

A daemon csak újratelepítés után futtatja az új lépést:

```bash
cd rust && cargo build -p footballd --features obscura
cd .. && ./scripts/install-footballd-agent.sh
```

## Kézi futtatás

```bash
cd rust
set -a && . ../.env && set +a
cargo run -q -p footballctl -- forecast-run            # dry-run
cargo run -q -p footballctl -- forecast-run --apply    # írás
cargo run -q -p footballctl -- forecast-run --hours 24 --apply
```

A `prediction-fit --date ...` a régi kézi/backtest út maradt (gólpiacok,
`--as-of` cutofftal, külön `-bt-` verzióval).

## Összehasonlítás a Forebettel

```bash
# tárolt predikciók (előrejelzett meccsek): egyezés, átlagos eltérés
cargo run -q -p footballctl -- prediction-compare-forebet --from 2026-12-23 --to 2026-12-25

# as-of backtest lezárt napokra: naponta a napi 00:00 UTC cutofftal illesztett
# modell, írás nélkül; piaconként Brier és top-1 találati arány mindkét oldalra
cargo run -q -p footballctl -- prediction-compare-forebet --from 2026-12-18 --to 2026-12-22 --backtest

# meccsenkénti részletek (saját tipp vs. Forebet tipp)
cargo run -q -p footballctl -- prediction-compare-forebet --from 2026-12-23 --to 2026-12-25 --details
```

Piaconként a táblázat: közös meccsek száma, tipp-egyezés %, átlagos
valószínűség-eltérés, lezárt meccsek, saját és Forebet Brier, top-1 találati
arány. A pontost eredmény a Forebettel csak tipp-egyezésben és top-1
találatban hasonlítható (a Forebet ott nem ad valószínűség-sávot).

A Forebet `prob_split` sorrendje piaconként eltér, a fordítás fix:
1x2 `[1, X, 2]`, BTTS `[No, Yes]`, OU/Cards/Corners `[Under, Over]`.
A lezárt meccsek tényleges kimenetele a kanonikus eredményből (gólok,
sárgalap, szöglet) jön, nem a Forebet saját `hits` jelöléséből.

## Mért eredmények (2026-12-18 – 12-22, as-of backtest)

1492 közös meccs a Forebettel; lezárt: 1492 (gólpiacok), 314 (sárgalap),
323 (szöglet) — a szöglet/sárgalap csak ott mérhető, ahol van
`fact.match_stats`.

| piac | egyezés% | átlag\|Δp\| | saját Brier | Forebet Brier | saját top1 | Forebet top1 |
|---|---|---|---|---|---|---|
| 1x2 | 49.5% | 0.092 | 0.2116 | 0.2076 | 45.8% | 46.6% |
| btts | 56.2% | 0.117 | 0.2488 | 0.2608 | 53.2% | 51.8% |
| ou25 | 54.0% | 0.136 | 0.2470 | 0.2638 | 53.8% | 54.9% |
| exact_score | 16.6% | — | — | — | 11.0% | 9.6% |
| cards (4.5) | 78.7% | 0.141 | 0.2071 | 0.2254 | 69.7% | 66.2% |
| corners (9.5) | 27.8% | 0.191 | 0.2623 | 0.2559 | 53.6% | 51.7% |

2026-12-23-án a `forecast-run --apply` 110 meccsre 5390 predikciós sort írt;
a tárolt összehasonlítás 69 közös meccset talált (a Forebet frissítései
miatt).

## Ismert korlátok

- A sárgalap/szöglet mérés a `fact.match_stats` lefedettségéhez kötött; a
  lezárt meccsek egy része (pl. sárgalapnál a minta ~21%-a) kimarad.
- A darabszám-modell kalibrálatlan Poisson; a mérés alapján utólag
  hőmérséklet-scaling adható rá (a calibrate érintetlenül hagyja a cards/
  corners piacokat).
- A `prediction-compare-forebet` a `forebet.markets` blokkot olvassa; ha egy
  meccsnél nincs `prob_split`, az a piac kimarad (nem találgatunk).
