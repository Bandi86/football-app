# 2026-12-15 — Segunda División [UY]: két „2026/27” season-sor egyesítése

Állapot: **terv, jóváhagyásra vár.** Adat nem változott.

## 1. Megállapítás

A `Segunda División` [UY] verseny (`01a1fb4c-cce7-714b-bfb7-a969244b438a`)
meccseihez két külön `core.season` sor tartozik, mindkettő „2026/27” címkével:

| Season-sor | Tulajdonos verseny | Meccs a Segunda División [UY]-ban |
|---|---|---|
| `01a1e933-6b8a-771b-ad14-028c852c8904` | LaLiga 2 [ES] | **30** |
| `01a1fb4c-cce7-714b-bfb7-a96af8e56bab` | Segunda División [UY] | **104** |

A 30 sor a v1-importból maradt: a versenyük már Segunda División [UY], de a
`season_id` a LaLiga 2 2026/27 szezonjára mutat. Mind a 30 forduló nélküli
(`round_label` NULL), 27 `finished`, 3 `canceled`; dátumuk 2026-05-22 …
2026-10-12. Köztük van a 3 `canceled` duplikátum (Atenas–Colon,
Colon–Cerrito, Colon–Rentistas) és a forduló nélküli `finished` sor
(Oriental–Miramar). Ezért ülnek a canceled sorok másik `season_id`-ban, mint a
finished sorok.

A verseny saját szezonjai: 2022 (91), 2023 (113), 2024 (141), 2025 (169),
2026 (89), 2026/27 (104). Összes meccs 737, ebből 30 a LaLiga 2 szezonjában.
`season_id` NULL meccs: 0.

## 2. Rendszerszintű-e?

- Azonos `(competition_id, label)` duplikátum: **0** az egész DB-ben (btrim +
  upper normalizálás után is 0). Két azonos címkéjű szezon-sor egy versenyen
  belül nincs.
- **Más versenyhez tartozó seasonre mutató meccs viszont van: 14 475 sor,
  13 versenyben.** Tehát a jelenség rendszerszintű, nem csak a Segunda
  Divisiónnál fordul elő.

A LaLiga 2 [ES] 2026/27 szezonjában (`01a1e933-6b8a-…`) 564 meccs van, ebből
csak 456 a LaLiga 2 sajátja: 67 Primera Nacional [AR], 30 Segunda División
[UY], 11 Primera B [CL].

A 13 verseny (meccs-verseny → season-verseny, sorok száma):

| Meccs-verseny | Season-verseny | Sorok |
|---|---|---|
| 1. Liga Classic [CH] | Challenge League [CH] | 10 950 |
| Serie A [BR] | Serie A [IT] | 2 004 |
| Serie B [BR] | Serie B [IT] | 1 206 |
| 1st Division [DK] | 1. Division [NO] | 93 |
| 3rd Division [DK] | 3. Division [NO] | 89 |
| Primera Nacional [AR] | LaLiga 2 [ES] | 67 |
| Segunda División [UY] | LaLiga 2 [ES] | 30 |
| Primera B [CL] | LaLiga 2 [ES] | 11 |
| World Cup U17 [XX] | Group I / K / L [XX] | 18 |
| Super League [ID] | Super League [UZ] | 3 |
| FA Women's Super League [GB-ENG] | Premier League [GB-ENG] | 2 |
| Serie C [IT] | Serie A [IT] | 1 |
| Premier League International Cup | Premier League Cup [GB-ENG] | 1 |

A tábla a `season_id`-n keresztüli hivatkozást méri; a `core.standing`
táblában 2 sor mutat a LaLiga 2 szezonra (ezek LaLiga 2-állások, nem
érintettek).

## 3. Döntés

**A két „2026/27” season-sort a meccsek `season_id`-jének átírásával
egyesítjük: a 30 meccs a verseny saját 2026/27 szezonjába kerül**
(`01a1fb4c-cce7-714b-bfb7-a96af8e56bab`). A `core.season` táblában nem
törlünk és nem módosítunk semmit; a LaLiga 2 szezonja megmarad, 564 → 534
meccsel (456 saját + 67 + 11).

Miért ez a cél:
- a 30 sor versenye már most is Segunda División [UY]; a season a rossz;
- a 104 soros 2026/27 szezon a verseny saját sora, a fordulókkal (12–26) és a
  finished survivorökkel.

Külön kérdés (nem ennek a tervnek a része): a verseny évszámos (2022–2026) és
split-year (2026/27) címkéi **45 versenynél** átfednek időben; ez egy nagyobb,
rendszerszintű döntés. A 2026 vs 2026/27 kettősség a Segunda Divisiónnál is
megvan (2026: 89 meccs, 2026/27: 104).

## 4. Végrehajtási terv (auditált, idempotens)

Script: `scripts/archive/2026-12/corrections-2026-12-15-segunda-division-uy-season-merge.sql`
(a következő szelet, külön jóváhagyásra; itt még nincs meg).

### 4.1 Előfeltételek (a script megáll, ha nem teljesülnek)

1. A feltétel (`competition_id = 01a1fb4c-cce7-714b-bfb7-a969244b438a` ÉS
   `season_id = 01a1e933-6b8a-771b-ad14-028c852c8904`) pontosan **30** sort ad.
2. Mindkét season-sor létezik, és a cél-szezon a Segunda División [UY]-hoz
   tartozik.
3. A cél-szezonban a `2026/27` címke; a régi szezon `competition_id`-ja
   LaLiga 2 [ES].
4. A 30 sorból egyik sem hivatkozik `core.standing`-re (0 sor).

### 4.2 Dry-run (alapértelmezett)

- Kiírja a 30 meccset (id, dátum, hazai, vendég, állapot).
- Kiírja az átfedéseket a cél-szezon 104 meccsével (azonos csapatpár,
  ≤ 2 nap): jelenleg **4** pár — Atenas–Colon, Colon–Cerrito (ezek a 4 új dedupe
  párból 2), valamint Oriental–Miramar és Colon–Rentistas (a 2 kihagyott pár).
  Az átfedés a merge után versenyen belüli duplikátum lesz; a dedupe külön
  lépés.
- Kiírja a rollback listát (30 `UPDATE core.match SET season_id = '01a1e933…'`).
- Semmit nem ír (a tranzakció ROLLBACK).

### 4.3 Apply (csak `-v apply=true`)

Egy tranzakcióban:

1. `UPDATE core.match SET season_id = '01a1fb4c-cce7-714b-bfb7-a96af8e56bab'`
   a fenti feltétellel, `RETURNING id` (várt: 30).
2. 30 `ops.audit_event` sor: `action = 'match_season_correction'`,
   `subject_kind = 'match'`, `subject_id = meccs id`,
   `detail.policy = 'segunda-division-uy-season-merge-2026-12-15'`,
   `from_season_id`, `to_season_id`, `competition_id`, `old_row`.

### 4.4 Utóellenőrzés

- e verseny meccsei idegen seasonben: 30 → **0**;
- cél-szezon meccsszám: 104 → **134**;
- LaLiga 2 2026/27 szezon: 564 → **534** (saját 456, Primera Nacional 67,
  Primera B 11);
- összes meccs és `ops.dedupe_archive` változatlan;
- `footballctl integrity-check match-refs`: 0.

### 4.5 Idempotencia

A feltétel `season_id = 01a1e933-6b8a-…`-ra szűr, ezért a második futás
0 sort ír, 0 audit sort ad.

### 4.6 Visszaállítás

1. `UPDATE core.match SET season_id = '01a1e933-6b8a-771b-ad14-028c852c8904'`
   azon a 30 id-n, amelyet az audit `detail->>'batch'` alapján ad;
2. 30 `match_season_correction_rollback` audit sor;
3. mivel season-sor nem törlődik és nem módosul, a visszaállítás teljes.

## 5. Sorrend a mostani dedupe-listával

A 4 új dedupe pár közül 3 duplikátuma (Atenas–Colon, Colon–Cerrito,
Colon–Rentistas) a LaLiga 2 szezonban ül, a survivorök a Segunda 2026/27-ben.
Ezért a javasolt sorrend:

1. ez a season-merge (30 sor átírása);
2. a 4 (vagy 5, ha a Colon–Rentistas is) dedupe pár apply-ja;
3. a 2 kihagyott pár (Oriental–Miramar, Colon–Rentistas) döntése.

Ha a dedupe előbb fut, a törölt sor eltűnik a LaLiga 2 szezonból, és a merge
már csak 27–29 sort ír át; a feltétel (30) akkor nem teljesül, ezért a script
a dedupe utáni állapotra külön számot kap.

## 6/a. Script és dry-run (2026-12-15)

Script: `scripts/archive/2026-12/corrections-2026-12-15-segunda-division-uy-season-merge.sql`
(letrejött, **alkalmazva nincs**). Dry-run eredménye:

- javítandó sor: **30** (27 `finished`, 3 `canceled`, mind forduló nélküli; 2026-05-22 … 2026-10-12);
- átfedés a cél-szezon 104 meccsével (azonos csapatpár, ≤ 2 nap): **4** pár
  (Atenas–Colon, Colon–Cerrito, Colon–Rentistas, Oriental–Miramar);
- rollback lista: 30 `UPDATE core.match` utasítás;
- utóellenőrzés dry-runban: idegen seasonű sor 30, cél-szezon 104, LaLiga 2 szezon 564,
  összes meccs 1 236 317, audit sor 0.
- Apply-teszt tranzakcióban + ROLLBACK: UPDATE 30, majd második futás 0; javítás
  után idegen seasonű sor 0, cél-szezon 134, LaLiga 2 szezon 534, összes meccs
  változatlan, audit 30; a cél-szezonban 5 duplikált pár (a 4 fenti + Colon–Tacuarembó),
  amit a 47 páros dedupe-lista töröl.

Az „19 pár” mérés: a 47 páros listából az archivált 20 duplikátumból 19-nek a
`season_id`-je a LaLiga 2 [ES] 2026/27 szezon volt (1 a Segunda saját 2026/27-ében).
A 19 már törölt sor; a mostani élő 6 duplikátumból 3 canceled + 1 finished van
a LaLiga 2 szezonban (a 30 sor része), 1 a cél-szezonban (Colon–Tacuarembó),
1 a 2026-os szezonban (Uruguay–La Luz).

## 7. Rendszerszintű folytatás (külön szelet)

A 13 verseny, 14 475 sor külön döntést kér. Legfontosabb: a Serie A/B [BR]
meccsek olasz Serie A/B szezonokra mutatnak (2 004 + 1 206 sor) — ott a
season-verseny más ország; a CH 1. Liga Classic 10 950 sora saját országon
belüli versenyre mutat. Ezeket nem érinti ez a terv.
