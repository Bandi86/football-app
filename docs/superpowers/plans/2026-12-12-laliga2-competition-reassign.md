# LaLiga 2 [ES] alatti uruguayi meccs — verseny-hozzárendelés és a 2026-10-04-i dupe (2026-12-12)

**Státusz: TERV — nincs jelölt, adat nem változott.**

## 1. A kiindulás korrekciója

A kérés szerint „a relink után az az 1 meccs még a LaLiga 2 [ES] versenyben
van”. A relink **nem futott le**: a 2026-12-12-i S318 szeletben a sor
duplikátumnak bizonyult (van párja a `Primera Nacional` [AR] versenyben, azonos
kickoff, csapatpár és 0-2 eredmény), ezért dedupe történt.

Mérés most:

```sql
SELECT count(*) FROM core.match m
  JOIN core.competition c ON c.id = m.competition_id
 WHERE c.name = 'LaLiga 2'
   AND (h.entity_id IN (… 3 külföldi entitás …) OR a.entity_id IN (…));
-- eredmény: 0
```

Nincs LaLiga 2-es sor, amit át kellene tenni a Segunda Divisiónba.

## 2. Mi van még a LaLiga 2-ben külföldi csapattal

| Csoport | Darab | Állapot | Pár a Primera B-ben |
|---|---|---|---|
| Chilei (Linares Deportivo, CL) | **12** | mind `finished` (a 12-11-i snapshotban `canceled` volt) | 12/12 ugyanazon a napon |

Mind a 12 sornak van párja a `Primera B` [CL] versenyben, azonos csapatpárral
és nappal. Ezekre a helyes lépés **dedupe**, nem verseny-hozzárendelés:
`docs/superpowers/plans/2026-12-12-laliga2-cl-ar-dedupe.md` (a 12 chilei pár
még nem futott le).

A 2007–2021 közötti LaLiga 2 soroknál a `XX` országú csapat a hiba
(pl. `Real Sociedad` `XX`), nem a verseny — ez csapat-ország javítás, más szelet.

## 3. A verseny-hozzárendelés szabálya

Átírás csak akkor helyes, ha a sor a célversenyben **nem létezik**:

- jelölt: `LaLiga 2` sor, mindkét csapat országa `UY`;
- kizárás: van pár a `Segunda División` (UY) versenyben ugyanazzal a
  csapatpárral → az dedupe, nem átírás;
- cél: a `Segunda División` nevű, UY országú verseny, a sor saját szezonjában;
- ha a cél verseny vagy szezon nincs meg: a sor kimarad, nincs találgatás.

## 4. Script

`scripts/archive/2026-12/corrections-2026-12-12-laliga2-competition-reassign.sql`

- Szabály-alapú jelöltkeresés (nem beégetett lista), célverseny ellenőrzéssel.
- Alapból dry-run; íráshoz `-v apply=true`.
- Audit: `ops.audit_event`, `action = match_competition_reassign`,
  `batch = laliga2-competition-reassign-2026-12-12`, benne
  `old_competition_id`, `new_competition_id`, `old_row` (teljes előtte-kép).
- Idempotens: csak azt írja, amelyik most is a LaLiga 2-ben van.
- Visszaállítás: kommentelt blokk az audit `old_competition_id` mezőjéből,
  saját `match_competition_reassign_rollback` audittal.

Dry-run (futtatva):

| Mérés | Érték |
|---|---|
| jelöltek | **0** |
| cél verseny+szezon sor | 6 |
| cél nélküli jelölt | 0 |
| már a célon | 0 |

Szimulált apply (a script végén ROLLBACK): 0 UPDATE, 0 audit, a DB változatlan.

## 5. A 2026-10-04-i Colón–Oriental ügy

Két élő sor ugyanarra a párosításra a `Segunda División` [UY] versenyben:

| Sor | Kickoff | Precízió | Forduló | Létrehozva | Provenance | Forrás szerinti kickoff |
|---|---|---|---|---|---|---|
| `01a1e9e9-2de6-765d-9cd9-93a27b5a4627` | 14:00 (+02) | `date_only` | – | 2026-11-17 | 20 | `v1-import`: `2026-10-04T12:00:00Z` |
| `01a20de6-a870-777c-bdcc-141ddb526070` | 15:00 (+02) | `exact` | 21 | 2026-11-24 | 5 | `research`: `2026-10-04T13:00:00Z` |

Mindkettő `finished`, mindkettő **0-0**. A két forrás pontosan 1 órával tér el.
2026-10-04 Uruguayban a nyári időszámítás **kezdő napja** (UTC-3 → UTC-2), ezért
az 1 óra eltérés származhat időzóna-kezelésből is, nem csak rossz adatból.

Fontos: az első sor a mai dedupe **survivora** volt (a 2026-10-04-i
Colón–Oriental Lisboa LaLiga 2-es sor ebbe olvadt), ezért 20 provenance sora van.

### Döntési pont

A tényleges kezdés forrás-oldali ellenőrzése kell (AUF / soccerway, 21. forduló)
— enélkül nem lehet eldönteni, melyik óra a helyes.

- **A opció:** a `15:00 exact` + 21. fordulós sor marad (több jel a valódi
  fixture-re), a `14:00 date_only` sor olvad bele (`dedupe pair`).
- **B opció:** a `14:00` sor marad (több provenance, ez volt a mai survivor),
  a `15:00` olvad bele; ilyenkor a forduló-jelölés és a pontos idő elveszik,
  hacsak nem írjuk át kézzel.

Ajánlás: **A opció**, de csak a forrás-oldali ellenőrzés után. A `dedupe pair`
nem mozgat provenance-t, ezért az A opciónál a 20 soros bizonyítékbázis a
törölt sorral együtt az archívumba kerül — ezt a döntés előtt tudni kell.

## 6. Ellenőrzések bármely apply után

```sql
-- 1) maradt-e LaLiga 2 sor UY csapatpárral
--    (a script 2. szakasza; várt: 0)
-- 2) a 10-04-i dupe megszűnt: két sor helyett egy
SELECT count(*) FROM core.match m
  JOIN core.competition c ON c.id = m.competition_id
 WHERE c.name = 'Segunda División'
   AND m.kickoff_at::date = '2026-10-04'
   AND m.status = 'finished';            -- Colón–Oriental: várt 1
-- 3) audit
SELECT count(*) FROM ops.audit_event
 WHERE detail->>'batch' = 'laliga2-competition-reassign-2026-12-12';
```

Emellett: `footballctl integrity --from 2026-12-12 --to 2026-12-12` → aktív
match-ref meccs nélkül 0, duplikált kickoff-csoport 0.

## 7. Nem ellenőrzött

- A 12 chilei LaLiga 2 sor dedupe-ja nem futott le.
- A 10-04-i meccs valódi kezdési ideje forrásból nem igazolt (csak a két
  forrás-observation ellentéte mért).
- A `dedupe pair` provenance-viselkedése nem mért (a 41 mai törlésnél nem
  vizsgáltam, hogy a survivor provenance-száma nőtt-e).
