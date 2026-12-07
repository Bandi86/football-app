# Terv — verseny-névváltozatok kanonizálása az ingestben

- **Dátum:** 2026-12-03
- **Állapot:** terv, **adatírás nélkül** (ebben a szeletben csak kód + read-only riport készül)
- **Érintett crate-ek:** `ingest` (szótár), `storage` (riport-lekérdezés), `footballctl` (CLI)
- **Kapcsolódó döntések:** S21 (verseny-név szótár), S41/S95/S97/S152 (ország- és homonima-védelem), S81 (verseny-merge), S84 (alias ország-kontextus)

## 1. Kiinduló állapot (mért)

| Mutató | Érték |
|---|---|
| Nem merge-elt `core.competition` | **1025** |
| Ebből legalább egy meccsel | **829** |
| Fold-egyező név + azonos ország szerinti duplikátum | **0** |

A fold-alapú egyezés tehát **nem** talál több duplikátumot — a maradék eltérések
olyan névváltozatok, amelyeket a `fold_name` nem hoz össze (pl. más szavak,
szórend, szponzor-szuffix, lokalizált cím, „Final Stage” toldalék).

A „nyers” token-hasonlítás ugyanakkor **hamis riasztásokat** ad, mert ezek
szándékosan külön versenyek:

| Ország | Névváltozatok (meccsszám) |
|---|---|
| NO | Eliteserien (7040) · Eliteserien Qualification (2) |
| GB-ENG | FA Cup (240) · FA Cup Qualification (48) |
| US | Major League Soccer (212) · Major League Soccer Playoff (22) |
| XX | Conference League (74) · Conference League Qualification (106) |

Ezért a riportnak **osztályoznia** kell, nem csak hasonlítania.

### Meglévő rétegek (nem kell újat kitalálni)

1. **Ingest szótár** — `rust/crates/ingest/src/competitions.rs`:
   `canonicalize()` + `ENTRIES` (93 bejegyzés, foldolt `observed` → kanonikus
   `name` + ország + tier + priority), `COUNTRY_SCOPED_OBSERVED_TITLES`
   homonima-védelemmel. Ez fut a `materialize` előtt, DB nélkül.
2. **Identitás-feloldás** — `storage/src/repositories/competition_identity.rs`:
   `find_or_create_competition` sorrendje: id_hint (merge-követés) →
   `identity.source_entity_ref` → `identity.alias` (csak `reviewed`, ország-
   kontextussal) → kanonikus foldolt név → természetes kulcs. Létrehozáskor
   `reviewed` aliast ír (`method='import'`).
3. **Riport** — `footballctl audit --from --to`: `competition_duplicates`
   (`storage/src/repositories/audit.rs`), foldolt név + ország klaszterezés,
   semleges ország-szabállyal.
4. **Javítás** — `footballctl identity merge-competition` (dry-run alapból),
   `footballctl dedupe pair`, `competitions repair-countries`.

A hiányzó darab tehát **nem** az alias-infrastruktúra, hanem: (a) a szótár
bővítése a ténylegesen megfigyelt változatokkal, (b) egy riport, amely a fold
alatt maradó eltéréseket kategóriákba sorolja.

## 2. Cél és nem-cél

**Cél**
- A megfigyelt verseny-névváltozatok egy **ismert, tesztelt alias-táblában**
  legyenek (ingest szótár), hogy új ingest ne hozzon létre új entitást
  ugyanarra a versenyre.
- Legyen **read-only eltérés-riport**, amely a maradék duplikátum-jelölteket
  kategóriákba sorolja, és megmondja, melyik igényel emberi döntést.

**Nem-cél (ebben a tervben)**
- Nincs automatikus fuzzy összevonás, nincs találgatás.
- Nincs adatírás: sem DB-írás, sem verseny-merge, sem alias-seed `--apply`.
- Nem nevezünk át meglévő entitásokat, és nem módosítjuk a kanonikus neveket.

## 3. Döntések (előzetes, jóváhagyandó)

| # | Döntés | Indok |
|---|---|---|
| D1 | A riport új alparancs: `footballctl competitions variants --from --to [--json]` | Az `audit` meccs-klasztereket számol; a verseny-riport külön felelősség, a meglévő `competitions` alparancs alá illik. |
| D2 | A klaszterezés **tiszta függvény** (`classify_variants`), a lekérdezés külön | A `cluster_competition_rows` mintája: DB nélkül tesztelhető. |
| D3 | Kanonikus név forrása változatlanul a research `name` (a `display_name` csak fallback) | Meglévő szabály; a szponzor-szuffix nem kerül a névbe. |
| D4 | A szótárba csak **bizonyítékkal** kerül bejegyzés: ≥2 meccs a változat alatt, ugyanarra a versenyre | Nincs kitalált egyezés; a riport adja a bizonyítékot. |
| D5 | Homonima cím (több országban élő név) csak ország-scope-pal kerülhet be | S95/S97/S152 védelmet nem gyengítjük. |

## 4. Szeletek

### A szelet — eltérés-riport (read-only)

- [ ] `storage/src/repositories/competition_variants.rs`:
  - `fetch_variant_rows(pool, from, to)` — versenyek + ország + meccsszám + név,
    csak nem merge-elt entitás.
  - `classify_variants(rows) -> Vec<VariantCluster>` — tiszta függvény.
- [ ] `footballctl competitions variants` alparancs: magyar szöveges kimenet +
  `--json` (stabil sorrend, baseline-hoz).
- [ ] Unit tesztek a klasszifikátorra (DB nélkül), integrációs teszt seedelt
  versenyekkel — **külön teszt-binárisban** (a `test_pool()` advisory lockja
  miatt egy binárison belül csak egy DB-teszt futhat).
- [ ] Baseline rögzítése a checkpointban: kategóriánkénti klaszterszám
  2026-11-01 … 2026-12-03 között.

**Kimenet (kategóriák):**

| Kategória | Jelentés | Akció |
|---|---|---|
| `duplicate_fold` | Azonos foldolt név + ország | Már ma is látszik az `audit`-ban → merge-jelölt |
| `explained_by_suffix` | Az eltérés csak külön-verseny token (`qualification`, `playoff`, `group`, `stage`, `round`, `phase`, `final`, `preliminary`) | **Nem** duplikátum |
| `locale_variant` | A szótár lokalizációs szójegyzékével a két név egybeesik | Szótár-bővítés jelölt |
| `noise_only` | Az eltérés csak zaj: írásjel, szponzor-szuffix, „- női” jelölő, ország-szuffix | Szótár-bővítés jelölt |
| `review` | Minden más (token-részhalmaz, szórend, rövidítés) | Emberi döntés |

Klaszter-kulcs: azonos ország (semleges ország csak semlegessel, az `audit`
szabálya szerint) **és** azonos nemzeti/nemi/korosztályos kontextus (a
`team_context` tokenjei: `(W)`, `Women`, `női`, `U17/U19/U21`), hogy a
`Liga MX` ne párosuljon a `Liga MX Femenil`-lel.

### B szelet — szótár-bővítés (kód, továbbra sem DB-írás)

- [ ] Az A szelet `noise_only` + `locale_variant` klasztereiből bejegyzések a
  `competitions.rs` `ENTRIES` táblába (foldolt `observed`, kanonikus `name`,
  ország, tier, priority).
- [ ] Homonima címnél `COUNTRY_SCOPED_OBSERVED_TITLES` bővítés.
- [ ] Minden új bejegyzéshez teszt a `competitions.rs` `mod tests`-ben
  (pozitív: átnevez; negatív: más országban **nem** nevez át).
- [ ] Újraingest nélkül a meglévő sorok változatlanok — a visszamenőleges
  javítás külön szelet (merge), nem része ennek.

### C szelet — későbbi, külön jóváhagyással (DB-írás)

- [ ] `competitions alias-seed` (dry-run alapból, a `referee-alias-seed`
  mintájára): `reviewed` `identity.alias` sorok bizonyíték alapján, idempotens
  `ON CONFLICT DO NOTHING`, `ops.audit_event`.
- [ ] A riport `duplicate_fold`/`review` klasztereinek merge-elése a meglévő
  `identity merge-competition` + `dedupe pair` eszközökkel, egyenként, utólagos
  ellenőrzéssel.

Ez a szelet **nem** indul el ebben a tervben; külön döntés és adatjóváhagyás kell hozzá.

## 5. Tesztek

| Szint | Teszt | Elvárás |
|---|---|---|
| unit (`competition_variants`) | suffix-klaszter | `Eliteserien` + `Eliteserien Qualification` → `explained_by_suffix` |
| unit | lokalizált pár | `Kings Cup - Thaiföld` + `Kings Cup (Thailand)` → `locale_variant` |
| unit | zaj | `Ligue 1` + `Ligue 1 McDonald's` → `noise_only` |
| unit | nem/életkor | `Liga MX` + `Liga MX Femenil` → **nem** klaszter |
| unit | semleges ország | két országos név nem kötődik össze semleges sorral |
| unit | ismeretlen | két eltérő valódi verseny → `review`, nem `duplicate` |
| integráció (külön bináris) | seedelt 5 verseny | kategóriánként 1 klaszter, 0 írás |
| ingest unit | új szótár-bejegyzés | átnevez + ország-scope negatív eset |

## 6. Kapuk és bizonyítékok

```bash
cd rust
cargo test -p football-storage --test competition_variants
cargo test -p football-ingest competitions::
cargo fmt --all --check
cargo clippy -p football-storage -p football-ingest --all-targets -- -D warnings
```

Read-only mérés (nem ír):

```bash
footballctl competitions variants --from 2026-11-01 --to 2026-12-03 --json
footballctl audit --from 2026-11-01 --to 2026-12-03      # fold-alapú, változatlan
footballctl integrity                                     # 0 új hard failure
```

Elfogadási kritériumok:
- a riport fut, **0 DB-írást** végez (utána `identity.alias` és
  `core.competition` sorszám változatlan);
- a kategóriák determinisztikusak (kétszeri futtatás azonos JSON);
- `explained_by_suffix` klaszter **nem** jelenik meg javítandóként;
- a B szelet után az új bejegyzések a forrás-változatot a kanonikus entitásra
  oldják (teszttel), meglévő adat nem változik.

## 7. Kockázatok

| Kockázat | Kezelés |
|---|---|
| Túl széles szótár más ország versenyét nevezi át | ország-scope + homonima-lista + negatív teszt minden bejegyzésre |
| A riport zajt kelt (legit különversenyek) | `explained_by_suffix` kategória, nem javítási lista |
| Két eltérő verseny azonos rövid néven (pl. „Liga 1”) | ország-kontextus kötelező; semleges ország külön kezelve |
| A szótár-bővítés visszamenőleg nem javít | tudatos: a meglévő sorok merge-szeletben javulnak |
| DB-teszt holtpont | külön teszt-bináris (S230 tanulsága) |

## 8. Visszaállás

- A terv és a kód visszafordítása: a `competitions variants` alparancs és a
  `competition_variants.rs` törlése, az `ENTRIES` új sorainak visszavétele.
- **Adatváltozás nincs**, ezért DB-visszaállítás nem kell.
- A C szelet (ha egyszer elindul) visszaállása: alias-sorok törlése az
  `ops.audit_event` alapján, merge visszabontása a `competition_merge` naplója
  szerint — ezért az csak külön, jóváhagyott szeletben indul.

## 9. Nyitott döntési pontok

1. A riport helye: új `competitions variants` alparancs (javaslat) vagy az
   `audit` kimenetének bővítése?
2. A `review` kategória küszöbe: token-részhalmaz + szórend elég, vagy kell
   szerkesztési távolság (pl. ≤2) is? Utóbbi több jelöltet ad, több emberi döntéssel.
3. Kell-e egyáltalán C szelet, ha a `find_or_create_competition` létrehozáskor
   már ír `reviewed` aliast? (A visszamenőleges aliasokhoz igen.)
4. Ki a kanonikus név tulajdonosa, ha a research `name` és a meglévő entitásnév
   eltér (eddig a meglévő entitásnév maradt).
