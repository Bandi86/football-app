# Forrás-képesség katalógus és összehangolási térkép (2026-12-24)

Cél: pontosan nyomon tartani, **melyik forrás mire képes**, mit ad ki, milyen
formában és korláttal, valamint a v2 kanonikus rendszer hogyan rakja össze a
meglévő információkat — hogy ha az egyik forrás nem ad meg valamit, a másik
képes legyen kiegészíteni.

A számok a `football_v2_dev` adatbázisból és a
`~/Library/Application Support/FootballResearch` 2026-12-18…12-24-i
fájljaiból mért értékek (1888 lezárt meccs a 7 napos ablakban).

## 1. Az összeállítási lánc két útja

**A) Élő útvonal (worker, `stage.observation` alapú):**
`ops.source_policy` → `scheduler::generate_jobs` → `tick::process_job`
(fetch → `raw.artifact` → `stage.observation`) →
`NormalizedDay::grouped_from_observations` (kapcsolás:
`source_record_key == match_core.source_record_key`) →
`Canonicalizer::materialize` (`fact.*`, `fact.provenance` csak az 5 core
mezőre) → `verify_and_publish` (verification + publish gate + odds trust) →
API (`/v1/day`, `/v1/match/{id}`).

**B) Offline töltés (CLI, közvetlen `fact.*` írás, `stage.observation` nélkül):**
`research-odds-import`, `team-stats-import`, `player-import`,
`incident-import`, `statsinfo-import`, `research-match-link`,
`match-insight-import`, `incident-import`. Ezek `identity.source_entity_ref`
alapján kötnek (nincs név-találgatás), napi tranzakcióban írnak, és
`ops.audit_event`-tel auditáltak. A két út együtt adja a teljes képet; a
`fact.provenance` csak az A) útra terjed ki, a B) útnál a
`source_id + captured_at + ops.audit_event` a nyomon követés.

## 2. A „tegnapi” MCP rendszer (`uf-mcp`)

- Konfiguráció: `~/.config/opencode/opencode.json` → `uf-mcp`
  (`/Users/susleczandras/Documents/Code/uf-mcp/.venv/bin/python -m uf_mcp`,
  Camoufox/Scrapling böngészővel, `UF_MCP_DATA_DIR`).
- Képességei: 20 `uf_*` tool (`uf_status`, `uf_sources`, `uf_day`, `uf_match`,
  `uf_gaps`, `uf_gap_plan`, `uf_forebet`, `uf_odds`, `uf_research_match`,
  `uf_player_dossier`, `uf_news`, `uf_transfers`, `uf_live`,
  `uf_verify_table`, `uf_fetch`, `uf_web_search`, `uf_source_query`,
  `uf_snapshot`), adapterek: SofaScore, BetExplorer, ESPN, LiveScore,
  Forebet, Transfermarkt, RSS, emberek.
- **Kimenet 1 — detail (BEKÖTVE):** a `raw/details/*.ufmcp.json` és
  `forebet-*.json` / `livescore-*.json` (`object: uf_mcp_detail`,
  `source: sofascore`) 16 mezőjét
  `FootballResearch/docs/api-export.py:_merge_ufmcp_detail` pótlja a
  `api/v1/matches/YYYY/MM/DD/*.json` kimenetbe, **csak a hiányzókat**:
  `events`, `lineups`, `team_statistics`, `player_statistics`, `shotmap`,
  `momentum`, `referee`, `venue`, `attendance`, `round`, `halftime`,
  `officials`, `injuries`, `commentary`, `fan_poll`. Ezeket a v2 offline
  importjai már feldolgozzák.
- **Kimenet 2 — odds (NINCS BEKÖTVE):** `raw/odds-YYYY-MM-DD.json`
  (`sources['uf-mcp']`: 2026-12-24-én `outbox_files=15`,
  `outcomes_added=6`, `conflicts=3`; plusz `betexplorer` 5 sor, `espn` 1).
  A v2 `ResearchAdapter` csak `daily/` és `detail:`/`odds:<uid>` fájlokat
  olvas, ezt a napi összesítő feedet nem → a 6 kiegészítés eddig elveszett.

## 3. Forrás × adatcsoport képességtáblázat

Jelölés: **K** = kanonikus tábla, amelybe az adat kerül; `—` = nem ad.

### 3.1 Research napi envelope és detail fájlok (`research` source)

| Forrás / UID prefix | Meccsalap | Eredmény | Keret / játékos | Esemény | Csapatstat | Matchstat / xG | Lövés (shotmap) | Időjárás / venue | Bíró / tisztségviselő | Odds | Insight (H2H/tabella/forebet) |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `espn:*` (`_espn`, `espn-ID.json`) | K `core.match` | K `core.match_result` | K `lineups`, `player_stats` (29 üres keret) | K `incidents` | K `team_stats` (ESPN `home`/`away`) | K `match_stats` (xG) | K `match_shots` | K `match_environment` | K `match_official`, `referee_entity_id` | `odds.markets` 517 fájl (1X2/BTTS/DC/OU) | K `match_insight` |
| `livescore:*` (`_ls`, `livescore-ID.json` uf_mcp_detail) | K `core.match` | K `core.match_result` | K `lineups`, `player_stats` | K `incidents` | K `team_stats` (`groups`) | K `match_stats` | K `match_shots` | K `match_environment` | K `match_official` | `odds.markets` 223 fájl (1X2/BTTS/DC/OU) | K `match_insight` |
| `forebet:*` (`_fb`, `forebet-ID.json` uf_mcp_detail) | K `core.match` | K `core.match_result` | — | K `incidents` | K `team_stats` (`groups`) | K `match_stats` | K `match_shots` | K `match_environment` (1 hiány) | — | `odds.markets` 3 fájl; **előrejelzés ≠ ár** | K `match_insight.forebet` |
| `fm:*` (`_fm`, régi FotMob) | K `core.match` | K `core.match_result` | K `lineups` | K `incidents` | `groups` formátum | — | — | K `match_environment` | — | — | K `match_insight` |
| `uf-mcp` SofaScore (detail merge) | — | — | pótlja, ha üres | pótlja, ha üres | pótlja, ha üres | — | pótlja, ha üres | `venue` pótlja | `referee`/`officials` pótlja | lásd odds feed | `injuries`, `commentary`, `fan_poll` |

### 3.2 Egyéb kanonikus források

| Forrás | Ütemezés (`source_policy`) | Mit ad pontosan | Korlát / státusz | Kiegészítő szerep (12-18…24 mért) |
|---|---|---|---|---|
| `footballdata` | `rust_http`, live, discovery 1440 perc | `match_core`, `match_stats` (12 mező, **xG=NULL**), `match_referee`, `match_odds` (1X2+OU, B365/BW/WH/PP/SK/Max/Avg/BFE/PSC) | csak ~178/1888 meccs (meghatározott ligák) | `match_stats` 133 egyedi meccs, `odds` 31 egyedi meccs |
| `tipplap` | `rust_http`, canary, 1440+360 perc | `match_core` + `match_odds` (1X2 + BTTS + OU1.5–4.5 + DC + DNB + handicap + clean sheet, `Tippmix`, `opening`) | 12-24: 2834 sorból **csak 14 meccs** áras (visszaesés); `markets` ág gate/trust nélkül | `odds` 235 meccs (ebből részben egyedi), **egyedüli BTTS-forrás** a napi feedben |
| `openfoot` | `rust_http`, canary, enabled, 1440 perc | `match_core`, `team_identity` | nem ír odds/stats | fixture-kiegészítő |
| `statsinfo.co` | **nincs worker-job**, CLI-only | `match_stats` (xG + 24–33 stat), `match_team_stats`, `match_incidents` (csak ha nincs research), `match_player_stats`, `match_lineups` | feed **HTTP 502**, utolsó sikeres 2026-12-21 | `lineups` **42 egyedi meccs**, `match_stats` 103 egyedi, `tstats` kiegészítő |
| `flashscore` | **nincs élő adapter**, örökölt import | `match_stats`, `match_team_stats` | nincs automatikus frissítés | `tstats` **131 egyedi meccs**, `mstats` kiegészítő |
| `understat` | nincs élő adapter | kizárólag xG archívum | web 200 de üres héj (DECOY) | `match_detail.rs` xG `COALESCE` fallback |
| `fotmob` | `canary`, **disabled** | (korábban `__NEXT_DATA__`: sérülések, lineup, odds, stats) | API 403 2026-12-01 óta | jelenleg nem használható |
| `soccerway` | `obscura`, `canary`, **disabled** | naptár, eredmény, statisztika | ~16 s/oldal, JS-renderelt | csak lassú tartalék |
| `v1-import` | nincs élő adapter | `match_core`, `match_odds` (történelmi), `stage.observation` | archívum | `date_only` placeholder forrás |

## 4. Keresztforrásos összehangolás: mit ír össze a v2 ma

| Kanonikus tábla | Források (12-18…24, 1888 lezárt meccs) | Egyedi kiegészítés (`research` nélkül) | Összeállítási szabály |
|---|---|---|---|
| `fact.match_insight` | research 1879 | 0 | egyetlen forrás |
| `fact.match_environment` | research 1753 | 0 | `research > captured_at` |
| `fact.match_lineups` | research 373 + statsinfo 42 | **42** | `research > ...` (keret mezőnként) |
| `fact.match_player_stats` | research 355 | 0 | `research` |
| `fact.match_stats` | research 425 + statsinfo 244 + footballdata 178 + flashscore 131 | **133** | adattartalom > `research` > `statsinfo` > `understat` > `captured_at`; **xG `COALESCE` 4 forrásból** |
| `fact.match_team_stats` | research 401 + flashscore 131 + statsinfo 241 | **131** | forrás-onkénti teljes csere, `match_detail` összefogja |
| `fact.match_incidents` | research 1557 + statsinfo 112 | **1** | `research` elsőbbség, statsinfo csak ha nincs |
| `fact.odds_quote` | research 475 + tipplap 235 + footballdata 178 | **31** | **`match_detail.rs` egyetlen snapshotot választott `source_id` szerint → 156 meccsen 6607 quote / 3044 piac esett ki a kijelzésből** |

## 5. Ismert képesség-szakadások és javítási sorrend

1. **Odds-megjelenítés összeállítása (`match_detail.rs`)**: egy snapshot helyett
   `trust_state > market_count > captured_at` a metaadathoz + mezőnkénti
   `COALESCE` minden snapshot piacaiból → 6607 quote visszanyerése.
2. **`uf-mcp` odds feed (`raw/odds-DATE.json`) v2 bekötése**: az `outcomes_added`
   és `betexplorer`/`espn` sorok auditált importja `fact.odds_quote`-ba.
3. **Képesség-alapú hiányjelentés**: `footballctl` / SQL riport, amely
   adatcsoportonként mutatja a fedettséget, az egyedüli forrásokat és a
   rendelkezésre álló tartalékot (lásd `docs/checkpoints/2026-12-22/checkpoint.md`).
4. **Forrás-oldali hiányok (nem összerakási bug)**: 29 üres ESPN keret,
   1 `team_id`-nélküli `player_statistics`, 1 `weather`, tipplap odds
   visszaesése (14 meccs), statsinfo.co 502, FotMob 403.
