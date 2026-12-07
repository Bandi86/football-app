# 2026-12-02 — WWCQ duplikátum: reviewed merge javaslat

**Státusz: JÓVÁHAGYÁSRA VÁR — adatírás nem történt.** Ez a dokumentum a
reviewed merge javaslat; a végrehajtás külön felhasználói jóváhagyást igényel.
A mérések 2026-12-02-án, a 10:51-es openfoot ingest után készültek.

## 1. Jelenlegi mért állapot

- A két duplikált verseny (`WWCQ - UEFA`, `UEFA Qualification: Playoff`) **ma
  már nem létezik külön**: a 09:43:32-es és 09:52:14-es verseny-merge-ekkel
  beolvadtak a kanonikus `Women's World Cup Qualification UEFA Playoff`
  (`01a20db2-7453-75ec-9f1c-f4cc37ce8860`) alá. Archív nyom:
  `ops.entity_merge_archive` `01a235ec-5b72-…` és `01a235f4-5618-…`; a
  beolvadt entitások `core.entity.merged_into_id` lánca követhető, az
  aliasok (6, reviewed) mindkét régi nevet fedik.
- Kanonikus verseny: **40 meccs / 39 eredmény**, nincs kereszt-verseny
  duplikált pár (csapat-ID és név szerint sem), nincs azonos-pillanatú pár.
- **Ami megmaradt:** 21 meccs a kanonikus versenyben még `(W)` nélküli
  (férfi) csapat-entitást használ. Ebből **18 rendezhető** a létező `(W)`
  entitásra, **3 blokkolt** (nincs `Republic of Ireland (W)`).

## 2. Kanonikus döntés (már alkalmazva)

`Women's World Cup Qualification UEFA Playoff` — mert a 40 meccsből 39
lezárt, valódi `(W)` csapat-entitásokkal; a másik két verseny ugyanezeket a
fixture-öket tartotta férfi entitásokkal / eredmény nélkül; a név illeszkedik
a testvér-versenyekhez. A döntés részletes bizonyítéka:
`docs/superpowers/plans/2026-12-02-wwcq-duplikatum-merge.md`.

## 3. Reviewed merge javaslat

### R1 — 18 meccs átirányítása `(W)` entitásra (javasolt, jóváhagyandó)

Minden sor ugyanaz a fixture, csak a csapat-hivatkozás mutat férfi entitásra;
az eredmény és a kickoff változatlan. A férfi nevű oldalt a `név + " (W)"`
entitásra állítjuk; a már `(W)` nevű oldal változatlan.

| Meccs | Kickoff (CET) | Állapot / eredmény | Hazai csere | Vendég csere |
|---|---|---|---|---|
| `01a20dd7-1338-7652-874e-142e7e34fe93` | 2026-10-09 18:00 | finished 1:2 | Kosovo → Kosovo (W) | Austria → Austria (W) |
| `01a20dd7-1334-7391-8e84-016abd9c82e4` | 2026-10-09 18:00 | finished 0:1 | Albania (W) (változatlan) | Wales → Wales (W) |
| `01a20dd7-133e-7619-b4bd-589d00c54835` | 2026-10-09 18:00 | finished 3:3 | Turkiye → Turkiye (W) | Slovenia → Slovenia (W) |
| `01a20dd7-133b-7728-8f3d-f11a89519855` | 2026-10-09 18:00 | finished 1:3 | Slovakia → Slovakia (W) | Ukraine → Ukraine (W) |
| `01a20dd7-1342-7455-ab96-45b400fc46a9` | 2026-10-09 18:05 | finished 0:5 | Lithuania → Lithuania (W) | Sweden → Sweden (W) |
| `01a20dd7-1344-709c-b631-8905f90536b4` | 2026-10-09 18:15 | finished 0:2 | Belarus → Belarus (W) | Italy → Italy (W) |
| `01a20dd7-1347-70e9-9ac0-d8c82bd73273` | 2026-10-09 18:30 | finished 1:3 | Greece (W) (változatlan) | England → England (W) |
| `01a20dd7-134a-77e2-9330-b2c259696495` | 2026-10-09 18:45 | finished 0:4 | Croatia → Croatia (W) | Iceland → Iceland (W) |
| `01a20dd7-1350-7577-b4e8-d6e3d7f7e7a2` | 2026-10-09 19:00 | finished 0:2 | Romania → Romania (W) | Norway → Norway (W) |
| `01a20dd7-134d-76ed-94fa-c8b4a0a043ff` | 2026-10-09 19:00 | finished 0:2 | Czechia → Czechia (W) | Scotland → Scotland (W) |
| `01a20dd7-1353-72e9-b43f-03b1cdd1c7c1` | 2026-10-09 20:00 | finished 0:8 | Hungary → Hungary (W) | Netherlands → Netherlands (W) |
| `01a20dd7-1357-77f1-b6c5-005362ee51cf` | 2026-10-09 20:00 | finished 0:4 | Northern Ireland (W) (változatlan) | Portugal → Portugal (W) |
| `01a20dd7-135b-75c0-b31d-7563a0b9f119` | 2026-10-09 20:15 | finished 1:0 | Belgium → Belgium (W) | Poland → Poland (W) |
| `01a20db2-73d3-77e4-87bb-b43d69af6b9d` | 2026-10-13 20:15 | finished 3:1 | Portugal → Portugal (W) | Northern Ireland (W) (változatlan) |
| `01a20db2-73de-77f7-9192-dbe3c01ad39a` | 2026-10-13 20:15 | finished 3:0 | Wales → Wales (W) | Albania (W) (változatlan) |
| `01a20db2-73d8-76fa-8121-85588d2911bc` | 2026-10-13 20:15 | finished 3:2 | Scotland → Scotland (W) | Czechia → Czechia (W) |
| `01a20db2-73e5-72a0-a1aa-5ee04a4db709` | 2026-10-13 20:30 | finished 5:0 | England → England (W) | Greece (W) (változatlan) |
| `01a20db2-73f0-7406-b00b-fdf10759c731` | 2026-10-13 20:45 | finished 3:0 | Netherlands → Netherlands (W) | Hungary → Hungary (W) |

Végrehajtás: egyetlen `UPDATE core.match` + meccsenként egy
`ops.audit_event` (`action=wwcq_team_repoint`, régi/új entitás-ID-kkel),
`BEGIN … ROLLBACK` dry-runban már ellenőrizve: **18 sor**.

### R2 — 3 blokkolt sor (döntés kell, nem javaslok automatikus merge-et)

| Meccs | Kickoff (CET) | Állapot / eredmény | Hazai | Vendég | Ok |
|---|---|---|---|---|---|
| `01a20dd7-132e-7057-9367-fc2f5384e76b` | 2026-10-09 13:00 | finished 0:8 | Kazakhstan | Republic of Ireland | hiányzik a `Republic of Ireland (W)` |
| `01a20db2-73ec-71a0-bdd4-e49f6f961939` | 2026-10-13 20:30 | finished 4:0 | Republic of Ireland | Kazakhstan | hiányzik a `Republic of Ireland (W)` |
| `01a2305b-30b2-756a-9201-073a71196f18` | 2026-12-01 18:00 | scheduled - | Poland | Republic of Ireland | hiányzik a `Republic of Ireland (W)` |

A `Republic of Ireland (W)` entitás nem létezik. A 0 meccses `Ireland Women`
(`01a2304d-99cb-72e9-83c9-5504229253ca`) név alapján **nem azonosítható
egyértelműen** az Ír Köztársasággal (Írország vs. Észak-Írország), ezért
fuzzy merge tilos; két lehetőség közül kell választani:
(a) új `Republic of Ireland (W)` entitás létrehozása (forrás-Ref-fel), majd
a 3 sor átirányítása; (b) az `Ireland Women` entitás átnevezése/merge-elése
emberi megerősítéssel, utána ugyanez.

### R3 — 11 orphan `… Women` entitás (külön döntés, halasztva)

0 meccses, `gender=male`, 1 alias + 1 ref: England, Finland, Ireland, Italy,
Netherlands, Norway, Poland, Sweden, Switzerland, Ukraine, Wales
(`01a2304d-9dc6-…` … `01a2304d-9b27-…`). Tisztításuk (merge a `(W)`
entitásba vagy archiválás) nem része az R1-nek.

## 4. Jóváhagyási kapu

- Az R1 **nem fut le** jóváhagyás nélkül; a javaslat reviewed, a döntés a
  felhasználóé. Jóváhagyás után: R1 futtatása, majd a 3 duplikátum-lekérdezés
  (0 pár / 0 név-alapú / 0 azonos-pillanatú) és a 40/39 meccsszám ellenőrzése.
- Az R2-höz külön döntés kell (a) vagy (b).
- A verseny-merge újrajátszása nem szükséges; ha a duplikátum visszatér, a
  `footballctl identity merge-competition` idempotens (dry-run „már merge-elve”).

## 5. Visszaállás

- R1: `ops.audit_event` `wwcq_team_repoint` detailjéből inverz `UPDATE`
  (a pontos SQL a tervdokumentumban).
- Verseny-merge: `ops.entity_merge_archive` payload (match_ids, aliases,
  seasons, competition) — kézi újrajátszás.
