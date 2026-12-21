# 2026-12-20 — Napi adatellenőrzés, 12-19-i stale lezárás és 12-20-i audit tisztítás

> Megjegyzés: a nap másik szelete (`docs/checkpoints/2026-12-20/checkpoint.md`,
> meccs-részletező / NB I tabella) külön fájlban él; ezt a fájlt nem írtuk felül.

## 1. Induló állapot és cél

- Git: `main` @ `a037bb4` (a nap elején); a 12-20-i hajnali rutin 10 nem követett
  SQL/rollback scriptje a `scripts/archive/2026-12/` alatt.
- Cél: a 2026-12-19-i lejárt, eredmény nélküli `scheduled` meccsek lezárása,
  a 2026-12-20-i duplikátum-/kontextus-hibák tisztítása, a Copa de la Reina
  női kontextus gyökér-okának javítása, záró ellenőrzések és checkpoint.

## 2. Elvégzett javítások

### 2.1 2026-12-19-i stale meccsek (korábbi kör a napon)

- 24 `result-fill --apply`, 3 zero-zero `manual_match_edit`, 3 `postponed` SQL
  javítás, 11 kickoff-javítás, 2 S317 editorial hold, statsinfo refresh.
- Záró állapot: 12-19 `finished 516, postponed 16, scheduled 2, abandoned 1,
  canceled 1`, stale 0; `audit --from 2026-12-19 --to 2026-12-19` **TISZTA**;
  `/v1/day/2026-12-19` 532 meccs.
- SQL/rollback párok (mind a 10 a `scripts/archive/2026-12/` alatt):
  - `2026-12-20-stale-2026-12-19-postponed.sql` + rollback
  - `2026-12-20-stale-2026-12-19-unresolved-hold.sql` + rollback
  - `2026-12-20-stale-2026-12-19-rescheduled-kickoff.sql` + rollback
  - `2026-12-20-belgrano-team-context-fix.sql` + rollback
  - `2026-12-20-ajax-team-context-fix.sql` + rollback

### 2.2 2026-12-20-i kontextus- és országjavítások (auditált SQL)

- `scripts/archive/2026-12/2026-12-20-team-context-fix.sql` + rollback
  (policy `daily-team-context-fix-2026-12-20`, dry-run → `-v apply=true`):
  - `Club Sportif Sfaxien` `01a20d49-ed1f-7315-b028-6c433883eff3`: XX → TN
  - `Ratchaburi` `01a1f39f-a3e4-7427-b5d1-96a4776e3d97`: NULL → TH
  - `Borneo` `01a1f39f-a3e5-735b-8256-4c7ef867ce95`: NULL → ID
  - `Dux Logroño` `01a29233-9ef5-758b-a197-23591485ce7d`:
    male/senior/senior → female/senior/women
  - `ops.audit_event`: `team_context_fix` 4, `old_row` másolattal.

### 2.3 Copa de la Reina női relink + alias/ref pótlás (auditált SQL)

- `scripts/archive/2026-12/2026-12-20-copa-women-relink.sql` + rollback
  (policy `copa-women-relink-2026-12-20`):
  - 3 valós 12-20-i női kupa meccs átkötése férfi → női csapatra:
    - `01a28d25-35c6…` Celta Vigo–Granada → Celta Vigo W / Granada (női)
    - `01a29233-a20e…` Alavés–Atlético Madrid → Deportivo Alavés (női) /
      Atlético Madrid (női)
    - `01a29233-a518…` Dux Logroño–Barcelona → Logroño (női) / Barcelona (női)
  - 2 új research team-ref: `espn:133288` → Celta Vigo W, `espn:21374` →
    Valencia (női).
  - 2 új reviewed női alias: `Celta Vigo` (Celta Vigo W), `Valencia` (Valencia (női)).
  - Audit: `match_team_relink` 3, `identity_ref_link` 2, `identity_alias_add` 2.

### 2.4 Tenerife B tartalék relink (auditált SQL)

- `scripts/archive/2026-12/2026-12-20-tenerife-b-relink.sql` + rollback
  (policy `tenerife-b-reserve-relink-2026-12-20`):
  - a senior Tenerife entitáson ülő reviewed `Tenerife B` / `tenerife b`
    aliasok (2) átmozgatva a tartalék Tenerife B entitásra
    (`e2c2de5e-8ed1-40b4-8a90-e9ff7303258e`, branch=reserve);
  - a `01a29228-59bb…` Segunda RFEF Group 4 meccs hazai oldala senior
    Tenerife → Tenerife B.
  - Audit: `alias_entity_move` 2, `match_team_relink` 1.

### 2.5 Entitás- és verseny-merge-ek

- 11 csapat-merge `identity merge-team --via-alias --apply` (mind a 11
  `team_merge` audit sor):
  - Celta Vigo W ← Celta Vigo Feminino (W)
  - Union Saint-Gilloise ← St. Gilloise
  - Heerenveen (női) ← SC Heerenveen (W)
  - Pays de Saint-Omer ← St. Omer
  - Lokeren Oost-Vlaanderen ← KSC Lokeren
  - CS Sfaxien ← Club Sportif Sfaxien
  - Universitatea Cluj ← U. Cluj
  - Nestos Chrisoupolis ← Nestos Chrysoupoli FC
  - Ratchaburi ← Ratchaburi FC
  - Borneo ← Borneo Samarinda
  - Logroño (női) ← Dux Logroño
- 1 verseny-merge: `CAF Confederation Cup` ← `Confederation Cup`
  (`--force`, mert a foldolt nevek eltérnek; a 6 meccs ugyanahhoz a CAF
  sorozathoz tartozik; `competition_merge` audit 1).

### 2.6 Duplikátum-archiválás

- 11 kézi `dedupe pair` (mind `match_dedupe_merge` audit):
  - Copa Valencia `01a29229-ae40…` ← `01a29233-a2fb…` (férfi kontextusú
    research duplikátum)
  - Copa Eibar–Tenerife `01a29229-ae96…` ← `01a29233-a3f1…`
  - Union Saint-Gilloise–Club Brugge `01a29226-8766…` ← v1 date_only `01a24b61…`
  - Heerenveen (női)–De Graafschap `01a29228-2522…` ← `01a29233-e44a…`
  - Pays de Saint-Omer–Racing `01a29226-b473…` ← `01a29234-5582…`
  - Lokeren–Hasselt `01a29228-81d5…` ← v1 date_only `01a24be7-f997…`
  - UTA Arad–Universitatea Cluj `01a260b1-9dcf…` ← openfoot `01a29226-c7d5…`
  - Zakynthos–Nestos `01a29227-63b9…` ← v1 date_only `01a2503d-9705…`
  - Nestos 12-14 `01a2503d-9010…` ← `01a27340-e866…`
  - USM Alger–CS Sfaxien `01a29234-7a6d…` ← `01a29227-339b…`
  - Lokeren–Club Brugge II 12-13 `01a25aca-c4d2…` ← `01a26e1e-6a2c…`
- `dedupe fixtures --from 2026-08-01 --to 2027-06-30 --apply`: **5 biztonságos
  pár** merge-elve (4 történelmi Lokeren date_only/exact pár + Club Brugge–
  Lokeren Cup pár), kockázatos 0.
- Utána: `dedupe fixtures` 0 csoport, `dedupe variants --date 2026-12-20` 0,
  `dedupe matches --date 2026-12-19` és `--date 2026-12-20` 0.

### 2.7 Gyökér-ok kódjavítás (Copa de la Reina)

- `rust/crates/ingest/src/research.rs`:
  - a `Competition` struct megkapta a `reference.list_type` mezőt;
  - új `team_context_with_reference` figyeli a forrás `list_type == "women"`
    jelzését;
  - a `team_context` női markerlistája kiegészült `copa de la reina`-val
    (a régi envelope-ek és a normalizált csoportosítás útjára is);
  - 2 új unit teszt: Copa de la Reina női kontextus + napi `reference.list_type`
    women → `team_identity` payload female/senior/women.
- `cargo test -p football-ingest --lib research::tests::`: **17 passed,
  0 failed**.
- `cargo fmt --all --check`: exit 0; `cargo clippy --workspace --all-targets --
  -D warnings`: exit 0.
- A javított `footballd` bináris telepítve és újraindítva
  (`scripts/install-footballd-agent.sh`): 2026-12-20 11:04:45, PID 36163;
  sha256 `b1427111adb2242369450fd1f78d2f788b3f04f7569385b5242111c1de4f7393`
  egyezik a `rust/target/debug/footballd` binárissal, és a 2.8-as
  kontextus/verseny-alias javítást is tartalmazza. A következő research
  refresh `slot-02`, 13:00-kor esedékes.

### 2.8 További gyökér-ok javítások (második kör)

- `rust/crates/ingest/src/research.rs`:
  - `team_context_with_reference` a `reference.list_type == "youth"` jelzést is
    figyelembe veszi (a női névjelölő továbbra is nyer);
  - a napi match_core `competition` payload és a `team_identity` payload
    továbbadja a `list_type` / `competition_list_type` értéket;
  - `COMPETITION_ALIASES`: `("INT", "confederation cup", "CAF Confederation
    Cup", "INT")` — a LiveScore-os „Confederation Cup” és az ESPN-es „CAF
    Confederation Cup” ugyanaz a CAF sorozat; alias nélkül két verseny-entitás
    és duplikált meccsek keletkeztek.
- `rust/crates/ingest/src/normalized.rs`:
  - `team_payload_matches_context` a team payload `competition_list_type`
    mezőjét használja, így a napi `reference.list_type` a normalizált
    csoportosításban is a helyes ágat választja (Copa de la Reina és jövőbeli
    névjelölő nélküli női/utánpótlás versenyek).
- Tesztek: `cargo test -p football-ingest --lib`: **105 passed, 0 failed**
  (új: Copa/ women + youth list_type, Confederation Cup alias, normalized
  context teszt); `cargo fmt --all --check` exit 0; `cargo clippy -p
  football-ingest --all-targets -- -D warnings` exit 0.

## 3. Záró ellenőrzések (mért eredmények)

- [x] `footballctl audit --from 2026-12-19 --to 2026-12-20`:
  **TISZTA, exit 0** — 948 meccs, dupla szereplés 0, verseny-duplikátum 0,
  konzisztencia: lezárt eredmény nélkül 0, eredmény nem terminális státusszal 0,
  visszatartva 1, ország nélküli csapattal 0.
- [x] `footballctl audit --from 2026-12-19 --to 2026-12-22` (tágabb ablak):
  1002 meccs, 3 javítandó találat — mind a 12-21-i First Division League
  (Szaúd-Arábia) placeholder/ütköző sorai (Al Jeel, Al Tai, Al-Ula FC);
  ismert nyitott pont, nem mai regresszió.
- [x] `footballctl integrity --from 2026-12-19 --to 2026-12-22`: **OK, exit 0**
  (duplikált kickoff/fixture 0, feloldatlan cross-source 0, lejárt scheduled 0,
  lezárt eredmény nélkül 0, függő review 0, failed job 0, nyitott breaker 0).
- [x] `footballctl reverify --from 2026-12-18 --to 2026-12-22`:
  **1146 meccs kész, 0 hiba** (verified_publish 599, provisional_publish 545,
  withheld 2).
- [x] `./scripts/daily-check.sh`: **ZÖLD, exit 0** (2026-12-20T09:34:32Z).
  - 12-19: 535 meccs, 515 lezárt/eredmény, API 532 meccs
    (`finished 515, postponed 16, abandoned 1`), withheld 0, függő review 0.
  - 12-20: 412 meccs (6 lezárt, 60 idő nélkül, withheld 1), API 350 meccs
    (`finished 6, live 6, scheduled 335, postponed 3`), failed job 0.
- [x] `python3 scripts/statsinfo-coverage.py --days 4`: 12-16 51,6%,
  12-17 59,4%, 12-18 50,4%, 12-19 54,3%; összes 795 finished / 427 linked /
  152 xG = **53,7%**.
- [x] `footballctl identity review --status pending`: nincs függő sor.
- [x] `dedupe fixtures/variants/matches` dry-run: mind 0 (lásd 2.6).
- [x] `cargo test --workspace -- --test-threads=1` (env betöltéssel):
  **exit 0**. (Az első próbálkozás lemeztelelés `No space left on device`
  miatt szakadt meg; a `rust/target/debug/deps` régi generált artefaktjainak
  törlése kb. 20 GB-ot szabadított fel, 31 GB szabad. A második, env nélküli
  próbálkozás csak a `TEST_DATABASE_URL` hiánya miatt bukott; a
  `check-foundation.sh` és a fenti env-es workspace futás zöld.)
- [x] `./scripts/check-foundation.sh`: **exit 0** (2026-12-20 10:58 körül;
  db-check, integrity-check match-refs, fmt, domain/storage tesztek
  `--test-threads=1`, domain/storage clippy zöld).
- [x] **Friss forrás (11:05-ös JSON) próba-ingestje:** a research napi fájl
  2026-12-20 11:05:27-kor frissült (`meta.revision=15`,
  `generated_at=2026-12-20T10:05:22Z`): 360 meccs, `data_status=partial`
  (a nap még nyitott: 13 terminális / 347 nyitott, ebből 347 játszható),
  `stale_no_result=0`, `unresolved=0`, `finished_no_score=0`,
  `odds_matches=134`, `detail_matches=102`; 1 előre jelzett
  `livescore_result_conflicts` (espn:401913216 vs livescore:1884878, mindkettő
  0–1, „score conflict detected before merge”).
  `research-sync.sh --enqueue-only` (11:09:55, `research-sync-2026-12-20-1109`)
  → worker 11:13:33-kor `done`: **1381 új observation, 6 módosult kanonikus
  meccs** (1 finished + 5 live; A-League Adelaide–Newcastle, 5 török 2. Lig
  meccs), 0 audit esemény, utána `audit 12-19..12-20` **TISZTA**,
  `integrity` **OK**, `dedupe variants`/`fixtures` dry-run **0**; a 12-20-i
  Copa de la Reina 5 sora mind női, a CAF Confederation Cup 3 sora egy
  kanonikus versenyben. A 11:12-es Hermes sync a 20 perces dedupe miatt
  kihagyta az újabb jobot (a 11:09-i próbajob miatt).

## 4. Nyitott pontok / kockázatok

- **Történelmi Copa de la Reina sorok**: a 2026-12-18/19-i (és korábbi
  fordulós) Copa meccsek egy része szintén férfi kontextusú csapatokra van
  kötve (pl. 12-19 CD Argual–Real Madrid); ez nem része a mai 12-20-i
  auditnak, külön történelmi tisztítást igényel.
- **Tartalékcsapat-jelölés**: a katalógusban a `B`/`II`/`2` utótagú csapatok
  többsége `branch=senior` (550 sor), csak 7 `reserve`; ezért a név-alapú
  automatikus reserve-felismerés széles migráció nélkül nem vezethető be.
- **Szaúdi First Division League 12-21**: 3 placeholder-ütközés a tágabb
  auditban (Al Jeel / Al Tai / Al-Ula FC) — külön adatjavítás szükséges.
- **12-20-i Puskás–Zalaegerszeg**: 1 withheld gate szándékos
  `MATERIAL_SOURCE_CONFLICT` blokker; nem adatvesztés.
- **Másik szelet**: a `docs/checkpoints/2026-12-20/checkpoint.md` és az
  `e01d3fd` / `912f366` commitok külön (meccs-részletező / NB I tabella)
  szelethez tartoznak; ezeket nem módosítottuk.
- **Környezeti megjegyzés**: a `football_v2_dev`-en és a `football_v2_test`-en
  párhuzamos folyamatok is dolgozhatnak; a napi ellenőrzések a saját futás
  pillanatában mért értékek.

## 5. Visszaállítási út

- SQL scriptek: a `scripts/archive/2026-12/rollback-2026-12-20-*.sql` párok
  dry-run majd `-v apply=true` futtatással (a merge-ek előtt állítsd vissza a
  `ops.entity_merge_archive` / `ops.dedupe_archive` alapján az entitásokat,
  ha az SQL rollback érintett sort már beolvasztott).
- Merge-ek: `ops.entity_merge_archive`, `ops.dedupe_archive` (teljes előtte
  állapot JSONB-ben); a `team_merge` / `match_dedupe_merge` / `competition_merge`
  audit események hordozzák az áldozat- és túlélő-azonosítókat.
- Kód: `rust/crates/ingest/src/research.rs` visszaállítása a javítás előtti
  verzióra; a futó daemon újraindítása a korábbi binárissal szükséges.

## 6. Folytatás (2026-12-20 este – 12-21 délelőtt): óránkénti refresh, ligatáblák, MLS, K League 2

### 6.1 Óránkénti research refresh és daemon-telepítés

- `ops.source_policy` research `refresh` intervallum 60 percre állítva:
  `scripts/archive/2026-12/2026-12-20-research-refresh-hourly.sql` + rollback
  (`source_policy_update` audit 1). A `ops.job` 2026-12-21-i óránkénti slotjai:
  00:00–09:00 `done`, 10:00-tól `pending`; discovery 06:31, 07:12, 08:12,
  09:12 `done`; legfrissebb research megfigyelés 2026-12-21 09:05:54
  (Europe/Budapest).
- Óránkénti fallback kód: `rust/crates/storage/src/repositories/day.rs` és
  `rust/crates/api/src/routes/day.rs`; dokumentáció:
  `docs/operations/research-source.md`, `scripts/seed-research-source.sh`.
- A `footballctl`/`footballd` újraépítve és telepítve
  (`scripts/install-footballd-agent.sh`): PID 18388, indult 2026-12-21
  09:54:29; a telepített bináris sha256 eleje `758b6b9bb1b8aa97e8211dee`
  megegyezik a `rust/target/debug/footballd` binárissal, és már tartalmazza a
  `competition.rs` állás-fixet (a tabella kizárja a `canceled` /
  `duplicate_placeholder` meccseket).

### 6.2 Ligatáblák ellenőrzése (aktuális online táblák ellen)

- **Egyezik, 0 eltérés:** Premier League, La Liga, Serie A, Bundesliga,
  2. Bundesliga, Ligue 2, Primeira Liga, NB I (aliasok csak), Osztrák
  Bundesliga, Swiss Super League, LaLiga 2, Cseh (16/16), Horvát (10/10),
  Szaúdi Pro League (18/18), A-League Men (12/12), Allsvenskan (16/16),
  Eliteserien (16/16), J1 League (380 meccs, csapatonként 38, 0 duplikátum),
  K League 1 (12 csapat × 38 lezárt, FC Seoul 74, Gwangju 29, 0 eltérés),
  Ukrajna Premier League (221 meccs: 123 finished, 4 postponed, 93 scheduled,
  1 abandoned; 16/16), Super League GR (14 csapat, 104 lezárt, 0 eltérés),
  Brazil Serie A (20 csapat, 380 lezárt, 38/csapat, 0 duplikátum),
  Brazil Serie B (20 csapat, 380 lezárt, 38/csapat, 0 duplikátum),
  MLS (30 csapat × 34 = 510 lezárt, 0 eltérés), K League 2 (17 csapat × 32 =
  272 meccs, 34 forduló, 0 duplikátum, 0 eltérés), Szerb SuperLiga (14/14),
  Dán Superliga, Belga Pro League.
- **K League 2 2026 pótlás:** a szezonban csak 193 meccs volt (73 v1-import
  korai + 120 research 20–34. forduló); a hivatalos K League menetrend
  (`https://www.kleague.com/schedule.do?leagueId=2`, 2026.02–11, KST→UTC)
  alapján 79 hiányzó 1–19. fordulós, lezárt meccs került be:
  `scripts/archive/2026-12/2026-12-21-kleague2-missing-matches-fill.sql` +
  rollback (79 `match_create_fill`, 79 `core.match_result`, 79
  `fact.match_link`, 79 audit). Eredmény: 272 meccs, 34 forduló, 0 duplikátum,
  a Wikipedia `Template:2026 K League 2 table` ellen 17/17 csapat, 0 eltérés.
- **K League 2 szezonkonszolidáció:** a 2026/27 címkével importált 120 meccs
  átkötve a kanonikus 2026 szezonba:
  `2026-12-20-kleague2-season-consolidation.sql` + rollback.
- **Dokumentált eltérések (nem adathiba):**
  - Eredivisie: a Wikipedia eredmény-mátrixa (Telstar–Willem II 2–0) és a wiki
    összesítő ellentmond; a DB a több forrás által megerősített értéket tartja.
  - Liga I RO: 14/16 csapat pontos; a wiki belső GF/GA ellentmondása
    Csikszereda (12 vs 11) és UTA Arad (GA 32 vs 31) során; a DB-ben az
    UTA–Csikszereda 5–1 helyes (GSP/DigiSport/footzaro/futwiz megerősítés).
  - Championship: Southampton −4 pontlevonás nincs modellezve (39 vs 35);
    extra Leeds csak `canceled` demo-sor.
  - Serie B IT: Juve Stabia −4 (23 vs 19); Palermo/Sampdoria 39 meccs a
    `canceled` demo-sorok miatt.
  - Ligue 1 FR: Marseille −1 (27 vs 26); extra PSG csak `canceled` demo-sor.
  - Super League GR: Volos −3 (5 vs 2); Panetolikos 15 lejátszott meccs,
    a 11 visszavágó jövőbeli meccs még nincs forrásban dátumozva.
  - Liga I RO: Petrolul −8, CFR Cluj −11 pontlevonás nincs modellezve.
  - NB I női 2026/27: a DB-ben 1 meccs (2026-11-18 Ferencváros 0–3 Győri ETO);
    a Codex szelete külön untracked SQL-lel dolgozik rajta, azt nem módosítottuk.
  - 2026-11-11-i `canceled` demo-seed meccsek (`20000000-0000-7000-8000-
    000000000xxx`, `demo_day_a`/`demo_day_b`) érintetlenül maradtak; a tabellát
    nem érintik, csak hamis csapatokat és összesítő sorokat adnak.

### 6.3 Adatjavítások és dedupe/merge-ek (2026-12-20/21)

- **Auditált SQL-ek** (mind a `scripts/archive/2026-12/` alatt, rollback párral):
  - `2026-12-20-liga-f-marker-fix.sql`: „liga f” marker csak önálló `Liga F`
    tokenre illeszkedik (24 `team_context_fix`), + `research.rs` tesztek.
  - `2026-12-20-research-team-identity-fix.sql`: 8 `team_context_fix`,
    3 `entity_create`, 2 `identity_ref_link`, 1 `identity_ref_move`.
  - `2026-12-20-creteil-fixture-fix.sql`, `2026-12-20-st-maur-unmerge.sql`:
    Créteil/Thionville/St Maur identitás- és eredményjavítás.
  - `2026-12-20-a-liga-move-unmatched.sql`: A-Liga Kolding–Fortuna áthelyezés.
  - `2026-12-20-serie-b-placeholder-cancel.sql`: Serie B TBD placeholder
    `canceled`.
  - `2026-12-20-season-label-consolidation.sql`: 7 verseny, 946 meccs
    szezoncímke-konszolidálása (Swiss, Allsvenskan, Eliteserien, Brazil A/B,
    MLS, K League 1).
  - `2026-12-20-table-result-fill-fix.sql`: Paris FC–Angers 2–1→4–0,
    Granada–Girona 3–1→0–0, LASK–Grazer AK 3–0 és Lugano–Vaduz 2–1 pótlás.
  - `2026-12-20-allsvenskan-playoff-move.sql`: Östersunds–Varberg 0–2 az
    Allsvenskan - Osztályozó 2026/27-be.
  - `2026-12-20-serbia-missing-matches-fill.sql`: 2 hiányzó nyitófordulós
    szerb meccs.
  - `2026-12-20-brazil-a-orientation-fix.sql`: 6 felcserélt második leg
    orientáció + 2 `date_only` kickoff.
  - `2026-12-20-mls-country-fix.sql` (2 csapat XX→US),
    `2026-12-20-wellington-country-fix.sql` (1 csapat AU→NZ).
  - `2026-12-20-j1-jef-missing-fixtures-fill.sql`: 18 JEF United jövőbeli
    meccs (J1 2026/27).
  - `2026-12-20-kleague1-playoff-move.sql`: 2 K League 1 rájátszás-meccs a
    K-League 2 Playoff 2026/27-be.
  - `2026-12-20-upl-lnz-kha-result-fix.sql`: LNZ–Kharkiv 2026-11-01 0–1
    eredmény törlése (halasztott meccs).
  - `2026-12-20-mls-playoff-move.sql`: 3 MLS rájátszás-meccs átkötése a
    Major League Soccer Playoff 2026/27-be; utána 3 `dedupe pair` a Playoff
    verseny javára (MLS 2026 = 510 lezárt, 30×34, 0 duplikátum; Playoff 28).
  - `2026-12-21-kleague2-missing-matches-fill.sql`: 79 K League 2 meccs
    (lásd 6.2).
- **Dedupe/merge összesítés:** Dán Superliga 13 pár + 8 entitás; Belga Pro
  League 9 pár + 5 entitás; Eliteserien 15 pár + Sarpsborg FK→Sarpsborg 08;
  Allsvenskan 1 pár + 3 entitás; Cseh 2 pár + 1 entitás; Horvát 5 pár + 2
  entitás; Szaúdi 4 pár + 1 entitás; A-League 3 entitás; Szerb 12 pár + 4
  entitás; Liga I RO 16 pár + 9 entitás; Brazil A 19 pár + 8 entitás;
  Brazil B 73 pár + 3 entitás; MLS 19 pár + 9 entitás; J1 8 entitás;
  K League 1 3 pár + 7 entitás; K League 2 7 pár + 5 entitás; Ukrajna 18 pár
  + 9 entitás; Görög/Svájci/Skót/Süper Lig merges a korábbi körből; továbbá
  4 záró pár: Cupa României Petrolul–Sepsi, Superliga Horsens–København,
  Liga 3 Belenenses–Sernache, Super League 2 Niki Volou–Athens Kallithea.
- **K League 1 baleset és helyreállítás:** egy `dedupe pair` tévesen valós
  meccset törölt (2026-11-29 Incheon–Gangwon 1–4); visszaállítva
  `2026-12-21-kleague1-dedupe-restore.sql` + `2026-12-21-kleague1-micro-restore.sql`
  + `2026-12-21-kleague1-seoul-eland-restore.sql` scriptekkel (meccs, 1
  environment, 1 official, 20 incident visszaállítva). A
  `fact.match_lineups`, `match_player_stats`, `match_shots`,
  `match_team_stats` sorok nem voltak visszaállíthatók (archívumban/stage
  observationben nem lelhetők fel) — dokumentált hiány.

### 6.4 Záró ellenőrzések (mért)

- [x] `cargo fmt --all --check`: exit 0.
- [x] `cargo clippy --workspace --all-targets -- -D warnings`: exit 0.
- [x] `cargo test --workspace -- --test-threads=1`: **exit 0**, 1004 passed,
  0 failed, 0 ignored (147 test-binary/doc-test eredmény sor).
- [x] `scripts/db-reset.sh` (csak test DB) után `./scripts/check-foundation.sh`:
  **exit 0** (db-check, integrity-check match-refs, fmt, domain/storage
  tesztek, domain/storage clippy).
- [x] `footballctl audit --from 2026-11-20 --to 2026-12-20`: **TISZTA,
  exit 0** — 9999 meccs, dupla szereplés 0, verseny-duplikátum 0,
  konzisztencia: lezárt eredmény nélkül 0, eredmény nem terminális státusszal
  0, visszatartva 10, ország nélküli csapattal 0.
- [x] `footballctl integrity --from 2026-12-19 --to 2026-12-22`: **OK,
  exit 0** — duplikált kickoff/fixture 0, feloldatlan cross-source 0, lejárt
  scheduled 55, lezárt eredmény nélkül 0, azonos páros azonos pillanatban/napon
  0, árva provenance 0, aktív ref összevont entitásra 0, aktív match-ref meccs
  nélkül 0, függő review 2, withheld gate 2535, failed job 0, nyitott breaker 0
  („OK — de ADATHIÁNY”).
- [x] `footballctl reverify --from 2026-11-20 --to 2026-12-22`: 10098 meccs,
  0 hiba (verified 4537, provisional 5514, withheld 13).
- [x] `footballctl reverify --from 2026-07-25 --to 2026-08-03`: 1867 meccs,
  0 hiba (924 / 935 / 7).
- [x] `footballctl reverify --from 2026-02-28 --to 2026-07-27`: 28858 meccs,
  0 hiba (15775 / 13018 / 65); a 79 új K League 2 meccs mind
  `verified_publish`.
- [x] `footballctl dedupe variants --date 2026-12-20`: 0; `dedupe matches
  --date 2026-12-20`: 0; `dedupe fixtures --from 2026-08-01 --to 2027-06-30`
  dry-run: 24 csoport, 24 biztonságos, 8 kockázatos, 0 merge (nem alkalmazva;
  a kockázatos párok külön, ligánkénti ellenőrzést igényelnek).
- [x] Célzott SQL-ellenőrzés a 79 új K League 2 meccsre: cross-competition
  azonos csapatpár azonos napon 0, 6 órán belüli dupla szereplés 0, azonos
  kickoffú páros-duplikátum 0. (A 10 hónapos `audit --from 2026-02-01 --to
  2026-12-21` széles ablak a futás közben leállításra került, mert a
  széles ablakú audit több mint 11 percig futott; a 2026-11-20–12-20 ablak és a
  K League 2 célzott ellenőrzése zöld.)

### 6.5 Visszaállítási út (kiegészítés)

- A 6.3-ban felsorolt SQL-ek mindegyike dry-run után `-v apply=true`-val futott,
  és a `scripts/archive/2026-12/rollback-2026-12-20-*.sql` /
  `rollback-2026-12-21-*.sql` párokkal visszafordítható.
- Dedupe/merge: `ops.dedupe_archive`, `ops.entity_merge_archive`,
  `ops.audit_event` (`match_dedupe_merge`, `team_merge`, `match_dedupe_restore`).
- Kód: a 6.1-es fallback és `competition.rs` változtatások visszaállítása
  után a `footballd` újraépítése és újratelepítése szükséges.

## 7. Folytatás (2026-12-21): kockázatos párok, pontlevonások, K League 1 részletek, Copa do Brasil

### 7.1 A 8 kockázatos `dedupe fixtures` pár (mindegyik külön forrásellenőrzéssel)

A 6.4-ben kimaradt 8 kockázatos párt ligánként, legalább két-két forrással
ellenőriztük, majd `footballctl dedupe pair`-vel archiváltuk. A research/openfoot
sor volt mindegyiknél a túlélő (ellenőrzött pontos időpont, helyes orientáció,
meglévő eredmény); a v1 `date_only`/tükörzött sor az áldozat. Mind a 8 parancs
**EXIT:0**, a merge-ek `ops.dedupe_archive`-ba kerültek (2026-12-21 10:12 körül).

| # | Pár | Túlélő (research) | Áldozat (v1) | Bizonyíték |
|---|-----|-------------------|--------------|------------|
| 1 | 1. SNL Celje–Maribor 2026-08-01 18:15Z 1–1 | `01a21327-5311-…` (fm:5833542) | `01a26464-4f97-…` (07-31) | Maribor hivatalos, FotMob, alexbetting |
| 2 | Copa do Brasil Vasco–Fluminense 2026-08-01 20:30Z 0–0 | `01a21327-5c7b-…` (fm:1000012451) | `01a2501f-a076-…` (07-31) | ESPN, BBC; visszavágó 08-06 Fluminense 1–3 Vasco |
| 3 | Liga 3 Vitória de Sernache–Louletano 2026-10-10 14:00Z 1–0 | `01a20dcf-ee59-…` (fm:5991313) | `01a25f1c-e812-…` (10-11 date_only) | footzaro, sportpremi, uniquescores |
| 4 | Super League 2 Niki Volou–Panionios 2026-10-19 11:45Z 1–1 | `01a20d75-e154-…` (fm:6140232) | `01a2503d-70d4-…` (10-18 date_only) | ligatable, sportytrader, tigerscores |
| 5 | Liga II Comunal Șelimbăr–ASA Târgu Mureș 2026-10-25 09:00Z 1–0 | `01a20d3f-5532-…` (fm:5976936) | `01a25074-4dd2-…` (10-24 date_only) | Digisport, FotMob, romania-actualitati |
| 6 | Super League 2 Niki Volou–Anagennisi Karditsas 2026-10-31 12:45Z 2–1 | `01a20d18-eef6-…` (fm:6140249) | `01a2503d-7867-…` (11-01 date_only) | predictstats, sport-fm, dailysports |
| 7 | UPL Shakhtar–Livyi Bereh 2026-11-20 16:00Z 1–1 | `01a1fb22-26e9-…` (fm:5909336) | `01a245b8-baa6-…` (11-21 tükör, scheduled) | Shakhtar hivatalos meccsoldala (nov. 20., Arena Lviv), statz.ai, Wikipedia eredménymátrix |
| 8 | Cupa României FCSB–Csikszereda 2026-12-01 18:00Z 4–0 | `01a2304d-5458-…` (openfoot+fm:6093747) | `01a25034-5c24-…` (12-02 scheduled) | ligatable, livesoccertv, flashsport |

Záró ellenőrzés: `footballctl dedupe fixtures --from 2026-08-01 --to 2027-06-30`
→ **kockázatos: 0** (a későbbi futásnál 20 biztonságos pár, 0 merge, dry-run).

### 7.2 Pontlevonások modellje (gyökér-ok, kód + migráció + adat)

- `db/migrations/0052_point_deductions.sql`: `core.point_deduction`
  (`season_id`, `team_id`, `points > 0`, `reason`, `source_url`,
  UNIQUE(season_id, team_id, reason), index). Visszaállítás: `DROP TABLE`.
- `rust/crates/storage/src/repositories/competition.rs`: a tabella-számítás
  `deductions` CTE-vel egészül ki; `points = wins*3 + draws - összes levonás`,
  és a rendezés is a **nettó** pont szerint megy. A hozzáadott
  `CompetitionStandingRow.points_deduction` mező az API-válaszban is megjelenik;
  a Swift `CompetitionStanding` a ismeretlen JSON-mezőket tolerálja.
- A kontrakt-fixture (`tests/fixtures/contract/match-detail-response.json`)
  4 tabella-sorát `points_deduction: 0`-val bővítettük; a
  `match_detail_response_round_trips_the_contract_fixture` teszt újra zöld.
- Új integrációs teszt: `standings_apply_point_deductions_and_reorder`
  (2 indok összeadódik 3+1=4, Újpest 4→0, átrendezés, played/wins/draws változatlan).
- `scripts/archive/2026-12/2026-12-21-point-deductions.sql` + rollback: 6 sor,
  mindegyikhez `ops.audit_event` (`point_deduction_add`, policy
  `point-deductions-2026-12-21`). Dry-run → `-v apply=true` → 6+6 sor, EXIT:0.

| Verseny | Csapat | Levonás | Forrás |
|---------|--------|---------|--------|
| Championship 2026/27 | Southampton | −4 | BBC / Wikipedia `adjust_points_SOU` |
| Serie B 2026/27 | Juve Stabia | −4 | FIGC (2 adminisztratív + 2 adóügyi) |
| Ligue 1 2026/27 | Marseille | −1 | AP (2026-12-18) |
| Super League 2026/27 | NFC Volos | −3 | sdna.gr (2024/25 bundagyanú) |
| Liga I 2026/27 | CFR Cluj | −11 | Wikipedia `adjust_points_CFR` |
| Liga I 2026/27 | Petrolul Ploiești | −8 | Wikipedia `adjust_points_PET` |

- Dev DB-n a nettó pontok: Southampton 35 (39−4), Juve Stabia 19 (23−4),
  Marseille 26 (27−1), NFC Volos 2 (5−3), CFR Cluj 13 (24−11),
  Petrolul 25 (33−8) — a Liga I kettős pontszáma megegyezik a Wikipédia
  sablonjával (CFR 6 győzelem + 6 döntetlen −11 = 13; PET 10+3−8 = 25).
- Éles API ellenőrzés (olvasási tokennel, újratelepített `footballd`):
  Liga I: Petrolul 8. (25, −8), CFR 14. (13, −11); Super League: Volos 14.
  (2, −3); Championship: Southampton 6. (35, −4); Serie B: Juve Stabia 17.
  (19, −4); Ligue 1: Marseille 2. (26, −1). Mind az 5 versenynél a
  `points_deduction` mező is visszajött.
- A `footballd` újraépítve (`cargo build -p footballd --features obscura`),
  telepítve (`install` helyett bináris csere + `launchctl kickstart -k`),
  PID 22647, `/v1/health` → `{"status":"ok","service":"footballd"}`;
  sha256 `85d114ea…` a repó és a telepített binárisra azonos.
  Visszaállítás: `footballd.bak-20261221-1030` és az 0052 migráció visszafordítása.

### 7.3 K League 1 — Incheon United–Gangwon FC (2026-11-29)

- Archivált FotMob-részlet (`/tmp/kl1_restore/...fm6503843.json`) alapján:
  `player-import --apply` → 40 lineup sor (home/away 11 kezdő + 9 csere,
  mindegyik `player_entity_id`-vel), `team-stats-import --apply` → 8 stat sor
  (labdabirtoklás 52/48, szöglet 7/2, kapura lövés 5/5, összes lövés 10/8).
  Mindkét import auditált (`player_import`, `team_stats_import`).
- **Nem pótolt adat:** `fact.match_player_stats` 0 sor, `fact.match_shots` 0 sor.
  Az archivált JSON-ben `player_statistics`, `shotmap`, `goalkeeping`,
  `match_report` mind `null`; a `data_quality.missing_fields` is ezeket jelzi.
  A statsinfo `feed.json`-je a meccset `1989336`-ként, `status: "-"`,
  0–0 eredménnyel tartalmazza, de `game-1989336.json` nem létezik — tehát
  onnan sem nyerhető játékos-statisztika/lövés. Ez **dokumentált adathézag**,
  nem „kész” állapot.
- A korábbi cascade során elveszett részletek kontextusa:
  `scripts/archive/2026-12/2026-12-21-kleague1-micro-restore.sql`.

### 7.4 Copa do Brasil — széttöredezett szezon + 6 újabb duplikátum

- A 7.1-es 2. pár nyomán derült ki: a v1 a naptári évi kupát a `2026`, a
  research a `2026/27` szezonba importálta. A Wikipédia `2026 Copa do Brasil`
  oldala (ötödik kör április/május, nyolcaddöntő augusztus, negyeddöntő
  augusztus/szeptember, elődöntő november, döntő december) egyetlen 2026-os
  szezont igazol.
- Hat újabb pár `footballctl dedupe pair`-vel (mind EXIT:0, research túlélővel;
  a v1 12:00Z `date_only` sorok áldozatok):
  Atlético Mineiro–Juventude 08-01, Juventude–Atlético Mineiro 08-04,
  Athletico-PR–Vitoria 08-03, Vitoria–Athletico-PR 08-06,
  Cruzeiro–Atlético Mineiro 08-25, Atlético Mineiro–Cruzeiro 09-01.
  A Pontos időket/eredményeket a Wikipédia footballbox-bejegyzései igazolják
  (pl. Cruzeiro 1–1 Atlético Mineiro: 25 August 2026 21:00 BRT = 08-26 00:00Z).
- Két v1 soron a brazil Vitória helyett tévesen a portugál Vitória Guimarães
  (PT) volt csatolva (04-23 Flamengo 2–1, 05-15 Vitória 2–0); ezt az auditált
  `2026-12-21-copa-do-brasil-season-and-team-fix.sql` javította (+ rollback).
- Ugyanaz a script 29 meccs `season_id`-ját sorolta át `2026/27 → 2026`.
  Záró állapot: a verseny **107 meccs, mind a `2026` szezonban**
  (2026-02-18 … 2026-12-06 UTC), `2026/27` üres; 3 audit sor;
  `Vitória Guimarães` kapcsolat 0 darab.
- Visszaállítás: `rollback-2026-12-21-copa-do-brasil-season-and-team-fix.sql`
  + a 6 dedupe pár `ops.dedupe_archive` payloadja.

### 7.5 Nem ellenőrzött / nyitott maradt

- K League 1 Incheon–Gangwon játékos-statisztika és lövések: külső forrásból
  sem sikerült pótolni (lásd 7.3).
- Copa do Brasil korai fordulói: a v1-import a Wikipédia 155 meccséből csak
  107-et tartalmaz (a február–márciusi fordulókban ~48 hiányzik). Ezt a szelet
  nem pótoltuk; külön adatfelvételi döntés kell hozzá.
- Ugyanitt egy `América Mineiro–Tirol U18` (2026-03-05 1–1) sor tévesen az
  osztrák U18-as entitásra van kötve; a Wikipédia szerint a brazil
  `Centro de Formação de Atletas Tirol` volt az ellenfél. Új, BR besorolású
  csapatentitás létrehozása identitás-döntés, ezért nem módosítottuk.
- `footballctl dedupe matches --date 2026-08-01 --to 2026-12-31` dry-run:
  9 további azonos kickoffú pár (Premyer Liqa 5, Champions League 1,
  Europa League 2, J3 League 1) — ezek nem a mai változásokból erednek,
  külön forrás-ellenőrzés nélkül nem merge-eltük.
- `dedupe fixtures` dry-run: 20 biztonságos pár, 0 kockázatos; ezeket sem
  alkalmaztuk ebben a szeletben.

### 7.6 Záró ellenőrzések (mért, 2026-12-21)

- [x] `cargo fmt --all --check` (workspace): **FMT_OK, exit 0**.
- [x] `cargo clippy --workspace --all-targets -- -D warnings`: **exit 0**.
- [x] `cargo test --workspace -- --test-threads=1`: **exit 0**, 147 tesztcsoport,
  **1008 passed / 0 failed / 0 ignored** (előző alapállapot 1004; +1 új
  pontlevonás-teszt és a párhuzamos ág további tesztjei).
- [x] `scripts/db-reset.sh`: 0001–0052 migrációk zöld, `52/migrate point
  deductions` alkalmazva; `scripts/db-check.sh` elvárt táblaszám **67 → 68**
  (0052: `core.point_deduction`) és `rust/crates/storage/tests/connection.rs`
  elvárt **67 → 68** frissítve.
- [x] `./scripts/check-foundation.sh`: **exit 0** (db-check mindkét DB-re,
  `integrity-check match-refs`, fmt, domain/storage tesztek, storage clippy).
- [x] `footballctl integrity --from 2026-12-19 --to 2026-12-22`:
  **OK — de ADATHIÁNY, exit 0** — duplikált kickoff/fixture 0, feloldatlan
  cross-source 0, lejárt scheduled 55, lezárt eredmény nélkül 0, azonos pár
  azonos pillanatban/napon 0, árva provenance 0, aktív ref összevont entitásra
  0, aktív match-ref meccs nélkül 0, withheld gate 2535, failed job 0.
- [ ] `footballctl integrity --from 2026-08-01 --to 2026-12-10`:
  **FAIL (kemény integritási hiba), exit 1** — duplikált kickoff 9, duplikált
  fixture 20, feloldatlan cross-source 4. Ezek a 7.5-ben felsorolt,
  **a mai változások előtt is létező** párok (Premyer Liqa, BL, EL, J3 stb.);
  a mai dedupe-ek és a szezon-összevonás után sem Copa do Brasil, sem
  K League 1 pár nincs köztük. A széles ablakú audit ezért nem zöld, a
  napi ablak és a `check-foundation` viszont igen. A 9+20 pár külön,
  forrásonkénti ellenőrzést és merge-döntést igényel.
- [x] `footballctl audit --from 2026-08-01 --to 2026-09-05`: verseny-duplikátum
  0, lezárt eredmény nélkül 0; 148 „javítandó találat” döntően a fenti
  előzőleg ismert dupla szereplések (pl. külön ligák azonos csapatai),
  ezeket a szelet nem érintette.

### 7.7 Visszaállítás és commit-hatókör

- Új/módosított fájlok ebben a szeletben:
  `db/migrations/0052_point_deductions.sql`,
  `rust/crates/storage/src/repositories/competition.rs`,
  `rust/crates/storage/src/repositories/match_detail.rs`,
  `rust/crates/storage/src/test_support.rs`,
  `rust/crates/storage/tests/competition_query.rs`,
  `rust/crates/storage/tests/connection.rs`,
  `tests/fixtures/contract/match-detail-response.json`,
  `scripts/db-check.sh`,
  `scripts/archive/2026-12/2026-12-21-point-deductions.sql` + rollback,
  `scripts/archive/2026-12/2026-12-21-copa-do-brasil-season-and-team-fix.sql`
  + rollback, `docs/checkpoints/2026-12-20/data-check.md`.
- Nem érintettük a Codex-ág fájljait:
  `docs/superpowers/plans/2026-12-21-kitti-bot-felulvizsgalat-es-bovites.md`,
  `scripts/archive/2026-12/2026-12-20-nb1-women-2026-27-mlsz-prep.sql`,
  `rust/crates/kittybot/*`, `apps/.../KittiBotPresentation.swift`.
- Adat-oldali visszaállítás: a felsorolt rollback SQL-ek és a
  `ops.dedupe_archive` payloadjai; kód-oldali: a fenti diff visszaállítása
  után `footballd` újraépítése/telepítése (mentés:
  `footballd.bak-20261221-1030`).

### 7.8 K League játékosstata — záró forráskeresés (2026-12-21)

- Helyi források: a `raw.capture` 7 különböző artifactja ugyanahhoz a
  `fm:6503843` detail-kéréshez (55 859–63 211 byte dekomprimált) mind
  `player_statistics = null`, `shotmap = null`; a `data/statsinfo/2026/11/29/`
  feedben a `game-1989336.json` nem létezik. Ugyanígy nincs játékosadat a
  `~/Library/Application Support/FootballResearch/data` és az agent raw
  könyvtáraiban sem.
- Web: a `playerstats.football/fixture/incheon-united/gangwon/2026-11-29`
  JSON-LDje 18 játékoshoz tartalmaz szórványos metrikákat (pl. Mugoša 4 lövés /
  2 kapura, Choe 5 lövés / 3 kapura / 3 gól), **de csapatszinten ütközik** a
  kanonikus FotMob-adattal: labdabirtoklás 57/43 vs 52/48, összes lövés 11/12
  vs 10/8, vendég kapura lövés 4 vs 5. A pitchlabstats oldalnak nincs
  játékosstatisztikája; a FutWiz 403, a Sofascore API 403, az ESPN `kor.1`
  scoreboard HTTP 400, a footypulse HTTP 429.
- Döntés: **nem importáltuk** az ütköző, részleges adatot (nincs játékosidő,
  nincs hitelesíthető forrásazonosító a canonical player-entitásokhoz).
  A `fact.match_player_stats` 0 és `fact.match_shots` 0 tehát véglegesen
  dokumentált adathézag marad ezen a meccsen.

### 7.9 Duplikátumok tisztítása (2026-12-21, folytatás)

- Kiindulás (`integrity --from 2026-08-01 --to 2026-12-10`):
  duplikált kickoff **9**, duplikált fixture **20**, feloldatlan cross-source
  **4** → `FAIL (kemény integritási hiba)`.
- A 20 fixture-csoport mindegyike ugyanaz a csapatpár + ugyanazon eredmény
  (v1 `date_only` 08:00/12:00 vs research pontos kickoff); két párt több
  forrással is ellenőriztünk: Shafa 0–3 Sabah (2026-09-14 — Wikipedia
  2026–27 Sabah FC season, footzaro, scorelineoracle) és Sabah 2–0 Slavia
  Prague (2026-10-13 — ESPN gameId 401915436, BBC, Wikipedia). Ezután
  `footballctl dedupe fixtures --from 2026-08-01 --to 2027-06-30 --apply`:
  **20 csoport, 20 biztonságos pár, 20 merge, EXIT:0**. Ez a 9 azonos
  kickoffú párt is lefedte: `dedupe matches --date 2026-08-01 --to
  2026-12-31 --apply` már 0 párt talált.
- A maradék 4 feloldatlan cross-source pár mind UCL 3. selejtezőkör volt:
  Union SG 3–3 Bodø/Glimt és Olympiacos 0–0 NEC (08-04), illetve a
  visszavágók 08-11 (3–2, illetve 2–1). A research sor pontos kickoffal és
  a helyes `Champions League Qualification` versenyben szerepelt, a v1 sor
  12:00 `date_only` volt a `Champions League` alatt. Ellenőrzés: Wikipedia
  `2026–27 UEFA Champions League qualifying`, ESPN gameId 401898019,
  Olympiacos hivatalos oldal, scoretable.live, fbref. Négy `dedupe pair`,
  mindEXIT:0, research túlélővel.
- Záró mérés ugyanabban az ablakban:
  duplikált kickoff **0**, duplikált fixture **0**, feloldatlan cross-source
  **0**, azonos pár azonos pillanatban **0**, árva provenance 0, aktív ref
  meccs nélkül 0 → **verdict: OK**. A fennmaradó 6 „azonos pár azonos napon”
  jelzés mind NCAA **férfi vs női** egyetemi labdarúgás (Duquesne–Rhode
  Island, Longwood–USC Upstate, Grand Canyon–UNLV, Lipscomb–Stetson,
  Creighton–DePaul): külön gender-verseny, nem duplikátum, nem merge-eltük.
- `footballctl reverify --from 2026-08-01 --to 2026-12-10`: 46439 meccs,
  **0 hiba**. `dedupe fixtures` és `dedupe matches` dry-run: 0 csoport.
  Az ablakban 30 `match_dedupe_merge` audit sor és 30 `ops.dedupe_archive`
  sor (beleértve a 7.1/7.4-es párokat). Visszaállítás: az archív payloadok.

## 8. Négy további szelet (2026-12-21, felhasználói jóváhagyással)

### 8.1 K League 1 játékosstata — forráskeresés lezárva

Lásd 7.8: a FotMob 7 artifact-változata, a statsinfo feed, a helyi research és
agent raw könyvtárak, illetve a PitchLabStats/FutWiz/Sofascore/ESPN/footypulse
sem ad hiteles, nem ütköző játékosstatisztikát. Az egyetlen játékosadatokat
tartalmazó `playerstats.football` csapatadatai ütköznek a kanonikus FotMobbal
(57/43 vs 52/48 birtoklás, 11/12 vs 10/8 lövés, 4 vs 5 vendég kapura lövés),
ezért **nem importáltuk**. Végleges adathézag: `match_player_stats` 0,
`match_shots` 0.

### 8.2 Duplikátumok — a széles ablak is zöld

- Kiindulás: `integrity 2026-08-01..12-10` FAIL (kickoff 9, fixture 20,
  cross-source 4). Két pár többforrás-ellenőrzése: Shafa 0–3 Sabah (2026-09-14)
  és Sabah 2–0 Slavia Prague (2026-10-13) — Wikipedia, ESPN, BBC, footzaro.
- `dedupe fixtures --from 2026-08-01 --to 2027-06-30 --apply`: 20 csoport,
  20 merge; ez a 9 azonos kickoffú párt is lefedte.
- A 4 maradék cross-source pár mind UCL 3. selejtezőkör (Union SG–Bodø/Glimt
  3–3 / 3–2, Olympiacos–NEC 0–0 / 2–1, 08-04 és 08-11): research túlélő,
  pontos kickoff + `Champions League Qualification`; 4 `dedupe pair`, mind
  EXIT:0. Forrás: Wikipedia UCL qualifying, ESPN 401898019, Olympiacos
  hivatalos oldal, fbref, scoretable.live.
- Zárás: kickoff 0, fixture 0, cross-source 0, árva provenance 0, aktív ref
  meccs nélkül 0 → **verdict: OK**. A 6 maradék „azonos pár azonos napon”
  NCAA férfi/női soccer, nem duplikátum. 30 `match_dedupe_merge` audit sor.

### 8.3 Brazil Tirol-entitás

- `scripts/archive/2026-12/2026-12-21-brazil-tirol-team-create.sql` + rollback
  (policy `brazil-tirol-team-create-2026-12-21`, dry-run → apply, EXIT:0):
  új BR/male/senior `Tirol` entitás + alias; az `América Mineiro 1–1 Tirol`
  (2026-03-05) meccs átkötése az osztrák `Tirol U18`-ról. A v1 source-ref
  változatlan maradt, mert ugyanaz a ref 36 osztrák Jugendliga U18 meccset
  is jogosan hordoz. 3 audit sor; a meccs országa BR, eredménye 1–1.

### 8.4 Copa do Brasil — 50 hiányzó korai fordulómeccs

- Összehasonlítás: Wikipédia `2026 Copa do Brasil` 155 meccsfootballbox vs DB
  107 (a szezon-összevonás után). Teamnév-feloldás aliasokkal + kézi
  synonymsorral (pl. `Flamengo RJ ↔ Flamengo`, `Operário-PR ↔ Operário
  Ferroviário`, `América SE ↔ América de Propriá`); 2 klub nem volt a DB-ben:
  `Ji-Paraná` és `Vasco da Gama-AC` — új BR entitást kaptak.
- `scripts/archive/2026-12/2026-12-21-copa-do-brasil-early-rounds-fill.sql`
  + rollback (policy `copa-do-brasil-early-rounds-fill-2026-12-21`): 50 meccs
  (1–4. forduló, 2026-02-17..03-19), 50 eredmény, 50 CBF-link, 52 audit sor;
  BRT→UTC kickoff, `kickoff_precision='exact'`. Dry-run → apply, EXIT:0.
  Két meccset több forrással is ellenőriztünk: Baré 0–3 Madureira (Wikipedia,
  placar.com.br, footballnation, Transfermarkt) és CRB 6–0 Porto-BA
  (Wikipedia, CRB hivatalos, Sportsmole, Terra).
- Közben két v1 sor téves csapatkapcsolata miatt egy rossz `dedupe pair`-t
  végeztünk (a Caxias-visszavágót a Ji-Paraná–Pantanal sorba.merge-eltük).
  A téves merge-t az `ops.dedupe_archive` payloadjából visszaállítottuk
  (`match_dedupe_merge_undo` audit), a Caxias sort a helyes `Caxias do Sul`
  entitásra kötöttük, majd a helyes párra merge-eltük. Végeredmény:
  Ypiranga RS 2–0 Ji-Paraná és Caxias do Sul 0–1 Guarany de Bagé egy-egy sora
  maradt, pontos kickoffal. A rollback script a két v1 sort is visszaállítja.
- Záró állapot: a `2026` szezon **155 meccs** — pontosan megegyezik a
  Wikipédia 155 meccséből álló listával; `dedupe fixtures` Copa-szűréssel 0
  csoport; `integrity 2026-02-17..12-10`: **verdict OK**; `reverify`
  ugyanabban az ablakban: **77914 meccs, 0 hiba**.

### 8.5 Záró kapuk és visszaállítás

- `cargo fmt --all --check`, `cargo clippy --workspace --all-targets --
  -D warnings`, `cargo test --workspace -- --test-threads=1` (1008 passed),
  `./scripts/check-foundation.sh`: mind **exit 0** (a 8. szakaszban nem
  változott Rust-kód, csak SQL és checkpoint).
- Visszaállítás: a felsorolt rollback SQL-ek, a 30+ `ops.dedupe_archive`
  payload, illetve a `brazil-tirol` és `copa-early-rounds` audit sorok.

## 9. A két maradék pont lezárása (2026-12-21)

### 9.1 Bragantino-entitások egyesítése

- Két BR/male/senior entitás élt: `Bragantino`
  (`01a1ea25-af98-…`, reviewed aliasok `RB Bragantino`, `Red Bull Bragantino`,
  research ref `fm:109705`, ~975 meccs) és `Red Bull Bragantino`
  (`01a23aa7-8bf6-…`, kutatói ref `espn:6079`, **0 meccs**, 1 alias, 1 ref).
  A Wikipédia `2026 Copa do Brasil` és a csapat aliasai alapján ugyanaz a klub.
- `footballctl identity merge-team --from 01a23aa7-… --to 01a1ea25-… --via-alias
  ...` dry-run: meccsek 0, duplikált meccs 0, alias 1, ref 1, spell 0,
  tabella 0 → `--apply`: merge kész, EXIT:0. Az áldozat entitás
  `merged_into_id`a a túlélőre mutat; aktív ref összevont entitásra 0,
  meccs az áldozaton 0.
- Ellenőrzés: `integrity 2026-02-17..12-10` verdict **OK**; `dedupe fixtures
  --competition 'Copa do Brasil'` 0 csoport. Visszaállítás:
  `ops.entity_merge_archive` + az `identity_merge` audit esemény.

### 9.2 K League 1 játékosadatai — végső döntés

- A K League hivatalos oldal (`kleague.com/schedule.do?leagueId=1`) HTML-je
  csak SPA-váz, meccs-/játékosadat nélkül; a korábban ellenőrzött FotMob,
  statsinfo, research, ESPN, Sofascore, PitchLabStats, FutWiz és
  playerstats.football eredményei alapján hiteles, nem ütköző forrás nincs.
- Döntés: **nem írunk adatot**. A meccs (2026-11-29 Incheon–Gangwon)
  lineupja (40) és csapatstatja (8) megvan; `fact.match_player_stats` 0,
  `fact.match_shots` 0 — ez a végleges, dokumentált adathézag.

### 9.3 Záró kapu

- `integrity 2026-02-17..12-10`: verdict **OK**, exit 0; `dedupe fixtures
  (Copa do Brasil)`: 0 csoport. Új Rust-kód, build vagy daemon-telepítés
  ebben a szeletben nem volt, a futó `footballd` változatlan.
