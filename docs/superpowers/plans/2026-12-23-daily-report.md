# Napi részletes áttekintő — implementációs terv

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans.

**Goal:** napi teljes meccs- és piac-áttekintő API JSON-ban + generált HTML-fájlban,
workerrel napközben frissítve.

**Architecture:** `storage::repositories::daily_report` építi a riportmodellt
(meccsek, modell-, Forebet- és odds-adatok, de-vig, Átlag %, rendezés);
`daily_report_html` bőrli ki HTML-be; az API csak olvas, a worker/CLI ír fájlt.

**Tech Stack:** Rust, axum, sqlx, PostgreSQL, utoipa, worker tick.

**Spec:** `docs/superpowers/specs/2026-12-23-daily-report-design.md`

## Global Constraints

- Minden időpont UTC; a nap és a megjelenített óra Europe/Budapest.
- Hiányzó adat JSON-ban `null`, HTML-ben `–`; soha nem 0.
- Nincs `unwrap()`/`expect()` production úton; nincs generált fájl a repóban.
- API read-only; a HTML-fájlt csak a worker és a CLI írja, atomikusan.

## Review Focus

- A `-bt-` backtest modellverziók ne szivárogjanak be.
- Több könyvárusnál a fair % koherens snapshotból jöjjön, ne vegyes legjobb árakból.
- A hibás Forebet `prob_split` és a nyers odds-market nevek ne torzítsák a sorokat.
- A HTML textje escape-elve legyen; az üres nap és a hiányzó adat is szépen jelenjen meg.

---

### Task 1: Storage riportmodell

**Files:** Create `rust/crates/storage/src/repositories/daily_report.rs`, modify `repositories/mod.rs`
- DTO-k (`DailyReport`, `DailyReportCoverage`, `DailyReportMatch`,
  `DailyReportBoard`, `DailyReportBoardRow`) ToSchema-val.
- Fő táblák konstanslista (41 board), piac-kulcs leképezések,
  `avg_pct`, `fair_probabilities`, `fetch_daily_report(&PgPool, NaiveDate)`.
- Unit tesztek: kulcsleképezés, de-vig, átlag, rendezés.

### Task 2: HTML renderer

**Files:** Create `rust/crates/storage/src/repositories/daily_report_html.rs`
- `render_html(&DailyReport) -> String`, `write_report_html(&Path, &DailyReport)`.
- Unit teszt: escape, fő/extra szekció, hiány `–`.

### Task 3: API + OpenAPI + teszt

**Files:** Create `rust/crates/api/src/routes/daily_report.rs`,
`rust/crates/api/tests/daily_report.rs`; modify `api/src/lib.rs`, `routes/mod.rs`,
`openapi.rs`, `tests/openapi.rs`
- `GET /v1/report/daily/{date}`, read scope, 400/401, OpenAPI 51 útvonal.
- Seedelt integrációs teszt: modell + Forebet + két odds-forrás,
  Átlag %, fair %, legjobb odds, rendezés, lefedettség, extra szekció.

### Task 4: Worker + CLI + dokumentáció

**Files:** Create `rust/crates/worker/src/daily_report.rs`; modify
`worker/src/lib.rs`, `worker/src/runner.rs`, `rust/bins/footballctl/src/main.rs`,
`docs/checkpoints/2026-12-23/checkpoint.md`, `README.md`
- Worker: 08/12/16 Budapest, fájl-mtime őr, atomikus írás, hiba nem állítja meg a ticket.
- CLI: `footballctl daily-report --date YYYY-MM-DD [--out PATH]`.
- Éles próba a dev DB-n: riportfájl létrejötte, méret, tartalom ellenőrzése.
