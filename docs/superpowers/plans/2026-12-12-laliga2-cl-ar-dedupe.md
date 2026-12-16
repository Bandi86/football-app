# LaLiga 2 [ES] alatti 13 meccs — duplikátum dedupe terv (2026-12-12)

**Státusz: TERV — adat nem változott.** A dry-run lefutott, írás nem történt.

## 1. Probléma

A `LaLiga 2` versenyben (ES) 13 olyan meccs van, amelynek a csapatai nem
spanyolok:

| Csoport | Meccs | Csapatok országa | Helyes verseny |
|---|---|---|---|
| Chilei | 12 | CL | `Primera B` [CL] |
| Argentin | 1 | AR | `Primera Nacional` [AR] |

Mind a 13 azonos kickoffal, azonos csapatpárral és **azonos eredménnyel**
szerepel egy már létező, helyes versenybeli sorban. A LaLiga 2-es sor
státusza `canceled`, a párjáé `finished`.

## 2. Mérés

| Mutató | Érték |
|---|---|
| Érintett LaLiga 2 sor | **13** |
| Ebből chilei (Primera B [CL]) | 12 |
| Ebből argentin (Primera Nacional [AR]) | 1 |
| Van párja azonos kickoff + csapatpár mellett | **13 / 13** |
| Azonos eredmény a párral | **13 / 13** |
| Fordított (home/away csere) pár | 0 |
| Több pár (kértelmű) | 0 |
| Már archivalt duplikátum | 0 |
| Duplikátumlánc (survivor is duplikátum) | 0 |

A párok:

| # | Dátum | Meccs | Pár versenye |
|---|---|---|---|
| 1 | 2026-03-22 | General Velásquez – Linares Deportivo | Primera B [CL] |
| 2 | 2026-04-11 | Linares Deportivo – Provincial Osorno | Primera B [CL] |
| 3 | 2026-04-20 | Deportes Rengo – Linares Deportivo | Primera B [CL] |
| 4 | 2026-04-26 | Linares Deportivo – Santiago Morning | Primera B [CL] |
| 5 | 2026-05-10 | Colchagua – Linares Deportivo | Primera B [CL] |
| 6 | 2026-05-24 | Linares Deportivo – General Velásquez | Primera B [CL] |
| 7 | 2026-05-31 | Lota Schwager – Linares Deportivo | Primera B [CL] |
| 8 | 2026-06-07 | Provincial Osorno – Linares Deportivo | Primera B [CL] |
| 9 | 2026-06-14 | Linares Deportivo – Lota Schwager | Primera B [CL] |
| 10 | 2026-06-21 | Linares Deportivo – Deportes Rengo | Primera B [CL] |
| 11 | 2026-06-28 | Santiago Morning – Linares Deportivo | Primera B [CL] |
| 12 | 2026-07-11 | Huracán Ingeniero White – Colón | Primera Nacional [AR] |
| 13 | 2026-07-12 | Linares Deportivo – Colchagua | Primera B [CL] |

## 3. Javítási terv

### 3.1. Módszer

Archivált törlés a `footballctl dedupe pair` paranccsal: a LaLiga 2-es sor a
`duplicate`, a helyes versenybeli sor a `survivor`. A CLI a teljes törölt sort
az `ops.dedupe_archive` `payload` mezőjébe menti, utána töröl.

**Fontos:** a `dedupe pair` alparancsnak nincs dry-run kapcsolója — minden
hívás azonnal ír. Ezért a futtató script alapból csak kiírja a parancsokat.

### 3.2. Fájlok

| Fájl | Szerep |
|---|---|
| `scripts/archive/2026-12/corrections-2026-12-12-laliga2-cl-ar-dedupe-pairs.tsv` | 13 pár: duplicate, survivor, dátum, meccs, verseny |
| `scripts/archive/2026-12/check-2026-12-12-laliga2-cl-ar-dedupe.sql` | read-only dry-run: páronkénti kép + összesítő + lánc-ellenőrzés |
| `scripts/archive/2026-12/run-2026-12-12-laliga2-cl-ar-dedupe.sh` | futtató; alapból dry-run, `--apply` a végrehajtáshoz |

### 3.3. Dry-run eredmény (2026-12-12, lefutott)

`scripts/archive/2026-12/check-2026-12-12-laliga2-cl-ar-dedupe.sql`:

| Mérés | Érték |
|---|---|
| párok | 13 |
| hiányzó sor | 0 |
| duplikátum nem LaLiga 2 | 0 |
| survivor rossz verseny | 0 |
| kickoff-eltérés | 0 |
| csapat-eltérés | 0 |
| eredmény-eltérés | 0 |
| már archivalt | 0 |
| survivor is duplikátum | 0 |

`scripts/archive/2026-12/run-2026-12-12-laliga2-cl-ar-dedupe.sh` (dry-run): 13 pár kiírva,
nincs írás.

## 4. Végrehajtás

1. `psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -P pager=off -f scripts/archive/2026-12/check-2026-12-12-laliga2-cl-ar-dedupe.sql` → ellenőrzés.
2. `bash scripts/archive/2026-12/run-2026-12-12-laliga2-cl-ar-dedupe.sh` → parancsok.
3. `bash scripts/archive/2026-12/run-2026-12-12-laliga2-cl-ar-dedupe.sh --apply` → 13 törlés.

## 5. Ellenőrzés futtatás után

```sql
-- 1) maradt-e LaLiga 2 sor CL vagy AR csapattal (várt: 0)
SELECT count(*) FROM core.match m
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.team a ON a.id = m.away_team_id
  JOIN core.competition c ON c.id = m.competition_id
  LEFT JOIN core.country hc ON hc.id = h.country_id
  LEFT JOIN core.country ac ON ac.id = a.country_id
 WHERE c.name = 'LaLiga 2'
   AND ((hc.code = 'CL' AND ac.code = 'CL') OR (hc.code = 'AR' AND ac.code = 'AR'));

-- 2) archívum (várt: 13)
SELECT count(*) FROM ops.dedupe_archive
 WHERE merged_at >= '2026-12-12'
   AND note LIKE 'LaLiga 2 [ES] alatti sor duplikátuma%';

-- 3) duplikált meccs-csoport a Primera B / Primera Nacional / LaLiga 2
--    versenyekben (várt: 0)
SELECT count(*) FROM (
  SELECT m.competition_id, m.kickoff_at, m.season_id,
         least(m.home_team_id, m.away_team_id), greatest(m.home_team_id, m.away_team_id)
    FROM core.match m JOIN core.competition c ON c.id = m.competition_id
   WHERE c.name IN ('LaLiga 2', 'Primera B', 'Primera Nacional')
   GROUP BY 1,2,3,4,5 HAVING count(*) > 1) x;
```

Emellett: `footballctl integrity-check match-refs` → várt 0.

## 6. Visszaállítás

Minden törölt sor teljes tartalma az `ops.dedupe_archive.payload` mezőben van
(`survivor_id`, `duplicate_id`, `note`, a meccs sora). Visszaállítás:

```sql
-- egy sor visszaállítása (a payloadból kell az INSERT-et összeállítani)
SELECT duplicate_id, survivor_id, note, payload
  FROM ops.dedupe_archive
 WHERE duplicate_id = '01a24afd-8d44-720d-b9f7-274099a53455';
```

A visszaállítás kézi, ellenőrzött lépés: a payload `match` objektumából kell
újra beírni a meccs-sort. A 13 sor visszaállítása együtt történjen, hogy a
duplikátum-állapot ne maradjon részleges.

## 7. Kapcsolódó korrekció

A `2026-07-11`-i Huracán–Colón sor a korábbi tervben
(`2026-12-12-laliga2-uy-team-relink.md`) „egyedi meccsként” szerepelt, és
csapathivatkozás-átírást kapott volna. Ez téves volt: a sornak van párja a
`Primera Nacional` [AR] versenyben, azonos kickoffal, csapatpárral és
eredménnyel. Ezért ez a sor is duplikátum, nem relink. A relink script
(`scripts/archive/2026-12/corrections-2026-12-12-laliga2-uy-team-relink.sql`) nem futtatható;
a korábbi terv javítva.

Nyitott: a Primera Nacional sornál a hazai csapat a `Huracán Ingeniero White`
entitás, ami valószínűleg a `Huracán` (Buenos Aires) klub. Ez külön
csapathivatkozás-kérdés, a dedupe után.

## 8. Nem ellenőrzött

- Élesítés nem futott, csak dry-run.
- A 13 pár eredménye nem lett összevetve külső forrással; a bizonyíték a két
  sor egyezése (kickoff, csapatpár, eredmény).
- A chilei `Primera B` verseny országa (CL) rendben van-e, nem vizsgáltam.

## 9. Részleges végrehajtás (2026-12-12)

A 12. pár (2026-07-11 Huracán Ingenieros White – Colón) lefutott a
`laliga2-uy-team-relink.md` végrehajtása közben: a LaLiga 2-es sor
(`01a24afd-96ef-…`) archivalt törlése megtörtént, a survivor a Primera
Nacional sor (`01a1e9e9-2d4f-…`).

A többi 12 pár (chilei, Primera B) **nem** futott le; az `--apply` még hátra
van. A `dedupe_archive` ellenőrzés a CL/AR megjegyzésre 1 sort mutat.

## 10. Párlista soronkénti ellenőrzése (2026-12-13)

A 13 soros lista ellenőrzése a DB ellen: **11 helyes Primera B [CL] pár**,
**1 már archivalt Primera Nacional [AR] pár**, és **1 érvénytelen sor**.

| # | Duplikátum | Eredmény |
|---|---|---|
| 1–11 | 2026-03-22 … 2026-06-28, Linares Deportivo (Primera B [CL]) | jó: azonos kickoff, csapatpár, eredmény; a survivor a Primera B-ben van |
| 12 | `01a24afd-96ef` (2026-07-11, Huracán Ingeniero White – Colón) | a pár jó, de **már archivalva** 2026-12-12 10:33-kor; a duplikátum sora nincs a DB-ben → újrafuttatás no-op |
| 13 | `01a24afd-96f1` (2026-07-12, Linares Deportivo – Colchagua) | **érvénytelen**: a survivor `01a1e9e9-2d50-7547-b4f5-95d88f8f9b6b` nem létezik, és 2026-07-12-én nincs Linares/Colchagua meccs a Primera B [CL]-ben (mért: 0) |

Javítás: a TSV **13 → 12 sor** (a 96f1 kivéve, fejlécben indoklással);
a check scriptből a 96f1 kivéve, az archivalt pár külön oszlopban, a
hibaszámlálásból kizárva; új 4. ellenőrzés a 96f1 kizárására.

Új dry-run (2026-12-13):

| Mutató | Érték |
|---|---|
| Párok | 12 |
| Hiányzó sor | 0 |
| Nem LaLiga 2 duplikátum | 0 |
| Rossz survivor-verseny | 0 |
| Kickoff / csapat / eredmény eltérés | 0 / 0 / 0 |
| Már archivalt | 1 (96ef) |
| Survivor, ami maga is duplikátum | 0 |
| CL-pár a kivett 96f1 sorra | 0 |

A 96f1 sor így nyitott: vagy van egy hiányzó Primera B [CL] meccs a forrásban,
vagy ez a LaLiga 2 sor nem duplikátum. Külön döntés kell rá.

## 11. Élesítés (2026-12-13)

Mindkét terv lefutott `--apply` módban.

| Terv | Párok | Új törlés | Archívumban |
|---|---|---|---|
| UY (41 pár) | 41 | 0 (mind már kész, a script SKIP-el) | 41 |
| CL/AR (12 pár) | 12 | 11 | 12 (1 korábban) |

- A CL/AR script `--apply` módban először hibával állt meg a 12. páron (a
  duplikátum sora már nem létezett). Javítás: a script a lépés előtt
  ellenőrzi mindkét id-t, és `SKIP`-el (mint az UY script). Utána a futás
  `exit 0`, 12 pár, 12 kihagyva.
- Meccsszám: 1 236 416 → **1 236 405** (−11).
- Archívum a két policyra: **41 + 12 = 53** sor. A 54. (a kivett `96f1`)
  azért nincs, mert nincs párja.

Ellenőrzés:

| Mutató | Érték |
|---|---|
| LaLiga 2 duplikált csoport (szezon+pár+állás+nap) | **0** |
| Survivor mellett azonos pillanatú duplikátum | **0** |
| Survivor mellett azonos napú pár | 1 (2026-09-06 Tacuarembó–Oriental: 14:00 `canceled` v1-import vs 19:00 `finished` research → halasztás, nem duplikátum) |
| LaLiga 2 sor külföldi csapattal | 26 sorból 24 csapatának nincs országkódja (`XX`, spanyol klubok); **1 sor** maradt külföldivel: a `96f1` (Linares [CL] – Colchagua [CL]) |
| `integrity` azonos csapatpár azonos pillanatban | 11 → **1** |
| `integrity` FELOLDATLAN cross-source | 63 → **52** |
| `integrity` duplikált fixture-csoport | 188 (változatlan, más versenyekben) |
