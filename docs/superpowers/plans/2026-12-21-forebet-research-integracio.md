# Forebet → FootballResearch → v2 integráció — megvalósítási terv

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A `forebet.db` adatai a FootballResearch `api/v1` JSON-jain át bekerüljenek a v2-be: bővüljön a napi meccslefedettség, legyen részletes forebet pre-match a meccs-részletezőben (predikciók, forma, H2H, tabella, statisztika, sérültek, intro), és a forebet eredmények/elszámolás a meglévő utakon jelenjen meg.

**Architecture:** A FootballResearch `docs/forebet_source.py` read-only snapshotot készít a forebet.db-ből (`raw/forebet-day.json`); a `docs/api-export.py` ezt beolvasztja a napi envelope-ba és a match detail JSON-okba (stabil uid, státusz-mátrix, forebet blokk + meglévő szekciók hiánypótlása); a v2 változatlan `research` forrása kapja meg, egy új `fact.match_insight.forebet` oszloppal és kliens-kártyával.

**Tech Stack:** Python 3 (stdlib: sqlite3, zlib, json, zoneinfo, unittest) a FootballResearchben; Rust (sqlx, serde, axum) a v2 backendben; Swift/SwiftUI a kliensben; PostgreSQL migráció 0053.

**Spec:** `docs/superpowers/specs/2026-12-21-forebet-research-integracio-design.md`

**Környezeti tények (a taskokhoz):**
- FootballResearch gyökér: `/Users/susleczandras/Library/Application Support/FootballResearch` (a `~/Desktop/football-research` symlink ugyanoda mutat), **nem git repó** → minden módosított script előtt `cp <f> <f>.bak-20261221-forebet`.
- Forebet DB: `~/Documents/Code/forebet/data/forebet.db` (SQLite; táblák: `matches`, `market_picks`, `hits`, `match_details` (`detail_z` zlib), `match_meta`, `team_form`).
- v2 repo gyökér: `/Users/susleczandras/Documents/Code/football-app-v2`; a fejlesztés branch: `feat/forebet-research-integracio`; a munkakönyvtárban vannak nem ehhez tartozó módosítások → csak a saját fájlokat szabad stage-elni (`git add -- <path>`).
- v2 dev DB: `.env` `DATABASE_URL` (`football_v2_dev`), teszt DB: `football_v2_test`.
- A research `api/v1` export route: `python3 docs/api-export.py <date>` a research gyökérből; validáció: `python3 docs/api-schema.py --validate`.
- Python tesztek: `python3 -m unittest docs.test_forebet_source -v` (a research gyökérből, `docs` importálható útvonallal) — a tesztek a valódi forebet.db-t olvassák, így a valós adat invariánsait mérik.

## Global Constraints

- A forebet.db-t a bridge **soha nem írja** (read-only URI); a forebet projektet nem módosítjuk.
- A forebet **nem odds-forrás**: a top-level `odds` szekció és a `fact.odds_quote` nem kap forebet adatot; a `coef`/`best_odd` csak a `forebet` blokkban lehet.
- Hiányzó adat `null`/nincs kulcs, soha nem 0 vagy kitalált érték; `no_result` nem lesz `finished`/`postponed`.
- Minden export után `python3 docs/api-schema.py --validate` 0 hiba.
- v2: nincs production `unwrap()`/`expect()`; migráció tranzakciós, előbb teszt-DB, utána dev; a meglévő tesztek nem törhetnek.
- Commit csak a saját fájlokra, path-specifikusan; a nem kapcsolódó módosításokat nem stagingeljük.
- Magyar szövegek a kliensben; kód-azonosítók angolul.

## Review Focus

1. **Re-export uid-stabilitás**: ha egy `forebet:<id>` sor már exportálva volt, majd ugyanarra a fixture-re livescore/espn sor érkezik, a uid marad `forebet:<id>`, a másik forrás adatai beleolvadnak, nincs második sor (Task 3 teszt).
2. **Ismételt export idempotenciája**: ugyanazon a napon kétszer lefuttatott export ugyanazokat az uideket és darabszámokat adja, a link-térkép nem íródik felül (Task 3 teszt + Task 4 ellenőrzés).
3. **Forebet nem szivárog az odds-ba**: a detail `odds.markets`/`by_bookmaker` nem tartalmaz forebet forrást vagy forebet piacot (Task 4 teszt/ellenőrzés).
4. **`no_result` napzárás**: forebet `no_result` sor `unknown` státusszal stale_no_result, nem blokkolja a `--close` napzárást, nincs hamis eredmény (Task 3 teszt + Task 4 ellenőrzés).
5. **Eredmény-konfliktus**: meglévő terminális eredmény + eltérő forebet eredmény → a meglévő marad, a konfliktus a `forebet_result_conflicts` listában (Task 3 teszt).
6. **Női/férfi kontextus**: azonos nevű férfi/női csapat forebet sora nem olvad össze férfi sorral (Task 2 teszt).

---

### Task 1: Research bridge — forebet snapshot (`forebet_source.py`, `forebet-import.py`)

**Files (research root = `/Users/susleczandras/Library/Application Support/FootballResearch`):**
- Create: `docs/forebet_source.py`
- Create: `docs/forebet-import.py`
- Create: `docs/test_forebet_source.py`
- Backup before editing existing files (ez a task új fájlokat hoz létre, meglévőt nem módosít).

**Interfaces:**
- `forebet_source.FOREBET_DB` (`Path`, env `FOREBET_DB` felülírja), `forebet_source.ROOT` (`Path`, env `FOOTBALL_RESEARCH_ROOT` felülírja, default a research gyökér).
- `forebet_source.snapshot_path(root: Path, date: str) -> Path` → `<root>/2026/MM/DD/raw/forebet-day.json` (év a dátumból).
- `forebet_source.export_day(date: str, root: Path | None = None, db_path: Path | None = None) -> dict` — beolvassa a forebet.db-t, kiírja a snapshotot atomikusan (`tmp` + `os.replace`), visszaadja a snapshot dictet. Hiba esetén `RuntimeError` (a hívó kezeli), a meglévő snapshotot nem írja felül.
- `forebet_source.refresh_day(date: str, root: Path | None = None) -> Path | None` — ha `db` hiányzik → `None`; ha a snapshot hiányzik vagy a db `mtime` frissebb → `export_day`; különben a meglévő snapshot útvonala.
- `forebet_source.load_day(date: str, root: Path | None = None) -> dict` — snapshot betöltés vagy `{}`.
- `forebet_source.market_rows(forebet_match: dict) -> list[dict]` — a snapshotbeli egységes `markets` lista (lásd lent).
- `forebet_source.build_daily_snapshot(date: str, db_path: Path, root: Path) -> dict` — tiszta (DB-olvasó) builder, tesztelhető.

**Snapshot JSON (fix szerződés):**

```json
{"source":"forebet","date":"YYYY-MM-DD","generated_at":"<UTC Z>",
 "attribution":"Forebet (www.forebet.com)",
 "license":"research use; provenance required; no fabricated values",
 "snapshot":{"matches":0,"details":0,"market_picks":0,"hits":0},
 "matches":[{
   "match_id":"2512077","date":"2026-12-20",
   "kickoff_local":"2026-12-20T16:00:00","kickoff_utc":"2026-12-20T15:00:00Z","timestamp":1797778800,
   "home_id":"23867","away_id":"1160","home":"Florgrade","away":"SC Salgueiros",
   "league_id":"259","league":"Campeonato de Portugal","country":"Portugal","country_code":"pt",
   "round":"12","venue":"Campo do Buçaquinho",
   "status":"finished","status_label":"FT","minute":null,
   "home_goals":1,"away_goals":0,"ht_home":0,"ht_away":0,
   "first_seen":"2026-12-20T15:34:22Z","updated_at":"2026-12-21T10:25:51Z",
   "prediction_captured_at":"2026-12-20T15:34:22Z","prediction_captured_after_kickoff":false,
   "detail_captured_at":"2026-12-21T08:56:39Z","detail_captured_after_kickoff":true,
   "raw_odds":{"best_odd_1":2.3,"best_odd_X":2.9,"best_odd_2":3.0,"move_1":"no","move_X":"no","move_2":"no"},
   "markets":[{"market":"1x2","pick":"X","prob_split":[27,40,33],"prob_pct":null,
               "line":null,"odd":2.9,"predicted_score":"1 - 1","avg_goals":null,
               "coef":2.9,"odds_detail":["1.70","4.00","3.70","no","no","no"],
               "actual_score":"1 - 0","hit":false,"actual":null}],
   "hits":[{"market":"1x2","hit":false,"actual":null,"computed_at":"..."}],
   "detail":{ "...a szűrt detail JSON szekciói..." } | null
 }]}
```

- A snapshot a **budapesti kickoff-dátum** szerint szűr: a DB-ből `date-1`, `date`, `date+1` napokat olvassa, `kickoff_local` = `matches.kickoff` (naiv, `Europe/Budapest`), `kickoff_utc` = UTC ISO `Z`, és csak azokat a sorokat tartja meg, ahol `kickoff_local[:10] == date`.
- Státusz szótár: `finished→finished`, `scheduled→scheduled`, `live→live`, `postponed→postponed`, `canceled→cancelled`, `awarded→awarded`, `no_result→unknown`; ismeretlen → `unknown`. `status_label` = `matches.comment` (ha `None` → `null`). Eredményt (`home_goals`/`away_goals`/`ht_*`) csak `finished`/`awarded` + teljes FT-pár esetén ad; különben `null`.
- `home_id`/`away_id` a `raw` JSON `host_id`/`guest_id` mezőből (string); hiányuk esetén a sor kimarad a snapshotból (nem találgatunk).
- `market_rows`: a 10 listapiac egységes listája ebben a sorrendben: `1x2`, `score`, `ou25`, `ht_1x2`, `htft`, `btts`, `double_chance`, `asian_handicap`, `cards`, `corners` (+ `goalscorers` a végén, ha van). Precedencia: `pick`, `prob_split`/`prob_pct`, `line`, `odd`, `actual_score`, `hit`, `actual` a `market_picks`/`hits` sorból; ha ott nincs, a detail `markets` adja; `coef`, `odds_detail`, `predicted_score`, `avg_goals` a detail `markets`-ből (fallback: `market_picks.predicted_score`). Szám-normalizálás: tiszta numerikus string → JSON number (`"27"`→27, `"1.25"`→1.25, `"25%"`→25.0), különben `null`. `score` sor csak `market_picks`-ből. Kulcs-egyeztetés: `uo↔ou25`, `ht↔ht_1x2`, `bts↔btts`, `dbc↔double_chance`, `ah↔asian_handicap`.
- `detail`: a `match_details.detail_z` zlib-ből dekódolt JSON szűrt másolata ezekkel a kulcsokkal (ha van): `markets, h2h, form, standings, trends, injuries, intro, overall_stats, events, weather_temp, venue, kickoff, league, country, league_alias, country_code, _source_url, _fetched_at, parsed_at`.
- `detail_captured_at` = `_fetched_at` (fallback `parsed_at`), `prediction_captured_at` = `first_seen`; a `*_after_kickoff` flag `captured_at >= kickoff_utc`.

- [x] **Step 1: Write the failing tests** in `docs/test_forebet_source.py`:
  - `test_snapshot_invariants_for_2026_12_20`: `export_day("2026-12-20", root=tempdir)` → `matches` nem üres; minden sor `kickoff_local[:10] == "2026-12-20"`; van `forebet` `1x2` piac; `snapshot["matches"] == len(matches)`; a `2512077` sor `status == "finished"`, `home_goals == 1`, `away_goals == 0`, `markets` tartalmazza mind a 10 kulcsot legalább a nap nagy részén (a soron: `1x2`, `ou25`, `ht_1x2`, `htft`, `btts`, `asian_handicap`, `cards`, `corners`).
  - `test_market_precedence_htft_and_hits`: egy lezárt meccs (pl. `date="2026-12-20"`) `htft` pickje `market_picks` formátumú (`/`-t tartalmaz, pl. `1/1`), nem a detail egyszerű `1`; és a `hit`/`actual` a `hits` táblából jön.
  - `test_status_mapping_and_no_fabricated_result`: `postponed` sor eredménye `null`; `no_result` → `status == "unknown"` és `home_goals is None`.
  - `test_kickoff_day_bucketing`: a `matches.date` és budapesti kickoff nap eltérésű sor (pl. `2567603`, forebet date `2026-12-19`, budapesti kickoff `2026-12-20 00:00`) a `2026-12-20` snapshotban van benne és a `2026-12-19`-ben nincs.
  - `test_export_does_not_modify_forebet_db`: a db `mtime` és sha256 export előtt/után egyezik; `db_path` read-only nyitás.
  - `test_refresh_day_only_rewrites_when_stale`: friss snapshot + régi db mtime → nem írja át (mtime változatlan); hiányzó snapshot → létrehozza.
- [x] **Step 2: Run tests** `cd "/Users/susleczandras/Library/Application Support/FootballResearch" && python3 -m unittest docs.test_forebet_source -v` → FAIL (module hiányzik).
- [x] **Step 3: Implement `docs/forebet_source.py`** a fenti interfészekkel (sqlite3 `file:...?mode=ro`, `zoneinfo.ZoneInfo("Europe/Budapest")`, zlib dekódolás, atomikus írás), és a `docs/forebet-import.py` CLI-t (`argparse`: `date`, `--root`, `--force`) ami `export_day`-t hív és kiírja az összegzést.
- [x] **Step 4: Run tests** → PASS; futtasd `python3 docs/forebet-import.py 2026-12-20` és `... 2026-12-19`-t a valódi research roottal, ellenőrizd a snapshot létezését.
- [x] **Step 5: Commit** (csak ha a v2 repóban van módosítás; a research fájlok nem gitben vannak → nincs commit, csak a `.bak`-ok a későbbi módosításoknál).

---

### Task 2: Research merge helperek — ország/verseny mapping + forebet fixture + névegyeztetés

**Files (research root):**
- Create: `docs/forebet-competition-aliases.json` (kezdeti, dokumentált átnevezések a mérésből)
- Modify: `docs/api-export.py` (előtte `cp docs/api-export.py docs/api-export.py.bak-20261221-forebet`)
- Create: `docs/test_forebet_merge_helpers.py`

**Interfaces (mind `api-export.py`-ban, importálható a tesztekből):**
- `forebet_country_code(code: str | None, country: str | None) -> str | None` — `gb-en→ENG`, `gb-sct→SCO`, `gb-wls→WAL`, `gb-ni→NIR`; egyébként a `docs/country-codes.json` angol nevéből ISO3 (normalizált név, aliasok: `türkiye→TUR`, `turkey→TUR`, `usa/united states→USA`, `south korea→KOR`, `czech republic/czechia→CZE`, `ivory coast→CIV`, `dr congo→COD`, `uae→UAE`); ismeretlen → `None`.
- `forebet_competition_name(name: str, iso3: str | None, aliases: dict) -> str` — tipográfiai normalizálás (okos aposztróf `’`/`‘` → `'`, whitespace-collapse), majd `aliases.get(f"{iso3}|{folded}")`, különben a normalizált forebet név. **Soha nem fuzzy**, szintkülönbséget nem képez le.
- `forebet_fixture(fb: dict) -> dict` — a snapshot sor → research nyers fixture sor (a design §5.2 szerinti mezők: `uid="forebet:<match_id>"`, `id="fb<match_id>"`, `date`, `kickoff_utc`, `kickoff_local`, `timestamp`, `competition{name,id:None,country,round}`, `home{id,name,score}`, `away{id,name,score}`, `status` (snapshot státusz), `status_label`, `minute`, `halftime` `{home,away}` ha van, `sources":["forebet"]`, `source_url=fb.detail._source_url`, `venue`, `detail_status:"ok"` ha `fb.detail` nem null különben `"none"`, `forebet_id`, `forebet_date`).
- `_forebet_team_norm(name: str) -> str` — a `_team_key`-re épülő normalizálás: `utd→united`, `st→saint`? (csak a mérésből igazoltakat), `women`/`w` jelölés megtartása a `_women_flag`-hez; a `_team_key`-t hívja.
- `forebet_match_existing(ms: list[dict], fb_fixture: dict) -> tuple[dict | None, list[dict]]` — visszaadja a kiválasztott sort és a jelöltek listáját. Szabályok: `_gender_mismatch_row` kizárva; `_same_fixture` vagy `_alias_same_row` a forebet név-normalizálással; ha mindkettőnél van ország és eltér → nincs egyezés; 1 jelölt → az; 0 → `(None, [])`; 2+ → `(None, candidates)`.
- `forebet_competition_reference_override(comp: dict, ref: dict | None) -> None` — ha `ref` hiányzik vagy `list_type` nincs, determinisztikusan kitölti a forebet versenynévből: `women` (women/women's/wsl/swpl/femenina/frauen/damen/…), `youth` (u19/u21/u20/u18/u17/primavera/youth), különben a `comp_type` eredménye; a `tartalmaz` szabályokat a `api-export.py` meglévő `_competition_is_women` / `comp_type` használatával.
- `aliases`: `docs/forebet-competition-aliases.json` formátuma `{"<ISO3>|<folded forebet name>": "<kanonikus research név>", ...}`; a kezdeti kulcsok a mérés alapján (pl. `ESP|la liga → LaLiga`, `ESP|segunda division → LaLiga 2`, `ENG|league one → EFL League One`, `ENG|league two → EFL League Two`, `ITA|serie b → Italian Serie B`, `ENG|women's super league → <a research napi envelope-ban ténylegesen használt név>`, `ITA|serie d group e → Serie D: Group E`, minden `Serie D Group X`). A tényleges célneveket a 2026-12-19/20 research envelope-okból kell kiolvasni és a JSON-ba írni; minden kulcsot a mérés támaszt alá (nincs találgatott szint-átnevezés).

- [x] **Step 1: Write failing tests** `docs/test_forebet_merge_helpers.py`:
  - `test_country_mapping`: `gb-en→ENG`, `es→ESP`, `Türkiye→TUR`, `Portugal→POR`, ismeretlen → `None`.
  - `test_competition_alias_only_exact`: `Serie D Group E` (ITA) → `Serie D: Group E`; ismeretlen `Tercera Division Group 8 - Castilla y Leon` változatlan; `La Liga` (ESP) → `LaLiga`.
  - `test_forebet_fixture_shape`: egy snapshot sorból `uid.startswith("forebet:")`, `home.id == fb["home_id"]`, `sources == ["forebet"]`, `status` megfelelő, `detail_status == "ok"`.
  - `test_merge_skips_gender_mismatch`: azonos nevű férfi research sor + női forebet sor → nincs egyezés.
  - `test_merge_ambiguous_returns_candidates`: két azonos kickoffú, hasonló nevű research sor → `(None, [2 elem])`.
- [x] **Step 2: Run** → FAIL.
- [x] **Step 3: Implement** a helpereket az `api-export.py`-ban + az alias JSON-t; a meglévő `_same_fixture`, `_alias_same_row`, `_gender_mismatch_row`, `_team_key`, `reference_lookup`, `comp_type` újrahasználatával.
- [x] **Step 4: Run tests** → PASS.
- [x] **Step 5:** Mérés a valódi adaton (nem kód): 2026-12-19/20 snapshot → `matched/new/ambiguous` darabszámok kiírása egy eldobható python szűrővel; az eredményt a task végén rögzítsd a jegyzőkönyvben (a későbbi ellenőrzéshez).

---

### Task 3: Napi merge + stabil uid + státusz-mátrix + stale `unknown`

**Files (research root):**
- Modify: `docs/api-export.py` (`load_sources`, `build_daily`, új helperek)
- Modify: `docs/test_forebet_merge_helpers.py` (új tesztek; vagy új `docs/test_forebet_daily_merge.py`)

**Interfaces:**
- `load_sources(date)`: előbb best-effort `forebet_source.refresh_day(date)` (try/except, hiba → stderr log, a régi snapshot marad), majd `base["forebet"] = jload(day/"raw"/"forebet-day.json", {})`, `base["_forebet_by_id"] = {str(m["match_id"]): m for m in (base["forebet"].get("matches") or [])}`, `base["_forebet_by_uid"] = {"forebet:"+str(m["match_id"]): m for m in ...}`.
- `forebet_links_path(root, date) -> Path` → `<root>/2026/MM/DD/forebet-links.json`; tartalma `{"date": "...", "links": {"forebet:<id>": "<research uid>"}, "reverse": {"<research uid>": "forebet:<id>"}}`.
- `merge_forebet_into_ms(ms: list[dict], old_summaries: list[dict], snapshot: dict, date: str, S: dict, root: Path) -> dict` — visszatérés:
  `{"matched": n, "new": n, "unresolved": [{"match_id","home","away","candidates":[...]}], "conflicts": [{"uid","forebet_match_id","existing": {...}, "forebet": {...}, "kind":"result"|"status"}], "linked": n}`.
  Működés a design §5.2 szerint:
  1. a link-térkép betöltése; a már linkelt forebet id a régi uid-hez megy (ha a régi uid `forebet:` és a friss `ms`-ben nincs ilyen sor, a régit az `old_summaries`-ből/new-summary-ként megőrizzük vagy a fresh sort arra a uid-re állítjuk);
  2. új forebet sor egyeztetése a friss `ms` soraihoz (`forebet_match_existing`);
  3. statusz/eredmény átvétel a mátrix szerint (a design §5.2), az átvétel az `ms` sor `status`/`status_label`/`score`(home/away `score`)/`halftime` mezőit állítja; a status_code a meglévő `status_code()` szótárral értendő; a meglévő terminális (`TERMINAL`) sorokat nem írja felül (kivéve hiányzó eredmény pótlása azonos terminális finished/awarded státusz mellett); `no_result→unknown` sor nem számít terminálisnak;
  4. `sources`/`forebet_id`/`merged_from` frissítés; a `forebet` verseny/ország nem íródik a meglévő sorra;
  5. ambiguous → `unresolved`, nem kerül be a napi listába és nem jön létre új sor;
  6. nincs találat → `ms.append(forebet_fixture)` + link map `forebet:<id> → forebet:<id>`.
- `build_daily`: a `livescore` merge **után** hívja a `merge_forebet_into_ms`-t (az `old` envelope betöltése után, hogy az `old_summaries` elérhető legyen); a `S.get("forebet")` snapshot hiányában no-op.
- `match_summary`:
  - a forebet sorokon `source_ids` += `"forebet": str(forebet_id)` (a nem forebet sorokon `"forebet": None`);
  - `coverage` += `"forebet": bool(...)`;
  - `source_urls` a forebet URL-lel, `host_source` ismerje a `"forebet"` domaint;
  - `attribution` meta += `"Forebet (www.forebet.com)"`;
  - a forebet versenyeknél a `reference.list_type` kiegészítése a `forebet_competition_reference_override`-dal.
- `stale` számítás: a `scheduled`/`live` mellett az `unknown` státuszú sorok is stale_no_result jelöltek (a `live` 6 órás szabálya marad); `status_code("no_result")`-ot nem használunk (a snapshot már `unknown`-t ad).
- `meta` új kulcsok: `"forebet_result_conflicts": [...]`, `"forebet_unresolved": [...]`.

- [x] **Step 1: Write failing tests** a merge-re (tiszta python, szintetikus `ms`/snapshot/old_summaries + tmp root):
  - `test_new_forebet_row_is_added_with_uid_and_link`: üres `ms` + 1 forebet sor → új `forebet:<id>` sor, link map létrejön.
  - `test_existing_research_row_gets_forebet_source`: létező espn sor + egyező forebet sor → `sources` tartalmazza a `forebet`-et, nincs új sor, `forebet_id` beállítva, a verseny neve változatlan.
  - `test_uid_stable_when_later_source_arrives`: első futásban forebet-only (`forebet:<id>` link), második futásban livescore sor ugyanarra a fixture-re → uid marad `forebet:<id>`, a livescore adatai beleolvadnak (`sources` += livescore), nincs második sor.
  - `test_terminal_existing_wins_and_conflict_logged`: meglévő finished 2-1 + forebet finished 3-0 → marad 2-1, `conflicts` egy `result` bejegyzés.
  - `test_open_existing_gets_forebet_terminal_result`: meglévő scheduled + forebet finished 1-0 → finished 1-0; meglévő scheduled + forebet postponed → postponed, score None.
  - `test_live_only_replaces_scheduled`: scheduled + forebet live → live; live + forebet live → meglévő marad; live + forebet finished 1-0 → finished 1-0.
  - `test_ambiguous_is_not_merged_or_added`: két jelölt → `unresolved`, `ms` változatlan.
  - `test_no_result_is_stale_and_day_can_close`: `status=="unknown"` sor a build_daily stale számításában stale_no_result, `open_count` számít, de `playable_open==0` és `--close`-szal `day_closed==True`.
  - `test_forebet_never_writes_odds_section`: a summary `coverage.odds` false marad forebet-only sornál, ha nincs könyves odds (a `odds` blokk nem kap forebet adatot).
- [x] **Step 2: Run** → FAIL.
- [x] **Step 3: Implement** a merge-et, a `load_sources` snapshot-betöltést (`refresh_day` + `_forebet_by_id`/`_forebet_by_uid`) és a `match_summary`/stale módosításokat a fenti interfészekkel.
- [x] **Step 4: Run tests** → PASS; futtasd a meglévő `python3 docs/test_espn_enrich.py`-t is (regresszió) → PASS.
- [x] **Step 5:** A valódi research rooton: `python3 docs/api-export.py 2026-12-20` (backup snapshotokkal) → a kimenetben a forebet sorok megjelennek; a nap `matches` száma nő; a `forebet_result_conflicts`/`forebet_unresolved` listák kiírhatók; nincs azonos napon azonos csapatpár + ±3h duplikát (ellenőrző szűrő a kimeneten).

---

### Task 4: Match detail `forebet` blokk + meglévő szekciók + séma

**Files (research root):**
- Modify: `docs/api-export.py` (`detail_of` forebet-ág, `match_detail`, `_missing_fields` szükség szerint)
- Modify: `docs/api-schema.py` (előtte backup `.bak-20261221-forebet`)
- Create: `docs/test_forebet_detail.py`

**Interfaces:**
- `forebet_detail_block(fb: dict) -> dict` — a design §5.3 szerinti `forebet` blokk a snapshot sorból:
  `captured_at` (=`detail_captured_at` vagy `prediction_captured_at`), `prediction_captured_at`, `prediction_captured_after_kickoff`, `detail_captured_at`, `detail_captured_after_kickoff`, `source_url`, `match_id`, `intro` + `intro_generated: true` (ha van), `markets` (a snapshot `markets`), `hits`, `best_odds`/`odds_movement` (a `raw_odds`-ból), `form` (normalizált blokkok: `{"blocks":[{"title","tabs","rows":[...]}]}` a detail `form` dict értékeiből, a kulcsok sorrendjében), `head_to_head` (`{"stats":[...],"rows":[...]}`), `standings` (detail `standings`), `overall_stats` (detail `overall_stats`), `trends`, `injuries`, `team_form`, `weather_temp`, `venue`.
- `apply_forebet_detail(d: dict, s: dict, fb: dict, block: dict) -> None` — a meglévő szekciók hiánypótlása (nem ír felül meglévőt):
  - `form` a summary `s`-ben: ha nincs `s["form"]` (vagy üres) → a forebet detail `form` blokkjaiból a Last 6 blokkok → `{order:"oldest_first", home:[{result, score, date, home_away}], away:[...]}`; a home/away hozzárendelés ellenőrzött: csak akkor, ha a blokk sorai alapján a csapatnév egyértelműen a home/away csapathoz köthető (a `form` blokk címe vagy a sorok ellenfelei alapján); különben kihagyva (csak a `forebet.form` blokkban marad).
  - `d["h2h"]`: ha üres/None és van forebet `h2h.rows` → `{matches:[{date, competition: league_tag, home, away, score, status:"finished", finished:True}], summary: {...}}`; a meglévő `computed_summary`/`streaks` ezután fut.
  - `d["injuries"]`: ha üres és a forebet injuries csapatneve egyértelműen home/away → `{home:[{player_id:None,name,type,expected_return}], away:[...]}`; a player stringből a zárójel előtti név a `name`, a `reason` a `type`, az `until` az `expected_return` (ha `"-"` → `None`).
  - `d["standings"]` / `s["standings"]`: ha nincs elérhető standings → a forebet tabellából a két csapat sora `{position, points, played, goal_difference, record}` + `source:"forebet"`, `snapshot_kind:"post_match_or_current"`, `snapshot_at: block.captured_at`, `available: True` (ha mindkét csapat megtalálható a tabellában; különben kihagyva).
  - `d["events"]`: ha üres és van forebet `detail.events` → research events lista `{minute, type, team ("home"/"away" vagy None ha a forebet csapatnév nem oldható fel), player, assist}`; ismeretlen típus/None perc kihagyva.
  - `weather`: ha `s["weather"]` üres és van `weather_temp` parse-olható fok → `{temperature_c, unit:"celsius", source:"forebet", observed_at: block.captured_at, description/wind_*/...: None}`; `venue`: ha üres, `venue.name` = forebet venue.
  - `preview`/`preview_hu`/`odds`: érintetlen.
- `match_detail`: ha `m.get("forebet_id")` vagy `m.get("uid","").startswith("forebet:")` és van snapshot sor (`S["_forebet_by_id"]`) → `d["forebet"] = block`; `apply_forebet_detail(...)`; `detail_of` forebet-only útnál (nincs `raw/details/<uid...>.json`, de van forebet snapshot sor) adja az alap `d` szerkezetet a `match_detail` által használt összes kulccsal: `events:[]`, `lineups:None`, `team_statistics:None`, `player_statistics:[]`, `shotmap:[]`, `momentum:[]`, `officials:None`, `commentary:None`, `fan_poll:None`, `h2h:None`, `table:None`, `weather:None`, `referee:None`, `standings:None`, `broadcasts:[]`, `season_statistics:None`, `goal_distribution:None`, `goalkeeping:None`, `heatmap_url:None`, `attacking_zones:None`, `halftime:None`, `halftime_source:"forebet"`, `raw_document:"raw/forebet-day.json"`; `provenance` += `{"source":"forebet","path":"raw/forebet-day.json","match_id":..., "url": block.source_url}`; `meta.sources_used` += `"forebet"`.
- `api-schema.py`: `detail_schema.properties.forebet = {"type":["object","null"]}`; `daily_schema` `$defs.match.properties.source_ids` (object with `espn/fotmob/livescore/forebet` string|null), `sources` array of string, `venue` object|null, `form` object|null; `_missing_fields` ne számoljon forebet-only sornál olyan hiányt, ami forebetből pótolható (nem kötelező változtatás, ha a validáció zöld és a hiány valós).

- [x] **Step 1: Write failing tests** `docs/test_forebet_detail.py` a valódi snapshot/detail adatokkal (a 12-20 snapshotból):
  - `test_block_has_captured_flags_and_markets`: a blokk tartalmazza a 5 idő/flag mezőt és a `markets` listát; `intro_generated is True` ha van intro.
  - `test_existing_sections_not_overwritten`: egy research detail (pl. 12-20 ESPN meccs) `head_to_head`/`injuries`/`events` meglévő tartalma nem változik, ha a forebet is ad adatot; az üres `injuries` viszont kitöltődik forebetből.
  - `test_forebet_only_detail_core_keys`: forebet-only meccs detail `object=="match_detail"`, `id=="forebet:<id>"`, `match.uid=="forebet:<id>"`, `forebet` jelen van, `odds.markets is None` (forebet nem odds).
  - `test_schema_declares_forebet`: az `api-schema.py` `detail_schema` tartalmazza a `forebet` kulcsot.
- [x] **Step 2: Run** → FAIL.
- [x] **Step 3: Implement** a blokképítést, az `apply_forebet_detail`-t, a `detail_of` forebet-ágat, `match_detail` integrációt, a sémát.
- [x] **Step 4: Run tests** → PASS; `python3 docs/api-schema.py --validate` → 0 hiba.
- [x] **Step 5: Valódi export ellenőrzés**: `python3 docs/api-export.py 2026-12-19` és `2026-12-20`, majd:
  - minden érintett detail JSON-ban van `forebet`;
  - forebet-only meccsnél a `forebet` blokk és a `match` summary rendben van, a `links.self` fájlra mutat;
  - `python3 docs/api-schema.py --validate` → 0 hiba;
  - ismételt `api-export.py 2026-12-20` → ugyanaz a meccsszám és uid-készlet (idempotencia), a link-térkép változatlan.

---

### Task 5: v2 ingest — migráció, insight szekció, repo, CLI import

**Files (v2 repo):**
- Create: `db/migrations/0053_match_insight_forebet.sql`
- Modify: `rust/crates/ingest/src/research_insight.rs`
- Modify: `rust/crates/storage/src/repositories/match_insight.rs`
- Modify: `rust/crates/storage/src/repositories/dedupe.rs` (insight átmozgatás column lista)
- Modify: `rust/bins/footballctl/src/match_insight_import.rs`
- Tests: `rust/crates/ingest/src/research_insight.rs` `#[cfg(test)]` (új teszt), szükség szerint storage teszt `rust/crates/storage/tests/match_insight.rs`

**Interfaces:**
- `SECTIONS: [&str; 11]` — új elem `"forebet"`; `insight_payload(doc)` a `doc["forebet"]`-et `non_empty`-vel átveszi; `captured_at` marad a doc `meta.generated_at`; a `link_payload` a `doc["forebet"]["source_url"]`-t hozzáadja `{kind:"source", label:"Forebet", url}` (csak http(s), dedup).
- `match_insight::upsert`: SQL oszloplista + `$14` `forebet` bind (payload.get("forebet").cloned()), `ON CONFLICT` update `forebet=EXCLUDED.forebet`; `fetch_json`: `jsonb_build_object(... 'forebet', mi.forebet)`.
- `dedupe.rs` insight másoló INSERT: a `forebet` oszlop is szerepeljen a listában és a SELECT-ben (a `match_insight` összes oszlopa).
- `match_insight_import.rs`: a `_fm`/`_espn` szűrő helyett minden `.json` a napi könyvtárból (az `id` hiányát/`nincs insight szekció`-t továbbra is skip); az `id` a detail doc `id` mezője (`forebet:<id>` is).
- Migráció: `BEGIN; ALTER TABLE fact.match_insight ADD COLUMN IF NOT EXISTS forebet jsonb; COMMIT;` + visszaállítási komment (`ALTER TABLE fact.match_insight DROP COLUMN IF EXISTS forebet;`).

- [x] **Step 1: Write failing tests**:
  - `research_insight.rs` unit teszt `forebet_section_is_preserved`: `insight_payload` egy `forebet` kulcsú doc-ra tartalmazza a `forebet`-et és a `captured_at`-ot; `link_payload` a forebet URL-t `kind:"source"`-ként adja.
  - Olvasd el a `storage/tests/match_insight.rs`-t; ha van ott teszt, bővítsd `forebet` írás/olvasásra; különben a meglévő teszt mintájára adj hozzá egy tesztet (upsert payload `forebet` → `fetch_json` `forebet` nem null).
- [x] **Step 2: Run** `cd rust && cargo test -p football-ingest research_insight` (és a storage tesztet) → FAIL.
- [x] **Step 3: Implement** a migrációt és a módosításokat.
- [x] **Step 4: Run** `cargo fmt --all --check`, `cargo clippy -p football-ingest -p football-storage -p footballctl --all-targets -- -D warnings`, a releváns tesztek → PASS.
- [x] **Step 5: Migráció teszt-DB-n**: `. scripts/…` / `psql "$TEST_DATABASE_URL" -f db/migrations/0053_match_insight_forebet.sql` (a meglévő `scripts/db-reset.sh`/`db-check.sh` mintájára), ellenőrizd `\d fact.match_insight`-ben a `forebet` oszlopot; utána dev DB-n a meglévő migrációs scripttel (pl. `sqlx migrate run` vagy a projekt szokásos útja — nézd meg a `scripts/`-ben a migrálás hogyanját).

---

### Task 6: v2 backfill és ellenőrzés a dev DB-n (12-18…12-22)

> Állapot (2026-12-21 este): a 12-20-i nap teljesen lefutott és ellenőrizve; a 12-18/19/22 discovery jobok a futó daemonon még feldolgozás alatt vannak. A részletes mért számok a checkpoint 9. szakaszában.

**Files:** nincs új kód (ops + ellenőrzés); szükség esetén javítás a fenti fájlokban.

- [ ] **Step 1:** research oldal: exportáld a napokat (`api-export.py 2026-12-18` … `2026-12-22`), majd a v2-ben a meglévő úton töltsd be:
  - `research` discovery jobok a napokra (`ops.job` INSERT, mint a `docs/operations/research-source.md` backfill szakaszában), `footballctl worker tick` a worker tickkel (a daemon fut; vagy CLI worker tick a meglévő script szerint), majd `footballctl match-insight-import --from 2026-12-18 --to 2026-12-22 --apply`.
- [ ] **Step 2:** ellenőrzések (mért számok rögzítése):
  - `GET /v1/day/2026-12-20` (vagy SQL) meccsszám a backfill előtt/után (előtte 403; utána a tényleges szám), a forebet-only meccsek `forebet:` source refjei (`identity.source_entity_ref`), `fact.match_insight.forebet IS NOT NULL` darabszám naponta;
  - `footballctl dedupe matches --date 2026-12-18 --to 2026-12-22` (dry-run) → 0 új csoport (ha nem 0, a merge szabályt kell javítani); `dedupe variants`/`fixtures` szintén 0;
  - `footballctl integrity --from 2026-12-18 --to 2026-12-22` → 0 hard hiba, 0 feloldatlan cross-source; a lezárt eredmények konfliktusai 0;
  - `GET /v1/match/{id}` egy forebet-only és egy forebetes meccsre → `insight.forebet` nem null, `odds` nem tartalmaz forebet adatot;
  - a 12-19/12-20 research meccsek száma nem csökkent, a forebet meccsek mind megvannak (matched vagy új);
  - `./scripts/check-foundation.sh` → exit 0; `cargo test --workspace` zöld; teszt-DB üres (`./scripts/db-check.sh`).

---

### Task 7: Kliens DTO + prezentáció (Forebet insight)

**Files (v2 repo):**
- Modify: `apps/FootballAppCore/Sources/FootballAppCore/MatchInsightModels.swift`
- Create: `apps/FootballAppCore/Sources/FootballAppCore/ForebetInsightModels.swift`
- Modify: `apps/FootballAppCore/Sources/FootballAppCore/DetailPresentation.swift` (`sourceLabel`: `"forebet" → "Forebet"`)
- Maybe modify: `MarketDisplay`/`AnalysisDisplay` (forebet piac-címkék: `ht_1x2`, `htft`, `asian_handicap`, `cards`, `corners`, `goalscorers`, `double_chance`, `ou25`, `score`)
- Tests: `apps/FootballAppCore/Tests/FootballAppCoreTests/ForebetInsightTests.swift` (új), `DetailPresentationTests` bővítés, contract fixture `tests/fixtures/contract/match-detail-response.json` (opcionális `forebet` mező hozzáadása vagy új fixture).

**Interfaces:**
- `MatchInsight` += `public let forebet: ForebetInsight?` (`CodingKeys`: `case forebet`).
- `ForebetInsight` (Codable, Equatable, Sendable): `capturedAt: Date?`, `predictionCapturedAt: Date?`, `predictionCapturedAfterKickoff: Bool?`, `detailCapturedAt: Date?`, `detailCapturedAfterKickoff: Bool?`, `sourceUrl: String?`, `matchId: String?`, `intro: String?`, `introGenerated: Bool?`, `markets: [ForebetMarket]`, `hits: [ForebetHit]`, `bestOdds: ForebetBestOdds?`, `oddsMovement: ForebetOddsMovement?`, `form: ForebetForm?`, `headToHead: ForebetH2H?`, `standings: [ForebetStandingGroup]`, `overallStats: [String: ForebetStatPair]?`, `trends: [String: [ForebetTrend]]?`, `injuries: [ForebetInjuryTeam]`, `teamForm: [ForebetTeamForm]?`, `weatherTemp: String?`, `venue: String?` (a JSON kulcsok snake_case → CodingKeys).
- `ForebetMarket`: `market: String`, `pick: String?`, `probSplit: [Double]?`, `probPct: Double?`, `predictedScore: String?`, `avgGoals: Double?`, `coef: Double?`, `oddsDetail: [String]?`, `line: Double?`, `odd: Double?`, `actualScore: String?`, `hit: Bool?`, `actual: String?`.
- `ForebetHit`: `market, hit: Bool?, actual: String?`.
- `ForebetFormBlock`: `title: String?`, `tabs: [String]?`, `rows: [ForebetFormRow]`; `ForebetFormRow`: `date, home, away, score, ht, leagueTag, outcome, url` mind opcionális string; `ForebetForm`: `blocks: [ForebetFormBlock]`.
- `ForebetH2H`: `stats: [String]?`, `rows: [ForebetH2HRow]` (`date, home, away, score, ht, leagueTag` opcionális).
- `ForebetStandingGroup`: `group: String?`, `rows: [ForebetStandingRow]` (`pos, team, pts, gp, w, d, l, gf, ga, diff` stringek/opcionálisak).
- `ForebetInjuryTeam`: `team: String?`, `players: [ForebetInjuryPlayer]` (`player, reason, until`); `ForebetTrend`: `type, recent, pct, league, text`; `ForebetStatPair`: `h: String?`, `a: String?`; `ForebetTeamForm`: `side, form, position, trend`.
- `ForebetPresentation` (új, pure Swift, tesztelt): `marketTitle(_ key: String) -> String` a 10 piac magyar címével; `marketSummary(_ market: ForebetMarket) -> String` (tipp + valószínűség szöveg, hiányzó adatnál „–”); `sourceStamp(capturedAt:) -> String` („Forebet · rögzítve …”); `isCapturedAfterKickoff(...)` figyelmeztetés jelölés.

- [x] **Step 1: Write failing tests** `ForebetInsightTests.swift`: dekódol egy teljes forebet JSON-t (a fixture-ből) → mezők egyeznek; hiányzó/`null` mezők tolerálva (üres markets, nil form); `ForebetPresentation.marketTitle` mind a 10 kulcsra magyar cím; `DetailPresentation.sourceLabel("forebet") == "Forebet"`.
- [x] **Step 2: Run** `cd apps/FootballAppCore && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --filter ForebetInsight` → FAIL.
- [x] **Step 3: Implement** a modelleket és a prezentációt; frissítsd a contract/ui fixture-öket (a meglévő `match-detail-response.json` egy forebet nélküli insighttal is dekódoljon — backward-compat teszt).
- [x] **Step 4: Run** `swift test` (Core) → PASS.

---

### Task 8: Kliens UI — „Forebet előrejelzés” kártya a pre-match szekcióban

**Files (v2 repo):**
- Create: `apps/FootballApp/Views/ForebetInsightView.swift` (vagy a meglévő mappastruktúra szerinti hely; nézd meg hol élnek a MatchDetail widgetek)
- Modify: `apps/FootballApp/MatchDetailContent.swift` (a pre-match szekcióba beszúrás, ha `detail.insight?.forebet != nil`)
- Tests: `apps/FootballAppTests/ForebetInsightViewTests.swift` + `apps/FootballAppCore/Tests/...` (ha prezentációs helper bővül), UI fixture `tests/fixtures/ui/match-detail.json` opcionális forebet blokk.

**Interfaces:**
- `ForebetInsightView(insight: ForebetInsight)`:
  - fejléc: „Forebet előrejelzés”, `ResearchPresentation.stamp`-szerű forrás/idő, chip „Nem ellenőrzött előrejelzés”, ha `predictionCapturedAfterKickoff == true` → „a rögzítés a kezdés után történt” figyelmeztetés;
  - piac-rács: minden `market` a `ForebetPresentation.marketTitle`-tel, tipp, valószínűségek (split vagy %), predikált eredmény, `coef` („Forebet szorzó”), `bestOdds`/mozgás; ha `hit != nil` → talált/nem talált + actual;
  - forma blokkok (táblázatos/rövid sorok), H2H összegzés + sorok, tabella (a két csapat kiemelése a home/away név alapján), overall stat párbaj, trendek, sérültek, intro („Generált szöveg” jelöléssel);
  - akadálymentes címkék/AX azonosítók: `match.forebet`, `match.forebet.market.*`, `match.forebet.source`;
  - `AppTheme` nyelv (kártya, caption, display számok), a meglévő `DetailSectionCard` mintára.
- `MatchDetailContent`: a pre-match szekcióban a `PrematchMetricsBlock` után `if let forebet = detail.insight?.forebet { ForebetInsightView(insight: forebet) }`.
- A `MatchDetailSection` dostupnost/enum változatlan (a kártya a pre-match szekció része).

- [x] **Step 1: Write failing test** `ForebetInsightViewTests`: a nézet létrejön forebet insighttal és a prezentációs szövegek (cím, piac-cím, „Nem ellenőrzött előrejelzés”) elérhetők; `MatchInsightViewTests`-hez hasonló minta.
- [x] **Step 2: Run** az app teszteket (`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project apps/FootballApp.xcodeproj -scheme FootballApp -destination 'platform=macOS' -only-testing:FootballAppTests`) → FAIL.
- [x] **Step 3: Implement** a nézetet és a beszúrást; frissítsd a UI fixture-t.
- [x] **Step 4: Run** `xcodebuild test -only-testing:FootballAppTests` → PASS.
- [x] **Step 5: Valódi macOS ellenőrzés**: építsd/telepítsd az appot a meglévő scripttel (`./scripts/install-football-app.sh` — vagy a projekt aktuális útja), nyisd meg egy forebet-only és egy forebetes meccs részletezőjét a dev DB-ből; screenshot; ellenőrizd a magyar szövegeket és a forrás/idő jelölést.

---

### Task 9: Dokumentáció, checkpoint, záró kapuk

**Files (v2 repo):**
- Modify: `README.md` (frissítés a forebet integrációról, rövid, mért számokkal)
- Modify/Create: `docs/operations/research-source.md` (Forebet szakasz: bridge, merge, policy, as-of, rollback)
- Create: `docs/checkpoints/2026-12-21/checkpoint.md` (ha még nincs; a meglévő checkpoint végére új szakasz vagy külön napi fájl a projekt szokása szerint)
- Modify: `docs/superpowers/plans/2026-12-21-forebet-research-integracio.md` (checkboxok)

- [x] **Step 1:** `./scripts/check-foundation.sh`, `cargo test --workspace -- --test-threads=1`, `cargo clippy --workspace --all-targets -- -D warnings`, `scripts/check-swift.sh`, app tesztek, `python3 docs/api-schema.py --validate` (research) → mind zöld, eredmények rögzítve.
- [x] **Step 2:** Teszt-DB üres (`./scripts/db-check.sh`), dev DB ellenőrzések (integrity/dedupe/lefedettség mérések) rögzítve a checkpointban.
- [x] **Step 3:** Commit path-specifikusan (csak a forebetes fájlok; a nem kapcsolódó módosítások kimaradnak), pl. több commit a taskok szerint vagy egy záró commit; push a felhasználó korábbi felhatalmazása szerint (AGENTS §11).
