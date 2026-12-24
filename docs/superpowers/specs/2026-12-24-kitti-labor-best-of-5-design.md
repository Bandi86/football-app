# Kitti Labor — „5 Best of” (1,50–2,00 odds) stratégia

Státusz: jóváhagyott (a felhasználó 2026-12-24-én az „A tervet” választotta).

## Cél

A Kitti Labor mérjen egy plusz, napi stratégiát: minden nap az összes meccs és a
**három használt piac** (`1x2`, `btts`, `ou`) jelöltjei közül válassza ki a
**valószínűség szerint legjobb 5** tippet, de csak az **1,50–2,00 közötti
odds-sávban**. A riport mutassa naponta és összesítve, hogy az 5 tipp és a
belőlük álló kombinált szelvény mennyire sikeres. A `dc`, `dnb` és clean sheet
piacok 2026-12-24-i felhasználói döntéssel kimaradnak.

## Szabályok

- **Napi csoport:** a meccsek kickoff-dátuma UTC szerint (ugyanaz a nap-definíció,
  mint az `analytics` mérésnél és a labor ablakánál).
- **Jelölt:** meccs × piac × kimenetel a 3 használt piacon (`1x2`, `ou`,
  `btts`; a `dc`, `dnb`, clean sheet piacok 2026-12-24-i döntéssel
  kimaradnak), `quality='ok'`, `as_of <= kickoff`, kickoff előtti utolsó piaci
  ár (a labor megszokott szerződése).
- **Odds-sáv:** `1.50 <= odds <= 2.00` (mindkét határ beleértve).
- **Rangsor:** kalibrált modell-valószínűség (`calibrated_probability`) szerint
  csökkenő; egyenlőségnél determinisztikus kulcs dönt.
- **Egy meccs, egy láb:** meccsenként csak a sávba eső legvalószínűbb jelölt
  kerülhet be; a nap 5 legjobb meccs-jelöltje adja a **top 5** tippet.
- **Kevés jelölt:** ha egy nap nincs legalább 5 érvényes meccs-jelölt, aznap nincs
  szelvény (`no_ticket`), de a nap rögzül a riportban.
- **Szelvény:** 5 láb, lapos tét 1 egység/szelvény (nincs Kelly, nincs portfólió);
  kombinált odds = a lábak oddsának szorzata, kombinált valószínűség = a kalibrált
  valószínűségek szorzata.
- **Elszámolás:** a szelvény csak akkor nyert, ha minden láb nyert. Egy vesztes
  láb → vesztett szelvény (payout 0). Void láb (törölt/elhalasztott meccs, döntetlen
  DNB, pontos vonal push) 1,00 oddsszal számít, nem rontja a szelvényt. Ha van
  nyitott láb és nincs vesztes, a szelvény nyitott (a következő futás zárja).
- **Mért siker:** tipp-találati arány = nyert lábak / (nyert + vesztett lábak);
  szelvény-siker = nyert szelvények / (nyert + vesztett szelvények); ROI a lezárt
  szelvényeken. A void lábak kimaradnak a találati arány nevezőjéből.

## Hatókör és integráció

- **Kitti Labor** (`kitti_lab.*` séma): új táblák a meglévő `run` / `arm_result`
  mellett; a core `kitti_bot.*` portfólió érintetlen.
- **Napi worker:** a meglévő laborablakkal (30 nap, tegnapig, `LAB_AT` után) minden
  produkciós modellverzióra kiszámolja és eltárolja a napi szelvényeket; naponta
  egyszer, verzióként.
- **CLI backtest:** `footballctl kitty-bot best-of --from --to [--model-version]
  [--details] [--apply]`; `--apply` eltárolja a `kitti_lab.best_of_*` táblákba.
- **Riport:** a `footballctl kitty-bot lab-report --days N` új „5 Best of”
  szakasszal mutatja a legutóbbi futások összesítését és a legutóbbi napokat.
- **Nem része:** API-végpont, SwiftUI kijelzés, élő „mai tipp” generálás a még el
  nem kezdett meccsekre. A napi futás a lezárt tegnapi napig számol; a mai meccsek
  eredménye a következő napi futásban jelenik meg.

## Adatmodell (0058)

- `kitti_lab.best_of_run`: napi futás verziönként (`run_date`, `model_version`,
  `date_from`, `date_to`, `markets`, összesítő mutatók).
- `kitti_lab.best_of_ticket`: naponta és verziönként egy sor (`match_date`,
  `status`: `no_ticket|open|won|lost`, jelöltek/meccsek száma, kombinált odds és
  valószínűség, láb-számok, payout/profit, `computed_on`).
- `kitti_lab.best_of_leg`: szelvényenként legfeljebb 5 láb (rangsor, meccs, piac,
  kimenetel, vonal, odds, valószínűségek, edge, eredmény, magyarázat).
- Visszaállítás: `DROP TABLE kitti_lab.best_of_leg, kitti_lab.best_of_ticket,
  kitti_lab.best_of_run;` (majd a migrációs sor törlése).

## Megközelítések

1. Új kar a meglévő `default_arms`-ban — **elvetve:** a karok lábanként, független
   fogadásként pontoznak; a napi top 5 és a kombinált szelvény más mérési egység,
   a `LabCandidate`-ben pedig nincs nap-sem.
2. Külön modul + táblák a `kitti_lab` sémában — **választott:** nem érinti a core
   portfóliót és a meglévő 51 kart, mégis naponta mér és riportálható.
3. A core Kitti Bot napi szelvényei közé — **elvetve:** a portfólióhoz és a napi
   döntési logikához nyúlna, miközben a labor éppen a portfólió nélküli mérésre
   készült.
