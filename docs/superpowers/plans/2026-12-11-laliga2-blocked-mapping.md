# LaLiga 2 [ES] blokkolt meccsek — hova tartoznak (2026-12-11)

**Státusz: DRY-RUN, adatváltozás nem történt.** Csak SELECT-ek futottak a
`football_v2_dev` adatbázison. A cél-versenyt nem írtuk át.

## 1. Kérdés és módszer

A `FOREIGN_TEAMS_DOMESTIC_COMPETITION` blokkoló 54 meccset tart `LaLiga 2 [ES]`
alatt, pedig a csapatok argentin, chilei, uruguayi és portugál kódúak.

Cél-verseny meghatározása, két determinisztikus lépés:

1. **Azonos pár:** van-e ugyanennek a két csapatnak meccse más versenyben
   ±7 napon belül? Ha igen, az a cél (ez duplikátum).
2. **Csapattörténet:** ha nincs, a csapatok milyen versenyben játszanak a
   szezonban? A 41 meccs csapatai közül 11 uruguayi klub 33–35 meccset játszik
   a `Segunda División [UY]`-ban 2026-ban.

## 2. Eredmény

| Cél | Meccs | Ok |
|---|---|---|
| `Segunda División [UY]` | **41** | uruguayi másodosztály; ebből 17-nek már van párja a helyes versenyben |
| `Primera B [CL]` | **12** | azonos pár létezik a chilei másodosztályban (duplikátum) |
| `Primera Nacional [AR]` | **1** | azonos pár létezik az argentin másodosztályban (duplikátum) |
| **Összesen** | **54** | |

A 13 „azonos pár” sor nem átsorolás, hanem **duplikátum**: a meccs már létezik
a helyes versenyben, ugyanazzal a két csapattal, legfeljebb 7 nap eltéréssel.

## 3. Csapat-oldali megjegyzés

A 41 uruguayi meccsnél három csapat a rossz entitásra mutat:

| A meccsen szereplő entitás | Ország | Uruguayi megfelelő | UY Segunda-meccs 2026 |
|---|---|---|---|
| `Oriental Lisboa` | PT | `Oriental` | 44 |
| `Colón` | AR | `Colon` | 39 |
| `Huracán Ingeniero White` | AR | `Huracan FC` | 32 |

Ez identity-hiba, nem verseny-hiba. A verseny átsorolása önmagában nem
javítaná a csapat-hivatkozást.

## 4. Dry-run tábla (mind az 54 meccs)

| Dátum | Meccs | Cél-verseny | Bizonyíték |
|---|---|---|---|
| 2026-03-22 | General Velásquez – Linares Deportivo | Primera B [CL] | azonos pár a másik versenyben |
| 2026-04-11 | Linares Deportivo – Provincial Osorno | Primera B [CL] | azonos pár a másik versenyben |
| 2026-04-20 | Deportes Rengo – Linares Deportivo | Primera B [CL] | azonos pár a másik versenyben |
| 2026-04-26 | Linares Deportivo – Santiago Morning | Primera B [CL] | azonos pár a másik versenyben |
| 2026-05-10 | Colchagua – Linares Deportivo | Primera B [CL] | azonos pár a másik versenyben |
| 2026-05-22 | Plaza Colonia – Oriental Lisboa | Segunda División [UY] | csapattörténet |
| 2026-05-24 | Cerrito – Huracán Ingeniero White | Segunda División [UY] | csapattörténet |
| 2026-05-24 | Linares Deportivo – General Velásquez | Primera B [CL] | azonos pár a másik versenyben |
| 2026-05-31 | Huracán Ingeniero White – La Luz | Segunda División [UY] | csapattörténet |
| 2026-05-31 | Lota Schwager – Linares Deportivo | Primera B [CL] | azonos pár a másik versenyben |
| 2026-06-01 | Oriental Lisboa – Tacuarembó | Segunda División [UY] | csapattörténet |
| 2026-06-05 | Plaza Colonia – Huracán Ingeniero White | Segunda División [UY] | csapattörténet |
| 2026-06-07 | Provincial Osorno – Linares Deportivo | Primera B [CL] | azonos pár a másik versenyben |
| 2026-06-08 | Miramar Misiones – Oriental Lisboa | Segunda División [UY] | csapattörténet |
| 2026-06-13 | Huracán Ingeniero White – Tacuarembó | Segunda División [UY] | csapattörténet |
| 2026-06-13 | Oriental Lisboa – Rentistas | Segunda División [UY] | csapattörténet |
| 2026-06-14 | Linares Deportivo – Lota Schwager | Primera B [CL] | azonos pár a másik versenyben |
| 2026-06-19 | Miramar Misiones – Huracán Ingeniero White | Segunda División [UY] | csapattörténet |
| 2026-06-20 | Fénix – Oriental Lisboa | Segunda División [UY] | csapattörténet |
| 2026-06-21 | Linares Deportivo – Deportes Rengo | Primera B [CL] | azonos pár a másik versenyben |
| 2026-06-27 | Huracán Ingeniero White – Rentistas | Segunda División [UY] | csapattörténet |
| 2026-06-28 | Oriental Lisboa – Colón | Segunda División [UY] | csapattörténet |
| 2026-06-28 | Santiago Morning – Linares Deportivo | Primera B [CL] | azonos pár a másik versenyben |
| 2026-07-04 | Oriental Lisboa – River Plate | Segunda División [UY] | csapattörténet |
| 2026-07-05 | Fénix – Huracán Ingeniero White | Segunda División [UY] | csapattörténet |
| 2026-07-11 | Huracán Ingeniero White – Colón | Primera Nacional [AR] | azonos pár a másik versenyben |
| 2026-07-12 | Linares Deportivo – Colchagua | Primera B [CL] | azonos pár a másik versenyben |
| 2026-07-12 | Uruguay – Oriental Lisboa | Segunda División [UY] | csapattörténet |
| 2026-07-18 | Oriental Lisboa – Huracán Ingeniero White | Segunda División [UY] | csapattörténet |
| 2026-08-01 | Huracán Ingeniero White – Uruguay | Segunda División [UY] | csapattörténet |
| 2026-08-03 | Paysandú – Oriental Lisboa | Segunda División [UY] | csapattörténet |
| 2026-08-09 | Oriental Lisboa – Atenas | Segunda División [UY] | csapattörténet |
| 2026-08-09 | River Plate – Huracán Ingeniero White | Segunda División [UY] | csapattörténet |
| 2026-08-14 | Cerrito – Oriental Lisboa | Segunda División [UY] | csapattörténet |
| 2026-08-15 | Huracán Ingeniero White – Paysandú | Segunda División [UY] | csapattörténet |
| 2026-08-16 | Colón – La Luz | Segunda División [UY] | csapattörténet |
| 2026-08-21 | Plaza Colonia – Colón | Segunda División [UY] | csapattörténet |
| 2026-08-23 | Atenas – Huracán Ingeniero White | Segunda División [UY] | csapattörténet |
| 2026-08-23 | La Luz – Oriental Lisboa | Segunda División [UY] | csapattörténet |
| 2026-08-29 | Huracán Ingeniero White – Cerrito | Segunda División [UY] | csapattörténet |
| 2026-08-30 | Oriental Lisboa – Plaza Colonia | Segunda División [UY] | csapattörténet |
| 2026-09-04 | La Luz – Huracán Ingeniero White | Segunda División [UY] | csapattörténet |
| 2026-09-05 | Miramar Misiones – Colón | Segunda División [UY] | csapattörténet |
| 2026-09-06 | Tacuarembó – Oriental Lisboa | Segunda División [UY] | csapattörténet |
| 2026-09-12 | Huracán Ingeniero White – Plaza Colonia | Segunda División [UY] | csapattörténet |
| 2026-09-12 | Oriental Lisboa – Miramar Misiones | Segunda División [UY] | csapattörténet |
| 2026-09-20 | Rentistas – Oriental Lisboa | Segunda División [UY] | csapattörténet |
| 2026-09-20 | Tacuarembó – Huracán Ingeniero White | Segunda División [UY] | csapattörténet |
| 2026-09-26 | Oriental Lisboa – Fénix | Segunda División [UY] | csapattörténet |
| 2026-09-27 | Huracán Ingeniero White – Miramar Misiones | Segunda División [UY] | csapattörténet |
| 2026-10-03 | Rentistas – Huracán Ingeniero White | Segunda División [UY] | csapattörténet |
| 2026-10-04 | Colón – Oriental Lisboa | Segunda División [UY] | csapattörténet |
| 2026-10-10 | River Plate – Oriental Lisboa | Segunda División [UY] | csapattörténet |
| 2026-10-12 | Huracán Ingeniero White – Fénix | Segunda División [UY] | csapattörténet |

## 5. Nem ellenőrzött

- A cél-versenyek külső (webes) megerősítése nem történt meg; a bizonyíték a
  meglévő azonos pár és a csapatok szezonbeli versenye.
- A 41 uruguayi meccsből 24-nek nincs azonos párja a `Segunda División [UY]`-ban;
  ezek vagy hiányzó sorok, vagy a forrás más fordulót jelöl. Átsorolás előtt
  ezt ellenőrizni kell.
- Javítás nem futott: sem verseny-átsorolás, sem duplikátum-kezelés, sem
  csapat-identitás javítás.

## 6. Következő döntési pont

1. A 13 duplikátumot dedupe-pal kezeljük (a helyes versenybeli sor marad)?
2. A 41 uruguayi meccset átsoroljuk `Segunda División [UY]`-ba, és előtte
   tisztázzuk a 3 csapat-entitást?
3. A 24 pár nélküli sor hiányzó forduló-e?

## 7. Párlista újrapárosítása (2026-12-13)

`scripts/archive/2026-12/corrections-2026-12-12-laliga2-uy-dedupe-pairs.tsv` átírva, adat nem
változott (dry-run).

- 41 pár. Ebből **21 változatlan**: a survivor már `finished`, a duplikátum
  (LaLiga 2-sor) korábban archiválva.
- **20 újrapárosítva**: a régi survivor `canceled`, `date_only` 14:00-s sor
  volt. A duplikátum most ez a canceled sor, a survivor a későbbi `finished`
  sor ugyanarra a csapatpárra.
  - 13 azonos napi (same-day),
  - 7 naphatáros (a finished sor a következő nap 00:00–01:30 helyi idő).
- A 07-11-i Huracán–Colón (Primera Nacional) sor nincs ebben a listában:
  kézi döntés.
- A kérésben szereplő „2 hiányzó forduló” ebben a fájlban nem azonosítható:
  mind a 20 canceled sornak NULL a fordulója, a finished ellenpároknak
  12–22 a fordulója. A 41 pár között nincs forduló nélküli *ellenpár*.
- **Helyesbítés (2026-12-14):** a korábban említett „14 azonos napi / 7 naphatáros /
  2 forduló nélküli” bontás **téves**. A 41 pár újramérése ezt adta:
  13 azonos napi + 7 naphatáros + 0 egyéb = 20 mérhető pár; a maradék 21 pár
  duplikátuma már nincs a DB-ben (archivált). Nincs olyan tétel, amelyet ki
  kellene venni. A 7 naphatáros pár survivorja 00:00–01:30 között kezdődik
  budapesti időben (Paysandú–Oriental, Colon–La Luz, Plaza Colonia–Colon,
  Oriental–Plaza Colonia, Miramar Misiones–Colon, Oriental–Fénix,
  Huracan FC–Miramar Misiones), uruguayi helyi időben ez még az előző nap.
- A 20 pár egyike sincs az `ops.dedupe_archive`-ban: a dedupe még nem futott le.
- **Lefutott (2026-12-14):** `scripts/archive/2026-12/run-2026-12-12-laliga2-uy-dedupe.sh --apply`,
  exit 0, 41 pár feldolgozva (20 merge, 21 SKIP). Meccsszám 1 236 282 →
  1 236 262, `ops.dedupe_archive` 45 490 → 45 510. Ellenőrzés: 20/20 duplikátum
  törölve, 20/20 survivor megvan és `finished`, 20/20 archív sor a helyes
  survivorra mutat, 0 azonos csapatpár+nap csoport a `Segunda División [UY]`-ban,
  `integrity-check match-refs` 0.
- **4 hiányzó pár felvétele (2026-12-14, dry-run):** a `Segunda División [UY]`-ban
  6 duplikált csoport maradt a 41-es listán kívül. Ebből 4 felkerült a TSV-re
  (Atenas–Colon 08-03, Colon–Cerrito 08-08, Colon–Tacuarembó 08-29, Uruguay–La Luz
  08-29; survivor a finished sor, forduló 12/13/16/16).
- **6-ból 6 lefedve (2026-12-15, döntés, dry-run):** a maradék 2 pár is felkerült
  a TSV-re: Oriental–Miramar (09-12; survivor a `finished` sor `01a1e9e9-2da5-…`
  forduló nélkül, duplikátum a `canceled` sor forduló 18-cal — a forduló az
  archívumban megmarad, pótlása külön szelet) és Colon–Rentistas (09-13; survivor
  a `finished` sor forduló 18-cal, duplikátum a `canceled` sor). A 6 pár mind
  a `finished` sor marad szabállyal. Dry-run: **47 pár**, 41 duplikátum már nincs
  a DB-ben, 6 duplikátum `canceled` és még nincs az `ops.dedupe_archive`-ban,
  47/47 survivor `finished`. Szimulált apply után a `Segunda División [UY]`-ban
  0 duplikált csoport (most 6).

Ellenőrzés (dry-run, írás nélkül): 41 pár; 21 duplikátum már nincs a DB-ben;
20 duplikátum létezik és `canceled`; mind a 41 survivor `finished`; a 20 új pár
csapatpárja egyezik; nap-eltérés ≤ 1.
