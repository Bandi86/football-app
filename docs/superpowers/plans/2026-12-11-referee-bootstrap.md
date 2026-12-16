# 2 648 játékvezető-entitás létrehozása — terv (2026-12-11)

**Státusz: TERV, nem futott. Adat nem változott.** A dry-run parancs lefutott,
de csak SELECT-eket futtat.

## 1. Hatókör

`identity.review_queue`, ahol `entity_kind='referee'` és `status='pending'`:
**2 648 sor**. Más pending sor (csapat, játékos) nem érintett.

Országot a terv **nem pótol és nem talál ki**: nincs új `core.country` sor. A
négy országos kontextusú sorból a meglévő kódot használja, ha létezik; a többi
entitás `country_id = NULL` (őszinte hiány).

## 2. Módszer

Soronként a meglévő, tranzakciós CLI-út:

```bash
rust/target/debug/footballctl identity approve-create <review-id> \
  --note "referee-bootstrap-2026-12-11"
```

Ez egy tranzakcióban:

1. `core.entity` sor (`kind='referee'`, ország a kontextusból vagy NULL);
2. `identity.alias` sor (`status='reviewed'`, `method='manual_review'`);
3. `identity.source_entity_ref` sor (a forrás rekord → új entitás);
4. a review-sor `approved` döntése;
5. `ops.audit_event` sor `identity_approve_create` akcióval, `detail`-ben a
   `queue_id`, `entity_id` és a batch-note.

A batch `approve-create-all` **nem** használható: az minden pending sort
jóváhagy, nem csak a játékvezetőket.

## 3. Dry-run eredmény (ma, read-only)

| Ellenőrzés | Érték |
|---|---|
| Pending játékvezető review | **2 648** |
| Egyedi javasolt név | 2 648 |
| Azonos nevű létező játékvezető-entitás | **0** |
| Forrás nélküli sor | 0 |
| Országos kontextusú sor | 4 |
| Létrehozandó entitás | **2 648** |

Mivel nincs azonos nevű létező entitás, a `approve-create` minden sorra **új**
entitást hoz létre (a meglévő egyezés újrahasznosító ága nem lép be).

## 4. Hány sor oldódna meg

| Sor | Most | Létrehozás után |
|---|---|---|
| Pending játékvezető review | 2 648 | **0** |
| Játékvezető entitás | 1 195 | **3 843** |
| Aktív játékvezető source-ref | 1 195 | **3 843** |

Összes írt sor: 2 648 × 5 = **13 240** (entitás, alias, ref, review-döntés,
audit).

A meccsek játékvezető-hivatkozása (`core.match.referee_entity_id`) **nem**
változik ettől. Azok a következő ingest futásnál töltődnek ki, amikor a
forrás ismét feldolgozza a meccseket.

## 5. Futtatás

```bash
./scripts/archive/2026-12/referee-bootstrap-2026-12-11.sh            # dry-run
./scripts/archive/2026-12/referee-bootstrap-2026-12-11.sh --apply    # írás
```

A script a végén kiírja: létrehozva / hiba, maradt pending, audit sorok száma,
ország nélküli új entitások száma.

**Idempotens:** a lista csak `status='pending'` sorokat tartalmaz, ezért a
második futás 0 sort dolgoz fel. Egy megszakadt futás után a már jóváhagyott
sorok kimaradnak.

## 6. Ellenőrzés apply után

```sql
-- 1) maradt-e pending játékvezető
SELECT count(*) FROM identity.review_queue
 WHERE entity_kind='referee' AND status='pending';              -- várt: 0

-- 2) audit = létrehozott entitás
SELECT count(*) FROM ops.audit_event
 WHERE action='identity_approve_create'
   AND detail->>'note'='referee-bootstrap-2026-12-11';          -- várt: 2648

-- 3) minden új entitásnak van aktív refje
SELECT count(*) FROM ops.audit_event a
  LEFT JOIN identity.source_entity_ref r
    ON r.entity_id=(a.detail->>'entity_id')::uuid AND r.status='active'
 WHERE a.action='identity_approve_create'
   AND a.detail->>'note'='referee-bootstrap-2026-12-11'
   AND r.id IS NULL;                                            -- várt: 0

-- 4) országpótlás nem történt
SELECT count(*) FROM core.entity e
  JOIN ops.audit_event a ON e.id=(a.detail->>'entity_id')::uuid
 WHERE a.action='identity_approve_create'
   AND a.detail->>'note'='referee-bootstrap-2026-12-11'
   AND e.country_id IS NOT NULL;                                -- várt: 4 (kontextusból)
```

## 7. Visszaállítás

A batch az audit `detail.note` mezőjéről azonosítható. Visszaállítás (csak
jóváhagyással, mert törléssel jár):

```sql
-- 1) ha még nincs meccs-hivatkozás az új entitásokra
SELECT count(*) FROM core.match m
  JOIN ops.audit_event a ON m.referee_entity_id=(a.detail->>'entity_id')::uuid
 WHERE a.action='identity_approve_create'
   AND a.detail->>'note'='referee-bootstrap-2026-12-11';        -- várt: 0

-- 2) review vissza pendingre, majd ref/alias/entity törlése
UPDATE identity.review_queue q SET status='pending', decided_by=NULL, decided_at=NULL
  FROM ops.audit_event a
 WHERE a.action='identity_approve_create'
   AND a.detail->>'note'='referee-bootstrap-2026-12-11'
   AND q.id=(a.detail->>'queue_id')::uuid;
DELETE FROM identity.source_entity_ref r USING ops.audit_event a
 WHERE a.action='identity_approve_create'
   AND a.detail->>'note'='referee-bootstrap-2026-12-11'
   AND r.entity_id=(a.detail->>'entity_id')::uuid;
DELETE FROM identity.alias al USING ops.audit_event a
 WHERE a.action='identity_approve_create'
   AND a.detail->>'note'='referee-bootstrap-2026-12-11'
   AND al.entity_id=(a.detail->>'entity_id')::uuid;
DELETE FROM core.entity e USING ops.audit_event a
 WHERE a.action='identity_approve_create'
   AND a.detail->>'note'='referee-bootstrap-2026-12-11'
   AND e.id=(a.detail->>'entity_id')::uuid;
```

A visszaállítás után új audit sor készül (`identity_bootstrap_rollback`), hogy
a lánc teljes legyen.

## 8. Kockázatok

- **Duplikált alakok:** a korábbi triázs 48 duplikátum-csoportot talált. Ezt a
  2026-12-12-es frissítés kezeli: a 96 duplikátum-alak kizárva, helyettük a
  referee-canonical batch hoz létre csoportonként egy entitást (9. pont).
- **Játékosnév-egyezés:** 44 név egyezik egy játékos nevével. Lehet valódi
  játékvezető, ezért a terv nem zárja ki őket.
- **A meccs-hivatkozás nem javul azonnal:** a `match_official` csak a következő
  forrás-feldolgozásnál frissül.
- **3 843 játékvezető-entitás** lesz, ország nélkül. A megjelenítésnél ez
  hiányzó adat, nem hiba.

## 9. Frissítés (2026-12-12): duplikátum-alakok kizárva

A terv eredeti változata minden pending sort létrehozott volna, köztük a
2026-12-11-es triázs 95 duplikátum-alakját (48 pár-csoport). Ez duplikált
entitásokat adott volna. A `scripts/archive/2026-12/referee-bootstrap-2026-12-11.sh` most
**kizárja** ezeket.

Kizárólista: `scripts/archive/2026-12/corrections-2026-12-12-referee-canonical-groups.tsv`
(96 név: 45 kanonikus, 45 variáns, 6 HOLD; a HOLD a döntésig szintén kizárt).
Az egyezés foldolt néven történik (`identity.fold_name`). Ha a lista nem
található, a script **megáll**, nem fut kizárás nélkül.

Mért hatás (dry-run, 2026-12-12):

| Sor | Érték |
|---|---|
| Pending referee review (összes) | 2 756 |
| Kizárt duplikátum-alak | **96** |
| **Bootstrap hatókör (maradó sor)** | **2 660** |
| Ebből azonos foldolt nevű létező referee entitás | 1 (`A. Chilowicz` = `A Chilowicz `) |
| Országos kontextusú sor a hatókörben | 4 |

A kizárt 96 sor sorsa külön szelet:
`docs/superpowers/plans/2026-12-12-referee-canonical-duplicates.md` (csoportonként
**egy** entitás). A két script így nem hoz létre ugyanarra a névre két entitást.

Az `A. Chilowicz` sor nem duplikátum: az `approve-create` a meglévő entitást
használja újra (egyező foldolt név), ezért a létrehozandó entitás száma ott
1-gyel kevesebb lehet a hatókör-sorszámnál.

## 10. Nem ellenőrzött

- Az `--apply` nem futott le; a 2 648 létrehozás valós hatása (idő, hibák)
  ismeretlen. A script soronként külön tranzakciót indít, ezért hosszú futás
  várható.
- A duplikátum-alakok merge-je nem készült el.
- A webes személyazonosság-ellenőrzés nem történt meg.

## 11. Futtatás eredménye (2026-12-12, `--apply`)

Futott: `./scripts/archive/2026-12/referee-bootstrap-2026-12-11.sh --apply` (2 660 soros hatókör).
Futásidő ~1 perc, hiba: 0.

| Ellenőrzés | Előtte | Utána | Elvárt |
|---|---|---|---|
| Referee entitás (`merged_into_id IS NULL`) | 1 195 | **3 855** | 1 195 + 2 660 |
| Pending referee review | 2 756 | **96** | 96 (a kizárt duplikátum-alak) |
| Audit `identity_approve_create` (batch-note) | 0 | **2 660** | 2 660 |
| Aktív `source_entity_ref` az új entitásokra | — | **2 660** | 2 660 |
| Alias az új entitásokra | — | **2 660 / 2 660** | 2 660 |
| Meccs, amely az új entitásokra mutat | — | **0** | 0 |
| Új entitás országgal | — | **0** | 4 |

**Eltérés (ismert):** 4 review-sor `context.country_code = 'GB-SCT'`, és a
`core.country` tartalmazza ezt a kódot (`C Spence`, `R Donaldson`, `A Simmonds`,
`T Denholm`), mégsem lett ország az entitásokon. Ok: a `review.rs`
`approve_create` a személyfajtáknál a `ctx` változóból olvassa az országot, de
`ctx` csak `kind='team'` esetén épül fel (`None` referee-nél), ezért az ág
mindig NULL-t ad. A kód kommentje (S102) ezzel ellentétes. Adatvesztés nincs
(a hiány NULL), javítás külön szelet.

A 96 kizárt duplikátum-alak sorsa:
`docs/superpowers/plans/2026-12-12-referee-canonical-duplicates.md`.
