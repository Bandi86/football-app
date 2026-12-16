# Az 5 névazonos iker merge-terve — dry-run (2026-12-14)

**Státusz: VÉGREHAJTVA (2026-12-16)** — 5 országpótlás + 9 merge; a túlélők meccsszáma 10/2/702/18/5. Minden szám mért; a merge dry-run parancsok
lefutottak (`identity merge-team` alapból dry-run, nulla írás).

Mérés: `scripts/archive/2026-12/check-2026-12-14-twin-merge-5-groups.sql` (csak olvasás, `ROLLBACK`).

## 1. Összegzés

| Mutató | Érték |
|---|---|
| Csoport | **5** |
| Érintett entitás | **13** (5 túlélő + 8 áldozat) |
| Merge | **8** |
| Meccs az entitásokon most | 737 |
| Átkerülő meccs | 9 |
| Meccs a túlélőkön a merge után | 737 (nincs meccsvesztés) |
| Duplikált meccs a csoporton belül (azonos pillanat + azonos pár) | **0 / 5 csoport** |
| Ország-pótlást igénylő sor | **5** (csoportonként a túlélő vagy az áldozat `XX`) |

## 2. Entitások és névvariánsok

`fold` = `identity.fold_name(canonical_name)`; az alias a `identity.alias` sora.

| Csoport | Entitás | Név | fold | Ország | Meccs | Ref | Alias |
|---|---|---|---|---|---|---|---|
| 01 | **túlélő** `01a1fc05-44b3…` | Al Ahli Tripoli | alahlitripoli | XX | 6 | 1 | 1 (INT) |
| 01 | áldozat `01a1fa06-72fd…` | Al-Ahli Tripoli | alahlitripoli | LY | 4 | 1 | 1 (LBY) |
| 02 | **túlélő** `01a1fb4c-8d89…` | La Baule Le Pouliguen | labaulelepouliguen | FR | 1 | 1 | 1 (FR) |
| 02 | áldozat `01a1fc05-705d…` | La Baule-Le Pouliguen | labaulelepouliguen | XX | 1 | 1 | 1 (INT) |
| 03 | **túlélő** `01a1fc05-33a9…` | Mjällby | mjallby | XX | 701 | 1 | 1 (INT) |
| 03 | áldozat `01a1fa06-0c32…` | Mjaellby | mjaellby | SE | 1 | 1 | 1 (SE) |
| 03 | áldozat `01a1fdc9-2dbf…` | Mjallby | mjallby | SE | 0 | 1 | 0 |
| 03 | áldozat `01a25ea7-c7dd…` | Mjällby AIF | mjallbyaif | XX | 0 | 1 | 1 |
| 04 | **túlélő** `01a25530-fdb1…` | Sablé | sable | FR | 16 | 1 | 1 (FR) |
| 04 | áldozat `01a1fc05-6daf…` | Sablé FC | sablefc | XX | 1 | 1 | 1 (INT) |
| 04 | áldozat `01a1fb4c-8b55…` | Sable FC | sablefc | FR | 1 | 1 | 1 (FR) |
| 05 | **túlélő** `01a1fb4c-8d1f…` | Saint Pierre Milizac | saintpierremilizac | FR | 4 | 2 | 1 (FR) |
| 05 | áldozat `01a1fc05-6e78…` | Saint-Pierre Milizac | saintpierremilizac | XX | 1 | 1 | 1 (INT) |

Két meglepő tény a mérésből:

- A `Mjällby` csoport **4** entitás, nem 2: van `Mjaellby` (SE, 1) és `Mjallby` (SE, 0)
  és `Mjällby AIF` (XX, 0) is.
- A `Sablé` csoport **3** entitás: `Sablé` (FR, 16), `Sable FC` (FR, 1), `Sablé FC` (XX, 1).

A `Mjällby` (XX) 701 meccse valódi svéd bajnokság (Allsvenskan 2006–2026, Superettan,
Ettan, Svenska Cupen), tehát a `XX` itt csak hiányzó ország, nem nemzetközi válogatott.

## 3. A merge-őr mai verdiktje (mért, dry-run)

A CLI a merge előtt két dolgot néz: azonos foldolt név, és azonos
ország/nem/korosztály/ág. Mind a 8 pár lefutott dry-runban; mind a 8 elutasítva:

| Csoport | Pár | Hibaüzenet |
|---|---|---|
| 01 | Al Ahli Tripoli ← Al-Ahli Tripoli | `eltérő kontextus (XX…) vs (LY…)` |
| 02 | La Baule Le Pouliguen ← La Baule-Le Pouliguen | `eltérő kontextus (FR…) vs (XX…)` |
| 03 | Mjällby ← Mjaellby | `eltérő név (Mjällby vs Mjaellby)` |
| 03 | Mjällby ← Mjallby | `eltérő kontextus (XX…) vs (SE…)` |
| 03 | Mjällby ← Mjällby AIF | `eltérő név (Mjällby vs Mjällby AIF)` |
| 04 | Sablé ← Sablé FC | `eltérő név (Sablé vs Sablé FC)` |
| 04 | Sablé ← Sable FC | `eltérő név (Sablé vs Sable FC)` |
| 05 | Saint Pierre Milizac ← Saint-Pierre Milizac | `eltérő kontextus (FR…) vs (XX…)` |

Következmény: **mind az 5 csoportnál kell ország-pótlás** (a `XX` sor `LY`/`FR`/`SE`
lesz), és **4 mergenél `--via-alias`** is kell (a név nem csak ékezetben tér el).

## 4. Tervezett lépések

Sorrend a merge-őr miatt: **előbb ország-pótlás, utána merge**; kivétel a `Mjällby AIF`,
amelyet a pótlás előtt kell beolvasztani (XX → XX).

### A. Ország-pótlás (5 sor, `XX` → valós kód)

| Entitás | Név | XX → | Meccs |
|---|---|---|---|
| `01a1fc05-44b3-7580-8016-c3e2ec1a9cd5` | Al Ahli Tripoli | LY | 6 |
| `01a1fc05-705d-72fb-81c3-936b0006d591` | La Baule-Le Pouliguen | FR | 1 |
| `01a1fc05-33a9-7489-b431-8699a9c69c33` | Mjällby | SE | 701 |
| `01a1fc05-6daf-708d-9d80-da1f50273082` | Sablé FC | FR | 1 |
| `01a1fc05-6e78-7037-87a6-38a8550dcc4e` | Saint-Pierre Milizac | FR | 1 |

A meglévő S310 script ezeket az iker-őr miatt kihagyja; ehhez a szelethez külön,
auditált pótló script kell (`policy='twin-country-fill-2026-12-14'`).

### B. Merge-ek (sorrendben)

| # | Csoport | Parancs (dry-run; `--apply` nélkül nem ír) |
|---|---|---|
| 1 | 03 | `identity merge-team --to 01a1fc05-33a9… --from 01a25ea7-c7dd… --via-alias "v1 alias: 'Mjällby AIF' -> 'Mjällby'"` |
| 2 | 01 | `identity merge-team --to 01a1fc05-44b3… --from 01a1fa06-72fd…` |
| 3 | 02 | `identity merge-team --to 01a1fb4c-8d89… --from 01a1fc05-705d…` |
| 4 | 03 | `identity merge-team --to 01a1fc05-33a9… --from 01a1fdc9-2dbf…` |
| 5 | 03 | `identity merge-team --to 01a1fc05-33a9… --from 01a1fa06-0c32… --via-alias "v1 alias: 'Mjaellby' -> 'Mjällby'"` |
| 6 | 04 | `identity merge-team --to 01a25530-fdb1… --from 01a1fc05-6daf… --via-alias "v1 alias: 'Sablé FC' -> 'Sablé'"` |
| 7 | 04 | `identity merge-team --to 01a25530-fdb1… --from 01a1fb4c-8b55… --via-alias "v1 alias: 'Sable FC' -> 'Sablé'"` |
| 8 | 05 | `identity merge-team --to 01a1fb4c-8d1f… --from 01a1fc05-6e78…` |

A 2. lépés (01) csak az A. pont 1. sora után futhat, a 3. a 2. sora után, a 4–5. a
3. sor után, a 6–7. a 4. sor után, a 8. az 5. sor után.

### C. Ellenőrzés a merge után

1. A 8 áldozat entitás `merged_into_id`-vel megjelölve, a team-soruk törölve.
2. Meccsszám: 737 marad, a túlélőkön 10 / 2 / 702 / 18 / 5.
3. `identity duplicates` a 13 érintett entitásra: 0 csoport.
4. `reverify` az érintett sávokra (2010–2026 Mjällby, 2026 Coupe de France, CAF 2025/26–2026/27).
5. Az `identity.source_entity_ref` sorok a túlélőre mutatnak (a merge átmozgatja).

## 5. Kockázat és visszaállás

- A merge **nem visszafordítható scripttel**: a team-sor törlődik, az áldozat entitás
  `merged_into_id` lenyomatként marad, a törölt sorok az archívumban vannak. A visszaállás
  kézi újraépítés lenne. Ezért a szelet csak jóváhagyással indulhat, és merge-enként
  külön ellenőrzés kell.
- A `Mjällby` 701 meccse a legnagyobb tétel; a száma miatt a merge ott a leglassabb,
  és ott bukhat el a legtöbb gyermeksor (standing, szezon-statisztika, asset).
- A `Sablé` és a `Mjällby` csoportnál a `--via-alias` bizonyíték-szöveget kézzel kell
  megadni; a fenti szöveg a v1 aliasból származik, de a valódi v1 forrásmezőt nem
  ellenőriztem.
- A `XX` → `LY`/`FR`/`SE` pótlás forrása a review-kontextus országkódja, nem külső
  webes megerősítés (a 2026-12-11-i lista szerint).

## 6. Nem ellenőrzött

- A merge dry-run **előnézete** (hány meccs, hány standing/asset mozdul) nem futott le,
  mert a mai állapotban mind a 8 pár elbukik az őrön. Az előnézet az A. pont után ad
  valódi számot.
- A `Mjaellby` (SE) 2026-11-21-i Allsvenskan meccse és a túlélő 2026-os Allsvenskan
  meccsei között nincs azonos pillanatú pár (mért 0), de a szezon-címkék eltérnek
  (`2026/27` vs `2026`) — ez a merge után két szezoncímke alatt marad.
- A 4 `--via-alias` bizonyíték szövege nincs a v1 forrásból visszaolvasva.

## 7. Következő döntési pont

1. Jóváhagyod-e az A. pont 5 ország-pótlását (auditált scripttel), majd a B. pont 8 merge-ét
   a fenti sorrendben?
2. Vagy előbb csak az A. pont fusson, és a merge-ek előnézete (számokkal) jöjjön utána?
