# Modell oldal — felülvizsgálat és bővítés (2026-12-21)

Ugyanaz a folyamat, mint a Kitti Bot oldalon (K1–K4): előbb mérés, aztán
javítás, aztán design, végül ellenőrzés. A cél nem új modell, hanem hogy az
oldal igazat és érthetőt mondjon a meglévő modellről.

## M1 — Felmérés (mért állapot)

A futó daemon (`/v1/model/*`) és a `football_v2_dev` adatbázis válaszaiból:

| Megfigyelés | Mért érték | Következtetés |
|---|---|---|
| Overview | 236 104 predikció, 3 mért piac, ablak 2026-10-28 – 2026-12-20 | A modell 9 piacra ad predikciót, de csak 3 van mérve |
| 1X2 | Brier 0.205, bázis 0.222, piac 0.187 | A bázist veri, a piacot nem |
| BTTS | Brier 0.247, bázis 0.250, piac 0.234 | Nincs kimutatható előny |
| OU | Brier 0.271, bázis 0.250, piac 0.239, n=132 | Rosszabb a bázisnál |
| Kalibráció 1X2 | 6. sáv: jósolt 54.2%, tényleges 64.7% (n=119) | A modell a magas sávokban alábecsül |
| Lefedettség 2026-12-19 | 29 778 „lezárt” meccs | **Hibás**: a valós szám 514 |

Három hiba a végpontokban:

1. **Lefedettség túlszámolás.** A `count(*)` három predikció-`LEFT JOIN`
   mellett a sorok szorzatát számolta. 2026-12-19: 29 778 a valós 514 helyett,
   2026-12-18: 7 812 a valós 142 helyett. Javítás: `count(DISTINCT m.id)`.
2. **Value bet edge nem fair.** Az edge a nyers `1/odds`-hoz mért, nem a
   margin nélküli piachoz — a Kitti Bot 2026-12-15. óta fair edge-et használ,
   így a két oldal ugyanarra a kimenetre más számot adott.
3. **Value bet lista szűk és késő.** A kemény
   `identity.source_entity_ref` + `stage.observation` JOIN miatt a 232 mai
   árajánlatból csak 3 jelölt maradt, és a már elkezdődött meccsek is
   bekerültek. Javítás: `LEFT JOIN` a forrásrekordra, `m.kickoff_at > now()`,
   forrás-link csak akkor, ha van valódi rekord.

A de-vig számítás a Kitti Bot szabályát követi: csak a piac kanonikus
kimeneteit összegezzük (1X2: home/draw/away; OU: over/under; DC: három;
DNB: home/away; odd_even; clean sheet: yes/no). Ha a csoport nem teljes,
a fair érték NULL, és a nyers implied-re esünk vissza. Ez kötelező, mert a
Tippmix `btts` piaca vegyes kimeneteket (`01`, `02`, …) is tárol: nélküle a
fair valószínűség 0.075re esett egy 1.99-es oddsnál.

## M2 — Backend javítás (kész)

- `rust/crates/api/src/routes/model.rs`
  - `coverage`: `count(DISTINCT m.id)`.
  - `value-bets`: fair (de-vig) edge, csak jövőbeli meccsek, a Kitti Bot
    piac-készlete (1x2, ou, dc, dnb, odd_even, clean sheetek), `LEFT JOIN`
    forrásrekord, edge szerint csökkenő sorrend, új `raw_implied` mező,
    üres `source_url`, ha nincs forrás-rekord.
- Új integrációs teszt: `rust/crates/api/tests/model_diagnostics.rs`
  - lefedettség: két lezárt meccs, az egyikhez 3 predikció → `finished=2`,
    `pred_1x2=1`;
  - value bet: 1.50/4.00/5.00 odds → fair 0.597, modell 0.70 → edge 0.103;
    a lejátszott meccs nem jelenik meg.

Élő ellenőrzés a telepített daemonon (2026-12-21 12:0x):

- `GET /v1/model/coverage?from=2026-12-18&to=2026-12-21` → 142 / 514 / 342 / 2
  (a valós számok).
- `GET /v1/model/value-bets?date=2026-12-21&min_edge=0.05` → 45 jelölt,
  a legnagyobb edge 27.6%, a fair piac és a nyers implied külön mezőben.

## M3 — Kliens (kész)

- `apps/FootballAppCore/Sources/FootballAppCore/ModelPresentation.swift` (új):
  állapot-mondat, piaci rangsor, kalibráció- és lefedettség-összegzés.
- `ModelModels.swift`: `raw_implied` (opcionális) mező.
- `apps/FootballApp/ModelView.swift`: újraírva a Kitti Bot nyelvével —
  állapot-sáv („a piac alatt / részben / felett”), KPI-k, modell–piac–bázis
  Brier-sávok, kalibrációs görbe a ferde vonallal, lefedettségi arány
  sávokkal, value bet kártyák edge-jelvénnyel (a top 10 látszik, a lista
  hossza kiírva), magyar piac-címkék (dc, dnb, páros/páratlan, kapott gól
  nélkül).

## M4 — Ellenőrzés

Lásd a napi checkpointot. Nem ellenőrzött: a kalibrációs görbe más piacokon,
és a value bet lista éles fogadási eredménye (a modell a piac alatt van, ezért
a nagy edge-ek inkább modellhibát jeleznek, nem nyereséget).

## Nyitott pontok

- A 6 nem mért piac (dc, dnb, odd_even, clean sheetek) mérése hiányzik; a
  measurement pipeline csak 1x2/ou/btts piacot ír.
- Az OU minta kicsi (n=132) és rosszabb a bázisnál: érdemes külön
  modell-verziót mérni, mielőtt a Kitti Bot OU lábat használ.
- A `overview.markets` a mért piacok száma; a felirat ezt már „mért piac”-ként
  mondja, de a DTO neve változatlan.
