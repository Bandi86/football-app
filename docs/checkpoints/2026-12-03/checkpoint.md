# 2026-12-03 — checkpoint

## Induló állapot

- A `Women's World Cup Qualification UEFA Playoff` (`01a20db2-7453-75ec-9f1c-f4cc37ce8860`)
  kanonikus versenyben 40 meccs / 39 eredmény.
- A `Poland – Republic of Ireland` (2026-12-01 18:00 +01, `01a2305b-30b2-756a-9201-073a71196f18`)
  `scheduled` volt, eredmény nélkül; a sor még nem-`(W)` csapat-entitásokat használ.
- Az integrity 2026-12-01-re **17** lejárt, eredmény nélküli `scheduled` sort mért.

## Szelet: a meccs forrás-eredménye

### Bizonyíték (mért)

- Research napi feed: `api/v1/daily/2026/12/2026-12-01.json`, `revision 13`,
  `generated_at 2026-12-02T06:32:46Z`, `day_closed=true`, `data_status=complete_with_gaps`.
- A feed `fm5801252` rekordja: `Poland (W) – Ireland (W)`, `status.code=finished`,
  `score 0–1`, `halftime 0–0` (`halftime_source: livescore`),
  forrás: `https://www.fotmob.com/match/5801252`; részletes fájl
  `api/v1/matches/2026/12/01/2026-12-01_poland-w-vs-ireland-w_fm5801252.json`.
- A `stage.observation`-ben a `01a23575-8db5-7477-bf5f-11eded25169a` (`fm:5801252`,
  `match_core`, 2026-12-02 07:32:46 +01) `finished`; ehhez nem tartozott
  `fact.provenance` sor, ezért nem jelent meg a kanonikus meccsen.
- A kanonikus sor kiválasztott provenance-a az ESPN-rekord (`espn:401916353`),
  ami `scheduled` — innen a hiányzó eredmény.
- A 2026-12-02 09:44:05-ös `S81 utomerge` áldozatának (`01a2304d-a5a0-…`,
  `livescore:1794421`) archív payloadja `result: null`, `status: scheduled`,
  tehát a merge nem dobott el eredményt.

### Írás (auditált)

`PUT /v1/match/01a2305b-30b2-756a-9201-073a71196f18/edit` (ops token), a meglévő
kézi szerkesztési úton: nyers artifact + `raw.capture` + `stage.observation` +
`fact.provenance` + `ops.audit_event`, majd `reverify_match`.

- Kérés: `status=finished`, `home_ft=0`, `away_ft=1`, `home_ht=0`, `away_ht=0`,
  `decided_by=ft`, `idempotency_key=wwcq-pol-irl-2026-12-01-fm5801252`.
- Válasz: `http=200`, `reused=false`, `state=verified_publish`,
  `observation_id=01a23adf-c763-7547-b109-1b20e2a2f1e7`,
  `audit_id=01a23adf-c769-703c-80b4-61fa4d315eb0`.
- Ismételt PUT ugyanazzal a kulccsal: `reused=true`, `ops.audit_event` 2 → **2**
  (nem írt új bizonyítékot).

## Futott ellenőrzések (mért)

| Ellenőrzés | Eredmény |
|---|---|
| `curl PUT /v1/match/{id}/edit` | **200**, `reused=false` |
| ismételt PUT (idempotencia) | **200**, `reused=true`, audit-sor 2 → 2 |
| `core.match.status` | `scheduled` → **`finished`** |
| `core.match_result` | `0–1`, félidő `0–0`, `decided_by=ft`, `validity=valid`, `winner_method=regular` |
| `fact.provenance` (`status`, `result`) | kiválasztott: `manual-full-1.0`, `01a23adf-c763-…`; a korábbi `fixture-1.0` sorok `is_selected=false` |
| `ops.audit_event` | `ui` / `manual_match_edit`, before `{status: scheduled, result: null}`, after `finished 0–1` |
| publish gate | `verified_publish`, `blockers=[]` (újraszámolva 2026-12-03 08:47:53 +01) |
| `footballctl integrity --from 2026-12-01 --to 2026-12-01` | `verdict: OK`; lejárt scheduled **17 → 16**; duplikátum 0, árva provenance 0 |
| `GET /v1/day/2026-12-01` | 193 sor; a meccs `finished`, `home_score 0`, `away_score 1`, `publish_state verified_publish` |

## Szelet: interkontinentális playoff — verseny-merge

### Helyzet (mért)

Három verseny fedte ugyanazt az interkontinentális playoffot (mind `XX`, 2026/27):

| Verseny | ID | Meccs | Eredmény | Csapat-entitás | Forrás-név |
|---|---|---|---|---|---|
| `Women's World Cup Qualification Inter-Confederation Group Phase` | `01a1fc05-82a0-…` | 3 (11-28) | 3 | `(W)` | fotmob |
| `Qualification: Inter-Confederation Group Phase` | `01a2304d-a5fd-…` | 3 (12-01) | 3 | `(W)` | fotmob (12-01) |
| `WWCQ - Playoff Tournament` | `01a220f1-89f6-…` | 3 (11-28) | 3 | **férfi** | ESPN |

A hat meccs két külön kör (2026-11-28: Chinese Taipei–South Africa 0–1,
Uzbekistan–Papua New Guinea 3–0, Ghana–Ecuador 2–1; 2026-12-01: Papua New
Guinea–Chinese Taipei 1–5, Uzbekistan–Ghana 0–3, South Africa–Ecuador 1–0),
nem ugyanaz a hat fixture. A 12-01-i ESPN-sorokat korábban már merge-elték, ezért
a `WWCQ - Playoff Tournament` alatt csak a három 11-28-i férfi-entitású sor maradt.

**Forrás-ellenőrzés:** a `2026-11-28` feed (rev 29) mindkét forrásból ugyanazt a
kezdést adja (`espn401932280` és `fm6636851` = 14:00Z; `espn401932296`/`fm6636852`
= 16:30Z; `espn401932282`/`fm6636853` = 19:00Z). A 2026-12-01 feed (rev 13)
szerint a fotmob-rekordok versenyneve `Women's World Cup Qualification
Inter-Confederation Group Phase` (round `2`), az ESPN-é `WWCQ - Playoff Tournament`.

**Kezdés-hiba:** a 2026-11-21-én létrehozott `(W)` sorok 13:00Z / 15:30Z / 18:00Z-t
tároltak, azaz pontosan 1 órával a forrás előtt — a 11-30-i ESPN-sorok viszont a
forrás szerinti időt hordozták.

### Döntés

A kanonikus verseny a `Women's World Cup Qualification Inter-Confederation
Group Phase` (`01a1fc05-82a0-7438-a0cb-e2f6a5a2f155`): ez a családnév
(`… UEFA Playoff`, `… Inter-Confederation Group Phase`), a legrégebbi sor, valódi
`(W)` entitásokkal és eredményekkel. A másik kettő beolvad; a merge mindhárom
forrásnevet aliasként a túlélőre írja, így a következő ingest nem hozza vissza őket.

### Írás (auditált)

1. **Kezdés-javítás** a meglévő `PUT /v1/match/{id}/edit` úton (artifact + capture +
   observation + provenance + audit), mindhárom `(W)` sor a forrás UTC-idejére:
   `01a1fc05-83cd-…` 14:00Z (`01a23ae3-c649…`, audit `01a23ae3-c64a…`),
   `01a1fc05-83ce-…` 16:30Z (`01a23ae3-c662…`, audit `01a23ae3-c663…`),
   `01a1fc05-83d3-…` 19:00Z (`01a23ae3-c67f…`, audit `01a23ae3-c680…`).
2. **`footballctl identity merge-competition --apply --force`**:
   `WWCQ - Playoff Tournament` → kanonikus (3 meccs, 1 szezon-ütközés, 1 alias,
   1 ref; archív `01a23ae4-81de-…`, utána 0 duplikált meccscsoport);
   `Qualification: Inter-Confederation Group Phase` → kanonikus (3 meccs,
   1 szezon-ütközés, 2 alias / 1 eldobva, 1 ref; archív `01a23ae4-8232-…`).
   `ops.audit_event`: 2 × `competition_merge` (08:53:03).
3. **`footballctl dedupe pair`** a három 11-28-i párra, túlélő mindig a `(W)` sor:
   audit `01a23ae4-826f-…`, `01a23ae4-828d-…`, `01a23ae4-82ab-…`.

### Futott ellenőrzések (mért)

| Ellenőrzés | Eredmény |
|---|---|
| kanonikus verseny | **6 meccs / 6 eredmény**, mind `finished` |
| áldozat versenysorok | `01a220f1-89f6-…` és `01a2304d-a5fd-…` → **0 sor** (törölve) |
| aliasok | 3 forrásnév, mind `reviewed` |
| source-ref | 3 × `research` / `exact_external_id` / `active` |
| `integrity --from 2026-11-28` | OK; duplikált fixture 0, feloldatlan cross-source 0; `azonos csapatpár azonos pillanatban: 1` = `Australia (W)–Colombia (W)` (`Friendlies` vs `Women's International Friendly`), **nem ehhez a szelethez tartozik** |
| `integrity --from 2026-12-01` | OK; lejárt scheduled 16 (változatlan), azonos csapatpár 0 |
| `GET /v1/day/2026-11-28` | 3 interkontinentális sor, `(W)` nevek, 14:00/16:30/19:00Z, `finished`, `verified_publish` |
| `GET /v1/day/2026-12-01` | 3 sor, `finished` 1–5 / 0–3 / 1–0, `provisional_publish` (odds-trust, változatlan) |

### Visszaállás

- Meccsek: a három `ops.dedupe_archive` payload tartalmazza az áldozat teljes sorát,
  eredményét, provenance-át és source-refjét.
- Versenyek: az `ops.entity_merge_archive` payloadja a törölt verseny- és
  entitás-sorokat, a szezont és a meccs-azonosítókat is tartalmazza; a visszaállítás
  a verseny- és szezon-sor újraírása + `core.match.competition_id/season_id` visszaállítás.
- Kezdés: a három `/edit` audit `before` mezője a régi `kickoff_at`-et hordozza.

## Szelet: a 6 javított pár sorozatainak verseny-merge-e

### Helyzet (mért)

A 2026-12-01-i hat javított pár után három sorozatnál maradt két-két (illetve három)
verseny-entitás, ezért a következő ingest újra létrehozhatta volna a phantom sorokat:

| Sorozat | Entitások (meccsszám) | Kanonikus |
|---|---|---|
| Női barátságos | `Women's International Friendly` (70), `Women's Friendlies` (24), `Friendly International (női)` (5) | `Women's International Friendly` (`01a1fc05-48cd-…`) |
| U17-es VB | `World Cup U17` (74), `Knockout Stages` (18), `U17-es VB` (2) | `World Cup U17` (`01a1fa03-eb7c-…`) |
| CONCACAF női WWCQ | `Women's World Cup Qualification CONCACAF` (4), `CONCACAF Qualification: Final Stage` (2), `Concacaf W Championship` (7) | `Women's World Cup Qualification CONCACAF` (`01a1fc05-55f7-…`) |

A döntés alapja mindháromnál ugyanaz, mint a UEFA-kanonikusnál: a családnév, a valódi
`(W)`/korosztályos entitások és a lezárt eredmények. A `Concacaf W Championship`
meccsei azonos fixture-ök voltak az `(W)` sorokkal (pl. Jamaica–Costa Rica 3–0),
csak férfi entitással és ESPN-névvel; a `Knockout Stages` a `FIFA U-17 World Cup`
forrásnevű kieséses szakasz volt.

### Írás (auditált)

`footballctl identity merge-competition --apply --force` hatszor (mindegyik előtt
dry-run), majd `dedupe pair` a merge miatt egy verseny alá került duplikátumokra:

1. `Friendly International (női)` → `Women's International Friendly` (5 meccs, 1 ref);
2. `Women's Friendlies` → `Women's International Friendly` (24 meccs, 1 ref);
3. `U17-es VB` → `World Cup U17` (2 meccs, 1 ref);
4. `Knockout Stages` → `World Cup U17` (18 meccs, 2 ref);
5. `CONCACAF Qualification: Final Stage` → `WWCQ CONCACAF` (2 meccs, 1 ref);
6. `Concacaf W Championship` → `WWCQ CONCACAF` (7 meccs, 1 ref; `--force`, mert 7 > 4).

Duplikátum-merge-ek (túlélő mindig az eredményes/`(W)` sor; audit `01a23aeb-1fc5…`,
`…1ffa…`, `…2022…`, `…2045…`, `…2067…`, `…2086…`, `…20a5…`, `…20c5…`, `…20e4…`):
5 CONCACAF (Jamaica–Costa Rica, USA–El Salvador, Canada–Panama, Mexico–Haiti,
USA–Jamaica), 2 U17 (Croatia–Uruguay, Italy–Tajikistan) és 2 női barátságos
(Peru–Dominican Republic, Bolivia–Uruguay `canceled` placeholder).

### Futott ellenőrzések (mért)

| Ellenőrzés | Eredmény |
|---|---|
| áldozat versenysorok | mind a 6 → **0 sor** |
| meccsszám | barátságos 99 → **97** (92 eredmény); CONCACAF 13 → **8** (8); U17 94 → **92** (86) |
| forrás-nevek | barátságos: 3 ref (`Women's Friendlies`, `Women's International Friendly`, tipplap `Friendly International (női)`); CONCACAF: 3 ref (mindhárom név); U17: 12 ref (`FIFA U-17 World Cup`, `Knockout Stages`, `U17-es VB`, `World Cup U17` + A–H csoportok) — mind `active` |
| aliasok | mindhárom forrásnév `reviewed` aliasként a kanonikuson |
| maradék duplikátum-pár a három versenyben | **0** |
| `integrity` 2026-11-27 / 11-30 / 12-01 / 12-02 | OK; duplikált fixture 0, feloldatlan cross-source 0, azonos csapatpár 0 |
| `integrity` 2026-11-28 | OK; csak a korábbi `Australia (W)–Colombia (W)` pár jelzett (nem érintett) |
| `GET /v1/day/2026-11-27` | Jamaica (W)–Costa Rica (W) **1 sor** 3–0; Peru (W)–Dominican Republic (W) **1 sor** 2–0 |
| `GET /v1/day/2026-11-30` | Croatia U17–Uruguay U17 **1 sor** 2–2; Italy U17–Tajikistan U17 **1 sor** 3–0 |
| `GET /v1/day/2026-12-02` | USA (W)–Jamaica (W) **1 sor** 0–1 |

## Szelet: research adapter — terminális státusz-címkék

### Hiba (mért)

A research feed a terminális állapotot néha a `code` helyett csak a `label`-ben adja:

| Feed-rekord | `code` | `label` | DB-státusz |
|---|---|---|---|
| `fm6419859` FK Pohronie–Slovan Bratislava | `live` | `Aband.` | `live` (ragadt) |
| `fm1000022453` Chanmari FC–Mohammedan SC | `live` | `AW` | `live` (ragadt) |

A `research.rs` `Status` struktúrája csak a `code`-ot olvasta, ezért a két meccs
`live` maradt, és a napi `open_past` számba bekerült. (A `Dynamo Kyiv–Livyi Bereg`
`ls1825589` sora `label: "Int."`, ez **nincs** a javításban — külön döntés kell.)

### Javítás

- `Status` kap egy `label: Option<String>` mezőt (`#[serde(default)]`).
- Új `canonical_status(&Status)`: a terminális címke elsőbbséget élvez a kóddal
  szemben; a `terminal_status_from_label` a `Aband.`/`Abandoned` → `abandoned`,
  `AW`/`Awarded` → `awarded` leképezést adja (pont és kis/nagybetű elhagyva).
  Nem terminális címke (`63'`, `FT`) nem írja felül a kódot.
- A `code`-leképezés kiegészült az `abandoned` értékkel (eddig `scheduled` lett volna).

### Futott ellenőrzések (mért)

| Ellenőrzés | Eredmény |
|---|---|
| `cargo test -p football-ingest --lib research::` | **11/11** (2 új: `terminal_label_overrides_live_code`, `non_terminal_label_keeps_the_code`) |
| `cargo test -p football-ingest --test research` | **15/15** (új: `terminal_status_labels_override_live_code`) |
| `cargo fmt --all --check` | 0 |
| `cargo clippy -p football-ingest --all-targets -- -D warnings` | 0 |

### Visszaállás / nyitva

- Kód: a `rust/crates/ingest/src/research.rs` és `tests/research.rs` visszafordítása;
  adatváltozás nem történt.
- A már tárolt `stage.observation` sorokban nincs `label`, ezért a két ragadt sor
  visszamenőleges javítása újraparse-olást vagy auditált kézi revíziót igényel —
  külön szelet. A `label: "Int."` (Dynamo Kyiv) címke leképezése szintén nyitott.

## Szelet: a két 12-01-i ragadt sor javítása + missing_finished metrika

### Adatjavítás (auditált kézi út)

`PUT /v1/match/{id}/edit` ops tokennel, `idempotency_key`-vel:

| Meccs | Forrás-címke | Új státusz | Observation / audit | Gate |
|---|---|---|---|---|
| FK Pohronie–Slovan Bratislava `01a2304d-b921-…` | `Aband.` | `abandoned` | `01a23af9-1e5e-…` / `01a23af9-1e60-…` | `verified_publish` |
| Chanmari FC–Mohammedan SC `01a2304d-ade1-…` | `AW` | `awarded` | `01a23af9-1eb2-…` / `01a23af9-1eb3-…` | `withheld` |

A Chanmari `withheld` oka `MATCH_RESULT_REQUIRED`: a domain `requires_result()`
szerint az `awarded` eredményt vár, a forrás viszont nem ad pontszámot (a feed
`score` mezője `null`). Publikálható adat hiányában a fail-closed viselkedés a
helyes — a meccs ezért a nap-listából kiesik, és csak a `gaps.withheld` /
Üzemeltetés mutatja. Eredményt nem találtunk ki.

### Metrika

- `missing_finished_result` dokumentálva: csak `finished`/`awarded` számít
  hiánynak (`MatchStatus::requires_result()` tükre); az `abandoned`/`canceled`/
  `postponed` eredmény nélkül is teljes állapot. Viselkedés nem változott, a
  szándék most explicit és tesztelt.
- Új teszt-bináris: `rust/crates/storage/tests/integrity_status.rs` —
  `missing_finished_result_only_counts_statuses_that_require_a_result`
  (`finished`+`awarded` → 2, `abandoned`+`canceled` → 0).
- **Fontos:** egy binárison belül csak **egy** `test_pool()`-os teszt futhat; a
  `test_support` advisory lockja folyamaton belül nem oldódik fel, ezért két
  DB-teszt ugyanabban a binárisban holtpontra fut (ma így derült ki). Új
  DB-teszt ezért külön `tests/*.rs` binárisba kerüljön.

### Futott ellenőrzések (mért)

| Ellenőrzés | Eredmény |
|---|---|
| `cargo test -p football-storage --test integrity_status` | **1/1** |
| `cargo test -p football-storage --test integrity` | **3/3** |
| `cargo fmt --all --check` | 0 |
| `cargo clippy -p football-storage --all-targets -- -D warnings` | 0 |
| `footballctl integrity` | `lezárt, eredmény nélkül: 1` (a Chanmari), `withheld gate: 6 → 7`, verdict OK — de ADATHIÁNY |
| `/v1/day/2026-12-01` | 192 sor: 169 finished, 16 scheduled, 6 postponed, **1 abandoned**, **0 live**; `open_past 15` (a két sorral korábban 17), `withheld 1`, `missing_result 0` |

### Visszaállás / nyitva

- Adat: a két sor visszaállítható `PUT /edit`-tel (`live`-ra), de az a hibás
  `open_past`-ot hozná vissza.
- Nyitva: a Chanmari akkor lenne publikálható, ha egy másik forrásból megvan a
  díjazott eredmény; az `Int.` (Dynamo Kyiv) címke leképezése továbbra is döntés
  előtt áll.

## Terv — verseny-névváltozatok kanonizálása

- [x] Terv megírva: `docs/superpowers/plans/2026-12-03-verseny-nevvaltozat-kanonizalas.md`
  (adatírás nélkül; A: read-only eltérés-riport, B: ingest szótár-bővítés,
  C: későbbi, külön jóváhagyott alias-seed + merge szelet).
- [x] Induló mérés: 1025 nem merge-elt verseny, 829 meccsel; fold-egyező
  duplikátum **0** — a maradék eltérés nem fold-kérdés. Nyers token-hasonlítás
  12 klasztert ad, de ezek jórészt legitim különversenyek (`Qualification`,
  `Playoff`) → a riportnak osztályoznia kell.
- [ ] Jóváhagyásra vár: a riport helye (új `competitions variants` vs `audit`
  bővítése) és a `review` küszöb (4. és 9. pont a tervben).

## Szelet: WWCQ merge-terv B fázis (18 meccs → (W) csapat-entitás)

- [x] Végrehajtás a terv 6. pontjának blokkjával (`ops.audit_event`,
  `action='wwcq_team_repoint'`, `policy='wwcq-duplikatum-2026-12-02'`),
  `psql -v ON_ERROR_STOP=1`, `COMMIT`, **exit 0**.
- [x] Előfeltételek (mért): 21 nem-`(W)` sor, 40 meccs, **40** eredmény
  (a terv 39-et írt — a Poland–RoI pótlás óta 40), 18 átirányítható,
  0 nem-női célpár.
- [x] Eredmény: **18 repoint + 18 audit-sor**, férfi slot 36 → **6**,
  nem-`(W)` sor 21 → **3** (a 3 RoI-sor), meccs 40, eredmény 40.
- [x] Duplikátum-ellenőrzések: azonos csapatpár+nap **0**, azonos pillanatú
  fixture **0**, kereszt-verseny pár **0**.
- [x] Napi listák: 10-09 **282 → 282**, 10-13 **195 → 195**, 12-01 **192 → 192**,
  az id-halmaz azonos; `status`/`home_score`/`away_score`/`kickoff_at`/
  `publish_state` eltérés **nincs**. Csapatnév-változás 13 + 5 sor (a `(W)` alak).
- [!] **Gaps NEM változatlan:** `missing_team_logo` 10-09 **99 → 109 (+10)**,
  10-13 **39 → 41 (+2)**, 12-01 változatlan. Ok (mért): mind a 18 átirányított
  meccsnél a férfi entitásnak volt `ops.asset` logója, a `(W)` párnak nincs —
  13/13 és 5/5 sor veszített logót, a napi szám a már hiányos sorok miatt
  +10/+2. Ez a terv 8. pontjában jelzett kockázat, nem adatvesztés.
- [x] `footballctl integrity --from 2026-10-09 --to 2026-12-01`: a mutatók a
  beavatkozás előttivel **azonosak** (0 dup / 0 árva / 1 lezárt eredmény nélkül /
  1 azonos pillanat / 2 azonos nap / 7 withheld), verdict változatlan.
- [x] Rollback-út dry-runban (`BEGIN … ROLLBACK`): 18 sor visszaáll → 21 nem-`(W)`
  sor, `ROLLBACK` után ismét 3. Éles rollback:
  `UPDATE core.match … FROM ops.audit_event WHERE action='wwcq_team_repoint' AND detail->>'policy'='wwcq-duplikatum-2026-12-02'`.
- [x] **R1 jóváhagyva** (2026-12-03). Ismételt futtatás írás nélkül elállt:
  `ERROR: előfeltétel: 21 nem-(W) sor várt, talált: 3` (exit 3), audit maradt 18.
  Újraellenőrzés: duplikátum-lekérdezések 0/0/0; meccs **40**, eredmény **40**
  (a terv 39-e elavult: a Poland–RoI eredmény pótlása óta 40; R1 ezt nem érintette).
- [ ] Nyitva: a 3 Republic of Ireland-sor (nincs `Republic of Ireland (W)`),
  és a `(W)` csapatok logó-assetje (a férfi logó átvételéről külön döntés kell).

## Szelet: WWCQ — maradék 3 meccs + 8 orphan (döntési doksi szerint)

- [x] Script javítva (`scripts/archive/2026-12/replay-2026-12-02-wwcq-w-teams.sh`): a preflight
  orphan-lekérdezéséből hiányzó `t` alias (ez volt a korábbi dry-run hiba),
  preflight a hátralévő **6** férfi slotra, idempotens „már kész” ág,
  fail-closed tranzakciós utóellenőrzések, és új **3b** lépés: a beolvasztott
  orphanok forrás-refjei + aliasai a survívorra (enélkül kemény integritási hiba).
- [x] **Dry-run exit 0**: férfi slot 6 / meccs 40 / orphan 7 → 0 / 40 / 40 /
  0 orphan / RoI (W)=1, `ROLLBACK`.
- [x] **Apply exit 0**: 3 repoint (`repoint_w_team`), 1 átnevezés
  (`rename_team_w`: Ireland Women → Republic of Ireland (W)), 7 orphan soft
  merge + 7 archív rekord, majd 7 forrás-ref + 7 alias áthelyezés
  (`wwcq_orphan_identity_moved`).
- [x] Első integritás a merge után **FAIL** volt (`aktív ref összevont
  entitásra: 7`) — a 3b javítás után **0**, verdict **OK** (a korábbi adathiányokkal).
- [x] Záró állapot: **40 meccs / 40 eredmény / 0 férfi sor / 0 megmaradt S81
  orphan / 1 Republic of Ireland (W)**; duplikátum-lekérdezések **0/0/0**.
- [x] Napi listák (10-09, 10-13, 12-01): id-halmaz, adat-mezők és **gaps
  azonosak**; a 3 érintett sor neve `(W)`.
- [x] Rollback dry-run: a 3 repoint auditból visszaáll (3 férfi sor), a rename
  auditból, az orphanok az `ops.entity_merge_archive` payloadból.
- [ ] Nyitva: 3 nem-S81 orphan (`Netherlands/Sweden/Switzerland Women`) és az
  `Andorra Women` (3 meccs, `gender=male`) — külön döntés.

## Szelet: 2026-12-01 — lejárt scheduled meccsek eredménye

- [x] Forrás frissítve: `collect-only.sh 2026-12-01` (exit 0, 213 meccs).
  FotMob **HTTP 401** → kihagyva; ESPN + LiveScore jött (96 lejátszott).
- [x] A 16 lejárt, eredmény nélküli scheduled sorból **1-nél** van eredmény:
  `AFC–Purmersteijn` (KNVB Beker) — ESPN + LiveScore **2–2**, félidő **0–0**,
  `FT-Pens` (büntető-arány a forrásban nincs). Beírva `PUT /v1/match/{id}/edit`-tel:
  observation `01a23b1c-be93-…`, audit `01a23b1c-be97-…`, gate `verified_publish`,
  `decided_by='ft'` (pens/ET mező nélkül — nem találtam ki arányt).
- [x] A maradék **15**-nél nincs eredmény a forrásban:
  **11** FotMob-os (forrás 401), **2** LiveScore-os továbbra is `NS`
  (Metalac–Vozdovac, Al Ta'awon–Al-Tahaddi), **2**-nek nincs forrás-refje
  (Tranmere–Salford, CR Belouizdad–AS Douanes).
- [x] Napi hatás (`/v1/day/2026-12-01`): 192 sor, finished **169 → 170**,
  scheduled **16 → 15**, `open_past` **15 → 14**, `missing_result` 0;
  a beírt meccs `2–2` / HT `0–0`, blokker nélkül.
- [x] `footballctl integrity --from 2026-12-01 --to 2026-12-02`: verdict OK,
  lejárt scheduled 31 (ebből 15 a vizsgált nap), 0 duplikátum/árva.
- [!] A research 12-01-es envelope frissült (215 → 213 meccs), de az ingest
  nem futott újra — a DB-ben a 12-01-es megfigyelések a korábbi pillanatképből
  vannak; a következő ingest majd a friss envelope-ból dolgozik.

## Szelet: miért nem kerül a finished forrás-megfigyelés a kanonikus sorra

- [x] Mérés (research, `observed_at >= 2026-10-20`, napi legfrissebb megfigyelés
  forrásonként): **25** kanonikus sor nyitott (`scheduled`), amelynél a legfrissebb
  `match_core` megfigyelés terminális (finished/awarded) és van FT, de a soron
  nincs `core.match_result`.
  Ebből **21**-nél a `status` provenance már a `finished` megfigyelésre van
  kijelölve (audit vs. adat ellentmondás), **4**-nél régebbi `scheduled` a kijelölt.
- [x] **1011** olyan forrás-kulcs (fm 693, espn 308, livescore 10) van 2026-11-01
  óta, amelynél a megfigyelés terminális + FT, de **nincs aktív match-refje**
  (fm-nél egyáltalán nincs ref sor) — ezek soha nem értek kanonikus sorhoz.
- [x] Ok: a `canonicalize` a státuszt/eredményt a **futás payloadjából** veszi
  (`fixture_match.status`), a provenance-t viszont a `observations_for_match`
  legfrissebb sorából (`ORDER BY observed_at DESC`, canonicalize.rs:1161-1179).
  Elavult envelope újrajátszásakor a kettő szétválik: `scheduled` payload →
  `merge_status` Unchanged, `status_admits_result` false → nincs írás, de a
  provenance a `finished` megfigyelésre állítja `is_selected=true`-ra
  (canonicalize.rs:589-780). Példa: KF Tirana–Skënderbeu (11-28 envelope,
  payload `scheduled`; kijelölt obs `fm:5944220` finished 3-2).
- [!] `fact.provenance`-on nincs `observation_id` index → a korrelált
  `exists` lekérdezések teljes szkennel; a mérést source-ref joinnal kellett
  megoldani (nem adathiba, csak lekérdezési költség).

## Szelet: Australia (W)–Colombia (W) duplikátum-merge

- [x] Két sor ugyanarra a fixture-re (2026-11-28 09:35+01, 3–1):
  `01a1fc05-6012…` **Women's International Friendly** (espn + tipplap ref,
  női csapatok) és `01a22c78-3ff3…` **Friendlies** (fm:6144981 ref,
  férfi-genderű csapatduplikátumokkal).
- [x] Helyes verseny: **Women's International Friendly** — a `Friendlies` a
  férfi/általános barátságos-bucket (`Men's International Friendly|INT`),
  a női versenyre mutat a tipplap `Friendly International (női)` és a
  research `Women's International Friendly`/`Women's Friendlies`.
- [x] Merge: `footballctl dedupe pair` (survivor = női sor). Audit:
  `ops.audit_event` `01a23b2c-9b22…` (`match_dedupe_merge`), archív:
  `ops.dedupe_archive` `01a23b2c-9af1…` (match+result+provenance+ref+gate+stats+odds).
- [x] Ellenőrzés: az adott pillanatban **1** sor maradt (női verseny, 3–1);
  fm-ref áthelyezve a túlélőre; duplikátum sor törölve; `integrity 11-28…29`:
  0 duplikált fixture/kickoff/cross-source, 0 azonos csapatpár, verdikt OK;
  `/v1/day/2026-11-28`: a meccs egyszer szerepel.
- [!] Nyitva: a `Friendlies` versenyben még **7** női meccs van (egyiknek sincs
  azonos pillanatú női-párja → verseny-besorolási, nem duplikátum-kérdés), és a
  két férfi-genderű `Australia (W)`/`Colombia (W)` csapatduplikátum entitásként
  megmaradt (meccs nélkül).

## Szelet: W-entitás rendbetétel (CONCACAF play-in + „… Women” duplikátumok)

- [x] Mért kiindulás: a 40 UEFA WWCQ playoff-sor **0 férfi slot** (a 21-es kör
  már korábban lefutott), a Poland–Republic of Ireland sor `Poland (W)`/`Republic
  of Ireland (W)`. Az egyetlen férfi entitást használó sor a **2 CONCACAF
  play-in** volt (4 slot).
- [x] `scripts/archive/2026-12/replay-2026-12-03-w-women-orphans.sh dry-run` → apply, idempotens
  (második dry-run: „már kész”). 4 slot repoint (`repoint_w_team` audit),
  5 team-merge (`ops.entity_merge_archive`: Netherlands/Sweden/Switzerland/
  Germany/Latvia Women → `… (W)`), refek és aliasok áthelyezve, entity
  `merged_into_id` beállítva, duplikátum team-sorok törölve.
- [x] A repoint latens duplikátumot hozott felszínre: a 2 play-in fixture a
  generikus `CONCACAF Play-In` verseny alatt is létezett `(W)` csapatokkal.
  `footballctl dedupe pair` ×2 (survivor = hivatalos WWCQ CONCACAF sor),
  audit `01a23b3a-187c…` / `01a23b3a-18a8…`.
- [x] Ellenőrzés: CONCACAF WWCQ 8 meccs / 8 eredmény / 0 férfi slot;
  `CONCACAF Play-In` verseny 0 meccs; UEFA playoff 40 meccs / 0 férfi slot;
  `integrity 2026-12-02` → OK; `/v1/day/2026-12-02` a két play-int `(W)`
  csapatokkal, eredménnyel mutatja.
- [!] A `integrity 2026-11-20…12-03` továbbra is FAIL: 1 duplikált fixture-csoport,
  36 cross-source, 28 azonos pillanat — ez **előző** backlog (a javítás előtt
  38/30/2 volt, tehát a szelet pontosan 2 párt szüntetett meg). A maradék
  elsősorban a Paraguayan Primera 2026-11-25-i sorai (nem ez a szelet).
- [!] Nyitva: `Andorra Women` (male gender, U19 W kategóriás meccsek — nem a
  felnőtt Andorra-duplikátum); `Azerbaijan Women` és `Bangladesh Women` — nincs
  `(W)` párjuk; a kiürült `CONCACAF Play-In` verseny-entitás; a női barátságos
  sorok férfi ellenfelei (Argentina, Faroe Islands).

## Szelet: két ragadt live sor + az „Int.” címke döntése

- [x] Ellenőrizve, hogy a két ragadt sor már javított (a 09:15-ös `PUT /edit`):
  `FK Pohronie–Slovan Bratislava` → `abandoned`, `Chanmari–Mohammedan` →
  `awarded` (eredmény nélkül, `withheld`); audit
  `01a23af9-1e60…` és `01a23af9-1eb3…` (`manual_match_edit`), eredmény-sor nincs.
  A két sor **nincs** `open_past`-ban, a napi szám ezért helyes.
- [x] Napi számok (`/v1/day`): 2026-12-01 `open_past` **14**, `missing_result` 0;
  2026-12-02 `open_past` **16** (ebből 1 a Dynamo Kyiv sor).
- [x] Döntés `Int.`-ről: **nem terminális** — a forrás félbeszakítást jelez
  (`code: live`, `label: Int.`, `minute: null`, score null), nem végleges
  kimenetelt; nem írjuk át `abandoned`/`awarded`-re, a státusz `live` marad
  (és jogosan `open_past`). Rögzítve: `docs/decisions/2026-12-03-int-cimke.md`
  + új unit-teszt `research::tests::interrupted_label_is_not_terminal`.
- [x] Futott: `cargo test -p football-ingest --lib research::` → **12/12**,
  `cargo fmt --all --check` → 0, `cargo clippy -p football-ingest --all-targets`
  → 0 hiba.
- [!] Nyitva: a `live` + `Int.` sor hosszú távon félrevezető a kliensen; külön
  `interrupted` kanonikus státusz csak migrációval lenne bevezethető (külön döntés).

## Szelet: terminális címke + ragadt `live` sorok sweep + Dynamo lezárás

- [x] Feed-sweep (daily 2026-11-25…12-03, `code: live` + terminális címke):
  **1 találat**, `ls1904669` FK Pohronie–Slovan Bratislava (`Aband.`) — már
  `abandoned` (audit `01a23af9-1e60…`). Más ilyen sor nincs; a DB-ben
  összesen **1** `live` sor volt: a Dynamo Kyiv–Livyi Bereg.
- [x] Dynamo Kyiv–Livyi Bereg: a forrás >19 órája `Int.` címkét ad, eredmény,
  játékperc és event nélkül (detail-fájl 5.8 kB, 0 event). Lezárva auditáltan
  `abandoned`-ként, eredmény nélkül: `PUT /v1/match/01a23573-c635…/edit`,
  `idempotency_key: dynamo-livyi-int-abandoned-2026-12-03`; observation
  `01a23b43-f217…`, audit `01a23b43-f21b…`, gate `verified_publish`.
- [x] Döntés rögzítve (`docs/decisions/2026-12-03-int-cimke.md`): az adapterben
  az `Int.` **nem** terminális (friss félbeszakítást nem zárunk le), az elavult
  esetet a kézi, auditált út zárja le; a `abandoned → finished` szabály miatt
  egy későbbi FT felülírja (canonicalize.rs teszt).
- [x] Ellenőrzés: `live` sorok 0; `/v1/day/2026-12-02` `open_past` **16 → 15**,
  `missing_result` 0; `footballctl integrity 2026-12-02` → OK.

## Nem ellenőrzött

- Az app felülete nem nézetett meg; csak az API-válasz és az adatbázis.
- A terv nem tartalmaz futtatott kódot (nincs új teszt/CLI még); a mérések
  read-only SQL-lekérdezések a dev adatbázison.
- A korábbi `Poland – Republic of Ireland` sor csapat-entitása változatlanul nem-`(W)`
  (`Poland`, `Republic of Ireland`); a 21 meccses W-entitás átirányítás továbbra is
  külön, jóváhagyásra váró szelet.
- Az `Australia (W)–Colombia (W)` azonos-pillanatú pár (két verseny alatt) nyitva maradt.
- A CONCACAF-verseny 2 play-in sora (El Salvador–Costa Rica, Panama–Haiti) férfi
  csapat-entitással maradt, mert nincs `(W)` párjuk; ez a W-entitás szelet része.

## Visszaállás

```sql
BEGIN;
DELETE FROM core.match_result
 WHERE match_id='01a2305b-30b2-756a-9201-073a71196f18'
   AND decided_at='2026-12-03 08:47:53.670759+01';
UPDATE core.match SET status='scheduled', updated_at=now()
 WHERE id='01a2305b-30b2-756a-9201-073a71196f18' AND status='finished';
UPDATE fact.provenance SET is_selected=false
 WHERE subject_kind='match' AND subject_id='01a2305b-30b2-756a-9201-073a71196f18'
   AND observation_id='01a23adf-c763-7547-b109-1b20e2a2f1e7';
UPDATE fact.provenance SET is_selected=true
 WHERE subject_kind='match' AND subject_id='01a2305b-30b2-756a-9201-073a71196f18'
   AND field_key IN ('status','result')
   AND observation_id='01a23575-8d98-73e7-918a-0c266a69c593';
COMMIT;
```

A kézi út által írt artifact/capture/observation/audit sorok megmaradnak (ezek a
visszaállítás bizonyítékai); a gate a következő ellenőrzésnél újraszámol.

## Következő döntési pont

- A W-csapat entitás-átirányítás (21 meccs), a 8 orphan `… Women` megszüntetése és a
  CONCACAF 2 play-in sor férfi entitásának cseréje.
- A maradék 16 lejárt, eredmény nélküli 2026-12-01-i sor forrás-oldali pótlása.
- Az `Australia (W)–Colombia (W)` cross-competition azonos-pillanatú pár eldöntése
  (`Friendlies` vs `Women's International Friendly`).
