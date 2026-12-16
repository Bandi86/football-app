# 2026-12-16 — Primera B [CL] 2026/27: a 7 harmadik osztályú csapat sorainak kivétele

**Státusz: TERV — adat nem változott. A mérő és a dry-run script futott (exit 0, ROLLBACK).**

## 1. Kérdés

A `Primera B` [CL] `2026/27` szezonban 7 harmadik osztályú csapat sorai vannak
(Colchagua, Lota Schwager, Deportes Rengo, Provincial Osorno, General Velásquez,
Santiago Morning, Linares Deportivo). Ezeket a sorokat fel kell mérni, és
auditált tervet kell készíteni a kivételükre (kivétel a szezonból, amíg a valódi
versenyük nincs a DB-ben).

Kapcsolódó döntés: `docs/decisions/2026-12-14-laliga2-linares-colchagua-96f1.md`
(6. pont: „a chilei harmadik osztály és a Primera B [CL] 2026/27 szezon
összekeveredése…… ennek rendezése nem része ennek a döntésnek”).
Kapcsolódó döntés: `docs/decisions/2026-12-14-linares-cl-match-relink.md`.

## 2. Mért állapot

Mérő script: `scripts/archive/2026-12/check-2026-12-16-primera-b-cl-third-division-rows.sql`
(csak olvasás, `ROLLBACK`; futott: exit 0).

### 2.1 Összesítő

| Mutató | Érték |
|---|---:|
| Érintett sor | **12** |
| Érintett csapat | **7** (mind a 12 sor: Linares Deportivo + egy másik a 6-ból) |
| `finished` / `canceled` | 11 / 1 |
| Eredményes sor | 12 |
| Provenance sor / sor | 20 / 20 (mind `v1-import`) |
| `editorial_hold` alatt | 0 |
| Archív duplikátum | 0 |
| Időszak (UTC) | 2026-03-22 … 2026-07-12 |
| Precízió / placeholder | mind `date_only`; a `canceled` sor `duplicate_placeholder` |
| Kapu | 2 `verified_publish`, 9 `provisional_publish`, 1 `withheld` (`RESULT_STATUS_INVARIANT`, a `canceled` 96f1 sor) |

### 2.2 Két szezon-sor (a keveredés gyökere)

| season_id | verseny a sorban | szezoncímke | a season tulajdonosa | sorok ebből a 7 csapatból |
|---|---|---|---|---:|
| `01a1e933-6b8a-771b-ad14-028c852c8904` | Primera B [CL] | 2026/27 | **LaLiga 2 [ES]** | **11** (mind `finished`) |
| `01a1fb4d-0065-7357-b2a5-e6aba372d980` | Primera B [CL] | 2026/27 | Primera B [CL] | **1** (a 96f1 sor, `canceled`) |

- A `01a1e933-6b8a…` szezonban vegyesen van 445 LaLiga 2, 64 Primera Nacional [AR],
  30 Segunda División [UY] és 11 Primera B [CL] sor (összesen 550).
- A „tiszta” Primera B [CL] 2026/27 szezon (`01a1fb4d-0065…`, 112 sor) csak a
  96f1 sort tartalmazza a 7 csapatból; a többi 111 sor más csapatoké.
- A Primera B [CL] `2026` szezonjában (149 sor, 2026-02-20 … 2026-11-01) a 7
  csapat egyike sem szerepel.

### 2.3 Csapatonként

| Csapat | hazai | vendég | összes | finished | canceled |
|---|---:|---:|---:|---:|---:|
| Linares Deportivo | 6 | 6 | 12 | 11 | 1 |
| Colchagua | 1 | 1 | 2 | 1 | 1 |
| Deportes Rengo | 1 | 1 | 2 | 2 | 0 |
| General Velásquez | 1 | 1 | 2 | 2 | 0 |
| Lota Schwager | 1 | 1 | 2 | 2 | 0 |
| Provincial Osorno | 1 | 1 | 2 | 2 | 0 |
| Santiago Morning | 1 | 1 | 2 | 2 | 0 |

### 2.4 A 12 sor

| match_id | UTC | állapot | hazai | vendég | season | megjegyzés |
|---|---|---|---|---|---:|---|
| `01a1e9e9-2d3f-73a7-8ad6-7d4f1af0e278` | 2026-03-22 12:00 | finished | General Velásquez | Linares Deportivo | LaLiga 2-s | |
| `01a1e9e9-2d40-7337-a1dd-87572538270b` | 2026-04-11 12:00 | finished | Linares Deportivo | Provincial Osorno | LaLiga 2-s | |
| `01a1e9e9-2d40-7337-a1dd-8758ebddf448` | 2026-04-20 12:00 | finished | Deportes Rengo | Linares Deportivo | LaLiga 2-s | |
| `01a1e9e9-2d41-72e9-bbe6-9302bcdff4bc` | 2026-04-26 12:00 | finished | Linares Deportivo | Santiago Morning | LaLiga 2-s | |
| `01a1e9e9-2d42-75a4-b9d2-2d85516c7784` | 2026-05-10 12:00 | finished | Colchagua | Linares Deportivo | LaLiga 2-s | |
| `01a1e9e9-2d44-7403-be2d-0af23954a62f` | 2026-05-24 12:00 | finished | Linares Deportivo | General Velásquez | LaLiga 2-s | |
| `01a1e9e9-2d44-7403-be2d-0af4145c873c` | 2026-05-31 12:00 | finished | Lota Schwager | Linares Deportivo | LaLiga 2-s | |
| `01a1e9e9-2d47-7648-b5ab-416c920f71a4` | 2026-06-07 12:00 | finished | Provincial Osorno | Linares Deportivo | LaLiga 2-s | |
| `01a1e9e9-2d49-7384-a91c-5efd568d5bf3` | 2026-06-14 12:00 | finished | Linares Deportivo | Lota Schwager | LaLiga 2-s | |
| `01a1e9e9-2d4b-77af-a8be-c64f65212add` | 2026-06-21 12:00 | finished | Linares Deportivo | Deportes Rengo | LaLiga 2-s | |
| `01a1e9e9-2d4d-73c7-a687-44304522ab01` | 2026-06-28 12:00 | finished | Santiago Morning | Linares Deportivo | LaLiga 2-s | |
| `01a24afd-96f1-71a5-8284-ba9549028dc1` | 2026-07-12 12:00 | canceled | Linares Deportivo | Colchagua | Primera B-s | 2026-12-16-én ide lett átírva (round 14); `RESULT_STATUS_INVARIANT` blokker |

### 2.5 Miért hiba

- A 7 csapat a chilei harmadik osztályban (Segunda División Profesional /
  „Liga de Segunda”) játszott 2026-ban (források:
  `docs/decisions/2026-12-14-laliga2-linares-colchagua-96f1.md` 2. pont).
- A DB-ben nincs harmadik osztályú chilei verseny, ahova át lehetne tenni őket:
  csak `Tercera A` (2017, 210 meccs) és `Segunda Division - Relegation Group`
  (2026/27, 1 meccs: S. Morning – Deportes Rengo, 2026-11-16), valamint két
  0 meccses csoport (`Feljutók`, `Osztályozó csoport`) van.
- A sorok egy része most publikálható (11 `verified_publish`/`provisional_publish`),
  tehát a felületen Primera B-meccsként látszanak.

## 3. Lehetőségek

| Lehetőség | Értékelés |
|---|---|
| **A) Marad, csak dokumentált kivétel** | Elvetve: a sorok látszanak a felületen és a szezon-számolásban. |
| **B) Kivétel: `ops.editorial_hold` + audit (ajánlott)** | A 12 sor kikerül a napi feedből és az audit-számolásból; az adat (eredmény, provenance, kapu) megmarad; a későbbi rendezéshez bármikor visszavonható. |
| **C) Átkötés harmadik osztályú versenybe** | Csak új chilei harmadik osztályú verseny + szezon létrehozása után lehetséges; nagyobb, külön döntés (új entitás a DB-ben). |
| **D) Törlés / archív duplikátumnak jelölés** | Elvetve: valódi meccsek, valódi eredmények (a dedupe sem talált párjukat). |

**Ajánlás: B.** A hold okmegnevezése új `reason`:
`COMPETITION_THIRD_DIVISION_MISMATCH`. Ez az `ops.editorial_hold` dokumentált
mechanizmusa („kézi visszatartás”, `docs/operations/2026-12-08-napi-feed-szabaly.md`
5. szabály).

## 4. Végrehajtási terv (B)

### 4.1 Scriptek

| Cél | Fájl |
|---|---|
| Mérés (csak olvas) | `scripts/archive/2026-12/check-2026-12-16-primera-b-cl-third-division-rows.sql` |
| Kivétel: hold + audit (dry-run alapból, `-v apply=true`) | `scripts/archive/2026-12/corrections-2026-12-16-primera-b-cl-third-division-hold.sql` |
| Visszaállítás (dry-run alapból, `-v apply=true`) | `scripts/archive/2026-12/rollback-2026-12-16-primera-b-cl-third-division-hold.sql` |

### 4.2 Mit ír apply-kor

1. `ops.editorial_hold`: 12 sor, `reason = 'COMPETITION_THIRD_DIVISION_MISMATCH'`,
   magyar `note`-tal; `ON CONFLICT (match_id) DO NOTHING`.
2. `ops.audit_event`: 12 sor, `action = 'match_editorial_hold'`, `actor = 'cli'`,
   `subject_kind = 'match'`, `detail`: `policy`/`batch =
   'primera-b-cl-third-division-hold-2026-12-16'`, `reason`, `competition_id`,
   `season_id`, `season_label`, `home`, `away`, `evidence`, `old_row`
   (a meccs teljes `to_jsonb` képe).

Nem változik: `core.match` bármely oszlopa, eredmény, provenance, `publish_gate`,
csapat, verseny, szezon.

### 4.3 Dry-run eredmény (futott, 2026-12-16)

- `check` script: 12 sor, 7 csapat, 11 finished + 1 canceled; hold 0.
- `corrections` script dry-run: **12 `kivétel (hold + audit)`**, 0 `már jó`,
  0 `ütközés`; utóellenőrzés: `hold_sorok = 0`, `audit_sor = 0`,
  `meg_hold_alatt_nem_all = 12`; `ROLLBACK`, exit 0.
- `rollback` script dry-run: 0 visszavonandó hold, 0 rollback audit; exit 0.

### 4.4 Várt hatás apply-kor

| Mutató | Előtte | Utána |
|---|---:|---:|
| `ops.editorial_hold` (ezzel az okkal) | 0 | **12** |
| `ops.audit_event` (`match_editorial_hold`, ez a batch) | 0 | **12** |
| `core.match` sorok | 1 236 301 | 1 236 301 (változatlan) |
| `ops.publish_gate` | 2 verified / 9 provisional / 1 withheld | változatlan |

A hold után a 12 sor nem szerepel a napi feedben és az audit-számolásban
(a day/audit lekérdezések `NOT EXISTS (ops.editorial_hold …)` szűrője miatt).

### 4.5 Utána kötelező ellenőrzés

```sql
-- 1) hold + audit
SELECT (SELECT count(*) FROM ops.editorial_hold WHERE reason='COMPETITION_THIRD_DIVISION_MISMATCH') AS hold,
       (SELECT count(*) FROM ops.audit_event WHERE action='match_editorial_hold'
          AND detail->>'batch'='primera-b-cl-third-division-hold-2026-12-16') AS audit;   -- várt: 12 / 12
-- 2) a 12 sor mind hold alatt
--    (a corrections script utóellenőrzése: meg_hold_alatt_nem_all = 0)
-- 3) idempotencia: a corrections script másodszori dry-runja: 0 hold_alá_tevendő, 12 már jó
```

### 4.6 Visszaállás

`scripts/archive/2026-12/rollback-2026-12-16-primera-b-cl-third-division-hold.sql -v apply=true`:
törli a 12 hold sort (csak a batch auditjával egyező `match_id`-kra), és 12
`match_editorial_hold_rollback` audit sort ír. Idempotens.

## 5. Kapcsolódó nyitott pontok (nem része ennek a szeletnek)

1. **Season_id csere:** a 11 sor a LaLiga 2 [ES] 2026/27 season-sorában van
   (`01a1e933-6b8a…`), nem a Primera B [CL] 2026/27 season-sorában
   (`01a1fb4d-0065…`). A hold után is javítandó (a valódi harmadik osztályú
   szezon megjelenésekor).
2. **Linares-relink:** a 12 soron a hazai/vendég oldal a spanyol
   `Linares Deportivo` [ES] entitás; a 2026-12-14-i döntés a chilei `Linares` [CL]
   entitásra kötné át (11 meccs), a script még nincs meg.
3. **Harmadik osztályú verseny:** új chilei verseny + szezon létrehozása, utána
   a 12 sor áthelyezése és a hold visszavonása.
4. **96f1 sor:** a 2026-12-16-i átírás (`round_label = 14`) a rossz szezonba
   (Primera B 2026/27) tette; a kivétel ezt a sort is lefedi.

## 6. Nem ellenőrzött

- A hold pontos felületi hatása (feed, szezonoldal, API) nem lett lekérdezve
  apply nélkül; a mechanizmus a day/audit tesztekben dokumentált.
- A chilei harmadik osztály 2026-os többi meccse nincs a DB-ben (nem ellenőrzött,
  hogy más csapatok is érintettek-e).
