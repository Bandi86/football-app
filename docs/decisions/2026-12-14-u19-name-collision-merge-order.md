# 2026-12-14 — U19 névütközés (Lithuania / Faroe Islands): mi marad, milyen sorrendben merge-ölünk

## Indok

Az `ab149-source-verified-2026-12-12` batch két sora `manual` verdikttel nyitva maradt:
`6XL3Bqvb` (Lithuania U19, LT) és `6ed4wPvO` (Faroe Islands U19, FO). Az ellenőr szerint
ugyanarra a névre két youth entitás él, ezért a cél nem egyértelmű.

A 2026-12-14-i mérés szerint **ez nem férfi–férfi duplikátum**. A név ütközik, a nem nem:
az egyik a férfi U19, a másik a női U19 csapat. A valódi duplikátum a női oldalon van,
három entitással országonként.

## Bizonyíték (2026-12-14, `football_v2_dev`)

| kód / forrás | entitás | nem | ág | ország | meccs | aktív ref | alias |
|---|---|---|---|---|---|---|---|
| soccerway `6XL3Bqvb` (+ research `livescore:10782`) | `01a1e8a9-88d2-70a8-9b0d-966d5f4cc75d` Lithuania U19 | male | youth | LT | 85 | 2 | 5 |
| soccerway `bFQ5DLjh` | `01a20cb7-82c9-7748-b6bc-89350ee9614f` Lithuania U19 | female | women | LT | 0 | 1 | 1 |
| v1-import `v1t-28220` | `01a25fef-40dc-77c5-a39c-4096bce42db3` Lithuania U19 (női) | female | women | LT | 80 | 1 | 1 |
| research `livescore:10934` | `01a20c41-a869-7436-bb2c-7132cda723b4` Lithuania U19 W | female | women | **XX** | 3 | 1 | 1 |
| soccerway `6ed4wPvO`, `Wh6VxEJ0` (+ `livescore:9056`) | `01a1e8a9-88d8-71af-8970-19a3881d9b22` Faroe Islands U19 | male | youth | FO | 57 | 3 | 5 |
| soccerway `juMFspbh` | `01a20cb7-7d8e-7119-b39f-ef613f5ed697` Faroe Islands U19 | female | women | FO | 0 | 1 | 1 |
| v1-import `v1t-26407` | `01a25fef-3845-721a-91c5-3400ca26611c` Faroe Islands U19 (női) | female | women | FO | 71 | 1 | 1 |
| research `livescore:10935` | `01a20c41-a9e7-75fe-aca7-2b81c464762a` Faroe Islands U19 W | female | women | **XX** | 3 | 1 | 1 |

Megerősítő dry-runok (`identity merge-team`, írás nélkül):

- `01a20cb7-82c9…` → `01a1e8a9-88d2…` (férfi): `Error: eltérő kontextus … male/youth/youth vs female/youth/women`
- `01a20cb7-7d8e…` → `01a1e8a9-88d8…` (férfi): ugyanaz az eltérő kontextus
- `01a20cb7-82c9…` → `01a25fef-40dc…` `--via-alias`: átmegy, `meccsek: 0 | ref: 1 | alias: 1 | duplikált meccs: 0`
- `01a20cb7-7d8e…` → `01a25fef-3845…` `--via-alias`: átmegy, ugyanazokkal a számokkal
- `01a20c41-a869…` → `01a25fef-40dc…`: `Error: eltérő kontextus … LT vs XX`
- `01a20c41-a9e7…` → `01a25fef-3845…`: `Error: eltérő kontextus … FO vs XX`

## Döntés

1. **Férfi és női U19 között nincs merge.** A két `manual` A/B sor a férfi entitáson marad
   (`01a1e8a9-88d2…`, `01a1e8a9-88d8…`). A relink nem indokolt; a `manual` verdikt oka
   („duplikált youth entitás”) téves volt: a másik azonos nevű entitás a női csapat.
2. **A női oldalon a túlélő a v1-import entitás**, mert ott van a meccs és a kanonikus
   „… (női)” névforma:
   - LT: `01a25fef-40dc-77c5-a39c-4096bce42db3` (Lithuania U19 (női), 80 meccs)
   - FO: `01a25fef-3845-721a-91c5-3400ca26611c` (Faroe Islands U19 (női), 71 meccs)
3. **A névforma marad a „… (női)”**, nem a „… W”. A „W” alak csak alias.
4. Az `01a20c41-…` (XX országú) entitásokat **előbb ország-pótolni kell** (XX → LT, illetve FO),
   különben a merge-őr elutasítja. Ez a korábbi `team-country-xx-fill` eljárás szerint megy,
   saját policy-vel és audittal.

## Merge sorrend

Sorrend: először a 0 meccses, azonos országú soccerway duplikátum, utána az ország-pótolt
`… W` entitás. Országonként külön lépés, lépésenként ellenőrzéssel.

| # | áldozat (from) | túlélő (to) | előfeltétel | várható hatás |
|---|---|---|---|---|
| 0 | — | — | jóváhagyás | az A/B `manual` 2 ref `confirmed` verify auditja (nem relink) |
| 1 | `01a20cb7-82c9-…` LT női | `01a25fef-40dc-…` | nincs (dry-run tiszta) | 0 meccs, 1 ref, 1 alias átkerül |
| 2 | `01a20c41-a869-…` LT U19 W | `01a25fef-40dc-…` | XX → LT országpótlás | 3 meccs, 1 ref, 1 alias átkerül |
| 3 | `01a20cb7-7d8e-…` FO női | `01a25fef-3845-…` | nincs (dry-run tiszta) | 0 meccs, 1 ref, 1 alias átkerül |
| 4 | `01a20c41-a9e7-…` FO U19 W | `01a25fef-3845-…` | XX → FO országpótlás | 3 meccs, 1 ref, 1 alias átkerül |

Minden merge `identity merge-team --from … --to … --via-alias "<bizonyíték>" --apply` alakban,
mert a nevek eltérnek. A bizonyíték szövege a forrás-kódot és a névazonosságot nevezi meg.

## Lépésenkénti ellenőrzés

Mind a négy lépés után:

- `SELECT count(*) FROM core.match` — a meccsszám nem nőhet (1 236 282 volt 2026-12-14-én);
- duplikált meccs (ugyanaz a pár, ugyanaz a kezdés) = 0;
- `ops.audit_event` `team_merge` sor a lépésre, `detail->>'batch'` jelöléssel;
- a két férfi U19 entitás meccsszáma változatlan (85 és 57);
- az XX csapatok száma 2-vel csökken (országpótlás után), a női U19 entitások száma
  országonként 3 → 1.

## Visszaállítás

A merge visszaállítása nem triviális (a `merge_duplicate` áthelyezi a meccseket és az aliasokat).
Ezért az `ops.dedupe_archive` megőrzi a merge előtti állapotot; a visszaállítási út:
az archive sorból az eredeti `entity_id` visszaírása, majd a meccsek visszapárosítása.
Az országpótlás visszaállítása a saját audit `old_country_id` mezőjéből megy.

## Nyitott döntési pont

1. Jóváhagyod-e a 0. lépést (a 2 `manual` ref `confirmed` verify auditja, relink nélkül)?
2. Jóváhagyod-e az 1. és 3. lépést (a 0 meccses soccerway duplikátumok merge-e)?
3. Az XX → LT/FO országpótlást külön szeletként kérded, vagy együtt a 2. és 4. lépéssel?
