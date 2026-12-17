# Üzemeltetés oldal újratervezése — megvalósítási terv

**Dátum:** 2026-12-17
**Kapcsolódó audit:** [docs/operations/2026-12-17-uzemeltetes-oldal-audit.md](../../operations/2026-12-17-uzemeltetes-oldal-audit.md)
**Jóváhagyott specifikáció:** [docs/superpowers/specs/2026-11-27-uzemeltetes-triage-console-design.md](../../superpowers/specs/2026-11-27-uzemeltetes-triage-console-design.md)
**Érintett kliens:** `apps/FootballApp/OperationsView.swift`, `OpsModel.swift`,
`apps/FootballAppCore/Sources/FootballAppCore/Ops*.swift`
**Érintett backend:** `rust/crates/api/src/routes/{ops,summary,audit,issues,issue_action}.rs`,
`rust/crates/storage/src/repositories/{integrity,worker,issue,audit}.rs`

## 1. Cél

Az Üzemeltetés oldal első kérdése legyen: **„mi a baj most, miért, mennyire
sürgős, és mi a következő lépés?”** — a jelenlegi „nyers listák egymás alatt”
helyett. A felhasználó belépés után 10 másodpercen belül lássa:

1. a rendszer **őszinte, időbélyeges verdiktjét** (OK / FAIL / DEGRADED /
   STALE) és **egy mondatos magyarázatát** (melyik ellenőrzés bukott el);
2. a **3 legfontosabb teendőt** emberi megfogalmazással;
3. a **források** és a **rendszer-egészség** állapotát;
4. a hiányjeleket **csoportosítva, emberi névvel**, ne 4 900 nyers sorral.

Az oldal maradjon **olvasó-first**: csak olyan akció jelenhet meg aktív
gombként, amely mögött létezik auditált, jogosultság-védett backend végpont
(a spec 7.3 és 16.3 szabálya).

## 2. Alapelvek (a specifikációból)

- **Globális és napi scope soha nem keveredik** — minden szám mellett ott a
  scope és az `as_of` idő.
- **Gyors állapotkép ≠ drága teljes ellenőrzés** — a landing cache-elt
  pillanatképet mutat, és jelzi, ha elavult.
- **Fail-closed** — DB-hiba nem lesz csendben `0` vagy `closed`; az
  elérhetetlen erőforrás `ismeretlen`/`elavult` állapotot kap, a többi panel
  működik tovább.
- **Emberi nyelv** — meccs helyett „Fleetwood Town – Everton · Carabao Cup ·
  dec. 17. 20:00”; kód mellett magyar cím és következő lépés.
- **Éjféli stadion design** — a meglévő `AppTheme` (OLED-fekete alap,
  borostyán hangsúly, scoreboard-tipográfia), súlyosság = szín + ikon + szöveg.
- **Nincs kitalált adat** — ismeretlen érték „—”, nem nulla.

## 3. Célkép: az új oldalszerkezet

A nézet egyetlen görgethető, szekciókra bontott felület marad (nem új
navigációs szint), a következő sorrendben:

```text
[ Fejléc: Üzemeltetés · utolsó frissítés · scope váltó (Globális | Mai nap) · Frissítés ]
[ Verdikt-hero: OK/FAIL/DEGRADED/STALE · magyarázat · as_of · elavult jelzés ]
[ 3 kiemelt teendő kártya (legsúlyosabb, emberi címmel és deep linkkel) ]
[ Számláló sáv: Jobok · Review · Karantén · Breaker · Withheld · Nyitott jel ]  ← scope-hoz igazítva
[ Kétoszlopos panelrács (széles ablak) / egymás alatt (keskeny) ]
   bal:  FORRÁSOK (táblázat-szerű kártyák, csak a figyelmet igénylők kiemelve)
         ADATMINŐSÉG (integritás-verdikt, hard hibák vs. adathiány szétválasztva)
   jobb: TEENDŐK / HIÁNYJELEK (csoportosított lista, keresés, szűrők, lapozás)
         RENDSZER-EGÉSZSÉG (daemon, következő futások, DB, kapu-megoszlás)
[ AUDIT ÉS IDŐVONAL (szűrhető, lapozható) ]
```

Szekciók helyett a **fül** is elfogadható a részletes listáknak
(`Teendők` / `Források` / `Adatminőség` / `Audit`), de a **verdikt + 3
teendő + számláló sáv mindig látható** marad a tetején. A döntés a B1
szeletben, képernyőkép alapján.

### 3.1 Verdikt-hero

- Nagy állapotjelző: **OK** (zöld) / **FAIL** (piros) / **DEGRADED**
  (borostyán) / **STALE** (szürke-borostyán).
- Egy mondat magyarul: pl. „1 feloldatlan cross-source duplikátum blokkolja
  a publikálást (2 meccs: X – Y, Z – W).” vagy „Minden ellenőrzés rendben; a
  legutóbbi integritás-ellenőrzés 12 perce futott.”
- `Frissítve: 09:03:12 · Integritás számolva: 08:40:38 (elavult, 1 órás
  cache)` — a verdikt mellett mindig látszik az adat kora; ha a cache
  elavult, a verdikt **STALE**, nem hamis FAIL/OK.
- Scope váltó: **Globális** | **Mai nap** — a választás minden alárendelt
  számlálóra és listára vonatkozik; napi scope-ban a globális számok nem
  jelennek meg.

### 3.2 Kiemelt teendők

Legfeljebb 3 kártya, determinisztikus prioritással (`hard` → `warning` →
`info`, azon belül blokkoló állapot → kor → név):

- meccs-duplikátum / `source_conflict` → „Meccs megnyitása” deep link;
- nyitott breaker / tartós forrás-hiba → forrás kártya;
- függő identity review → review lista (ha van rá végpont);
- visszatartott publikáció (withheld) csak akkor, ha az nem ismert
  adathiány-típus;
- elavult/quarantined coverage slot.

Minden kártya: ikon + súlyosság + emberi cím + 1 soros ok + művelet.

### 3.3 Számláló sáv

A mostani 4 kártya helyett 6, mindegyik **helyes** szűrőre/panelre visz, és
csak akkor színes, ha tényleg figyelmet kér:

| Kártya | Érték | Kattintás | Szín |
|---|---|---|---|
| Függő jobok | pending/leased; „következő: 13:00” | Jobok szűrő (nem `stale_status`!) | semleges, ha csak ütemezett |
| Review | pending review | Review szűrő | borostyán, ha > 0 |
| Karantén | quarantine slot | Karantén részletek | borostyán, ha > 0 |
| Breaker | nyitott breaker | Források szűrve | piros, ha > 0 |
| Withheld | withheld gate | Adatminőség, ok szerint csoportosítva | semleges (nem riasztás) |
| Nyitott jel | nyitott issue (severity bontással) | Teendők lista | borostyán/piros súlyosság szerint |

### 3.4 Források

Forrásonként egy sor/kártya:

- név, mód, engedélyezve (szín + szöveg + AX);
- **ma**: sikeres kérés / budget (budget nélkülinél „nincs napi keret”),
  ebből késleltetett (delay) külön, ne `quota_blocked` néven;
- **utolsó siker** relatív idővel („3 perce”), **utolsó hiba** üzenettel és
  korával;
- átlagos késleltetés és legutóbbi válaszméret;
- breaker: állapot, hibaszámláló, következő próba ideje;
- coverage: done / no_data / failed / blocked / quarantined darabszám,
  legutóbbi quarantined slot dátuma;
- következő ütemezett futás ideje.

Csak a problémás források kapnak kiemelt hátteret; az egészségesek
csendesek. Forrás-hiba esetén a kártya „ismeretlen” állapotot mutat, nem
„0/0”-t.

### 3.5 Adatminőség

- Verdikt + `computed_at` + explicit **„Újraszámítás”** (ha az O3 backend
  megvan; addig csak az utolsó pillanatkép és az elavultság jelzése).
- **Hard hibák** (blokkoló): duplikált kickoff/fixture csoportok,
  feloldatlan cross-source duplikátumok, árva provenance, aktív ref
  összevont entitásra, nem létező meccsre mutató ref — darabszám + érintett
  entitáslista (top N, emberi névvel).
- **Adathiány** (nem hiba): lejárt scheduled eredmény nélkül, lezárt
  eredmény nélkül, withheld gate ok szerinti bontásban (pl. 2 516 ×
  „Lezárt meccshez hiányzik az érvényes eredmény”).
- A 2 540 withheld ne legyen narancs „riasztás”; a hard hibák pirosak.

### 3.6 Teendők / Hiányjelek

- **Alapértelmezés: csak nyitott** (`openOnly = true`), a zártak külön
  kapcsolóval.
- **Csoportosítás** kódonként (és opcionálisan versenyenként), a csoport
  fejlécében darabszám, súlyosság és egy „megoldottnak jelölés”
  lehetőség csak ott, ahol biztonságos (nem `hard`).
- **Emberi sor**: meccs esetén hazai – vendég, verseny, kezdés, státusz,
  hiány típusa; csapat/verseny esetén a név; az UUID csak másodlagos
  (tooltip/másolat).
- Keresőmező (csapat, verseny, dátum), súlyosság- és kód-szűrő chipekkel,
  rendezés (legrégebbi / legutóbbi / súlyosság).
- Cursor-lapozás, alap 50 sor, maximum 200; a válasz ≤ 128 KB.
- Sorra kattintva **inspector** (sheet): részletek, érintett meccs
  megnyitása, idővonal; megoldás **megerősítéssel és indoklással**.

### 3.7 Rendszer-egészség

- Daemon: fut-e, uptime, port, utolsó worker tick ideje és eredménye.
- Következő ütemezett futások (forrás, esemény, időpont).
- Adatbázis: méret, fő táblák darabszáma, növekedés (ha elérhető).
- Publikálási kapu: verified / provisional / withheld megoszlás és a
  withheld okai.
- Modell: utolsó predikció/odds időpont, lefedettség (a meglévő
  `/v1/model/*` végpontokból).
- Napló: az utolsó N hiba sor (titok- és payload-szűréssel) — csak ha a
  backend biztonságos, fix végpontot ad rá; különben kihagyjuk.

### 3.8 Audit és idővonal

- Szűrés actor, action, tárgy-típus és időszak szerint; keresés.
- `detail` (pl. indoklás, érintett meccs) emberi formában.
- Cursor-lapozás; alap 50.
- Meccs-idővonal az issue inspectorban (meglévő), kiegészítve a
  `before → after` értékek olvasható formázásával.

## 4. Backend-változások (minimal, backward-compatible)

A meglévő végpontok nem törhetnek, amíg a régi kliens él (a spec 7.2).

1. **`GET /v1/ops/status` bővítése** (A1):
   - `as_of` (a válasz pillanata), `integrity.computed_at`,
     `integrity.stale`, `integrity.failed_checks: string[]` (melyik
     mutató > 0, gépi kulccsal + magyar cím);
   - `integrity` teljes mezőkészlete (a most hiányzó 6 is);
   - opcionális `scope=global|day&date=` — napi nézetben a napi
     számlálók (nyitott jel ma) és a globálisak külön mezőben;
   - cache-invalidálás merge/dedupe/issue-írás után (vagy rövid TTL +
     háttér-újraszámítás), hogy a verdikt ne ragadjon 1 órán át.
2. **`GET /v1/issues` bővítése** (A2):
   - cursor (`next_cursor`, `has_more`) az offset mellett;
   - `q`, `sort`, `competition_id`, `subject_kind` szűrők;
   - `facets`: kód/súlyosság/forrás szerinti darabszámok;
   - minden sor kapjon `subject_label`-t (meccs: hazai–vendég, verseny,
     kickoff, státusz; csapat/verseny: név) — SQL join, ne kliens-oldali
     N+1;
   - alapértelmezett `open_only=true` csak új kliens-paraméterrel
     (backward-compatible).
3. **`GET /v1/ops/sources`** (A3, a spec 7.2 szerint):
   - forrásonként utolsó siker/hiba, latency, bytes, budget (null = nincs),
     delay-számláló, breaker részletek, coverage-állapotok, következő futás;
   - a meglévő `ops/status.sources` marad, ezt a gazdagabbat a landing
     használhatja.
4. **`GET /v1/ops/integrity`** (A1):
   - a teljes, időbélyeges pillanatkép, `fresh`/cache állapot, valamint
     `POST /v1/ops/integrity/recompute` (ops token, auditált) —
     opcionális, csak ha az O3 szeletben jóváhagyjuk.
5. **`GET /v1/ops/audit` bővítése** (A4):
   - cursor, actor/action/idő szűrők, allowlistett `detail`;
   - a jelenlegi Read-tokenes meccstörténet maradhat, de az Ops-nézet az
     ops-végpontot használja.
6. **Resolve tranzakcionális audit + indoklás** (A5, a spec 8.3):
   - `POST /v1/issue/{id}/resolve` opcionális `reason`-nel, a változás és
     az audit egy tranzakcióban; a kliens indoklást kér a `hard` jeleknél.

Minden új SQL-hez `EXPLAIN (ANALYZE, BUFFERS)` és mért p95 a production
méretű adaton; a status kérés-útjában nem futhat teljes integritás-scan.

## 5. Kliens-architektúra

- A monolitikus `OperationsView.swift` (761 sor) felbontása a spec 9.1
  szerint:
  `OperationsView` (shell, scope), `OpsVerdictHero`, `OpsMetricStrip`,
  `OpsTodoCards`, `OpsIssuesPanel`, `OpsSourcesPanel`,
  `OpsQualityPanel`, `OpsSystemHealthPanel`, `OpsAuditPanel`,
  `OpsInspectorSheet`; közös sor-/badge-/szűrő-komponensek.
- `OpsModel` erőforrásonként külön állapotot tart (idle/loading/loaded/
  empty/error/stale + generációszámláló), az utolsó jó adatot hiba esetén
  is megtartja (`lastGood + isStale`).
- Pollozás: csak aktív, látható nézetben, forrásonkénti in-flight
  deduplikáció, tágabb alapköz (60 s), a lista és a status külön ütemben;
  kézi frissítés azonnali és visszajelzéssel.
- Scope-állapot egy helyen; váltáskor minden alárendelt erőforrás újra kér.
- Minden új vezérlő stabil `accessibilityIdentifier`-t és magyar AX-címkét
  kap; súlyosság szín + ikon + szöveg; Tab-sorrend determinisztikus.

## 6. Megvalósítási szeletek

Minden szelet önállóan zöld kapuval zárul (Rust: fmt/clippy/test; Swift:
Core + app unit; érintett macOS UI esetén célzott UI teszt és valódi
képernyő-ellenőrzés). A sorrend: előbb az őszinte adat, aztán az
elrendezés, végül a részletek.

### U1 — Gyors győzelmek és őszinte verdikt (backend + kliens)

- [x] A1: `/v1/ops/status` válasz `as_of`, `integrity.computed_at`,
      `stale`, `failed_checks`, teljes mezőkészlet; cache-invalidálás
      merge/dedupe után; a FAIL oka gépi és magyar kulccsal.
- [x] Kliens: verdikt-hero a magyarázattal és `Frissítve`/`számolva`
      idővel; **STALE** állapot, ha a cache elavult; a mostani 4 kártya
      helyes szűrőre visz (H1–H3, H5, H7 javítása).
- [x] Alapértelmezett `openOnly = true`, a megoldott sorok külön
      kapcsolóval (H2).
- [x] A szekciók sorrendje: verdikt → teendők → számlálók → panelrács;
      a hosszú issue-lista nem tolja az integritást/forrásokat/auditot a
      végtelen görgetés alá (H4) — először a lapozás (50 sor) és a
      szekció-váltó/fül.
- **Kapu:** Rust tesztek a status bővítésre és a cache-frissítésre; Core
  DTO/contract teszt; app unit teszt a STALE és a scope-szűrés logikára;
  célzott macOS UI teszt + képernyőkép.
- **Kockázat:** a cache-invalidálás helye (merge, dedupe, issue-írás)
  könnyen kimarad; ezért központi invalidáló függvény + teszt.

### U2 — Emberi hiánylista és források (backend + kliens)

- [x] A2: `/v1/issues` cursor, `q`, `sort`, `facets`, `subject_label`;
      az SQL join és a lapozás teszttel, a válasz ≤ 128 KB.
- [x] A3: `/v1/ops/sources` gazdag forrás-egészség; a landing ezt
      használja.
- [x] Kliens: Teendők panel csoportosítva kódonként, emberi sorokkal,
      kereséssel, chipekkel, lapozással, csoport-számlálókkal; Források
      panel utolsó siker/hiba, latency, kvóta (budget nélkül „nincs napi
      keret”), breaker és következő futás idővel (H6, H8).
- **Kapu:** storage/api integrációs teszt cursor-stabilitásra és
  facet-számokra; Core dekódolás; célzott UI teszt keresésre/szűrésre/
  load-more-ra; valódi macOS ellenőrzés hosszú listával.

### U3 — Inspector, műveletek és audit (backend + kliens)

- [x] A4: audit cursor + actor/action/idő szűrő + allowlistett `detail`.
- [x] A5: resolve megerősítéssel, indoklással, tranzakcionális audittal;
      a kliens csak a visszaigazolt eredmény után frissít.
- [x] Kliens: inspector sheet részletekkel, érintett meccs megnyitásával,
      idővonallal; Audit panel szűrhetően, emberi `detail`-lel (H10, H11).
- **Kapu:** tranzakciós/audit tesztek (hibánál semmi nem commitol);
  idempotencia; Core mutációs állapot teszt; célzott UI teszt
  megerősítésre és hibára.

### U4 — Rendszer-egészség és Adatminőség panel (backend + kliens)

- [x] A1 folytatás / A6: a rendszer-egészség adatok (daemon uptime és
      utolsó tick, következő futások, DB-méret és fő darabszámok, kapu-
      megoszlás, withheld okok) read-only aggregátumként.
- [x] Kliens: Adatminőség panel a hard hibák és az adathiány
      szétválasztásával, withheld-ok bontásával; Rendszer-egészség panel;
      „Újraszámítás” csak ha az A1 recompute jóváhagyott.
- **Kapu:** aggregátum-tesztek (nulla vs. ismeretlen), UI teszt,
  képernyőkép; a napló-rész csak külön döntéssel.

### U5 — Záró simítás (kliens)

- [x] Pollozás optimalizálás, utolsó jó adat megőrzése, reduced motion,
      keskeny ablak, Tab-kör, VoiceOver-címkék.
- [x] A teljes magyar szövegkészlet visszaolvasása; a célzott UI tesztek
      és a valódi macOS ellenőrzés lefuttatása. (A célzott UI tesztek a
      build-for-testingben lefordulnak; futtatásukat a TCC-automation
      környezeti hibája blokkolja — a viselkedést élő AX-probe és
      képernyőképek igazolták.)
- **Kapu:** `swift test`, `run-ui-tests.sh` célzott esetek, kézi
  macOS ellenőrzés; a teljes UI-suite nem rutin kapu (spec 17.7).

## 7. Tesztelés és bizonyítékok

- **Rust:** `cargo fmt --all --check`, `cargo clippy --workspace
  --all-targets -- -D warnings`, `cargo test --workspace`; új
  storage/api tesztek a cursor, facets, stale flag, fail-closed és audit
  tranzakció viselkedésre.
- **Swift Core:** DTO/contract tesztek minden új mezőre és állapotra;
  ismeretlen enum-érték nem dob.
- **App unit:** scope-szűrés, STALE/partial állapot, generáció/cancel,
  utolsó jó adat megőrzése.
- **macOS UI:** célzott XCUITest esetek szeletenként + valódi futtatás
  képernyőképpel; a magyar szövegek visszaolvasása.
- **Teljesítmény:** `/v1/ops/status` p95 < 150 ms, issue oldal p95 < 250 ms
  és ≤ 128 KB, első interaktív tartalom ≤ 1 s.

## 8. Kockázatok és nyitott döntések

1. **Cache-frissesség:** az 1 órás TTL helyett esemény-alapú invalidálás
   kell; ha ez nem megy egyszerűen, rövid TTL + háttér-újraszámítás, és a
   verdikt addig STALE, nem FAIL. Döntés: melyik utat választjuk?
2. **Az elavult hiányjel-detektor:** a legutóbbi észlelés 2026-12-12.
   Kérdés: a detektor futtatása (ütemezett napi integritás-jelölés) külön
   szelet legyen-e, vagy az U4 része. A terv U4-ben javasolja, de külön
   döntést kér.
3. **Szekció vs. fül:** a részletes listák (Teendők, Források, Audit)
   fülre kerüljenek-e, vagy maradjon egyetlen görgethető oldal
   szekciókkal? A javaslat: verdikt + teendők + számlálók mindig láthatók,
   a részletes listák füleken.
4. **Jobok láthatósága:** a 4 ütemezett jobhoz kell-e külön „Jobok”
   lista (forrás, esemény, due_at, attempts, utolsó hiba) vagy elég a
   számláló + következő futás? A spec `OpsWorkItem`-je támogatja.
5. **Napló a UI-ban:** csak akkor, ha a backend fix, szűrt végpontot ad
   (nincs titok/payload); különben nem kerül be.
6. **Műveletek:** az U1–U5 csak a meglévő `resolve`-t és a read-only
   nézeteket érinti; retry, karantén-feloldás, policy-módosítás külön,
   auditált backend szeletet igényel a spec 7.3 szerint.

## 9. Visszaállítás

Minden szelet `git revert`-el visszavonható; séma- és adatváltozás nem
történik (csak olvasó végpontok + opcionális audit-mező), az esetleges
migráció visszafordítható és dokumentált. A kliens visszaállítása nem érinti
a backendet.
