# statsinfo.co — új statisztika-forrás feltárása és beépítése a v2-be

Státusz: terv (2026-12-17), Fázis 1 implementálható
Szerző: Hermes + Bandi
Kapcsolódó: `docs/research/source-catalog.md`, `AGENTS.md` §6–7

## 1. Cél

A user talált egy oldalt (`https://statsinfo.co/stats/all/1/?guid=…`), amely
`xG`-t és részletes meccs-statisztikát ad a jelenlegi források hiányában.
A feladat: az API teljes feltárása, a v2 sémába illesztése, csapatnév-kezelés
(nem lehet vakon névre linkelni), mentés helye és ütemezése.

A v2 mai állapota (mért, 2026-12-17, 30 napos ablak):

| verseny | finished | van `match_stats` | van xG |
|---|---|---|---|
| Premier League | 130 | 130 | 50 |
| La Liga | 111 | 111 | 46 |
| Serie A | 108 | 108 | 48 |
| Bundesliga | 100 | 100 | 46 |
| Ligue 1 | 96 | 96 | 42 |
| Serie C | 124 | 62 | 0 |
| National 1 (FR) | 95 | 0 | 0 |

Összesen: **9321 finished, 3757 `match_stats`, 1144 xG** → az xG a meccsek
12%-án van meg. A statsinfo a nagy ligákban meccsenként ad xG-t és 24–33
csapatstatisztikát, tehát a hiány épp itt a legnagyobb.

## 2. API leltár (teljes)

### 2.1 Transzport és jog

- Base: `https://d3skketn98dcjt.cloudfront.net/apiv3/` (CloudFront CDN).
- **Nincs Cloudflare, nincs auth, nincs cookie, nincs API-kulcs.** A `curl_cffi`
  és a sima `curl` is 200-at ad (a `statsinfo.co` oldal maga Cloudflare-es,
  de az API nem).
- `robots.txt` a CDN-en: **HTTP 404** (nincs fájl). A worker robots-kapuja
  `NoRobots` verdiktet ad, ami nem `Blocked` → a rendszer engedélyezné.
  **Jogi bizonytalanság:** nincs licenc, nincs ToS link az API-n; a
  `statsinfo.co` a `_MOOSH_` konfigban `clientId: "whitelabel"` (fehércímkés
  termék). Ezért a forrás **csak olvasható enrichmentként** kerül be, nem
  lesz belőle kanonikus verseny/csapat/meccs létrehozás (lásd 5. pont).
- Minden kérés `?o=dt` paramétert kap (a JS így hívja). Nyelv: `lg=en`
  (alapértelmezett; a magyar `lg=hu` ugyanazt a JSON-t adja vissza,
  a látható nevek angolok maradnak).
- **Megbízhatóság (mért):** 200 mért kérésből ~3% 502 Bad Gateway, és
  előfordul HTTP/2 stream reset (`curl: (92)`). → retry kötelező
  (3 próba, exponenciális szünet), a fetcher HTTP/1.1-et használ.

### 2.2 Végpontok

| végpont | mit ad | méret (mérve) |
|---|---|---|
| `feed/1/{YYYY-MM-DD}/` | napi meccslista (minden liga) | 48–560 KB, 97–1472 meccs |
| `competition/1/` | ligalista: `id`, `name`, `countryCode`, `country`, `cup`, `gender`, `seasonId`, `season` | 162 KB, 909 liga |
| `competition/1/{compId}/` | meccsek (recent ≤150, upcoming ≤230), `teams`, `stats` (szezon-összesítő), `seasonId` | 226 KB (PL) |
| `game/1/{gameId}/` | **meccs részletek**: `stats` (24–27), `pstats`, `events`, `lu1/lu2`, `bn1/bn2`, `sub1/sub2`, `formation1/2`, `periods`, `coach1/2`, `venue`, `ref`, `preview` | 2–15 KB, 190 ms/kérés |
| `team/1/{teamId}/` | csapat info, ligák, keret, utolsó/jövő meccsek | 96 KB |
| `standings/1/{compId}/` | tabella (`table` lista) — **csak egyes ligákra** (PL `26` → `null`, a liga belső `comps[].id` `15` → működik) | — |
| `player/1/{playerId}/` | játékos: info, csapatok, statisztika | 15 KB |
| `h2h/1/{teamA}/{teamB}/` | head-to-head (a mintában üres `{}`) | 52 B |

**Paraméterek:** csak `?o=dt` (+ `lg`). Nincs dátumtartomány, nincs lapozás a
feeden; napra 1 kérés. A `feed` a **helyi (CE(S)T) napot** fedi: mért
`2026-12-15` feed = UTC `12-15 08:30` → `12-16 01:00`, `2026-12-16` =
`12-16 08:30` → `12-17 02:00`; a két nap között **0 átfedés** (külön game ID-sor).
A `game/1/{id}/` `dateT` UTC milliszekundum; a `periods` a félidejű állást is
adja (`1T`/`2T`/`ET`/`Pen`).

**Visszamenőleges mélység (mért):** 2026-12-17 ✓, 2026-11-01 ✓ (1290 meccs),
2025-05-10 ✓ (1472 meccs, stats 27, xG ✓), 2023-12-15 ✓ (2 meccs),
2021-05-10 = 0, 2019-05-10 = 0. Tehát ~2023-tól van érdemi adat, azon belül
a legutóbbi szezonok teljesek.

**Tiltás/limit:** nincs dokumentált; a gyakorlati határ a CDN rate limitje
(nem mért). A saját policy-budget (lásd 6.3) véd.

### 2.3 Mezőleltár — `game/1/{id}/`

- `stats[]`: `{key, s1, s2}` — 24 (kispad nélkül) … 27 kulcs:
  `xG`, `Ball Possession (%)`, `Big Chances`, `Shots`, `Shots on Goal`,
  `Shots Blocked`, `Shots inside Box`, `Shots outside Box`, `Hit Woodwork`,
  `Fouls`, `Corner Kicks`, `Throw Ins`, `Saves`, `Free Kicks`, `Offsides`,
  `Passes Total`, `Passes Completed`, `Touches in the Opposition Box`,
  `Tackles Total`, `Tackles Completed`, `Crosses Total`, `Crosses Completed`,
  `Interceptions`, `Clearances` (+ egyes ligákban: `Aerial won`, `…`).
- `events[]`: `{type, side(1|2), min, ct, pl, plId, assist{id,pl}}`;
  típusok: `goal`, `og`, `yc`, `rc`, `pen` (büntető), `sub` (külön `sub1/sub2`).
- `pstats`: `{ "<plId>": [22 string] }` — **fix oszlopsorrendű tömb**,
  a meccs-összeg → `stats` egyezések alapján a jelentés részben
  azonosítható (`[7]`=Shots, `[10]`=Passes Completed, `[16]`=Fouls,
  `[18]`=Interceptions, `[19]`=Clearances, `[5]`=rating, `[6]`=xG,
  „10/34 (28%)” formátumú passz/szerelés/párharc arányok). **A teljes
  22 oszlop jelentése nem bizonyított** → Fázis 2.
- `lu1/lu2`: kezdők `{plId, pl, cnt, num, pos}`; `bn1/bn2`: kispad;
  `sub1/sub2`: `{min, side, outPl, outPlId, inPl, inPlId}`.
- `formation1/2`: „4-2-3-1”; `coach1/2`: gyakran üres; `venue`, `ref`: a
  mért mintában `null` → **nem hoz új információt** a v2-ben meglévőhöz.
- `periods`: `[{c:"1T",s1,s2,sh},…]` → félidejű eredmény.
- `status`: `FT`, `Pen` (tizenegyesek után), `AET`, `Pst`, `-` (scheduled),
  `Canc`, `AW`, … (szótár: `_MOOSH_` `status`).

### 2.4 Mezőleltár — `feed/1/{date}/`

`game{}` map game-id → `{id, sportId, compId, dateT, side1, side2, side1Id,
side2Id, status, stC, score1, score2, rc1, rc2, periods, videos, evs}`.
A `compName` a feedben **nincs** (a game endpointban van), a ligát a
`compId`-ból kell feloldani a `competition/1/` listával.

## 3. Illesztés a v2 sémába

| statsinfo mező | v2 tábla.oszlop | megjegyzés |
|---|---|---|
| `stats.xG` s1/s2 | `fact.match_stats.home_xg/away_xg` | a hiány fő oka |
| `stats.Shots` | `…home_shots/away_shots` | |
| `stats.Shots on Goal` | `…home_shots_on_target/…` | |
| `stats.Corner Kicks` | `…home_corners/…` | |
| `stats.Fouls` | `…home_fouls/…` | |
| `stats.Corner Kicks` + `rc1/rc2` | `home_red/away_red` | `rc1/rc2` a game/feed tetején |
| `stats` teljes 24–27 kulcsa | `fact.match_team_stats` (`side`,`stat_key`,`value`) | a v2 `canonical_stat` a kulcsok egy részét ismeri (`total_shots`, `corners`, `fouls`, `offsides`, `saves`, `ballpossession`, `xg`…); a többit (Throw Ins, Free Kicks, Crosses, Touches, Tackles, Interceptions, Clearances, Hit Woodwork, Shots inside/outside box, Big Chances) **név szerint** kell írni |
| `events[]` | `fact.match_incidents` (`incident_type`,`side`,`minute`,`player_name`,`related_player_name`) | a v2 értékkészlete: `Goal`, `Card`, `Substitution`, `MissedPenalty`, `PenaltyShootout`, `Half`, `AddedTime`, `VAR`, `Comment`; a `og` → `Goal`+detail, `yc` → `Card` (yellow), `rc` → `Card` (red), `pen` → `Goal`/`MissedPenalty` |
| `feed.score1/score2` (FT), `periods` | `core.match_result` / `fact`-lánc | **csak ellenőrzésre**, nem írunk eredményt (a v2-nek van saját forrása) |
| `lu1/lu2/sub1/sub2` | `fact.match_lineups` (`player-import` minta) | Fázis 2 (a v2 `player_import` ezt a research JSON-ból tölti) |
| `pstats` | `fact.match_player_stats` (`stat_key`,`side`,`value`) | Fázis 2 — az oszlopok jelentése előbb bizonyítandó |

**Amit NEM ad:** venue, referee, odds, sérülések, tabella többségére
(`standings` hiányos), jelenlegi forma. Ez a v2 meglévő forrásaival
(research/ESPN) marad.

**Amit a v2 nem tud:** az xG jelenleg a meccsek 12%-án van; a statsinfo
nagy ligákban közel 100%-on adja (PL 130/130 meccsnél volt stats, ebből
50 xG → a statsinfo ezt a rést töltené: a PL-mintában 11/11 `pstats`-szel
és xG-vel).

## 4. Csapatnév-kezelés (mérés + szabály)

A statsinfo nevei rövidítettek („Manchester Utd”, „Nott. Forest”, „Leeds”,
„Brighton”, „Ipswich Town”, „Hull City”), a v2 kanonikus nevei hosszabbak
(„Manchester United”, „Nott'm Forest”, „Leeds United”, „Brighton & Hove
Albion (…)”).

**Mért egyezés (2026-12-15/16 feed, 708 csapat-oldal):**
- 336 (47%) → **egyértelmű** reviewed-alias egyezés (`fold` + `identity.alias`
  `status='reviewed'`);
- 30 (4%) → **többes** (azonos nevű, különböző országú csapat: „Manchester
  City”, „Barcelona”, „Sevilla”, „Crystal Palace”…) → **fail-closed**;
- 342 (48%) → **nincs alias** (főleg U-21/U-19 csapatok, izraeli/kis ligák,
  „Club Brugge W”).

**A v2-ben MÁR bent lévő aliasok** a statsinfo névformákra: `Hull City`→Hull,
`Leeds`→Leeds United, `Newcastle`→Newcastle United, `Tottenham`→Tottenham
Hotspur, `Nott'm Forest`→Nott'm Forest, `Man City`→Manchester City,
`Wolves`→Wolverhampton Wanderers, `Arsenal`→Arsenal… → a kulcs nem az, hogy
minden név új, hanem hogy a **verseny országkódjával** (a `competition/1/`
listában ott van: `countryCode: "GB-ENG"`) szűkíteni kell, mert a puszta
név a világ 20 országában él (pl. „Arsenal” → 23 alias-sor, köztük ukrán,
orosz, román csapatok).

**Szabály (fail-closed, nincs fuzzy):**
1. A verseny országkódja a `competition/1/` listából (`countryCode`), a
   `GB-ENG`/`GB-SCT`/`GB-WLS` kezelése a v2 `canonical_country_code`-jával
   egyezően (`GB` → a liga saját kódja).
2. Csapatnév → `fold_name` → `identity.alias` (reviewed) szűrve
   `country_code` + `gender` + `age_group` + `branch` kontextussal.
3. Pontosan 1 entitás → link; 0 vagy >1 → **nem linkelünk** (a meccs kimarad,
   a link-naplóba kerül). Új aliast/entitást NEM hozunk létre.
4. A `source_entity_ref` kulcsa `statsinfo:<game_id>`, `method='exact_external_id'`,
   `status='active'`, `reviewed_by='statsinfo-import'` — ugyanaz a minta mint
   a `research_match_link`/`understat` esetén.

**Ez nem lesz meg a Fázis 1-ben:** a 48% utánpótlás/kis-liga csapat
(a 708-ból 342) — ez tudatos: a v2-ben is csak utánpótlás-entitás vagy
nincs meg. A fedettség a nagy ligákban a cél (PL 20/20, La Liga 20/20 stb.).

## 5. Illesztés a v2 rendszerbe — mit választunk és miért

Három út közül a **B)**:

- **A) Új SourceAdapter + napi policy** (a `research` mintájára): napi
  `feed` job → `match_core`/`team_identity` observationök → `Canonicalizer`.
  **Kockázat:** a `Canonicalizer` a kanonikus meccset a verseny+csapat+kickoff
  hármasból keresi; a statsinfo rövid nevekkel és saját verseny-névvel
  („ENGLAND: Premier League”) jön, így külső forrásként **új verseny- és
  csapat-entitásokat szülne** (duplikátum) — ez ellentmond a `fail_closed`
  elvnek és a `dedupe`/`withheld` gépezetet terhelné. Az `identity_mode`
  `fail_closed` mellett a 48% ismeretlen csapat miatt a nap nagy része
  kimaradna, a maradék pedig review-tömeget hozna.
- **B) Enrichment CLI** (választott): `footballctl statsinfo-import` —
  letölt + cache + **a MÁR LÉTEZŐ kanonikus meccshez linkel** (kickoff +
  csapat-entitás) → közvetlenül a `fact.match_stats`, `fact.match_team_stats`
  (és Fázis 2: `fact.match_incidents`, `fact.match_player_stats`) táblákba
  ír. **Nincs új kanonikus meccs/csapat/verseny.** Ugyanaz a minta, mint a
  `team-stats-import`/`incident-import`/`player-import` (offline) és az
  `understat` (amelyik 15932 `fact.match_stats` sort tett be `stage.observation`
  nélkül, `ops.source='understat'`-tal).
- **C) Mindkettő:** a B) adja az adatot, az A) később csak *új meccsek
  felfedezésére* (a v2-ben nem létező meccsek). **Most nem** — a duplikátum-
  kockázat miatt.

**Az enrichment írás rendje (tranzakciónként, naponta):**
1. `ops.source` sor `statsinfo` (idempotens `INSERT … ON CONFLICT (code)`).
2. Nyers JSON mentése a `raw.capture`/`raw.artifact`-ba **vagy** a
   `DATA_DIR/statsinfo/YYYY/MM/DD/*.json` alá (a `research` helyi fájl-mintája;
   a `raw.capture` út a `worker`-é — Fázis 1 a fájl-cache-t választja,
   egyszerűbb és a `research`-szel azonos).
3. Link: `core.match` kikeresése a **már meglévő** meccsekből
   (`kickoff_at` + `home_team_id`/`away_team_id`, illetve a meccs éppen
   `date_only` párja ±1 nap), a statsinfo csapatnév → v2 entitás (4. pont).
   Ha nincs egyértelmű találat: kihagyjuk, `statsinfo_link_skip` audit.
4. Írás: `fact.match_stats` (xG, lövések, szögletek, faultok, lapok),
   `fact.match_team_stats` (a statsinfo `stats` teljes listája),
   Fázis 2: `fact.match_incidents` (események), `fact.match_player_stats`.
   A `captured_at` a letöltés ideje (UTC). A `source_id` a `statsinfo` sor.
5. `ops.audit_event` (`action='statsinfo_import'`, `subject_kind='match'`).
6. A meglévő `reverify`/`publish_gate` **nem** fut: a forrás nem kanonikus
   (nem ír `core.match`-et, nem befolyásolja a gate-et). Az API
   `match_detail` a `fact.match_stats` LATERAL-jában a `research` után
   preferálja; a statsinfo sor a `research` mögé kerüljön: a jelenlegi
   rendezés `ORDER BY (src.code='research') DESC, (src.code='understat') ASC,
   captured_at DESC` → a **statsinfo a `research` után, az `understat` előtt**
   kerül sorba (a `understat`-tal egy szinten, de xG-t is ad). Ez a
   `match_detail.rs` 1 soros rendezés-bővítése.

## 6. Ütemezés és mentés

### 6.1 Mikor

- A `feed/1/{date}/` a **helyi napot** fedi (UTC 08:30 → másnap 02:00).
  Ezért a **tegnapi nap** a legkorábban teljes: 02:00 UTC után.
  A napi kör: **06:30 UTC (07:30 CET)** — a v2 napi zárása (07:30) előtt,
  a `research` napi fájlja (07:38) után — vagy 08:30 UTC-kor, hogy a
  research-szinkron után fusson. Javasolt: **08:45 UTC = 09:45 CET**,
  naponta 1x a tegnapi napra + a mai napra egy „élő” frissítés a
  befejezett (`FT/Pen/AET`) meccsekre.
- A visszamenőleges feltöltés (2025-05-10 → ma) egyszeri, kézi
  `--from/--to` paraméterrel, naponta legfeljebb N nap (budget).

### 6.2 Milyen sűrűn

- Napi 1 discovery (tegnap) + 1 refresh (ma, csak a befejezett meccsek).
- Heti 1 „backfill” (utolsó 7 nap, a kimaradt linkek pótlására).
- Élő meccsre NEM kell külön (a v2-nek a saját élő forrása van).

### 6.3 Mennyi kérés (budget)

- Egy nap: 1 feed + a meccsek `game/` részletei. Mért: 190 ms/kérés,
  207 meccs → ~40 s, ~25 MB. Egy liga „top” (PL) 150 meccs → 1 perc.
- **Policy-budget:** `daily_budget=300` kérés/nap (egy napi teljes kör
  ~210 kérés), `min_delay_ms=300`, `jitter_ms=100`, `breaker_threshold=5`,
  `cooldown=900 s`, `max_bytes=4 MiB`. A kérések szekvenciálisak.
- A letöltött JSON-ok a `DATA_DIR/statsinfo/YYYY/MM/DD/` alá (napi ~1-3 MB),
  a `game/` részletek `game-<id>.json` néven. Retenció: 90 nap
  (a napi kör után a régebbi törölhető).

### 6.4 Hova

- `ops.source` `statsinfo` (fail_closed, az enrichment forrása).
- `fact.match_stats` (xG + a kanonikus mezők) — **a hiány fő célpontja**.
- `fact.match_team_stats` — a teljes statisztika-lista.
- Fázis 2: `fact.match_incidents`, `fact.match_player_stats`.
- `identity.source_entity_ref` — `statsinfo:<game_id>` ↔ `core.match.id`.
- `ops.audit_event` — minden nap/meccs.

## 7. Kockázatok és őrök

| kockázat | őr |
|---|---|
| Nincs licenc/ToS az API-n (whitelabel termék) | csak enrichment, nincs kanonikus entitás; a forrás a source-catalogban „jog tisztázásra váró” jelölést kap; a user döntése a beépítésről |
| Nincs `robots.txt` (404) | a worker `NoRobots`-t ad; mi nem a worker úton megyünk, és kérésenként 300 ms szünet + napi budget |
| 502 / HTTP2 reset (~3%) | retry 3x exponenciális szünettel, HTTP/1.1; a hibás napot a következő kör újrapróbálja |
| Ismételt letöltés duplikál | `fact` upsert `(match_id, source_id)` kulcson; a nap újrafuttatása idempotens (a `fact` sorok `DELETE … WHERE match_id=$1 AND source_id=$2` + insert, mint a `write_stats`) |
| Névhasonlóság (többes találat) | fail-closed: csak 1 egyértelmű alias-entitás linkel |
| Forráskonfliktus a v2 eredménnyel | a statsinfo **nem** ír `core.match_result`-ot, `core.match`-et, csapatot, versenyt — csak `fact` statisztikát |
| Elavult `pstats` oszlopjelentés | Fázis 2 csak bizonyított mapping után; addig `mark`-olt, nem írjuk |
| `standings` hiányos | nem használjuk |

## 8. Lépések (Fázis 1)

A. `crates/ingest/src/statsinfo.rs` — parser + normalizálás (JSON → `StatsinfoGame`,
   `StatsinfoFeed`, `stat_key` mapping, `events` → `NormalizedIncident`-kompatibilis alak).
   Egységtesztek fixture JSON-okkal.
B. `bins/footballctl/src/statsinfo_import.rs` — letöltés (`RustHttpFetcher`,
   retry), cache, link (`kickoff + folded alias` a 4. pont szerint),
   írás (`fact.match_stats`, `fact.match_team_stats`), `--apply`/dry-run,
   `--from/--to`, `--limit`, audit.
C. `bin/footballctl` subcommand: `statsinfo-import --from --to [--apply] [--limit N]`.
D. `match_detail.rs` forrás-preferencia: `statsinfo` a `research` után,
   `understat` előtt.
E. Kapuk: `cargo fmt`, `clippy -D warnings`, `cargo test` (a teljes
   workspace, fájlba mentve), `db-reset`.
F. Mért verifikáció: dry-run a dev DB-n (linkelési arány, xG-vel bíró
   meccsek száma), majd `--apply` egy napra (pl. 2026-12-16) és az API
   `/v1/match/{id}` xG-jének ellenőrzése.

## 9. Nyitott pontok (Fázis 2)

- `pstats` 22 oszlop teljes jelentése (a `[5]` rating, `[6]` xG, `[7]` shots,
  `[10]` passes completed, `[16]` fouls, `[18]` interceptions, `[19]`
  clearances, `[20]`/`[21]` bizonytalan; arány-mezők „10/34 (28%)”).
- `lu1/lu2/sub1/sub2` → `fact.match_lineups` (a `player-import` mintájára).
- `standings` a működő liga-ID-n (`comps[].id`) — a tabella-pótlás értéke
  kérdéses (a v2-nek van saját tabellája).
- A `team/1/{teamId}/`, `player/1/{playerId}/` végpontok — szezon-statisztika
  (Fázis 2-nél nagyobb munka, most nem).
- Jogi tisztázás: a statsinfo.co licenc/ToS-a (a user döntése, ha a
  forrás élesedik).

## 10. Elfogadási kritérium (Fázis 1)

- `footballctl statsinfo-import --from 2026-12-16 --to 2026-12-16` dry-run
  legalább 10 PL/La Liga/Serie A/Bundesliga/Ligue 1 meccset linkel,
  `--apply` után a `fact.match_stats`-ban megjelenik az `home_xg/away_xg`,
  a `fact.match_team_stats`-ban a statsinfo `stats` kulcsai.
- A `cargo test --workspace` zöld, `clippy -D warnings` zöld, `fmt --check` zöld.
- Az API `/v1/match/{id}` a statsinfo xG-jét adja (ha nincs `research` xG),
  és a meccs `captured_at`-je a letöltés ideje.
- A forrás nem hozott létre új `core.match`/`core.team`/`core.competition`
  sort (DB-diff 0).

## 11. Fázis 1 lezárva (2026-12-17) — folytatás 2026-12-18

**Kész (commit `c1d7a42`):** a parser (`crates/ingest/src/statsinfo.rs`),
a `footballctl statsinfo-import` CLI (dry-run/apply/limit, cache, link,
`fact.match_stats` + `fact.match_team_stats` + `source_entity_ref` + audit),
a `match_detail.rs` forrás-preferencia (`research` → `statsinfo` →
`understat`), a `scripts/v2-imports.sh` órás kör, a telepített bináris
cseréje, a forráskatalógus-bejegyzés és a checkpoint §10.

**Mért eredmény:** 4 nap (12-13..12-16) → 285 `statsinfo:*` ref,
189 `fact.match_stats` (89 xG), 5134 `fact.match_team_stats` sor.
A teljes világmezőnyben a link ~25% (12-16: 38/189, `no_team` 117,
`no_match` 34) — ez a holnapi munka.

**A user holnapi (2026-12-18) döntése:** teljes integráció + automatizálás,
országonként/ligánként aliasok, hogy ne legyen duplikáció; jóval nagyobb
lefedettség + visszamenőleges backfill.

**A folytatás tervpontjai:**

1. **Liga-/országtérkép mérés:** `competition/1/` (909 liga / 174 ország)
   ↔ v2 `core.competition` (ország+szint+név) párosítás; mekkora a valódi
   lefedettség (hány ligában van v2 meccs, hányhoz van statsinfo adat).
2. **Alias-felvétel országonként/ligánként:** a `no_team` listából a hiányzó
   nevek → `identity.alias` (reviewed), `fold_name` one-to-one ellenőrzéssel;
   nem hozunk létre entitást. Cél: a top-5 liga 100%, majd a többi ország.
3. **Teljes backfill:** `--from/--to` (2025-05-10..2023-12-15 tartomány),
   `--limit`-tel, óvatos rate limittel; a napi kör változatlanul fut.
4. **Fázis 2:** `pstats` → `fact.match_player_stats`; `lu1/lu2/sub1/sub2` →
   `fact.match_lineups`; `events` → `fact.match_incidents`
   (`statsinfo::map_event` kész).
5. **Automatizálás:** a napi órás kör megvan; kell még hibalista jelentés
   (`no_team` top ligánként) és lefedettség-mérés (xG % a 13 ligában és a
   teljes mezőnyben).
6. **Licenc/ToS:** tisztázatlan (whitelabel termék, nincs ToS link az API-n)
   — a user döntése; addig csak enrichment, nem kanonikus forrás.

**Átadó:** `~/Documents/Obsidian Vault/notes/handoff-2026-12-17-statsinfo.md`
**Emlékeztető cron:** `9acb0e5c4684` (2026-12-18 08:30 CET, once, origin).

---

## §12 Állapot 2026-12-18 (folytatás lezárva)

**Kész (commit-ek):** `1638592` (backfill + coverage script), `a526e96`
(Fázis 2: események + felállás), `ebf0458` (Fázis 2 tesztek),
`0e7a039` (két adathiány-bug javítva).

**Mért lefedettség (12-04..12-17, v2 finished exact 3436):**

- statsinfo-linkelt **1425 (41,5%)**; ebből xG-s **491**
- `fact.match_stats` statsinfo sorból **1058** (493 xG)
- `fact.match_team_stats` **28 528** sor (1058 meccs)
- `fact.match_incidents` **3514** esemény / **531** meccs (ezek mind üresek voltak)
- `fact.match_lineups` **5049** sor / **168** meccs (mind üresek voltak)
- `statsinfo_source_entity_ref`: **1500** (1 `superseded`)

**Ahol a lefedettség szűk (a 41,5% miért nem több):**

- a v2-ben nincs meg a statsinfo liga (más név, alsóbb osztály, egyetemi/utánpótlás)
- 441 linkelt meccsnek nincs `stats`-a (a statsinfo game-doc üres: csak
  esemény van, statisztika nincs) — ez nem hiba
- a csapatnév-feloldás a maradékban 8 eset (Taichung, Chindia, Miedz,
  Real Madrid U-19, Feyenoord U-19) — ország nélküli/utánpótlás név

**Javított bugok 2026-12-18:**

1. Egy kanonikus meccshez EGY `active` statsinfo ref tartozhat. A forrás néha
   kétszer listázza ugyanazt a meccset (Costa Rica: „Apertura” + „Playoffs”,
   azonos időponttal/eredménnyel) → a második game-id `superseded` refet kap.
2. `match_detail` forrás-preferencia: az ÜRES research `match_stats` sor nem
   előzheti meg a valódi adatot adó forrást. 147 ilyen meccs volt; ebből
   26-nál az API null-t adott `shots`/`corners`-re a statsinfo sor ellenére.
   Az adattartalom lett az első `ORDER BY` kulcs. Új teszt:
   `match_detail_skips_empty_research_stats_row`.

**Automatizáció (ellenőrizve 2026-12-18 10:35-kor):**

- órás `v2-imports.sh` (data-guardian 8–18 :35) futtatja: match-insight,
  player, statsinfo — a tegnapra és a ma-ra; a logban `kesz (rc=0)`.
- `v2-gap-guardian.py --days 10` → „OK: mind egyben”
- `v2-data-audit.py --days 3` → 12-16, 12-17 `ok`
- `daily-check.sh` → `VÉGEREDMÉNY: ZÖLD`
- `integrity --from 12-04 --to 12-17` és globális `integrity` is **OK**

**Nyitva (nem kész):**

- **Élő pontszám:** a live státusz + perc megy (research út), de a live
  `score` a forrásban null. A statsinfo feed `score1/score2`-t ad, de a v2-ben
  nincs live-score tároló oszlop → külön szelet.
- **`player_entity_id`** a statsinfo sorokban NULL: a statsinfo `plId` nem a
  FotMob `fm:` id (3092 mintából 131 egyezett) → játékos-entitás feloldás.
- **`pstats`** 22 oszlopos fix sorrend: az oszlopok jelentése részben
  kalibrálva (gól/lap/assziszt egyezik), de a teljes séma még nincs.
- **Teljes 2025-05.. backfill** (a 14 napos minta 41,5%).
- **Licenc/ToS** — a user döntése.

---

## §13 Bővítés 2026-12-18 (opponent-anchor + referee CSV)

**Probléma, mérve:** a `resolve_team` fail-closed névfeloldás 1064 meccset
hagyott ki 15 nap alatt. Ezek fele (B-kosár) olyan, hogy a statsinfo feedben
az EGYIK csapatnév pontosan egyezik, a másik névvariáns („Sporting" vs
„Sporting CP"). A szigorú szabály ezt név alapján nem tudja eldönteni.

**Megoldás — opponent-anchor** (`statsinfo_import.rs`, commit `5d57836`):
ha a kickoff **másodpercre** egyezik ÉS az egyik csapatnév `fold_name`
szerint pontos, a pár egyértelmű; a másik nevet `plausible_name()` ellenőrzi
(pontos fold | token-prefix bármely irányban | token-részhalmaz). Csak
pontosan 1 kanonikus meccs, nem fordított oldal, nem egyező gender kell.
Az ilyen ref `method='opponent_anchor'` (0051 migráció), így lekérdezéssel
visszakereshető és később alias-felvétel után átminősíthető.

**Mért hatás (12-04..12-17 `--apply` után):**

| | előtte | utána |
|---|---:|---:|
| aktív statsinfo ref | 1500 | **1815** (+315 anchor) |
| `fact.match_stats` | 1057 | **1237** |
| `fact.match_team_stats` sor | 28 520 | **32 658** |
| `fact.match_incidents` meccs | 530 | **664** |
| `fact.match_lineups` meccs | 168 | **207** |

**Referee-gap gyökérok (javítva):**
- az ESPN a bírót a `gameInfo.officials`-ben adja, az export a
  `header.competitions[0].officials`-t nézte (null) → a 13 530 nyers
  detail-ből 11 297-ben volt officials, exportált referee 0%. Az export
  most a `gameInfo`-t is nézi (ha nincs szerep, az `order` szerinti első).
- az ESPN **decemberben nem közöl** officials-t (0/45), tehát kell a CSV út:
  `football-csv-backfill.py` (football-data.co.uk `mmz4281/2627/<LG>.csv`,
  Referee + B365 1X2 + félidő) most a napi `api-export.sh` láncban fut
  (`csv_backfill_yesterday`/`_today`, az export ELŐTT). A detail JSON
  közvetlen írása elveszik (az export újragenerálja), ezért a tartós út az
  `api/v1/enrichment/<date>.json` `<uid kettőspont nélkül> -> csv_referee`,
  amit az export `sourced_referee` fallbackja olvas.

**Nyitva maradt:** a CSV csak a fő ligákat fedi (E0..E3, D1/D2, I1/I2,
SP1/SP2, F1/F2, N1, B1, P1, T1, SC0/1 …) → a referee a kispad/alsóbb ligákban
továbbra is hiány; a `shotmap` (0%), a `player_statistics` (0%) és a
`pstats` 22 oszlop továbbra is nyitott.

---

## §14 pstats dekódolva (2026-12-18)

**A nyitott pont zárva.** A `pstats` 22 oszlopos fix sorrendű tömbből 17
oszlop bizonyított, 5 fail-closed kimarad.

**Bizonyítás módszere (két független út, egymást megerősítve):**

1. Név szerinti egyeztetés a research `fact.match_player_stats`-szel, CSAK
   NEMZERÓ értékekre, mismatch-számlálással (a 0==0 egyezés csak látszat).
   123 game-doc / 2906 játékos-sor. Eredmény: Goals 246/0, ownGoals 11/0,
   goalAssists 175/1, yellowCards 376/0, redCards 19/0, totalShots 1442/2,
   shotsOnTarget 678/1, foulsSuffered 1329/3, foulsCommitted 1438/1,
   offsides 311/2 (eq/mismatch).
2. Játékosonkénti összeg (oldal szerint) vs a csapat-statisztika korrelációja:
   xG r=0.985 (átlagos relatív hiba 5%), Shots 0.999, Shots on Goal 0.999,
   Shots Blocked 0.998, Passes Completed 0.997 (nevező=Passes Total 0.990),
   Crosses Completed 0.998 (nevező=Crosses Total 0.983), Tackles Completed
   0.984 (nevező=Tackles Total 0.995), Interceptions 0.990, Clearances 0.998,
   Fouls 1.000, Offsides 0.999. Több oszlopnál a játékos-összeg == csapat-
   érték PONTOSAN (pl. Fouls, Shots, Shots Blocked), másnál csak korrelál
   (a `stats` a csapat-szintű, a `pstats` a játékos-szintű osztályozás).

**Oszlop → kulcs:** 0 Goals, 1 Own goal, 2 Assists, 3 yellowCards,
4 redCards, 6 Expected goals (xG), 7 Total shots, 8 Shots on target,
9 Blocked shots, 10 Accurate passes, 12 Accurate crosses, 13 foulsSuffered,
15 Offsides, 16 foulsCommitted, 17 Tackles, 18 Interceptions, 19 Clearances.
Az `"a/b (p%)"` mezőknél a **számláló** az érték (a nevezőt a
`fact.match_team_stats` adja: Passes Total / Crosses Total / Tackles Total).

**Fail-closed kihagyva:** 5 rating (0–10 skála), 11 chances created,
14 big chances created, 20/21 duel-arányok — a research 14-kulcsos decemberi
készletével (ESPN) nem igazolhatók. A novemberi FotMob-adatban más a kulcs-
készlet, ott sem volt hozzáférhető pstats-os game-doc a mintában → ether marad.

**Implementáció:** `GameDoc.pstats: Value` (a forrás hol `{}`, hol `[]`),
`pstats_rows()` adja a bizonyított (plId, oldal, kulcs, érték) sorokat,
`write_player_stats_if_absent()` ír (csak ha a meccsnek még nincs játékos-
statisztikája — a research az elsődleges), `player_entity_id` NULL (a
`plId` ≠ a v2 `fm:` játékos-azonosító, nem örökölhető). 2 új teszt:
`pstats_rows_only_proven_columns`, `pstats_empty_documents_yield_no_rows`.

**Mért hatás ma:** a 123 pstats-os game-doc mind linkelt (101 a 12-04..12-17
ablakban) és mindnek **már van** research játékos-statisztikája → az írás
jelenleg 0 sor (no-op, defenzív fallback). A septemberi/októberi backfill
után, ahol a research-nek nincs játékos-statisztikája, ez tölti ki a rést.
Kapuk: 992 teszt zöld, clippy/fmt ok, integrity OK. Commit `fe906fb`.

**Még nyitva:** `shotmap` — a research december 1. óta mindenhol `null`
(a 12-04..12-17 ablakban 0 lövés a v2-ben), a FotMob-út 403, a statsinfo-nak
nincs shot-végpontja (`shot/1/`, `shots/1/`, `shotmap/1/` → `{}`). Az ESPN
core API `/plays` ad lövéseket xG-vel és fieldPositionX/Y-vel (19/19 xG a
mintában) — ez a következő szelet.
