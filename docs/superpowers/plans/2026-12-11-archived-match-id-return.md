# Archív meccs-id újra megjelenése — vizsgálat (2026-12-11)

**Státusz: VIZSGÁLAT, adat és kód nem változott.**

## 1. Kérdés

Miért jelenik meg újra ugyanaz a meccs-id a dedupe archív sorok után:
determinisztikus id-képzés vagy újraimport? Hol lehet megakadályozni?

## 2. Mérés

| Mutató | Érték |
|---|---|
| `ops.dedupe_archive` sor | 44 385 |
| Archív id, ami ma él a `core.match`-ben | 10 |
| … ebből a merge **után** létrehozva | 2 |
| … ebből utólag visszaállítva (`dedupe_merge_restore`) | 2 |
| Archív sor, ahol `survivor_id = duplicate_id` | 22 (2 él) |
| Ugyanaz a `duplicate_id` több archív sorban | 4 id, egyenként 2 sor |
| Aktív match-ref, ami nem létező meccsre mutat | 0 |
| Archív sor forrás-ref nélkül | 37 475 |

Egy meccs-id **legfeljebb 2** archív sorban szerepel `duplicate_id`-ként.
Ha a `survivor_id`-t is számoljuk, 27 id fordul elő 6 sorban — ezek túlélő
csomópontok, amelyekbe több duplikátum olvadt.

## 3. A két valódi visszatérés

`01a1fe6d-c1de-7b68-9600-7af474415744` és `01a1fe6d-c1de-7c18-8300-d4695741305f`
(Ligue 1, kickoff 2026-11-25):

- 2026-11-21 15:06:21: a dedupe archiválja, `survivor_id = duplicate_id`
  (önmagába olvasztás, a 2026-12-08-i hiba osztálya), majd törli.
- 2026-11-21 15:06:47: ugyanaz az id **újra létrejön**.
- Az archív payload `source_ref` listája **üres**, tehát a visszatérés nem
  forrás-hídon át jött.
- Nincs aktív match-ref, ami halott meccsre mutat, ezért a ref-út sem adhat
  vissza törölt id-t (`find_match_by_source_record` `JOIN core.match`).

## 4. Ok

Nem determinisztikus id-képzés. Az ingest új sort `Uuid::now_v7()`-vel hoz
létre; azonos id csak akkor térhet vissza, ha a **bemenet hozza magával**:

- `fixture_match.id = Some(id)` — a fixture payload `id` mezője
  (`canonicalize.rs` 449. sor, `MatchLink::Exact`), vagy
- egy replay/visszaállító script, amely id-t ad át.

A beszúrás ezután `INSERT INTO core.match ... ON CONFLICT (id) DO UPDATE`
(`canonicalize.rs` 654. sor): a törölt sort **újra létrehozza**, és semmi nem
nézi meg az `ops.dedupe_archive`-t. A kódban egyetlen hely ír archívumot
(`storage/src/repositories/dedupe.rs`), egyik sem olvassa.

A minta tehát: **archiválás + törlés, majd ugyanazon id-t hordozó újraimport**.

## 5. Hol lehet megakadályozni

1. **Őr a beszúrás előtt** (`canonicalize.rs`, a 654. sor `INSERT`-je előtt):
   ha `id ∈ ops.dedupe_archive.duplicate_id`, a fixture kimarad, audit
   `match_archived_skip` eseménnyel — ugyanaz a fail-closed minta, mint a
   `match_ref_rejected_skip` (2026-12-10).
2. **A payload-id ág** (449. sor, `Some(id)`): az id-hintet is ellenőrizni kell
   az archívum ellen, mert ez az ág ma minden ellenőrzés nélkül linkel.
3. **Adatbázis-szintű védelem**: `CHECK (survivor_id <> duplicate_id)` az
   `ops.dedupe_archive`-on (a 22 önmerge-elt sor miatt előbb döntés kell), és
   opcionálisan trigger a `core.match` beszúrásra az archív id-k ellen.

## 6. Amit nem ellenőriztem

- ~~Melyik payload hordozta a két id-t: a fixture-fájl nincs a repóban.~~
  **Megvan, lásd a 7. szakaszt.**
- A kérdezett 6 archív soros esetet nem találtam `duplicate_id` szerint
  (maximum 2). Ha megvan a konkrét meccs-id, azzal pontosan meg tudom nézni.
- A 22 önmerge-elt archív sor javítását nem terveztem meg; ez külön döntés.

## 7. A 15:06:47-es visszatérés bizonyítéka (2026-12-12)

Mért lánc a dev DB-ből. A két meccs valójában **algériai Ligue 1**, nem francia
(`competition_timezone = Europe/Algiers`, a forduló 2026-11-25).

| Időpont (2026-11-21) | Esemény | Bizonyíték |
|---|---|---|
| 15:06:08 | `ingest-fixture` létrehozza a 8 valódi R11 meccset | capture `01a1fe6d-c244-7627-ae42-2470fd761128`, source `user-provided`, endpoint `manual-round`, adapter/parser `manual-1.0.0`, request `user-provided: AFC/Algeria Ligue 1 round 11 fixture list`, artifact `b9/c4/b9c4fc…json.zst` (8 853 B) |
| 15:06:08 | 8 `match_core` observation, `natural_key` = a meccs id | `source_record_key` `user:dz-l1-r11-01` … `-08` |
| 15:06:21 | audit `match_wrong_fixture_removed` (actor `cli`, S78) | 21 id a `detail.match_ids`-ben, **benne a két kérdéses id** |
| 15:06:21 | `ops.dedupe_archive`: `survivor_id = duplicate_id` (önmerge), note „S78: algériai Ligue 1 11. forduló — research hamis fixture” | 2 sor, payload = a törölt sor teljes JSON-ja |
| **15:06:47** | a két sor **újra létrejön** | `core.match.created_at = 15:06:47.607329+01` |
| 15:06:47 | **nincs** új `raw.capture`, **nincs** új `stage.observation`, **nincs** audit | 15:06:30–15:07:05 között 0 capture; az utolsó observation 15:06:08 |

A 8 valódi meccs sorsa ugyanebből a mérésből: 6 megőrizte a 15:06:08-i
`created_at`-et és nincs archív sora; a 2 kérdéses sor `created_at`-je 15:06:47,
és mindkettőnek van önmerge-elt archív sora.

### Melyik úton jött az id

Csak egy kódút ad meg explicit id-t: a fixture payload `id` mezője.

- `canonicalize.rs` 480–486: `fixture_match.id = Some(id)` → `MatchLink::Exact`.
- `canonicalize.rs` 685–694: `INSERT INTO core.match … ON CONFLICT (id) DO UPDATE`.
- Az archívumot egyetlen írási út sem olvassa, tehát a törölt id szabadon
  újra létrejöhet.

Mivel 15:06:47-kor nem keletkezett capture és observation, a futás **nem új
forrás-import** volt, hanem **a 15:06:08-i fixture payload újrajátszása**
(ugyanaz a `manual-round` fájl, ugyanaz az artifact): a payload `id`-je miatt a
canonicalizer pontosan a törölt két sort hozta vissza, a másik hatot nem
érintette (`ON CONFLICT` frissítés).

### Korlát

- A `footballd.log` **UTC**-ben ír, és percenként csak a worker ticket naplózza
  (`2026-11-21T14:06:18Z worker tick kész generated=0 …`). A `footballctl`
  CLI-futások (a 15:06:08-i import és a 15:06:21-i archívum is `cli` actor)
  **nem** jelennek meg benne, ezért a 15:06:47-es futásról nincs log-sor.
  Az azonosítás **DB-bizonyítékon** áll, nem naplón.
- A payload-fájl nincs a repóban; a capture artifact a `raw.artifact`-ban
  `b9/c4/b9c4fc…json.zst` kulcson van.
