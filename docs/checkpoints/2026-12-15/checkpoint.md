# Checkpoint — 2026-12-15

## Induló állapot

- A 2026-12-15-i kiterjedt hibafeltárás
  (`docs/superpowers/plans/2026-12-15-kiterjedt-hibafeltaras-es-javitasi-terv.md`)
  szerint a helyi alapkapu piros volt (dev DB 67 tábla a várt 66 helyett),
  a `footballctl integrity` 232 s-ig futott, az `/v1/ops/status` 30 s után
  timeoutolt, és a FAIL oka nem látszott az ops válaszban.
- Kiinduló üzleti adat nem változott (1 236 262 meccs, 36 feloldatlan
  cross-source duplikátum, 249 lejárt scheduled, 12 függő review, 2 749 withheld).

## Tervezett apró szeletek

- [x] **S1 — Zöld alapkapu.**
  - A `scripts/db-check.sh` a migrációs táblaszámból kizárja a nem migrációs
    `ops.backup_*` és `ops.audit_YYYYMMDD_*` táblákat; a megjegyzés a
    0001–0045 láncra frissült. Az `ops.backup_20261212_s317` nem lett törölve.
  - Új `scripts/check-swift.sh`: ha a `xcode-select` CLT-re mutat, a
    `DEVELOPER_DIR`-t állítja be a meglévő Xcode-ra, és úgy futtatja a Core
    teszteket; a `docs/operations/ci.md` helyi parancsa ezt használja.
- [x] **S2 — Integritás-riport és ops státusz.**
  - A `same_day_pair_groups` S328 előszűrést kapott: naponkénti blokkoló
    kulcsok (fold/token/prefix/initials + csapat-azonosító), a teljes
    `DuplicateMatchRow` csak a ténylegesen jelölt csoportokra töltődik be.
    A találati szám változatlan (1007), a kimenet ugyanaz.
  - Az integritás-lekérdezések `tokio::try_join!`-nal párhuzamosan futnak.
  - Új `integrity::report_fast`: az ops státusz nem futtatja a teljes
    történeti fuzzy review-kereséseket; a kemény verdikt változatlan.
  - Az `OpsIntegrity` válasz és a Swift modell megkapta az
    `unresolved_duplicate_fixture_groups` mezőt, a Swift modell az
    `active_match_refs_without_match` mezőt is; az Üzemeltetés kártya
    megmutatja őket, és a duplikátum-összeg tartalmazza a feloldatlan
    cross-source csoportokat.
  - Az `/v1/ops/status` forrásonkénti kísérlet/breaker lekérdezése nem nyeli
    el többé a DB-hibát (`unwrap_or(0)` / `.ok().flatten()` helyett 500).
  - A footballd pool `max_connections` 8 → 16 a párhuzamos riport miatt.

## Záró eredmény

- `./scripts/check-foundation.sh`: exit 0 (a dev DB 67 táblájából a
  `ops.backup_*` kizárt, így 66 migrációs tábla; teszt-DB üresen indul).
- `./scripts/check.sh`: exit 0 (fmt, teljes clippy `-D warnings`, teljes
  workspace teszt; a teszt-DB a script elején resetelve).
- `./scripts/check-swift.sh`: exit 0, **199 teszt / 32 suite zöld**.
- `xcodebuild test -only-testing:FootballAppTests`: exit 0, **136 teszt zöld**.
- Futó teszt-daemon temp `HOME`-mal: `/v1/ops/status` → 200,
  kb. **2,9 s** (a korábbi 30 s timeout helyett), `verdict=FAIL`,
  `unresolved_duplicate_fixture_groups=36`, `active_match_refs_without_match=0`.
  (A valós daemon még a régi binárissal fut; újraindítás külön üzemeltetési
  lépés.)
- `footballctl integrity --from 2026-09-05 --to 2026-09-05`: ugyanaz a
  kimenet (38 same-day jelzés), a teljes riport továbbra is FAIL a 36
  cross-source duplikátum miatt (ez adatjavítási szelet, S5).
- Fejlesztői megjegyzés: a teljes `core.match` statisztika elavult volt
  (`n_live_tup=297`); egyszeri `ANALYZE core.match` történt a dev DB-n
  (nem adatváltozás). A rendszerlemez-kapacitás miatt a `rust/target/release`
  és a `rust/target/debug/incremental` build-cache törlődött; a nagyobb
  adatbázis- vagy migrációs lépések előtt helyet kell biztosítani.

## Következő döntési pont

1. Az S1–S2 szeletek commitolása (a munkakönyvtárban korábbi, még nem
   commitolt szeletek és nyers dokumentumok is vannak — csak a saját fájlokat
   javasolt stagingelni).
2. Az S3 (időzóna-/ütemezés-szerződés) vagy az S4 (OpenAPI/hibakezelés)
   következik-e; az S3 a `kickoff_at::date` és a `next_refresh_at`
   ellentmondást zárja le.

## Kiegészítés — S3–S4 (2026-12-15)

- [x] **S3 — időzóna és ütemezés.**
  - A `kickoff_at::date` típusú naptári összehasonlítások az integritásban,
    dedupe-ban és match_detail-ben explicit `AT TIME ZONE 'UTC'`-t kaptak.
  - A nap-végpont `next_refresh_at` értéke már a research policy
    `interval_minutes`-éből (360) számolt UTC-éjfélhez igazított slot
    (01:00/07:00/13:00/19:00 Budapest), nem a régi hardcode-olt 14:15… lista.
  - A team/summary végpontok alapértelmezett „ma” napja budapesti naptár
    szerint számol (`today_budapest`).
  - A `footballd` SIGTERM-re is graceful shutdownot végez (launchd leállítás).
- [x] **S4 — API-szerződés és hibakezelés.**
  - Az OpenAPI path-lefedettség **30 → 41**: bekerült a `/v1/model/*` (5) és
    `/v1/kittibot/*` (6) végpont, a model sémákkal; a route- és OpenAPI-tesztek
    frissítve.
  - A model/kittibot handlerek nem szivárogtatják a belső DB-hibát
    (`model_internal`: log + általános magyar üzenet).
- **Futtatott ellenőrzések:** `check-foundation.sh` exit 0; `check.sh` exit 0;
  `check-swift.sh` 199/199; app unit 136/136; temp daemon: `/v1/day/2026-12-15`
  → `next_refresh_at=2026-12-15T12:00:00Z`, 69 meccs; `/openapi.json` → 41 path.

## Kiegészítés — S5 adatrendezés (2026-12-15)

- [x] **36 feloldatlan cross-source duplikátum (2015-08-21…2015-09-20).**
  - Dry-run: `footballctl duplicates-resolve --from 2015-08-01 --to 2015-09-30`
    → 36 jelölt, mind a 2015-ös ablakban.
  - Apply: ugyanaz `--apply`-val → **36 csoport, 36 sor canceledre állítva**
    (`duplicate_placeholder=true`, `ops.audit_event` action
    `duplicate_fixture_cancel`).
- [x] **Ellenőrzés:** UTC-nap szerinti cross-source duplikátum-csoportok száma
  **36 → 0**; `footballctl integrity` → **OK — de ADATHIÁNY**, 0 cross-source
  duplikátum, 0 duplikált kickoff/fixture, 249 lejárt scheduled, 3 572 S317
  hold, 12 függő review, 2 749 withheld gate, 971 azonos-napos jelzés
  (a korábbi 1 007-ből a canceled helyőrzők kikerültek).
  A teljes riport debug binárissal 42,5 s volt; a lassúság már csak a
  teljes történeti fuzzy same-day kereséséé (az ops státusz nem futtatja).
- Megjegyzés: a 2015-ös soroknál a vesztesek között 32 már
  `duplicate_placeholder=true` volt, 4 nem; mind a determinisztikus
  eredmény > ország > UUID szabály szerint veszített, az audit események
  tartalmazzák a győztest és a szabályt.

## Kiegészítés — S6 célzott adatkorrekció (2026-12-15)

- [x] Forrásellenőrzött triage és auditált kézi javítás a 20 konkrétan
  vizsgált, nyitott rekordra (december 14-i 18 scheduled + 2 elavult live).
  - 11 lezárt eredmény: Antigua GFC–Xelajú (2–1), Yangon United–Shan United
    (1–0), Blackburn Rovers U18–Liverpool U18 (0–1), Mesaimeer–Al-Khor
    (0–1), Al Bidda–Al Waab (2–2), Police Tero–Chiangmai United (0–0),
    Teplice–Sparta Praha (3–1), Shooting Stars–Niger Tornadoes (1–0),
    Oțelul–Petrolul (1–0), FTC–Puskás (1–0), Sochaux–Montpellier (0–0).
  - 9 `postponed`: a nyolc 2026-12-14-i Saudi Pro League meccs és a
    Chaves–FC Porto B. Utóbbinál a 0–0 csak a köd miatti, 15. percben
    félbeszakadt állás; végeredmény nem került be.
  - A Mesaimeer–Al-Khor és Al Bidda–Al Waab fixture dátuma 2026-12-11-re
    került; pontos kickoff: 15:30Z és 13:00Z.
  - Mind a 20 PUT `200` választ adott és `manual_match_edit` audit-eseményt
    hozott; az API automatikus reverify-je minden válasznál lefutott.
- [x] Adatellenőrzés: a célrekordokból **11 finished eredménnyel** és **9
  postponed eredmény nélkül**; mind a 20-hoz audit-esemény van. A
  `footballctl integrity --from 2026-12-11 --to 2026-12-14` exit 0,
  verdict **OK — de ADATHIÁNY**; lejárt scheduled **230**, lezárt eredmény
  nélkül 0, feloldatlan cross-source duplikátum 0, árva provenance 0,
  függő review 12, withheld gate 2 749, failed job 0, nyitott breaker 0.
- Nem futott kódteszt: ebben a célzott szeletben csak adatot és dokumentációt
  módosítottunk. Az S6 teljes elfogadási feltétele még nyitott: 230 lejárt
  scheduled rekord maradt, ezek forrásalapú triage-e külön döntési pont.
- Visszaállítás: a manual API auditjában rögzített `before` állapot alapján
  ellentétes, ugyancsak auditált manual szerkesztés; a két áthelyezett
  fixture eredeti kickoffja is az audit `before` mezőjében található.
- Következő döntési pont: a fennmaradó 230 lejárt scheduled sor forrásalapú
  triage-ének folytatása, vagy az S6 feed/3 órás live jelzési kódmunkájának
  külön szelete.


## Kiegészítés — S7 verseny-szivárgás és verseny-alias tisztítás (2026-12-15)

- [x] **Gyökeres okok javítása (S328, S331).**
  - A competition alias lookup többes találatnál már nem választ a legtöbb
    meccses versenyre; csak egyértelmű (1 élő verseny) alias-találatot fogad el.
  - A cross-source híd nem írja át a nap versenyét/szezonját a további új
    meccsekre, és létező más versenyre mutató hídnál nem ír reviewed
    verseny-aliast a túlélőre.
  - Commit: 702190e; új regressziós tesztek: ambiguous_alias_does_not_shadow_canonical_competition,
    bridge_does_not_bleed_competition_into_following_new_matches.
- [x] **Verseny-identitás adatrendezés.**
  - 62 auditált verseny-merge (43 duplikált liga + 5 történelmi/csoport:
    Second Division → League One, First Division → Championship,
    Serie C Girone A/B/C → Serie C + 14 névvariáns/üres szellem-verseny),
    köztük La Liga ← Primera División, MLS ← Major League Soccer,
    PSL ← Premier Soccer League, Liga I ← Superliga, 1. SNL ← Prva Liga,
    Thai League 1 ← Thai League, Saudi League ← Saudi Pro League.
  - 3 verseny-ország javítás (Danish Superliga, Premier League TAI, Japanese J1).
  - 265 elavult, más élő verseny kanonikus nevére mutató reviewed alias
    archivált törlése (ops.audit_20261215_comp_alias_delete).
- [x] **Meccs- és duplikátum-rendezés.**
  - 38 857 rossz versenybe/szezonba sorolt meccs visszahelyezése
    (37 359 az első, 1 498 a második körben; archív
    ops.audit_20261215_comp_move_archive, 13 új szezon).
  - 8 LaLiga 2 → Segunda Federacion - Group 2 meccs, 1 osztrák Bundesliga
    meccs áthelyezése; 12 LaLiga 2 Celta B-meccs átkötése Celta Fortuna
    csapatra.
  - 19 demo forrású szintetikus meccs leállítása; 24 azonos párú 2026/27
    duplikátum leállítása 11 élvonalbeli versenyben; 1 hibás v1 LaLiga2
    fixture (Linares–Colchagua) leállítása; további placeholder
    duplikátumok canceledre állítása duplicates-resolve --apply-jal.
  - 12 duplikált csapat-entitás merge (többek között Deportivo → La Coruna,
    FC Porto → Porto, Celta B/Vigo B → Celta Fortuna, Real Sociedad II →
    Real Sociedad B, Sheffield Wednesday → Sheffield Weds, TSV Hartberg →
    Hartberg, AFC Bournemouth → Bournemouth, Brighton & Hove Albion →
    Brighton, Peterborough United → Peterborough), 6 örökölt merged
    team-rowos meccs átkötése, Hull–Tottenham téves női csapat hivatkozás
    javítása.
- [x] **Ellenőrzés.**
  - 2026/27 aktív meccs/team: La Liga 380/20, Premier League 380/20,
    Primeira Liga 306/18, Ligue 1 306/18, Bundesliga 306/18,
    Eredivisie 306/18, Championship 552/24, League Two 552/24,
    Serie A 380/20, Serie B 380/20, Austrian Bundesliga 95/12.
  - League One 542/24 (10 meccs forrásadathiány), LaLiga 2 437/22
    (Celta Fortuna / B-csapat fixture adathiány).
  - duplicates-resolve globális dry-run: 0 placeholder duplikátum.
  - scripts/check.sh: sikeres (db-reset, fmt, clippy -D warnings, teljes
    workspace teszt, --test-threads=1).
  - footballd debug+obscura újraépítve és telepítve; futó daemon bináris
    sha256 99761b692f7940b2 egyezik; /v1/health 200, /v1/day/2026-12-15 200,
    /v1/competition/<La Liga> 200 (20 csapat, played 13–16).
- [x] **Dokumentáció:** docs/decisions/2026-12-15-verseny-szivargas-es-alias-tisztitas.md
  (okok, változások, archív táblák, visszaállítás, maradékok).
- [ ] **Nyitott következő döntési pont:** a név-alapú, competition.id nélküli
  források ~2 600 maradék név-változati ütközésének (csoport/fázis/lokalizált
  versenynevek) konszolidálása, a Celta Fortuna / League One fixture-adathiány
  pótlása, valamint a tipplap férfi/női csapat-ID forrás-ref rendezése.



## Kiegészítés — S8 verseny-névkonszolidáció (2026-12-15)

- [x] **Csoport-/fázis- és névvariáns versenyek konszolidálása.**
  - 227 további auditált verseny-merge (plan2 138, plan3 58, plan4 31):
    főként csoport-/fázisversenyek a fő verseny alá (Liga 3 csoportok, EFL
    Trophy, UEFA/CONCACAF Nations League csoportok, U21/U19/U17 selejtezők,
    Torneo Federal A, orosz kupa csoportok, AFC elit ágak, CAF csoportok,
    ausztrál bajnokság fázisai, CAF Confed Cup fázisok), valamint névvariáns
    szellem-versenyek (WSL, Serie A Femminile, Schweizer Pokal, Svenska
    Cupen, Emperor Cup, KNVB Beker, Copa Chile, PSL/Premiership, DFB Pokal,
    Elitettan, J.League Cup, NM Cupen, stb.).
  - Hibás minta kiszűrve: AFC U17/AFC U19/afrikai selejtezők nem kerültek a
    UEFA selejtezők alá.
  - 5 verseny-országjavítás (KNVB Beker XX→NL, Coupe de France XX→FR,
    Paraguayan Primera XX→PY, German Cup XX→DE, Cymru Premier GB-SCT→GB-WLS).
- [x] **Meccsáthelyezések.**
  - 193 meccs 12 egyértelműen külön versenybe (Primeira Liga → Campeonato de
    Portugal Prio 31, La Liga/Copa del Rey → Primera Federación 9,
    First League → Second League B 26, Thai League 1 → Thai League 4 17,
    Chinese Super League → Chinese Football League 2 5, Indian Super League →
    I-League 2 6, NCAAM → NCAAW 64, FA Cup → Scottish Cup 18, FA Trophy →
    Northern/Isthmian 12, Persha Liga → Druha Liga 2, Super League GR →
    Super League 2 3).
  - 5 további meccs (Friendlies → Friendlies U21 4, Second League BG → First
    Professional League 1).
  - Archívumok: ops.audit_20261215_competition_merge_plan2/3/4,
    ops.audit_20261215_comp_move_plan3_archive,
    ops.audit_20261215_comp_move_archive_plan4.
- [x] **Ellenőrzés.**
  - Név-alapú competition.id nélküli név-ütközések: 2 643 → 99
    (ops.audit_20261215_nullid_comp_mismatch_v4).
  - Globális duplicates-resolve dry-run: 0 placeholder duplikátum.
  - 2026/27 nagy ligák meccs/team számai változatlanok és rendben: La Liga
    380/20, Premier League 380/20, Primeira Liga 306/18, Ligue 1 306/18,
    Bundesliga 306/18, Eredivisie 306/18, Championship 552/24, League Two
    552/24, Serie A 380/20, Serie B 380/20, Austrian Bundesliga 95/12;
    League One 542/24 és LaLiga 2 437/22 forrásadathiányos.
  - Kódváltozás nem történt; daemon változatlan (sha256 99761b692f7940b2).
- [x] **Dokumentáció:** docs/decisions/2026-12-15-verseny-nev-konszolidacio.md.
- [ ] **Nyitott következő döntési pont:** spanyol Primera Federación /
  Segunda Federación alsóbb osztály csoportkonszolidáció (40 név-ütközés,
  53 csapat a fő versenyben), valamint a LaLiga 2 / League One fixture-
  adathiány és a logóimport idempotencia.


## Kiegészítés — S9 logóimport idempotencia (2026-12-15)

- [x] scripts/import-luukhopman-logos.py: csak olyan csapatokra keres logót,
  amelyeknek még nincs team-logo assetje; explicit ON CONFLICT a
  (entity_kind, entity_id, kind, url) kulcsra.
- [x] python3 -m py_compile és --dry-run: 396 repó fájl, 224 jelölt,
  35 többértelmű kihagyva. Az import nem futott le, mert a fuzzy illesztés
  még tartalmazhat téves találatot (pl. Léchelles → Lech, CF Gandía → izraeli
  liga); fuzzy szigorítás külön döntési pont.
- [x] Megfigyelt forrás-oldali nemi team-ID ütközések: research 282,
  tipplap 77, soccerway 1 (azonos natural_key, eltérő genderű team_identity
  megfigyelések).
- [ ] Következő döntési pont: fuzzy logóillesztés szigorítása / csak egzakt
  egyezés, valamint a forrás team-ID nemi konfliktusok kezelése (linker +
  forrás-ref séma).


## Kiegészítés — S10 egzakt logóimport (2026-12-15)

- [x] scripts/import-luukhopman-logos.py: alapból csak egzakt név-egyezés;
  a fuzzy illesztés csak --include-fuzzy kapcsolóval fut.
- [x] --dry-run: 30 jelölt, 19 261 fuzzy kihagyva, 0 többértelmű.
- [x] Import: 30 új luukhopman team-logo URL-asset (573 → 603; összes
  team-logo asset 7981 → 8011); második dry-run 0 jelölt (idempotens).
  Archív: ops.audit_20261215_logo_import_luukhopman.
- [ ] Következő döntési pont: forrás team-ID nemi konfliktusok (research 282,
  tipplap 77, soccerway 1) és spanyol alsóbb osztályú csoportkonszolidáció.


## Kiegészítés — S11 Primera Federación 2026/27 tisztítás (2026-12-15)

- [x] 7 csapat-entitás merge (Leonesa → Cultural Leonesa, Real Avilés CF és
  Real Aviles Industrial → Real Avilés, Real Madrid B → Real Madrid Castilla,
  Ath Madrid B → Atlético Madrileño, CE Europa → Europa, Gimnàstic →
  Gimnàstic Tarragona).
- [x] 98 meccs csapat-átkötése (ops.audit_20261215_primera_fed_team_relink):
  La Coruna → RC Deportivo Fabril, Real Madrid → Real Madrid Castilla,
  Villarreal → Villarreal B, Águilas Doradas (CO) → CDA Aguilas FC,
  Unión (AR) → Real Unión, Extremadura UD → CD Extremadura 1924,
  Murcia → Real Murcia.
- [x] Primera Division RFEF Group 1/2 (56+48 meccs) beolvasztva a
  Primera Federación fő versenybe; duplicates-resolve 31 placeholder
  duplikátum; azonos hazai-vendég pár szezon-duplikátumokból 35 további
  leállítás (ops.audit_20261215_primera_fed_dup_pair).
- [x] Eredmény: Primera Federación 2026/27 40 csapat (53 → 40), 707 aktív
  meccs (319 finished, 387 scheduled, 1 postponed), 3+ találkozós pár nincs;
  43 pár egyszeri, 332 pár kétszeri. Globális duplicates-resolve dry-run 0.
- [ ] Maradék: 53 fixture adathiány a 760-as teljes szezonhoz; Murcia →
  Real Murcia történelmi merge elhalasztva (158 lehetséges duplikátum);
  spanyol Segunda Federación/Tercera és a többi név-ütközés külön szelet.
- [x] Dokumentáció: docs/decisions/2026-12-15-primera-federacion-csapat-es-duplikatum-tisztitas.md.


## Kiegészítés — S12 további célzott tisztítás (2026-12-15)

- [x] Tottenham téves 0 meccses női duplikátum merge a valódi Tottenham
  Hotspur (női) entitásba (tipplap ref/alias átkerült).
- [x] World Cup U17 Group I/J/K/L üres szellemversenyek merge-e a fő verseny
  alá; a Group I/K/L 2026/27 szezonjaira hivatkozó 18 meccs átmozgatva a fő
  2026/27 szezonra (ops.audit_20261215_worldcup_season_fix).
- [x] CONCACAF Play-In üres szellem-verseny merge a Women's World Cup
  Qualification CONCACAF alá.
- [x] Barrow–Forest Green postponed National League meccs átmozgatva a skót
  azonos nevű verseny alól az angol National League 2026/27 szezonjába.
- [x] Név-alapú competition.id nélküli ütközések: 99 → 49
  (ops.audit_20261215_nullid_comp_mismatch_v5). Globális
  duplicates-resolve dry-run: 0.
- [x] Dokumentáció: docs/decisions/2026-12-15-tovabbi-celzott-tisztitas-s12.md.
- [ ] Maradék 49 túlnyomórészt forrás-hibás vagy nemi eltérésű, szándékosan
  nem mozgatott névpár; a spanyol Segunda Federación/Tercera és a forrás
  team-ID nemi konfliktusok továbbra is nyitottak.


## Kiegészítés — S13 csapat-merge és játékos-spellek (2026-12-15)

- [x] **Kódjavítás:** az identity_merge::merge_team_impl most a
  core.player_team_spell sorokat is kezeli (archív payload, konfliktusos
  spellek eldobása, egyediek átmozgatása a túlélő csapat-entitásra);
  preview/report + footballctl merge-team kimenet új mutatókkal bővült;
  team_merge teszt seed és assertions frissítve.
- [x] **Adatjavítás:** ops.audit_20261215_merged_team_player_spell_fix:
  30 966 merged-away csapatra mutató spell feldolgozva; 30 887 átmozgatva
  élő túlélőre; 79 konfliktus eldobva; 0 merged csapatra mutató spell maradt.
- [x] **Ellenőrzés:** scripts/check.sh exit 0 (db-reset, fmt, clippy -D warnings,
  teljes workspace teszt --test-threads=1, köztük a frissített team_merge
  teszt).
- [x] Dokumentáció: docs/decisions/2026-12-15-csapat-merge-player-spell.md.
- [ ] Következő döntési pont: a spanyol Segunda Federación forrás-ref
  szintű csapat-szétválasztása, a forrás team-ID nemi konfliktusok kezelése,
  valamint a LaLiga 2 / League One / Primera Federación fixture-adathiány.
