# Kitti Labor — „5 Best of” megvalósítási terv (2026-12-24)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Napi „5 Best of” stratégia a Kitti Laborban: 1,50–2,00 odds-sáv, valószínűség szerinti top 5 külön meccs, kombinált szelvény, napi és összesített sikerességi riporttal.

**Architecture:** Tiszta kiválasztó/pontozó modul (`kittybot::best_of`), külön `kitti_lab.best_of_run|ticket|leg` táblák (0058), napi worker-futás a meglévő laborablakkal, CLI backtest és `lab-report` szakasz.

**Tech Stack:** Rust, sqlx, PostgreSQL, chrono, CLI (`footballctl`).

**Spec:** `docs/superpowers/specs/2026-12-24-kitti-labor-best-of-5-design.md`

## Global Constraints

- Csak a 7 árazott piac: `1x2,ou,btts,dc,dnb,home_clean_sheet,away_clean_sheet`.
- Odds-sáv: `1.50 <= odds <= 2.00`; kalibrált valószínűség szerinti rangsor; meccsenként legfeljebb 1 láb; top 5 külön meccs; kevesebb mint 5-nél `no_ticket`.
- Lapos tét 1 egység/szelvény; kombinált odds a lábak szorzata; void láb 1,00; egy vesztes láb → vesztett szelvény.
- Core `kitti_bot.*` portfólió érintetlen; a labor nem ad fogadási tanácsot.
- Teszt-DB előbb, dev DB utána; minden új táblaszámhoz `scripts/db-check.sh` és `storage/tests/connection.rs` frissítendő.
- Magyar felhasználói szövegek; mért számok a kapukban.

## Review Focus

- Kevés jelölt (<5) vagy minden jelölt sávon kívül → nincs szelvény, de a nap `no_ticket` sora rögzül (nem tűnik el csendben).
- Egy meccsről több piac is a top 5 közé esne → csak a legvalószínűbb láb kerül be, a többi meccs nem kerülhet be kétszer.
- Void láb mellett is nyerhet a szelvény, de a kifizetés a nem-void lábak odds-szorzatával számol; mind void → 1,00.
- Hiányzó vagy nyitott eredmény → nyitott szelvény, nem hamis veszteség/nyerés.
- Ismételt napi futás/cli `--apply` ugyanarra a napra nem duplikál sort (verziónként és naponként egy ticket, runonként egy sor).

---

### Task 1: Tiszta modul és egységtesztek

**Files:**
- Create: `rust/crates/kittybot/src/best_of.rs`
- Modify: `rust/crates/kittybot/src/lib.rs`

**Interfaces:**
- `pub const LEGS_PER_TICKET: usize = 5; pub const MIN_ODDS: f64 = 1.5; pub const MAX_ODDS: f64 = 2.0; pub const STAKE: f64 = 1.0; pub const STRATEGY: &str = "best-of-5";`
- `BestOfCandidate { match_id, match_date, home, away, market, outcome, line, model_probability, odds, fair_probability, match_status, home_ft: Option<i16>, away_ft: Option<i16> }` metódusok: `probability()`, `edge()`, `in_odds_band()`.
- `enum LegResult { Open, Won, Lost, Void }` (`as_str`), `enum TicketStatus { Open, Won, Lost }` (`as_str`).
- `BestOfLeg { rank, match_id, home, away, market, outcome, line, odds, model_probability, probability, edge, result: LegResult, explanation }`.
- `BestOfTicket { match_date, legs, combined_odds, combined_probability, status, won_legs, lost_legs, void_legs, open_legs, payout: Option<f64>, profit: Option<f64> }`.
- `BestOfDay { match_date, candidates, eligible_matches, ticket: Option<BestOfTicket> }`.
- `BestOfSummary { days, no_ticket_days, tickets, won_tickets, lost_tickets, open_tickets, tips, tips_won, tips_lost, tips_void, staked, payout, profit, roi, hit_rate, ticket_hit_rate, avg_odds }`.
- `pub fn build_days(candidates: &[BestOfCandidate]) -> Vec<BestOfDay>`, `pub fn summarize(days: &[BestOfDay]) -> BestOfSummary`.

- [ ] **Step 1: Write failing unit tests** in `best_of.rs` `#[cfg(test)]`:
  - `top_five_distinct_matches_in_odds_band_ranked_by_calibrated_probability`: 6 matches; odds 1.49/2.01 excluded, 1.50/2.00 included; one match with two legs keeps higher calibrated probability; assert 5 legs sorted, combined odds/product.
  - `fewer_than_five_eligible_matches_has_no_ticket`: 4 matches → `ticket.is_none()`, `eligible_matches == 4`.
  - `one_lost_leg_loses_ticket_and_void_counts_one_odds`: 5 legs result 2:1 etc.; one lost → `Won? no`, `Lost`, payout 0, profit -1; all won except one void → won, payout = product of non-void odds; missing result → Open.
  - `summary_counts_leg_and_ticket_success`: mix of won/lost/no_ticket/open days; exact counters/rates/ROI.
- [ ] **Step 2: Run tests, expect compile/failure** `cargo test -p football-kittybot --lib best_of -- --test-threads=1`.
- [ ] **Step 3: Implement module**, export `pub mod best_of;` in `lib.rs`. Selection: group by `match_date`, filter `in_odds_band()`, sort candidates by `(match_id, market, outcome)`, per match best calibrated probability, sort winners by probability desc then `match_id`, take 5. Settlement via `football_prediction::market::settled`; void for `canceled|postponed|abandoned`; explanation strings in Hungarian; payout as spec.
- [ ] **Step 4: Run tests** expect all pass; `cargo fmt --all --check` + `cargo clippy -p football-kittybot --all-targets -- -D warnings` → 0.
- [ ] **Step 5: Commit** only the two files (`git add` explicitly).

### Task 2: Migráció és kapu-számok

**Files:**
- Create: `db/migrations/0058_kitti_lab_best_of.sql`
- Modify: `scripts/db-check.sh`, `rust/crates/storage/tests/connection.rs`, `rust/crates/storage/src/test_support.rs`

**Interfaces:**
- Táblák: `kitti_lab.best_of_run` (PK `run_date, model_version`), `kitti_lab.best_of_ticket` (PK id, UNIQUE `model_version, match_date`, CHECK status `no_ticket|open|won|lost`), `kitti_lab.best_of_leg` (PK `ticket_id, rank`, CHECK rank 1–5, FK ticket CASCADE, FK match).
- `best_of_run` mezők: `date_from, date_to, markets TEXT[], days, no_ticket_days, tickets, won_tickets, lost_tickets, open_tickets, tips, tips_won, tips_lost, tips_void, staked, payout, profit, roi, hit_rate, ticket_hit_rate, avg_odds, created_at`.
- `best_of_ticket`: `id, model_version, match_date, status, candidates, eligible_matches, legs, combined_odds NULL, combined_probability NULL, won_legs, lost_legs, void_legs, open_legs, stake NUMERIC(14,4) DEFAULT 1 CHECK = 1, payout NULL, profit NULL, computed_on, created_at`.
- `best_of_leg`: `ticket_id, rank, match_id, home, away, market, outcome, line, odds, model_probability, probability, edge, result CHECK open|won|lost|void, explanation`.
- `expected_tables=73` (70 + 3); connection assertion 73 with Hungarian explanation; test_support TRUNCATE list includes new tables.
- [ ] **Step 1: Write migration SQL** with comments and rollback notes in header (DROP TABLE ...).
- [ ] **Step 2: Update db-check/connection/test_support**.
- [ ] **Step 3: Verify test DB** `./scripts/db-reset.sh` then `./scripts/db-check.sh` → dev and test tables 73; `cargo test -p football-storage --test connection -- --test-threads=1` → pass.
- [ ] **Step 4: Commit**.

### Task 3: Betöltés, tárolás, integrációs teszt

**Files:**
- Create: `rust/crates/kittybot/src/best_of_repository.rs`, `rust/crates/kittybot/src/best_of_store.rs`
- Modify: `rust/crates/kittybot/src/lib.rs`, `rust/crates/kittybot/tests/lab_backtest.rs` cleanup list
- Create: `rust/crates/kittybot/tests/best_of_backtest.rs`

**Interfaces:**
- `BestOfReport { model_version, from, to, days: Vec<BestOfDay>, summary: BestOfSummary }`.
- `best_of_repository::run_backtest(pool, from, to, model_version, markets) -> Result<BestOfReport>`: betölti a predikciókat (bal join `core.match_result`, `kickoff_at` UTC nap, csapatnevek, `as_of <= kickoff`, `quality='ok'`, kanonikus vonalak) és a kickoff előtti utolsó árat (`analytics::prematch_market_samples` az adott napokra, fair `market::fair_probabilities`), majd `best_of::build_days` + `summarize`.
- `best_of_store::store_run(pool, run_date, &BestOfReport) -> Result<()>`: egy tranzakcióban törli az adott (`run_date, model_version`) run sort és a `date_from..date_to` tickets sorokat, majd beszúrja a run/ticket/leg sorokat.
- Olvasók: `latest_runs(pool) -> Vec<StoredBestOfRun>`, `recent_tickets(pool, model_version, from, to) -> Vec<StoredBestOfTicket>`, `ticket_legs(pool, ticket_id) -> Vec<StoredBestOfLeg>`, `run_exists(pool, run_date, model_version) -> Result<bool>`.
- Integrációs teszt seedel 2 napot, 6 meccset (5 nyert + 1 vesztes), predikciókat + oddsokat + eredményeket; ellenőrzi a top 5 kiválasztást, a kombinált szelvény veszteségét, a store/read visszaolvasást, az ismételt store idempotenciáját és hogy a `kitti_bot.*` táblák érintetlenek.
- [ ] **Step 1: Write failing integration test** `best_of_backtest.rs` (használja a `test_support` seed mintát és a lockos `test_pool`-t; cleanup `TRUNCATE ... kitti_lab.best_of_run, kitti_lab.best_of_ticket, kitti_lab.best_of_leg`).
- [ ] **Step 2: Run test** `cargo test -p football-kittybot --test best_of_backtest -- --test-threads=1` → fails.
- [ ] **Step 3: Implement repository + store** (SQL mezők a spec szerint; `Option` a hiányzó adatnál; minden DB-hiba kontextussal).
- [ ] **Step 4: Run test + lib tests** → pass; fmt/clippy.
- [ ] **Step 5: Commit**.

### Task 4: Napi worker-futás

**Files:**
- Create: `rust/crates/worker/src/best_of.rs`
- Modify: `rust/crates/worker/src/lib.rs`, `rust/crates/worker/src/runner.rs`
- Test: `rust/crates/worker/tests/lab_schedule.rs` (vagy új `best_of_schedule.rs`)

**Interfaces:**
- `pub async fn maybe_run(pool: &PgPool, now: DateTime<Utc>) -> anyhow::Result<BestOfOutcome>`: `LabConfig::from_env()` alapján; letiltva/`at` előtt nem fut; a `window(&cfg, now)` ablaka; verziók: `cfg.model_version` vagy `production_model_versions_in_window`; a már meglévő `run_exists(run_date, version)` verziók kimaradnak; a többire `run_backtest` + `store_run`; hiba esetén saját `FailureThrottle` (60 perc).
- `pub fn versions_to_run(versions: &[String], present: &[String]) -> Vec<String>` tiszta helper.
- `runner.rs`: a `lab::maybe_run` után `crate::best_of::maybe_run` hívása, hiba csak `warn`.
- [ ] **Step 1: Write failing test** a `versions_to_run`/`BestOfOutcome` viselkedésre (present verzió kimarad, hiányzó pótlódik).
- [ ] **Step 2: Run test fails.**
- [ ] **Step 3: Implement worker modul + runner bekötés.**
- [ ] **Step 4: `cargo test -p football-worker --test lab_schedule -- --test-threads=1` (és új teszt) + fmt/clippy** → pass.
- [ ] **Step 5: Commit**.

### Task 5: CLI backtest, `lab-report` szakasz, dokumentáció

**Files:**
- Modify: `rust/bins/footballctl/src/main.rs`
- Modify: `docs/operations/kitti-labor.md`, `docs/checkpoints/2026-12-24/checkpoint.md`

**Interfaces:**
- `KittyBotAction::BestOf { from, to, model_version: Option<String>, apply: bool, run_date: Option<NaiveDate>, details: bool }`; kiírja a napi sorokat (dátum, jelöltek, sávos meccsek, tipp-találat, szelvény státusz/odds/payout/profit) és az összesítést; `--details` a lábakat is; `--apply` a `best_of_store::store_run`-t hívja (alap `run_date`: mai helyi nap).
- `lab-report` új szakasz: `best_of_store::latest_runs` + verziönként a legutóbbi `--days` nap ticketjei (`recent_tickets`) és az összesítő sor.
- Doksi: új stratégia leírása, futtatás, riport, migráció visszaállítás.
- [ ] **Step 1: Implement CLI** (fordítás előbb bukik, mint a hiányzó store miatt nincs — a store már kész).
- [ ] **Step 2: `cargo test -p footballctl` (ha van) + `cargo build -p footballctl` + fmt/clippy.**
- [ ] **Step 3: Commit.**

### Task 6: Ellenőrzés, éles backtest, migráció

- [ ] `./scripts/db-reset.sh` (test DB) → `./scripts/db-check.sh` exit 0 (73 tábla).
- [ ] `cargo fmt --all --check`; `cargo clippy --workspace --all-targets -- -D warnings`; `cargo test -p football-kittybot -- --test-threads=1`; `cargo test -p football-worker -- --test-threads=1`; `cargo test -p football-storage --test connection -- --test-threads=1`.
- [ ] Dev DB migráció: `footballctl migrate` (vagy a frissen buildelt bináris) → dev 73 tábla, `db-check` zöld.
- [ ] Éles backtest a dev adatokon (`footballctl kitty-bot best-of --from ... --to ... --details`), az eredmény (napi sorok + összesítés) a zárásban; opcionálisan `--apply` a mai `run_date`-del vagy tegnapival.
- [ ] `footballctl kitty-bot lab-report --days 3` ellenőrzés a tárolt sorokkal.
- [ ] Daemon: ha a build és telepítés engedélyezett/lehetséges, `cargo build -p footballd --features obscura` + `install-footballd-agent.sh`; különben a bináris újraépítése és a következő automatikus futás ellenőrzése a zárójelentésben nyitottként szerepel.
- [ ] Checkpoint frissítése, commit (csak a saját fájlok).
