# A nyitott döntések lezárása (2026-12-15)

**Státusz: VÉGREHAJTVA (2026-12-16)** — mind a 4 lépés lefutott (lásd `docs/decisions/2026-12-16-nyitott-dontesek-es-foreign-blokk.md`), audit + rollback scriptekkel.
Érintett: (1) Villa Dalmine 2016-01-31 szezon-áthelyezés, (2) Al Najma
duplikátum-párok, (3) Al Shorta [SY], (4) Police United 2 CAF-meccs.

Minden javasolt lépés auditált, idempotens, dry-run alapú, és van rollbackje.
A futtatáshoz jóváhagyás kell; a dry-runok lefutottak (lásd 5. pont).

---

## 1. Villa Dalmine 2016-01-31 — szezon-áthelyezés

### 1.1. Mért állapot (2026-12-15)

- A meccs (`01a2458c-65f5-770b-a09b-0a4cd008abb7`, 2016-01-31, Independiente
  Rivadavia – Villa Dalmine) a Primera Nacional **[AR] 2015** szezonban van.
- A Primera Nacionalnak **nincs 2016 szezonja** (2014, 2015, 2016/17, …).
- A 2015 szezonban 2016-ban már csak **11 meccs** van: 2016-01-29 (1),
  2016-01-30 (5), 2016-01-31 (5) — teljes 1. forduló (22 csapat), mind
  `finished`, `date_only`, eredménnyel. A Villa Dalmine meccs ezek egyike.
- A 2026-12-13-i tervben javasolt cél-id (`01a24b79-3f3c-…`) a Thai League 1
  2016 szezonja: **hibás**, nem használható.

### 1.2. Javaslat

1. Új `core.season` létrehozása: `id = 01a26002-0000-7000-8000-000000000016`,
   `competition_id = 01a1fa06-171a-7657-b300-a5232109d2a4` (Primera Nacional
   [AR]), `label = '2016'`, `starts_on/ends_on = NULL` (mint a többi szezon).
2. Mind a **11 meccs** átemelése a 2015 szezonból az új 2016 szezonba (nem
   csak a Villa Dalmine: ugyanaz a forduló, ugyanaz a szezonhatár).
3. Audit: `season_create` (1) + `match_season_correction` (11, `old_row`),
   policy `primera-nacional-2016-season-2026-12-15`.
4. Forrás: Wikipedia *Campeonato de Primera B Nacional 2016*, Global Sports
   Archive (2016-01-31 Independiente Rivadavia 0–0 Villa Dálmine, 1. forduló).

Gate-hatás: nincs (a verification szabályok nem használnak szezont); reverify
nem kell.

### 1.3. Scriptek

- `scripts/archive/2026-12/corrections-2026-12-15-primera-nacional-2016-season.sql`
- `scripts/archive/2026-12/corrections-2026-12-15-primera-nacional-2016-season-rollback.sql`
  (vissza a 2015 szezonba, majd az új üres szezon törlése)

Dry-run eredménye: a 2015 szezonban 11 meccs → a tranzakcióban 1 új szezon,
11 áthelyezett meccs, 0 maradt a 2015 szezonban, audit: `season_create` 1 +
`match_season_correction` 11; ROLLBACK.

---

## 2. Al Najma duplikátum-párok (2 pár, 4 sor)

### 2.1. Mért állapot és az eldöntött kérdés

| Nap | Duplikátum (BH oldal, törlendő) | Túlélő (SA oldal, marad) |
|---|---|---|
| 2026-09-01 | `01a26453-8021-…` Al-Najma (BH) – Al Jabalain, 02:00, v1-import `v1-2641152`, `verified_publish` | `01a21285-abc3-…` Al Najma (SA) – Al Jabalain, 19:40, research `fm:1000018437`, 3. forduló, `provisional_publish` |
| 2026-09-07 | `01a26453-85ff-…` Al Okhdood (SA) – Al-Najma (BH), 14:00, v1-import `v1-2619523`, `verified_publish` | `01a2125e-f5c7-…` Al Akhdoud (SA) – Al Najma (SA), 19:20, research `fm:1000018443`, 4. forduló, `provisional_publish` |

A forrás-megfigyelések kickoffja (korábbi mérés): a BH soroknál 00:00Z
(02:00) „exact” jelöléssel, illetve 12:00Z `date_only` (14:00) — helyőrzők; a
SA soroknál 17:40Z (19:40) és 17:20Z (19:20), fordulószámmal. Ezért **a
SA-oldali (research) sorok a valódiak**, a BH-oldali sorok duplikátumok.

### 2.2. Javaslat

1. **Csapat-duplikátum merge:** `Al Akhdoud` (`01a1fc04-fcc7-…`, 13 meccs)
   beolvasztása az `Al Okhdood` (`01a20cb7-7676-…`, 188 meccs) entitásba
   `footballctl identity merge-team --via-alias` paranccsal (eltérő név, ezért
   bizonyíték-szöveg kell: ugyanaz a szaúdi klub, Al-Okhdood Club, Najran).
   Preview: 13 meccs, 2 alias, 1 ref, 209 játékos-spell, 1 asset.
2. **A 2 BH-oldali sor archiválása és törlése:**
   `ops.dedupe_archive` payload (match, gate, result, provenance, source_ref),
   provenance és meccs-ref átmozgatás a túlélőre, audit
   `match_dedupe_merge` (policy `al-najma-duplicate-2026-12-15`).
   A `dedupe pair` eszköz nem használható (azonos kickoffot követel).
3. **Kötelező utólépés:** `footballctl reverify` a 2 napra (2026-09-01,
   2026-09-07) — a túlélő provenance-a bővül (v1-import is), a gate újramérés
   után lehet `verified_publish`.
4. A túlélőn: 2 ref, 10 provenance (5 selected) a dry-run szerint.

### 2.3. Scriptek

- `scripts/archive/2026-12/corrections-2026-12-15-al-najma-duplicate-archive.sql`
- `scripts/archive/2026-12/corrections-2026-12-15-al-najma-duplicate-archive-rollback.sql`
  (az archive payloadból visszaemeli a 2 sort, a túlélőről törli az átvitt
  provenance-t; utána reverify a 2 napra)
- `scripts/archive/2026-12/run-2026-12-15-al-najma-hold.sh` — dry-run / `--apply`
  (merge-team + archiválás + auto reverify) / `--reverify`

Dry-run eredménye: 2 pár, 0 maradt duplikátum, 2 archív sor, 2 túlélő
(2 ref, 10 provenance, 5 selected, gate `provisional_publish`), audit
`match_dedupe_merge` 2; a merge preview dry-run; ROLLBACK.

---

## 3. Al Shorta [SY]

### 3.1. Mért állapot

- Meccs: `01a1f39d-3b4a-7026-b265-30eef79529f0` (2026-11-19, Premier League
  [SY], Al Shorta – Tishreen), `provisional_publish`, blokkoló nélkül.
- A **csapat** (`core.team`) országa már **SY** (időközben javítva); az
  **entitás** (`core.entity.country_id`) országa még **NULL**.

### 3.2. Javaslat

- Az entitás országának beállítása **SY**-ra (`entity_country_correction`,
  `old_row`, policy `al-shorta-sy-2026-12-15`). A meccs helyes, nem mozgatjuk.
- Névátírás (`Al-Shorta Damascus`) nem része ennek a lépésnek (külön
  név-döntés; a kliens-megjelenést érintené).
- Gate-hatás: nincs (a csapat országa nem változik). Opcionális:
  `footballctl reverify --from 2026-11-19 --to 2026-11-19`.
- Forrás: 365Scores, TheSportsDB (Syrian Premier League 2026/27), Darbah.

### 3.3. Scriptek

- `scripts/archive/2026-12/corrections-2026-12-15-al-shorta-sy-entity-country.sql`
- `scripts/archive/2026-12/corrections-2026-12-15-al-shorta-sy-entity-country-rollback.sql`

Dry-run eredménye: entitás ország NULL → SY, csapat SY, audit
`entity_country_correction` 1; ROLLBACK.

---

## 4. Police United — 2 CAF Champions League meccs

### 4.1. Mért állapot

- Meccsek: `01a255d7-8b5f-73e0-a7b0-2ca1dd4020b8` (2025-10-17, Police United
  [TH] – Al Hilal Omdurman) és `01a255d7-8cc9-749f-8488-67fe7a5162c7`
  (2025-10-24, Al Hilal Omdurman – Police United [TH]); CAF Champions League,
  verseny-ország XX; `provisional_publish`, blokkoló nélkül.
- Kenya Police (`01a1fa06-71ae-7144-841d-e027ab419ada`, KE) 7 meccs, ref
  `livescore:189489`; Police FC (`01a1fdc9-31fe-7120-a2ac-71be38c24add`, KE)
  0 meccs, ref `AX15Kdd9`. Mindkét entitás országa már KE.
- Forrás: a 2025/26 CAF CL selejtezőben Kenya Police FC – Al Hilal Omdurman
  0–1 (Nairobi, 2025-10-17), majd 1–3 (2025-10-24) — CAF, Wikipedia
  *2025–26 CAF Champions League qualifying rounds*, Transfermarkt.

### 4.2. Javaslat

1. **Csapat-merge:** `Police FC` (`01a1fdc9-31fe-…`, `AX15Kdd9`) beolvasztása
   a `Kenya Police` (`01a1fa06-71ae-…`) entitásba `footballctl identity
   merge-team --via-alias` paranccsal. Preview: 0 meccs, 0 alias, 1 ref.
2. **Meccs-átírás:** a 2 meccs Police United [TH] oldalának átírása a Kenya
   Police csapatra (`match_team_relink`, `old_row`, policy
   `kenya-police-caf-2026-12-15`).
3. **Utólépés:** `footballctl reverify` a 2 napra (2025-10-17, 2025-10-24).

### 4.3. Scriptek

- `scripts/archive/2026-12/corrections-2026-12-15-kenya-police-caf-relink.sql`
- `scripts/archive/2026-12/corrections-2026-12-15-kenya-police-caf-relink-rollback.sql`
- `scripts/archive/2026-12/run-2026-12-15-kenya-police-caf.sh` — dry-run / `--apply` /
  `--reverify`

Dry-run eredménye: a 2 meccs oldala Kenya Police, audit `match_team_relink`
2; a merge preview dry-run; ROLLBACK.

---

## 5. Dry-run összegzés (2026-12-15, adatírás nélkül)

| Fájl | Exit | Eredmény |
|---|---:|---|
| `corrections-2026-12-15-primera-nacional-2016-season.sql` | 0 | 1 új szezon, 11 meccs átemelve, 0 maradt; audit 1 + 11 |
| `…-primera-nacional-2016-season-rollback.sql` | 0 | nincs visszaállítandó (még nincs apply) |
| `corrections-2026-12-15-al-najma-duplicate-archive.sql` | 0 | 2 duplikátum archiválva/törölve, 2 túlélő 2 ref + 10 provenance |
| `…-al-najma-duplicate-archive-rollback.sql` | 0 | nincs visszaállítandó |
| `corrections-2026-12-15-al-shorta-sy-entity-country.sql` | 0 | entitás ország NULL → SY; audit 1 |
| `…-al-shorta-sy-entity-country-rollback.sql` | 0 | nincs visszaállítandó |
| `corrections-2026-12-15-kenya-police-caf-relink.sql` | 0 | 2 meccs oldala Kenya Police; audit 2 |
| `…-kenya-police-caf-relink-rollback.sql` | 0 | nincs visszaállítandó |
| `run-2026-12-15-al-najma-hold.sh` | 0 | merge preview + SQL dry-run + 2 reverify nap kiírva |
| `run-2026-12-15-kenya-police-caf.sh` | 0 | merge preview + SQL dry-run + 2 reverify nap kiírva |

Adat a dry-runok után változatlan: 0 audit a 4 policy-ra, a 2016 szezon nem
jött létre.

## 6. Kockázatok és megjegyzések

- **Al Najma:** a duplikátum-sorok jelenleg `verified_publish`, a túlélők
  `provisional_publish` állapotúak; az archiválás + reverify után a túlélő
  állapota a provenance-tól függ (lehet provisional vagy verified). A
  megjelenés szempontjából ez a helyes sor.
- **Al Akhdoud → Al Okhdood:** a merge 13 meccset és 209 játékos-spellt mozgat;
  a `--via-alias` reviewed aliast rögzít a túlélőn. A 2 különböző írásmódú
  csapatnév miatt ez nem néma automatikus merge.
- **Kenya Police:** a `Police FC` (0 meccs) merge csak a refet és az aliast
  viszi át; a 2 CAF-meccs oldalát külön script írja át.
- **Villa Dalmine:** a 2015 szezon 2016-01-31-ig tart, az új 2016 szezon
  2016-01-29-től indul (1 napos átfedés a két szezon között) — ez az adatban
  lévő határ; a forduló teljes (11 meccs).
- **WHERE:** a dry-runok csak olvasás + ROLLBACK; az apply és a reverify nem
  futott.

## 7. Következő döntési pont

1. Jóváhagyod-e mind a 4 lépést (Villa Dalmine 2016 szezon + 11 meccs,
   Al Najma 2 duplikátum + Al Akhdoud merge, Al Shorta SY entitás-ország,
   Kenya Police merge + 2 CAF-meccs)?
2. Ha igen: a két wrapper `--apply`-ja és a két SQL script `apply=true`
   futtatása következik; utána a reverify napok (2 + 2 nap) és az
   utóellenőrzés.
