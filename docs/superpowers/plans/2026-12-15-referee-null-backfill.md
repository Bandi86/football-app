# `referee_entity_id` backfill terv (2026-12-15)

**Státusz: VÉGREHAJTVA (2026-12-16)** — 11 985 meccs kapott bíró-entitást, 4 kimaradt (több név / eltérő forrás).
A cél: azokra a meccsekre, amelyeknek van forrás bíró-sora
(`fact.match_official.role = 'referee'`) és a forrás neve pontosan egy aktív
referee entitásra oldódik, de `core.match.referee_entity_id` NULL, auditáltan
beírni az entitást.

Fájlok:

| Fájl | Szerep |
|---|---|
| `scripts/archive/2026-12/corrections-2026-12-15-referee-null-backfill.sql` | backfill, alapból dry-run (`-v apply=true` ír), egy tranzakció, `FOR UPDATE` + `old_row` audit |
| `scripts/archive/2026-12/rollback-2026-12-15-referee-null-backfill.sql` | visszaállítás az auditból, alapból dry-run (`-v apply=true` ír) |
| `scripts/archive/2026-12/check-2026-12-15-referee-null-backfill.sql` | read-only záró ellenőrzés |

## 1. Mért állapot (dev DB, 2026-12-15, read-only)

| Mutató | Érték |
|---|---|
| `fact.match_official` (`role='referee'`) sor / meccs | 13 524 / 13 332 |
| ebből `referee_entity_id IS NULL` | **11 989 meccs** / 11 992 sor |
| ebből egyértelműen feloldható (backfill cél) | **11 985 meccs** |
| kihagyott (nem egyértelmű) | **4 meccs** |
| cél-entitás | **2 800** (2 674 `research` refű + 126 `footballdata` refű, mind aktív) |
| a 11 985 official sor forrása | mind `research` (1 sor/meccs) |
| audit `referee_null_backfill` most | 0 |

**Eltérés a kérésben szereplő 12 003-tól:** a mai dev DB-n a „van forrás
bíró-sora + egyértelműen feloldható + `referee_entity_id` NULL” feltétel
**11 985 meccset** ad, nem 12 003-at. A 11 989 NULL-os meccsből 4 kimarad
(lásd 3. pont), a többi 11 985 egyértelmű. A 12 003 és a 11 985 közti
különbség (18) a mai állapotból nem reprodukálható (korábbi mérés/állapot,
pl. a 45-ös referee-merge előtti állapot vagy más szűrő). A terv a **mért
11 985**-re épül; a script a futás idején számolja újra a listát.

## 2. Feloldási szabály (szigorú, determinisztikus)

1. Forrásnév = `fact.match_official.name` (`role = 'referee'`).
2. A név `identity.fold_name(name)` alakja pontosan egy aktív referee
   entitásra illeszkedik:
   - `core.entity.kind = 'referee' AND merged_into_id IS NULL`, ÉS
   - `fold(canonical_name) = fold(név)`, VAGY van `identity.alias` sor
     `status='reviewed'`-dal, aminek `fold(alias) = fold(név)`.
3. Egy meccs akkor `javítandó`, ha **minden** official referee sora
   feloldódik (nincs többjelöltes vagy feloldhatatlan sor), és az összes sor
   **ugyanarra az egy** entitásra mutat.
4. Nincs fuzzy, nincs ország-találgatás, nincs forrás-slug alapú feloldás.
5. Minden más eset kimarad, `verdict`-tel és indoklással listázódik; a
   futás nem áll meg miatta, de a záró ellenőrzés mutatja a maradékot.

## 3. A 4 kihagyott meccs (nem írjuk át)

| Meccs | Forrás nevek | Miért kimarad |
|---|---|---|
| `01a1fa06-8cc1-7677-98dc-39ce8cb49c86` | `footballdata:A Simmonds`, `research:Stuart Broadfoot` | mindkét név 2 entitásra oldódik (`A Simmonds` + `Stuart Broadfoot` alias) |
| `01a1fa06-8cc4-763e-99fc-fd2e68a7ef7e` | `footballdata:R Donaldson`, `research:Ross Donaldson` | 2 entitásra oldódik (`Ross Donaldson` + `R Donaldson`) |
| `01a1fa06-8cc7-72b6-ba59-85463d2c0957` | `footballdata:T Denholm`, `research:Thomas Denholm` | 2 entitásra oldódik (`Thomas Denholm` + `T Denholm`) |
| `01a20c41-9bd2-72cf-ae05-4e2d586bf422` | `research:A. Chilowicz` | 2 entitás jelölt (`A Chilowicz` és `A. Chilowicz`) |

Ezek duplikátum-párra mutatnak (két aktív referee entitás ugyanarra a névre);
külön döntés (merge) kell, a backfill nem találgat.

## 4. Hatókör és audit

Egy tranzakcióban, csak `-v apply=true` esetén:

1. `core.match`: `referee_entity_id = <feloldott entitás>`, `updated_at = now()`
   — csak ahol `referee_entity_id IS NULL`; a sorok `FOR UPDATE OF m` alatt
   zárolva a before-CTE-ben.
2. `ops.audit_event` meccsenként 1 sor:
   - `action = 'referee_null_backfill'`
   - `subject_kind = 'match'`, `subject_id = match.id`, `actor = 'cli'`
   - `detail`: `policy = 'referee-null-backfill-2026-12-15'`, `batch`,
     `reason`, `rule`, `old_referee_entity_id` (NULL),
     `new_referee_entity_id`, `official_rows` (forrás-kód + név + source_id),
     `old_row` = `to_jsonb(m)` teljes előtte-állapot.
3. Nem nyúl: `fact.match_official`, `core.entity`, `identity.alias`,
   `identity.source_entity_ref`, `identity.review_queue`, `updated_at` kivételével
   más meccs-oszlop.
4. Várt írás apply esetén: **11 985** `core.match` UPDATE + **11 985**
   `ops.audit_event` INSERT.

Idempotencia: a lista csak `referee_entity_id IS NULL` sorokra épül; a 2.
`apply` 0 UPDATE, 0 audit.

## 5. Futtatás

```bash
set -a; . ./.env; set +a

# 1) Dry-run (alapértelmezett; csak SELECT + temp táblák, ROLLBACK)
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -f scripts/archive/2026-12/corrections-2026-12-15-referee-null-backfill.sql

# 2) Élesítés (jóváhagyás után; egy tranzakció)
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -v apply=true -f scripts/archive/2026-12/corrections-2026-12-15-referee-null-backfill.sql

# 3) Záró ellenőrzés (read-only)
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -f scripts/archive/2026-12/check-2026-12-15-referee-null-backfill.sql
```

## 6. Dry-run eredmény (2026-12-15, lefutott, írás nélkül)

- `corrections...sql` dry-run: exit 0; összesítő: NULL-os meccs official
  sorral 11 989, javítandó 11 985, kihagyott 4, backfill meccsek 11 985,
  érintett entitás 2 800, official sorok 11 985; forrás: `research` 11 985;
  cél-entitás refek: `research` 2 674 + `footballdata` 126, mind active;
  utóellenőrzés: `meg_javitando_meccs = 11985`, `cel_meccs_kitoltve = 0`,
  `audit_sor = 0`, `audit_rollback_sor = 0`, majd ROLLBACK.
- `rollback...sql` dry-run: exit 0; 0 backfill audit, 0 visszaállítandó.
- `check...sql`: exit 0; 1. szakasz: 11 989 / 11 985 / 4; audit 0/0/0;
  3. szakasz 0/0/0; 4. szakasz 0/0; kihagyott lista 4 sor; 6. szakasz 0/0.

## 7. Apply + rollback próba tranzakcióban (nem perzisztens)

A két script `apply=true` ága egyetlen `BEGIN … ROLLBACK` tranzakcióban
lefutott (a `COMMIT` sorok cserélve `ROLLBACK`-re, utána a dev DB-ben nem
maradt írás):

- backfill: `INSERT 0 11985` (audit), a `cel_meccs_kitoltve` ellenőrzés
  `11985` kitöltött cél-meccset mutatott;
- rollback apply: `INSERT 0 11985` (`referee_null_backfill_rollback`),
  `visszaallitando_maradt = 0` (a javított utóellenőrzéssel), a rollback
  összesítő 11 985 visszaállítandót látott;
- tranzakció után mérve: `referee_null_backfill` audit 0,
  `referee_null_backfill_rollback` audit 0, `referee_entity_id NULL` +
  official soros meccs 11 989 — a dev DB változatlan.

## 8. Visszaállítás (rollback)

`scripts/archive/2026-12/rollback-2026-12-15-referee-null-backfill.sql`:

- alapból dry-run, `-v apply=true` ír, egy tranzakció;
- minden `referee_null_backfill` audit-sorra (policy szerint), amelyet még nem
  állítottunk vissza (nincs `referee_null_backfill_rollback` ugyanarra a
  backfill audit id-ra);
- csak akkor ír, ha a meccs `referee_entity_id`-ja most is a backfill által
  beírt érték (különben `kihagyva: időközben változott`);
- visszaállítja `referee_entity_id`-t az `old_row.referee_entity_id`-ra
  (NULL) és `updated_at`-et az `old_row.updated_at`-ra, majd meccsenként
  `referee_null_backfill_rollback` auditot ír (`backfill_audit_id`,
  `from_referee_entity_id`, `restored_referee_entity_id`, policy);
- idempotens: 2. futás 0 sort állít vissza.

```bash
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -f scripts/archive/2026-12/rollback-2026-12-15-referee-null-backfill.sql          # dry-run
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -v apply=true -f scripts/archive/2026-12/rollback-2026-12-15-referee-null-backfill.sql
```

Az audit append-only: a `referee_null_backfill` sorok megmaradnak, a rollback
külön akcióval zárja le őket.

## 9. Záró ellenőrzés (elvárt értékek)

`scripts/archive/2026-12/check-2026-12-15-referee-null-backfill.sql` (read-only):

| Szakasz | Backfill előtt (most) | Backfill után | Teljes rollback után |
|---|---:|---:|---:|
| 1) NULL + official sor: összes / cél / kihagyott | 11 989 / 11 985 / 4 | 4 / 0 / 4 | 11 989 / 11 985 / 4 |
| 2) audit `referee_null_backfill` / meccs / rollback | 0 / 0 / 0 | 11 985 / 11 985 / 0 | 11 985 / 11 985 / 11 985 |
| 3) `old_row` hiány / old referee nem NULL / aktuális eltér | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 |
| 4) match merge-ölt entitásra / nem referee entitásra | 0 / 0 | 0 / 0 | 0 / 0 |
| 5) kihagyott meccsek listája | 4 sor | 4 sor | 4 sor |
| 6) rollback audit + referee újra NULL | 0 / 0 | 0 / 0 | 11 985 / 11 985 |

## 10. Kockázatok és megjegyzések

- **Duplikátumok tovább élnek:** a 2 800 cél-entitásból 126 `footballdata`
  refű (rövid nevű) entitás; a 2026-12-15-i 121 eltérés elemzése szerint a
  rövid/teljes nevű duplikátum-párok külön merge-döntést kérnek. Ez a
  backfill csak a NULL hivatkozásokat tölti ki, entitást nem von össze.
- **4 kihagyott meccs** (3 két-forrásos, 1 kétjelöltes) nyitva marad; ezekre
  külön merge/forrás-döntés kell.
- **Zárolás:** egy tranzakció, 11 985 sor `FOR UPDATE` + UPDATE + audit
  INSERT; a futás alatt a meccssorok zárolva, a `statement_timeout` 300 s.
  Ha más írja a táblát, a futás várakozhat/lezárhat — érdemes csendes
  ablakban futtatni.
- **Nincs ország-ellenőrzés:** a szabály név-fold egyezés; a cél-entitás
  országa lehet NULL (nem találgatunk). Ez összhangban van a S102
  referee-policy szellemével (nincs fuzzy, nincs kitalált egyezés).
- **Nem migráció:** tudatos, auditált adatjavítás scripttel, nem
  migrációval; a visszaállítás útja az auditból biztosított.

## 11. Következő döntési pont

1. Jóváhagyod-e a backfill `--apply`-ját a mért **11 985** meccsre a fenti
   scripttel (és utána a záró ellenőrzést)?
2. A 4 kihagyott meccs (3 duplikátum-pár + `A. Chilowicz`) külön szeletben
   kezelendő-e (entitás-merge / forrás-ütközés)?
3. A backfill után futtatandó-e a 121-es eltérés elemzésére javasolt
   duplikátum-merge szelet (a 32 rövid nevű `footballdata` entitás és a
   17 teljes nevű bootstrap entitás)?
