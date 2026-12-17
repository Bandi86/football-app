# 2026-12-17 — Napi checkpoint

## 1. Induló állapot

- Git: `main` @ `6a9c5d7`; daemon futott, API 200, de az `/v1/ops/status`
  integritás verdikt **FAIL** volt (1 feloldatlan cross-competition duplikátum,
  3 pending review, 2540 withheld gate).
- Audit szerint 12 nyitott javítási pont: P0 integritás/review/gate-ek,
  Segunda Federación extra entitások, 49 nullid mismatch, 211 stale scheduled,
  hiányzó fixture-ök, forrás team-ID nemi konfliktusok, vegyes tisztítás,
  team-stats backfill, logóhiány, research link/xG/UI.

## 2. Végrehajtott szeletek

- [x] P0-1 Mineros Potosi–ABB: Bolivian Liga Pro/Rel competition merge +
  dedupe pair; integritás FAIL → OK.
- [x] P0-2 3 pending ESPN review: Lion City Sailors, CD FAS, Rajasthan United
  team-merge + approve; pending review 3 → 0.
- [x] P0-3 19 elavult DUPLICATE_NATURAL_KEY + 4 üres gate reverify-val
  eltűnt; 4 régi source_conflict issue lezárva; withheld 2540 → 2516.
- [x] P1-4 Segunda Federación 5×18 csapat + Liga MX Femenil XX gyűjtőverseny
  és női csapatok tisztítása; 0 azonos versenyű duplikátum; Linares 12
  Primera B CL sor editorial hold alatt.
- [x] P1-5 49 nullid sor: 7 rendezve, 42 dokumentált diszpozíció
  (`ops.audit_20261217_nullid_disposition`).
- [x] P1-8 forrás team-ID nemi konfliktusok: 362 audit sor rögzítve;
  research/tipplap adapter context derivation javítva + tesztek (91 zöld).
- [x] P1-9 üres szellemversenyek: LaLiga EA Sports és Copa de la Reina Women
  merge, Primera División Femenina üres 2026/27 szezon törölve; 161 → 159
  üres szezon. 6 tipplap quarantined slot dokumentálva.
- [x] P2-10 2026-11-21..30 team_statistics backfill a nyers objektumtárból:
  170 meccs / 8437 sor.
- [x] P2-12 research link dry-run dokumentálva (6791 nincs pár); logó exact
  dry-run 0 jelölt; xG és UI manuális ellenőrzés nyitott.
- [ ] P1-6 211 stale scheduled: forrásadat-hiány, tárolt eredmény nélkül nem
  javítható.
- [ ] P1-7 hiányzó fixture-ök (LaLiga 2 25, Primera Fed 53, League One 1):
  forrásadat-hiány.
- [x] P2-10 kiegészítés: a teljes 2026-08..12 raw detail készletből 14 319
  meccs / 753 883 team_statistics sor backfilltelve; a team_stats_import most
  a FotMob `_fm` fájlokat is olvassa (integrációs teszt zöld).
- [x] P2-11 kiegészítés: 4 286 csapat- és 9 versenylogó importálva a v1
  assets-manifestekből; 2026/27 logó nélküli csapatok 4 641 → 3 919.
- [x] P1-6 backfill próba: 2026-12-13 hálózati backfill lefutott, a 82 stale
  meccs változatlan; a források ezekre nem szolgáltatnak eredményt.
- [ ] P1-6 211 stale scheduled, P1-7 hiányzó fixture-ök és a Primera
  Federación team_statistics továbbra is forrásadat-hiány.

## 3. Ellenőrzés

- `footballctl integrity`: **OK — de ADATHIÁNY** (hard hiba 0; stale 211;
  withheld 2516; failed job 0; breaker 0).
- `/v1/health`, `/v1/day/2026-12-17`, `/v1/ops/status`: 200; ops verdict OK.
- `cargo fmt --all --check`: OK.
- `cargo test -p football-ingest --lib`: 91 passed / 0 failed.
- `cargo test -p footballctl --test team_stats_import`: 1 passed / 0 failed.
- `cargo clippy -p football-ingest --all-targets -- -D warnings`: OK.
- `cargo clippy -p footballctl --all-targets -- -D warnings`: OK.
- Teljes workspace kapu: külső, párhuzamosan módosított
  `crates/api/tests/issues_contract.rs` miatt piros; nem a mi szeletünk.

## 4. Következő döntési pont

- Forrás-újragyűjtés (hálózati backfill) engedélyezése a 211 stale scheduled
  és a hiányzó fixture-ök pótlására; hálózat nélkül ezek nem javíthatók.
- A külső, párhuzamos API/UI módosítások lezárása után a teljes workspace
  kapu újrafuttatása.
