# Előrejelzés minden meccsre és Forebet-összehasonlítás — design

Dátum: 2026-12-23
Státusz: jóváhagyott irány (a felhasználó a teljes implementációt kérte)

## Cél

1. Minden közelgő meccshez legyen napi előrejelzés: 1x2, btts, ou 2.5, pontos
   eredmény (a meglévő gólmodellel), és új sárgalap- és szöglet-modell.
2. A saját előrejelzés és a Forebet tippjei legyenek összevethetők közös
   meccseken: tipp-egyezés, valószínűség-eltérés, lezárt meccsen Brier és
   top-1 találat mindkét rendszerre.

## Döntések

- **Egy modellverzió** (`dixon-coles-eb-v2-temp-opp-rho`) hordozza a
  gólpiacokat és a darabszám-piacokat. Így az `analytics.prediction` egy
  meccsre egy pillanatban teljes képet ad, és a meglévő mérés, API és Kitti
  Labor változatlanul ugyanazt a verziót olvassa.
- **Darabszám-modell**: Poisson a csapatok ellenfél-korrigált (IPF)
  várható darabszámából, ugyanazzal az as-of történettel (365 nap, 180 napos
  felezési idő). A gólokra illesztett `OpponentAdjustedModel` közös kódot
  használ (`fit::count_matches_to_scored`). Vonalak: sárgalap 3.5/4.5/5.5,
  szöglet 8.5/9.5/10.5.
- **Napi futás a workerben** a tick után, a mérés előtt (alap 06:00 helyi,
  48 órás ablak, 20 órás őr). A számítás a `football-worker::forecast`
  modulban él; a `prediction-fit` CLI ugyanazt a `GoalsModel`-t használja.
- **Forebet-összehasonlítás külön riport** (`prediction-compare-forebet`),
  nem ír táblát és nem keveredik az `analytics.prediction`/`measurement`
  szemantikával. A Forebet `prob_split` sáv-sorrendje piaconként fix
  fordítás (1x2 [1,X,2], BTTS [No,Yes], OU/Cards/Corners [Under,Over]).
  A mérés tényleges kimenetele a kanonikus eredményből/statsból jön.
- **As-of backtest** (`--backtest`): naponta a 00:00 UTC cutofftal illesztett
  modell, írás nélkül; így a sárgalap/szöglet is mérhető a Forebettel
  szemben a visszamenőleges napokon.

## Visszaállítás

- Kód: a szelet commitjának revertje. Migráció nincs.
- Adat: a 2026-12-23-i előrejelzés-sorok a verzióra szűrve törölhetők
  (`analytics.prediction WHERE model_version='dixon-coles-eb-v2-temp-opp-rho'
  AND created_at >= ...`); a korábbi sorok érintetlenek.
