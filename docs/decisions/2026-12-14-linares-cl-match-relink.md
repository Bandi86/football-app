# Linares: a 11 chilei Primera B meccs entitás-döntése (2026-12-14)

**Státusz: DÖNTÉS MEGHOZVA, adat nem változott.** Merge nem történt, relink nem futott.

## 1. Kérdés

A spanyol `Linares Deportivo` (ES) entitáson 11 olyan lezárt meccs van, amelynek a
versenye chilei `Primera B` [CL]. Ezek a chilei `Linares` (CL) klubhoz tartoznak-e?

## 2. Mért állapot (dry-run)

Script: `scripts/archive/2026-12/check-2026-12-14-linares-cl-relink.sql` (csak olvasás, a végén `ROLLBACK`).

| Mutató | Érték |
|---|---|
| Érintett meccs | **11** (5 hazai, 6 vendég) |
| Verseny / szezon | 1 (`Primera B` [CL], 2026/27) |
| Időszak | 2026-03-22 … 2026-06-28, mind `finished` |
| Ellenfél országa | 11/11 CL (General Velásquez, Provincial Osorno, Deportes Rengo, Santiago Morning, Colchagua, Lota Schwager) |
| Cél entitás `Linares` (CL) | él, nincs merge-ölve, male/senior/senior, 28 meccs (Tercera A 2017) |
| Természetes kulcs ütközés az átkötés után | **0 / 11** |
| Gate-állapot ma | 9 `provisional_publish`, 2 `verified_publish`, 0 withheld |
| Verdikt (script) | **`relink → Linares (CL)`** |

## 3. Forrás-oldali gyökér-ok

A v1 forrásrekord **`v1t-5278`** viszi a `Linares` oldalt mind a 11 chilei meccsen,
és ugyanaz a rekord szerepel **163 spanyol** meccsen is (mért: a két halmaz egy
`source_entity_id`-n). A v1-ben tehát egy csapatrekordba olvadt a két klub.

A DB-ben két külön ref van ugyanarra a névre:

| Ref | v1 id | Kontextus | Entitás |
|---|---|---|---|
| `01a1e9e6-e870-74d6-889f-af870a678ef5` | `v1t-5278` | ES, „Linares Deportivo” | ES entitás, 176 meccs |
| `01a255fc-18db-74a4-bc88-b85858755431` | `v1t-11845` | CL, „Linares” | CL entitás, 28 meccs |

A forrásrekordot nem lehet szétválasztani, ezért a különválasztás helye a
**meccs-szintű átkötés** (relink), nem a forrás-ref átírása.

## 4. Külső megerősítés

- A chilei `Deportes Linares` 2026-ban a chilei **harmadosztályban** (`Liga de Segunda`,
  Zona Sur) játszott, pontosan a fenti ellenfelekkel.
- A spanyol `Linares Deportivo` 2025/26-ban a spanyol **Segunda Federación Grupo IV**-ben
  játszik. A két klub külön: más alapítás, más város, más stadion.
- A chilei klub a 2017-es Tercera A-ban szerepelt — ez egyezik a CL entitás 28 meccsével.

Források: anfp.cl (Deportes Linares), es.wikipedia.org (Segunda División Profesional de
Chile 2026, Tercera División A de Chile 2017, Linares Deportivo), linaresdeportivo.es,
t13.cl (2026-os naptár).

## 5. Döntés

A 11 meccs a **chilei `Linares` (CL) entitásra** tartozik
(`01a255fc-18d9-724c-9595-11bac343333c`). Az indok: a verseny országa CL, mind a
11 ellenfél CL-csapat, a chilei klub 2026-ban ebben a ligában játszott, és a
spanyol klub nem játszhat chilei ligában.

Merge nem kell: a két entitás külön klub, nem duplikátum. A teendő 11 meccs
`home_team_id`/`away_team_id` átkötése a CL csapatra.

## 6. Következő lépés (jóváhagyásra vár)

1. Írási script (`corrections-2026-12-14-linares-cl-relink.sql`, dry-run alapból,
   `-v apply=true` élesítés): 11 meccs oldalának átkötése, `ops.audit_event`
   soronként (`policy='linares-cl-match-relink-2026-12-14'`, `old_row` mentve),
   visszaállítási script.
2. Utána `reverify` a 2026-03-22 … 2026-06-28 sávra, és a FOREIGN-blokkolók mérése.

## 7. Nem ellenőrzött / nyitott

- A verseny címkéje `Primera B` [CL], de a 2026-os chilei harmadosztály neve
  `Liga de Segunda`. A címke javítása külön szelet.
- A másik három `Linares` nevű ES entitás (3 és 2 meccs) duplikátum-gyanús; nem része
  ennek a döntésnek.
- A 2026/27 szezon-címke a chilei versenyen nem ellenőrzött (a chilei idény naptári év).
