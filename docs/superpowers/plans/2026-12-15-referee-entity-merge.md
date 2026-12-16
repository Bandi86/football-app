# Játékvezető-entitás merge — út és G05 dry-run (2026-12-15)

**Státusz: kód + tesztek + dry-run kész; 2026-12-15-én a 45 nem-HOLD
csoport (`identity merge-referee --apply`) lefutott a dev DB-n (45 archívum,
45 `referee_merge` audit). A G05 és a G44 éles merge NEM futott le**
(jóváhagyásra vár).

Kiindulás: a 2026-12-12-es referee-canonical terv. A bootstrap
`approve-create-all` mind a 96 nevet jóváhagyta és külön entitást hozott
létre, ezért a kanonizáló script minden csoportra „SKIP: review már approved”
eredményt ad. A csoportokat most **entitás-merge** viszi egy entitásra.

## 1. Mért állapot (dev DB, 2026-12-15)

`scripts/archive/2026-12/check-2026-12-12-referee-canonical.sql` 6. szakasza: a 47 csoportból
**46 csoportban 2 entitás van** (a G44-ben 4 névhez tartozó entitások), a 96
névre 96 entitás és 96 reviewed alias él; review-sor mind `approved`; országos
kontextus nincs (0 sor). Célzott mérés: `scripts/archive/2026-12/check-2026-12-15-referee-merge-g05.sql`.

### G05 csoport (Carlos Andrés Gariano)

| | Entitás | Név | Alias | Ref | Meccs (`referee_entity_id`) |
|---|---|---|---|---|---|
| túlélő | `01a26999-9188-764d-aaf0-90855bffad64` | Carlos Andrés Gariano | 1 | 1 | 0 |
| áldozat | `01a26999-9189-7011-b555-a893c07b19a2` | Andrés Carlos Gariano | 1 | 1 | 0 |

A döntés (2026-12-13, webes ellenőrzés): egy személy, a kanonikus alak
**Carlos Andrés Gariano** (lásd a 2026-12-12-es terv 4. pontját).

## 2. Az új út: `footballctl identity merge-referee`

```bash
set -a; . ./.env; set +a
./rust/target/debug/footballctl identity merge-referee \
  --from <áldozat> --to <túlélő> \
  [--note "<jegyzet>"] [--via-alias "<bizonyíték>"] [--apply]
```

- Alapból **dry-run** (írás nélkül); `--apply` kell az íráshoz.
- Kód: `rust/crates/storage/src/repositories/referee_merge.rs`
  (`referee_merge_preview`, `merge_referee`); CLI: `MergeReferee` a
  `footballctl/src/main.rs`-ben.
- Egy tranzakcióban (`--apply`):
  1. `ops.entity_merge_archive`: `survivor_entity_id`, `duplicate_entity_id`,
     `note`, payload: `kind='referee'`, `entity` (áldozat), `aliases`,
     `refs`, `match_ids`, `survivor_entity` (teljes előtte-állapot).
  2. Aliasok: azonos kulcsú (ütköző) alias eldobva, a többi átmozgatva a
     túlélőre.
  3. Ha kell (`--via-alias`, vagy eltérő név) és még nincs alias: az áldozat
     `canonical_name`-je reviewed aliasként (`lang='und'`, `method='manual_review'`)
     a túlélőn, `ON CONFLICT DO NOTHING`.
  4. `identity.source_entity_ref.element_id` → túlélő.
  5. `core.match.referee_entity_id` → túlélő.
  6. `core.entity.merged_into_id = survivor` az áldozaton (lenyomat marad).
  7. `ops.audit_event` (`action='referee_merge'`, `subject_kind='referee'`,
     `subject_id=survivor`): `duplicate_entity_id`, `duplicate_name`,
     `survivor_name`, `note`, `alias_evidence`, `archive_id`,
     `matches_moved`, `aliases_moved`, `aliases_dropped`,
     `alias_created_id`, `refs_moved`.
- **Idempotens:** ha az áldozat már pontosan a túlélőbe van merge-elve, a
  parancs „már merge-elve … (nincs írás)” üzenettel visszatér, nulla írással
  (a dry-run is).
- **Őrök (hiba, nulla írás):** azonos entitás; nem `referee` kind; a túlélő már
  merge-ölt; az áldozat más entitásba merge-ölt; eltérő ország (`country_id`);
  eltérő név bizonyíték nélkül (a név-egyezés a DB `identity.fold_name`
  szerint megy); üres bizonyíték.

## 3. G05 dry-run (dev DB, 2026-12-15, írás nélkül)

```bash
./rust/target/debug/footballctl identity merge-referee \
  --from 01a26999-9189-7011-b555-a893c07b19a2 \
  --to   01a26999-9188-764d-aaf0-90855bffad64 \
  --note "referee-canonical G05" \
  --via-alias "web: egy szemely (Wikipedia/Transfermarkt: Carlos Andres Gariano; AFA: Andres Gariano)"
```

Kimenet:

```text
merge: Carlos Andrés Gariano ← Andrés Carlos Gariano | meccsek: 0 | alias: 1 (ütköző: 0) | ref: 1 | új alias: nem | ország: - ← - | bizonyíték kell: igen
dry-run: nincs írás (--apply a merge-hez)
```

Várható hatás `--apply` után: áldozat `merged_into_id` = túlélő; a túlélőn
2 alias (`Carlos Andrés Gariano` + átmozgatott `Andrés Carlos Gariano`);
a 2 forrás-ref (source `research`: `carlosandresgariano`,
`andrescarlosgariano`) a túlélőre mutat; 1 archív sor; 1 `referee_merge`
audit; a 2 approved review-sor változatlan. A G05 után 1 entitás marad a
két névre; a linker mindkét nevet a túlélőre oldja.

## 4. Visszaállítás (rollback)

`scripts/archive/2026-12/rollback-2026-12-15-referee-entity-merge.sql` — az archívum
`id`-jával (az audit `archive_id`-ja), egy tranzakcióban, guarddal:

1. megáll, ha az archívum nem létezik, nem `referee` kind, vagy az áldozat
   már nincs a túlélőbe merge-elve;
2. törli a merge által létrehozott aliast (`alias_created_id`), ha volt;
3. az áldozat aliasait visszaállítja (eldobottak újra beszúrva, átmozgatottak
   visszaállítva), a refeket és a meccsek `referee_entity_id`-ját visszaadja;
4. a `core.entity` sort a payloadból állítja vissza (`canonical_name`,
   `country_id`, `merged_into_id = NULL`);
5. `ops.audit_event` (`referee_merge_restore`) sorral zárja a láncot.

```bash
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -v archive_id=<archive-uuid> \
  -f scripts/archive/2026-12/rollback-2026-12-15-referee-entity-merge.sql
```

Az archív sor és a `referee_merge` audit megmarad (append-only bizonyíték).

## 5. Bizonyítékok

- `cargo test -p football-storage --test referee_merge -- --test-threads=1`
  → 3 passed (gyermekek + archívum + audit; őrök: név/ország/kind; fold-azonos
  név alias nélkül; idempotencia `AlreadyMerged`).
- Teszt DB-n (CLI): `merge-referee --apply`, majd 2. `--apply` → „már
  merge-elve … (nincs írás)”; rollback script → áldozat visszaállítva
  (`merged_into_id` NULL, alias 1/1, ref 1/1); 2. rollback → guard hiba
  (exit 3, nulla írás). Az „új alias készül” ág + rollback is: `DELETE 1`,
  visszaállítás után 0 alias, `merged_into_id` NULL.
- Dev DB-n csak read-only futott: `merge-referee` dry-run és
  `scripts/archive/2026-12/check-2026-12-15-referee-merge-g05.sql` (exit 0).

## 6. Nyitott döntési pont

1. Mehet-e a G05 `--apply` a dev DB-n (fenti paranccsal)?
2. Mehet-e a többi 45 csoport (46/47 csoportban 2, a G44-ben 4 entitás)
   ugyanígy, csoportonként a kanonikus névvel mint túlélővel és a TSV-ből
   vett bizonyítékkal? (A lista a 2026-12-12-es terv 3. pontja.)
