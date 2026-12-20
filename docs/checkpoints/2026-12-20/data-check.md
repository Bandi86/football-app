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
