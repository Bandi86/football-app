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

## 2. Mappák és fájlok rendezése — KÉSZ

Kiinduló számok:

- Gyökér: csak a szükséges belépő fájlok (`.env.example`, `.gitignore`,
  `AGENTS.md`, `README.md`, `rust-toolchain.toml`) — rendben.
- `scripts/`: 204 fájl laposan (147 SQL, 32 shell, 14 Python, 6 Swift).
- `docs/`: 213 fájl; 2 gyökér-dokumentum.
- Törékeny pontok: CI és a launchd agentek konkrét scriptutakat használnak;
  a dokumentációkban 185 scriptútvonal-hivatkozás volt.

Elvégzett szeletek:

- [x] 2a: `scripts/` kategorizálása: az állandó eszközök (38 fájl + `archive/`
      mappa) a `scripts/` gyökerében maradtak; a 167 dátumozott egyszeri
      artefaktum (`corrections-*`, `rollback-*`, `check-*`, `run-*`,
      `replay-*`, `audit-*`, `verify-*`, `referee-bootstrap-*`,
      `.obsolete`, `verify-laliga2-uy-merge.sql`) a
      `scripts/archive/2026-11/` és `scripts/archive/2026-12/` alá került
      (`git mv`), minden hivatkozás frissítve (168 fájl).
      Ellenőrzés: archív scriptek belső hivatkozásai 0 hibásak; a maradó
      hiányzó `scripts/...` hivatkozások (14 db) történelmi tervek, külső
      research/v1 scriptek vagy szándékos példák, nem futó útvonalak.
- [x] 2b: `docs/` rendezése:
      `docs/ORA-LEFEDETTSEG-2026-12-04.md` → `docs/research/2026-12-04-adatlefedettseg.md`;
      `docs/v1-project-offboarding-2026-12-04.md` → `docs/decisions/2026-12-04-v1-project-offboarding.md`;
      a hivatkozások frissítve. A korábban hiányzónak jelzett scriptek
      (`check-toolchain.sh`, `run-footballd.sh`, `team_dup_groups.py`,
      `probe_obscura_transport.py`) vagy törölt/átalakított v2-eszközök,
      vagy külső (research/v1) scriptek, vagy tervezett, meg nem valósított
      fájlok — hibás futó hivatkozás nincs.
- [x] 2c: gyökér és helyi fájlok: a gitignore-olt, regenerálható
      gyorsítótárak törölve (felhasználói jóváhagyással): `rust/target`
      (17 GB), `apps/.build` (282 MB), generált `apps/FootballApp.xcodeproj`.
      A szabad lemezterület 9,2 GiB → 26 GiB. `backups/`, `data/`, `notes/`
      érintetlen; a futó daemon a saját agent-binárjét használja, nem a
      törölt targetet.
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
