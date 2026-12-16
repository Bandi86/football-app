# Backend audit (2026-12-16)

Hatókör: a teljes Rust backend (domain, storage, ingest, identity,
verification, api, worker, prediction, kittybot, ai, footballd, footballctl).
Cél: kódszintű átvizsgálás, hibák javítása, teljesítmény és egyszerűsítés.

## 1. Crate-enkénti állapot

| Crate / bin | Megjegyzés |
|---|---|
| `domain` | Tiszta (DB/HTTP/fájl nélkül); identitás- és országkanonizálás; 0 clippy figyelmeztetés. |
| `storage` | Repository-k; SQL paraméterezett, a `format!` csak konstans oszlop/szűrő-töredéket illeszt be (nincs felhasználói interpoláció). Két gyorsítás (lásd 2.). |
| `ingest` | Forrásadapterek; a research adapter auditja külön dokumentumban (`2026-12-16-research-audit.md`). |
| `identity` | Linker/repair/review; tesztek zöldek, clippy tiszta. |
| `verification` | Szabálymotor és gate; clippy tiszta. |
| `api` | Minden üzleti handler `authorize`-olt (kivétel a szándékosan publikus `/v1/health` és `/openapi.json`); a hibaüzenetek tipizáltak. Új párhuzamosítás (lásd 3.). |
| `worker` | Scheduler/tick/lease/breaker; a `research` discovery 1440 perc, refresh 360 perc; nincs failed/nyitott breaker a méréskor. |
| `prediction`, `kittybot`, `ai` | Clippy tiszta, a meglévő tesztek zöldek. |
| `footballd` | Pool 16 kapcsolat, worker a serve előtt indul. |
| `footballctl` | `main.rs` 3 983 → 1 989 sor; dedupe/backfill/identity/worker/v1-import modulok. |

## 2. Teljesítményjavítások

1. `storage::repositories::team::fetch_teams` (`GET /v1/teams`):
   - előtte: a GROUP BY CTE rossz sor-becslése miatt 90 millió join-
     összehasonlítás, `EXPLAIN ANALYZE` 3 938 ms;
   - utána: UTC-határ + `idx_match_kickoff`, egysoros `jsonb_object_agg`
     aggregátum, logó csak a top 400 sorhoz → **83 ms** (47×), azonos találat;
   - teszt: `team_query` 2/2 (új ablak/gate-határ teszt).
2. `storage::repositories::worker::list_source_statuses` (`GET /v1/ops/status`):
   - a forrásonkénti 2 külön lekérdezés (7 forrás → 14 query) helyett egyetlen
     JOIN-os lekérdezés (policy + mai kísérlet + breaker);
   - teszt: `worker_repos` 24/24 (új összevonás-teszt).
3. `scripts/daily-check.sh`: SC2164 javítás, shellcheck 0 figyelmeztetés.

## 3. API párhuzamosítás (2026-12-16)

Az alábbi read-only handlerekben a független olvasások `tokio::join!`-nal
párhuzamosan futnak (a pool 16 kapcsolat), a válasz és a hibatípus változatlan:

- `GET /v1/day/{date}`: `fetch_day` + `fetch_day_gaps` + `refreshed_at` +
  `next_research_refresh_at` (4 → 1 várakozási lánc);
- `GET /v1/team/{id}`: részlet + meccsek + forma + következő + keret;
- `GET /v1/competition/{id}`: részlet + meccsek + tabella + csapatok + játékosok;
- `GET /v1/player/{id}`: részlet + tagságok + fellépések + statisztika + események;
- `GET /v1/ops/status`: számlálók + forrás-státuszok + integritás-riport.

Ellenőrzés: `cargo test -p football-api -- --test-threads=1` EXIT 0
(routes 10/10, search_contract 1/1, openapi + day_contract tesztek).

## 4. Talált, szándékosan nem módosított pontok

- `integrity::report_fast` a teljes `core.match` (1,2 M sor) feletti
  csoportosításokat futtat párhuzamosan; ezért az `ops/status` ~2,8–5,9 s.
  Indexelt/materializált gyorsítás migrációt vagy szemantikai döntést
  igényel — külön szelet, rollback-tervvel.
- 5 research-kapcsolt lejárt sor duplikátum/placeholder (lásd research audit);
  adatminőségi szelet, nem backend kódhiba.
- Production kérésfeldolgozási útvonalon nincs `unwrap/expect`; a 28 találat
  konstans dátum/idő vagy CLI-invariáns.

## 5. Kapu

A dokumentum commitja előtti teljes ellenőrzés:

- `cargo fmt --all --check` EXIT 0
- `cargo clippy --workspace --all-targets -- -D warnings` EXIT 0
- `cargo test --workspace -- --test-threads=1` EXIT 0 — 139 teszt-bináris,
  934 sikeres teszt, 0 bukás. (Egy korábbi futásban a
  `worker_loop::lock_connection_loss_stops_cycle_before_delayed_fetch_finishes`
  egyszer elbukott, izolált újrafuttatáskor és a teljes újrafuttatásban zöld:
  időzítés-érzékeny flake, a kódot nem érintette.)
