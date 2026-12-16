# 2026-12-11 — F1 relink: incidens és nyitott döntés

**Státusz: MEGOLDVA (2026-12-11) — A opció, 58 ref javítva, auditálva.**
A döntés és a végrehajtás: `docs/superpowers/plans/2026-12-11-f1-relink-fix.md`.

## 1. Mi történt

1. Az F1 első futása a terv szabályával ment (régi entitás neve + U-kor): 117 ref.
2. Az ellenőrzés 50 refnél eltérést mutatott a jóváhagyott review-névhez képest.
   Ezt tévesen úgy értelmeztem, hogy a review-név a forrás saját neve, ezért a
   futást visszaállítottam, és név-alapú szabállyal újrafuttattam (126 ref).
3. Az újrafuttatás „idempotencia” lépése a batch **összes** audit sorát törölte,
   köztük a helyes, előző állapotot rögzítő sorokat is. A törlés nem volt
   hatókörhöz kötve: `DELETE ... WHERE batch = ...` futott a szabály-szűrő
   nélkül.
4. Utólagos webes ellenőrzés szerint a review-név az **ellenfél**, nem a saját
   csapat: a `buJd1Au7` soccerway-oldal `Palestine U17`, a hozzá tartozó
   review-sor mégis „India U17”. Ezért a terv szabálya (régi entitás országa +
   marker) volt a helyes, a név-alapú átírás téves.

Bizonyíték:
`https://sg.soccerway.com/match/palestine-buJd1Au7/singapore-YfmvvvwA`
(`2DTCnZUk` = India U17, `buJd1Au7` = Palestine U17).

## 2. Jelenlegi állapot (2026-12-11)

| Mutató | Érték |
|---|---|
| F1 batchben átírt ref | 126 (xmin 48971630) |
| U-markeres ref senior célon | 0 |
| Aktív ref merge-ölt entitásra | 0 |
| F1 `identity_ref_relink` audit sor | **0 (törölve)** |
| `identity_ref_relink_rollback` sor | 240 (csak darabszám, id nélkül) |
| Pontosan visszanyert régi cél | 23 ref (heap dead tuple) |
| Nem visszanyert régi cél | 103 ref |

A 126 ref jelenleg a **review-név országának** youth entitására mutat. Ez a
nem keresztezett refeknél helyes, a keresztezetteknél (~50) az ellenfél
csapatára mutat.

## 3. Mi veszett el

A batch 126 audit sora (`old_entity_id`, `new_entity_id`, `source_entity_id`).
A sorok a `ops.audit_event` heapjéből csak 5 példányban maradtak meg; a
`source_entity_ref` dead tuple-jeiből 23 ref régi célja nyerhető vissza.
A visszaállítási lista ezért **nem teljes**.

## 4. Helyes szabály (a terv szerint)

Cél = a **jelenlegi cél országának** `<Ország> U<kor>` youth entitása; a
marker a review-névből jön. A ref országa volt a helyes, csak a korosztály
hiányzott.

## 5. Lehetséges folytatás (döntés kell)

- **A) Forrás-oldali egyeztetés:** a 126 `source_entity_id` soccerway
  csapatoldalának azonosítása (a kód alapján), majd a saját csapat youth
  entitására relink. Ez adja a pontosan helyes állapotot; 126 ellenőrzés.
- **B) Visszaállítás a senior célra:** a 23 ismert refnél pontos, a többinél
  a „saját ország senior csapata” visszaállítás (a jelenlegi név országa
  alapján). Ez a pre-F1 osztályt állítja vissza (ország jó, korosztály hibás),
  de a keresztezetteknél az ország is téves marad.
- **C) Marad a jelenlegi állapot**, amíg A nem fut le; a hibás refek listája
  ekkor nem állítható elő a batch auditból.

## 6. Megelőzés

- Az idempotencia-törlés csak a saját, hibás szabályú sorokra szűkítve fut
  (`detail->>'rule' <> 'approved_review_name'`), és a revert csak a régi
  szabályú sorokat állítja vissza.
- Új batch csak akkor törölhet auditot, ha a törlés előtt a visszaállítási
  lista külön fájlba kimentésre került.

## 7. Dry-run újrafuttatás (2026-12-11, csak olvasás)

Script: `scripts/archive/2026-12/corrections-2026-12-11-f1-relink-dryrun.sql`.

| Mérés | Érték |
|---|---|
| F1 hatókör a terv szabálya szerint (U-markeres ref, senior cél) | **0** |
| U-markeres aktív team-ref összesen | 2 463 (mind youth célon) |
| F1 apply ma hány sort írna | **0 ref / 0 entitás** (no-op) |
| A 2026-12-11-i batchben átírt ref (xmin 48971630) | 126 (mind youth célon) |
| Audit ehhez a batchhez | `identity_ref_relink` 0, `..._rollback` 240 |
| A 126 ref forrás-oldala egy approved névvel | 126 |
| A 126 ref és a review-név/orország egyezése | 124 egyezik, 2 ország-eltérés, 0 név-eltérés |
| Aktív ref merge-ölt entitásra | 0 |

Következtetés: az F1 hatóköre elfogyott — a terv szerinti apply **nem ír semmit**,
ezért ismételt futtatása nem javítja a keresztezett refeket. A hiba csak a
forrás csapatoldalának ellenőrzésével azonosítható (5. pont A opció).



## 8. Döntés és végrehajtás (2026-12-11)

Felhasználói döntés: **A opció** — forrás-oldali egyeztetés, majd pontos relink.

| Lépés | Eredmény |
|---|---|
| Forrás-nevek feloldása (soccerway URL) | 126 ref → 165 kód, 0 hiba |
| Helyes ref (forrás neve = mostani cél) | 67 |
| Keresztezett ref | 59 |
| Javítva (`f1-relink-fix-2026-12-11`) | **58** |
| Kézi döntés | 1: `Saudi Arabia U23` ref `YPYOUEU6`, forrás neve `kuwait`, két `Kuwait U23` entitás (KW és XX) |
| Audit sor | 58 (`identity_ref_relink`, batch `f1-relink-fix-2026-12-11`) |
| Javítás után keresztezett ref | 1 (a kézi eset) |
| Aktív ref merge-ölt entitásra | 0 |

A javítás visszaállítható: az audit `old_entity_id` mezője megvan, a script
visszaállítás-blokkja idempotens.
