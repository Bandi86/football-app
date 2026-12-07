# 2026-12-07 — checkpoint

## Induló állapot (mért)

- Branch: `feat/v1-gapfill-2026-08-elott`; utolsó commit `91460d2` (2026-12-06 09:17).
- Working tree: 26 módosított fájl (+1762/−188), összesen 94 git-bejegyzés (köztük
  untracked artifactok, korrekciós scriptek, 12-01…12-03 checkpointok).
- Kapu a jelenlegi fán: `cargo fmt --all --check` **0**, `cargo clippy --workspace
  --all-targets -- -D warnings` **0**, `cargo test --workspace --no-fail-fast
  -- --test-threads=1` (a `.env` betöltésével) **TEST_EXIT=0**.
- Legutóbbi checkpoint: 2026-12-03. A README állapotsora 2026-11-29-i (elavult).
- `footballctl integrity --from 2026-11-29 --to 2026-12-07`: duplikált kickoff 0,
  duplikált fixture 0, feloldatlan cross-source 0, **lejárt scheduled eredmény
  nélkül 234**, **lezárt eredmény nélkül 806**, azonos csapatpár azonos
  pillanatban 0, azonos napon 0, árva provenance 0, aktív ref összevont entitásra 0,
  függő review 10365, withheld gate 1051, failed job 2, nyitott breaker 0 →
  **verdict OK, de ADATHIÁNY**.
- Daemon fut (launchd `hu.bandi86.football.v2`, PID 912); az app fut.
- Nem ez a szelet: a v1 átállás (párhuzamos munka), a VoiceOver-felolvasás.

## Szelet 1: női csapat-entitások

- [x] Kiindulás mérése: **7** meccs nélküli női entitás; **128** `(W)`/Women nevű
  csapat `male/senior` kontextussal (a durva ILIKE-os mérés 103-at adott, a token-alapú
  pontosabb: `W`, `Women`, `Womens`, `női`, `Female` önálló tokenként); **5** névvariáns
  pár: `Australia (W)`, `Colombia (W)`, `Denmark Women`/`Denmark (W)`,
  `Elfsborg W`/`Elfsborg (W)`, `FC Juarez W`/`FC Juárez (W)`.
- [x] Gyökér-javítás: `team_with_name_markers` a canonicalize-ban a linker és a tárolás
  előtt egyesíti a forrás-kontextust a csapatnév markereivel (`merge_name_markers`).
  Új teszt: `team_name_markers_override_the_source_context`;
  `cargo test -p football-ingest --lib canonicalize::` **11/11**, fmt 0, clippy 0.
- [x] Backfill: `scripts/corrections-2026-12-07-women-team-context.sql` (tranzakciós,
  idempotens, auditált). Dry-run (`BEGIN…ROLLBACK`): maradék ellentmondás 0.
  Apply: **128 sor**, **128** `team_context_correction` audit-sor; maradék 0.
  Eloszlás: `female/women` 1252 → **1380**, `male/senior` 10372 → **10244**.
- [x] Ország-korrekció: `scripts/corrections-2026-12-07-women-national-xx-country.sql`
  (**2 sor**: `Australia (W)` XX→AU, `Colombia (W)` XX→CO; 2 audit). Dry-run egyezik.
- [x] Merge (`identity merge-team --apply`): 5 pár, meccsek 1+0+1+1+1.
  2 szigorú név-egyezés (Australia, Colombia), 3 alias-variáns
  (Denmark, Elfsborg, FC Juárez, bizonyíték-szöveggel). Utána mindnél 0 duplikált meccs.
- [x] Ellenőrzés: `identity duplicates` → **nincs duplikált csapat-entitás**; foldolt női
  névcsoport **0**; `integrity 2026-11-29…12-07` változatlan (0 dup fixture/kickoff/
  cross-source, 0 azonos csapatpár); `/v1/day/2026-10-09` Germany (W)–Australia (W) 4–2
  egyszer; `/v1/day/2026-12-05` Denmark (W)–Zambia 9–0 egyszer.
- [!] Maradt **6** meccs nélküli női entitás (Beleza (W), C-Osaka (W), CE Europa (W),
  Celta Vigo Feminino (W), Saitama (W), Steinkjer (W)) — törlésükre nincs auditált út,
  külön döntés.
- [!] A **2** `female/youth` sort a backfill szándékosan nem érintette (a youth ág ott
  valós lehet).

## Szelet 2: lejárt forrás-hiányok

- [x] Bontás (`integrity 2026-11-29…12-07`, 234 lejárt `scheduled` eredmény nélkül):
  **6** esetben a legfrissebb megfigyelés terminus státuszú **eredménnyel** (pipeline-hiba),
  **217** esetben a legfrissebb megfigyelés is `scheduled`, **11** esetben nincs megfigyelés.
- [x] Forrás-bontás a 234-ből: `v1-import` 123 (ebből 97 kezdés utáni megfigyelés),
  `research` 72 (53), `tipplap` 20 (0), `openfoot` 8 (0), nincs megfigyelés 11.
  A v1/research soroknál a forrás a kezdés után is nyitottat ad → forrás-oldali hiány.
- [x] A 806 lezárt, eredmény nélküli sor osztályozása: 174 `finished`, 632 `awarded`;
  **egyiknél sincs** tárolt terminus megfigyelés eredménnyel → forráshiány (a v1-es
  párhuzamos munka területe), nem pipeline-hiba.
- [x] Gyökérok (a 6 eset maradékaként, DB-szinten **21** érintett meccs): a
  provenance-kiválasztás a legfrissebb megfigyelést jelöli ki, de a státusz/eredmény
  merge a **futás payloadjából** számol. Elavult envelope újrajátszásakor a kettő
  szétválik: a sor `scheduled` marad, miközben a terminus megfigyelés (eredménnyel)
  már tárolva van. Példa: Canon Sportif–Aigle Moungo (12-02), a forrás 12-03 18:05
  óta `finished 1–0`.
- [x] Javítás (S262, `rust/crates/ingest/src/canonicalize.rs`): ha a kanonikus sor
  nyitott, a payload nyitott, de a forrás-kulcs legfrissebb eredményes terminus
  megfigyelése lezárt, akkor a státusz/eredmény abból számol (a merge-szabály
  döntőbíró marad, terminálisból nyitottba nincs visszalépés). A snapshot is az
  effektív státuszt hordozza.
- [x] Teszt-igazolás: unit `stored_result_requires_both_full_time_sides` zöld
  (`cargo test -p football-ingest --lib canonicalize::` **12/12**); integráció
  `stale_scheduled_payload_does_not_lose_the_stored_terminal_result` zöld
  (`canonicalize_fixture` **10/10**, `--test-threads=1`; enélkül a test_pool advisory
  lockja miatt a bináris tesztek holtpontra futnak).

- [x] Adat-helyreállítás: `scripts/corrections-2026-12-07-stale-terminal-results.sql`
  (tranzakciós, idempotens, auditált; a tárolt terminus megfigyelésből állítja vissza a
  státuszt/eredményt és a status/result provenance-kijelölést). Dry-run: **21** cél,
  0 maradék; apply: **21** sor + **21** `match_result_from_observation` audit, a
  script záró ellenőrzése **0** maradék.
- [x] `footballctl reverify --from 2026-11-21 --to 2026-12-06`: **6212 meccs, 0 hiba**;
  gate-állapotok: 2813 `verified_publish`, 3396 `provisional_publish`, 3 `withheld`.
- [x] Ellenőrzés: `/v1/day/2026-12-02` Canon Sportif–Aigle Moungo **finished 1–0**,
  `provisional_publish`; `integrity 2026-11-21…12-07` after: 0 duplikált kickoff/fixture,
  0 feloldatlan cross-source, 0 azonos csapatpár, 0 árva provenance.
- [!] A reverify 3 withheld-et hagyott a tartományban: Čelik Zenica–BSK Banja Luka
  (`01a21bb3-…`, canceled + eredmény) és Singapore W–Bangladesh Women
  (`01a2305b-…`, canceled + eredmény) → `RESULT_STATUS_INVARIANT`; Chanmari–Mohammedan
  (`01a2304d-…`, awarded, eredmény nélkül) → `MATCH_RESULT_REQUIRED`. Külön kis szeletek.

## Szelet 3: dedupe a leállított placeholderbe olvaszt (S263)

- [x] Mért esetek: Čelik Zenica–BSK Banja Luka (`01a21bb3-…`) és Singapore W–
  Bangladesh Women (`01a2305b-…`): S229 leállította őket duplikátum-vesztesként, majd
  a S37e autó-dedupe **beléjük** olvasztotta a győztest. A sor `canceled` +
  `duplicate_placeholder` maradt, de eredményt és aktív forrás-refeket hordoz →
  `RESULT_STATUS_INVARIANT` withheld.
- [x] Kód: a `merge_duplicate` (6b lépés) a merge után helyreállítja a túlélőt, ha az
  leállított placeholder volt: átveszi az áldozat státuszát, törli a jelölőt.
  Teszt: `merge_restores_a_canceled_placeholder_survivor`; `dedupe_merge` **7/7**,
  fmt 0, clippy 0.
- [x] Adat: `scripts/corrections-2026-12-07-withheld-canceled-rows.sql`:
  Singapore W sor → `finished`, placeholder false (a két forrás 1-5-e marad);
  Čelik hub → a rajta maradt 1-0 eredmény törlése (a 11-28-i testvérsor hordozza).
- [!] A script audit-ága `FOR UPDATE` CTE + literál WHERE mellett 0 sort adott,
  miközben az adatváltozás megtörtént → a hiányzó 2 audit-sort külön pótoltam
  (`match_status_correction`, `duplicate_fixture_result_clear`); a scriptet
  úgy javítottam, hogy az ágak a `before` CTE-re joinoljanak. Tanulság: audit-szám
  minden adat-javítás után ellenőrizendő, a COMMIT csak utána jöhet.
- [ ] `footballctl reverify --from 2026-11-27 --to 2026-12-01` újraszámolás után a
  withheld-ek ellenőrzése.

- [x] Teljes workspace kapu a mai változásokkal: `cargo fmt --all --check` **0**,
  `cargo clippy --workspace --all-targets -- -D warnings` **0**,
  `cargo test --workspace --no-fail-fast -- --test-threads=1` (.env-vel) **TEST_EXIT=0**.

## Következő döntési pont

- A reverify után fennmaradó withheld kapuk és a 2 failed job
  (disk-full research job, tipplap séma-drift).
