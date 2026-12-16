# `ops.dedupe_archive`: 22 önmagába olvasztott sor javítási terve (2026-12-14)

**Státusz: VÉGREHAJTVA (2026-12-16)** — az A-bucket 11 sora javítva; B 2 + C 9 érintetlen (a C-hez továbbra is kézi döntés kell).

Mérés: `scripts/archive/2026-12/check-2026-12-14-dedupe-archive-self-survivor.sql` (csak olvasás, `ROLLBACK`).

## 1. Probléma

`ops.dedupe_archive` 45 490 sora közül **22** sorban `survivor_id = duplicate_id`.
A sor azt állítja, hogy a meccset önmagába olvasták be. Ez adathiba a
lenyomatban: a valódi túlélő meccs id-ja hiányzik.

Mind a 22 sor **2026-11-21-én** keletkezett, az S78-as algériai `Ligue 1`
tisztításból (21 sor) és 1 `TBD placeholder` törlésből.

Gyökér-ok: a `merge_duplicate` hívója ugyanazt az id-t adta túlélőnek és
áldozatnak. A kód ma már védi ezt: `dedupe.rs` `merge_duplicate` őrrel indul
(„a túlélő és az áldozat ugyanaz a meccs”), ezért új ilyen sor nem keletkezhet.
A 22 sor a védelem előtti állapot maradványa.

## 2. Besorolás (mért)

A payload `match` mezője megadja a törölt meccs csapatpárját és kickoffját.
A jelölt-túlélő: azonos csapatpár, ±10 napon belül, ma élő meccs.

| Kategória | Sor | Mit jelent |
|---|---|---|
| **A — javítható** | **11** | pontosan 1 jelölt, és az nem a duplicate; mind `Ligue 1` 2026/27, 0 nap eltérés |
| **B — self helyes** | **2** | a jelölt a duplicate maga: a meccs ma él, a sor csak történet (a note is ezt írja) |
| **C — HOLD** | **9** | 8 sornál nincs azonos pár ±10 napon belül; 1 sornál (`e16953ad`, TBD placeholder) a jelölt más verseny (`Serie B`) |

Az A-bucket 11 sora (javasolt `survivor_id`):

| Archive id | Duplicate (törölt) | Fake dátum | Új survivor |
|---|---|---|---|
| `33603ce2…` | `01a1fd96-34ab…` | 2026-11-21 | `01a1ff09-3a1a…` |
| `1fe6a8a5…` | `01a1fc04-eb4c…` | 2026-11-23 | `01a2076a-b7ee…` |
| `50139721…` | `01a1fc04-eb4d…` | 2026-11-23 | `01a2076a-b7f0…` |
| `f6c8d575…` | `01a1fc04-eb4f…` | 2026-11-23 | `01a2076a-b7f2…` |
| `5e776bb9…` | `01a1fc05-93d8…634c` | 2026-11-28 | `01a220f1-b7c2…` |
| `6c9a04c4…` | `01a1fc05-93d5…` | 2026-11-28 | `01a220f1-b7ba…` |
| `846b57eb…` | `01a1fc05-93d7…` | 2026-11-28 | `01a220f1-b7c0…` |
| `8e981977…` | `01a1fc05-93d6…` | 2026-11-28 | `01a220f1-b7be…` |
| `9bd28733…` | `01a1fc05-93db…` | 2026-11-28 | `01a220f1-b7cd…` |
| `c809ca84…` | `01a1fc05-93d9…` | 2026-11-28 | `01a220f1-b7c8…` |
| `ff1a4482…` | `01a1fc05-93da…` | 2026-11-28 | `01a220f1-b7cb…` |

A B-bucket (nem írunk): `3a2e9425…` (USM Alger–MC Alger, `01a1fe6d-c1de-7b68…`)
és `8836f0dd…` (CR Belouizdad–CS Constantine, `01a1fe6d-c1de-7c18…`).
Mindkét meccs él (`postponed`), a note szerint legalább az egyik
„visszaállítva 2026-12-10: a meccs él, ez a sor csak történet”.

## 3. Tervezett írás (A-bucket, jóváhagyás után)

Egy tranzakció, soronként őrökkel:

1. csak olyan sor, ahol `survivor_id = duplicate_id` (idempotens: második futás 0 sor);
2. a javasolt survivor ma él (`core.match`), és nem a duplicate;
3. a javasolt survivor nem szerepel `duplicate_id`-ként egy másik archive-sorban;
4. az audit `old_row`-ba bekerül a régi `survivor_id`.

```sql
UPDATE ops.dedupe_archive d SET survivor_id = f.new_survivor
  FROM fix f
 WHERE d.id = f.archive_id AND d.survivor_id = d.duplicate_id;
```

Audit: `ops.audit_event`, `action='dedupe_archive_survivor_fix'`,
`policy='dedupe-archive-survivor-2026-12-14'`, `subject_id = archive id`,
detail: `old_survivor_id`, `new_survivor_id`, `duplicate_id`, `candidate_day_diff`,
`evidence='azonos csapatpár, azonos nap, a duplicate törölve, a jelölt ma él'`.

## 4. Visszaállás

A visszaállítás egyszerű: `survivor_id` vissza a `duplicate_id`-re az audit
`old_survivor_id` mezőjéből, saját audit-sorral
(`action='dedupe_archive_survivor_rollback'`). Törlés nincs.

## 5. Kockázat

- Az archívum történeti napló: a `survivor_id` átírása a múltat pontosítja, nem a
  jelen adatot. Meccs, eredmény, gate nem változik.
- Az A-bucket jelöltjei a „valódi forduló” meccsei (a note szerint a valós forduló
  25/11–01/12); a jelölt a fake fixture-rel azonos csapatpárú és azonos napú, de más
  verseny/szezon id alatt él. Ez erős, de nem teljes bizonyíték: a két meccs
  eredményét nem hasonlítottam össze.
- A C-bucket 9 sora javítatlan marad; ezekhez kézi döntés kell (a törölt fake
  fixture-nek nincs ma élő párja).

## 6. Nem ellenőrzött

- Az A-bucket jelöltjeinek eredménye/állapota a törölt sorral (a payload `result`
  mezője 21 sornál `null`, tehát nincs mit összevetni).
- A 8 C-sor esetében, hogy a fake fixture valóban hamis volt-e (a note szerint igen),
  és hogy a valós meccs más néven él-e máshol.
- A `e16953ad` (TBD placeholder) valódi párja; a jelölt `Serie B` versenyben van,
  ezért nem fogadtam el.

## 7. Következő döntési pont

1. Jóváhagyod-e az A-bucket 11 sorának javítását (auditált scripttel)?
2. A B-bucket 2 sorát hagyjuk-e így (történet), vagy kapjon külön „restored” jelzést?
3. A 9 C-sor: töröljük a sort, vagy maradjon `duplicate_id`-n „nincs túlélő” jelentéssel?
