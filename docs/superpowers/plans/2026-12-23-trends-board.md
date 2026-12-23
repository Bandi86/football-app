# Trend-tábla implementációs terv

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans.

**Goal:** `GET /v1/trends` read-only streak board a kanonikus meccs-adatból.

**Architecture:** A storage új `trends` repója tölti be a következő napokban
játszó csapatok utolsó `window` lezárt meccsét, tiszta függvénnyel számolja a
táblákat; az API-route csak validál, hív és JSON-t ad. A kliens következő
szeletben kap nézetet.

**Tech Stack:** Rust, axum, sqlx, PostgreSQL, utoipa.

**Spec:** `docs/superpowers/specs/2026-12-23-trends-board-design.md`

## Global Constraints

- Minden időpont UTC; a naphatár Europe/Budapest.
- Hiányzó adat `null`/kimarad, soha nem 0; a félidős hiány `known < sample`.
- Production kódban nincs `unwrap()`/`expect()`.
- Minden új végpont OpenAPI-dokumentált és teszttel fedett.
- Adatbázis-séma és migráció nem változik.

## Review Focus

- Hiányzó félidőeredmény ne törje meg a sorozatot, de `known < sample` jelezze.
- A `date` utáni / ablakon kívüli meccs ne számítson bele; a `date` napján
  későbbi `scheduled` meccs viszont legyen „következő meccs”.
- Döntetlen és vereség ne számítson győzelemnek; a `validity != 'valid'` és az
  `awarded` kimaradjon.

---

### Task 1: Storage `trends` repó

**Files:**
- Create: `rust/crates/storage/src/repositories/trends.rs`
- Modify: `rust/crates/storage/src/repositories/mod.rs`

**Interfaces:**
- `pub async fn fetch_trends(pool: &PgPool, query: &TrendsQuery) -> Result<TrendsResponse>`
- `pub struct TrendsQuery { pub date: NaiveDate, pub window: i32, pub days: i32, pub limit: i64, pub competition_id: Option<Uuid> }`
- `TrendsResponse`, `TrendBoard`, `TrendRow` (ToSchema + serde + Deserialize).

- [ ] Teszt a modulban (`#[cfg(test)]`): tiszta sorozat-számítás (W/D/L,
      over/under, btts, clean sheet, HT hiány, HT/FT).
- [ ] SQL betöltés + táblák építése, rendezés, limit.
- [ ] `mod.rs` export.

### Task 2: API route + OpenAPI

**Files:**
- Create: `rust/crates/api/src/routes/trends.rs`
- Modify: `rust/crates/api/src/routes/mod.rs`, `rust/crates/api/src/lib.rs`,
  `rust/crates/api/src/openapi.rs`, `rust/crates/api/tests/openapi.rs`

**Interfaces:** `GET /v1/trends?date=&window=&days=&limit=&competition_id=`,
`Scope::Read`.

- [ ] Route validál (400 hibás dátum/paraméter), 401 token nélkül.
- [ ] OpenAPI path + sémák; útvonalszám 48 → 49.

### Task 3: Integrációs tesztek + kapu

**Files:**
- Create: `rust/crates/api/tests/trends.rs`

- [ ] Seedelt DB: as-of cutoff, jövőbeli meccs, HT hiány, rendezés, limit,
      competition szűrő, 401/400.
- [ ] `cargo fmt --all --check`, `cargo clippy -p football-storage -p football-api
      --all-targets -- -D warnings`, `cargo test -p football-storage -p football-api -- --test-threads=1`.
- [ ] Élő hívás a dev DB ellen, válaszidő mérése.

### Task 4: Checkpoint + commit

- [ ] Checkpoint szakasz a `docs/checkpoints/2026-12-23/checkpoint.md` végén.
- [ ] Commit a szelet fájljaira (az untracked SQL-ek nem kerülnek bele).
