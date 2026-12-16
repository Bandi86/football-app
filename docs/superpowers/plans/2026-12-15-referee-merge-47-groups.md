# A referee-kanonizáló 47 csoport entitás-merge terve (2026-12-15)

**Státusz: TERV + dry-run. Ebben a szeletben adatírás nem történt.**
A 47 csoportból 45 már merge-elve (2026-12-15, `identity merge-referee
--apply`), a **G05 (2 entitás)** és a **G44 (4 entitás)** merge-e még nyitott;
ezek dry-runja lefutott (lásd 4. pont). Kapcsolódó dokumentumok:
`2026-12-12-referee-canonical-duplicates.md` (a döntés és a csoportlista),
`2026-12-15-referee-entity-merge.md` (az út, a G05 első dry-runja).

## 1. Mért állapot (dev DB, 2026-12-15)

| Mutató | Érték |
|---|---|
| Csoport / név a TSV-ben | 47 / 96 (47 canonical, 49 variant, 0 hold) |
| Review-sor `approved` / `pending` | 96 / 0 |
| Csoport 1 entitással | **45** (G01–G47, G05 és G44 nélkül) |
| Csoport > 1 entitással | **G05: 2, G44: 4** |
| Aktív referee entitás a 96 névre (foldolt) | 51 (45 túlélő + G05 2 + G44 4) |
| Alias a 96 névre (foldolt) | 96 (51 entitáson) |
| `ops.entity_merge_archive` (kind = referee) | 45 |
| `ops.audit_event` `referee_merge` / `referee_merge_restore` | 45 / 0 |
| Meccs merge-ölt játékvezetőre / fold-ütközés | 0 / 0 |

A 45 korábbi merge mind `meccsek 0 | alias 1 (eldobva 0) | új alias: nem | ref 1`,
note `referee-canonical-2026-12-12 Gxx`, bizonyíték a TSV `rule` mezője.

## 2. A 47 csoport merge-térképe

- **45 csoport (kész, 2026-12-15):** G01–G47 a G05 és a G44 kivételével.
  Mindegyiknek 1 túlélője (a `role=canonical` sor entitása) és 1 áldozata (a
  `role=variant` sor entitása) volt; az áldozat `merged_into_id`-val jelölve,
  aliasa és refje a túlélőre mozgatva. **Ismételt futtatás idempotens:**
  a parancs „már merge-elve … (nincs írás)” üzenetet ad, új archív/audit nem
  keletkezik.
- **G05 (nyitott): 2 entitás.**
  - túlélő: `01a26999-9188-764d-aaf0-90855bffad64` (Carlos Andrés Gariano)
  - áldozat: `01a26999-9189-7011-b555-a893c07b19a2` (Andrés Carlos Gariano)
- **G44 (nyitott): 4 entitás, 3 áldozat.**
  - túlélő: `01a26999-9134-7797-a0d5-f986a9321d32` (Sultan Mohamed Saleh)
  - áldozat 1: `01a26999-9136-70b0-b44b-95aa545f01d8` (Sultan Mohamed)
  - áldozat 2: `01a26999-9133-724e-8fdf-066fcc68a5ad` (Sultan Mohamed Yousif)
  - áldozat 3: `01a26999-9132-7431-a000-0430318e5f45` (Sultan Mohammed)

Mind a hat érintett G05/G44 entitásnál: `country_id` NULL, 1 alias, 1 aktív
ref, 0 meccs (`core.match.referee_entity_id`), `merged_into_id` NULL. Az
ország-őr így átmegy (mindkét oldalon NULL); az áldozat neve a saját aliasaként
már létezik, ezért „új alias: nem” (átmozgatásból lesz a túlélőn).

## 3. Futtatandó parancsok (`--apply` esetén)

Futtató script: `scripts/archive/2026-12/run-2026-12-15-referee-merge.sh` — alapból dry-run,
`--group G44` egy csoport, `--apply` merge, `--rollback [--apply]` visszaállítás;
meccs-hivatkozás (`core.match.referee_entity_id`) esetén FAIL, nincs néma
meccs-átmozgatás; a már merge-elt csoport/áldozat SKIP (idempotens); a merge
után áldozat-ellenőrzés (`merged_into_id`, ref=0, alias=0, meccs=0).


A `--via-alias` bizonyíték a 2026-12-12-es terv 4. pontjának webes
ellenőrzése; a `--note` egységes (`referee-canonical-2026-12-12 <csoport>`).

```bash
set -a; . ./.env; set +a
FC=./rust/target/debug/footballctl

# G05
$FC identity merge-referee \
  --from 01a26999-9189-7011-b555-a893c07b19a2 \
  --to   01a26999-9188-764d-aaf0-90855bffad64 \
  --note "referee-canonical-2026-12-12 G05" \
  --via-alias "web: egy szemely (Wikipedia/Transfermarkt teljes nev); AFA: Andres Gariano (referee-canonical-2026-12-12)"

# G44 — három áldozat, ugyanabba a túlélőbe
for V in 01a26999-9136-70b0-b44b-95aa545f01d8 \
         01a26999-9133-724e-8fdf-066fcc68a5ad \
         01a26999-9132-7431-a000-0430318e5f45; do
  $FC identity merge-referee --from "$V" --to 01a26999-9134-7797-a0d5-f986a9321d32 \
    --note "referee-canonical-2026-12-12 G44" \
    --via-alias "web: egy szemely (FIFA-lista: Sultan Mohamed Saleh Yousif Alhammadi); UAE Pro League: Sultan Mohamed Saleh (referee-canonical-2026-12-12)"
done
```

`--apply` nélkül a parancs csak előnézetet ad (nem ír). A G44 három áldozata
bármilyen sorrendben merge-elhető, egymástól nem függnek. Az `--apply` utáni
2. futás (bármelyik csoportra, a 45 korábbira is) idempotens: „már merge-elve …
(nincs írás)”, nulla írással.

## 4. Dry-run (2026-12-15, írás nélkül — lefutott)

```text
G05:  merge: Carlos Andrés Gariano ← Andrés Carlos Gariano | meccsek: 0 | alias: 1 (ütköző: 0) | ref: 1 | új alias: nem | ország: - ← - | bizonyíték kell: igen
G44/1: merge: Sultan Mohamed Saleh ← Sultan Mohamed        | meccsek: 0 | alias: 1 (ütköző: 0) | ref: 1 | új alias: nem | ország: - ← - | bizonyíték kell: igen
G44/2: merge: Sultan Mohamed Saleh ← Sultan Mohamed Yousif | meccsek: 0 | alias: 1 (ütköző: 0) | ref: 1 | új alias: nem | ország: - ← - | bizonyíték kell: igen
G44/3: merge: Sultan Mohamed Saleh ← Sultan Mohammed       | meccsek: 0 | alias: 1 (ütköző: 0) | ref: 1 | új alias: nem | ország: - ← - | bizonyíték kell: igen
```

Mind a négy `dry-run: nincs írás (--apply a merge-hez)`, exit 0. A dry-run
után `ops.entity_merge_archive` (referee) = 45, `ops.audit_event`
`referee_merge` = 45: nem változott.

## 5. Archívum és audit (mit ír az `--apply`)

Csoportonként/áldozatonként 1 tranzakció:

1. `ops.entity_merge_archive`: `id`, `merged_at`, `survivor_entity_id`,
   `duplicate_entity_id`, `note` (`<note> — bizonyíték: <via-alias>`),
   `payload`: `kind='referee'`, `entity` (áldozat `core.entity` sor), `aliases`,
   `refs`, `match_ids`, `survivor_entity` — a teljes előtte-állapot.
2. `identity.alias`: az áldozat aliasai átmozgatva a túlélőre (ütköző alias
   eldobva; itt 0 ütközés); ha az áldozat nevére nem lenne alias, reviewed
   aliasként létrejön (itt nem kell, mind lefedett).
3. `identity.source_entity_ref`: az áldozat refjei a túlélőre.
4. `core.match.referee_entity_id`: az áldozat meccsei a túlélőre (itt 0).
5. `core.entity.merged_into_id` = túlélő az áldozaton (lenyomat marad).
6. `ops.audit_event`: `action='referee_merge'`, `subject_kind='referee'`,
   `subject_id=túlévő`, `actor='cli'`, `detail`: `duplicate_entity_id`,
   `duplicate_name`, `survivor_name`, `note`, `alias_evidence`, `archive_id`,
   `matches_moved`, `aliases_moved`, `aliases_dropped`, `alias_created_id`,
   `refs_moved`.

Elvárt számok a teljes 47 csoportos merge után: **49 archív sor** (45 + 1 + 3),
**49 `referee_merge` audit** (0 restore), **49 merge-ölt áldozat**.

## 6. Visszaállítás (rollback)

`scripts/archive/2026-12/rollback-2026-12-15-referee-entity-merge.sql` — áldozatonként/archív
soronként, `archive_id`-val (az audit `archive_id`-ja), egy tranzakcióban:

```bash
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -v archive_id=<archive-uuid> \
  -f scripts/archive/2026-12/rollback-2026-12-15-referee-entity-merge.sql
```

A script megáll, ha az archívum nem létezik / nem referee-kind / az áldozat már
nincs a túlélőbe merge-elve (második futtatás így nem ír). Egyébként törli a
merge által létrehozott aliast (ha volt), visszaadja az áldozat aliasait,
refjeit, meccseit, visszaállítja a `core.entity` sort a payloadból, és
`referee_merge_restore` auditot ír. Az archívum és a `referee_merge` audit
megmarad (append-only). Visszaállítási sorrend: a 4 új merge bármelyike külön;
a korábbi 45 archív id a `ops.entity_merge_archive`-ból listázható
(`WHERE payload->>'kind'='referee'`).

## 7. Záró ellenőrzések

- `scripts/archive/2026-12/check-2026-12-15-referee-merge-all.sql` (read-only, lásd 8. pont).
- `scripts/archive/2026-12/check-2026-12-12-referee-canonical.sql` (read-only): a 6. szakasz
  (több entitásos csoport) a teljes merge után üres; 3. szakasz 47 entitás;
  4. szakasz 96 alias; 8. szakasz `referee_merge` 49.
- Idempotencia-ellenőrzés: ugyanaz a `merge-referee --apply` parancs még
  egyszer → „már merge-elve … (nincs írás)”, az archív/audit szám nem nő.

Várt záró értékek (teljes merge után):

| Mutató | Elvárt |
|---|---|
| Csoport 1 entitással / > 1 entitással | 47 / 0 |
| Aktív referee entitás a 96 névre (foldolt) | 47 |
| Alias a 96 névre | 96 (47 entitáson) |
| Archívum (`kind='referee'`) | 49 |
| Audit `referee_merge` / `referee_merge_restore` | 49 / 0 |
| Merge-ölt áldozat a 47 csoportból | 49 |
| Ref/meccs merge-ölt entitásra | 0 / 0 |
| Fold-ütközés aktív referee entitások között | 0 |
| Pending review a 96 névből | 0 |

## 8. Aktuális (dry-run) ellenőrző kimenet

`scripts/archive/2026-12/check-2026-12-15-referee-merge-all.sql` a mostani (G05/G44 merge
előtti) állapotra: csoport entitásszám: 1 → 45, 2 → 1, 4 → 1; több entitásos
csoport: G05, G44; aktív entitás 51/51; alias 96/51; archív 45; audit 45/0;
merge-ölt áldozat 45; ref/meccs merge-ölt entitásra 0/0; fold-ütközés 0;
pending 0.

## 9. Kockázatok és megjegyzések

- **Név:** a túlélő kanonikus neve nem változik a merge-től. G05 túlélője
  `Carlos Andrés Gariano`; a G44 túlélője `Sultan Mohamed Saleh` (nem a
  teljes `Sultan Mohamed Saleh Yousif Alhammadi` alak). Teljes névre
  átnevezés külön auditált döntés; a hiányzó névformák aliasokból
  feloldódnak (G44-nél 4 alias lesz a túlélőn).
- **Ország:** G05/G44 mindkét oldalon NULL országú, ezért az ország-őr nem
  blokkol; a merge nem találgat országot.
- **Idempotencia:** az archívum nem duplikálódik; a merge-ölt áldozat
  `merged_into_id` lenyomata miatt a 2. hívás `AlreadyMerged`.

## 10. Következő döntési pont

1. Mehet-e a G05 `--apply` (fenti parancs)?
2. Mehet-e a G44 három `--apply`-ja ugyanabba a túlélőbe?
3. A záró ellenőrzések a 7. pont szerint futnak? (A 45 korábbi csoport
   változatlanul marad.)
