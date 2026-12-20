# Automatizálás gyökér-okok — megvalósítási terv

**Dátum:** 2026-12-20
**Állapot:** első szelet elkezdve (research kontextus + verseny-alias); a többi
szelet nyitott.
**Kapcsolódó napi checkpoint:**
[docs/checkpoints/2026-12-20/data-check.md](../../checkpoints/2026-12-20/data-check.md)

## 1. Cél

A napi 1–2 órás tömeges kézi javítás kiváltása: a 2026-12-18..20-i mérésekből
ismert hibaosztályok (rossz nem/korosztály kontextus, duplikált csapat- és
verseny-entitások, date_only/exact duplikátumok, lejárt eredmény nélküli
`scheduled` sorok, tabella-hibák) ne tudjanak rendszeresen visszatérni.
Minden szeletnek mérhető, auditált eredménye és regressziós tesztje van.

## 2. Mért kiinduló állapot (2026-12-18..20)

- **12-20-i audit:** 10 dupla szereplés + 2 ország nélküli csapat; ebből
  3 Copa de la Reina férfi kontextusú sor, 1 Tenerife B tartalék-bekötés,
  2 verseny-duplikátum (Confederation Cup / CAF Confederation Cup),
  11 duplikált csapat-entitás (Heerenveen W, Lokeren, St. Omer, St. Gilloise,
  Sfaxien, U. Cluj, Nestos, Ratchaburi, Borneo, Celta W, Dux Logroño).
- **12-19-i stale:** 33 lejárt, eredmény nélküli `scheduled` sor (24
  result-fill, 3 zero-zero, 3 postponed, 11 kickoff-javítás, 2 hold).
- **Történelmi Copa de la Reina:** a 12-18/19-i és korábbi fordulós sorok egy
  része szintén férfi kontextussal van feloldva (külön történelmi szelet).
- **Szaúdi First Division League:** 12-21-i placeholder-ütközések (Al Jeel,
  Al Tai, Al-Ula FC) a tágabb auditban.

## 3. Gyökér-okok és szeletek

### 3.1 Forrás-kontextus levezetése (R1) — RÉSZBen KÉSZ

**Gyökér-ok:** a `research` adapter csak a versenynév szövegéből és a
csapatnév jelölőiből következtetett nemre/korosztályra/ágra:
- a napi JSON `competition.reference.list_type` mezőjét eldobta → a
  Copa de la Reina (női kupa, névben nincs női jelölő) csapatai férfiként
  oldódtak fel;
- a `team_payload_matches_context` csak a versenynévből számolt, így a
  normalizált csoportosítás sem látta a forrás ág-jelzését.

**Javítás (2026-12-20):**
- `research.rs`: `CompetitionReference.list_type` beolvasása;
  `team_context_with_reference` (women/youth) + `copa de la reina` marker;
  a `list_type` / `competition_list_type` továbbadása a payloadokban;
- `normalized.rs`: `team_payload_matches_context` a payload
  `competition_list_type` mezőjét használja;
- tesztek: 105 ingest lib teszt zöld; a javított `footballd` bináris
  tartalmazza a markert (10:52-es build).

**Nyitott (R1b):** a tartalékcsapatok (`B`/`II`/`2`) kezelése. A katalógusban
550 ilyen nevű csapat `branch=senior`, csak 7 `reserve`; ezért a név-alapú
automatikus reserve-felismerés széles katalógus-migráció nélkül nem
biztonságos. A Tenerife B eset alias-átmozgatással auditáltan javítva; a
következő lépés a `branch` szemantika egységesítése külön szeletben.

### 3.2 Verseny-normalizálás (R2) — RÉSZBen KÉSZ

**Gyökér-ok:** ugyanaz a sorozat forrásonként eltérő néven jött (LiveScore
„Confederation Cup”, ESPN „CAF Confederation Cup”), ezért két verseny-entitás
és két meccssor keletkezett; a fixture-dedupe verseny-ID szerint kulcsol,
így a duplikátumot nem látta.

**Javítás (2026-12-20):** `COMPETITION_ALIASES`: `("INT", "confederation
cup", "CAF Confederation Cup", "INT")` + teszt; a meglévő duplikátum
verseny-merge (`--force`) és a meccs `dedupe pair` megtörtént.

**Nyitott:** a többi ismert verseny-névváltozat (merge-ek `note`-jaiból és
`identity.source_entity_ref`-ből) rendszeres átvizsgálása; szükség esetén
további aliasok + teszt.

### 3.3 Duplikált csapat-entitások és rossz source-refek (R3) — NYITOTT

**Gyökér-ok:** a linker új entitást hoz létre, ha a forrás névváltozata nem
egyezik a kanonikus névvel és nincs reviewed alias / aktív source-ref; a
rossz `fixture_seed`/`espn:` refek rossz ágra mutatnak. A javítás ma kézi
`merge-team --via-alias` + SQL volt (11 csapat).

**Következő szelet:** (a) a merge-ek után keletkező aliasok hatásának mérése
2-3 napi ingest után; (b) ismétlődő névváltozatok automatikus, bizonyíték-alapú
alias/crosswalk javaslatba tétele (nem automatikus entitás-merge, AGENTS §6);
(c) a research `fixture_seed` refek ágellenőrzése és a rossz refek auditált
átkötése.

### 3.4 Lejárt, eredmény nélküli meccsek és automatikus eredménypótlás (R4) — NYITOTT

**Gyökér-ok:** a worker nem tudja minden forrásból önállóan lezárni a lejárt
sorokat; ahol a forrás eredménye hiányzik vagy a státusz elavult, kézi
`result-fill` / `postponed` / kickoff-egyeztetés / S317 hold kell (12-19: 33 sor).
Az automatikus LiveScore eredménypótlás 2026-12-20 08:12-kor 157
`manual_match_edit` eseményt írt (köztük a 24 pótlást), tehát a csővezeték egy
része már működik, de nem fedi le az összes forrást/versenyt.

**Következő szelet:** napi riport a stale sorok forrás-eredmény lefedettségéről
(melyik forrásban volt/null volt az eredmény), a hiányzó források bevonása az
automatikus pótlásba, és fail-closed szabály a lejárt eredmény nélküli sorokra
(postponed/hold javaslat, nem csendes scheduled).

### 3.5 Tabella/forduló-számítás (R5) — más szeletben javítva

**Gyökér-ok:** a tabella csak `round_label`-lel jelölt meccseket számolt, és
duplikált klubentitásokra épült; a párhuzamos szelet (`e01d3fd`, `912f366`)
javította a számítást és a klubokat, valamint a tárolt teszteket. A jelen
terv nem módosítja ezeket a fájlokat; a regressziós tesztek a storage
tesztkészletben vannak.

### 3.6 Napi regressziós kapu (R6) — NYITOTT

**Gyökér-ok:** a napi rutin csak az aktuális állapotot méri; ha egy hibaosztály
visszatér, csak a kézi triage jelzi.

**Következő szelet:** a napi `daily-check.sh`/audit kimenetére épülő
összehasonlítás (előző naphoz képest új dupla szereplés, ország nélküli
csapat, férfi kontextusú női kupa-sor, verseny-duplikátum), hogy a visszatérő
minták azonnal látszódjanak.

## 4. Verifikáció

- Minden kódszelet: `cargo fmt --all --check`, `cargo clippy --workspace
  --all-targets -- -D warnings`, célzott tesztek, majd
  `./scripts/check-foundation.sh` és `cargo test --workspace -- --test-threads=1`.
- Minden adatjavítás: auditált SQL + rollback, dry-run → apply, utána
  `reverify`, `integrity`, `audit`, `dedupe` dry-run, `daily-check.sh`.
- A javított daemon bináris deploya után a következő research refresh
  (slot-02, 13:00) után ellenőrizni kell, hogy nem keletkezett-e új férfi
  kontextusú Copa-sor vagy duplikált verseny.
