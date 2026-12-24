# Előrejelzés minden közelgő meccsre és összehasonlítás a Forebettel

2026-12-23 óta a worker napi előrejelzést ír minden közelgő meccsre, és külön
paranccsal összevethető a Forebet saját tippjeivel. Minden szám as-of: a
becslés a cutoff (a futtatás ideje) ELŐTT lezárt meccsekből készül.

## Piacok és modell

Egy modellverzió: `dixon-coles-eb-v2-temp-opp-rho-blend-w30-h1460-cntcal` (2026-12-24 óta; a `-w30` a keverési súly és az `ou`-vonál javítás, a `-h1460` a gólmodell 1460 napos ablaka).

- **Gólpiacok** (a meglévő motor): 1x2, btts, ou 0.5–4.5, dc, dnb, odd_even,
  home/away clean sheet, pontos eredmény (top 10 + other). Dixon–Coles +
  ellenfél-korrigált (IPF) erőbecslés + illesztett rho + hőmérséklet-kalibrálás.
  A gólmodell IPF erőbecslése 1460 napos (4 év) ablakból, 365 napos
  felezési idővel, K = 8 (2026-12-24: a 1460 nap minden piacon javít a
  365/730 naphoz képest; a felezési idő 365 a 180-nál jobb). Az xG-alapú
  erősség kapcsoló (`USE_XG_STRENGTH`, alap `false`): a fedett meccseken a
  `fact.match_team_stats` `expected_goals`-t használná a gól helyett, de az
  as-of mérés (11-20–12-23, fedett részhalmaz 304 validáló meccs) nem mutatott
  érdemi javulást (MEAN 0.20825 → 0.20810, a zaj alatt), ezért ki van kapcsolva.
- **Piaci keverés** (`-blend`): a 1x2, ou 2.5, btts, dc, dnb, clean sheet és
  odd_even gólpiacokat a kickoff előtti utolsó `match_odds` megfigyelés
  de-vigelt valószínűségeivel keveri, log-lineárisan, `BLEND_WEIGHT = 0.3`
  modell-súllyal (`market::blend_log_linear`). Ahol nincs piaci ár, a modell
  értéke marad. Az `ou`-nál csak a 2.5-es vonal keveredik (a piaci ár erre
  szól), a 0.5–4.5 többi vonala a modell értéke. A Forebet nem számít piaci
  forrásnak.
- **Sárgalap**: over/under 3.5, 4.5, 5.5. **Szöglet**: over/under 8.5, 9.5,
  10.5. Poisson-eloszlás a csapatok ellenfél-korrigált (IPF) várható
  darabszámából (`fact.match_stats.home_yellow/away_yellow`,
  `home_corners/away_corners`), 365 napos ablak, 180 napos felezési idő,
  `K = 8`, hőmérséklet-kalibrálással (`-cntcal`: sárgalap T = 1.2, szöglet
  T = 3.0). A hiányzó statisztika kimarad, nem nulla.

A sorok az `analytics.prediction` táblába kerülnek (`quality = ok`,
`as_of = cutoff`, `inputs_hash` a bemenetek ujjlenyomata).

## Automatikus napi futás

A worker ciklusa a tick után, a napi mérés ELŐTT futtatja.

- **Mikor:** helyi (Europe/Budapest) idő szerint `FORECAST_AT` után egyszer
  (alap 08:15, 8 óra után, a 08:30-as mérés előtt).
- **Ablak:** a mostani időponttól `FORECAST_WINDOW_HOURS` óra (alap 72); csak
  a nem terminális státuszú meccsek (`finished`/`postponed`/`cancelled`/
  `awarded` kimarad).
- **Dupla futás ellen:** ha a verzióra van 20 óránál fiatalabb
  `analytics.prediction` sor, a kör kihagyja. Hiba után 60 percig nem
  próbálkozik újra.
- **Napló:** `napi előrejelzés kész` (`cutoff`, `until`, `matches`,
  `predicted`, `skipped`, `written`, `cards`, `corners`, `elapsed_ms`).
  Utána `Forebet-összehasonlítás napi trend` sorok: az utolsó 3 nap as-of
  Brierje piaconként, az előző 3 nappal összevetve (csak napló, nem ír).
  A hiba nem érinti az előrejelzést (`WARN` sor).

| Változó | Alap | Mit tesz |
|---|---|---|
| `FORECAST_ENABLED` | `true` | `false` = a worker nem jelez előre |
| `FORECAST_AT` | `08:15` | helyi `HH:MM`, ez előtt nincs futás |
| `FORECAST_WINDOW_HOURS` | `72` | előretekintő ablak órában (1–240) |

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

2026-12-24-i futás, kevert modell: 1491 közös meccs a Forebettel; lezárt:
1491 (gólpiacok), 314 (sárgalap), 323 (szöglet) — a szöglet/sárgalap csak
ott mérhető, ahol van `fact.match_stats`.

| piac | egyezés% | átlag\|Δp\| | saját Brier | Forebet Brier | saját top1 | Forebet top1 |
|---|---|---|---|---|---|---|
| 1x2 | 51.0% | 0.091 | 0.2091 | 0.2076 | 46.5% | 46.6% |
| btts | 56.3% | 0.115 | 0.2478 | 0.2610 | 53.8% | 51.8% |
| ou25 | 54.1% | 0.135 | 0.2463 | 0.2635 | 54.9% | 54.9% |
| exact_score | 16.6% | — | — | — | 11.0% | 9.6% |
| cards (4.5) | 78.7% | 0.141 | 0.2123 | 0.2267 | 68.5% | 65.6% |
| corners (9.5) | 27.7% | 0.191 | 0.2618 | 0.2555 | 53.9% | 52.0% |

A keverés nélküli verzió ugyanezen az ablakon (2026-12-23-i futás):
1x2 0.2116, btts 0.2488, ou25 0.2470. A keverés mindhárom gólpiacot
javította (1x2 +0.0025, btts +0.0010, ou25 +0.0007 Brier).

2026-12-24-én a `forecast-run --apply` 168 meccsre 8232 sorral (49 sor/
meccs: 37 gólpiac + 6 sárgalap + 6 szöglet) írt a `-blend` verzióra.

## Ismert korlátok

- A sárgalap/szöglet mérés a `fact.match_stats` lefedettségéhez kötött; a
  lezárt meccsek egy része (pl. sárgalapnál a minta ~21%-a) kimarad.
- A darabszám-piacok hőmérséklet-kalibrálása 2026-11-01–12-22 as-of
  backtesttel készült (tanító 11-01–11-25, validáló 11-26–12-22): sárgalap
  4.5 valid Brier 0.2174 → 0.2170 (T = 1.2), szöglet 9.5 0.2633 → 0.2492
  (T = 3.0; ezzel jobb a Forebet 0.2555-nél). A szöglet-modell
  diszkriminációja gyenge (illesztett logisztikus meredekség 0.15), ezért a
  T = 3.0 közel a bázisaránál hagyja a 9.5 vonal esélyét; a 8.5/10.5 vonal
  optimális T-je 2.7/2.8, ott a 3.0 kicsit túl lapos.
- A keverés csak ott hat, ahol van kickoff előtti piaci ár; a sárgalap és a
  szöglet nincs keverve (nincs hozzá `match_odds`).
- A `prediction-compare-forebet` a `forebet.markets` blokkot olvassa; ha egy
  meccsnél nincs `prob_split`, az a piac kimarad (nem találgatunk).
