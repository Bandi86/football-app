# Üzemeltetés oldal — állapot- és hibaaudit (2026-12-17)

Kiinduló mérés: futó `footballd` (PID 835, `127.0.0.1:49372`), futó
`FootballApp` (PID 406), `football_v2_dev` adatbázis. A mérések helyben,
olvasó hívásokkal készültek; az oldal képernyőképe és AX-fája az
„Üzemeltetés” fülön.

## 1. Mit tud most az Üzemeltetés oldal

- Fejléc kézi „Frissítés” gombbal.
- **Összefoglaló** sáv dátumválasztóval (mai nap + előző 6 nap) a
  `GET /v1/ops/summary?date=` végpontból: magyar főcím, előző napi darabszám,
  top akció gombok.
- **Négy kattintható számláló-kártya**: Függő jobok, Karantén, Függő review,
  Hiányjelek. Kattintásra a hiánylista szűrőjét állítja.
- **Hiányjelek** lista: kód-, súlyosság- és „Csak megoldatlan” szűrő,
  „Továbbiak betöltése” lapozás (500 sor/kérés), soronként megoldás pipával,
  sorra kattintva sheetben 50 eseményes **idővonal** (csak `match` tárgyra).
- **Integritás** kártya: verdikt (OK/FAIL) + 5 kiválasztott számláló.
- **Források** lista: mód-pill, engedélyezett pötty, ma próbálkozások /
  napi budget sáv, breaker-chip.
- **Audit** szekció: tárgy-típus szűrő (match/team/competition/day) és
  legutóbbi 50 bejegyzés.
- 30 másodpercenként automatikus újratöltés (mind a négy erőforrás, sorban).

## 2. Mért állapot (2026-12-17 ~09:00)

| Erőforrás | Válaszidő | Megjegyzés |
|---|---:|---|
| `GET /v1/ops/status` | 38–105 ms | 1 220 bájt, gyors |
| `GET /v1/ops/summary` | 18–37 ms | 143 bájt |
| `GET /v1/ops/audit?limit=50` | 25–27 ms | 20 KB |
| `GET /v1/issues?limit=500` | 161 ms | 175 KB |

- Nyitott hiányjelek: **4 849** (összes sor 4 918): `missing_logo` info 2 706,
  `missing_odds` warning 1 859, `open_past` warning 284, nyitott
  `source_conflict` 0 (4 zárt/ megoldott sor).
- A hiányjelek utolsó észlelése `2026-12-12 10:07` — **5 napja nincs friss
  detektálás**, a lista elavult.
- Verdikt: **FAIL**, mert a cache szerint
  `unresolved_duplicate_fixture_groups = 1`, de közvetlen SQL-lel most **0**
  (a cache `computed_at` 08:40:38, a javító merge-ek 08:51–08:52-kor
  futottak).
- Pending jobok: 4, mind **jövőbeli ütemezett** `research`/`tipplap`
  refresh (13:00 és 19:00), nem hiba. Leased: 0.
- Karantén: 6 `ops.coverage_slot` `quarantined` sor, mind `tipplap`,
  2026-11-19…12-01 közötti, elavult.
- Pending review: 0; integritás szerint 3 (ifj. review-számláló eltér).
- Források ma: footballdata 22/60, openfoot 4/8, research 811/0 (nincs
  budget), tipplap 14/150; breaker mind zárva.
- Publish gate: 695 293 verified, 537 300 provisional, 2 516 withheld
  (mind `MATCH_RESULT_REQUIRED`); DB 25 GB, 1 235 659 meccs, 1 211 550
  eredmény, 4 074 041 odds-quote, 10,29 M validation_run sor.
- Napló: `~/Library/Logs/FootballAppV2/footballd.log` 93 MB.

## 3. Talált hibák és hiányosságok

### H1 — Ellentmondás az összefoglaló és a számlálók között (súlyos)

A banner azt írja: „Nincs nyitott hiányjel ezen a napon.” (mai nap, 0),
miközben a nagy kártya **4 918** hiányjelet mutat. A summary csak a
kiválasztott napi issue-kat számolja, a lista globális; a két scope
egy képernyőn, magyarázat nélkül keveredik. A dátumválasztó csak 7 napot
kínál.

### H2 — Default listában megoldott jel az első sor

A `IssuesQueryDTO` alapértéke `openOnly = false`, a lista
`last_seen_at DESC` szerint rendez, ezért a legelső sor egy zárt
`source_conflict` „MEGOLDVA” jel — miközben „Csak megoldatlan” van a
szűrőn. A globális nyitott lista 4 918 sorból áll.

### H3 — Rossz kártya→szűrő megfeleltetés

- „Függő jobok 4” → `stale_status` issue szűrő (a pending jobokhoz semmi
  közük).
- „Karantén 6” → `source_conflict` issue szűrő (a karantén
  `coverage_slot`, nem issue).
- „Függő review 0” → `identity_review` issue szűrő (az identity review
  külön tábla).

A 4 normál ütemezett job borostyán színnel „riaszt”, pedig nincs baj.

### H4 — Az integritás, források és audit a lista alá került

A nézet sorrendje: összefoglaló → kártyák → hiányjelek (500 soros lap) →
integritás → források → audit. A FAIL verdikt, a forrás-egészség és az
audit a gyakorlatban több képernyőnyi görgetés alatt van; a
`GeometryReader`-es teljes szélességű lista miatt nehezen is található.

### H5 — A FAIL verdikt elavult és nem magyarázott

`report_fast_cached` 1 órás TTL-lel adja vissza a régi riportot, a
válaszban nincs `computed_at`/`stale` mező. A merge-ek után is FAIL-t
mutat, és a felhasználó nem látja, melyik ellenőrzés bukott el.

### H6 — A hiányjel-sorok nem emberiek

A sor „Meccs: 01A24B8B” formájú UUID-töredéket mutat csapatnév, verseny,
kezdés és státusz nélkül; ugyanaz a meccs 2–4 sorban is szerepel
(`missing_logo` + `missing_odds` + `open_past`). Nincs csoportosítás,
keresés, rendezés; a szűrő 9 kódot kínál, de csak 4 fordul elő.

### H7 — Az integritás-kártya hiányos

Az API 11 mezőt ad, a UI 5-öt mutat. Hiányzik:
`stale_scheduled_without_result` (213), `missing_finished_result`,
`same_pair_same_instant/day`, `active_refs_to_merged`,
`active_match_refs_without_match`, `pending_reviews`, `open_breakers`.
A 2 540 `withheld` állandó narancs színe téves riasztás (történelmi
eredményhiány, nem hiba).

### H8 — A forráslista szűkös

Csak „ma próbálkozás / budget”, mód és breaker látszik. Nincs utolsó
siker, utolsó hiba, késleltetés, coverage-állapot, következő futás, és a
`daily_budget = 0` forrásnál (research) a sáv üres, „811/0 ma” felirat
zavaró. A ledgerben sok `quota_blocked` valójában min-delay várakozás
(ugyanaz a kérés később sikeres), ezt a UI nem is mutatja.

### H9 — Nincs frissítés-visszajelzés és nehéz a pollozás

Nincs „Frissítve: …” időpont, nincs kézi frissítés visszajelzése, a
30 másodperces ciklus minden alkalommal a 175 KB-os, 500 soros issue
listát is letölti, és a négy erőforrást sorban kérdezi le.

### H10 — Művelet csak egy van, védtelen

Egy kattintásra megoldottnak jelöl bármilyen súlyosságú jelet (akár
`hard` `source_conflict`-ot), megerősítés és indoklás nélkül. Más
művelet (retry, karantén feloldás, reverify) nincs, és a jóváhagyott
2026-11-27-i spec szerint addig nem is jelenhet meg, amíg nincs
auditált backend végpont.

### H11 — Az audit csak 50 sor és tárgy-típusra szűrhető

Az `detail` JSON (pl. indoklás) nem jelenik meg, nincs actor/action/idő
szűrő, nincs lapozás, a tárgy csak UUID-töredékként látszik.

### H12 — Hiányzó alap üzemeltetési kép

Nincs a képen: daemon uptime/állapot, következő ütemezett futások
időpontjai, DB-méret és sor-számok, publikálási kapu megoszlás, modell-
frissesség, napló utolsó hibái, a hiányjel-detektor utolsó futása.

## 4. Amit a jóváhagyott 2026-11-27-i spec már előír

A `docs/superpowers/specs/2026-11-27-uzemeltetes-triage-console-design.md`
jóváhagyott iránya (triage-first Operations Console) rögzíti az
információs építményt, az `OpsStatusSnapshot` / `OpsIssuePage` /
`OpsIntegritySnapshot` / `OpsWorkItem` adatmodelleket, a cursor-alapú
API-szerződést, a kliens-nézetbontást és az O0–O9 szeleteket. Ennek
backend-invariantjai közül több még nincs meg (cursor, facets,
`/v1/ops/integrity`, `/v1/ops/sources`, `/v1/ops/work-items`,
tranzakcionális resolve-audit), ezért a jelen terv a specifikáció
**első, UI-központú megvalósítási hulláma**, a szükséges backend
előfeltételekkel együtt.

## 5. Következtetés

Az oldal adatban gazdag, de a felhasználó az első tíz másodpercben nem
kap választ arra, hogy „mi a baj, miért, és mi a következő lépés”. A
javítás három rétegű: (1) a verdikt és a frissesség őszinte és
magyarázott legyen, (2) a scope-ok ne keveredjenek és a hosszú lista ne
tolja el a lényeget, (3) a sorok emberi nevet és csoportosítást kapjanak,
a források és a rendszer-egészség külön, érthető panelt.
