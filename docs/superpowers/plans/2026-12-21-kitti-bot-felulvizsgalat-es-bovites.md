# Kitti Bot felülvizsgálat és bővítés (2026-12-21)

Státusz: K1–K4 megvalósítva (2026-12-21, lásd
`docs/checkpoints/2026-12-21/checkpoint.md`); K5 (teljes app design) külön program.
Előzmény: `docs/superpowers/specs/2026-12-15-kitti-bot-astra-javaslatok.md`.

## 1. Induló állapot (mért, 2026-12-21)

- `kitti_bot.pick_slip`: 16 szelvény, 31 láb; `ledger`: 14 nap; `lesson`: 17 sor.
- Utolsó szelvények: 12-18 (vesztes, −475), 12-19 (vesztes, −475);
  12-20 és 12-21 `no_bet`. Portfólió 8 550, drawdown 10%.
- Mai `generate` notes: `candidates=123 ... stake_mult=0.50 ... slips=0`.
- A modell (`dixon-coles-eb-v2-temp-opp-rho`) 9 piacot számol:
  `1x2`, `ou`, `btts`, `dc`, `dnb`, `exact_score`, `odd_even`,
  `home_clean_sheet`, `away_clean_sheet`.
- Az odds-oldalon a következő 2 napra van `1x2`, `ou`, `btts`, `dc`,
  `double_chance`, `dnb`, `home_clean_sheet`, `away_clean_sheet`,
  `exact_score:*` quote.
- A forrásbővítés után a napi jelölt 123 (12-19: 1543), de a bot
  szabályai miatt `no_bet`.

## 2. Tanulságok (mért, nem vélemény)

1. **A bot a modell 9 piacából csak 2-t használ.** A `fetch_candidates`
   `p.market IN ('1x2','ou','ah')` szűrője miatt a `dc`, `dnb`,
   `exact_score`, `odd_even`, `*_clean_sheet` soha nem jelölt, pedig a
   modell és az odds is adja. Az `ah` viszont a modellben nincs → halott ág.
2. **A modell minden piacon a piac alatt van** (12-15-i mérés: 1x2
   0.2075 vs 0.1952; btts 0.2485 vs 0.2286; ou 0.2440 vs 0.2269), és a
   modell-eltérés a piac hibájával negatívan korrelál. Ezért a `no_bet`
   helyes; a piacbővítés önmagában nem hoz pozitív EV-t, csak több
   mérhető adatot.
3. **A tanulási napló nem tanul.** A `lesson` tábla csak a vesztes lábakat
   rögzíti (17/17 „nem talált”), a `next_action` sablon szöveg
   („review: piac, odds-forrás és modellkonfidencia ellenőrzése”), és
   `no_bet` naphoz egyáltalán nincs sor. Nincs benne összesítés
   (piaconkénti találati arány, edge-kalibráció, miért nem volt fogadás).
4. **A kombinált/téma szelvények edge-e a régi képletet használja.**
   A `combined_candidates` és a `select_slips` kombinált ága
   `p - 1.0/odds`-ot számol, miközben a 12-15-i szabály szerint minden
   edge a devigolt fair p-hoz mérendő. Ugyanaz a szabály kétféleképpen él.
5. **A frissesség-szűrő szigorú.** `o.observed_at > now() - fresh_hours`
   (alap 24 óra) a `match_odds` megfigyelés idejére szűr; a forrásbővítés
   után ez a jelöltek egy részét kiejti, és a `no_bet` oka nem látszik a
   notes-ban (csak a jelöltszám).
6. **Az app Kitti Bot oldala nem magyarázza a döntést.** A `no_bet` napon
   csak a „nincs szelvény” sor jelenik meg; a döntési panel a
   `decision_notes`-ból dolgozik, de a kiesés okai (hány jelölt bukott el
   edge/odds/frissesség miatt) nincsenek benne. A design a régi
   kártyás nyelv: 5 KPI-kártya egy sorban, 8 pt sarok, nincs állapot-sáv,
   nincs szelvény-eredmény színkódolás, nincs szűrő, a portfólió-görbe
   fix 80 pt magas és tengely nélküli.

## 3. Javasolt szeletek

| # | Szelet | Tartalom | Kockázat |
|---|---|---|---|
| K1 | **Döntés-magyarázat és tanulási napló** | `generate_day` notes bővítése kiesési okokkal (edge/odds/frissesség szerinti darabszám); `lesson` írása `no_bet` napra is; piaconkénti összesített tanulság (találati arány, átlag edge, modell vs piac) a `settle_day`-ben; a kliens ezt jeleníti meg. | alacsony, csak olvasás + saját tábla |
| K2 | **Edge-egységesítés** | a kombinált/téma ág is fair p-hoz mérjen (a lábak fair p-jének szorzata); `ah` kivétele a szűrőből; teszt. | alacsony, szabályváltozás → `RULE_VERSION` emelés |
| K3 | **Piacbővítés méréshez** | `dc`, `dnb`, `odd_even`, `*_clean_sheet`, `exact_score` bekötése a jelöltlekérdezésbe (a modell és az odds már adja), de csak **mérő/kísérleti** módban, amíg a modell a piac alatt van. | közepes: több fogadás, ezért csak kísérleti |
| K4 | **Kitti Bot oldal design** | állapot-sáv (miért nincs fogadás), KPI-k átrendezése, szelvény-kártya eredmény-színekkel, görbe tengellyel/drawdown sávval, szűrő (nyitott/lezárt), üres állapot magyarázattal, egységes `AppTheme` tokenek. | alacsony, UI |
| K5 | **Teljes app design** | a `2026-12-16-app-reform-reszletes-terv.md` szerinti design-rendszer (bal sín, közös komponensek, tipográfia) átvezetése. | nagy, több szelet |

## 4. Javaslat sorrendre

K1 → K2 → K4 → K3 → K5. Az első kettő a bot helyes működését és a
tanulságok láthatóságát adja; a K4 a Kitti Bot oldalt; a K3 csak mérés
után; a K5 külön program.

## 5. Nyitott kérdések (jóváhagyás előtt)

1. Melyik szelettel induljunk?
2. A „design” a Kitti Bot oldalra értendő (K4), vagy a teljes appra (K5)?
3. A K3 piacbővítés csak kísérleti (experiment) módban fusson-e, amíg a
   modell a piac alatt van?
