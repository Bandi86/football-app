# Rendezési és refaktor terv (2026-12-16)

Állapot: folyamatban. Munkák a `chore/rendezes-2026-12-16` ágon, a `main`
(`bdc0730`) tetejéről. Cél: tiszta, karbantartható repository és napi működés,
majd a 6. pontban egy tiszta új ág a teljes app-reformhoz.

## 1. Git branch rendezés — KÉSZ

- [x] A HEAD-be beépült helyi és távoli branchek törlése (7 helyi, 21 távoli;
      a `main` és az aktív `chore/rendezes-2026-12-16` maradt).
- [x] `main` fast-forward a HEAD-re (`bdc0730`) és push `origin/main`-re.
- [x] `origin/main` = `main` = `bdc0730`; `git fetch --prune` után csak ez a
      két ág létezik (helyi `main` + `chore/rendezes-2026-12-16`, távoli `main`).
- [x] Az untracked `scripts/v2-imports.sh` a `bdc0730` commitban a repóban van
      (időközben, külső lépésként került be; tartalma ellenőrizve, titok nincs benne).
- [ ] Branch-stratégia a 6. ponthoz: rövid életű `feat/` ágak a `main`-ről,
      zöld kapu után merge/push, beépült ág azonnal törölve.

## 2. Mappák és fájlok rendezése — FELMÉRÉS

Kiinduló számok:

- Gyökér: csak a szükséges belépő fájlok (`.env.example`, `.gitignore`,
  `AGENTS.md`, `README.md`, `rust-toolchain.toml`) — rendben.
- `scripts/`: 204 fájl laposan (147 SQL, 32 shell, 14 Python, 6 Swift).
  Ebből 98 `corrections-*`, 25 `rollback-*`, 28 `check-*`, 9 `run-*`,
  4 `replay-*`, 4 `audit-*`, 2 `verify-*`, 2 `.obsolete`.
- `docs/`: 213 fájl; 2 kifejezetten régi, dátumozott gyökér-dokumentum
  (`2026-12-04-adatlefedettseg.md`, `2026-12-04-v1-project-offboarding.md`).
- `docs/superpowers/plans/`: 79 fájl, `specs/`: 27 fájl.
- Törékeny pontok: CI (`.github/workflows/ci.yml`) és a launchd agentek
  (`~/Library/LaunchAgents/hu.bandi86.football.v2.plist`) konkrét scriptutakat
  használnak; a dokumentációkban 185 scriptútvonal-hivatkozás van.
- Néhány dokumentált scriptútvonal nem létezik (`check-toolchain.sh`,
  `collect-only.sh`, `run-footballd.sh`, `swift-env.sh`, `team_dup_groups.py`,
  `probe_obscura_transport.py`) — a következő szeletben ellenőrizni kell.

Tervezett szeletek:

- [ ] 2a: `scripts/` kategorizálása: állandó eszközök a `scripts/` gyökerében,
      a dátumozott egyszeri adatjavító/ellenőrző/rollback artefaktumok
      év-hónap mappákba (`scripts/fixes/2026-12/` stb.); minden hivatkozás
      frissítése, elavult/hiányzó hivatkozások jelölése.
- [ ] 2b: `docs/` rendezése: a két gyökér-dokumentum besorolása, elavult
      dokumentumok jelölése (tartalom törlése nélkül), index/olvasmányrend.
- [ ] 2c: gyökér és ignorált fájlok ellenőrzése, generált/ideiglenes
      maradványok listázása (törlés csak külön jóváhagyással).

## 3. Egyszerűsítés, refactor, kódjavítás, gyorsítás — TERVEZÉS

- [ ] 3a: statikus felmérés: clippy, halott kód, duplikált helperek, nagy
      függvények, ismétlődő SQL.
- [ ] 3b: konkrét, tesztelt szeletek (kis, visszafordítható változtatások).
- [ ] 3c: teljesítmény-mérések a kritikus olvasási utakon (napi feed, ops
      státusz, integritás) változás előtt/után.

## 4. Research rész felülvizsgálata — TERVEZÉS

- [ ] 4a: a research források, adapterek, integrációs pontok és dokumentáció
      feltérképezése.
- [ ] 4b: hibák, hiányok pótlása, bővítés tesztekkel.

## 5. Backend átnézése — TERVEZÉS

- [ ] 5a: crate-enkénti audit (domain, storage, ingest, identity, verification,
      api, worker, prediction, kittybot, ai) és hibakezelés.
- [ ] 5b: javítás, bővítés, gyorsítás, teljes Rust kapu.

## 6. Felkészülés a teljes app-reformra — TERVEZÉS

- [ ] 6a: tiszta új branch a `main`-ről, kiinduló állapot rögzítése.
- [ ] 6b: reform-specifikáció és szelet-terv.
