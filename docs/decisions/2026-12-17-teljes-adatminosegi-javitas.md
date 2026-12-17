# 2026-12-17 — Teljes adatminőségi javítási kör (12 pont)

**Státusz: RÉSZBEN VÉGREHAJTVA, forrás-korlátos pontok dokumentálva.**

A 2026-12-17-i audit 12 pontját sorban dolgoztuk fel. Minden adatváltozás
tranzakciós, auditált (`ops.audit_event`, illetve dedikált
`ops.audit_20261217_*` táblák), a kézi SQL-szeletekhez rollback script készült.

## 1. P0 — integritás FAIL megszüntetése

- `Bolivian Liga Pro/Rel` (ország nélküli ESPN címke) competition merge a
  `Primera Division: Qualification Play-offs` [BO] versenybe.
- `CD Mineros Potosi – ABB` 2026-12-16: a `livescore:1928248` scheduled sor
  és az `espn:401941991` finished (1–4) sor azonos fixture (2026-12-16T23:00Z);
  a **finished** sor maradt, a másik archiválva (`dedupe pair`).
- Eredmény: `unresolved_duplicate_fixture_groups` 1 → 0; integritás-verdikt
  **OK**.

## 2. P0 — 3 függő identitás-review

- `espn:8040` Lion City Sailors FC → Lion City Sailors (15+570 meccs),
  `espn:7229` CD FAS → FAS (28+34), `espn:21312` Rajasthan United → Rajasthan
  United FC (1+110). Mindhárom `identity merge-team --via-alias`, majd
  `identity approve` a túlélő entitásra.
- `pending_reviews`: 3 → **0**.

## 3. P0 — elavult gate-ek és issue-k

- 19 `DUPLICATE_NATURAL_KEY` withheld gate (élő duplikátum már 0) és 4 üres
  blokkerű gate: az érintett napok `reverify` futtatása (2026-11-24..12-06,
  2026-06-19, 2026-06-27) után mind eltűnt.
- 4 régi `source_conflict` issue lezárva (`issue_resolve` audit); 3 meccs már
  nem withheld, 1 issue-hoz már nem tartozott meccs.
- `withheld` 2540 → **2516**, kizárólag `MATCH_RESULT_REQUIRED` (forrásadat-
  hiány) maradt.

## 4. P1 — Segunda Federación 2026/27 + Liga MX Femenil tisztítás

- 7 csapat-merge CLI-vel (`entity_merge_archive`): Real Valladolid Promesas →
  Real Valladolid II; Reus → Reus FC Reddis; SCR Pena Deportiva → Peña Dep.
  Santa Eulalia; Calvo Sotelo Puertollano → CS Puertollano; Salamanca CF Uds B
  → Salamanca CF UDS; Linares Deportivo (livescore) → Linares Deportivo;
  CD Guadalajara W → Guadalajara Chivas (női).
- Kézi, auditált relink (`ops.audit_20261217_segunda_cleanup_matches`,
  `..._objects`): Eibar main → Eibar B, Girona main → Girona B, Castellon main
  → Castellon B, Tenerife main → Tenerife B, Las Palmas main → Las Palmas B;
  a `Girona–Almeria` 2026-11-08 LaLiga 2 meccs visszahelyezve a LaLiga 2-be
  (S7 competition_bleed_move téves áthelyezés); Ourense CF és SD Logroñés új
  entitásként leválasztva az UD Ourense / UD Logroñés entitásról, alias- és
  source-ref mozgatással.
- Eredmény: mind az 5 Segunda Federación csoportban **18 csapat**, 0 alacsony
  meccsszámú entitás, 0 azonos versenyen belüli duplikátum.
- Liga MX Femenil mellékhatás rendezése: 9 női csapat-merge, a [XX]
  `Liga MX Femenil` gyűjtőverseny 18 férfi entitású csapatának átkötése,
  4 hiányzó Apertura-meccs áthelyezése, 51 cross-competition + 1 playoff
  duplikátum `dedupe pair`, a Playoff stage beolvasztva az Apertura versenybe.
  Az aktív `Liga MX Femenil Apertura` 2026/27 **138 meccs / 18 csapat**; a
  [XX] gyűjtőverseny 2026/27 szezonja 0 meccses (történelmi szezonjai maradtak).
- A Linares Deportivo 12 harmadik osztályú chilei Primera B sora a meglévő
  `COMPETITION_THIRD_DIVISION_MISMATCH` editorial hold scripttel hold alá
  került (12 hold + 12 audit).

## 5. P1 — 49 név-alapú competition mismatch

- `ops.audit_20261215_nullid_comp_mismatch_v5`: 49 sor.
- 7 sor rendezve (3 Liga MX Femenil Apertura a helyes verseny alá került,
  továbbá 4 ritka: Celtic–Dundee United → Scottish Premiership; Once Caldas–
  Atlético Nacional → Cup [CO]; Varbergs–Östersunds → Swedish Allsvenskan
  Pro/Rel; Rhode Island–Maine Fort Kent → NCAAM Soccer).
- 42 sor tudatosan a jelenlegi (helyes) versenyen maradt: 36 forrás-oldali
  rossz címke (La Liga 2 / Second League B), 4 nemi kontextus (Ligue 1 vs
  Première Ligue női, La Liga vs Liga F, Bundesliga vs Frauen-Bundesliga),
  2 J2/J3 névhasználati variáns.
- Diszpozíció: `ops.audit_20261217_nullid_disposition` (49 sor).
- A [XX] Liga MX Femenil gyűjtőverseny 55 meccse is feldolgozásra került
  (49 azonos nap + 2 dátumon átnyúló duplikátum; 4 hiányzó meccs átmozgatva).

## 6. P1 — 211 lejárt, eredmény nélküli scheduled meccs

- Mind 2026-12-10..16 közötti; 0 olyan meccs van, amelynél a tárolt
  megfigyelésekben eredmény (vagy finished státusz) lenne. Tehát valódi
  forrásadat-hiány; eredményt nem találtunk ki.
- Nagy részük v1-import eredetű alsóbb liga / date_only placeholder; friss
  forrásgyűjtés (network backfill) szükséges.

## 7. P1 — hiányzó fixture-ök

- LaLiga 2: 437 / 22 csapat; mind a 25 hiányzó fixture Celta Fortuna érintett
  (18 meccs van meg a 40-ből; a többi 21 csapat 40–41 meccses).
- Primera Federación: 707 / 40 a 760-as teljes szezonból (53 hiányzik).
- League One: 551 / 24; 1 hiányzó pár (AFC Wimbledon–Stevenage második meccse).
- A többi vizsgált top liga teljes. Forrásból nem pótolható találgatás nélkül.

## 8. P1 — forrás team-ID nemi konfliktusok

- Friss mérés: `ops.audit_20261217_team_gender_conflicts` 362 natural_key
  (research 284, tipplap 77, soccerway 1).
- Kódjavítás: `research.rs` `team_context` mostantól a versenynév mellett a
  csapatnév jelölőit is figyeli (`(W)`, `W`, `WFC`, `(női)`, `femin*`,
  `femenil`, `frauen`, `vrouwen`, `damen`, `kvinde`, `ladies`, stb.),
  a versenymarkerlista bővült (`femenil`, `feminin`); a tipplap adapter
  ugyanígy a csapatnévből is felismeri a női ágat. Új tesztek:
  `team_name_markers_and_femenil_override_default_male_context`.
- A történelmi `stage.observation` sorokat nem írtuk át; a fennmaradó 362
  konfliktus runtime S318-context guard alatt van és audit táblában látható.

## 9. P1 — vegyes tisztítás

- `XX` aktív csapat 453, ország nélküli 96 (nagy részük vegyes/nemzetközi vagy
  nulla meccses); nem alkalmaztunk vak országpótlást.
- Üres 2026/27 szezonok: 161 → **159**; a `LaLiga EA Sports` és
  `Copa de la Reina Women` üres szellemversenyek beolvasztva a La Liga, illetve
  Copa de la Reina alá; a `Primera División Femenina` üres 2026/27 szezonja
  törölve (audit: `ops.audit_20261217_empty_season_delete`). A maradék 159
  jellemzően forrás nélküli kupa/selejtező szezon; nem töröltük tömegesen.
- 6 quarantined tipplap coverage slot (2026-11-18..12-01) történelmi
  parser-hiba; nem módosítottuk, továbbra is jelzés.

## 10. P2 — team statistics backfill

- A nyers objektumtárból (agent data/raw) visszanyerhető volt a 2026-11-21..30
  közötti research ESPN detail: 395 `_espn` fájl, ebből 182 tartalmaz
  team_statistics-et.
- `footballctl team-stats-import --apply`: **170 meccs / 8 437 stat sor** írt
  (dry-run ugyanez). A 2026-11 végére így 169 meccs / 8 391 sor, 2026-12-re
  425 meccs / 21 496 sor van a `fact.match_team_stats` táblában.
- Korlát: a nyers capture-ök csak 2026-11-21-től indulnak, a research API
  lokális JSON-jei Aug–Nov20 között nincsenek meg (2026/08..11 könyvtárak
  üresek). Aug–Nov20 pótlása csak hálózati forrás-újragyűjtéssel lehetséges.

## 11. P2 — logók

- `import-luukhopman-logos.py --dry-run`: 396 repófájl, **0 egzakt jelölt**,
  19 178 fuzzy találat kihagyva (kockázatos). A 4 650 2026/27-es meccses,
  logó nélküli csapat ebből a forrásból nem orvosolható egzaktan; új
  logóforrás vagy biztonságosabb ország-kontextusú fuzzy szabály kell.

## 12. P2 — research link / xG / UI

- `research-match-link --dry-run 2026-01-01..2026-07-31`: 13 092 fájl /
  10 280 alkalmas / 3 489 már linkelt / 6 791 nincs pár / 0 új link. A maradék
  fuzzy nélkül nem párosítható.
- 2026-12-i xG külső forrás hiánya és a manuális UI vizuális ellenőrzés
  továbbra is nyitott (utóbbi TCC/automation miatt).

## Ellenőrzés

- `footballctl integrity` (debug, friss build): **OK — de ADATHIÁNY**;
  hard hibák mind 0; stale_scheduled 211; withheld 2516; failed job 0;
  breaker 0.
- Daemon újraépítve (`cargo build -p footballd --features obscura`),
  telepítve és újraindítva; `/v1/health` 200, `/v1/day/2026-12-17` 200,
  `/v1/ops/status` 200, integrity verdict **OK**, pending_reviews 0.
- `cargo fmt --all --check`: OK.
- `cargo test -p football-ingest --lib`: **91 passed, 0 failed**.
- `cargo clippy -p football-ingest --all-targets -- -D warnings`: OK.
- A teljes workspace kapu jelenleg külső, nem ehhez a szelethez tartozó
  módosítások miatt áll meg (`crates/api/tests/issues_contract.rs` hiányzó
  `subject_label` / `as_of` / `facets` / `has_more` mezők); ezeket nem
  módosítottuk/stage-eltük.

## Visszaállás

- Segunda Federación kézi rész: `scripts/archive/2026-12/rollback-2026-12-17-segunda-federacion-cleanup.sql`
- Liga MX Femenil kézi rész: `scripts/archive/2026-12/rollback-2026-12-17-ligamx-femenil-cleanup.sql`
- Nullid ritka versenymozgatás: `scripts/archive/2026-12/rollback-2026-12-17-nullid-comp-fix.sql`
- Primera B [CL] hold: meglévő `rollback-2026-12-16-primera-b-cl-third-division-hold.sql`
- CLI merge/dedupe műveletek: `ops.entity_merge_archive`, `ops.dedupe_archive`
  payload + audit események.


## 13. Kiegészítés — teljes team_statistics backfill a nyers objektumtárból (2026-12-17)

- Kiderült, hogy a `raw.capture` + agent objektumtár a 2026-08-01..12-17
  időszak research detail fájljait is tartalmazza (nem csak 2026-11-21-től):
  9 074 `_espn` és 28 992 `_fm` egyedi detail JSON.
- **Kódjavítás:** a `team_stats_import` eddig csak `_espn` fájlokat olvasott;
  mostantól a `_fm` (FotMob team_statistics) fájlokat is feldolgozza. Az
  integrációs teszt (`team_stats_import_dry_run_apply_and_idempotent`) FotMob
  formátumra frissítve, 8 stat sort vár.
- Backfill: 2026-08-01..2026-12-17, **38 066 fájl / 14 319 meccs / 753 883
  stat sor** írva. A `fact.match_team_stats` összesen **17 520 meccs /
  933 719 sor**.
- 2026/27 top ligák team_statistics lefedettsége: Premier League 100%,
  Bundesliga 100%, Primeira Liga 100%, Championship 100%, LaLiga 2 99,5%,
  La Liga 99,4%, Serie A 99,3%, League One 99,1%, Eredivisie 97,2%,
  Ligue 1 96,8%. A Primera Federación továbbra is 0% (a forrásban nincs
  team_statistics ehhez a ligához).

## 14. Kiegészítés — logóimport a v1 assets-manifestekből (2026-12-17)

- Új script: `scripts/import-v1-manifest-logos.py`: a v1
  `assets-manifest/manifest.json`, `megapack-tcm26.json` és
  `league-logos.json` alapján, ékezet/zajszó-foldolt **pontos** névvel és
  korosztály-egyezéssel importál; ország nélkül csak akkor, ha a név a v2-ben
  egyetlen aktív csapathoz tartozik.
- Eredmény: **4 286 csapatlogó + 9 versenylogó**; team-logo assetek 8 000 →
  **12 286**, versenylogó 163 → **172**. A 2026/27-es meccses, logó nélküli
  csapatok száma 4 641 → **3 919**.
- A fájlok tartalom-címzett útvonalra kerültek; egy minta asset
  `/v1/asset/...` HTTP 200-at adott és érvényes WebP volt.
- Visszaállás: `scripts/archive/2026-12/rollback-2026-12-17-logo-import.sql`.

## 15. Kiegészítés — hálózati backfill próba (2026-12-13)

- `scripts/backfill-day.sh --fetch 2026-12-13` lefutott (129 meccs,
  0 hiba, 106/129 odds), aznap a lejárt scheduled eredmény nélküli meccsek
  száma változatlan maradt (82). Megerősítette, hogy a 211 stale scheduled
  alsóbb ligás/v1-import meccs eredménye nincs a research forrásokban sem;
  további hálózati backfill nem hozott javulást.


## 16. Kiegészítés — hiányzó LaLiga 2 és League One fixture-ök pótlása (2026-12-17)

- Az ESPN scoreboard/summary API-ból pótoltam a hiányzó jövőbeli fixture-öket
  (`ingest-fixture`, research source, ESPN match/team ID-kkel, `provisional_publish`):
  - LaLiga 2: **24** Celta Fortuna meccs (2026-12-21..2027-06-06), az ESPN
    esemény-ID-kkel és a 22 csapat ESPN team-ID source-reffel; a LaLiga 2
    2026/27 így **462 meccs / 22 csapat** (teljes).
  - League One: **AFC Wimbledon–Stevenage 2027-01-26** (1 meccs) pótolva; a
    2027-04-27-i Stevenage–AFC Wimbledon exact ESPN sor összeolvasztva a
    korábbi `date_only` placeholderrel. League One így **552 meccs / 24 csapat**.
- Audit: `ops.audit_20261217_missing_fixture_import` (26 sor, ebből 25 nettó új
  meccs + 1 placeholder-csere), `ops.audit_event` (`missing_fixture_import`).
- Ellenőrzés: integritás **OK**; duplikált fixture-csoport 0; cross-source
  duplikátum 0.
- Visszaállás: `scripts/archive/2026-12/rollback-2026-12-17-missing-fixture-import.sql`
  (a 2027-04-27-i placeholder visszaállítása a dedupe_archive payloadból történik).
- Maradék: Primera Federación 53 hiányzó fixture (főleg RC Deportivo Fabril,
  Real Madrid Castilla, Villarreal B), forrás-API nélkül nem pótolható.


## 17. Kiegészítés — további források eredmény-pótlásra (2026-12-17)

- A research bővítéseként két további nyilvános forrást használtam a 211
  lejárt, eredmény nélküli scheduled meccshez:
  - **LiveScore** napi JSON (`prod-cdn-mev-api.livescore.com`, a research
    `docs/livescore-fetch.py` logikájával, 2026-12-09..17);
  - **OpenFoot API** (`/v1/matches?competition=...&date=...`, Keychain-kulcs,
    a `starter` csomag 5000-es havi kvótájából).
- Találat és alkalmazás: **80 meccs** (LiveScore 73 + OpenFoot-only 7):
  - **65** esetben a találat a stale placeholder sor valódi eredménye és
    pontos kickoffja: `PUT /v1/match/{id}/edit` auditált úton (observation +
    provenance + `core.match_result`, `status=finished`, `kickoff_precision=exact`,
    majd reverify). Ebből 39 `verified_publish`, 26 `provisional_publish`;
    a forrás által igazolt 0–0 eredmények is rögzítve.
  - **15** esetben a stale `date_only` sor egy már létező, exact, lejátszott
    sor duplikátuma volt → `dedupe pair` a meglévő finished sorba.
  - Audit: `ops.audit_20261217_stale_result_backfill` (80 sor),
    `ops.audit_event` (`stale_result_backfill`).
- Eredmény: stale scheduled **211 → 131**. A maradék 131 jellemzően olyan
  alsóbb/regionális liga, amelyet a LiveScore/OpenFoot nem fed le (Campeonato
  de Portugal Prio 25, First Division League SA 12, Challenge League MT 8,
  Japan Football League 8, Thai League 2 8, Campionato Primavera 2 6,
  Liga Revelação U23 6, Prva Liga RS 6, Premier League KH 5, stb.).
- Integritás az eredmény-pótlás után: **OK**; duplikált kickoff/fixture 0,
  feloldatlan cross-source duplikátum 0.
- Az OpenFoot `/v1/matches/{id}/xg` és `/lineups` végpontjai a `starter`
  csomagon 403-at adnak; a 2026-12-i xG és a Primera Federación
  team_statistics továbbra is forrás-korlátos.

## 18. Kiegészítés — FlashScore renderelt oldalakból eredmény-pótlás (2026-12-17)

- Fizetős/trial API nélkül a FlashScore renderelt eredményoldalait
  (Obscura `--obey-robots fetch --dump html`) dolgoztam fel; a
  megjelenített időpont Europe/Budapest (decemberben UTC+1), ezért a
  rögzített kickoff a megjelenített idő mínusz 1 óra UTC-ben.
- Összesen **89** további eredmény-pótlás történt ugyanazzal a
  `PUT /v1/match/{id}/edit` + `footballctl dedupe pair` auditált úton:
  - első körben 62 stale találat (`stale-result-flashscore-20261217`);
    stale 131 → 69;
  - második körben 18 találat (`stale-result-flashscore2-20261217`);
    stale 69 → 51;
  - kézi, egyenként ellenőrzött 9 találat
    (`stale-result-flashscore-manual-20261217`); stale 51 → 42.
- Audit: `ops.audit_20261217_stale_result_backfill` most **153**
  `result_backfill` + **15** `dedupe_into_existing` sor (a 89 FlashScore
  eseményből 88 distinct match a táblában; egy Andorra-duplikátumot a napi
  automatikus dedupe később a már lejátszott CF Esperanca–Penya 3–0 sorba
  olvasztott). `ops.audit_event` összesítő: összesen **154**
  eredmény-pótlás + **15** dedupe merge.
- Eredmény: stale scheduled **131 → 42**; integritás **OK**;
  duplikált kickoff/fixture/cross-source 0.

## 19. Kiegészítés — Primera Federación hiányzó fixture-ök és precízióhiba (2026-12-17)

- A FlashScore renderelt Primera RFEF Group 1/2 fixtures oldaláról
  ("Show more matches" klikkelve, a 2027-04-18-ig látható ablakból)
  **40 hiányzó fixture** került be `footballctl ingest-fixture` úton
  (`source_code=research`, research source ID-k). Ebből 3 exact időpont,
  37 `date_only`.
- **Kódhiba és javítás:** a `From<&FixtureSource> for NormalizedDay`
  eddig minden meccset `kickoff_precision: "exact"` értékkel adott át,
  ezért a `date_only` fixture-ök is hamis 12:00Z exact sorrá váltak.
  A `normalized.rs` most `m.kickoff_precision`-t másol, és új regressziós
  teszt (`fixture_source_preserves_date_only_precision`) ellenőrzi a
  közvetlen és az observation-alapú utat.
- A már bekerült 40 sorból **37-et** `date_only`-ra javítottam
  (`ops.audit_20261217_primera_fixture_import`, 3 exact + 37 date_only).
- Primera Federación 2026/27 állapot: **747 meccs / 40 csapat**; csapatonként
  25 csapat 38 meccs, 11 csapat 37, 1 csapat 36, 2 csapat 34, 1 csapat 33
  → még **13 fixture** hiányzik a szezon későbbi (2027-04-18 utáni)
  fordulóiból (főleg Villarreal B, RC Deportivo Fabril, Real Madrid Castilla).
- Audit: `ops.audit_20261217_primera_fixture_import` (40 sor),
  `ops.audit_event` (`missing_fixture_import`, policy
  `flashscore-fixture-fill-primera-20261217`).
- Visszaállás:
  `scripts/archive/2026-12/rollback-2026-12-17-primera-fixture-import.sql`.
- Futott ellenőrzés: `cargo fmt --all --check` OK;
  `cargo test -p football-ingest --test normalized` **5 passed / 0 failed**;
  `cargo clippy -p football-ingest --all-targets -- -D warnings` OK;
  `footballctl integrity` **OK** (stale 42, withheld 2516, failed job 0,
  breaker 0).

## 20. Kiegészítés — a maradék 42 stale eredmény lezárása (2026-12-17)

- Előbb 4 további név-variáns / időpont-találat került be a már letöltött
  FlashScore oldalakról: Sporting Lokeren–Club Brugge KV U23 1–0,
  Como 1907 W–Parma W 1–1, Cavese–Inter U23 1–1, Mafra–Lusitano GC 3–0
  (stale 42 → 38).
- A maradék 38 magyarázata többnyire v1-import / Tipplap placeholder dátum
  volt: a FlashScore rendelt fixtures oldalain, a JFL hivatalos oldalán, a
  klubok hivatalos fixtures/eredmény oldalain és a Southern Football League
  hivatalos eredmény-JSON-jében talált valódi időpont/eredmény alapján:
  - **13 eredmény-pótlás** (8 JFL hivatalos 16. forduló, 3 azerbajdzsáni
    Premyer Liqa, 1 mianmari M-League, 1 kambodzsai Premier League);
  - **1 orientációjavítás + eredmény**: Aylesbury United–Stotfold helyett a
    hivatalos Southern League adat Stotfold 1–0 Aylesbury United (2026-12-12
    15:00 UTC); a LiveScore-forrás fordítva hozta. A `core.match` hazai/vendég
    csapatai auditáltan cserélve (`ops.audit_20261217_southern_orientation_fix`,
    `fixture_orientation_revision` audit esemény), majd az eredmény API-n át
    rögzítve;
  - **22 átütemezés** valós jövőbeli időpontra: 4 szaúdi Division 1, 2 francia
    National 1 Group C, 1 román SuperLiga, 6 szerb Prva Liga, 2 skót
    Premiership (St Johnstone–Rangers 2027-01-13 20:00 UTC; Celtic–Hibernian
    2027-01-13 19:45 UTC), 1 PL2, 4 PL U18, 1 Hendon–Hayes & Yeading
    (2026-12-30 19:45 UTC), 1 maláj Super League;
  - **1 postponed**: Kudrivka–Shakhtar Donetsk (UPL hivatalos: a 16. fordulós
    időpont a UEFA-szereplés miatt 2027 tavaszára halasztva, dátum később);
  - **1 canceled**: Bremen–Leverkusen N (Tipplap hibás nembesorolás miatti
    fiktív Frauen-Bundesliga sor; a valódi Bundesliga férfi Werder
    Bremen–Bayer Leverkusen 0–3 finished sorban már létezett ugyanabban az
    18:30 UTC idősávban).
- Audit: `ops.audit_20261217_stale_result_backfill` most **157**
  `result_backfill` + **15** `dedupe_into_existing`; új
  `ops.audit_20261217_stale_repair_batch` (38 sor: 13 result_backfill,
  22 reschedule, 1 postponed, 1 canceled, 1 orientation_result_backfill);
  `ops.audit_event` `stale_repair_summary`. A korábbi 89 FlashScore
  kézi eseményből 1 Andorra-duplikátumot a napi automatikus dedupe később a
  lejátszott CF Esperanca–Penya 3–0 sorba olvasztott; ezért 157 a
  táblázott distinct result_backfill sorok száma.
- Eredmény: lejárt, scheduled, eredmény nélküli meccs **42 → 0**; integritás
  **OK**; duplikált kickoff/fixture/cross-source 0; withheld gate 2516;
  failed job 0; nyitott breaker 0.
- Visszaállás: a kézi szerkesztések előtti/utáni állapot az
  `ops.audit_event.detail` (`before`/`after`) és a
  `ops.audit_20261217_stale_repair_batch` tábla alapján visszaállítható;
  a déli orientációcsere régi csapat-ID-i az
  `ops.audit_20261217_southern_orientation_fix` táblában vannak.

## 21. Kiegészítés — Primera Federación 13 maradék fixture-je (2026-12-17)

- A FlashScore Primera RFEF Group 1/2 fixtures oldalának további
  "Show more matches" görgetése (200 soros oldallimitig), majd a Dep. Fabril,
  Real Madrid B, Villarreal B és Cacereno csapat-fixtures oldalainak
  lekérése alapján mind a 13 hiányzó (2027-04-18..2027-05-23 közötti,
  `date_only`) fixture bekerült `footballctl ingest-fixture` úton:
  - 2027-05-09 Torremolinos–Real Madrid Castilla;
  - 2027-05-02 Ponferradina–Dep. Fabril, 2027-05-09 Dep. Fabril–UD Logroñés,
    2027-05-02 Real Madrid Castilla–Gimnàstic Tarragona,
    2027-04-18 Villarreal B–Europa, 2027-05-02 Sant Andreu–Villarreal B,
    2027-05-09 Villarreal B–Real Murcia;
  - 2027-05-16 Cacereno–Dep. Fabril, 2027-05-23 Dep. Fabril–Mirandés,
    2027-05-16 Real Madrid Castilla–CDA Aguilas FC,
    2027-05-23 Europa–Real Madrid Castilla,
    2027-05-16 Alcorcón–Villarreal B, 2027-05-23 Villarreal B–Real Jaén.
- Eredmény: a Primera Federación 2026/27 **760 meccs / 40 csapat**, minden
  csapatnak **38 meccse**; a 13 új sor mind `date_only` (a normalizáló
  javítás után nem keletkezett hamis exact idő).
- Audit: `ops.audit_20261217_primera_fixture_import_final` (13 sor),`
  `ops.audit_event` (`missing_fixture_import`, policy
  `flashscore-fixture-fill-primera-final-20261217`).
- Visszaállás:
  `scripts/archive/2026-12/rollback-2026-12-17-primera-fixture-import-final.sql`.
- Ellenőrzés: `footballctl integrity` **OK**; stale scheduled 0;
  duplikált kickoff/fixture/cross-source 0.

## 22. Kiegészítés — ingyenes xG és csapatstatisztika FlashScore renderelt oldalakról (2026-12-17)

- **Kutatási eredmény:** a FlashScore nyilvános, renderelt meccsoldalának
  statisztika aloldala (`/match/football/<hazai>/<vendég>/summary/stats/?mid=...`,
  Obscura `--obey-robots fetch --dump html`) a **Primera Federación**
  meccseihez is ad részletes csapatstatisztikát és xG-t. Ez fizetős/trial
  API nélkül, ingyenesen elérhető; a mintaoldalon 34 címke volt, köztük
  `Expected goals (xG)`, `xG on target (xGOT)`, birtoklás, lövésmutatók,
  szögletek, passzok, szerelések, nagy helyzetek.
- **Import eszköz:** új, újrafelhasználható
  `scripts/import-flashscore-stats.py` (manifest + letöltött HTML mappa;
  alapból dry-run, `--apply` ír). Új `ops.source` sor:
  `flashscore` ("FlashScore (renderelt oldal)"). A meccs-statisztikák a
  `fact.match_stats`-ba (`home_xg`/`away_xg`, lövések, kaput talált
  lövések, szögletek), a teljes statisztika-blokk pedig a
  `fact.match_team_stats`-ba kerül (`side`, `period=all`, stat_key/value).
- **Primera Federación 2026/27 lefedettség:** 319/319 lezárt meccs
  importálva (a teljes szezonból); `fact.match_stats` 319 sor,
  `fact.match_team_stats` **21 690 sor**. A szezon korábban 0% xG és 0%
  csapatstatisztika volt, most 100%.
- **Ellenőrzés:** az API `/v1/match/{id}` mintameccsen (Racing de Ferrol –
  Cacereno, 1–1) `home_xg=2.06`, `away_xg=0.93`, 20/8 lövés, 3/2 kaput
  talált lövés; a `/v1/match/{id}/team-stats` a `flashscore` forrást és
  68 stat sort adja vissza. Az első, 3 másodperces várakozású letöltésből
  2 oldal még skeleton volt; 8 másodperces újrapróba után mindkettő
  betöltött, így 319/319 lett.
- **Audit:** `ops.audit_20261217_flashscore_primera_stats` (319 sor),
  `ops.audit_event` `flashscore_stats_import`. Visszaállás:
  `scripts/archive/2026-12/rollback-2026-12-17-flashscore-primera-stats.sql`.
- **Nyitott:** a 2026-12-i xG egyelőre csak a Primera Federaciónra készült
  el; a többi ligára (a 2026-12-i hiányzó xG összesen 3 858 lezárt meccs)
  ugyanez a renderelt FlashScore-módszer használható, ütemezetten/backfill
  scripttel. A következő szelet a **napi research működés** javítása, hogy
  a hiánypótlás ne kézi utómunka legyen.

## 23. Napi research automatizálás — automatikus stale-eredmény és Primera szinkron (2026-12-17)

- Cél: a hiánypótlás ne kézi utómunka legyen; a napi research folyamat maga
  keresse és építse be az adatokat. Új script:
  `scripts/research-maintenance.py`; a meglévő órás
  `scripts/research-sync.sh` (amelyet a Hermes órás `v2-research-sync-hourly.sh`
  hív `--enqueue-only` módban) mostantól minden futáskor meghívja
  `--apply`-val, a discovery job berakása után, nem fatálisan (hiba esetén a
  joblánc megmarad). Nem kellett új launchd agent vagy fizetős/trial forrás.
- **1. lépés — lejárt scheduled eredmények automatikus pótlása (óránként):**
  a DB-ben lekérdezi a 3 óránál régebben kezdődött, scheduled, eredmény nélküli
  meccseket (S317 hold nélkül). Ha van ilyen, a LiveScore nyilvános napi
  feedjéből (`prod-cdn-mev-api.livescore.com`, nincs API-kulcs) tölti le a
  szükséges napokat, és csak szigorú feltételekkel fogad el találatot: azonos
  hazai/vendég orientáció, mindkét csapatnév hasonlóság >= 0.82, egyértelmű
  legjobb találat (0.08 haszon), legfeljebb 10 nap eltérés, valamint
  duplikátumvédelem (4 napon belül már lezárt azonos páros esetén nem ír).
  Az eredményt a daemon auditált `PUT /v1/match/{id}/edit` útvonalán
  keresztül rögzíti (observation + provenance + `core.match_result` +
  audit + reverify), stabil idempotency kulccsal. Ha nincs stale meccs, a
  lépés hálózat nélkül, azonnal lefut.
- **2. lépés — Primera Federación napi FlashScore szinkron (naponta egyszer,
  markerrel):** a két csoport FlashScore eredményoldaláról (Obscura
  `--obey-robots fetch`) pótolja az új lezárt eredményeket API-n át, majd a
  még FlashScore statisztikával nem rendelkező lezárt meccsekhez letölti a
  `/summary/stats/?mid=...` oldalt és a `scripts/import-flashscore-stats.py`-val
  importálja az xG-t és csapatstatisztikát. A napi futás egyszer fut
  dátumonként (`~/Library/Logs/FootballAppV2/.research-maint-primera-YYYY-MM-DD.done`),
  így nem terheli feleslegesen a forrást; `--primera-full` opcióval teljes
  szezonos eredményoldal-görgetés is kérhető.
- **Mért ellenőrzés (2026-12-17):**
  - dry-run: 58 lezárt Primera esemény beolvasva a két csoport eredményoldaláról,
    0 figyelmeztetés, 0 hiányzó FlashScore statisztika (a korábban importált
    319/319 megmaradt);
  - apply: 8,1 s alatt lefutott, stale találat 0 (a LiveScore lépés hálózat
    nélkül kihagyva), marker és `~/Library/Logs/FootballAppV2/research-maintenance-last.json`
    elkészült;
  - a `scripts/research-sync.sh --enqueue-only` hívás 0,24 s alatt lefutott,
    berakta a discovery jobot, majd a marker miatt a Primera lépést kihagyta,
    a stale lépés 0 találatot adott;
  - LiveScore feed-kontroll: 2026-12-13-ra 465 lezárt esemény érkezett
    (pl. Arsenal–AFC Bournemouth 4–1, 2026-12-13T14:00Z).
- **Még nyitott:** a többi liga 2026-12-i xG-je (3 858 meccs) és a nem
  Primera-os versenyek hiányzó fixture-jei még nem automatikusak; a mostani
  szelet a stale eredmények széles LiveScore-os lefedését és a Primera
  eredmény/xG/statisztika napi szinkronját zárja. A következő bővítés a
  FlashScore competition-slug/team-map általánosítása lehet további ligákra.

## 24. Több jelentős liga napi FlashScore szinkron (2026-12-17)

- Új általános script: `scripts/flashscore-leagues-sync.py`, konfigurációja
  `scripts/flashscore-leagues.json`. 13 ligát fed: Premier League,
  Championship, League One, La Liga, LaLiga 2, Serie A, Serie B, Bundesliga,
  2. Bundesliga, Ligue 1, Ligue 2, Eredivisie, Primeira Liga.
- Működés: a FlashScore renderelt eredményoldaláról beolvassa a legutóbbi
  lezárt meccseket, a DB csapatnevekhez automatikusan/page-specifikus
  aliasokkal köti (`aliases` a JSON-ban; bizonytalan/eltérő találatnál nem
  ír), pótolja a scheduled sorok eredményét auditált API-edittel, majd a
  FlashScore xG/statisztika nélküli lezárt meccsekhez letölti a
  `/summary/stats/?mid=...` oldalt és a `scripts/import-flashscore-stats.py`-val
  importál. Naponta egyszer fut
  `.research-maint-flashscore-leagues-YYYY-MM-DD.done` markerrel; a
  `scripts/research-maintenance.py` hívja a `scripts/research-sync.sh` órás
  futásából. Kézi backfillhez `--force`, `--full`, `--only key1,key2`.
- **2026-12-17-i backfill:** 359 további lezárt meccs (a 13 ligából) kapott
  FlashScore `fact.match_stats` + `fact.match_team_stats` sort; a teljes
  FlashScore statisztika most **678 meccs** (319 Primera + 359 liga),
  `fact.match_team_stats` **46 102 sor**, audit tábla 678 sor.
- **2026-12-es xG lefedettség a 13 ligában:** 283/300 lezárt meccs (94,3%)
  rendelkezik xG-vel; a maradék 17 főleg néhány korai decemberi meccs, amely
  kívül esett a legutóbbi 29 eseményes eredményoldal-ablakon, valamint
  adateltérés/duplikált fixture sorok (pl. Granada–Girona DB 3–1 vs FS 0–0;
  2. Bundesliga Braunschweig/Karlsruhe duplikátumok; Ligue 2 Rodez–Reims,
  Nantes–Grenoble duplikátumok). Ezeket a script szándékosan nem írja át,
  hanem figyelmeztetésként naplózza.
- **Ellenőrzés:** `research-maintenance.py --apply --skip-stale` a két napi
  marker miatt 0,12 s alatt lefutott, mindkét szinkron `skipped_marker`;
  `footballctl integrity` **OK**, stale 0, failed job 0, breaker 0.
- **Visszaállás:** a FlashScore stats sorok a meglévő
  `scripts/archive/2026-12/rollback-2026-12-17-flashscore-primera-stats.sql`
  scripttel törölhetők (az audit tábla minden FlashScore stats importot
  tartalmaz).

## 25. A maradék 17 decemberi xG-találat zárása (2026-12-17)

- A `scripts/flashscore-leagues-sync.py` új `--since YYYY-MM-DD` opciót kapott
  (csak ettől az UTC-naptól importál stats/xG manifestet), így a korábbi
  ablaton kívüli, legfeljebb 29 eseményes eredményoldal-ablakból kimaradt
  meccsek célzottan pótolhatók voltak `--full --since 2026-12-01` módban.
- **Adattisztítás, ami a 17-ből 2 sort érintett:**
  - `footballctl identity merge-team --via-alias --apply`:
    `TSV Eintracht Braunschweig` → `Braunschweig`, `Karlsruher SC` →
    `Karlsruhe` (2. Bundesliga 2026/27 azonos csapat; a research-ingest
    név-változatból keletkezett 1, illetve 3 meccses duplikátum entitás).
  - `footballctl dedupe pair` 6 ellenőrzött duplikátumra:
    - 2. Bundesliga Braunschweig–Karlsruhe 4–2 duplikátum sor;
    - Ligue 2 Rodez–Reims 2026-12-04 `date_only` placeholder → 2026-12-07-i
      0–1 valódi sor;
    - Ligue 2 Nantes–Grenoble 2026-11-21 placeholder → 2026-11-23-i valódi sor;
    - Ligue 2 Sochaux–Montpellier (női) rossz nemű duplikátum → férfi
      Montpellier-sor (2026-12-14 0–0);
    - Ligue 2 Montpellier–Red Star 2026-10-24-i 0–0 placeholder → 2026-10-26-i
      2–1 valódi sor (LiveScore 20261026 FT);
    - Ligue 2 Reims–Sochaux 2026-10-31-i 0–0 placeholder → 2026-11-02-i
      2–0 valódi sor (LiveScore 20261102 FT).
  - Minden merge/dedupe a `footballctl` saját audit- és archív útján
    (`ops.entity_merge_archive`, `ops.dedupe_archive`, `ops.audit_event`)
    történt; a visszaállítás ezek payloadjaiból lehetséges.
- **Eredményjavítások auditált API-edittel:**
  - Granada–Girona (LaLiga 2, 2026-12-13): a hibás 3–1 research eredmény
    helyett **0–0** (LiveScore event 1811189 FT 0–0, HT 0–0; FlashScore
    LaLiga 2 eredményoldal 0–0). A research forrással keletkezett
    `MATERIAL_SOURCE_CONFLICT`-ot `footballctl resolve-conflict` oldotta fel
    a kézi megfigyelés javára; reverify után `verified_publish`.
  - Karlsruhe–Holstein Kiel (2. Bundesliga, 2026-12-05): a hibás 2–1 helyett
    **0–1** (LiveScore event 1813417 FT 0–1, HT 0–1; FlashScore 0–1).
- **Stats/xG pótlás:** a 17 esetből 2 duplikátum sor törlődött, a maradék
  **15 lezárt meccshez** importálta a script a FlashScore xG-t és
  csapatstatisztikát (11 korai ablakos + 4 vegyes találat).
  Összesítés: `ops.audit_20261217_flashscore_primera_stats` **693 sor**,
  `fact.match_stats` 693 FlashScore xG-s meccs, `fact.match_team_stats`
  **47 122 sor**.
- **2026-12 lefedettség a 13 ligában:** **298/298 (100%)** lezárt meccs
  rendelkezik FlashScore xG-vel (a 300-ból 2 duplikátum fixture törlődött);
  mind a 13 liga 100%-os.
- **Ellenőrzés:** `footballctl integrity` **OK**, stale scheduled 0, failed
  job 0, nyitott breaker 0. A 2026-12-13-i reverify egy korábban meglévő
  unresolved conflictot (Dreams FC–Asante Kotoko SC, ghánai Premier League)
  tett láthatóvá `withheld` gate-ként, ezért a globális withheld 2516 → 2517;
  ez nem ehhez a javításhoz tartozó adat, külön kezelendő.
