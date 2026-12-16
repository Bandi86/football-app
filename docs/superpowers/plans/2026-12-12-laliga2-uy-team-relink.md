# LaLiga 2 [ES] alatti uruguayi meccsek — csapathivatkozás javítása (2026-12-12)

**Státusz: TERV — adat nem változott.** A dry-runok lefutottak, írás nem történt.

## 1. Probléma

A `LaLiga 2` versenyben (ES) 42 meccsen a csapat a külföldi névrokont kapta:

| Rossz entitás | Ország | Meccs a LaLiga 2-ben | Helyes entitás | Ország |
|---|---|---|---|---|
| Oriental Lisboa `01a1e9e6-e87b-…` | PT | 20 | Oriental `01a1fa03-b406-…` | UY |
| Colón `01a1e9e6-e876-…` | AR | 6 | Colon `01a1fa03-b3ec-…` | UY |
| Huracán Ingeniero White `01a1e9e6-e86f-…` | AR | 20 | Huracan FC `01a208eb-4ee6-…` | UY |

A 42 sor 46 oldalt jelent (4 meccsen mindkét oldal rossz: Oriental–Colón,
Huracán–Colón, Oriental–Huracán kétszer).

## 2. Bizonyíték (webes)

- **AUF, hivatalos 2026-os Segunda División Profesional mezőny:** Huracán FC,
  Oriental, Colón FC egyaránt uruguayi klub
  ([auf.org.uy](https://www.auf.org.uy/segunda-division-profesional),
  [fixture](https://www.auf.org.uy/se-sorteo-el-fixture-de-la-segunda-division-profesional-2026)).
- **Az ellenfelek** mind uruguayi Segunda División klubok: Plaza Colonia,
  La Luz, Miramar Misiones, Tacuarembó, Rentistas, Fénix, River Plate,
  Cerrito, Atenas, Paysandú, Uruguay Montevideo.
- **Oriental Lisboa portugál** ([oriental.pt](https://www.oriental.pt/)).
- **Huracán Ingeniero White argentin** (Liga del Sur, Bahía Blanca,
  [es.wikipedia](https://es.wikipedia.org/wiki/Club_Atl%C3%A9tico_Hurac%C3%A1n_(Ingeniero_White))).
- **Colón (AR) argentin** (Liga Profesional, 725 meccse van AR-versenyekben).

Egyik sem játszhat spanyol LaLiga 2-ben, és a meccsek fordulói a 2026-os
uruguayi másodosztály naptárával egyeznek.

## 3. Mérés

| Mutató | Érték |
|---|---|
| LaLiga 2 sor érintett külföldi csapattal | **42** |
| Van pontos párja a Segunda Divisiónban (UY) | **41** |
| Nincs párja a Segunda Divisiónban | 1 — de ez a sor egy `Primera Nacional` [AR] sor párja, lásd 7. pont |
| Ebből egyértelmű pár (1 survivor) | 40 |
| Ebből 2 survivor (kézi döntés) | 1 (`2026-10-12` Huracán–Fénix) |

A 41 páros sor ugyanaz a fixture, mint egy Segunda Divisións sor: azonos
kickoff, a másik oldalon ugyanaz a csapat, és a helyes uruguayi csapat már
ott van. Ezeknél a javítás **nem** csapathivatkozás-átírás, hanem a rossz sor
archivált törlése — különben duplikált meccs keletkezne.

A `2026-10-12` Huracán–Fénixnél három sor van: két Segunda Divisións
(`01a20dbc-5d50-…` finished, 22. forduló, van eredménye;
`01a1e9e9-2e01-…` canceled, nincs eredménye) és egy LaLiga 2-es. Döntés: a
finished sor a survivor, a másik kettő törlendő.

## 4. Javítási terv

### 4.1. 41 duplikátum — archivált törlés

- Párlista: `scripts/archive/2026-12/corrections-2026-12-12-laliga2-uy-dedupe-pairs.tsv`
  (duplicate = törlendő LaLiga 2-es sor, survivor = megtartott Segunda sor).
- Futtató: `scripts/archive/2026-12/run-2026-12-12-laliga2-uy-dedupe.sh`.
  Alapból **csak kiírja** a parancsokat; `--apply` kell a futáshoz. Ez azért
  kell, mert a `footballctl dedupe pair` alparancsnak nincs dry-run
  kapcsolója: minden hívás azonnal ír (`ops.dedupe_archive` + törlés).
- Audit: a CLI az `ops.dedupe_archive`-ba menti a teljes payloadot
  (survivor, duplicate, note). Külön `ops.audit_event` sor nem készül.
- Idempotens: a második futás nem talál duplikátumot, nem ír.

### 4.2. ~~1 egyedi meccs — csapathivatkozás-átírás~~ (TÉVES, lásd 7. pont)

- Script: `scripts/archive/2026-12/corrections-2026-12-12-laliga2-uy-team-relink.sql`
  (**ne futtasd**, a fejléc jelzi).
- Meccs: `01a24afd-96ef-76ed-a55f-a7bfc6e6fdfa`, 2026-07-11,
  Huracán Ingeniero White – Colón.
- **Korrekció (2026-12-12):** ennek a sornak van párja a `Primera Nacional`
  [AR] versenyben, azonos kickoffal, csapatpárral és eredménnyel. A sor tehát
  duplikátum, nem egyedi fixture. A helyes javítás dedupe, nem relink:
  `docs/superpowers/plans/2026-12-12-laliga2-cl-ar-dedupe.md`.

### 4.3. Dry-run eredmény (2026-12-12, lefutott, írás nélkül)

| Mérés | Érték |
|---|---|
| `fix` sorok | 1 |
| hiányzó meccs / hiányzó régi csapat / hiányzó új csapat | 0 / 0 / 0 |
| új csapat nem UY | 0 |
| javítandó | 1 |
| dedupe párlista sorai | 41 (41 egyedi duplicate, 41 egyedi survivor) |
| survivor egyben duplicate | 0 |
| duplikátumlánc | 0 |

## 5. Végrehajtás sorrendje

1. `bash scripts/archive/2026-12/run-2026-12-12-laliga2-uy-dedupe.sh` → parancsok ellenőrzése.
2. `bash scripts/archive/2026-12/run-2026-12-12-laliga2-uy-dedupe.sh --apply` → 41 törlés.
3. ~~relink~~ — a 42. sor is duplikátum, a dedupe-ja a
   `2026-12-12-laliga2-cl-ar-dedupe.md` tervben van.
4. Ellenőrzés (6. pont).

## 6. Ellenőrzés

```sql
-- 1) maradt-e LaLiga 2 sor a három külföldi entitással (várt: 0)
SELECT count(*) FROM core.match m
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.team a ON a.id = m.away_team_id
  JOIN core.competition c ON c.id = m.competition_id
 WHERE c.name = 'LaLiga 2'
   AND (h.entity_id IN ('01a1e9e6-e87b-72a6-94fb-587cd69d2f5c',
                        '01a1e9e6-e876-7381-8243-a69d93e74749',
                        '01a1e9e6-e86f-7694-a762-3b6487753869')
     OR a.entity_id IN ('01a1e9e6-e87b-72a6-94fb-587cd69d2f5c',
                        '01a1e9e6-e876-7381-8243-a69d93e74749',
                        '01a1e9e6-e86f-7694-a762-3b6487753869'));

-- 2) a relink audit sorszáma és a meccs csapatai
SELECT count(*) FROM ops.audit_event
 WHERE action = 'match_team_relink'
   AND detail->>'batch' = 'laliga2-uy-team-relink-2026-12-12';   -- várt: 1

-- 3) dedupe archívum
SELECT count(*) FROM ops.dedupe_archive
 WHERE merged_at >= '2026-12-12'
   AND note LIKE 'LaLiga 2 [ES] alatti uruguayi fixture%';        -- várt: 41

-- 4) duplikált meccs-csoport a két érintett versenyben (várt: 0)
SELECT count(*) FROM (
  SELECT m.competition_id, m.kickoff_at, m.season_id,
         least(m.home_team_id, m.away_team_id), greatest(m.home_team_id, m.away_team_id)
    FROM core.match m JOIN core.competition c ON c.id = m.competition_id
   WHERE c.name IN ('LaLiga 2', 'Segunda División')
   GROUP BY 1,2,3,4,5 HAVING count(*) > 1) x;
```

Emellett: `footballctl integrity-check match-refs` → várt 0.

## 7. Visszaállítás

- A 41 törölt sornál: `ops.dedupe_archive` `payload` mezője tartalmazza a
  teljes meccs-sort; visszaállítás insert a payloadból, a `duplicate_id`
  kulccsal.
- A relinknél: az audit `old_row` mezője a meccs teljes előtte-állapota; a
  script végén kommentelt blokk futtatja vissza, és saját rollback audit-sort
  ír.

## 8. Nyitott pontok

1. **Verseny-hozzárendelés.** A relink után az egy meccs még mindig a
   `LaLiga 2` [ES] versenyben van. A helyes verseny a Segunda División (UY).
   Ez verseny-hozzárendelési (V-osztály) hiba, külön döntés.
2. **Két Segunda Divisións sor a 2026-10-04-i Colón–Oriental meccsre.** A
   LaLiga 2-es sor párja csak az egyik; a két Segunda Divisións sor egymás
   duplikátuma, ez külön dupe-csoport.
3. **A három külföldi entitás többi meccse** (Oriental Lisboa 516, Colón AR
   856, Huracán Ingeniero White 19) helyes marad: azok valódi PT/AR
   versenyekben vannak.

## 7. Korrekció (2026-12-12)

A 42. sor (`01a24afd-96ef-76ed-a55f-a7bfc6e6fdfa`, 2026-07-11
Huracán–Colón) nem egyedi fixture: van párja a `Primera Nacional` [AR]
versenyben, azonos kickoffal, csapatpárral és eredménnyel. A sor ezért
**duplikátum**, nem csapathivatkozás-hiba. A relink script nem futtatható;
a helyes lépés a dedupe
(`docs/superpowers/plans/2026-12-12-laliga2-cl-ar-dedupe.md`, 12. pár).

Nyitott marad: a Primera Nacional sornál a hazai csapat a `Huracán
Ingeniero White` entitás; ez valószínűleg a `Huracán` (Buenos Aires) klub,
külön csapathivatkozás-kérdés.

## 9. Nem ellenőrzött

- Élesítés nem futott, csak dry-run.
- A 41 pár egyenkénti tartalmi ellenőrzése (eredmény, státusz) nem történt
  meg; a párosítás kulcsa a kickoff + a másik oldal csapata.
- A 42. meccs eredménye nem lett összevetve a forrással.

## 10. Végrehajtás (2026-12-12)

**Státusz: VÉGREHAJTVA — 41 + 1 dedupe, relink nem futott.**

### 10.1. 41 duplikátum

- `bash scripts/archive/2026-12/run-2026-12-12-laliga2-uy-dedupe.sh --apply`
- Első futás: 40 pár lement, a **41. pár elhasalt**:
  `no rows returned by a query that expected to return at least one row`.
- Ok: a párlista 41. sorában a survivor id (`01a20dbc-5d50-70dd-bd9a-edb709ff68d0`)
  **nem létezik** a `core.match`-ben. A valós Segunda Divisións sor
  `01a1e9e9-2e01-7045-83e6-cebbdb5b3e89` (2026-10-12, Huracan FC – Fénix,
  finished, 0-0). A LaLiga 2-es duplikátum 0-0, tehát nincs eredményvesztés.
- Javítás: a TSV survivor id-je javítva; a runner idempotens lett (SKIP, ha a
  duplikátum vagy a survivor sora már nincs meg) — korábban a CLI hibája
  megállította a futást, ezért a terv idempotencia-állítása nem volt igaz.
- Második futás: 40 SKIP + 1 pár lement → `kész: 41 pár feldolgozva`.

### 10.2. A 42. sor (2026-07-11 Huracán–Colón)

A 4.2 szerinti relinket **nem futtattam**, mert a 7. pont szerint a sor
duplikátum. Ellenőrzés a döntés előtt:

| Sor | Verseny | Kickoff | Állapot | Eredmény |
|---|---|---|---|---|
| `01a24afd-96ef-…` | LaLiga 2 [ES] | 2026-07-11 14:00 | canceled | 0-2 |
| `01a1e9e9-2d4f-…` | Primera Nacional [AR] | 2026-07-11 14:00 | finished | 0-2 |

Azonos kickoff, csapatpár és eredmény → a helyes lépés a dedupe:

`footballctl dedupe pair --survivor 01a1e9e9-2d4f-76da-ad8a-e438cde112f2 --duplicate 01a24afd-96ef-76ed-a55f-a7bfc6e6fdfa --note "LaLiga 2 [ES] alatti sor duplikátuma egy helyes versenybeli sornak (CL Primera B / AR Primera Nacional) — 2026-12-12"`

### 10.3. A 6. pont ellenőrzései (futtatva)

| Ellenőrzés | Várt | Mért |
|---|---|---|
| 1) LaLiga 2 sor a 3 külföldi entitással | 0 | **0** |
| 2) `match_team_relink` audit (batch `laliga2-uy-team-relink-2026-12-12`) | 1 | **0** — nincs relink, a 42. sor dedupe lett |
| 3) dedupe archívum, uruguayi megjegyzés | 41 | **41** |
| 3b) dedupe archívum, CL/AR megjegyzés | – | **1** |
| 4) duplikált meccs-csoport (LaLiga 2 + Segunda División) | 0 | **0** |

`footballctl integrity --from 2026-12-12 --to 2026-12-12`: duplikált
kickoff-csoport 0, feloldatlan cross-source duplikátum 0, aktív match-ref meccs
nélkül 0, verdict OK (adathiány jelzéssel).

### 10.4. Nyitott

- A 42. sor párjánál (Primera Nacional) a hazai csapat továbbra is a
  `Huracán Ingeniero White` entitás — külön csapathivatkozás-kérdés.
- A `docs/superpowers/plans/2026-12-12-laliga2-cl-ar-dedupe.md` 13 párjából
  csak a 12. futott le (ez a sor); a 12 chilei pár még nyitott.
- A terv 8. pontjának 1. tétele (verseny-hozzárendelés) érintetlen: nincs már
  LaLiga 2-es sor, amit át kellene tenni.

## 11. Dedupe élesítés (2026-12-13)

A `run-2026-12-12-laliga2-uy-dedupe.sh --apply` lefutott: mind a 41 pár már
archiválva volt korábban, ezért a script 41 `SKIP`-et írt, új írás nem
történt. Az archívumban a 41 uruguayi sor megvan. A meccsszám nem változott
ettől a futástól.

## 12. A survivor hazai csapata: Huracán (BA)? (2026-12-13)

Vizsgált sor: `01a1e9e9-2d4f-76da-ad8a-e438cde112f2` (2026-07-11 14:00,
Primera Nacional 2026/27, Huracán Ingeniero White – Colón, 0-2).

**Eredmény: nem bizonyítható, hogy a helyes klub a Huracán (Buenos Aires).**

Mért adatok:

| Entitás | Versenyek (2026) | PN 2026/27 meccs |
|---|---|---|
| `Huracán` `01a1fc04-e44d` (AR) | Liga Profesional 14, Copa Argentina 2, Clausura Playoff 1 | **0** |
| `Huracán Las Heras` `01a20da4-0d98` (AR) | Torneo Federal A, Federal A zónák/playoff | **0** |
| `Huracán Ingeniero White` `01a1e9e6-e86f` (AR) | Torneo Regional Federal Amateur 2017 (18) | **1** (ez a sor) |

- A sor hazai oldala a forrásban `v1t-7295`, és a v2 ezt a
  `Huracán Ingeniero White` entitásra képezi. A 18 korábbi meccse 2017-es
  bahía blanca-i regionális bajnokság (Bella Vista, Tiro Federal BB, Liniers
  Bahía Blanca, Deportivo Villalonga, Ferro Carril Sud, Belgrano Santa Rosa).
- A Huracán (BA) a Liga Profesional 2026/27-ben végig szerepel (07-25, 07-31,
  08-04, 08-09), a Primera Nacionalban nincs meccse.
- A Primera Nacional 2026/27 mezőnyében (45 klub) ez az egyetlen klub, amelynek
  1 meccse van; minden más klubnak 7–28 meccse van.

**Következtetés:** a sor valószínűleg a 2026-07-i v1 „La Liga 2” junk-halmaz
maradványa (ugyanaz a `v1t-7295` – `v1t-19368` pár), nem valódi Primera
Nacional-meccs. Relink-terv ezért nem készült: nincs bizonyíték a Huracán (BA)
klubra, és a mostani entitás (Ingeniero White) sem játszhat PN-ben.

**Következő döntés:** forrás-ellenőrzés kell (Primera Nacional 2026 11.
forduló, Colón ellenfele), utána verseny- vagy meccs-döntés. Addig a sor
marad, ahogy van.
