# 2026-12-19 — Napi checkpoint (szokásos napi rutin + 12-18-i lejárt meccsek lezárása)

## 1. Induló állapot

- Git: `main` @ `b1b5ce6` (ahead 2); a munka végén 14 új, még nem követett SQL
  script + ez a checkpoint.
- `./scripts/daily-check.sh` a nap elején: **ZÖLD** (exit 0).
  `footballctl integrity --from 2026-12-18 --to 2026-12-18`: **OK — de
  ADATHIÁNY**, hard hiba 0, feloldatlan cross-source 0, **lejárt scheduled 33**,
  withheld 3509, pending review 4.
- Cél: a 2026-12-18-i lejárt, eredmény nélküli `scheduled` meccsek lezárása
  (valódi eredmény / igazolt áthelyezés / S317 hold), a tegnapi new-source
  hullám utáni duplikátumok és entitás-problémák rendezése, statsinfo QA,
  záró ellenőrzések és checkpoint.
- A nap eleji forrásállapot: `research` 12-18-i fájl `complete_with_gaps`,
  5 nyitott sor (ls1928952, ls1798186, ls1870927, ls1881317, espn401942561);
  statsinfo 12-18-ra 0 sor (a cache-elt feed 08:35-i, 0 finished).

## 2. Futtatott ellenőrzések (záró állapot)

- [x] `./scripts/daily-check.sh` → **ZÖLD**, exit 0 (a nap végi futás;
  az első futás átmenetileg `[HIBA] daemon nem elérhető`-t adott, amíg a
  `footballd` egy nehéz kérésen pörgött — 99.8% CPU, majd 0% és `/v1/health`
  200; a második futás zöld).
  - 12-18: 142 meccs, 141 lezárt, 141 eredmény, `integrity`: OK
    (`lejárt scheduled` 0, `withheld` 2527, `duplikált` 0), reverify 142 meccs
    0 hiba (verified 88, provisional 54).
  - 12-19 API: 522 meccs (`finished` 17, `live` 6, `scheduled` 492,
    `postponed` 7), `open_past` 3 (a mai élő/lejárt meccsek), `withheld` 2,
    pending review 0, failed job 0, pending job 4, nyitott breaker nincs.
  - Hiányjelek 12-18: 147 detektált (missing_logo 91, missing_odds 56).
- [x] `footballctl integrity --from 2026-12-18 --to 2026-12-19`:
  **OK** (nem csak „ADATHIÁNY”): duplikált kickoff/fixture 0, feloldatlan
  cross-source 0, **lejárt scheduled 0**, lezárt eredmény nélkül 0,
  eredményhiány miatt visszatartva 3500, azonos csapatpár same-instant/day 0,
  árva provenance 0, aktív ref összevont entitásra 0, aktív match-ref meccs
  nélkül 0, függő review 0, withheld gate 2527, failed job 0, nyitott breaker 0.
- [x] `footballctl integrity --from 2026-12-18 --to 2026-12-23`: **OK**,
  lejárt scheduled 0, lezárt eredmény nélkül 0, withheld 3500, withheld gate 2527.
- [x] `footballctl audit --from 2026-12-18 --to 2026-12-19`:
  **TISZTA** (722 meccs; dupla szereplés 0, verseny-duplikátum 0,
  konszisztencia 0, visszatartva 2, ország nélküli csapattal 0).
- [x] `footballctl audit --from 2026-12-18 --to 2026-12-23`: **7 találat**
  — 6 dupla szereplés a First Division League-ben (lásd 6.2 nyitott pont:
  a v1 R17 date_only placeholderek 7 nappal korábbra dátumozva, ütköznek a
  valós R16 meccsekkel), 3 ország nélküli csapat. A 12-21-i és 12-23-i
  ütközések egy része a v1 helyőrző hibájából fakad, nem a mai
  eredmény/kickoff-javításból.
- [x] `dedupe fixtures --from 2026-08-01 --to 2027-06-30`: 0 csoport;
  `dedupe matches --date 2026-08-01 --to 2027-06-30`: 0;
  `dedupe variants --date 2026-12-18 --to 2026-12-23`: 0;
  `dedupe fixtures --from 2026-12-18 --to 2026-12-23`: 0.
- [x] `footballctl reverify --from 2026-12-18 --to 2026-12-23`:
  **955 meccs, 0 hiba** (verified_publish 573, provisional_publish 380,
  withheld 2); `reverify --from 2027-03-22 --to 2027-03-22`: 1 meccs, 0 hiba;
  a variáns-merge után `reverify --from 2026-12-19 --to 2026-12-19`:
  **580 meccs, 0 hiba** (verified 307, provisional 271, withheld 2).
- [x] `python3 scripts/statsinfo-coverage.py --days 4`:
  12-18: 140 finished / **71 linked** / 16 xG = **50.7%** (a nap elején 0.0%).
- [x] `/v1/match/01a24b48-2431-77f5-bc04-895aab9042d6` (Wil–Stade
  Lausanne-Ouchy): `stats_source: statsinfo`, `home_xg 1.73`, `away_xg 1.06`
  — egyezik a DB-vel.
- [x] `./scripts/check-foundation.sh` → **exit 0** (a tesztek zöldek; lásd 3.11).
- [x] `./scripts/db-reset.sh` (csak `football_v2_test`).

## 3. Elvégzett javítások

### 3.1 Tartalék-csapatok átkötése (auditált SQL)

- `scripts/archive/2026-12/2026-12-19-reserve-team-relink.sql` +
  `rollback-2026-12-19-reserve-team-relink.sql`.
- 3 hibás tartalék-bekötés gyökere: a reviewed `Eibar B` / `Girona B` /
  `Las Palmas B` aliasok a felnőtt entitáson ültek. 6 alias átmozgatva a
  reserve entitásokra, 3 meccs átkötve.
- Audit: `ops.audit_20261219_reserve_cleanup_objects` 6,
  `ops.audit_20261219_reserve_cleanup_matches` 3, `ops.audit_event` 9
  (`reserve-team-relink-2026-12-19`), `alias_entity_move` 6,
  `match_team_relink` 3.

### 3.2 Csapat-merge-ek (`identity merge-team --via-alias`)

9 merge (dry-run → `--apply`): Aviron Bayonnais FC ← Bayonne; Amedspor ←
Amed SFK; AZ II ← Jong AZ Alkmaar; Viktoria Köln ← Viktoria Cologne;
Petrolul Ploiești ← Petrolul 52; Penang ← Pulau Pinang; Western Sydney
Wanderers (női) ← Western Sydney; Utrecht II ← Jong FC Utrecht;
Gent II ← Gent U23.

### 3.3 Gent U23 kontextus-fix

- `scripts/archive/2026-12/2026-12-19-gent-u23-context-fix.sql` + rollback
  (dry-run → apply): `team_attribute_correction` (policy `gent-u23-2026-12-19`)
  — a research payload `senior/senior`, a v1 tükör `Gent II` is
  `senior/senior`, a 2026-12-10-i névjelölő batch `youth/youth`-ra állította;
  javítás `senior/senior`-ra, majd merge `Gent II` ← `Gent U23`.

### 3.4 Pending review-ök (4 → 0)

- `brighton` approve → `Brighton & Hove Albion (női)`
  `01a2507b-92cd-737d-ade6-72d9350de6d5`.
- `zwolle` approve → `PEC Zwolle (női)` `01a25583-cf41-736b-a9a5-e777c00ef3a4`.
- `paris-sg`: a `Paris SG N` `01a1f39f-a3e2-7612-96cb-74409026124f` ország
  NULL → FR: `scripts/archive/2026-12/2026-12-19-paris-sg-n-country-fix.sql`
  + rollback (policy `paris-sg-n-country-2026-12-19`,
  `team_country_correction`); majd merge `Paris Saint-Germain (női)`
  `01a2503d-c6d2-75b4-ab65-19a6fc177820` ← `Paris SG N`, majd approve
  `01a28d22-4e8d-7562-954c-d4c0adf14963`.
- `real-sociedad-2`: reviewed `Real Sociedad 2` alias beszúrva a
  `Real Sociedad B` `ce073baf-489b-4de6-83be-ffa824be84ad` entitásra:
  `scripts/archive/2026-12/2026-12-19-real-sociedad-2-alias.sql` + rollback
  (policy `real-sociedad-2-alias-2026-12-19`, `identity_alias_add`); majd a
  pending sor reject (`01a28d22-d98c-752d-b10c-ec858d18acb1`, indok: S318
  `skip_ref` miatt a tipplap payload branch=senior, a kanonikus entitás
  branch=reserve).
- DB ellenőrzés: `pending = 0`.

### 3.5 Duplikátumok és merge-ek (12-18/19)

- `dedupe variants --date 2026-12-18 --to 2026-12-19 --apply`: 2 merge
  (Farul `01a287d9-1e1d-77db-af58-06db44efdcac`; NK Istra–Osijek
  `01a287d9-1dd2-729f-9048-1672734cff79`); `NK Istra 1961` ← `Istra 1961`
  team merge (a hivatalos név és a 12-18-i exact research meccs a túlélőn).
- `dedupe matches --date 2024-01-01 --to 2027-12-31 --apply`: 12 csoport
  merge-elve; utána dry-run 0.

### 3.6 A 12-18-i 32 stale meccs lezárása

A 12-18-i 32 lejárt, eredmény nélküli `scheduled` meccsből: **12 valódi
eredmény** (`result-fill`: 11 Cymru + Anderlecht II–Seraing), **2 duplikátum**
merge (Araz–Şamaxı a 12-19-i exact sorba; Hapoel Acre–Kafr Qasim a research
12-18-i exact sorába, amely finished 2–6), **17 átütemezett** kickoff-javítás,
**1 S317 hold**; utána lejárt scheduled 0 (12 + 2 + 17 + 1 = 32).

- [x] **11 Cymru-eredmény (GSA 4406546–4406556 + Futbol24 Cymru South/North
  12-18; 2 meccsnél Flashscore/Sofascore is), `result-fill --apply`**:
  - Afan Lido–Carmarthen 0–1 `01a28909-3ab4-7162-9fd3-95f293a6c3c6`
    (audit `01a28dc4-0ae7-741e-8277-b1c838a92732`)
  - Baglan Dragons–Cardiff Draconians 1–2 `01a28909-3b08-722f-afbb-9d412123bddc`
    (`01a28dc4-0b65-72bd-a742-7dbbbd65c480`)
  - Llanelli–Llantwit Major 2–1 `01a28909-3b94-737c-8ec0-abeeeb87f86f`
    (`01a28dc4-0bc0-726b-abae-7db19ae727b1`)
  - Newport City–Caerphilly 3–1 `01a28909-3c65-7069-a989-ec6c780d2f23`
    (`01a28dc4-0c0b-73d5-a305-9aeffbfb5a0c`)
  - Pontypridd United–Ynyshir Albions 2–2 `01a28909-3d7b-76c6-950e-2089ea974a19`
    (`01a28dc4-0c5f-763b-86de-d80458154567`)
  - Swansea Univ.–Caerau Ely 2–0 `01a28909-3ed0-738e-b9b8-c1e4ed4d0fd4`
    (`01a28dc4-0cc8-772f-b86b-954cbffbff5f`) — a „Pure Swansea” a GSA-n és a
    Futbol24-en ugyanaz a klub, mint a `Swansea Univ.` (Wikipedia /
    pureswanseafc.com: Pure Swansea FC, korábban Swansea University FC);
    ezért a csapat-merge `Pure Swansea` ← `Swansea Univ.` megtörtént
    (alias `Swansea Univ. [reviewed]`, ref `tipplap:swansea-univ` átkerült).
  - Trethomas Bluebirds–Treowen Stars 3–1 `01a28909-4066-762d-a5af-32ce47366ea3`
    (`01a28dc4-0d36-718e-baf4-f0951aa6250e`)
  - Bangor 1876–Holyhead Hotspur 2–0 `01a28909-4a1b-77a1-a94d-b0c25a92544e`
    (`01a28dc4-0dd9-715e-8f46-6237775543a4`) — a GSA „Bangor City FC”-t ír,
    a Futbol24 „Bangor 1876 FC”-t ugyanarra a meccsre (a GSA-ban a klub
    alapítási éve az 1876); DB-ben `Bangor 1876` (soccerway:Gpq5lPbJ).
  - Buckley Town–Caersws 1–3 `01a28909-4a67-7010-8bb7-c1e950a33284`
    (`01a28dc4-0e65-7516-9746-42d665fd346a`)
  - Newtown–Mold Alexandra 4–1 `01a28909-4af3-75b2-83ba-4cfccfd9e085`
    (`01a28dc4-0ee8-77f8-b856-9527681c5197`)
  - Ruthin Town–Brickfield Rangers 2–1 `01a28909-4bc4-7677-ad7f-4f105f4e10a3`
    (`01a28dc4-0f67-7397-889d-83df148efbfc`)
- [x] **Anderlecht II–Seraing 3–1** `01a25aca-c515-761a-9d9f-5e2bfa9851b2`
  (LiveScore feed 1810484 + research 12-18 `ls1810484` + Transfermarkt
  `spielbericht/4912182`) → `result-fill --apply`
  (audit `01a28dc4-100c-76c5-a422-a71330f995b9`).
- [x] **Hapoel Acre–Kafr Qasim 2–6 — duplikátum-entitások és a téves
  result-fill visszavonása:**
  - A 12-18-i `Hapoel Acre–Kafr Qasim` v1 placeholderre előbb result-fill
    történt (audit `01a28dc4-10b8-7126-b4e0-f6b0e32712e9`, observation
    `01a28dc4-10ae-7323-ab11-fb05b35641e3`). Kiderült: ugyanaz a klub
    több forrás-entitáson él, és a valódi kanonikus fixture a research
    12-18-i exact sora `01a287d9-7c79-728a-8b05-d24386ad3e67`
    (`research:livescore:1799388`, 13:00 exact, finished 2–6).
  - Team-merge-ek `--via-alias`: `Hapoel Acre` ← `Hapoel Ironi Akko`;
    `Kafr Qasim` ← `SC Kfar Kasem`; `Kafr Qasim` ← `SC Kafr Qasim (fm)`;
    `Şamaxı` ← `Shamakhi FK`.
  - A téves result-fill visszavonása:
    `scripts/archive/2026-12/2026-12-19-hapoel-acre-resultfill-revert.sql`
    + `rollback-...` (policy `hapoel-acre-resultfill-revert-2026-12-19`,
    `manual_match_edit_revert`; dry-run → apply: 3 provenance sor,
    1 `core.match_result`, 1 observation törölve, status
    `finished` → `scheduled`; a teljes régi állapot az audit detail-ben).
  - `dedupe matches --date 2026-08-01 --to 2027-06-30 --apply`: **4 merge**
    (Şamaxı 3 + Kafr Qasim 1).
  - `dedupe fixtures --from 2026-08-01 --to 2027-06-30 --apply`: **32 merge**
    (31 azonos napos pár + 1 dátumon átnyúló: Araz Naxçıvan–Şamaxı
    12-18 12:00 date_only → 12-19 10:00 exact `01a28d25-a164-764e-b6e1-b7a5b9c76178`,
    a research `ls1852945` + openfoot refekkel; a 12-19-i élő sor a túlélő).
  - Norwich City U21–Ipswich Town U21: `dedupe pair --survivor
    01a287d9-4985-713f-80c1-b89f5e31cf81 --duplicate
    01a245d8-4955-7004-a17e-fc5d2da45bb7` (a v1 12-19 13:00 placeholder
    · v1-2628161; audit `01a28dd5-393e-7351-801e-8addb5933b0c`).
  - Utána `dedupe fixtures`/`dedupe matches` 2026-08-01..2027-06-30: 0.
- [x] **17 átütemezett meccs kickoff-javítása** —
  `scripts/archive/2026-12/2026-12-19-stale-2026-12-18-rescheduled-kickoff.sql`
  + rollback (policy `stale-2026-12-18-rescheduled-2026-12-19`;
  dry-run → apply `UPDATE 17`, 17 `match_kickoff_correction` audit
  `old_row`-ral). A kickoff_at + kickoff_precision a valós új időpontra áll
  (nem postponed): a források az új időpontot adják, a meccsek a valós napon
  `scheduled` státusszal jelennek meg; utána `reverify` a publish gate-eket
  átszámolta (minden mozgatott meccsnek 1 aktuális gate sora van a dátumán):
  - Enugu Rangers–Kano Pillars `01a24b91-1c42-7402-b1b5-9676e8603997`:
    **12-20 15:00Z** (LiveScore 1881317 + research 12-20 JSON `ls1881317`)
  - Stellenbosch FC–Mamelodi Sundowns FC `01a26449-c319-774e-902a-c8acdba44253`:
    **12-20 13:30Z** (LiveScore 1840007 + research 12-20 `ls1840007`)
  - Zira–Turan `01a25f6e-84b8-7451-ba7e-a89bb7cc2117`: **12-20 11:00Z**
    (LiveScore 1852944 + research 12-20 `ls1852944`)
  - Neftçi–Qəbələ `01a25f6e-8571-774a-96f9-e0566d292650`: **12-20 13:15Z**
    (LiveScore 1852949 + research 12-20 `ls1852949`)
  - Safa–Qarabağ `01a25f6e-843a-7123-8067-e391b1978f41`: **12-21 14:00Z**
    (LiveScore 1852948)
  - Sumqayıt–FC Kapaz `01a25f6e-8669-70be-ac94-1fce843128e6`: **12-22 15:00Z**
    (LiveScore 1852943)
  - Swedru All Blacks–Dreams FC `01a25555-0f9d-7411-b6cd-12f65b7bafe2`:
    **12-20 15:00Z** (LiveScore 1848653 + research 12-20 `ls1848653`)
  - Berekum Chelsea–Karela United `01a25020-4bd9-750d-87c2-94181e24378a`:
    **12-20 15:00Z** (LiveScore 1848656 + research 12-20 `ls1848656`)
  - Medeama–Bibiani Gold Stars `01a25020-4b8c-747c-939a-c216e9508b8d`:
    **12-20 15:00Z** (LiveScore 1848657 + research 12-20 `ls1848657`)
  - Young Apostles–Hearts of Oak `01a25020-4b64-762d-aa06-3df17e7e83ca`:
    **12-20 15:00Z** (LiveScore 1848654 + research 12-20 `ls1848654`)
  - Samartex–Basake Holy Stars `01a25555-0ec4-7053-b008-e290b314ae4e`:
    **12-20 16:00Z** (LiveScore 1848658 + research 12-20 `ls1848658`)
  - Hapoel Kfar Shalem–Bnei Yehuda `01a25aaa-adc4-72b4-b7d4-cd7f89bee9f6`:
    **12-21 17:00Z** (LiveScore 1799390 + Flashscore 21/12/2026)
  - Ironi Modiin–Hapoel Kfar Saba `01a2459f-6cee-7176-9483-d5fa2e28fda1`:
    **12-21 17:00Z** (LiveScore 1799392 + Flashscore 21/12/2026)
  - Maccabi Kabilio Jaffa–FC Ashdod `01a25aaa-af1d-762a-8ab9-2ab0dabe773b`:
    **12-21 17:00Z** (LiveScore 1799395 + Flashscore 21/12/2026)
  - Al Jabalain–Al-Adalah `01a26453-b80a-7162-8bbd-2a9e6cddfb51`:
    **12-23 12:25Z** (Flashscore fixture-lista + meccs-oldal, Round 16,
    `EgQxFl2T`; a 12-18-i találkozó halasztva)
  - Hajer–Damac `01a26453-b7cb-7464-864a-6abd971c1aaa`: **12-23 14:35Z**
    (Flashscore fixture-lista `APB89SPj`, Round 16; xscores 23-12-2026;
    Sofascore: postponed 18/12)
  - Norwich City U21–Ipswich Town U21 `01a287d9-4985-713f-80c1-b89f5e31cf81`:
    **2027-03-22 19:00Z** (LiveScore meccs-oldal `startDate`
    2027-03-22T19:00:00Z, Eid 1870927; BBC Sport event page: Mon 22 Mar 2027,
    kick off 19:00)
- [x] **Querétaro–Puebla — S317 unresolved result hold** —
  `scripts/archive/2026-12/2026-12-19-queretaro-puebla-hold.sql` + rollback
  (policy `stale-2026-12-18-unresolved-hold-2026-12-19`; 1
  `ops.editorial_hold` `S317_unresolved_result` + 1 `match_editorial_hold`
  audit `old_row`-ral). Bizonyíték: ESPN event 401942561 `STATUS_SCHEDULED`
  „12/18 - TBD”, Flashscore meccs-oldal eredmény nélkül; e-consulta.com
  2026-12-18 17:44 cikk („Wilke y Mustre sacuden las redes en el amistoso
  del Puebla ante Querétaro”): a meccs lejátszódott, de „los clubes
  mantuvieron en privado el resultado final” — hiteles végeredmény nincs,
  ezért nem írtunk be semmit.

### 3.7 Variáns duplikátumok (12-19)

- `dedupe variants --date 2026-12-18 --to 2026-12-23 --apply`: 2 merge —
  Super League 2 Anagennisi Karditsas (túlélő `01a28d26-9f12-754b-bcf5-4a75637f8772`,
  áldozat `01a2503d-95c3-709a-88ef-7e4fe238fcbe`); Liga 3 Caldas–Santarém
  (túlélő `01a28d26-ee87-759e-a213-e3c7492d9ed7`, áldozat
  `01a25f1d-5425-7267-a759-239ef01235e7`); utána dry-run 0.

### 3.8 statsinfo QA

- [x] **12-18-i statsinfo lefedettség (0% → 50.7%):** a
  `data/statsinfo/2026/12/18/feed.json` 2026-12-18 08:35-i, 259 meccses,
  0 finished pillanatkép volt; a `statsinfo-import` lezárt napra a cache-t
  használja, ezért 0 sort hozott. A cache-t félretéve
  (`feed.json.stale-0835`; biztonsági másolat
  `/tmp/statsinfo-2026-12-18-stale-cache/feed.json`) friss feed (264 meccs,
  238 FT, 5 Pen, 20 Pst, 1 „-”) letöltve:
  - dry-run: 264 feed / 243 befejezett / 239 game-doc / 78 linkelt
    (8 anchor);
  - `--apply`: **80 linkelt (8 anchor), 65 match_stats, 1414 team-stat-sor,
    340 esemény, 385 felállás-sor, 0 játékos-stat** (1 game-doc 502-t
    adott vissza a dry-runban, az apply-ban már megvolt).
  - Összesítő (előtte → utána): `fact.match_stats` 145 114 → **145 179**,
    `fact.match_team_stats` 1 016 017 → **1 017 223**, `fact.match_incidents`
    369 447 → **369 787**, `fact.match_lineups` 755 862 → **756 401**,
    `fact.match_player_stats` 10 560 835 → **10 561 913**, aktív statsinfo
    ref 1823 → **1895**.
  - `statsinfo-coverage.py --days 4`: 12-15 54.4%, 12-16 51.6%, 12-17 59.4%,
    **12-18 50.7%** (140 finished / 71 linked / 16 xG).
- [x] **API xG ellenőrzés:** `/v1/match/01a24b48-2431-77f5-bc04-895aab9042d6`:
  `stats_source: statsinfo`, `home_xg 1.73`, `away_xg 1.06` (DB-vel egyezik).
  A Verona–Cremonese meccsnél `stats_source: research` (a preferencia
  research → statsinfo → understat), `home_xg 2.32 / away_xg 1.35`.
- [ ] **Referee CSV út — NEM ELLENŐRZÖTT:** a football-research
  `api/v1/enrichment/<date>.json` fájljai 12-16..12-19-re üres objektumok
  (0 `csv_referee`; az utolsó kitöltött napok 12-12..12-15, 97 találat).
  A research projekt `football-csv-backfill.py` / `api-export.sh` láncának
  kérdése; a v2 API-n a Wil-meccs `referee: None`. Nem módosítottuk.

### 3.9 Ellenőrzés és visszaállítás

- Visszaállítási utak: minden mai SQL mellett ott a `rollback-*.sql`
  (policy-alapú, `old_row`-ból); a dedupe-ek `ops.dedupe_archive` payloadból
  (merge `survivor_id`/`duplicate_id` + `ops.audit_event`
  `match_dedupe_merge`); a team-merge-ek `ops.entity_merge_archive` +
  `team_merge` audit; a statsinfo import idempotens (ON CONFLICT) és a
  `statsinfo_import` auditban soronként nyomon követhető; a Querétaro hold
  a rollback scripttel visszavonható.
- Kockázat: a Hapoel Acre/Kafr Qasim merge-ek 4 entitást (Hapoel Ironi
  Akko, SC Kfar Kasem, SC Kafr Qasim, Shamakhi FK) olvasztottak be a
  nagyobb történelmi entitásba; a 32 fixture-merge archivalt, az eredmények
  és a forrás-refek a túlélőkre kerültek.

### 3.10 Merge-ek száma (napi audit)

`ops.audit_event` 2026-12-19: `player_import` 2135, `statsinfo_import` 172,
`manual_match_edit` 89, `match_dedupe_merge` 74, `match_kickoff_correction`
17, `team_merge` 16, `alias_entity_move` 6, `issues_detected` 4,
`match_team_relink` 3, `identity_approve` 3, `team_attribute_correction` 1,
`team_country_correction` 1, `identity_reject` 1, `manual_match_edit_revert` 1,
`match_editorial_hold` 1, `identity_alias_add` 1. `ops.dedupe_archive` 74.

### 3.11 Kapuk és teszt-DB

- `scripts/check-foundation.sh` első futása piros: a `football_v2_test`
  tesztadatbázisban 14 üzleti sor volt → `scripts/db-reset.sh` (csak a
  teszt-DB) lefuttatva.
- Utána egy teszt (`football-storage` `repositories::weather::tests::cache_roundtrip_and_replacement`)
  `VersionMissing(51)` hibával elhasalt, mert a `sqlx::migrate!` a
  0051 migráció előtt lett lefordítva; a `rust/crates/storage/src/lib.rs`
  érintésével (újrafordítás) a `scripts/check-foundation.sh` **exit 0**.

## 4. Változott fájlok

Új (nem követett) fájlok a `scripts/archive/2026-12/` alatt:

- `2026-12-19-reserve-team-relink.sql` + `rollback-2026-12-19-reserve-team-relink.sql`
- `2026-12-19-gent-u23-context-fix.sql` + `rollback-2026-12-19-gent-u23-context-fix.sql`
- `2026-12-19-paris-sg-n-country-fix.sql` + `rollback-2026-12-19-paris-sg-n-country-fix.sql`
- `2026-12-19-real-sociedad-2-alias.sql` + `rollback-2026-12-19-real-sociedad-2-alias.sql`
- `2026-12-19-hapoel-acre-resultfill-revert.sql` + `rollback-2026-12-19-hapoel-acre-resultfill-revert.sql`
- `2026-12-19-stale-2026-12-18-rescheduled-kickoff.sql` + `rollback-2026-12-19-stale-2026-12-18-rescheduled-kickoff.sql`
- `2026-12-19-queretaro-puebla-hold.sql` + `rollback-2026-12-19-queretaro-puebla-hold.sql`
- `docs/checkpoints/2026-12-19/checkpoint.md` (ez a fájl)

Kód nem változott; adatbázis- és adatváltozás auditált SQL-lel / footballctl
CLI-vel történt. A `data/statsinfo/...` és a `data/` gitignore-olt.

## 5. NEM ELLENŐRZÖTT

- App UI megjelenés (a kliens nem indult ebben a szeletben).
- Referee CSV út a research projektben (lásd 3.8) — 12-16..12-19-re nincs
  `csv_referee`.
- A 12-19-i `open_past` 3 sor a mai nap folyamán (élő/lejárt mai meccsek) —
  a rutin része, nem mai stale.
- A statsinfo-import 1 game-doc 502-t adott a dry-runban (1897807), az apply
  a cache-elt adatokkal ment.

## 6. Nyitott pont / következő döntési pont

### 6.1 Rövid távú (holnapi rutin)

- A frissen átütemezett 17 meccs (12-20..12-23, 2027-03-22) szerepel-e a
  megfelelő napi feedben és kap eredményt a következő napokon.
- A 12-20-i research napi fájl feldolgozása: a `livescore` azonosítók
  folytonossági linkje (S289) miatt a kanonikus kickoff nem íródik felül —
  figyelni kell, hogy ne keletkezzen második sor a 12-20-i meccsekre
  (Stellenbosch, Ghana 5, Zira, Neftçi; ezek új ls-id-kkel jönnek a 12-20-i
  fájlban, natural-key exact egyezéssel a most mozgatott sorokra kell
  illeszkedniük).
- A `Querétaro–Puebla` S317 hold a következő integrity futásban a
  „withheld” számban jelenik meg (nem stale).

### 6.2 Nyitott adathiba: Saudi First Division v1 helyőrzők (nem mai regresszió)

- A 2026-12-18..23-as `footballctl audit` 6 dupla szereplést jelez a
  `First Division League`-ben: a v1-import `date_only` placeholderei a
  Round 17-18 meccsekre 7 nappal korábbi dátumon állnak (pl. Al-Adalah–Al-Zulfi
  12-23 12:00 és Damac–Al-Jabalain 12-23 12:00, míg a Flashscore/Soccerway
  Round 16-ja 12-21..23, Round 17-je 12-28..30; a 12-21-i `Al Tai–Al Jeel`,
  `Al-Jandal–Al Ula` 12-21 12:00 szintén ütközik a v1 saját 12-21-i exact
  soraival). A 12-23-ra mozgatott két valós R16 meccs (Al Jabalain–Al-Adalah,
  Hajer–Damac) ezekkel a hibás v1 helyőrzőkkel ütközik.
- A v1 R17/R18/R19 jövőbeli dátumai ellentmondanak egymásnak (a Flashscore
  R19 date-projectionje is ütközik az R18-cal: pl. Al Najma 01-04-en
  kétszer), ezért a teljes liga-dátumrendezés **külön szelet** (nem
  találgatunk): a Flashscore/Soccerway R16/R17 dátuma egyezik és
  konzisztens, a R18+ jövőbeli dátumok ellenőrzése még nyitott.
- Emellett 3 ország nélküli csapat a 12-20..23-as sávban (nem mai
  regresszió).

## 7. Handoff

- **SZELET:** 2026-12-19 napi rutin + 12-18-i stale lezárás — **ZÖLD**
  (integrity 12-18..19 OK, lejárt scheduled 0; audit 12-18..19 TISZTA;
  daily-check ZÖLD; check-foundation exit 0).
- **VÁLTOZOTT:** 14 új SQL script (7 pár + rollback) a
  `scripts/archive/2026-12/` alatt; `docs/checkpoints/2026-12-19/checkpoint.md`.
  Kód nem változott.
- **FUTOTT:** lásd 2. és 3. pont számait (integrity OK; reverify 955 + 580 + 1
  meccs 0 hiba; result-fill 13; kickoff-correction 17; dedupe archive 74;
  statsinfo 12-18 80 link / 71 linked a coverage-ben; check-foundation exit 0).
- **NEM ELLENŐRZÖTT:** app UI; referee CSV (research oldal); 12-19-i
  `open_past` 3; a 12-20-i research feldolgozás utóhatása.
- **KOCKÁZAT:** a Hapoel Acre/Kafr Qasim/Şamaxı entitás-merge-ek 4 entitást
  olvasztottak össze; visszaállítás `ops.entity_merge_archive`-ból és a
  rollback SQL-ekből lehetséges. A Saudi First Division jövőbeli
  helyőrző-dátumai nyitottak (6.2).
- **VISSZAÁLLÁS:** minden SQL rollbackje a párjával; a dedupe-ek
  `ops.dedupe_archive`; a team-merge-ek `ops.entity_merge_archive`; a
  statsinfo import idempotens.
- **KÖVETKEZŐ DÖNTÉSI PONT:** (1) a Saudi First Division jövőbeli
  fordulóinak (R17-R19) dátum-rendezése külön szeletként, külső források
  egyeztetésével; (2) a referee CSV út a research projektben; (3) a holnapi
  rutin a frissen mozgatott 17 meccs eredményeivel.
