# 2026-12-15 — `canceled` meccsek eredménnyel: minta és javaslat

Állapot: **elemzés (read-only) + javaslat, adat nem változott.**
Mérés: `football_v2_dev`, 2026-12-15.

## 0. Szám-eltérés

A kérésben 658 szerepelt. A DB-ben a `status='canceled'` és
`core.match_result`-tal rendelkező meccsek száma **742**. A 658 semmilyen
vizsgált részhalmazra nem jött ki (ft 726, döntetlen 166, van forduló 7,
szezon 2026/27+2026 = 646, 2026/27+2026+2025/26 = 677). A továbbiak a 742-re
vonatkoznak. → a számot a felhasználóval tisztázni kell.

## 1. Minta (742 sor)

Minden sor közös jellemzője:

| jellemző | érték |
|---|---|
| `core.match.status` | `canceled` |
| `duplicate_placeholder` | `true` (742/742) |
| `core.match_result` | van (home_ft, away_ft kitöltve; `validity='valid'` 742/742; `decided_by`: ft 726, NULL 9, pens 7) |
| utolsó audit esemény | `duplicate_fixture_cancel`, policy `result-country-uuid-rule` (S229) — 742/742, 2026-12-07…12-13 |
| mikor | a vesztes sor 12-12/12-13 óta canceled+jellölt, az eredmény a 12-07 utáni S229 futásokból maradt |

**Forrás** (a `result` mező kiválasztott provenanciája): `v1-import` 734,
`research` 7, `soccerway` 1.

**Szezon:** 2026/27 421, 2026 225, 2025/26 31, 2017/18 30, 2021/22 21,
2016/17 13, 2020 1.

**Verseny (top):** 1. Division [NO] 106, Ekstraklasa [PL] 89, Division
Profesional [PY] 38, Europa League 36, Champions League 24, Serie C [IT] 24,
CONCACAF Nations League 22, Primera Federación [ES] 21, Scottish Cup 15,
Première Ligue (női) 14, Primera A [CO] 14, KNVB Beker 12, J.League Cup 11,
Federal A Relegation Zona A 11, Federal A Promotion Zona B 10.

**A finished pár (<=2 nap, azonos csapatpár):**

| eset | db |
|---|---|
| van finished pár, azonos FT | **739** (A-ág) |
| van finished pár, eltérő FT | 2 (B-ág) |
| nincs finished pár | 1 (B-ág) |

Verseny egyezik 270, eltér 471; szezon egyezik 251, eltér 490 (a páros
sokszor más verseny/szezon alatt van, pl. kupa vs. liga).

**B-ág (3 sor, kézi döntés):**
- `01a245d9-02cf-754c-81ee-862f72a99ee3` NTNUI – Byåsen, 1. Division [NO],
  2026-08-08, canceled 0-0 vs. finished 0-3;
- `01a245c1-14fc-70b4-b02a-845402ca4be1` UC Dublin – Longford Town,
  First Division [IE], 2020-10-31, canceled 2-3 vs. finished 1-1;
- `01a1e91a-9679-7758-a2cf-8ec361271480` Niger U23 – Equatorial Guinea U23,
  Africa Cup of Nations U23 – Qualification, 2026-11-17 (date_only), 3-0,
  nincs finished pár.

**Gyökér-ok:** `rust/crates/storage/src/repositories/duplicate_fix.rs::apply`
(S229) a vesztes sort csak `canceled` + `duplicate_placeholder=true`-ra
állítja, a `core.match_result` sorát nem törli. Ugyanez volt korábban a
2026-12-01/02/07-i pótlások tárgya (policy `S229-result-clear`, 24 sor).
A `RESULT_STATUS_INVARIANT` szabály (match_state.rs) a nem lezárt státuszú
meccshez rögzített eredményt blokkolónak jelöli. A `ops.validation_finding`
összesen 1464 ilyen blokkolót tartalmaz (ebből a canceled+eredmény osztály a 742).

## 2. Javasolt rendszerjavítás

1. **Gyökér-javítás (kód):** `duplicate_fix::apply` tranzakciójában, a
   `duplicate_fixture_cancel` UPDATE után (csak ha `rows_affected>0`) törölje
   a vesztes `core.match_result` sorát, és az `old_result` snapshot kerüljön az
   audit `detail`-jébe. Így a jövőbeli S229 futások nem hagynak hátra eredményt.
   Ugyanezt a mintát a `dedupe.rs` azon ágán is ellenőrizni kell, ahol
   `duplicate_placeholder=true`-t állít.
2. **Egyszeri, auditált takarítás:** `scripts/archive/2026-12/corrections-2026-12-15-canceled-result-clear.sql`
   (alapból dry-run, `-v apply=true` ír):
   - A-ág (739): `DELETE FROM core.match_result` + `ops.audit_event`
     (`duplicate_fixture_result_clear`, `old_result`), policy
     `duplicate-fixture-result-clear-2026-12-15`;
   - B-ág (3): nem ír, kiírja kézi döntésre;
   - idempotens: a célok a jelenlegi állapotból számolódnak, a második futás
     0 sort lát;
   - rollback: kommentelt blokk az audit `old_result`-jából
     (`ON CONFLICT (match_id) DO NOTHING`).
3. **Őr (ismétlődés ellen):** a `duplicate_fix` futtatása után (vagy a
   worker tick részeként) egy idempotens ellenőrzés: ha van `canceled` +
   `duplicate_placeholder` sor eredménnyel és azonos eredményű finished párral,
   azonnal jelezze (integrity-check) vagy törölje audit mellett.
4. **Utóellenőrzés:** az apply után `reverify` a 739 érintett dátumtartományra;
   a `RESULT_STATUS_INVARIANT` blokkolók számának 739-cel kell csökkennie
   (1464 → 725), és a `canceled + eredmény` mérés 742 → 3.

## 3. Ellenőrzés (dry-run, adatírás nélkül)

- A script dry-runja: 742 cél, A-ág 739, B-ág 3; a bontás egyezik a fentiekkel.
- Tranzakciós apply-teszt `ROLLBACK`-kel: 739 DELETE + 739 audit,
  utána 3 `canceled + eredmény`, majd a rollback után újra 742, audit 0.
