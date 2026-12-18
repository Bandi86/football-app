# 2026-12-18 — Napi checkpoint (heti adatellenőrzés + hibafeltárás)

## 1. Induló állapot

- Git: `main` @ `7db29ce` (ahead 8), tiszta munkakönyvtár.
- Futó daemon: PID 872, BIND_ADDR `127.0.0.1:49372`, `/v1/health` 200.
- Telepített `agent/bin/footballd` 2026-12-17 09:33 (régebbi, mint a
  2026-12-17 16:14-es statsinfo commitok); `agent/bin/footballctl` 2026-12-17 16:09.
- Cél: gyors ellenőrzés, van-e adathiba/bug a hét (2026-12-14..18) meccseiben,
  majd további hibák feltárása és a folytatás megtervezése. Csak olvasó
  vizsgálat történt, adat nem módosult.

## 2. Ellenőrzések (futtatott parancsok)

- [x] `footballctl integrity --from 2026-12-14 --to 2026-12-18`:
  verdict **OK — de ADATHIÁNY**; hard hiba 0; `stale_scheduled_without_result` 8;
  `same_pair_same_day_groups` 3; `withheld_gates` 2519; `failed_jobs` 0;
  `open_breakers` 0; `pending_reviews` 0.
- [x] `footballctl integrity --from 2026-12-01 --to 2026-12-18`: ugyanaz,
  `same_pair_same_day_groups` 9 (a héten kívül 6 további gyanús pár).
- [x] `footballctl day --date 2026-12-14..18` és `ops.publish_gate`:
  látható (verified+provisional) sorok: 12-14: 99, 12-15: 74, 12-16: 100,
  12-17: 75, 12-18: 155; publikált napokon withheld 0.
- [x] `footballctl dedupe same-day --date` 2026-12-01..18 (dry-run).
- [x] `footballctl data-status --from 2026-12-14 --to 2026-12-18`.
- [x] Célzott SQL: duplikátum-párok, lejárt scheduled sorok, gender-eltérés,
  `identity.source_entity_ref`, `fact.provenance`, `ops.audit_event`.
- [x] `/v1/ops/status` (ops token): `stale=true` volt a lekéréskor
  (`computed_at=1970-01-01`, cache invalidálva); háttérfrissítés után
  `computed_at=2026-12-18 08:52:44+01`, stale 8, withheld 2518 → rendben.

## 3. A héten talált adathibák (2026-12-14..18)

1. **Duplikált/hibás párok a feedben (mindkét sor publikálva):**
   - 12-14 Teplice–Sparta Praha (12:00 UTC, 3:1) **és** Teplice–Sparta Prague
     (18:00 UTC, 3:1): két külön Sparta-entitás (`Sparta Praha` vs
     `Sparta Prague`), mindkettő `verified_publish`. A research/livescore
     szerint a valós kezdés 18:00 UTC.
   - 12-14 Turan Tovuz–Araz PFK (13:00, 0:0) **és** Turan–Araz Naxçıvan
     (15:15, 0:0): négy külön entitás (`Turan Tovuz`/`Turan`,
     `Araz PFK`/`Araz Naxçıvan`), mindkettő `verified_publish`.
   - 12-15 América–Pumas UNAM (4:0, 01:00 UTC) kétszer: `Liga MX Femenil
     Apertura` (MX) vs `Liga MX Femenil` (XX), két Pumas női entitás,
     mindkettő `verified_publish`.
   - 12-17 U Craiova–København (20:00 UTC) kétszer: `Universitatea Craiova–
     København` 0:3 `finished` `verified_publish` **és** `U Craiova–København`
     `scheduled` `provisional_publish` (a hazai csapat két entitása miatt; ez
     a 8 stale scheduled egyike, a valós eredmény a research JSON-ban 0:3).
2. **Hibás nemű entitás a hétvégén:** 12-14 NB I `FTC` (female) – Puskás
   Akadémia (male) 1:0 `provisional_publish`. Valójában a férfi Ferencváros–
   Puskás Akadémia meccs; a női `FTC` entitásra linkelődött. A végeredményt
   12-15-én kézzel rögzítették (`manual_match_edit`), a rossz entitás maradt.
3. **Forrásadat-hiány (nem bizonyított bug):** 7 további lejárt scheduled
   eredmény nélkül 12-17-ről: SA First Division 2, Sultan Cup 2, kameruni
   Elite 1 3. A research/livescore/tipplap tárolt állapota „scheduled”,
   eredmény sehol; web-ellenőrzés nem történt.

## 4. További hibák (a héten kívül, élő rendszerben)

1. **Nemek keveredése / rossz entitás-linkelés (ismétlődő gyöker-ok):**
   - 12-12 Première Ligue (női): `Fleury 91 (női)–Le Havre` (male) 6:2
     `provisional` **és** `Fleury 91 (női)–Le Havre (női)` 6:2 `verified`.
   - 12-13 Serie A Women: `Napoli` (male)–Ternana Femminile (W) 2:2;
     `Como 1907` (male)–Parma Calcio W 1:1 (női helyett férfi entitás).
   - 12-13 FA WSL: `Manchester United (női)–Brighton & Hove Albion (női)`
     11:00 1:1 és `Manchester United (női)–Brighton W` 12:00 1:1 (két női
     Brighton-entitás, duplikátum); `Crystal Palace (női)–Manchester United
     (női)` 19:00 2:1 a férfi PL-meccs (`Crystal Palace–Manchester United`
     2:1) duplikátuma a WSL-ben (tipplap-5636629 provenance mindkettőn);
     férfi `Coventry–Aston Villa (női)` 16:30 duplikátum (publish_gate nélkül,
     rejtett sor).
   - NB I: 12-03, 12-06, 12-14 — női `FTC` entitás a férfi Ferencváros helyett.
   - Women's World Cup Qualification (12-01, 12-02, 12-05): **28 férfi-csapatos
     sor** duplikálja a 28 női (W) sort, pl. `Slovenia–Netherlands` 1:4
     `verified_publish` mindkettő; ugyanez `Finland–Italy`, `Poland–Ireland` stb.
   - Aktív, hibás `identity.source_entity_ref` sorok: `tipplap` `ftc` → női
     `FTC`; `research` `livescore:409951` (női Como) → férfi `Como 1907`;
     `tipplap` `napoli` egy slug a férfi és női Napolira; `tipplap`
     `manchester-utd`/`crystal-palace` kontextus nélkül. A P1-8 context-fix
     ellenére a meglévő rossz refek és sorok élnek, és a jövőben újra
     félre-linkelhetnek.
2. **Duplikált csapat/verseny entitások miatti duplikátumok:**
   - `Colón` vs `Colón (Santa Fe)` + `Primera Nacional` vs
     `Argentine Nacional B`: 12-02 és 12-13 duplikátumok, a 12-14-i feedben
     kétszer jelenik meg (mindkettő `provisional_publish`).
   - `Talleres Remedios` vs `CA Talleres Remedios de Escalada` +
     `Primera B Metropolitana: Promotion Playoff` vs `Argentine Primera B`:
     12-05 duplikátum (az egyiknél nincs eredmény).
   - `Liga MX Femenil Apertura` vs `Liga MX Femenil` (XX ország) és két Pumas
     női entitás: 12-12 és 12-15 duplikátumok.
3. **Üzemeltetés:** a futó `footballd` bináris 2026-12-17 09:33-es, régebbi a
   statsinfo commitoknál; a legutóbbi kód nincs élőben (launchd telepítés külön
   döntés). 4 pending job normál jövőbeli slot (12-18 slot-02/03); failed job 0.

## 5. Következő döntési pont

> Az S1 szeletet a felhasználó jóváhagyta és aznap lefutott — a végrehajtás,
> bizonyítékok és rollback a 7. szakaszban. Az itt leírt sorrend a kiinduló
> javaslat (S2–S4 még nyitott).

Javasolt sorrend (a kiinduló állapot szerint):
1. **S1 — Heti duplikátumok és gender-hibák adatjavítása:** entitás-merge-ek
   (Sparta, Turan, Araz, U Craiova, Pumas női, Brighton női, Napoli női),
   verseny-merge (Liga MX Femenil), majd `dedupe pair` bizonyítékkal; a 12-14
   FTC sor átrendelése a férfi Ferencvárosra; `reverify` + `integrity`.
2. **S2 — Gyöker-ok:** `source_entity_ref` nem/kontextus ütközés javítása és a
   hibás aktív refek tisztítása auditáltan; regressziós tesztek
   (`ftc` NB I, `livescore:409951`, női Napoli, `napoli` slug).
3. **S3 — További duplikátum-cluster:** Colón/Talleres entitás- és
   verseny-merge + dedupe; women's WCQ 28 férfi sor rendezése/duplikátum
   zárása; a 12-01..12-18 maradék 6 same-day csoport átvizsgálása.
4. **S4 — Üzemeltetés:** a legfrissebb daemon újratelepítése (külön jóváhagyás),
   a 7 forráshiányos stale scheduled megfigyelése.

## 6. NEM ELLENŐRZÖTT

- A 7 eredmény nélküli 12-17-i meccs webes forrásellenőrzése (csak a tárolt
  research/livescore/tipplap állapotot néztem).
- A teljes 2026-11..12 időszak szisztematikus gender- és duplikátum-scanje
  (csak 12-01..12-18 és a hét volt lefedve).
- Az app UI tényleges megjelenítése; a duplikátumokat a publish_gate és a DB
  alapján igazoltam.
- Teljes workspace teszt/kapú (kód nem változott).

## 7. S1 — Heti javítás (2026-12-18, lefutott)

A felhasználó az S1 szeletet választotta: a 4 hétvégi duplikátumpár
(Teplice–Sparta 12-14, Turan–Araz 12-14, Pumas 12-12 + 12-15, U Craiova–
København 12-17), a 12-14 FTC sor és a Pumas/Liga MX Femenil
ország/szezon/verseny/team rendezése, majd `reverify` + `integrity`.
Csak adatjavítás történt, kód nem változott; a nem hozzánk tartozó
`rust/bins/footballctl/src/statsinfo_import.rs` (`M`) és a
`scripts/statsinfo-coverage.py` érintetlen.

### 7.1 Végrehajtás sorrendben (minden lépés dry-run → apply → utóellenőrzés)

- [x] **Pumas ország (XX→MX):** `corrections-2026-12-18-pumas-country.sql`
  (policy `pumas-ligamx-femenil-country-2026-12-18`): 3 audit sor
  (verseny `01a208e9-6c9f-76da-a452-4624f93d2191`; áldozat csapat + entitás
  `01a28812-2425-7796-8c4c-72c31285974c`). Utóellenőrzés:
  `Liga MX Femenil` ország MX, a túlélő Pumas csapat ország MX.
- [x] **5 team merge** (`identity merge-team --via-alias … --apply`, mind
  dry-run után; `ops.entity_merge_archive` 5 sor):
  - Sparta Prague `01a1fc04-b270-756f-9635-008e6c0beec8` → Sparta Praha
    `01a25022-5b09-7756-ac1f-9bfaef30813b` (27 meccs)
  - Turan Tovuz `01a1fa06-1ad4-7276-9da7-d4c0017749e2` → Turan
    `01a1fdc9-3706-763d-bac9-6fa9ab6a881d` (16 meccs)
  - Araz PFK `01a1fc04-9857-710a-bad3-c21248eccf12` → Araz Naxçıvan
    `01a25f6b-e6ef-7088-9c55-f0b56b4dd330` (15 meccs)
  - Universitatea Craiova `01a1fc04-d200-7267-a506-c5dfeacad963` → U Craiova
    `01a2502f-6018-7001-9206-247c7e026153` (30 meccs)
  - Pumas UNAM `01a28812-2425-7796-8c4c-72c31285974c` → Pumas de la
    Universidad Nacional Autonoma de Mexico
    `01a2554e-c76e-701c-84e2-886cfe762fff` (2 meccs)
- [x] **Liga MX Femenil szezon-adatok konszolidálása:**
  `corrections-2026-12-18-ligamx-femenil-season-data.sql` (policy
  `ligamx-femenil-season-data-2026-12-18`): a 2026/27 survivor szezon
  (`01a208e9-6ca0-744a-88ee-fe5bbcc57838`) `core.standing` 5→18,
  `fact.season_team_stats` 0→198; az áldozat szezon
  (`01a20c8f-d638-7239-bed8-b500a370173c`) 18→0, 198→0; 221 audit sor
  (23 standing + 198 stats).
- [x] **Liga MX Femenil verseny-merge** (`identity merge-competition
  --from 01a20c8f-d628-72dd-a0fc-a3dec54a67ca --into
  01a208e9-6c9f-76da-a452-4624f93d2191 --force --apply`): 138 meccs
  átmozgatva, 1 szezon-collision (2026/27, 148 meccs), 3 alias, 3 ref;
  áldozat entitás `merged_into_id` beállítva; survivor 2110 meccs, áldozat 0.
  Megjegyzés: az első próba `standing_season_id_fkey` hibával rollbackelt,
  ezért kellett előtte a szezon-adat konszolidáció (lásd S2).
- [x] **`dedupe fixtures --from 2026-12-12 --to 2026-12-15 --apply`:**
  4 csoport / 4 biztonságos pár, 0 kockázatos (`ops.dedupe_archive`):
  - Pumas 12-12: `01a268f5-d01c-7228-bc77-061400d12ef5` ←
    `01a28816-67f1-71ad-bca8-9ce23228644e`
  - Teplice–Sparta 12-14: `01a25109-c33e-73f2-9c3f-5fbbaa98cb79` ←
    `01a27340-c39f-71fa-978b-cd46d6ed6634` (survivor kickoff külön javítva)
  - Turan–Araz 12-14: `01a25f6e-81c0-733f-a2d6-51e3c956948a` ←
    `01a2733f-cbb6-71ab-a63a-cca442116461` (survivor kickoff külön javítva)
  - Pumas 12-15: `01a27866-e2d5-7489-a8d4-56970675ea3d` ←
    `01a28812-2da7-710d-ac59-5b89263818c3`
- [x] **Kézi `dedupe pair`-ek** (mind evidence + `--note`, `ops.dedupe_archive`):
  - U Craiova–København: `01a282b4-d52e-72a9-bb34-900bf8531e4a` ←
    `01a25142-4c1e-73d5-bcf1-199dfeebd02b` (0:3 finished survivor vs
    scheduled duplikátum)
  - FTC 12-14: `01a2733f-e534-770b-938d-f68d9201e84c` ←
    `01a2733f-770d-7486-9c58-c0ae45ea5b6c` (férfi Ferencváros–Puskas FC
    Academy 1:0 verified; a hibás női FTC–Puskás Akadémia sor törölve)
  - Salzburg–Sparta Praha 12-10 (S1 mellékhatás, a Sparta-merge után vált
    láthatóvá): `01a250fc-08d1-74d1-bd6f-ec6931343be9` ←
    `01a26e53-8cb1-77af-b4d5-954453b10f8a` (1:0, 95 vs 5 prov)
- [x] **Kickoff-javítás a két 12-14-i survivorön:**
  `corrections-2026-12-18-weekend-kickoff.sql` (policy
  `weekend-duplicate-kickoff-2026-12-18`, 2 audit sor `old_row`-ral):
  - Teplice–Sparta: `2026-12-14T12:00Z` `date_only` → `2026-12-14T18:00Z`
    `exact` (research `livescore:1800511` 75 megfigyelés 18:00 exact +
    statsinfo audit 18:00 + FK Teplice; a 12:00 a v1/manual-ui placeholder)
  - Turan–Araz: `2026-12-14T15:15Z` → `2026-12-14T13:00Z` `exact` (research
    `livescore:1852935` 75 megfigyelés 13:00 exact; 13:05/14:05 live,
    15:05 finished; openfoot 13:00); `resolve-conflict --field kickoff_at
    --winner 01a2789c-ad12-7065-998e-020b68d6ce51` auditáltan feloldva.
    A 12-17-i stale-repair manual-ui 15:15Z ellentmondott a live/finished
    idősornak.
- [x] **Végső ellenőrzés:**
  - `footballctl reverify --from 2026-12-10 --to 2026-12-18`:
    **1966 meccs kész, 0 hiba**; gate: `verified_publish` 989,
    `provisional_publish` 962, `withheld` 1 (Dreams FC 12-13,
    MATERIAL_SOURCE_CONFLICT — nem S1).
  - `footballctl integrity --from 2026-12-14 --to 2026-12-18`:
    **OK — de ADATHIÁNY**; hard hiba 0; stale scheduled 7;
    same_pair_same_instant 0; same_pair_same_day 0; withheld 2518;
    failed job 0; open breaker 0; pending review 0; orphan provenance 0;
    aktív ref összevont entitásra 0.
  - `footballctl integrity --from 2026-12-01 --to 2026-12-18`:
    **OK — de ADATHIÁNY**; hard hiba 0; same_pair_same_day 5 (csak
    review-jelzés, S3 lista); többi szám azonos.
  - `dedupe fixtures --from 2026-12-10 --to 2026-12-18` = 0 csoport;
    `--from 2026-12-14 --to 2026-12-18` = 0; `--from 2026-12-01 --to
    2026-12-18` = 0.
  - `dedupe same-day --date 2026-12-01 --to 2026-12-18`: 5 jelölt-csoport
    (erős 3, gyenge 2) — mind S3 (lásd 7.3).
  - Mind a 7 S1-survivor 1-1 sor; a hibás duplikátumok a `core.match`-ből
    eltűntek (7/7 archiválva).

### 7.2 S1 survivorök (utóellenőrzés)

| nap (UTC) | verseny | meccs | kickoff | eredmény | gate | prov |
|---|---|---|---|---|---|---|
| 12-10 | Europa League | Salzburg–Sparta Praha | 20:00 exact | 1:0 | verified_publish | 95 |
| 12-12 | Liga MX Femenil (MX) | Pumas UNAM–América | 01:00 exact | 2:2 | verified_publish | 175 |
| 12-14 | Premyer Liqa | Turan–Araz Naxçıvan | 13:00 exact | 0:0 | verified_publish | 90 |
| 12-14 | 1. Liga | Teplice–Sparta Praha | 18:00 exact | 3:1 | verified_publish | 83 |
| 12-14 | NB I | Ferencváros–Puskas FC Academy | 18:30 exact | 1:0 | verified_publish | 123 |
| 12-15 | Liga MX Femenil (MX) | América–Pumas UNAM | 01:00 exact | 4:0 | verified_publish | 145 |
| 12-17 | Conference League | U Craiova–København | 20:00 exact | 0:3 | provisional_publish | 150 |

Az U Craiova–København `provisional_publish` indoka a megszokott
`TRUST_LEVEL` warning (egy független közepes bizalom forrás), nem hiba.
A Pumas női csapat és a Liga MX Femenil országa MX; a 2026/27 szezon
`standing` 18, `season_team_stats` 198.

### 7.3 Audit és visszaállítási út

- SQL korrekciók (dry-run alapértelmezett, `-v apply=true` ír):
  - `scripts/archive/2026-12/corrections-2026-12-18-pumas-country.sql`
    ↔ `rollback-2026-12-18-pumas-country.sql`
    (policy `pumas-ligamx-femenil-country-2026-12-18`)
  - `scripts/archive/2026-12/corrections-2026-12-18-ligamx-femenil-season-data.sql`
    ↔ `rollback-2026-12-18-ligamx-femenil-season-data.sql`
    (policy `ligamx-femenil-season-data-2026-12-18`)
  - `scripts/archive/2026-12/corrections-2026-12-18-weekend-kickoff.sql`
    ↔ `rollback-2026-12-18-weekend-kickoff.sql`
    (policy `weekend-duplicate-kickoff-2026-12-18`)
  - `scripts/archive/2026-12/corrections-2026-12-18-stale-2026-12-17-postponed.sql`
    ↔ `rollback-2026-12-18-stale-2026-12-17-postponed.sql`
    (policy `stale-2026-12-17-postponed-2026-12-18`)
- Entity-merge (5 team + 1 competition): `ops.entity_merge_archive`
  payload (2026-12-18 09:16–09:19); visszabontás a payload alapján történik
  (a `pumas-country` és a `ligamx-femenil-season-data` rollback csak a
  merge-ek visszabontása UTÁN futtatható, mert a cél sorok az áldozat
  entitáson/szezonon vannak).
- Match-dedupe (7 db S1 archive sor 09:19–09:30):
  `ops.dedupe_archive` (`payload` kulcsai: match, gate, result, provenance,
  odds_snapshot, odds_quote, stats, match_insight, source_ref);
  visszaállítás a 2026-12-15-i `al-najma` rollback-minta szerint.
- Visszaállítás után kötelező: `reverify` az érintett napokra +
  `integrity`; a tranzakciós SQL-ek `old_row`-t rögzítenek az
  `ops.audit_event.detail`-ben.
- A `conflict_resolve` (Turan kickoff) auditált; az S1-hez nem tartozó
  napi automatikus archive-ok (07:34, 5 db) érintetlenek.

### 7.4 Nyitott follow-up (S2 / S3 / S4)

- **S2 — gyöker-ok / kód:** **kész (2026-12-18), lásd 8. szakasz.**
  - [x] `merge_competition` szezon-adat kezelés (collision → beolvadó
    `core.standing` / `fact.season_team_stats` / `fact.season_player_stats`
    eldobva, a survivor sora marad; archív payload megőrzi) — 8.1.
  - [x] `persist_report` a megszűnt blokkerek `fact.conflict` sorait
    `resolved_auto`-vá zárja; a dedupe áldozat nyitott konfliktusai szintén.
  - [x] `select_fixture_survivor` + `dedupe fixtures` survivor/kickoff
    reconcile (eredmény → pontos kickoff → footballdata → odds →
    provenance → korábbi `created_at`).
  - [x] shared-slug nem/kontextus keveredés gyökér-oka: `research` és
    `tipplap` adapter per-kontextus team-observation + `normalized`
    csoportosítás a versenyhez illő kontextusú payloadot választja;
    a hibás aktív refek (tipplap:ftc/napoli/manchester-utd/crystal-palace,
    research:livescore:409951) a kontextus-őrrel nem linkelnek
    félre — a meglévő hibás sorok javítása S3 (lásd 8.2).
- **S3 — további adat-cluster:** **fő tételek kész (2026-12-18), lásd
  9. szakasz**; a maradék ismert hibák (női ligák duplikált entitásai,
  NCAAW / U19 / Superettan / NIFL / Coupe de France vegyes sorok, 131
  történelmi WWC férfi sor) a 9.5 döntési ponton.
  - [x] 13 régi (2026-08-08..11-28) duplikátum-fixture csoport merge-elve
    (a S2 survivor-választással; 13 archive).
  - [x] Colón/Talleres/Camioneros entitás-merge + argentin verseny-merge
    (XX→AR országjavítás után) + 3 same-day dedupe (12-02, 12-05, 12-13).
  - [x] 8 régi `canceled` v1-import sor a Liga MX Femenil 2026/27 szezonban
    a valódi research sorokba merge-elve (8 archive).
  - [x] FA WSL 12-13: Brighton W → Brighton & Hove Albion (női) merge;
    8 WSL + 2 argentin fixture-csoport merge; 2 phantom WSL sor a férfi
    PL sorba zárva; a 12-13-i MU–Brighton 11:00 vs 12:00 research exact
    survivorrel.
  - [x] 29 WWC-selejtező férfi duplikátum-sor a női sorokba merge-elve;
    NB I 12-03/12-06 FTC sorok; Fleury–Le Havre (férfi); Serie A Women
    12-13 Como/Napoli férfi duplikátumok; 11-15 Como home relink SQL.
  - [x] 7 cross-competition v1 duplikátum (BL/EL-selejtező 08-04..08-27,
    FC Bacau–U Craiova 09-03) merge-elve (kemény integritás: 0).
  - [x] 7 lejárt, scheduled, eredmény nélküli 12-17-i meccs — **lezárva
    2026-12-18-án, lásd 7.5**.
- **S4 — üzemeltetés:** a futó `footballd` 2026-12-17 09:33-as bináris
  régebbi a legutóbbi statsinfo commitoknál; launchd újratelepítés külön
  döntés.
- **Nem ellenőrzött:** app UI megjelenés; kódtesztek (kód nem változott).

### 7.5 A 7 lejárt 12-17-i meccs lezárása (2026-12-18)

A `research` napi 2026-12-17 fájl `stale_no_result: 7` jelzése után a 7
meccset külső forrásokkal ellenőriztük; 2 valódi eredmény, 5 halasztás/mozgatás.

- [x] **2 Sultan Cup negyeddöntő eredménye** (`footballctl result-fill
  --apply`, observation + provenance + `core.match_result` + audit
  `manual_match_edit`, policy nélkül, note-ban források):
  - Al-Nahda–Sohar `01a283e0-5655-70d0-b54d-fb23bb567dc1`: **5–0**
    (HT 4–0; jadwallive, predixly, cornerprobet, sonicgoal, nb-bet,
    sporty, scanGoal, okscores, soccerbets), audit
    `01a28851-b8ab-71f0-a4bb-fc3f6414f7d0`.
  - Al-Seeb–Oman FC `01a283e0-56ca-76fa-bec9-baa72fe43009`: **2–0**
    (HT 2–0; jadwallive, wbookie, footzaro, footyferret, sonicgoal,
    cornerprobet), audit `01a28851-b909-712e-af5e-24a3f9758ef5`.
  - A `core.match_result` sorok `valid`, `decided_by=ft`; a `home_ht`/
    `away_ht` mezők üresek (a result-fill FT-t rögzít, HT-t nem).
- [x] **5 halasztott/mozgatott meccs státusz-javítása:**
  `corrections-2026-12-18-stale-2026-12-17-postponed.sql` (policy
  `stale-2026-12-17-postponed-2026-12-18`, dry-run 5 cél → apply
  `UPDATE 5` + 5 `match_status_fix` audit `old_row`-ral; `date_only`/exact
  kickoff érintetlen):
  - Al-Zulfi–Al Okhdood `01a26453-b789-7123-90f4-83059692d0e4`: postponed,
    új időpont 2026-12-22 15:15 UTC (saudimatches R16, oddspedia, exa,
    StatsHub).
  - Jeddah–Al Anwar `01a26453-b7c8-7469-bde3-b3a1f846ada2`: postponed, új
    időpont 2026-12-22 18:25 UTC (oddspedia Postponed + rescheduled,
    saudimatches R16).
  - Aigle Moungo–Dynamo de Douala `01a282b4-ef52-77b0-a15b-a6761e4c04d1`:
    2026-12-21 hétfőre mozgatva (camfoot 2026-12-15-i programcikk;
    oddspedia/forebet/sporticos/sportytrader postponed).
  - Panthere FC–APEJES FC `01a282b4-f1aa-72c6-98b3-e12b1d8a7b05`:
    2026-12-20 vasárnapra mozgatva (camfoot programcikk; oddspedia naptár
    2026-12-20 15:30).
  - Victoria United–Stade Renard `01a282b4-f478-75bf-b7f9-f7e1041b4f1f`:
    2026-12-20 vasárnapra mozgatva (camfoot programcikk; oddspedia naptár
    2026-12-20 15:30).
- [x] **Utóellenőrzés:**
  - `footballctl reverify --from 2026-12-17 --to 2026-12-17`:
    **72 meccs kész, 0 hiba**; gate: `verified_publish` 40,
    `provisional_publish` 32.
  - `footballctl integrity --from 2026-12-14 --to 2026-12-18`:
    **OK**; duplikált kickoff/fixture 0; feloldatlan cross-source
    duplikátum 0; **lejárt, scheduled, eredmény nélkül 0**; lezárt,
    eredmény nélkül 0; same-pair same-instant/day 0; árva provenance 0;
    aktív ref összevont entitásra 0; withheld 2518.
- Visszaállítási út: `rollback-2026-12-18-stale-2026-12-17-postponed.sql`
  (`match_status_fix_rollback`, `old_row`-ból `scheduled`); a 2 eredmény
  visszabontása a `manual_match_edit` audit + `match_result` sor kézi
  törlésével (még nincs külön rollback script).

## 8. S2 — Gyöker-ok és adattisztítás (2026-12-18)

A felhasználó jóváhagyásával az S2 szelet: kód- és adatjavítások a héten
talált hibák ismétlődésének megszüntetésére, auditált adattisztítással.
A nem hozzánk tartozó statsinfo-változások (időközben `1638592` commit)
érintetlenek.

### 8.1 Kódváltozások (gyökér-okok)

- [x] **`merge_competition` szezon-adat kezelés** —
  `rust/crates/storage/src/repositories/competition_merge.rs`,
  `rust/bins/footballctl/src/identity_commands.rs`:
  szezon-collisionnál a beolvadó szezon `core.standing`,
  `fact.season_team_stats`, `fact.season_player_stats` sorai eldobódnak
  (a survivor sora marad; nem cascade-törlés), a nem ütköző sorok a
  survivor szezonjába kerülnek; az archív payload megőrzi a beolvadó
  szezon adatait (`season_standing`, `season_team_stats`,
  `season_player_stats`), a report 6 új mezőt kap. Teszt:
  `competition_merge` `merge_moves_season_standing_and_stats_on_collision`
  (5 passed).
- [x] **`persist_report` konfliktus-lezárás** —
  `rust/crates/verification/src/persist.rs`: a megszűnt blokkererekhez
  tartozó nyitott `fact.conflict` sorok `resolved_auto`-vá zárnak
  (`resolution_reason` = „nincs aktív blokker (verification-1.4)").
  Teszt: `conflict_pipeline`
  `persist_report_resolves_conflicts_that_are_no_longer_blockers`
  (3 passed).
- [x] **Dedupe áldozat konfliktusai + fixture-survivor** —
  `rust/crates/storage/src/repositories/dedupe.rs`,
  `rust/bins/footballctl/src/dedupe_commands.rs`:
  - `merge_duplicate` 6d lépés: a törölt áldozat `match` subjectű nyitott
    `fact.conflict` sorai `resolved_auto`-vá zárnak. Teszt:
    `dedupe_merge` `merge_resolves_duplicate_conflicts` (12 passed).
  - `FixtureMatchRow.kickoff_precision` + `select_fixture_survivor`:
    prioritás eredmény → pontos kickoff (`date_only` placeholder csak
    végső esetben) → footballdata → odds → provenance-szám → korábbi
    `created_at`. Teszt: `dedupe_fixtures`
    `fixture_survivor_prefers_exact_kickoff_over_older_date_only_placeholder`
    (15 passed).
- [x] **Shared-slug nem/kontextus keveredés (fő gyökér-ok)** —
  `rust/crates/ingest/src/research.rs`, `tipplap.rs`, `normalized.rs`:
  - `research` `seen_teams` kulcsa `key|gender|age_group|branch`; eddig
    ugyanaz az ESPN/LiveScore-ID (pl. `espn:11337` Kolumbia) egy napi
    dokumentumban csak egyszer, az első kontextussal ment ki, ezért a
    férfi és női meccs közül az egyik a másik nemére linkelt (WWC
    selejtező 28 férfi sor, `espn:*` egyetemi csapatok).
  - `tipplap` `teams` gyűjtőjének kulcsa `(slug, gender/branch)`; eddig a
    napi táblában az elsőként látott liga neme ragadt a másikra
    (`napoli`, `crystal-palace`, `manchester-utd`, `ftc`, `como-1907`).
  - `normalized.rs` `grouped_from_observations`: az azonos slughoz tartozó
    összes team_identity payload megmarad, és a verseny kontextusához
    illőt választja ki (nem az elsőt).
  - Regressziós tesztek: `ingest/tests/normalized.rs`
    `grouping_picks_team_payload_matching_the_competition_context`;
    `ingest/tests/tipplap.rs`
    `same_slug_in_mens_and_womens_league_emits_both_contexts`;
    `ingest/tests/research.rs`
    `day_parse_emits_both_genders_for_shared_team_id`; `identity/tests/linker.rs`
    `tipplap_ftc_ref_is_context_scoped`,
    `research_livescore_409951_ref_is_context_scoped`,
    `tipplap_napoli_and_crystal_palace_refs_are_context_scoped`.
    A linker kontextus-őre (S318/S328) a férfi/női ref-ütközéstől véd;
    az új tesztek a konkrét éles slugokra rögzítik (ftc NB I, livescore
    409951, női Napoli, crystal-palace).

### 8.2 Adattisztítás (auditált)

- [x] **Árva `fact.conflict` sorok** —
  `scripts/archive/2026-12/corrections-2026-12-18-orphaned-conflicts.sql`
  (policy `orphaned-conflict-cleanup-2026-12-18`):
  - dry-run: 1198 cél sor, 1164 nem létező meccs (bontás:
    `match` 774, `status` 409, `result` 7, `penalties` 7, `kickoff_at` 1;
    1162 meccs `ops.dedupe_archive` áldozat) → apply `UPDATE 1198` +
    1198 `conflict_resolve_orphaned` audit (`old_row` másolattal).
  - utóellenőrzés: árva unresolved 0; idempotencia (ismételt dry-run):
    0 cél, `INSERT 0 0`.
  - `fact.conflict` állapot: `unresolved` 16640, `resolved_auto` 1199,
    `resolved_manual` 167; árva unresolved 0.
  - rollback: `scripts/archive/2026-12/rollback-2026-12-18-orphaned-conflicts.sql`
    (`old_row`-ból `unresolved` visszaállítás + audit).
- [x] **Salzburg survivor `match` konfliktusa** —
  a rebuildelt `footballctl`-lel `reverify --from 2026-12-10 --to
  2026-12-10` (85 meccs, 0 hiba; `verified_publish` 65,
  `provisional_publish` 20); a `fact.conflict`
  `01a28841-3ff6-70d1-8014-99cde8181dc0` `resolved_auto`
  (`nincs aktív blokker (verification-1.4)`).
- [x] **Shared-slug `source_entity_ref`-ek:** a hibás aktív refek
  (`tipplap:ftc`, `tipplap:napoli`, `tipplap:manchester-utd`,
  `tipplap:crystal-palace`, `research:livescore:409951`) nem külön
  ref-törléssel lettek kezelve: az adapter/csoportosítás javítás után a
  megfigyelés már a helyes kontextust hordozza, a linker kontextus-őre
  pedig a nem egyező nemű aktív refet kihagyja, és a név+kontextus/alias
  dönt. A **már létrejött** helytelen sorok (12-03 és 12-06 NB I női
  `FTC` a férfi NB I-ben, 12-12 női `Le Havre` (férfi), 12-13 Serie A
  Women `Como 1907`/`Napoli` (férfi), 12-13 FA WSL, WWC-selejtező 28
  férfi sor, NCAAW vegyes sorok) nagy része a 9. szakaszban javítva; a
  maradék ismert hibák a 9.5 döntési ponton.

### 8.3 Ellenőrzés (futtatott)

- [x] `cargo fmt --all --check`: OK.
- [x] `cargo clippy --workspace --all-targets -- -D warnings`: OK.
- [x] `cargo build -p footballd -p footballctl`: OK.
- [x] `cargo test --workspace -- --test-threads=1` (teszt-DB-n):
  exit 0, 147 teszt-bináris `ok`, 979 passed, 0 failed.
- [x] `footballctl integrity --from 2026-12-14 --to 2026-12-18`:
  verdict OK; duplikált kickoff/fixture 0; feloldatlan cross-source
  duplikátum 0; lejárt scheduled eredmény nélkül 0; lezárt eredmény
  nélkül 0; same-pair instant/day 0; árva provenance 0; aktív ref
  összevont entitásra 0; aktív match-ref meccs nélkül 0; függő review 0;
  withheld gate 2518; failed job 0; nyitott breaker 0.
- [x] `footballctl integrity --from 2026-12-01 --to 2026-12-18`:
  verdict OK; ugyanazok a számok (withheld gate 2518).

### 8.4 Visszaállítás

- Árva konfliktusok:
  `rollback-2026-12-18-orphaned-conflicts.sql`.
- Kód: a 8.1 szerinti fájlok visszaállítása (még commitolatlan
  munkakönyvtár-változások).
- Salzburg konfliktus: `reverify` nélkül a következő futás lezárná; kézi
  visszanyitás csak `fact.conflict` update-tel (nincs külön script).

## 9. S3 — További adat-cluster (2026-12-18)

A felhasználó jóváhagyásával folytatott S3 szelet: a 7.4-ben felsorolt
duplikátum-clusterek és a checkpoint 4. pontjában rögzített rossz nemű /
rossz entitású sorok rendezése auditált merge-ekkel és SQL-lel. Minden
merge az `ops.dedupe_archive` / `ops.entity_merge_archive` payloadjában
megőrzött (visszabontás a payload alapján), a két SQL-javítás
`old_row`-ral auditált és külön rollback scripttel rendelkezik.

### 9.1 Entity- és verseny-merge-ek

- [x] **4 team-merge** (`identity merge-team --via-alias … --apply`, mind
  dry-run után; `ops.entity_merge_archive` 6 sor, ebből 4 csapat):
  - `Colón (Santa Fe)` `01a1fc05-5d62-7100-99c2-2b3360ee2558` → `Colón`
    (AR) `01a1e9e6-e876-7381-8243-a69d93e74749` (3 meccs, 1 ref, 2 alias,
    9 szezon-stat, 80 játékos-spell).
  - `CA Talleres Remedios de Escalada` `01a1fa06-17c5-76e9-8264-79bd5ebed3b4`
    → `Talleres Remedios` `01a25b4d-86f7-712a-9761-fb4bcf90ce28` (19 meccs,
    1 ref, 1 alias, 1 tabella, 1 asset).
  - `Camioneros` `01a244e8-f4d1-779e-b57d-47f7a4d50002` → `CASD Camioneros`
    `01a1fa06-182e-729e-b4e3-9452ffb596bd` (2 meccs, 1 ref, 1 alias).
  - `Brighton W` `01a1fb4c-8f89-77f7-8173-3e6657de058b` → `Brighton & Hove
    Albion (női)` `01a2507b-92cd-737d-ade6-72d9350de6d5` (18 meccs, 3 ref,
    5 alias, 2 tabella, 22 szezon-stat, 397 játékos-spell, 3 asset; a merge
    6 lehetséges duplikált meccset jelzett, ezeket a 9.2 dedupe zárta).
- [x] **2 verseny-merge** (`identity merge-competition --force --apply`,
  dry-run után):
  - `Argentine Nacional B` `01a1fc04-8293-7062-9168-cd4a01f5355c` (XX) →
    `Primera Nacional` `01a1fa06-171a-7657-b300-a5232109d2a4` (AR):
    3 meccs átmozgatva, 1 szezon-collision (2026/27), 55 csapat-stat
    átmozgatva / 152 ütköző eldobva (a S2 szezon-adat kezelés élesben),
    1 alias, 1 ref; utána 0 duplikált meccscsoport.
  - `Argentine Primera B` `01a244e8-f3c2-7313-a054-7795cc814054` (XX) →
    `Primera B Metropolitana: Promotion Playoff`
    `01a1fa06-1791-750c-873d-56fb410741af` (AR): 2 meccs, 1 szezon-collision.
  - Előtte országjavítás: `corrections-2026-12-18-arg-lower-league-competition-country.sql`
    (policy `arg-lower-league-competition-country-2026-12-18`): dry-run 2 cél
    → apply `UPDATE 2` + 2 `competition_country_correction` audit;
    rollback `rollback-2026-12-18-arg-lower-league-competition-country.sql`.

### 9.2 Dedupe merge-ek (78 archive a mai S3-ban: 13 + 3 + 8 + 1 + 10 + 2 + 29 + 2 + 1 + 2 + 7 = 78)

- [x] **13 régi (2026-08-08..11-28) duplikátum-fixture csoport** —
  `dedupe fixtures --from 2026-08-01 --to 2026-12-01 --apply`: 13 biztonságos
  pár, 0 kockázatos (`ops.dedupe_archive`, 10:17:43–10:17:45). A survivor
  mind a 13-ban exact kickoffú, azonos eredményű sor; 11 research survivor
  (v1 `date_only` 12:00 áldozat), 2 Liga I survivor a v1-import sor
  (`01a260b1-557c-7554-a61b-2ef7cf2d4078` Otelul–U Craiova 15:30, 1:1;
  `01a260b1-729b-76d9-a442-694ff7d9dd59` U Craiova–FCV Farul 18:00, 2:0) —
  mindkettő exact kickoffot és a research provenance-t is megtartotta.
- [x] **3 Colón/Talleres same-day pár** (`dedupe fixtures --from 2026-12-01
  --to 2026-12-18 --apply`, 10:22:36): 12-02 Colón–Tristán Suárez
  (`01a23aa7-8592…` survivor, 1:0, exact), 12-05 Talleres Remedios–CASD
  Camioneros (`01a27eaa-9273…` research survivor, 1:1), 12-13 Colón–
  Deportivo Madryn (`01a27341-0ca9…` survivor, 1:1).
- [x] **8 régi canceled v1-import placeholder** (Liga MX Femenil 2026/27,
  mind `date_only` 12:00, gate nélkül) — a valódi research sorokba
  `dedupe pair --note`-tal zárva (8 `ops.dedupe_archive`): 08-08 Querétaro–
  Santos Laguna (1:2), 08-18 Toluca–Atlas (1:1), 08-30 Puebla–Necaxa (4:1),
  09-13 Puebla–Querétaro (2:6), 09-26 Querétaro–Atlas (0:1), 09-29 Necaxa–
  Toluca (0:4), 10-02 Santos Laguna–Puebla (1:0), 10-20 Toluca–Santos
  Laguna (0:0). A duplikátumok nyitott `status` konfliktusai a S2 6d
  lépéssel `resolved_auto`-vá zárultak.
- [x] **FA WSL 12-13 és a Brighton-merge utáni csoportok**:
  - dátumon átnyúló Brighton–Liverpool WSL: research 11-14 17:15 exact
    finished 0:3 (`01a1fb4c-8f8d…` survivor) vs v1 11-15 12:00 date_only
    scheduled placeholder (`01a2507c-ab0b…` áldozat) — `dedupe pair --note`.
  - `dedupe fixtures --from 2026-08-01 --to 2026-12-18 --apply`: 10
    biztonságos pár (2 argentin Primera B Talleres csoport 08-01/08-15 +
    8 FA WSL Brighton csoport 09-13..12-13), 0 kockázatos; a 12-13-i
    MU–Brighton 11:00 (v1/tipplap) vs 12:00 (research exact) pár survivor a
    research sor (`01a26e1c-03d2…`, 80 vs 25 provenance, 1:1).
  - 2 phantom WSL sor a férfi PL sorba zárva `dedupe pair`-tal: Crystal
    Palace (női)–Manchester United (női) 19:00 (`01a26e1a-59a0…`) →
    Crystal Palace–Manchester United PL (`01a1e9e7-7256…`, 2:1); Brighton &
    Hove Albion (női)–Everton (női) 14:00 (`01a26e1a-56d4…`) → Brighton–
    Everton PL (`01a1e9e7-7257…`, 2:1). Mindkettő ugyanazt a tipplap
    eseményt (5636629 / 5636105) hordozta, mint a férfi PL sor.
- [x] **29 WWC-selejtező férfi duplikátum-sor** (2026-11-28..12-05,
  CONCACAF 7, Inter-Confederation 6, UEFA Playoff 16) a női sorokba
  `dedupe pair`-tal zárva (azonos kickoff + eredmény + normalizált
  csapatpár; a férfi sorok mind `verified_publish`-ek voltak). A női
  survivorök a 01a1fc05-/01a2304d-/01a2305b-/01a236ef-/01a2410a-/01a244e7-
  prefixű sorok; utána a WWC-selejtezőkben (2026) 0 férfi sor maradt.
- [x] **NB I 12-03 / 12-06 FTC sorok** a férfi Ferencváros-meccsekbe zárva
  `dedupe pair`-tal: `01a23a9a-e74f…` (tipplap-5330071, FTC female–
  Kispest-Honvéd) → `01a1f82f-dba6…` (Ferencváros–Honvéd 1:0);
  `01a24b44-7bb9…` (tipplap-5615637, Kispest-Honvéd–FTC female) →
  `01a1f82f-dba7-74fb-bdcf-72026a478d4a` (Honvéd–Ferencváros 0:3).
- [x] **Première Ligue (női) 12-12 Fleury 91–Le Havre**: a férfi `Le Havre`
  entitású duplikátum (`01a27379-1c75…`, research espn:401885640) →
  a helyes női sor (`01a268f4-5da1…`, Fleury 91 (női)–Le Havre (női) 6:2).
- [x] **Serie A Women 12-13**:
  - Como 1907 (férfi)–Parma Calcio W (`01a26e76-fc9c…`, research
    livescore:1849668) → Como Women–Parma Calcio W (`01a26e1c-9884…`, 1:1).
  - Napoli (férfi)–Ternana Femminile (W) (`01a26f48-6083…`, tipplap-5636154
    + manual-ui) → Napoli Women–Ternana Femminile (W) (`01a26e1c-98e4…`, 2:2).
- [x] **Serie A Women 11-15 Como 1907 (férfi) hazai entitás relink** —
  `corrections-2026-12-18-serie-a-women-como-relink.sql` (policy
  `serie-a-women-como-relink-2026-12-18`): dry-run 1 cél → apply
  `UPDATE 1` + 1 `match_team_relink` audit (`01a20cdf-d1dc…`, home
  `01a1fa06-03b0…` Como 1907 → `01a1fc04-b095…` Calcio Como 1907 (W));
  rollback `rollback-2026-12-18-serie-a-women-como-relink.sql`.
- [x] **7 cross-competition v1 duplikátum** (a kemény integritás javára,
  `dedupe pair --note`): BL-selejtező 08-04 Sparta Praha–Lyon,
  08-11 Lyon–Sparta Praha; EL-selejtező 08-06 KuPS–U Craiova, 08-13
  U Craiova–KuPS, 08-20 U Craiova–Ararat Armenia, 08-27 Ararat Armenia–
  U Craiova; FC Bacau–U Craiova 09-03 (Cupa României vs Cup Grp. D).
  Mind survivor a research exact sor, áldozat a v1 12:00-as sor.

### 9.3 Ellenőrzés (futtatott)

- [x] `footballctl reverify --from 2026-08-01 --to 2026-12-01`:
  **45 799 meccs kész, 0 hiba**; gate `provisional_publish` 25 784,
  `verified_publish` 19 201, `withheld` 412.
- [x] `footballctl reverify --from 2026-08-01 --to 2026-12-18` (a 9.2
  utáni állapot, a 7 cross-competition merge előtt): **50 136 meccs kész,
  0 hiba**; gate `provisional_publish` 27 920, `verified_publish` 21 383,
  `withheld` 413.
- [x] `footballctl reverify --from 2026-08-01 --to 2026-09-05` (a 7
  cross-competition merge utáni újraellenőrzés): **14 393 meccs kész,
  0 hiba**; `provisional_publish` 8 018, `verified_publish` 6 130,
  `withheld` 14.
- [x] `footballctl integrity --from 2026-08-01 --to 2026-12-18`:
  **verdict OK**; duplikált kickoff 0; duplikált fixture 0; feloldatlan
  cross-source duplikátum 0; lejárt scheduled eredmény nélkül 0; lezárt
  eredmény nélkül 0; árva provenance 0; aktív ref összevont entitásra 0;
  aktív match-ref meccs nélkül 0; függő review 0; withheld gate 2518;
  failed job 0; nyitott breaker 0. **Review-jelzés (nem hard hiba):**
  azonos csapatpár azonos pillanatban 1 (FC Bihor Oradea–CSM Resita,
  2026-10-22 15:00, Liga II duplikált csapat-entitás), azonos csapatpár
  azonos napon 632 (történelmi, 2026-08..11-30 közötti női/alsóbb ligás
  duplikált entitások és v1/research névváltozatok — lásd 9.5).
- [x] `footballctl integrity --from 2026-12-01 --to 2026-12-18` és
  `--from 2026-12-14 --to 2026-12-18`: **verdict OK**, minden duplikátum-
  mutató 0 (cross-source 0, same-pair instant/day 0, kickoff/fixture 0).
- [x] `footballctl dedupe fixtures --from 2026-08-01 --to 2026-12-18`:
  **0 csoport**; `dedupe same-day --date 2026-12-01 --to 2026-12-18`:
  **0 jelölt**.
- [x] `ops.dedupe_archive` 2026-12-18 10:00 után: **78** sor (a 9.2-ben
  részletezve); `ops.entity_merge_archive`: **6** sor (4 team + 2
  competition); `fact.conflict`: `resolved_auto` 2792, `unresolved`
  15048, `resolved_manual` 167, árva unresolved 0.
- [x] Aktív `source_entity_ref` egy sem mutat összevont entitásra
  (integrity 0); a `core.match`-ekből a 78 áldozat eltűnt, az archív
  payloadok megőrzik a teljes sort (match, gate, result, provenance, odds,
  stats, source_ref).

### 9.4 Visszaállítás

- Dedupe: `ops.dedupe_archive.payload` szerint (2026-12-15-i `al-najma`
  rollback-minta); entity/competition merge: `ops.entity_merge_archive.payload`
  (a survivor/áldozat sorok és a hozzájuk tartozó gyermek-sorok).
- SQL: `rollback-2026-12-18-arg-lower-league-competition-country.sql`,
  `rollback-2026-12-18-serie-a-women-como-relink.sql`; a 8 canceled v1
  placeholder és a 29 WWC férfi sor `dedupe pair`-jal került archívumba,
  visszaállításuk a `dedupe_archive` payloadból történik.
- Visszaállítás után kötelező: `reverify` az érintett napokra + `integrity`.

### 9.5 Nyitott döntési pont (S3 után)

A következő, nagyobb adat-clusterekhez külön döntés/terv kell (a mai
szeletben nem lett javítva, csak láthatóvá vált):

1. **Női ligák duplikált entitás-párjai** (a 632 same-day review-jelzés
   és az augusztus–novemberi ismétlődő fixture-ök fő forrása): pl.
   `Inter (W)` vs `Internazionale (női)`, `Como Women` vs `Calcio Como 1907
   (W)` (a Serie A Women 11-15-i meccs is két külön női Como-entitás),
   `Milan (női)` vs `AC Milan W`, `Napoli Women` vs `S.S.D. Napoli
   Femminile (W)`, stb. Ezek a v1/research különböző névkonvencióiból
   fakadnak; a fix entitás-merge + competition-merge + dedupe sorozat,
   league-enkénti tervvel (a 12-13-as csapat már a már-már jó irány:
   Brighton W → Brighton & Hove Albion (női)).
2. **NCAAW Soccer 21 vegyes nemű látható sor** (2026-11-01 után): a
   főiskolai csapatoknak nincs külön női entitásuk (pl. `Southern Illinois`,
   `Purdue`, `Florida State`), a női ligában a férfi entitásra linkelnek.
3. **Kisebb vegyes/placeholder sorok:** `Qualification Round 1 League B`
   2 sor (a nőknél hiányzó `Luxembourg U19` női entitás és a `W` nélküli
   csapatnév miatt a férfi U19-re linkelt); `Superettan` Sandvikens IF
   (387 meccses, férfi ligákban is használt `female` entitás);
   `NIFL Championship` H&W Welders (5 meccses `female` entitás férfi
   ligában); `Coupe de France` `TBD Home` (női placeholder entitás férfi
   meccsben, 0:2); valamint a 2026 előtti 131 történelmi WWC CONCACAF
   férfi sor (1991–2022, `verified_publish`).
4. **Ugyanaz a csapatpár ugyanabban a pillanatban (1)**: FC Bihor
   Oradea–CSM Resita 2026-10-22 15:00 (Liga II) duplikált csapat-entitás;
   a 632 same-day csoport nagy része valószínűleg ugyanebből az
   entitás-duplikációs mintából ered.
5. **S4 — üzemeltetés (változatlan):** a futó `footballd` 2026-12-17
   09:33-as bináris; a mai kódváltozások (S2 adapter/csoportosítás/linker,
   dedupe survivor, persist_report, competition_merge) csak rebuild +
   telepítés után élnek élesben — a launchd újratelepítés külön döntés.

## 10. S3 folytatás — történelmi (2026-08–11) névvariáns-duplikátumok (2026-12-18)

A 9.3-ban látott 632 azonos-napos csapatpár-jelzés (2026-08-01..11-30)
valójában egy sokkal nagyobb, történelmi duplikátum-állomány volt: a
2026-12-07..10-i v1-import backfill és a 2026-11-24..25-i research sorok
ugyanazokat a meccseket két külön csapat-entitással (v1 vs research
névváltozatok) kétszer hozták létre. A `dedupe variants` dry-run 1014
csoportot talált; ezeket fokozatosan, ellenőrzött survivor-választással
zártam le.

### 10.1 Végrehajtás

- [x] `dedupe variants --date 2026-08-01 --to 2026-11-30 --apply`:
  945 csoport → **858 merge**, 89 kihagyva (szigorú név-ellenőrzés;
  ebből 1 valódi téves találat: NCAAW Missouri–Kentucky vs Western
  Kentucky–Southeast Missouri State, külön meccsek). A bulk survivor a
  research exact sor (923/944 exact, ebből csak 1 esett UTC 00:00-ra;
  21 pár mindkét oldala `date_only` maradt).
- [x] A 88 szigorúan kihagyott, de egyértelműen azonos párt (v1 `date_only`
  vs research exact, azonos verseny/nap/csapatpár/eredmény) `dedupe pair
  --note`-tal mergeltem (a fenti NCAAW kivételével).
- [x] A maradék 247 same-day csoport egyenkénti átvizsgálása:
  - 7 téves találat **nem** lett mergelve (review-jelzésként maradt):
    Torneo Federal A Gimnasia Concepción–Independiente Chivilcoy vs Liga
    Profesional Independiente–Gimnasia Mendoza (08-30); NCAAW Utah
    Tech–Colorado State vs Colorado–Utah State (09-06); League Cup
    Chiangmai FC–Nakhon Mae Sot United vs Thai League 2 Nakhon
    Ratchasima FC–Chiangmai United (09-12); NCAAW Western Kentucky–SE
    Missouri State vs Missouri–Kentucky (09-18); Tweede Divisie Rkav
    Volendam–Jong Almere City vs Eerste Divisie Almere City–FC Volendam
    (10-03); National League Wellington Olympic–Auckland United FC vs
    A-League Auckland FC–Wellington Phoenix (11-07); First Professional
    League Botev Vratsa–CSKA 1948 Sofia vs Botev Plovdiv–CSKA Sofia
    (11-22).
  - **240 pár** `dedupe pair --note`-tal mergelve: cross-competition
    névduplikátumok (Champions League / Champions League Qualification,
    Europa League / Europa League Qualification, CONCACAF Central American
    Cup vs `Grp. A–D`, Scottish Cup / Scottish Cup Qualifying, `Cup` /
    Croatian Cup - Preliminary Round, Cupa României / `Cup Grp. A–D`,
    Copa del Rey / Preliminary Round, A-Liga / Kvindeliga), valamint lazább
    névvariánsok (pl. Slavia Praha/Prague, Dobrudzha 1919/Dobrudzha
    Dobrich, Hammarby Talang/Hammarby TFF, Independiente Yumbo/Independiente
    Valle del Cauca, Northern Super League FC/W nevek, USL Super League
    stb.).
  - Külön kezelt esetek: a 4 CONCACAF `Alianza FC` vs `Alianza Lima` párt
    a helyes `Alianza FC`-s (research) sor survivorjével mergeltem (a v1
    sor hibásan `Alianza Lima`-t írt); a Gulf Cup of Nations
    `Saudi Arabia–UAE 2:0` (date_only, tükrözött) vs Arabian Gulf Cup
    `UAE–Saudi Arabia 0:2` (exact) párnál a tükrözött v1 sor lett áldozat.
- [x] A bulk `variants` apply 4 eltérő eredményű párt is összevont (a
  survivor mind a 4-ben exact research eredmény; az áldozat `date_only`
  placeholder volt, a payloadban megőrizve): 3. Division NTNUI–Byåsen
  (0:3 research vs 0:0 canceled v1), K3 League Chuncheon–Yeoju (2:1 vs
  1:1 v1 date_only), Liga II Gloria Bistrița–Râmnicu Vâlcea (0:3 vs 1:0
  v1 date_only), NCAAW Missouri–Kentucky (1:2 exact vs 4:1 date_only
  research). Utólagos eredmény-ellenőrzésnél ezeket érdemes elsőként
  nézni.

### 10.2 Ellenőrzés (futtatott)

- [x] `ops.dedupe_archive` 2026-12-18 10:00 után: **1338** sor = 78 (a 9.2
  S2/S3-szakasz) + 932 (`dedupe variants --apply`) + 88 (szigorúan kihagyott,
  kézi pár) + 240 (maradék same-day pár).
- [x] `footballctl dedupe same-day --date 2026-08-01 --to 2026-11-30`:
  **7 csoport** (2 erős, 5 gyenge) — kizárólag a 10.1-ben felsorolt téves
  találatok; 12-01..18: **0**.
- [x] `footballctl reverify --from 2026-08-01 --to 2026-12-18`:
  **48 873 meccs kész, 0 hiba**; gate `provisional_publish` 27 641,
  `verified_publish` 20 637, `withheld` 410.
- [x] `footballctl integrity --from 2026-08-01 --to 2026-12-18`:
  **verdict OK**; duplikált kickoff 0; duplikált fixture 0; feloldatlan
  cross-source duplikátum 0; lejárt scheduled eredmény nélkül 0; lezárt
  eredmény nélkül 0; azonos csapatpár azonos pillanatban **0**; azonos
  csapatpár azonos napon **7** (a fenti téves találatok review-jelzése);
  árva provenance 0; aktív ref összevont entitásra 0; aktív match-ref
  meccs nélkül 0; függő review 0; withheld gate 2515; failed job 0;
  nyitott breaker 0.
- [x] `footballctl integrity --from 2026-12-01 --to 2026-12-18`: **OK**,
  minden duplikátum-mutató 0.

### 10.3 Visszaállítás

- Minden 10.1-es merge `ops.dedupe_archive.payload`-ban megőrzött (a
  payload a teljes áldozat sort tartalmazza: match, gate, result,
  provenance, odds, stats, source_ref); a visszaállítás a 2026-12-15-i
  `al-najma` rollback-minta szerint történik.
- Visszaállítás után kötelező: `reverify` a 2026-08-01..11-30 tartományra
  + `integrity`.

### 10.4 Maradék (a 9.5-ből frissítve)

- A 632 same-day jelzés és az 1 same-instant duplikátum ezzel lezárult
  (7 review-jelzés maradt, mind téves találat).
- **Még nyitott:** a női ligák külön böngészős duplikátumai, amelyeket a
  same-day detektor név-eltérés miatt nem jelez (pl. Serie A Women
  `Como Women` vs `Calcio Como 1907 (W)`, `Milan (női)` vs `AC Milan W`,
  `Inter (W)` vs `Internazionale (női)`), az NCAAW Soccer 21 vegyes nemű
  sora, a Qualification Round 1 League B 2 sora (hiányzó női Luxembourg
  U19 entitás), Superettan Sandvikens IF, NIFL Championship H&W Welders,
  Coupe de France `TBD Home` placeholder, valamint a 131 történelmi WWC
  CONCACAF férfi sor. Ezekhez entitás-létrehozás/merge-döntés kell.
- **S4:** a futó `footballd` továbbra is a 2026-12-17 09:33-as bináris;
  a mai kódváltozások élesbe léptetése launchd-döntés.

## 11. S3 folytatás — kisebb nemi/entitás-javítások (2026-12-18)

### 11.1 NCAAW Soccer (104 meccs, 6 főiskola)

- [x] `corrections-2026-12-18-ncaaw-gender-relink.sql` (policy
  `ncaaw-soccer-gender-relink-2026-12-18`):
  - Bryant / Florida State / Purdue férfi entitású NCAAW-meccsei a meglévő
    női entitásra (`01a1fa1e-1878…`, `01a27ea3-2f0e…`, `01a27ea3-3c61…`).
  - 3 hiányzó női entitás létrehozva: Southern Illinois
    `01a28880-0001-7000-8000-000000000001`, UCF
    `01a28880-0002-7000-8000-000000000002`, Virginia
    `01a28880-0003-7000-8000-000000000003` (US, female/senior/women).
  - dry-run 104 cél → apply `UPDATE 104` + 104 `match_team_relink` audit
    (`old_row`), 3 `team_entity_create` audit; post-check: NCAAW férfi
    entitású sor 0.
  - rollback: `rollback-2026-12-18-ncaaw-gender-relink.sql`.

### 11.2 Luxembourg U19 (női), H&W Welders, Sandvikens IF

- [x] `corrections-2026-12-18-small-gender-fixes.sql` (policy
  `small-gender-fixes-2026-12-18`):
  - 2026-11-29 Qualification Round 1 League B `Luxembourg U19` (férfi) →
    `Luxembourg U19 (női)` `01a26994-56e6-735e-ac28-27d27209012f` relink
    (1 meccs, `match_team_relink`).
  - 2026-12-02 `Hungary Women U19–Luxembourg U19 (férfi)` duplikátum
    (`01a27ea6-a94e…`) `dedupe pair`-jal a női
    `Hungary U19 (női)–Luxembourg U19 (női)` sorba (`01a23573-c6f1…`,
    5:0) zárva.
  - `H&W Welders` `01a207b9-0cce…` gender/branch javítás `female/women` →
    `male/senior` (férfi NIFL Championship / League Cup csapat;
    `team_gender_correction` audit `old_row`-ral).
  - `Sandvikens IF` szétválasztás: új férfi entitás
    `01a28880-0005-7000-8000-000000000005` (SE, male/senior/senior);
    a férfi kontextusú aliasok (`Sandvikens IF` male), a 371 nem-Elitettan
    meccs (Ettan 2012–2023, Superettan, Svenska Cupen, 1 barátságos), a
    Superettan 2026/27 tabella-sor és 11 Superettan szezon-statisztika sor
    átmozgatva; a régi entitás a 14 női Elitettan meccsel marad.
    Audit: `team_entity_create`, 371 `match_team_relink` (`old_row`),
    `team_entity_split`.
  - rollback: `rollback-2026-12-18-small-gender-fixes.sql`.

### 11.3 Ellenőrzés (futtatott)

- [x] `footballctl reverify --from 2026-08-01 --to 2026-12-18`:
  **48 872 meccs kész, 0 hiba**; `provisional_publish` 27 627,
  `verified_publish` 20 650, `withheld` 410.
- [x] `footballctl integrity --from 2026-08-01 --to 2026-12-18`:
  **verdict OK**; duplikált kickoff 0; duplikált fixture 0; feloldatlan
  cross-source duplikátum 0; lejárt scheduled 0; lezárt eredmény nélkül 0;
  azonos csapatpár azonos pillanatban **0**; azonos csapatpár azonos
  napon **8** (mind téves találat review-jelzés: a 10.1-es 7 + NCAAW
  Florida–Florida State vs Florida International–North Florida 08-23);
  árva provenance 0; aktív ref összevont entitásra 0; aktív match-ref
  meccs nélkül 0; függő review 0; withheld gate 2515; failed job 0;
  nyitott breaker 0.
- [x] `footballctl integrity --from 2026-12-01 --to 2026-12-18`:
  **verdict OK**, same-pair instant/day 0, cross-source 0, kickoff/fixture 0.
- [x] `ops.dedupe_archive` 2026-12-18 10:00 után: **1339** sor (1338 + a
  12-02-i Luxembourg duplikátum); NCAAW férfi entitású sor **0**.

### 11.4 Maradék ismert hibák (frissített döntési pont)

- **Látható vegyes nemű sorok (2026-08–11): 8 db** — English FA Cup
  Qualifying 08-07 `Lye Town W–Stone Old Alleynians`; New South Wales NPL
  4 sor (`Western Sydney W. II` női entitás férfi csapatok ellen);
  Club Friendly 08-13 `Athletic Club Boise–Sporting San José`; Svenska
  Cupen 08-27 `Husqvarna FF (W)–GAIS`; Coupe de France 11-28 `TBD Home–
  Stade de Reims` (placeholder); ezekhez entitás-orientációs döntés kell.
- **Női ligák duplikált entitás-párjai** (a same-day detektor által nem
  jelzett, pl. Serie A Women `Como Women`/`Calcio Como 1907 (W)`,
  `Milan (női)`/`AC Milan W`, `Inter (W)`/`Internazionale (női)`) —
  entitás-merge + fixture-dedupe sorozat kell league-enként.
- **131 történelmi (1991–2022) WWC CONCACAF férfi sor** (verified_publish).
- **S4:** a futó `footballd` továbbra is a 2026-12-17 09:33-as bináris; a
  mai kódváltozások élesbe léptetése launchd-döntés.

## 12. S4 / 1–2. pont — Női ligák duplikált entitás-párjai + maradék vegyes sorok (2026-12-18)

### 12.1 Női ligák duplikált entitás-párjai (47 klaszter + WE League + fordítási változatok)

A 2026-07-01..12-31 női meccseken (9179 sor) végzett azonos-verseny +
azonos-nap + azonos-eredmény + névhasonlóság elemzés 47 női
entitás-klasztert talált (95 entitás), köztük a korábban jelzett
Serie A Women (`AC Milan W` / `Milan (női)`, `Inter (W)` /
`Internazionale (női)`), Damallsvenskan, Toppserien, A-League Women,
Northern/USL Super League, WE League és kupák duplikátumait.

- [x] **64 team-merge** (`identity merge-team --via-alias --apply`) +
  1 verseny-merge (`Women's Allsvenskan` 7 meccs → `Damallsvenskan`;
  kompetició-merge, `--force`, season-collision, standing 5/eldobva 9,
  csapat-stat 55/eldobva 99). A survivor mindenhol a több meccses / régebbi
  kanonikus entitás (pl. `Milan (női)` 168, `Häcken (női)` 157,
  `Rosengård (női)` 384, `Lyn (női)` 201, `Urawa Reds (női)` 26,
  `JEF United (női)` 22); a győztesek neve reviewed aliasként került a
  survivorre.
- [x] **Külön kezelt esetek:**
  - `BK Häcken B (W)` (14 Elitettan-meccs) **nem** lett a felnőtt
    `Häcken (női)`-be olvasztva (B csapat); a két Elitettan-duplikátum
    (`Alingsås–Häcken`, `Gamla Upsala–Häcken`) a B csapat sorába lett
    zárva (`dedupe pair`, 2 db).
  - `FC Kansas City` / `Kansas City Current`: a két entitás történelmi
    okból külön maradt; a 2026-11-07-i NWSL duplikátumot (1:0 research
    exact survivor, 0:0 v1 date_only áldozat) `dedupe pair` zárta.
  - `Freiburg` / `Wolfsburg` (férfi entitások a Frauen-Bundesliga
    2026-12-13-i során): entitás-merge nélkül, a férfi sor `dedupe pair`-jal
    a női `Freiburg (W)–Wolfsburg W` (0:2) sorba zárva.
  - `Austria Wien W` és `HB Køge` országjavítás XX→AT / XX→DK
    (`corrections-2026-12-18-women-entity-country-fix.sql`, policy
    `women-entity-country-fix-2026-12-18`, dry-run 2 → apply 2 +
    `team_country_correction`), utána a 2 merge sikeres.
  - 6 svéd fordítási változat (`Piteaa W`→`Piteå (női)`, `Djurgaarden W`→
    `Djurgården (női)`, `Malmoe FF W`→`Malmö FF (női)`,
    `IFK Norrkoeping W`→`Norrköping (női)`, `IFK Goeteborg W`→
    `IFK Göteborg (W)`, `Umeaa IK W`→`Umeå IK (W)`) és `Lyn Fotball (W)`→
    `Lyn (női)` külön merge (a heurisztika `oe/aa` eltérés miatt nem
    fogta).
  - WE League 2026: 10 további duplikált/historical név (`JEF United N`,
    `JEF W`, `JEF Ladies (W)`, `Saitama (W)`, `Vegalta Sendai W`→
    `Mynavi Sendai`, `Mynavi Sendai N`, `C-Osaka (W)`, `NTV Beleza W`,
    `Urawa Ladies (W)`, `AC Nagano Parceiro W`, `Albirex Niigata W`)
    merge; a `Vegalta Sendai W` a Mynavi Sendai régi neve.
- [x] **Duplikátum-meccsek:** 33 dátumon átnyúló női duplikátum
  (`dedupe pair`, research exact survivor / v1 `date_only` áldozat),
  majd `dedupe fixtures --from 2026-07-01 --to 2026-12-31 --apply`:
  153 + 22 + 2 = **177 biztonságos pár** mergelve (mind azonos verseny +
  csapatpár + UTC-nap + egyező eredmény); a végén 0 fixture-csoport,
  0 kockázatos. 12-02-i Luxembourg duplikátum és a fenti külön esetek
  külön `dedupe pair`-ok.
- [x] **Maradék 1 jelölt (nem mergelve, review):** Serie A Women
  2026-11-07 `Calcio Como 1907 (W)–Roma (női) 0:4` vs `Como Women–Roma
  (női) 0:4`. A két Como-entitás a forrásban külön csapatként szerepel
  (2026-11-15-én egymás ellen is játszottak), ezért ezt a párt nem
  olvasztottam össze; emberi review-t igényel.

### 12.2 Maradék vegyes nemű sorok + TBD placeholder

- [x] `corrections-2026-12-18-remaining-mixed-fixes.sql` (policy
  `remaining-mixed-fixes-2026-12-18`):
  - `Western Sydney W. II`: férfi NSW NPL / State Leagues csapat
    (153/154 meccse férfi ellenfél ellen) `female/women` → `male/senior`
    (csapat + alias kontextusa); `team_gender_correction`.
  - 2026-07-25 `NWS Spirit (női)–Western Sydney W. II`: hazai csapat
    a férfi `NWS Spirit` → `match_team_relink`.
  - 2026-08-27 Svenska Cupen `Husqvarna FF (W)–GAIS`: hazai csapat a
    férfi `Husqvarna` → `match_team_relink`.
  - `Lye Town`: új férfi entitás `01a28880-0006-7000-8000-000000000006`
    (Lye Town, GB, male/senior), a férfi kontextusú aliasok és a 14
    férfi ellenfél elleni FA Cup / English FA Cup Qualifying meccs
    átkötve; a női `Lye Town W` a 4 női ellenfél elleni meccsel marad.
    Audit: `team_entity_create` + 14 `match_team_relink`.
  - dry-run 14 Lye Town férfi meccs / 4 női meccs → apply `UPDATE 2`
    (WS aliasok), 14 + 1 + 1 relink, 14 Lye Town relink.
  - rollback: `rollback-2026-12-18-remaining-mixed-fixes.sql`.
- [x] **Látható vegyes nemű sorok (2026-07-01..12-18, placeholder nélkül):
  1 db** — `Club Friendly` 2026-08-13 `Athletic Club Boise` (férfi USL
  League One) – `Sporting San José` (női, Costa Rica): forrás-szintű
  barátságos mérkőzés, mindkét entitás a saját ligájában legit; nincs
  ismert ellenpéldány-entitás, ezért nem lett átkötve (dokumentált).
- [x] **TBD placeholder sorok** (TBD Home / TBD Away: Coupe de France
  11-28, NCAAW 11-27, Serie B 11-28, Women's Int Friendly 11-29): a napi
  feed (`day.rs`) már kizárja őket név szerint (`tbd home`, `tbd away`),
  ezért nem jelennek meg valós meccsként; külön adatjavítás nem kellett.

### 12.3 Ellenőrzés (futtatott)

- [x] `footballctl reverify --from 2026-07-01 --to 2026-12-18`:
  **51 081 meccs kész, 0 hiba**; `provisional_publish` 28 171,
  `verified_publish` 22 299, `withheld` 426.
- [x] `footballctl integrity --from 2026-07-01 --to 2026-12-18`:
  **verdict OK**; duplikált kickoff 0; duplikált fixture 0; feloldatlan
  cross-source duplikátum 0; lejárt scheduled 0; lezárt eredmény nélkül 0;
  azonos csapatpár azonos pillanatban **0**; azonos csapatpár azonos
  napon **8** (mind a korábbi téves review-találat, lásd 10.1/11.3);
  árva provenance 0; aktív ref összevont entitásra 0; aktív match-ref
  meccs nélkül 0; függő review 0; withheld gate 2523; failed job 0;
  nyitott breaker 0.
- [x] `footballctl integrity --from 2026-12-01 --to 2026-12-18`: **OK**;
  same-pair same-instant 0; same-pair same-day 0; cross-source 0;
  kickoff/fixture 0.
- [x] `ops.dedupe_archive` 2026-12-18 10:00 után: **1559** sor;
  `ops.entity_merge_archive`: **71** sor (S3 6 + női liga 64 team +
  1 competition); `ops.audit_event` (új policy-k): 492
  `match_team_relink`, 5 `team_entity_create`, 2 `team_gender_correction`,
  2 `team_country_correction`, 1 `team_entity_split`.

## 13. S4 / 3. pont — Daemon újratelepítés (2026-12-18, felhasználói jóváhagyással)

- [x] Build: `cargo build -p footballd -p footballctl --features obscura`
  (a repó `rust/target/debug/` fájljai; `footballd` SHA-256
  `6095235f0129af985bd5c9d7dd4ee84e341037f2bf8be5c92e3e44e7422c9115`,
  `footballctl` SHA-256
  `08258e2350ca48d044c6b3ae1ca00b159e160e1d2b2c55fb900117505bec093e`).
- [x] Telepítés előtti mentés: `agent/bin/footballd.bak-20261218-1142`
  (a 10:54-től futó, SHA `81a7db0d…` bináris) és
  `agent/bin/footballctl.bak-20261218-1142`.
- [x] `./scripts/install-footballd-agent.sh` → „agent telepítve és
  elindítva: hu.bandi86.football.v2”. A script a `footballd`-t,
  `obscura`-t, `.env`-et és `run.sh`-t telepítette; a `footballctl`-t
  külön másoltam a `agent/bin/`-be (a builddel azonos SHA).
- [x] Ellenőrzés:
  - `launchctl list | grep football` → `51316  -15  hu.bandi86.football.v2`;
  - `ps aux | grep '[f]ootballd'` → PID 51316, 11:41-kor indult,
    `.../agent/bin/footballd`;
  - SHA-256: `agent/bin/footballd` = `rust/target/debug/footballd`,
    `agent/bin/footballctl` = `rust/target/debug/footballctl`;
  - `GET http://127.0.0.1:49372/v1/health` → `{"status":"ok","service":"footballd"}`
    HTTP 200;
  - log: `footballd elindult port=49372`, `worker elindult
    worker_id=01a288be-57cd-74cf-aec6-885886382e41 tick_secs=60`.
- Visszaállítás: a `*.bak-20261218-1142` visszamásolása `agent/bin/`
  alá, majd `launchctl kickstart -k gui/$UID/hu.bandi86.football.v2`.

## 14. Utolsó 2 nyitott pont (2026-12-18, felhasználói kérésre)

### 14.1 Serie A Women 2026-11-07 — Como duplikátum-pár eldöntése

- [x] Döntés: a két sor ugyanannak a fordulónak a duplikátuma, de a két
  Como-entitás **nem** ugyanaz a csapat. A 2026/27-es Serie A Women
  forrásában 12 csapat van, és a `Calcio Como 1907 (W)` (research
  `fm:1802179`) és a `Como Women` (`fm:584394`) külön csapatként szerepel
  a tabellában és a fordulókban is (2026-11-15-én egymás ellen játszottak
  3:0-ra; mindkettő más ellenféllel is felváltva szerepel). Ezért csak a
  fixture-duplikátumot zártam, entitás-merge nincs.
- [x] `footballctl dedupe pair --survivor 01a20c90-5e94-7077-8465-4fb75ee13ea5
  --duplicate 01a25070-719b-7462-95d0-f65dc8e81052`:
  `merge kész: 01a288c0-b72c-76ef-ae29-08a895a0e1d3 | túlélő
  01a20c90-5e94-7077-8465-4fb75ee13ea5 | áldozat
  01a25070-719b-7462-95d0-f65dc8e81052`. A túlélő a research
  `fm:5977797` sor (`Calcio Como 1907 (W)–Roma (női)`, 0:4,
  `finished`); az áldozat a v1-import `v1-2747831` sor.
  `ops.dedupe_archive` sor: `duplicate_id=01a25070-719b-7462-95d0-f65dc8e81052`,
  `survivor_id=01a20c90-5e94-7077-8465-4fb75ee13ea5`,
  `merged_at=2026-12-18 11:44:20+01`, payload a visszaállításhoz.
- [x] Ellenőrzés: a `Serie A Women` 2026-11-07-i fordulójában már csak
  3 meccs van (`Calcio Como 1907 (W)–Roma 0:4`, `Milan (női)–Internazionale
  (női)`, `Juventus (női)–Sassuolo (női)`); a `v1-2747831` sor eltűnt a
  `core.match`-ből.
- [ ] Megjegyzés / következő döntési pont (nem nyúltam hozzá): a 2026/27-es
  Serie A Women adatban továbbra is névváltozat-duplikált entitások
  látszanak: `Parma Calcio 1913 (W)` / `Parma Calcio W`, `S.S.D. Napoli
  Femminile (W)` / `Napoli Women`, valamint a `Como 1907` férfi entitás
  egy női tabella-sorban. Ezek külön szeletet érdemelnek.

### 14.2 Nyolc téves same-day jelzés hosszú távú kezelése

- [x] `rust/crates/domain/src/identity.rs`:
  - új `NameKey::likely_same_prefixed`: a `likely_same` szigorúbb változata;
    részhalmaz-egyezésnél megköveteli, hogy a rövidebb tokenlista a
    hosszabb **előtagja** legyen (kivéve a rezervált jelölők egyenértékűségét),
    így a `Western Kentucky`/`Kentucky`, `Rkav Volendam`/`FC Volendam`,
    `Jong Almere City`/`Almere City` típusú külön klubok nem jelölnek;
  - új `NameKey::same_after_lead` + rövid, konzervatív `exonym_token_pair`
    lista (pl. `praha`/`prague`), hogy a csak közös város/állam-prefixet
    megosztó külön klubok (Gimnasia Concepción / Gimnasia Mendoza,
    Utah Tech / Utah State) gyenge jelzést se adjanak; a Slavia
    Praha/Prague eset továbbra is jelölt.
- [x] `rust/crates/storage/src/repositories/dedupe.rs`: a same-day
  detektor `likely_same_prefixed`-et és a `shares_distinctive_lead`-nél
  `same_after_lead`-et használ; új regressziós teszt a 2026-08..11-es
  8 téves találatra (`same_day_pair_ignores_distinct_clubs_with_similar_place_names`).
- [x] Ellenőrzés:
  - `cargo test -p football-storage --lib same_day`: 4 passed / 0 failed;
  - `cargo test -p football-domain`: 3 doc-test passed / 0 failed;
  - `cargo test --workspace -- --test-threads=1`: **147 teszt-bináris,
    989 passed, 0 failed** (a párhuzamos `3c4f0f8` élő pontszám változásával
    együtt);
  - `cargo fmt --all --check` → EXIT=0; `cargo clippy --workspace
    --all-targets -- -D warnings` → EXIT=0;
  - `./scripts/db-reset.sh && ./scripts/check-foundation.sh` → zöld
    (a teszt-DB a korábbi futások után 14 üzleti sort tartalmazott, ezért
    reset után újrafuttatva);
  - `footballctl dedupe same-day --date 2026-08-01 --to 2026-11-30`:
    „nincs verseny-független azonos-napos csapatpár-jelölt”;
    `--date 2026-07-01 --to 2026-12-18`: szintén nincs;
  - `footballctl integrity --from 2026-07-01 --to 2026-12-18`:
    **verdict OK**, azonos csapatpár azonos napon **0** (korábban 8),
    azonos pillanatban 0, kickoff/fixture 0, cross-source 0, függő
    review 0.

### 14.3 131 történelmi WWC CONCACAF férfi sor rendezése

- [x] `scripts/archive/2026-12/corrections-2026-12-18-wwc-concacaf-history-gender.sql`
  (policy `wwc-concacaf-history-gender-relink-2026-12-18`):
  dry-run `bad_team_count=27`, `existing_female=23`, `new_female_teams=4`;
  apply: 4 új `core.entity` + `core.team` (`Antigua and Barbuda (női)`,
  `Bahamas (női)`, `British Virgin Islands (női)`, `Guadeloupe (női)`),
  4 `team_entity_create` audit, `target=131` meccs, `UPDATE 131`,
  131 `match_team_relink` audit (`old_row` másolattal), POST-CHECK:
  `Women's World Cup Qualification CONCACAF` férfi entitású sor maradt = **0**.
- [x] Ellenőrzés: a verseny 1991–2022 közötti **131/131** meccsénél
  mindkét csapat `female`; a 4 új entitás országa és női ágazata helyes
  (`female/senior/women`, AG/BS/VG/GP); a férfi nemzeti entitások és
  meccseik nem lettek módosítva (csak a 131 meccs relinkje és a 4 új
  női entitás jött létre).
- [x] Visszaállítás:
  `scripts/archive/2026-12/rollback-2026-12-18-wwc-concacaf-history-gender.sql`
  (old_row visszaállítás + a 4 új entitás törlése); futtatás után
  `reverify` + `integrity`.
- [x] A napi `reverify --from 2026-07-01 --to 2026-12-18`:
  **51 080 meccs kész, 0 hiba** (provisional 28 171, verified 22 298,
  withheld 426); az 1991–2022-es szezonokra nem futott teljes
  újraellenőrzés (csak a célzott SQL-ellenőrzés).

### 14.4 Kliens/UI ellenőrzés

- [x] `./scripts/check-swift.sh` (FootballAppCore): **226 teszt, 0 bukás**.
- [x] `xcodebuild test -only-testing:FootballAppTests`: **160 teszt,
  0 bukás, TEST SUCCEEDED**.
- [x] Valódi macOS viselkedésellenőrzés a DerivedData app binárison,
  AX-lekérdezéssel (külön PID, a futó felhasználói app / daemon érintése
  nélkül):
  - élő daemon (`127.0.0.1:49372`) + valódi `runtime.json` másolat:
    289 AX-elem, `136 mérkőzés`, `1 élő`, Bundesliga szekció,
    `Bayern Munich – Werder Bremen` kártya, hibaállapot nélkül;
  - `loaded-day.json` fixture: 3 meccs, NB I (2) / Premier League (1)
    szekció, dashboard KPI-k és kártya;
  - `empty-day.json` fixture: új üres állapot
    (`Nincs meccs ezen a napon. Próbálj másik napot, vagy frissítsd az
    adatot.`, `empty.state.matchesForDay`).
- [ ] **Nyitott / elavult tesztek:** a teljes XCUITest-futtatás
  (`run-ui-tests.sh`) az ismert automatizálási környezetben most elindult,
  de a megfigyelt részben **7 passed / 9 failed** volt, majd 420 s-nél
  megszakadt. A bukások a dashboard-átalakítás utáni elavult UI-teszt
  elvárásokból jönnek (a kártyák a dashboard alá kerültek, az üres állapot
  szövege megváltozott), nem a mai adat-/detektor-változásból. A UI
  tesztek frissítése nyitott következő szelet; a teljes suite nem futott
  végig. Vizuális képernyőkép nem készült, csak AX-lekérdezés.

### 14.5 Változott fájlok és visszaállítás

- Rust: `rust/crates/domain/src/identity.rs`,
  `rust/crates/storage/src/repositories/dedupe.rs`.
- SQL: `scripts/archive/2026-12/corrections-2026-12-18-wwc-concacaf-history-gender.sql`,
  `scripts/archive/2026-12/rollback-2026-12-18-wwc-concacaf-history-gender.sql`.
- DB: Como fixture-merge (archívumból visszaállítható), WWC relink
  (rollback script).
- Nem történt commit/push ebben a szeletben; a `main` a párhuzamos
  `3c4f0f8` committal 1-gyel előrébb van az origin/main-nél, a fenti
  változások a munkakönyvtárban várnak.

## 15. Hárompontos szelet (2026-12-18, felhasználói jóváhagyással)

### 15.1 Az előző szelet commit/push

- [x] `8e8fd90 fix(identity,storage,data): same-day szigoritas, WWC CONCACAF
  relink, Como duplikatum (2026-12-18)` létrehozva és pusholva
  (`origin/main`, `f42ba3a..8e8fd90`); a push a helyi `3c4f0f8` commitot is
  felvitte. A szelet 5 fájlt tartalmazott (identity/dedupe + 2 SQL +
  checkpoint).

### 15.2 Serie A Women 2026/27 — Parma/Napoli névvariáns-merge + férfi Como tabella-sor

- [x] Parma: `identity merge-team --from 01a1fd96-15cf-71f5-8886-1c690b81cf27
  --to 01a1fa06-1557-71ba-a112-a5706de0dc5a --via-alias ... --apply`
  (`Parma Calcio W ← Parma Calcio 1913 (W)`): **7 meccs, 1 alias, 1 ref,
  1 tabella-sor eldobva (a frissebb 2026-11-21-i maradt), 135 játékos-spell
  átmozgatva, 0 eldobva, 0 merge utáni duplikált meccs**. Archív:
  `ops.entity_merge_archive` `01a288e5-4997-722a-9eb0-bfc39ae8497c`.
- [x] Napoli: `identity merge-team --from 01a1fd96-162f-7170-86d0-ca69e7744f78
  --to 01a2506e-6ace-7624-8688-dba5fde0fc75 --via-alias ... --apply`
  (`Napoli Women ← S.S.D. Napoli Femminile (W)`): **6 meccs, 1 alias, 1 ref,
  1 tabella-sor eldobva (a frissebb 2026-11-21-i maradt), 133 játékos-spell
  átmozgatva, 0 eldobva, 0 merge utáni duplikált meccs**. Archív:
  `01a288e5-4ac5-734c-bacd-33df1f827116`.
- [x] A két áldozat entitásnak nem maradt `core.team` sora, aliasa, refje
  vagy játékos-spellje; a túlélőknél a forrás-nevek reviewed aliasként
  szerepelnek (Parma Calcio 1913 (W), S.S.D. Napoli Femminile (W)).
- [x] `corrections-2026-12-18-serie-a-women-standings-fix.sql` (policy
  `serie-a-women-standings-fix-2026-12-18`): a 2026-11-15-i férfi
  `Como 1907` tabella-sor (`position=5`, `captured_at=2026-11-15 15:00+01`)
  törlése audit `old_row`-nal; a helyes női `Calcio Como 1907 (W)` sor
  (2026-11-22 15:00, 5. hely) érintetlen. Dry-run `PRE-CHECK: torlendo
  ferfi sor = 1, helyes noi sor = 1` → apply `DELETE 1` + audit
  `standing_team_cleanup`, `POST-CHECK: ferfi Como 1907 sor a noi Serie A
  tabellaban = 0`. Rollback:
  `rollback-2026-12-18-serie-a-women-standings-fix.sql`.
- [x] A Serie A Women 2026/27 tabella végállapota: **12 sor, 12 csapat,
  12 különböző helyezés (1..12), 0 nem női csapat**; a két Como-entitás
  továbbra is külön csapat (`Calcio Como 1907 (W)` 5., `Como Women` 8.).
  A férfi Como 1907 entitás és meccsei érintetlenek.
- [x] Ellenőrzés: `dedupe fixtures --from 2026-08-01 --to 2026-12-31
  --competition "Serie A Women"` → `fixture-csoportok: 0, biztonságos pár: 0,
  kockázatos: 0`; `dedupe same-day 2026-09-01..2026-12-18` → nincs jelölt;
  `reverify 2026-07-01..2026-12-18` → **51 080 meccs, 0 hiba**
  (provisional 28 171, verified 22 298, withheld 426);
  `integrity 2026-07-01..2026-12-18` → **verdict OK**, minden duplikátum-
  ellenőrzés 0 (same-pair same-instant 0, same-day 0, kickoff/fixture 0,
  cross-source 0), árva provenance 0, aktív ref összevont entitásra 0,
  függő review 0, failed job 0, nyitott breaker 0.
- [ ] Visszaállítás: a két merge az `ops.entity_merge_archive` payloadból
  (entitás, team, aliasok, refek, match_ids, standing, spells) állítható
  vissza; a törölt standing sor a rollback SQL-lel; utána `reverify` +
  `integrity`. A rollback SQL visszajátszással nem lett tesztelve.

### 15.3 Kliens/UI — valódi layout-bugok és elavult XCUITestek

- [x] **Gyökér-ok 1 (dashboard elnyeli a listát):** a 6 widgetes dashboard
  fix 2×3-as rácsban 172 pt magas kártyákkal ~400 pt-ot foglalt; a 1400×680-as
  alapablakban az AX-mérés szerint a `match.list.scroll` csak **32 pt** magas
  volt (`frame=0,679 1400x32`), ezért a kártyák nem voltak kattinthatók, és
  a 30 s-os UI-teszt várakozások elbuktak. Javítás:
  `ReformHomeDashboard` `compactHeight` módban (HomeView `height < 860`)
  egy vízszintesen görgethető widget-sort (`dashboard.widgets.scroll`,
  egyenként 300 pt széles kártyák) rajzol. Mérés utána: `match.list.scroll`
  **214 pt** (`0,497 1400x214`), élő daemonnal **215 pt** (`0,496 1400x215`,
  148 meccs).
- [x] **Gyökér-ok 2 (Üzemeltetés tartalma gyakorlatilag láthatatlan):** az
  `OperationsView` fix fejléc-verdict-todo-metrika-fülsáv blokkja után a
  belső `ScrollView` csak ~109 pt magas maradt; a kereső/chip sor a 680 pt-os
  ablakban a `y=747`-nél volt (nem kattintható). Javítás: a betöltött tartalom
  egyetlen külső vertikális `ScrollView`-ban (`ops.scroll`, mért magasság
  **485 pt**) görög; a felső oldal-header fix marad.
- [x] **Gyökér-ok 3 (SwiftUI identifier-propagáció):** a külső konténerre tett
  `.accessibilityIdentifier` felülírta a gyermekek azonosítóit:
  `ops.system.*` (daemon/worker/database/gates/withheld/nextRun) mind
  `ops.system`, a `ops.quality.withheld.*` mind `ops.quality` lett; a
  `home.route.team` / `home.route.competition` wrapper pedig a beágyazott
  TeamSheet/CompetitionSheet kontrolljait takarta el. Javítás: az
  `ops.system` / `ops.quality` azonosító a panel fejléc-szövegére került, a
  route wrapper azonosítók törölve; a gyermek-azonosítók ismét elérhetők
  (kézi AX-probe igazolta: `ops.system.daemon`, `ops.system.worker`,
  `ops.system.database`, `ops.system.gates`, `ops.system.withheld.*`,
  `ops.system.nextRun.0`, `ops.quality.withheld.*`).
- [x] **Elavult tesztek frissítése:** (a) a scheduled `date_only` 1111 kártya
  S317 óta szándékosan nem jelenik meg a napi listában → a teszt ezt
  ellenőrzi, a látható kártyák 4444/2222; (b) az üres állapot új kombinált
  AX-eleme és szövege (`empty.state.matchesForDay`); (c) a látható sorrend
  PL → NB I, a kártyák a dashboard alatt görgetéssel érhetők el
  (`revealMatchCard` segéd, `match.list.scroll` azonosító); (d) a
  meccsrészletező teljes ablakos útvonal-stackje miatt nincs beágyazott
  `match.detail.<uuid>` prefix és nincs modális team/competition sheet:
  `home.route.back`, `home.route.title`, `team.logo.upload` /
  `competition.logo.upload`; a H2H/következő linkek a H2H fül
  megnyitásával érhetők el; az intro kártya azonosítója
  `match.detail.block.intro.card`, az odds/stats blokk a saját fülén;
  (e) az AXStaticText szövege gyakran `value`-ban van: `elementText`
  segéd; (f) `scripts/run-ui-tests.sh`: a duplikált `PORT_CLOCK` szerver
  indítás törölve (felesleges `Address already in use` traceback);
  `revealInScroll` segéd az Üzemeltetés görgetéséhez.
- [x] **Futtatott ellenőrzések:**
  - `./scripts/run-ui-tests.sh` (teljes suite, 51 teszt): első teljes futás
    38 passed / 13 failed (a fenti gyökér-okok), javítások után **51 passed /
    0 failed, TEST SUCCEEDED, EXIT=0** (537,967 s);
  - `xcodebuild test -only-testing:FootballAppTests`: **160 passed / 0
    failed, TEST SUCCEEDED**;
  - `./scripts/check-swift.sh`: **226 teszt / 36 suite passed**;
  - kézi AX-ellenőrzés: Home fixture 214 pt listamagasság, Üzemeltetés
    485 pt `ops.scroll`, élő daemon 148 meccs / 2 látható kártya; a
    rendszer/adatminőség gyermek-azonosítók és a forrás-egészség sorok
    (value) helyesek.
- [ ] **Nem ellenőrzött:** a magas ablak (>860 pt) rácsos dashboard-ág
  külön UI-teszttel nem lett lefedve (a kompakt ág 680 pt-on tesztelt); a
  telepített `~/Applications/FootballApp.app` nem lett frissítve (a
  DerivedData buildet teszteltük, a futó felhasználói példány a régi
  binárist futtatja); képernyőkép nem készült, csak AX-mérés.
- [ ] **Rust:** ebben a szeletben nem változott Rust-kód (a párhuzamos
  `5d57836` / `cc32922` commitok külön munkák); a korábbi teljes Rust kapu
  eredménye (989 passed / 0 failed, fmt/clippy zöld) érvényes a mi
  szeletünkre is, de a párhuzamos commitokra külön nem lett újrafuttatva.

### 15.4 Változott fájlok

- App: `apps/FootballApp/HomeView.swift`, `MatchDetailContent.swift`,
  `MatchListView.swift`, `OperationsView.swift`, `ReformHomeDashboard.swift`.
- Teszt/harness: `apps/FootballAppUITests/FootballAppUITests.swift`,
  `scripts/run-ui-tests.sh`.
- SQL: `scripts/archive/2026-12/corrections-2026-12-18-serie-a-women-standings-fix.sql`,
  `scripts/archive/2026-12/rollback-2026-12-18-serie-a-women-standings-fix.sql`.
- DB: Parma/Napoli entitás-merge + 1 férfi Como standing sor törlése.
