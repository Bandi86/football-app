# Forebet integráció a FootballResearch → v2 láncba — design

Dátum: 2026-12-21
Státusz: jóváhagyott irány (a felhasználó a legjobb megoldás kiválasztását ránk bízta)

## 1. Cél és kontextus

A `~/Documents/Code/forebet` projekt napi szinten részletes Forebet-adatot gyűjt
SQLite-ba (`data/forebet.db`):

- meccslista + eredmény/félidő/státusz + verseny/ország/kör/venue,
- 10 piac tippje + valószínűségei + `coef` (Forebet saját szorzója) + predikált
  eredmény + `best_odd`/mozgásjelzők,
- meccs-részletek: 10 piac-tábla, H2H, forma (utolsó 6 + hazai/idegenbeli),
  tabella, ~35 csapat-overall stat, trendek, sérültek, intro, időjárás, venue,
  események,
- lezárt meccsekre a Forebet saját találati (`hits`) elszámolása.

Mért állapot (2026-12-21):

- Forebet DB: 1 733 meccs (2026-12-18…12-22), 1 503 lejátszott, 102 ország,
  174 liga; 1 733 teljes detail; 17 085 `market_picks`; 1 558–1 733 `hits`/piac.
- Napi meccsszám: 12-19: forebet **727** / research **527** / v2 **533**;
  12-20: forebet **629** / research **359** / v2 **403**.
- A forebet meccsekből durva név-egyezéssel ~130–195/nap van meg a v2-ben;
  ~470–530/nap hiányzik (főleg ES/IT/GRE/TUR/POR alsóbb ligák, női, ifjúsági).
- A v2 `research` adaptere ma a research detail JSON-ból csak oddsot, eseményt,
  csapatstatisztikát és `match_insight` szekciókat olvas; `prediction` a research
  detail dokumentumokban gyakorlatilag mindenhol `null`, `form` csak a
  `match.form` alatt van, `head_to_head`/`league_table`/`injuries` üres.
- A FootballResearch `api/v1` JSON-t kizárólag a `docs/api-export.py` írja; a
  könyvtár nem git repó; a kapu a `python3 docs/api-schema.py --validate`.

Cél: a forebet adat a FootballResearch `api/v1` JSON-jain keresztül bekerüljön a
v2-be, a napi meccslefedettség bővüljön, a meccs-részletezőben legyen részletes
pre-match (forebet predikciók + forma + H2H + tabella + stat + sérültek +
intro), az eredmények és a forebet saját elszámolása pedig a meglévő utakon
jelenjen meg.

## 2. Hatókör

Megvalósul:

1. **Bridge a FootballResearchben**: forebet.db → napi `raw/forebet-day.json`
   snapshot (read-only, determinisztikus, újrafuttatható).
2. **Merge a research exportban**: forebet sorok beillesztése a napi envelope-ba
   és a match detail dokumentumokba (meglévő meccs → forrás hozzáadása és hiányok
   feltöltése; új forebet meccs → új `forebet:<id>` research sor).
3. **Részletes pre-match a JSON-ban**: új top-level `forebet` blokk + a forebet
   adat beszúrása a meglévő szekciókba, ahová tartozik (forma, H2H, sérültek,
   tabella/standings, események, időjárás, venue).
4. **v2 ingest**: `fact.match_insight.forebet` (migration + repo + `SECTIONS` +
   CLI import szűrő), API `insight.forebet` passthrough.
5. **Kliens**: `ForebetInsight` DTO + „Forebet előrejelzés” kártya a meccs
   részletezőben (predikciók piaconként, forma, H2H, tabella, overall stat,
   trendek, sérültek, intro; forrás- és rögzítésjelöléssel).
6. **Eredmény és elszámolás**: forebet eredmény/státusz beolvasztása (hiánypótlás,
   konfliktus nem ír felül), forebet `hits` megjelenítése lezárt meccsnél; a
   forebet-only meccsek a v2 meglévő eredmény- és publikálási útján mennek át.
7. **Ellenőrzés**: 2026-12-18…12-22 visszatöltés a dev DB-be, dedupe/integrity,
   API és app ellenőrzés.

Nem cél (ebben a szeletben):

- Történelmi backfill 2024-01-től (a mostani forebet DB csak 12-18…12-22-t
  tartalmaz; a bridge később ugyanígy működik visszamenőleg is).
- Forebet predikció kalibrációs/Brier mérése (a jelenlegi visszatöltés
  `first_seen`/`_fetched_at` időpontja a kickoff UTÁN van: csak 391/1733
  meccsnél előzte meg a kickoff; méréshez jövőbeli, kickoff előtt rögzített
  snapshot kell).
- Forebet scraping a v2-ben (a forebet projekt gyűjtése marad; a v2 nem
  hálózik forebet felé).
- Forebet mint odds-forrás (a research policy tiltja a predikciós oldalakat
  oddsra; a `coef`/`best_odd` csak a `forebet` blokkban, Forebet-saját
  mutatóként jelenhet meg, nem kerül a top-level `odds`/`fact.odds_quote`-ba).

Anti-cél:

- Párhuzamos v2 `forebet` forrás és saját identity-mód/dedupe-lánc.
- Duplikált canonical meccs/verseny/csapat létrehozása ugyanarra a valós
  eseményre.
- Kitalált eredmény vagy státusz (pl. `no_result` → `finished`/`postponed`).
- Forebet predikció és a v2 modell összemosása egy mezőben.

## 3. Korlátok és szabályok

- AGENTS.md: minden tény forrásolt + rögzítési idő + ellenőrzési állapot;
  hiányzó adat `null`/státusz, soha nem 0; nincs automatikus fuzzy
  entitás-összevonás; minden analitika as-of; migráció tranzakciós, előbb
  teszt-DB; új oszlop jóváhagyott szeletben (ez a design jóváhagyja a
  `fact.match_insight.forebet` oszlopot).
- A FootballResearch könyvtár nem git repó → minden módosított research script
  előtt `.bak-20261221-forebet` mentés készül.
- A forebet.db-t a bridge **soha nem írja** (read-only SQLite URI).
- `research` marad az egyetlen `local_file`, `create_on_miss` forrás a v2-ben.
- A research `api-schema.py --validate` minden export után zöld legyen.
- A meglévő research szekciók szemantikája nem változik (pl. `odds` nem kap
  forebet adatot; `prediction` marad a research saját Poisson-blokkja).

## 4. Megközelítések és döntés

- **A) Forebet → FootballResearch `api/v1` → v2 research forrás (választott).**
  Egy aggregátor, egy dedupe/identitás-út, a v2 ingest majdnem változatlan
  (új insight szekció + oszlop + kliens DTO). Ára: a research exportert
  (Python) és a sémát bővíteni kell.
- **B) Forebet közvetlen v2 `forebet` forrás.** Gyorsabb prototípus, de
  párhuzamos igazság, új source policy/identity-mód, a research-csel való
  duplikátumkezelés a v2-re hárul, és a forebet adat nem jelenik meg a research
  JSON-ban. Elvetve.
- **C) Csak lefedettség első körben, predikció/pre-match később.** Nem
  alternatíva, hanem szelet-sorrend; a terv a lefedettséget és a pre-matchet
  egy láncban építi, külön ellenőrizhető szeletekkel.

## 5. Adatút és komponensek

```text
~/Documents/Code/forebet/data/forebet.db  (read-only)
        │  docs/forebet_source.py (FootballResearch, új)
        │  docs/forebet-import.py <date>  (CLI wrapper)
        ▼
FootballResearch/2026/MM/DD/raw/forebet-day.json   (napi normalizált snapshot)
        │  docs/api-export.py (meglévő egyetlen writer; load_sources + merge)
        ▼
api/v1/daily/YYYY/MM/<date>.json  +  api/v1/matches/YYYY/MM/DD/<file>.json
        │  v2: research adapter (worker) + match-insight-import (CLI)
        ▼
PostgreSQL: core.match / core.match_result / identity.* / fact.match_insight.forebet
        ▼
REST API (/v1/day, /v1/match/{id}) → SwiftUI (Forebet kártya)
```

### 5.1 Bridge: `docs/forebet_source.py` + `docs/forebet-import.py`

- `FOREBET_DB` env (default `~/Documents/Code/forebet/data/forebet.db`),
  olvasás `file:...?mode=ro` URI-val.
- `export_day(date, root) -> Path`: beolvassa az adott napra a forebet
  sorokat. A napi kosár a **budapesti kickoff-dátum**: a forebet `matches.date`
  nem mindig egyezik a budapesti kezdés napjával (5/1733 sor, pl. `date`
  12-19, kickoff 12-20 00:00), ezért a bridge a `date-1…date+1` forebet
  napokat olvassa és a `kickoff_local` (Europe/Budapest) dátuma szerint
  szűri; így minden meccs pontosan egy napi envelope-ba kerül, és ott van,
  ahol a research naptári napja és a másik források sora számolja:
  - `matches` sorok + `raw` JSON (host_id, guest_id, liga/ország,
    `best_odd_*`, `move_*`, predikciós mezők),
  - `market_picks` (match_id szerint),
  - `hits` (match_id szerint),
  - `match_details.detail_z` (zlib → JSON; csak a szükséges szekciók:
    `markets`, `h2h`, `form`, `standings`, `trends`, `injuries`, `intro`,
    `overall_stats`, `events`, `weather_temp`, `venue`, `kickoff`, `league`,
    `country`, `league_alias`, `country_code`, `_source_url`, `_fetched_at`,
    `parsed_at`),
  - `team_form` (side, form, position, trend, captured_at) ha van.
- Kimenet: `2026/MM/DD/raw/forebet-day.json` atomikusan (tmp + rename),
  tartalma:
  ```json
  {"source":"forebet","date":"YYYY-MM-DD","generated_at":"...Z",
   "attribution":"Forebet (www.forebet.com)","license":"research use; provenance required",
   "snapshot": {"matches": N, "details": M, "market_picks": K, "hits": H},
   "matches":[{ "match_id","kickoff_local","kickoff_utc","date",
                "home_id","away_id","home","away",
                "league_id","league","country","country_code","round","venue",
                "status","home_goals","away_goals","ht_home","ht_away","comment",
                "first_seen","updated_at","prediction_captured_at",
                "prediction_captured_after_kickoff",
                "detail_captured_at","detail_captured_after_kickoff",
                "raw_odds":{"best_odd_1","best_odd_X","best_odd_2","move_1","move_X","move_2"},
                "markets":[{market,pick,prob_split,prob_pct,predicted_score,avg_goals,
                            coef,odds_detail,line,odd,actual_score,hit,actual}],
                "detail":{...} | null }]}
  ```
  A `markets` a 10 listapiac egységes listája: `1x2`, `score`, `ou25`,
  `ht_1x2`, `htft`, `btts`, `double_chance`, `asian_handicap`, `cards`,
  `corners` (+ `goalscorers`, ha a detail adja). **Precedencia**: a
  `market_picks`/`hits` a hivatalos a `pick`/`prob_split`/`line`/`odd`/
  `actual_score`/`hit`/`actual` mezőkre (a `htft` pick csak itt teljes, pl.
  `1/1`); a detail `markets` csak a hiányzó pick/probabilitás fallbackje és a
  `coef`/`odds_detail`/`predicted_score`/`avg_goals` forrása. Kulcs-összefésülés:
  `uo↔ou25`, `ht↔ht_1x2`, `bts↔btts`, `dbc↔double_chance`,
  `ah↔asian_handicap`; `score` csak a `market_picks`-ből. Hiányzó érték
  `null`/nincs kulcs.
- **Időbélyegek**: `prediction_captured_at` = `matches.first_seen`
  (a predikció első megfigyelése); `detail_captured_at` = a detail
  `_fetched_at` (fallback `parsed_at`); mindkettőhöz külön
  `*_captured_after_kickoff` flag a `kickoff_utc`-hez mérve. Az
  `updated_at` csak bulk-refresh idő, nem használjuk as-of alapként. A
  mérés/Kalibráció a `prediction_captured_at` + flag alapján dönthet (ebben a
  szeletben csak megjelenítés + jelölés).
- Időkonverzió: a forebet kezdés budapesti helyi idő (`Europe/Budapest`,
  `zoneinfo`), `kickoff_utc` = UTC ISO Z; `kickoff_local` = helyi `HH:MM`.
- Státusz-mapping a research szótárra: `finished→finished`,
  `scheduled→scheduled`, `live→live`, `postponed→postponed`,
  `canceled→cancelled`, `awarded→awarded`, `no_result→unknown` (a
  `source_status` a nyers forebet érték marad; eredményt csak
  `finished`/`awarded` + teljes FT pár esetén adunk).
- Hiba esetén (nincs DB/tábla, sérült sor) a script nem buktatja a többi
  lépést: hibaüzenet stderr-re, a snapshot nem íródik felül.
- `refresh_day(date, root)`: ha a snapshot hiányzik vagy a `forebet.db` mtime
  frissebb, lefuttatja az exportot (az `api-export.py` `load_sources`-a hívja,
  így minden meglévő export-út — live tick, collect-only, api-export.sh,
  kézi/backfill — automatikusan friss forebet adatot kap; cron-változtatás nem
  kell).

### 5.2 Merge a `docs/api-export.py`-ban

`load_sources(date)`: `base["forebet"] = jload(day/"raw"/"forebet-day.json", {})`.

A forebet sorok normalizálása research fixture alakra (`forebet_fixture`):
`uid="forebet:<match_id>"`, `id="fb<match_id>"`, `date`,
`kickoff_utc/local/timestamp`, `competition {name, id:null, country, round}`,
`home/away {id: <host_id/guest_id string>, name, score}`, `status`,
`status_label` (forebet `comment`), `minute:null`, `halftime`,
`sources:["forebet"]`, `source_url`, `venue`, `detail_status:"ok"`,
`forebet_id:<match_id>`, `forebet_rank` (forrás-prioritás).

**Ország-mapping** (`forebet_country_code`): forebet kód (`gb-en`, `gb-sct`,
`gb-wls`, `gb-ni`, `es`, `it`, …) + angol országnév → research ISO3 kód
(`ENG`, `SCO`, `WAL`, `NIR`, `ESP`, `ITA`, …) a research
`docs/country-codes.json` + dokumentált aliasok (`Türkiye→TUR`,
`USA→USA`, …) alapján. Ismeretlen → a verseny országa `null` (nem találgatunk),
a nyers forebet mezők a `forebet` blokkban megmaradnak.

**Verseny-név-mapping**: először a research meglévő verseny-szókincse
(`VERSENYEK-REFERENCIA.json`, `docs/competition-aliases.json`, a napi
envelope-okban szereplő név+ország párok) ellen; csak dokumentált,
determinisztikus átnevezések (pl. tipográfiai normalizálás: okos aposztróf →
ASCII, `Serie D Group E` ↔ `Serie D: Group E`, `League One` ↔ `EFL League One`,
`La Liga` ↔ `LaLiga`, `Segunda Division` ↔ `LaLiga 2`, `Serie B` ↔
`Italian Serie B`, `Women’s Super League` ↔ a research kanonikus női neve).
Bizonytalan / eltérő szintű ligát (pl. spanyol `Tercera Division` vs
`Segunda Division RFEF`) **nem** képezünk át találgatva: új versenyként a
forebet névvel megy tovább. Az alias-tábla a mérés alapján készül
(`docs/forebet-competition-aliases.json`, kulcs: `<country>|<folded forebet
név>`); a `reference_lookup` adja a verseny típusát és `list_type`-ját
(ha hiányzik, determinisztikus név-alapú kiegészítés: women/youth/league/cup).

**Meccs-egyeztetés** (a meglévő `livescore` merge után):
- jelölt = ugyanaz a budapesti naptári nap, kickoff eltérés ≤ 3 óra,
  `_same_fixture` vagy `_alias_same_row` a forebet név normalizálásával
  (`_forebet_team_norm`: aposztróf/ékezet, `Utd→United`, `W`/`Women` jelölés,
  klub-szuffixek), és `_gender_mismatch_row` kizárva, ország-ellentmondás
  esetén (ha mindkettőnél ismert) nincs egyezés;
- **stabil uid**: egy napra egyszer exportált uid soha nem változik. A merge
  egy napi perzisztens link-térképet vezet (`2026/MM/DD/forebet-links.json`,
  `forebet:<id> → research uid`), és a korábbi envelope uid-jeit is figyeli.
  - ha a forebet meccs korábban már `forebet:<id>` uid-del exportálódott, és
    most egy livescore/espn sor illeszkedik hozzá: a uid marad
    `forebet:<id>`, a másik forrás adatai ebbe a sorba olvadnak (`sources` +=
    másik forrás, `source_ids` frissül, státusz/eredmény a lenti mátrix
    szerint); a másik sor nem jelenik meg külön;
  - ha a forebet meccs egy korábban exportált research sorhoz (espn/livescore
    uid) illeszkedik: a meglévő uid marad;
  - ha egy korábban exportált research sor most illeszkedik egy frissen
    érkezett livescore sorhoz, a meglévő research logika (uid a nyertes
    forrásé, régi sor `unseen`/`_stale_dup` takarítás) marad érvényben;
  - a link-térkép csak bővül, kulcsot átírni nem írunk felül (ha egy
    korábban `forebet:<id>`-hez rendelt meccs később erősebb egyezést kap, az
    uid akkor is a régi marad, és a másik forrás adatai olvadnak bele).
- 1 találat → merge a meglévő sorba:
  - `sources` += `"forebet"`, `forebet_id`, `merged_from` += az adott forebet
    uid; a forebet versenynevet/országot nem írjuk a meglévő sorra (a
    kanonikus verseny az eredeti forrásé marad);
  - **státusz/eredmény mátrix** (a forebet alacsonyabb prioritású, csak
    hiányt pótol / nyitott sort zár):
    - meglévő terminális (`finished`/`awarded`/`postponed`/`cancelled`/
      `abandoned`) + forebet bármi → a meglévő marad. Ha a meglévő
      `finished`/`awarded` eredmény nélküli és a forebet teljes FT-párral
      `finished`/`awarded` → az eredmény pótolható; ha mindkettőnek van
      eredménye és eltér → a meglévő marad, a különbség a napi meta
      `forebet_result_conflicts` listájába kerül (státusz-eltérés is ide);
    - meglévő nyitott (`scheduled`/`live`/`unknown`) + forebet terminális:
      - forebet `finished`/`awarded` teljes FT-párral → átvesszük a terminális
        státuszt + eredményt (ez pótolja a hiányzó eredményt, és lezárja a
        stale `live` sort is);
      - forebet `postponed`/`cancelled`/`abandoned` (eredmény nélkül) →
        átvesszük a státuszt, ha a meglévő `scheduled`/`unknown` (eredmény
        nélkül marad);
    - meglévő nyitott + forebet nyitott: forebet `live` csak akkor, ha a
      meglévő `scheduled`/`unknown` (élő állás átvétele); ha a meglévő már
      `live`, a meglévő marad;
    - hiányzó félidő/venue/weather csak akkor töltődik, ha üres.
  - `no_result`: a forebet `no_result` sor `unknown` státusszal megy a
    research szótárba; az `api-export.py` stale-számítása az `unknown`-t is
    `stale_no_result`-ként kezeli (nem playable_open, `--close` mellett a nap
    zárható), a v2 `canonical_status` `unknown`→`scheduled` marad (nincs
    kitalált eredmény/státusz);
- több találat vagy bizonytalan egyezés → **nem** olvasztunk és nem hozunk létre
  új sort: a sor a napi meta `forebet_unresolved` listájába kerül (review), a
  forebet adat az adott futásban kimarad (nincs duplikátum);
- nincs találat → új research sor `forebet:<match_id>` uid-del, a forebet
  meccs adataival, versenyével, csapataival; ez a v2 research forrás
  `create_on_miss` útján kanonikus meccset/versenyt/csapatokat hoz létre
  (`forebet:<host_id>` / `forebet:<guest_id>` team kulcsokkal).

`match_summary` kiegészítések:
- `source_ids` += `"forebet": <match_id|null>`;
- `sources` a meglévő listából;
- `data_tier`: forebet detail esetén a `detail_status="ok"` miatt `"enriched"`,
  `coverage.detail="ok"` (különben `fixture_only`), `coverage.forebet=true`;
- `source_urls`: `{section:"match", source:"forebet", url}`;
- `competition.reference.list_type`: hiány esetén determinisztikus
  kiegészítés a forebet versenynévből (women/youth);
- `forebet-only` soroknál `links.self` a research `match_path`-ra, `links.source`
  a forebet URL; `attribution` meta += `"Forebet (www.forebet.com)"`.

### 5.3 Match detail: `forebet` blokk + meglévő szekciók

Minden olyan match detail JSON (merged vagy forebet-only), amelyhez tartozik
forebet snapshot, kap egy top-level `forebet` blokkot:

```json
"forebet": {
  "captured_at": "<detail _fetched_at, fallback first_seen ISO>",
  "prediction_captured_at": "<first_seen ISO>",
  "prediction_captured_after_kickoff": true,
  "detail_captured_at": "<_fetched_at ISO>",
  "detail_captured_after_kickoff": true,
  "source_url": "https://www.forebet.com/en/football/matches/...",
  "matches_url": "...", "match_id": "2512077",
  "intro": "...", "intro_generated": true,
  "markets": [...], "hits": [...],
  "best_odds": {"1":..,"X":..,"2":..}, "odds_movement": {"1":"no","X":"no","2":"no"},
  "form": {"home": {...}, "away": {...}},
  "head_to_head": {"stats": [...], "rows": [...]},
  "standings": [{"group": "...", "rows": [...]}],
  "overall_stats": {...},
  "trends": {...}, "injuries": [...], "team_form": [...],
  "weather_temp": "23°", "venue": "..."
}
```

A blokk a forrás saját mezőneveit/értékeit hozza (normalizált kulcsokkal), a
hiányzó érték hiányzik/`null`; a `forebet` blokk nem keveredik más forráséval.

Emellett a forebet adat a meglévő szekciókba is bekerül, **ahová tartozik**, de
csak akkor, ha az adott szekció hiányzik/üres (meglévő forrásadatot nem
írunk felül):

- `form` (a `match` summary-ban): forebet utolsó 6 meccs → research forma-alak
  `{order:"oldest_first", home:[{result, score, date, home_away}], away:[...]}`;
- `head_to_head`: forebet H2H sorok → `{matches:[{date, competition, home,
  away, score, status:"finished", finished:true}]}` (a meglévő
  `computed_summary`/`streaks` számítás erre lefut);
- `injuries`: forebet sérültlista → `{home:[{player_id:null, name, type,
  expected_return}], away:[...]}` (csak ha a csapatnév egyértelműen a
  home/away csapathoz köthető, különben csak a `forebet` blokkban marad);
- `standings`: ha nincs dostandings, a forebet tabellából a két csapat
  pozíciója/pontja/mérlege `source:"forebet"` jelöléssel,
  `snapshot_kind:"post_match_or_current"`/`"current"` (as-of: a forebet
  `captured_at`);
- `events`: ha a research `events` üres, forebet események → research events
  alak (perc, típus, oldal, játékos, assziszt); ismeretlen típus/oldal nem
  kitalált;
- `weather`: ha üres, forebet `weather_temp` fok → `{temperature_c,
  source:"forebet", observed_at}`; `venue`: ha üres, forebet venue név;
- `preview`/`preview_hu`: **nem** írjuk át; a forebet intro a `forebet.intro`
  (generált szöveg, `intro_generated:true`), nem forrás-tény;
- `odds`: **nem** kap forebet adatot (policy).

A detail `provenance` += `{source:"forebet", path:"raw/forebet-day.json",
match_id, url}`; a `meta.sources_used` is tartalmazza a `forebet`-et. Ha a
meccs forebet-only, a `detail_of` forebet-ág adja a detail alapmezőit
(`raw_document="raw/forebet-day.json"`, üres lineups/stats blokkok, `events`
a forebet mappingból, `halftime_source:"forebet"`).

### 5.4 Research séma

`docs/api-schema.py`: a `detail_schema` kapjon `forebet` (object|null) mezőt,
a `daily_schema` `source_ids`/`sources`/`venue`/`form` deklarációt (a
validator ismeretlen kulcsot ma is elfogad, de az új mezőket deklarálni kell).
A `validate --validate` minden export után fusson.

### 5.5 v2 ingest

- Új migráció `db/migrations/0053_match_insight_forebet.sql`:
  `ALTER TABLE fact.match_insight ADD COLUMN IF NOT EXISTS forebet jsonb;`
  tranzakciósan, visszaállítási kommenttel (DROP COLUMN).
- `rust/crates/ingest/src/research_insight.rs`: `SECTIONS` + `"forebet"`,
  `insight_payload` átveszi a `forebet` blokkot; `link_payload` a forebet
  `source_url`-t is hozzáadja (`kind:"source"`, `label:"Forebet"`); unit teszt.
- `rust/crates/storage/src/repositories/match_insight.rs`: `upsert` +
  `fetch_json` `forebet` oszlop; `dedupe.rs` insight-átmozgatás column listája
  += `forebet`.
- `rust/bins/footballctl/src/match_insight_import.rs`: a `_fm`/`_espn` fájlszűrő
  helyett minden `.json` a napi match könyvtárból (a forebet detail fájlok is
  bekerüljenek).
- A worker-út (`research.rs` → `match_insight` observation → `canonicalize`)
  változatlanul működik, mert ugyanazt az `insight_payload`-t használja;
  a forebet-only sorok `forebet` detail JSON-ját a meglévő `detail:<uid>` job
  dolgozza fel (`links.self` jelen van, `coverage.detail="ok"`).
- A v2 `research.rs` `parse_day` a `forebet:<id>` uid-ből `forebet:<host_id>` /
  `forebet:<guest_id>` team kulcsokat képez; a verseny ország-szkópolt refje
  `forebet` versenyekre is a meglévő create_on_miss utat használja. A
  versenyek a research payload szerinti tier/priority értéket kapják (a meglévő
  research-viselkedés: tier 0, priority 30); külön forebet-prioritás nincs.

### 5.6 Kliens

- `MatchInsightModels.swift`: `MatchInsight` += `forebet: ForebetInsight?`
  (opcionális, backward-compatible) + típusok: `ForebetInsight`,
  `ForebetMarket`, `ForebetFormBlock`, `ForebetFormRow`, `ForebetH2H`,
  `ForebetStandingGroup`, `ForebetInjury` stb. A DTO toleráns a hiányzó
  kulcsokra (minden mező opcionális).
- Megjelenítés: új „Forebet előrejelzés” kártya a meccs-részletező pre-match
  szekciójában (a `PrematchMetricsBlock` mellett), csak ha `insight.forebet`
  jelen van:
  - fejléc: forrás „Forebet”, rögzítés ideje, „Nem ellenőrzött előrejelzés”
    chip (a research insight trust-nyelvével);
  - piacok: mind a 10 piac magyar címkével (`1X2`, `Pontos eredmény`,
    `Over/Under 2.5`, `Félidő 1X2`, `Félidő/Végeredmény`, `Mindkét csapat
    szerez`, `Kétesély`, `Ázsiai hendikep`, `Kártyák`, `Szögletek`), tipp,
    valószínűség(ek), predikált eredmény, `coef` („Forebet szorzó”),
    `best_odds`/mozgás; lezárt meccsnél talált/nem talált + tényleges érték;
  - forma (utolsó 6 + hazai/idegenbeli), H2H összegzés + sorok, tabella
    (két csapat kiemelve), overall statok párbaja, trendek, sérültek, intro
    („generált szöveg” jelöléssel).
- `DetailPresentation.sourceLabel`: `"forebet" → "Forebet"`.
- Piac-címkék: `MarketDisplay`/`AnalysisDisplay` ismerje a forebet kulcsokat
  (`ht_1x2`, `htft`, `asian_handicap`, `cards`, `corners`, `goalscorers`,
  `double_chance`, `ou25`, `score`).
- Tesztek: Core dekódolás + prezentáció tesztek, app-view teszt, és a
  `tests/fixtures/contract/` + `tests/fixtures/ui/` fixture-ök frissítése
  (a meglévő kontraktusfixture-ök változatlanul dekódolódnak, mert a `forebet`
  opcionális).

### 5.7 Eredmény és elszámolás

- A forebet eredmények/státuszok a research merge-en át jutnak a v2
  `match_core` obszervációba; a v2 meglévő `canonicalize` szabályai döntenek
  (terminális eredmény csak konzisztens státusszal; lezárt eredmény nem íródik
  felül; `postponed`/`cancelled`/`awarded` a kanonikus szótár szerint).
- A forebet-only meccsek a v2 napi feedjébe és a meglévő publikálási kapuba
  kerülnek; a `verified_publish`/`provisional_publish`/`withheld` állapotot a
  meglévő szabálymotor dönti el (nincs forebet-specifikus kivétel).
- A forebet `hits` (talált/nem talált + tényleges érték) a `forebet.hits`
  blokkban jelenik meg; a lezárt meccsek elszámolása a v2 meglévő
  eredmény-elszámolási útján (kittybot/analytics) történik, a forebet
  predikció saját mérésére ebben a szeletben nem épül új mérőrendszer.
- `no_result`: nem lesz hamis eredmény; a research `unknown` státuszként
  marad (a napzárás stale_no_result konvenciója szerint).

### 5.8 Üzemeltetés és visszatöltés

- A `refresh_day` az `api-export.py`-ból fut, így a meglévő óránkénti live
  tick és a napi/13:00/01:15 körök is friss forebet adatot exportálnak; a
  forebet saját cronja (08:00 preview, 10:30 settle, 11:15/19:15 details)
  változatlan marad.
- Első ellenőrző visszatöltés: 2026-12-18…12-22 (a forebet DB-ben lévő napok)
  a dev DB-be a meglévő research-import úton (discovery jobok + detail jobok +
  `match-insight-import`); a teszt-DB-n előbb migráció + tesztek.
- A meglévő `docs/forebet-import.py` kézzel is futtatható napokra.

## 6. Tesztelés és elfogadási kritériumok

Research oldal (kézzel futtatva, eredmény rögzítve):

- `python3 docs/forebet-import.py 2026-12-20` → snapshot létrejön, ismételt
  futás idempotens; a forebet.db nem módosul (mtime/hash ellenőrzés).
- `python3 docs/api-export.py 2026-12-19` / `2026-12-20` → 
  - a forebet sorok 100%-a vagy meglévő sorba olvad (`source_ids.forebet`),
    vagy új `forebet:<id>` sorként megjelenik; nincs elveszett forebet sor;
  - nincs azonos napon azonos csapatpár + ±3 órán belüli duplikált fixture a
    kimenetben; az ambiguous sorok a `forebet_unresolved` listában vannak;
  - minden érintett match detail JSON-ban van `forebet` blokk; ahol korábban
    üres volt, kitöltődött a `form`/`head_to_head`/`injuries`/`standings`/
    `events`/`weather`/`venue`; az `odds` szekció nem tartalmaz forebet adatot;
  - `python3 docs/api-schema.py --validate` → 0 hiba.
- A meglévő 12-20-i research meccsek (359) száma nem csökken; a napi
  meccsszám nő (a tényleges értéket mérjük és rögzítjük).

v2 oldal:

- `cargo fmt --all --check`, `cargo clippy --workspace --all-targets -- -D
  warnings`, `cargo test --workspace` (a meglévő tesztekkel együtt) zöld;
  `./scripts/check-foundation.sh` exit 0.
- Migráció előbb `football_v2_test`-en, majd dev-en; utána `\d
  fact.match_insight` mutatja a `forebet` oszlopot.
- `footballctl match-insight-import --from 2026-12-19 --to 2026-12-21 --apply`
  → a forebet detail fájlok is feldolgozva, `fact.match_insight.forebet` nem
  null a forebet meccseknél.
- 12-19/12-20 research discovery + detail jobok után:
  - a v2 napi meccsszám érdemben nő (12-20: 403 → a tényleges egyesített
    szám), a meglévő meccsek nem duplázódnak;
  - `footballctl integrity --from 2026-12-19 --to 2026-12-20`: 0 hard hiba,
    0 feloldatlan cross-source; `dedupe matches/variants/fixtures`: 0 új
    csoport;
  - `GET /v1/day/2026-12-20` nagyobb meccsszám, a forebet-only meccsek is
    megjelennek a publikálási kapu állapotával; `GET /v1/match/{id}` egy
    forebet érintett és egy forebet-only meccsre tartalmazza
    `insight.forebet`-et;
  - a lezárt meccsek eredménye egyezik a forebettel a forebet-only esetben, és
    a meglévő eredmény nem változott ott, ahol más forrás már adott eredményt.
- Teszt-DB az integrációs tesztek után üres (`db-check.sh`).

Kliens:

- `swift test` (FootballAppCore) + `xcodebuild test -only-testing:FootballAppTests`
  zöld, új Forebet DTO/prezentációs tesztekkel.
- Valódi macOS kliens: a meccs-részletezőben egy forebet-only és egy forbetes
  meccsen a „Forebet előrejelzés” kártya látszik (forrás, rögzítés, piacok,
  forma, H2H, tabella, statisztika), a magyar szövegek visszaolvasva.

## 7. Döntések (a felhasználó által ránk bízott „legjobb megoldás” hívások)

- A) adatút: FootballResearch aggregátor, a v2 research forrása marad az
  egyetlen belépő.
- Forebet nem odds-forrás; a saját `coef`/`best_odd` a `forebet` blokkban,
  jelöléssel.
- A forebet-only meccsek bekerülnek a napi listába a meglévő publikálási
  kapuval; verseny-priority a meglévő research default (nincs új tier-heurisztika
  ebben a szeletben).
- Történelmi 2024+ backfill és forebet-kalibráció mérés későbbi szelet.
- Az as-of idő a forebet snapshot `prediction_captured_at` (`first_seen`) a
  predikcióra és `detail_captured_at` (`_fetched_at`) a részletekre; a
  visszatöltött napok forebet tippjei nem használhatók as-of mérésre (jelölés
  a blokkban: `prediction_captured_after_kickoff` /
  `detail_captured_after_kickoff`).

## 10. Builder-check kérdések — döntések

A független builder-check hat nyitott pontot talált; mindet itt döntöttük el
(a felhasználó a megoldásválasztást ránk bízta):

1. **Uid-stabilitás re-exportnál**: egy napra egyszer exportált uid nem
   változik. A merge napi link-térképet (`forebet-links.json`) vezet és a
   korábbi envelope uid-jeit figyeli; ha egy `forebet:<id>` sor később
   livescore/espn egyezést kap, a uid marad `forebet:<id>`, a másik forrás
   adatai olvadnak bele. Részletek: §5.2.
2. **Captured_at**: `prediction_captured_at = first_seen`,
   `detail_captured_at = _fetched_at` (fallback `parsed_at`); az `updated_at`
   bulk-refresh, as-of alapként nem használt. Külön `*_after_kickoff` flag a
   kickoff_utc-hez mérve. Részletek: §5.1, §5.3.
3. **Market-precedencia**: `market_picks`/`hits` a `pick`/`prob_split`/`line`/
   `odd`/`actual_score`/`hit`/`actual` hivatalos forrása; a detail `markets`
   csak fallback és a `coef`/`odds_detail`/`predicted_score`/`avg_goals`
   forrása. Részletek: §5.1.
4. **`no_result`**: `unknown` státusz a research szótárban; az `api-export.py`
   stale-számítása az `unknown`-t is `stale_no_result`-ként kezeli (nem
   blokkolja a napzárást), a v2 `unknown→scheduled` marad, hamis eredmény
   nélkül. Részletek: §5.2.
5. **Státusz-átvételi mátrix**: a meglévő terminális mindig nyer (kivéve
   hiányzó eredmény pótlása); nyitott + forebet terminális → forebet terminális
   átvétele (eredménnyel csak teljes FT-párnál); nyitott + forebet live → live
   csak scheduled/unknown esetén; élő + forebet live → meglévő marad;
   ellentmondás a `forebet_result_conflicts` listába. Részletek: §5.2.
6. **Nap-kosár**: a forebet sor a budapesti kickoff-dátum napi envelope-jába
   kerül (a bridge `date-1…date+1` forebet napokat olvas és `kickoff_local`
   dátuma szerint szűr); a `matches.date` eltérése nem számít. Részletek:
   §5.1.

## 8. Visszaállítási út

- FootballResearch: minden módosított script `.bak-20261221-forebet`
  mentéssel; a `forebet_source`/`forebet-import` hívás és a merge blokk
  visszaállítása a backupból; a `raw/forebet-day.json` fájlok törölhetők; a
  `api/v1` a régi scripttel újragenerálható.
- v2 kód: a szelet commitjának revertje; migráció visszaállítása
  `ALTER TABLE fact.match_insight DROP COLUMN forebet` (a tábla többi oszlopa
  érintetlen).
- Adat: a forebet-only új kanonikus sorok listázhatók
  (`identity.source_entity_ref` source=`research`, `source_entity_id` like
  `forebet:%`); eltávolításuk/archiválásuk külön, auditált lépés (nem
  destruktív automatikus takarítás). A meglévő meccsekhez csak hiánypótlás
  történt.

## 9. A builder-re maradt pontok

- A pontos forebet verseny-alias tábla tartalma (a mérés alapján; dokumentált
  átnevezések, találgatás nélkül).
- A forebet csapatnév-normalizálás pontos szabályai és a merge-tesztek
  (valós 12-19/12-20 adaton mérve: hány matched / new / ambiguous).
- A `forebet` blokk pontos JSON-szerkezete és a kliens DTO mezői (a design
  által megadott tartalommal).
- A megjelenítés vizuális részletei az `AppTheme` nyelvében.
