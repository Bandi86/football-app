# Football Research forrás (S38)

A v2 napi adatának új elsődleges forrása a helyi **football-research** rendszer
fájl-alapú JSON API-ja. A v2 nem HTTP-t hív: a `local_file` transzport a
megadott könyvtárból olvassa ugyanazokat a fájlokat, amelyeket a research a
`api/v1/` alá exportál.

## Hely és konfiguráció

- Adatkönyvtár: `~/Library/Application Support/FootballResearch` (a Desktopon
  `~/Desktop/football-research` szimlink mutat rá; a TCC ezért nem blokkolja a
  launchd-ből indított shellt).
- API gyökér: `…/FootballResearch/api/v1`; felülírható a
  `FOOTBALL_RESEARCH_API_DIR` környezeti változóval (a daemon `agent/env`-jében
  vagy a `footballctl` futtatásakor).
- Forrás-regisztráció: `scripts/seed-research-source.sh [DB_URL]` — idempotens,
  `research` forrást `create_on_miss` identitásmóddal, `local_file`
  transzporttal, napi 1 discovery + 4 órás refresh-sávokkal veszi fel. A
  `local_file` forrásnál a worker nem futtat robots- és kvóta-kaput (nincs
  hálózati forgalom).

## Mit olvas

- `daily/YYYY/MM/<dátum>.json` — napi envelope: meccsek (uid, kickoff, status,
  verseny, csapatok, eredmény, játékvezető) + `coverage.odds` jelző.
- `matches/YYYY/MM/DD/<slug>.json` — a részletes adattal jelölt meccsek
  detail-fájlja. Az odds a `odds.markets` alatt (`1X2`, `BTTS`, `DC`, `OU2.5`,
  `OU3.5`, `OU4.5`), `phase` = `pre_match`/`closing`, `observed_at` a forrás
  megfigyelési ideje. Emellett az `events` (események/gólszerzők) és a
  `team_statistics` (csapatstatisztika) is feldolgozásra kerül — lásd
  „Detail JSON: események és csapatstatisztika (S82)”.

## Kanonikus leképezés

- `team_identity`: a research azonosító (`<prefix>:<id>`, pl. `fm:6580833`,
  `livescore:1796153`), név, ország, nem/korosztály (a versenynév alapján).
- `match_core`: verseny + szezon (július–június), csapat-hivatkozások,
  kickoff UTC-ben, status és FT/HT eredmény; az ismeretlen országkódok
  ISO3→ISO2 ekvivalencián mennek át, a brit nemzetek a v2 GB-je alá.
- `match_odds`: quote-onként (bookmaker, market, outcome, line, phase, price).
- `match_referee`: ha a napi envelope ad játékvezetőt.
- Identitás: a `research` forrás **create-on-miss** módban új kanonikus
  csapatot hozhat létre (név + ország + forrás-azonosító); fuzzy jelöltnél
  marad a review. A többi forrás továbbra is szigorúan fail-closed.

## Mért eredmény (2026-11-20, fejlesztői DB)

- Research napi fájl: **285 meccs**, ebből **177** oddsos.
- A v2 napi meccsszáma 122 → **311**, az oddsos meccsek 29 → **163**;
  a publikált (verified) napi feed 46 → **95** meccs, ebből 64 oddsos.
- 1 696 research odds-quote, 154 meccsen; 348 új kanonikus csapat.
- 22 pontos (azonos kickoff + azonos csapatpár) duplikátum keletkezett a
  research verseny-név-variánsai miatt (pl. „Ligue 1 McDonald's”, „LaLiga EA
  Sports”, walesi „Premier League”); ezeket az S37c dedupe motor merge-elte,
  így a nap végül duplikátum-mentes (`dedupe matches`/`dedupe variants`: 0),
  `integrity` → OK.

## Ismert nyitott pontok (2026-12-16)

- A research oldali 35 fuzzy duplikátum-pár kezelése a forrásnál történik; a
  v2-ben a napi záró dedupe-pass hidalja át.
- A verseny-név-feloldás (szponzor-szuffixek, brit hazai nemzetek ligái,
  walesi Premier League) az S38b óta aktív; a fenti alias-tábla szerint
  kanonizál. Az ismeretlen nevek továbbra sem találgatnak.
- A napi láncba bekötött automatikus dedupe-pass (S37e) a research job után
  lefut: a pontos duplikátumokat (azonos kickoff + csapatpár) a legrégebbi sor
  felé merge-eli; a 2026-11-20-i éles futásban 22 duplikátumot zárt le.
- A research envelope eredmény nélküli (stale `scheduled`/`live`) sorokat is
  tartalmazhat: 2026-12-16-i mérés szerint **83** lejárt, research-kapcsolt
  kanonikus sor volt ilyen (többségüknél a research napi fájlban is
  eredmény nélkül szerepel). Ezek valódi forrás-adathiányok vagy név-variáns
  duplikátumok, nem írhatók fel kitalált eredménnyel. Részletek:
  `docs/operations/2026-12-16-research-audit.md`.
- A napi offline importok (`match-insight-import`, `player-import`) a
  `scripts/v2-imports.sh` scriptből futnak a worker után; a részletes
  audit és a javított előellenőrző script szintén az audit dokumentumban.

## Versenynevek kanonizálása (S38b)

A research `competition` blokkban a rövid `name` a szponzor-szuffix nélküli
név (`Ligue 1`), a `display_name` a szponzoros változat (`Ligue 1 McDonald's`).
Az adapter a `name`-et használja elsődlegesen, így a szponzoros nevek nem
hoznak létre külön versenyt.

A brit hazai nemzetek ligái a v2-ben GB alatt, más néven élnek, ezért a
`research.rs` `COMPETITION_ALIASES` táblája kezeli őket:

| research ország | research név | v2 kanonikus név |
| --- | --- | --- |
| ENG | League 1 / League 2 / League One / League Two | League One / League Two |
| WAL | Premier League / Premier Division | Cymru Premier |
| SCO | Premiership / Championship / League 1 / League 2 | Scottish Premiership / Scottish Championship / Scottish League One / Scottish League Two |
| SCO | SWPL 1 | SWPL 1 - női |
| NIR | Premiership / Championship | NIFL Premiership / NIFL Championship |
| ESP | LaLiga / LaLiga2 / Copa del Rey - 1st Round | La Liga / LaLiga 2 / Copa del Rey |

Az ismeretlen versenynevek változatlanul mennek tovább (nincs találgatás), az
ország nélküli bejegyzések nemzetközi (`INT`) besorolást kapnak. A női
versenyek felismerése kiegészült a jelöletlen ligákkal (SWPL, WE League, Liga F,
NWSL, WSL, Toppserien, NCAAW, Damallsvenskan stb.).

Betöltés előtti ellenőrzés: `python3 scripts/precheck-research-days.py
2026-11-18 2026-11-19 2026-11-21` (meccsszám, eredmények, oddsok, napon belüli
duplikátumok, kanonizált versenyek, a v2-ben hiányzó versenyek).

## Backfill és automatikus tisztítás

A korábbi napok betöltése kézi `ops.job` sorral történik (a daemon áll):

```sql
INSERT INTO ops.job (id, source_slug, domain, entity_key, event_type, time_window, due_at, priority, status)
VALUES (gen_random_uuid(),'research','day','backfill-2026-11-18','discovery','2026-11-18', now(), 0, 'pending');
```

majd `footballctl worker tick` (a `OBSCURA_BIN` env szükséges lehet). A
materializálás után a napi automatikus dedupe pass három szinten tisztít:
pontos duplikátum (azonos kickoff+csapatpár), név-variáns (azonos nap,
legfeljebb 2 óra eltérés, szigorú névegyezés) és fixture-szintű pár (azonos
verseny+szezon+csapatpár+UTC-nap, eltérő kickoff). A research saját fuzzy
duplikátumai (egy forrás órás időzóna-eltéréssel) így a betöltés után
automatikusan lezáródnak.

## Detail JSON: események és csapatstatisztika (S82)

A detail job (`detail:<uid>`) eddig csak az oddsot dolgozta fel; mostantól
három megfigyelést állít elő: `match_odds`, `match_events` és `match_stats`.
A detail lekérés akkor történik, ha a napi envelope-ban `coverage.odds` van,
vagy `coverage.detail != "none"`, vagy a nap `data_tier = "enriched"` — tehát
a részletes adattal rendelkező napok minden meccse detail jobot kap.

- **Események** → `fact.match_incidents`: `incident_no` a forrás sorrendje,
  `incident_type` a forrás szövege (Goal/Card/Substitution/Half/AddedTime/VAR/
  MissedPenalty/PenaltyShootout…), `minute`, `side` (home/away; a félidő/VAR/
  hosszabbítás-jelzőnél NULL), `player_name`, `related_player_name` (assist
  vagy lecserélt játékos), `detail`, `score_after_home/away` csak teljes párnál.
  Új forrás-megfigyelés nem hoz létre player entitást: nincs stabil játékos-ID
  a forrásban, ezért a név szövegként tárolódik (a player_entity_id NULL marad).
- **Csapatstatisztika** → `fact.match_stats` `source_code='research'`: shots,
  shots_on_target, corners, yellow, red, fouls, xg. A százalékos/formázott
  értékek NULL-lá válnak (nincs tippelés), a hiányzó adat NULL, nem 0.
- Az API `GET /v1/match/{id}` `incidents` tömböt ad (`minute ASC NULLS LAST,
  incident_no ASC`), a statisztika-lateral a `research` forrást preferálja,
  azon belül a legfrissebb `captured_at`-et.
- A 0019 migráció a `fact.match_incidents` táblát bővíti (player_name,
  related_player_name, score_after_*) és a `side` NOT NULL-t megszünteti,
  mert a forrás egyes eseményeinél nincs csapat.
- Ellenőrzés: `cargo test -p football-ingest --test research --test
  research_materialize` és `cargo test -p football-api --test routes
  match_detail`.

## Napközbeni frissítés (S89)

A v2 oldal csak azt látja, ami a research envelope-ban és a detail JSON-okban
szerepel. A napi envelope akkor frissül, amikor a research gyűjtő lefut; a
`com.footballresearch.daily` és a `hu.bandi86.football.researchsync`
launchd ágens jelenleg **le van tiltva** (a plistek `.disabled`
utótaggal élnek), ezért a napközben lezárult meccsek eseményei csak kézi vagy
külső ütemezésű gyűjtés után kerülnek be. A v2 worker ettől függetlenül
naponta discovery + óránkénti refresh-sávokat futtat a `research` policy-ra
(`ops.source_policy.events`: discovery 1440 perc, refresh 60 perc), és a
`scripts/research-sync.sh` egy idempotens belépőpontot ad a gyűjtés +
discovery job indításához. A Hermes cron napközben 8–18 között óránként :05-kor
frissíti a research JSON-t (live tick), :12-kor pedig discovery jobot ad a
v2-nek (`v2-research-sync-hourly.sh`).

Kézi frissítés egy napra (a repón kívül, a research gyökérből):

```bash
bash ~/Desktop/football-research/scripts/collect-only.sh 2026-11-21
```

Ez fetch → enrich → odds → gaps → `docs/api-export.py` sorrendben fut, majd a
v2-ben egy research discovery job kell a napra:

```sql
insert into ops.job (id, source_slug, domain, entity_key, event_type,
                     time_window, due_at, priority, status)
values (gen_random_uuid(), 'research', 'day', 'manual-<dátum>', 'discovery',
        '<dátum>', now(), 10, 'pending');
```

A worker a következő tickben felveszi; a `detail:<uid>` jobok materializálják a
`match_events`/`match_stats` megfigyeléseket. Ellenőrzés:

```sql
select count(*), count(distinct match_id) from fact.match_incidents i
join core.match m on m.id = i.match_id
where (m.kickoff_at at time zone 'Europe/Budapest')::date = '<dátum>';
```

A launchd ágens engedélyezése (napi 08:00-as automatikus gyűjtés) külön
üzemeltetési döntés, mert a telepítés a launchd állapotát módosítja.

## Verseny-ref ország-szkóp (S89)

A research adapter a verseny forrás-azonosítójaként eddig a puszta versenynevet
adta (`Ligue 1`, `Premier League`, `Bundesliga`). Ezek a nevek több országban is
élnek, ezért az `identity.source_entity_ref` elsőként látott országa ragadta
magához a többi ország azonos nevű versenyét: francia Ligue 1-meccsek a Burkina
Faso-i ligába, angol Premier League-meccsek a kenyai ligába, osztrák Bundesliga
a németbe kerültek. A javítás:

- a forrás-kulcs ország-szkópolt: `<verseny-név>|<ország-kód>` (pl.
  `Ligue 1|FR`), így a ref csak az adott ország versenyére mutathat;
- a `competition_by_source_ref` lookup ország-guardot kapott: idegen országú
  ref nem fogadható el;
- ha a forrás csak ország-kódot ad, a find-or-create a kódból oldja fel a
  `country_id`-t, így a kanonikus-név egyeztetés sem esik a legnagyobb
  névrokonra;
- a régi, ország nélküli verseny-refek törölve; az új ingest ország-szkópolt
  refeket ír.

Ellenőrzés: `cargo test -p football-storage --test competition_identity
-- --test-threads=1` (ország-guard és country_code-only lookup tesztek) és
`cargo test -p football-ingest --test research` (a payload ref-kulcsa).

## Forebet integráció (2026-12-21)

A `~/Documents/Code/forebet/data/forebet.db` (Forebet projekt, read-only) napi
adatát a FootballResearch bridge illeszti a `api/v1` JSON-okba; a v2 változatlan
`research` forrása kapja meg. A részletes design:
`docs/superpowers/specs/2026-12-21-forebet-research-integracio-design.md`.

### Bridge és merge (FootballResearch)

- `docs/forebet_source.py` + `docs/forebet-import.py <date>`: a forebet.db-t
  read-only olvassa, a **budapesti kickoff-dátum** szerint kosarazik (a
  forebet `matches.date` eltérhet a helyi kezdő naptól), és a
  `<research>/YYYY/MM/DD/raw/forebet-day.json` snapshotot írja (meccsek,
  eredmény/státusz, 10 piac egységes `markets` listája a `market_picks`/`hits`
  precedenciával, `prediction_captured_at` = `first_seen`,
  `detail_captured_at` = `_fetched_at`, `*_after_kickoff` flagek, detail
  szekciók). A snapshot minden `api-export.py` futáskor frissül, ha a
  forebet.db frissebb (`refresh_day`).
- `docs/api-export.py`:

  - ország-mapping (`forebet_country_code` → research ISO3),
  - verseny-név-mapping csak dokumentált, pontos átnevezésekkel
    (`docs/forebet-competition-aliases.json`; nincs fuzzy, nincs szint-találgatás),
  - meccs-egyeztetés a meglévő `_same_fixture`/`_alias_same_row` +
    `_gender_mismatch_row` szabályokkal, ország-ellenőrzéssel; 1 találat →
    forrás-hozzáadás, 0 → új `forebet:<id>` sor, 2+ → `forebet_unresolved`
    (nem olvasztunk, nem hozunk létre újat),
  - stabil uid: napi `forebet-links.json` link-térkép; egy már exportált uid
    nem változik (ha egy `forebet:<id>` sorhoz később livescore/espn érkezik,
    a uid marad `forebet:<id>`, a másik forrás adatai olvadnak bele),
  - státusz/eredmény mátrix: a meglévő terminális nyer (kivéve hiányzó
    eredmény pótlása); nyitott + forebet terminális → forebet terminális;
    forebet `live` csak `scheduled`/`unknown` sorba; ellentmondás a napi meta
    `forebet_result_conflicts` listájába kerül,
  - `no_result` → research `unknown`; az `unknown` a stale_no_result számításba
    tartozik (`--close` mellett a nap zárható), hamis eredmény nélkül,
  - a detail JSON top-level `forebet` blokkot kap (markets, hits, best_odds,
    odds_movement, form blokkok, head_to_head, standings, overall_stats,
    trends, injuries, team_form, intro, idő/flag mezők), és a forebet adat
    hiánypótlásként bekerül a meglévő szekciókba (forma, H2H, sérültek,
    tabella/standings, események, időjárás, venue) — meglévő adatot nem ír felül;
    az `odds` szekció **nem** kap forebet adatot (a forebet nem odds-forrás).

### v2

- `fact.match_insight.forebet jsonb` (migráció `0053_match_insight_forebet.sql`),
  a `research_insight::SECTIONS` `forebet` szekciója, a `match_insight`
  repo upsert/fetch_json + dedupe insight-átmozgatás frissítve; a
  `match-insight-import` minden napi match detail JSON-t feldolgoz (a
  `forebet:<id>` fájlokat is).
- A kliens `MatchInsight.forebet` DTO-ja + „Forebet előrejelzés” kártya a
  pre-match szekcióban (piacok, forma, H2H, tabella, overall stats, trendek,
  sérültek, intro; forrás/rögzítés és „Nem ellenőrzött előrejelzés” jelöléssel,
  kezdés utáni rögzítés figyelmeztetéssel).

### As-of és mérés

A visszatöltött napok forebet tippjei (`prediction_captured_after_kickoff=true`)
nem használhatók as-of kalibrációs mérésre; a mezők ezt jelölik. Új mérési
rendszer ebben a szeletben nem készült.

### Visszaállítás

- FootballResearch: a módosított scriptek `.bak-20261221-forebet` mentései
  (`docs/api-export.py.bak-20261221-forebet`, `docs/api-schema.py.bak-...`),
  a `raw/forebet-day.json` és `forebet-links.json` fájlok törölhetők, az
  `api/v1` a régi scripttel újragenerálható.
- v2: `ALTER TABLE fact.match_insight DROP COLUMN IF EXISTS forebet;` és a
  szelet commitjának revertje. A forebet-only új kanonikus sorok listázhatók
  (`identity.source_entity_ref` source=`research`, `source_entity_id` like
  `forebet:%`); eltávolításuk külön, auditált lépés.

### Review utáni pontosítások (2026-12-21)

- Korosztály-guard: U19/U23/Primavera forebet sor nem olvad senior research
  sorba; a forebet-egyeztetés csak a stabil ≥0,82 kétoldalú hasonlóságot vagy
  a szigorú alias-szabályt használja (a gyenge 1 órás szabály nem).
- A link-térkép (`forebet-links.json`) kulcsa a bare forebet `match_id`
  (`"9001"`, reverse: uid → `"9001"`), csak bővül; ambiguous/eltűnő cél esetén
  `forebet_unresolved` (reason: `ambiguous`, `claimed`, `link_uid_changed`,
  `prior_target_missing`), nem jön létre új sor és nem íródik át kulcs.
- Uid-stabil sor megőrzi a forebet `detail_status="ok"`-t; az odds/raw detail a
  `detail_uid` alatt keresendő (`_detail_lookup_uid`), a `source_ids.livescore`
  is abból jön.
- A `markets` a `market_picks`-et részesíti előnyben (pick/prob_split), a detail
  a `coef`/`odds_detail`/fallback forrása; a `"-"`/`"_"` placeholder `null`.
- A H2H számítás `_team_key`-alapú; ha nincs egyező sor, `null` (nem `[0,0,0]`).
- A forebet.db saját duplikátumait a snapshot `dropped_duplicates` listája őrzi
  és kiszűri (`SNAPSHOT_VERSION=2`); ismeretlen/minutes nélküli esemény kimarad.
