# Football App v2

> **Frissítés (2026-12-23, szögletadatok és piac-validáció):** kiszűrtük a Forebet 21 hibás `[0,0]`/vonal nélküli kártya-/szöglet-helyőrzőjét (korábban hamis 0%-ot írtak a riportba), így a valid Forebet + modell összevonásával `cards:4.5:over` és `corners:9.5:over` **121/137 meccsen** ad valószínűséget. Új `GET /v1/report/validation/{date}` és `footballctl market-check --date`: modell-valószínűség-összegek (dupla esély = 2.0), Forebet split/vonal, odds-koherencia és lezárt meccsek `hit`-ellenőrzése; dev DB-n 0 modellhiba, 21 kizárt Forebet-helyőrző, kisebb forrásközi hit-eltérések jelzéssel. Részletek: [checkpoint](docs/checkpoints/2026-12-23/checkpoint.md).

> **Frissítés (2026-12-23, Jelzések az app-ban):** új `GET /v1/signals` és „Jelzések” fül: reggeli, meccs előtti Top 5/10/20 valószínűségi rangsor a nap el nem kezdődött meccseire, Átlag % (saját modell + Forebet) szerint rendezve, piac/kimenet/vonal (pl. Kártyák Over 4.5, Szögletek Over 9.5), minimum %, verseny és dátum szerint szűrhetően; minden sorban modell-, Forebet-, fair piaci % és legjobb odds. Rust fmt/clippy/tesztek zöld (OpenAPI 52), Core 99 XCTest + 226 Swift Testing zöld, `xcodebuild build` zöld, valódi macOS AX-val ellenőrizve. Az XCUITest/app unit runner e környezetben a `com.apple.linkd.autoShortcut` rendszerszolgáltatás hibája miatt nem indult el; a daemon-telepítés még nyitott. Részletek: [checkpoint](docs/checkpoints/2026-12-23/checkpoint.md).

> **Frissítés (2026-12-23, napi részletes áttekintő):** új `GET /v1/report/daily/{date}` és `footballctl daily-report --date YYYY-MM-DD [--out PATH]`: a nap összes meccse + 41 fő `(piac, vonal, kimenet)` tábla a legjobb oddssal, koherens pillanatképből számolt fair piaci %-kal, saját modell %-kal és Forebet %-kal, **Átlag %** szerint csökkenő sorrendben, plusz dinamikus extra szekció; hiány `null`/`–`, lefedettség a fejlécben. A worker 08/12/16 Budapesten (fájl-mtime őrrel) generál HTML-riportot a `~/Library/Application Support/FootballAppV2/reports/` alá. Kapuk: fmt/clippy exit 0, storage+api+worker+footballctl tesztek zöld; dev DB-n 137 meccs / 41 fő + 47 extra tábla / 0,65 s. Az automatikus generálás a daemon újratelepítését követően él. Részletek: [checkpoint](docs/checkpoints/2026-12-23/checkpoint.md).

> **Frissítés (2026-12-23, gólablakok):** új read-only `GET /v1/goal-windows?at&hours&limit` a FootyLab „Best Goal Windows” ötletére: a következő 24 óra meccseinek legvalószínűbb 15 perces gólsávja a két csapat korábbi gólidőzítéséből (csapatonként utolsó 20 esemény-adatos meccs, min. 5 minta, meccsenként egy preferált forrás a dupla-count elkerülésére, nem hosszabbításos meccsek). A Trendek oldal tetején „Legjobb gólablakok” kártya top 3 meccsel (ablak, lift, visszaszámlálás). Tesztek: Rust goal_windows 5 unit + 1 API + openapi 7, clippy exit 0; Swift Core 95 XCTest + 226 Swift Testing, app unit 166 zöld; valódi macOS AX- és képernyőkép-ellenőrzés fixture-ön. Nem ellenőrzött: XCUITest runner (automation timeout), daemon/app telepítés, modell-kalibráció. Részletek: [checkpoint](docs/checkpoints/2026-12-23/checkpoint.md).

> **Frissítés (2026-12-23, trend-tábla kliens):** új „Trendek” fül (`TrendsView`) a `/v1/trends` 8 táblájára: tábla-választó, ranglista magyar sorozat-címkékkel, következő meccsel, mintával (`known/sample`) és sorozat-chip-ekkel, üres/hiba/betöltés állapottal; `HomeView`/`AppFocus` hét fül, UI-fixture `/v1/trends` és új UI-teszt. Core `swift test` 91 XCTest + 226 Swift Testing, app unit 166 zöld; valódi macOS AX-ellenőrzés a fixture-ön (Team A 3× Győzelem, Over 2.5, üres Under 2.5). Az XCUITest runner e környezetben `Timed out while enabling automation mode` hibával állt meg, ezért a teljes UI-suite nem futott. Részletek: [checkpoint](docs/checkpoints/2026-12-23/checkpoint.md).

> **Frissítés (2026-12-23, trend-tábla backend):** új read-only `GET /v1/trends` végpont a FootyLab „Streaks” ötlete alapján: a következő napokban játszó csapatok aktuális sorozatai 8 táblán (`result`, `over25`, `under25`, `btts`, `clean_sheet`, `first_half_goal`, `ht_lead`, `ht_ft`), as-of cutofftal, `known`/`sample` jelzéssel a hiányzó félidő-adatra, verseny-szűrővel és limittel. `cargo test -p football-storage -p football-api` zöld (6 unit + 1 API trends teszt + openapi 7 + storage lib 88); dev DB-n a történet-lekérdezés 1 369 ms → 71,6 ms. A kliens-nézet és a daemon-telepítés még nyitott. Részletek: [checkpoint](docs/checkpoints/2026-12-23/checkpoint.md).

Helyi, macOS-re tervezett futball-adatplatform. A cél nem egy újabb tippoldal, hanem egy **visszakövethető, ellenőrzött és elemzésre alkalmas adatrendszer**, amelyre később predikciós és papíralapú fogadásszimulációs rétegek épülhetnek.

> **Frissítés (2026-12-26, meccsadat-fázisdiagnózis):** élő read-only mérés a `football_v2_dev` DB-n: 1 468 874 kanonikus meccs, 1 443 842 eredménysor, 3 284 919 `match_core` megfigyelés. 187 törölt meccsazonosítóra 1 960 árva provenance maradt, közülük 9 aktív forrásref; auditált, visszajátszható takarítás után mindkét integritási mutató 0. 316 `finished` meccsnek nincs eredménysora, de a kapcsolt forrásmegfigyelések sem tartalmaznak FT/ET eredményt — ez forrásoldali gap, nem materializálási veszteség. A részletes statisztika, keret, esemény, bíró, sérülés és odds adat nem univerzális szolgáltatói képesség, ezért hiánynál nem írunk nullát vagy becsült értéket. Részletek: [checkpoint](docs/checkpoints/2026-12-26/checkpoint.md).

> **Frissítés (2026-12-26, forebet bulk import duplikáció-javítás):** a 09:00-i külső forebet történelmi bulk import (229 524 meccs, 7 200 csapat, 417 verseny) párhuzamos `GB-EN`/`GB-NI` ország-sorokat hozott létre a kanonikus `GB-ENG`/`GB-NIR` mellé, ezért 18 angol/észak-ír liga és 46 senior csapat duplikálódott. Javítás: ország-összevonás (54 entitás, 24 verseny, 208 csapat), a 18 verseny szezonjainak brit szezoncímkézése (9 970 meccs) és merge-elése a kanonikus versenyekbe, 46 csapat-merge, 37 `dedupe fixtures` merge; `canonical_country_code` GB-EN/GB-NI leképezés + 0061 CHECK migráció. Ellenőrzés: domain teszt 3 passed, `db-check.sh` OK, `/v1/competitions?date=2026-12-26` 51 verseny / 0 név+ország duplikátum. Nyitva: 244 pending review, 21 kockázatos fixture-pár, alias-variáns csapatok. Részletek: [checkpoint](docs/checkpoints/2026-12-26/checkpoint.md).
>
> **Frissítés (2026-12-26, adat-helyreállítás + labor-védelem + Best of változatok):** a 2026-12-25-i „nem hivatkozott” megfigyelés-tisztítás törölte a `match_odds` sorokat (548 436), ezért a napi labor 0 mintát mért. Visszatöltés a `backups/archive-20261225/observation-unreferenced.csv.gz` fájlból: **548 030 sor** (548 795 `match_odds` összesen, 09-29 – 12-26); utána a 2026-12-26-i labor újra futott (v1 **11 920 minta / 1 822 meccs**) és a Best of szelvény-történet újraíródott. Új védők: 0 mintás labor és 0 napos Best of nem ír felül és nem töröl (`EmptySampleError` / `EmptyBestOfError`, worker `warn` + 60 perces újrapróbálkozás). A kar-verdikt a 51 karra Šidák-korrigált (`Z = 3,03`). Új `kitty-bot best-of --variants` mérés: v1 17 napon 5 láb +40,2% (11,8% siker), 3 láb +67,0% (64,7%), 1 láb −1,9% — kis minta, jelölés. Kapuk: `cargo test -p football-kittybot` 44 passed, fmt exit 0, daemon telepítve. Részletek: [checkpoint](docs/checkpoints/2026-12-26/checkpoint.md), [terv](docs/superpowers/plans/2026-12-26-modell-es-kitti-bot-kovetkezo-szeletek.md).
>
> **Frissítés (2026-12-25, Forebet-illeszkedés automatizálva + nyomvonal):** a 6 függő forebet csapat-review forrás-bizonyítékkal jóváhagyva (Académica Coimbra, Ostia Mare, Bali United Pusam, Benghazi Al Jadida, Cardiff Met, Willem II Tilburg → reviewed alias + `forebet:<id>` ref). Új automatikus napi audit a worker sweepjében (`forebet_audit::run_day`): ellenőrzi a linkelést, a `date_only`/canceled sort, a függő csapat-review-kat és a `match_insight.forebet` meglétét; a napi képet az új `ops.forebet_alignment_log` (0060), a problémákat `ops.issue` (`forebet_alignment`, `identity_review`) és `ops.audit_event` rögzíti, megszűnéskor a jel lezárul. Új: `footballctl forebet-audit [--date --apply --json]`, `GET /v1/ops/forebet-audit`, `docs/operations/forebet-alignment.md`. Mért: 12-25 1121 rekord / 131 problémás (108 hiányzó insight, 3 canceled, 21 date_only, 0 unlinked, 0 függő review), 12-24 1056 / 182. Kapuk: `cargo test --workspace` **1134 passed / 0 failed**, fmt/clippy exit 0; migráció 0060 a test és dev DB-n; `footballd`/`footballctl` telepítve. A sweep páronkénti név-normalizálását előre számolt `VariantCtx`-re cseréltük (a hétvégi napokon a worker tick percig állt; most a 8 napos dedupe sweep + 2 napos forebet audit ~12s). Részletek: [checkpoint](docs/checkpoints/2026-12-25/checkpoint.md), [forebet-illeszkedés](docs/operations/forebet-alignment.md).

> **Frissítés (2026-12-25, teljes adatrendszer-katalógus + napi naplózás + API):** új `ops.data_catalog_log` tábla (0059) és ország → verseny → szezon szintű katalógus: `footballctl data-catalog [--apply]` (alapból dry-run, `--apply` idempotens napi naplózás) és `GET /v1/ops/data-catalog` + `GET /v1/ops/data-catalog/issues` (ops token, szűrők ország/verseny/dátum/hibatípus). Mért állapot: **171 ország, 1 067 verseny, 5 000+ szezon, 1 234 667 meccs**, hiányok: eredmény 392, `date_only` kezdés nélkül 12 777, lejárt scheduled 861, withheld 2 543, odds 961 983, csapatstat 1 192 087, esemény 1 181 694, duplikátum-gyanú 0; 1 238 naplózott sor. Kapuk: `cargo test --workspace` **1119 passed / 0 failed**, fmt/clippy exit 0; migráció a test és dev DB-n; `footballd`/`footballctl` telepítve (pid 54233). Részletek: [checkpoint](docs/checkpoints/2026-12-22/checkpoint.md), [operatív útmutató](docs/operations/data-catalog.md).
> **Frissítés (2026-12-24, névváriáns dedupe automatizálása):** a `tick.rs::auto_dedupe_day` most a `dedupe variants --allow-loose --cross-competition` CLI-vel azonos szabályokkal és túlélő-választással fut ±1 napos ablakban a napi research job után (`AutoMergeMode::LooseVariantCrossCompetition`), így a keresztverseny + névváriáns + `date_only` cross-day duplikátumok automatikusan összevonódnak, `ops.dedupe_archive` audittal. Új TDD integrációs teszt zöld; `cargo test --workspace` **1128 passed / 0 failed**, `footballd` telepítve (pid 12069). Részletek: [checkpoint](docs/checkpoints/2026-12-22/checkpoint.md).

> **Frissítés (2026-12-24, statsinfo 502 diagnózis + duplikátumok újravizsgálata):** a statsinfo.co korábbi HTTP 502-e átmeneti upstream/CloudFront hiba volt — mind a 7 nap feedje most HTTP 200, `statsinfo-import` 0 új sort talál (a statsinfo adatok már teljesek). A jelzett duplikált meccsek három gyökérre vezethetők vissza és mind javítva: (1) 12-24 jordán `Al-Jazeera–Al-Arabi` vs `Al Jazeera Amman–Al Arabi Irbid` (2 entitás-merge + dedupe pair), (2) 12-23/24 albán `FC Dinamo City–Tirana` vs `KF Tirana` (entitás-merge + dedupe pair), (3) 12-01…12-14 névváriáns duplikátumok (`dedupe variants --allow-loose --cross-competition --apply`: **55 merge**). Ellenőrzés: 24 napos variants + same-day dry-run 0 maradék, `dedupe fixtures` 0, 30 napos `integrity` minden duplikátum-mutató 0, `reverify` 16 napra **7660 meccs / 0 hiba**. Részletek: [checkpoint](docs/checkpoints/2026-12-22/checkpoint.md).

> **Frissítés (2026-12-24, képességkatalógus + képesség-alapú összehangolás, uf-mcp):** elkészült a [forrás-képesség katalógus](docs/operations/forras-kepesseg-katalogus.md) (forrásonként × adatcsoportonként pontosan mi mit ad, milyen korláttal, kik a tartalékok), feltérképezve a tegnapi `uf-mcp` rendszer két kimeneti csatornáját. A `match_detail.rs` odds-összeállítása képesség-alapúra váltott (metaadat: `verified > market_count > captured_at`, értékek: **minden forrás quote-jainak összefogása**) → a kijelzésben 5213-ről **10 152 piac-meccs kombinációra** nőtt a lefedettség; a `research-odds-import` bekötötte a `raw/odds-DATE.json` (`uf-mcp`/tipplap/DraftKings/BetExplorer) feedet is (**989 meccs / 13 256 quote**, 31 bookmaker). Kapuk: `fmt`/`clippy`/`cargo test --workspace` **1125 passed / 0 failed**, új integrációs + 3 unit teszt zöld, read-only képesség-fedettség riport: `scripts/archive/2026-12/verify-2026-12-24-capability-coverage.sql`. Részletek: [checkpoint](docs/checkpoints/2026-12-22/checkpoint.md).

> **Frissítés (2026-12-24, napi részletes meccsadatok összerakási hibái javítva):** a `player_import` és `incident_import` fájlszűrői szintén kizárták a `_ls`/`_fb` research detail fájlokat (`_espn`, ill. `_fm`/`_espn` csak). Javítás után `player-import --apply` 12-01..12-24: **2755 játékos / 27 623 lineup / 218 139 játékos-stat / 1418 lövés**, `incident-import --apply`: **1583 meccs / 16 509 esemény**; a 12-18..24-es JSON→DB hiány `events`, `shotmap`, `team_statistics`, `referee` blokkokra **0**-ra esett, `match_lineups` 347→415, `match_player_stats` 290→355, `match_shots` 11→49, `match_incidents` 1545→1558. Maradék 29 üres ESPN keret, 1 `team_id`-nélküli játékosstat, 1 weather (forrás-oldali). A `Provisional` odds-trust állapot nem trust-policy bug: a független bookmakerek 0.0 toleranciájú záróárai eltérnek. Részletek: [checkpoint](docs/checkpoints/2026-12-22/checkpoint.md).

> **Frissítés (2026-12-24, odds/statisztika összerakási hibák javítva):** a forrás→kanonikus lánc átvizsgálása 3 valódi bugot talált (az MCP/Hermes kereső nem adatpótló útvonal): a `team-stats-import` `_espn`/`_fm`-re korlátozott fájlszűrője kizárta a `_ls`/`_fb` `groups` statisztikákat (105 meccs; javítás után 402 meccs / 17 810 stat sor, 12-01..12-24), új `research-odds-import` CLI pótolja a 226 `_ls`/`_fb` `odds.markets` blokkot (**2885 auditált `fact.odds_quote`**, 1x2/BTTS/DC/OU), a `trust.rs` bookmaker-preferenciája pedig `LiveScore`/`Forebet` fallbackgel bővült, így ezek az árak eljutnak a trust/gate kiértékelésbe is. A fennmaradó hiány forrás-oldali: tipplap napi odds 12-24-re 2834 sorból 14 meccs, statsinfo.co feed HTTP 502. Részletek és forrástérkép: [checkpoint](docs/checkpoints/2026-12-22/checkpoint.md).

> **Frissítés (2026-12-24, `Chaves II` + `Lusitano Évora 1911` kontextusjavítás):** a v1 `v1t-163` `Campeonato de Portugal Prio 2026/27`-es 24 meccse auditáltan átkerült a `Chaves` főcsapatról a `Chaves II` (GD Chaves B) entitásra (külső források: SportyTrader/DiadeJogo/FootyStats/BadB Stats; `chaves-ii-cdp-relink-2026-12-24`, rollback szkripttel). A `Lusitano Ginasio Clube` beolvadt a `Lusitano Évora 1911` entitásba (14 meccs, 4 alias, 3 ref, 20 játékos-spell, `eldobva 0`), majd 7 dedupe merge rendezte a ±1–2 napos v1/research átfedéseket. Eredmény: a 2026/27-es Campeonato de Portugal Prio-ban `Chaves` 0 / `Chaves II` 24 meccs, `Lusitano Évora 1911` 213 meccs; `dedupe fixtures` dry-run 0, `integrity-check match-refs` 0, `reverify` 36 napra **19 639 meccs / 0 hiba**. Részletek: [checkpoint](docs/checkpoints/2026-12-22/checkpoint.md).

> **Frissítés (2026-12-24, kódbugok + az elmúlt hét teljességi javításai):** két kódbug javítva TDD-vel — a research `competition.round` numerikus séma-driftje (`de_string_or_number_opt`, 2 elhalt discovery job oka) és a `result-fill` feltétel nélküli 0:0-tiltása (most ≥2 független forrás URL-jével igazolt 0:0 írható). Adatjavítások: 3 forebet review approve (pending 3→0), 3 azonos klub merge (`Medeama SC`→`Medeama`, `Al Ahli Doha`→`Al-Ahli`, `Shamal`→`Al-Shamal`), 12 db 11-29-i + 1 db 12-20-i lejárt `scheduled` meccs eredmény-pótlása több forrással igazoltan, 2 `postponed` + 1 cross-day cancel státuszjavítás, 2 failed research job requeue (failed 2→0). Az elmúlt 7 nap teljessége: **2204/2204 research uid kanonikus meccsel linkelve (0 hiányzó)**, 5 offline információ-import dry-run 0 írt sor, lezárt eredmény nélküli meccs 0; a maradék 20 lejárt `scheduled` sor `S317_unresolved_result` hold alatt. Részletek és rollback-ok: [checkpoint](docs/checkpoints/2026-12-22/checkpoint.md).

> **Frissítés (2026-12-24, `Beveren` / `KSK Beveren` szétválasztás):** a `Beveren` entitás 1995–2007-es történelmi KSK Beveren meccsei auditáltan átkerültek a `KSK Beveren` entitásra (`scripts/archive/2026-12/corrections-2026-12-23-beveren-ksk-split.sql`, policy `beveren-ksk-split-2026-12-23`, 332 audit sor): 321 Belgian Pro League + 5 fd `Belgian Pro League` megfigyelésű Challenger sor csapat/verseny/szezon relink, 2 mellékcsatolt fd megfigyelés 10 provenance sorának áthelyezése, a 2005-01-15-i `Club Brugge–Beveren` eredmény 0:1 → 3:1 javítása és a szennyező v1 `Excelsior Virton–Beveren` 0:1 Challenger megfigyelés külön kanonikus sorra leválasztása, `v1t-4735` ref pótlása. Eredmény: `Beveren` **1076 → 751**, `KSK Beveren` **1065 → 1355**, a 7 valódi direct meccs megmaradt; `dedupe fixtures --from 1995-01-01 --to 2007-12-31 --apply` **36 merge**, utána dry-run 0; `reverify` 328 érintett napra **44 749 meccs / 0 hiba**; `integrity-check match-refs` 0; globális `integrity --json` exit 0, 0 hard-fail (66 stale scheduled, 2541 withheld, 42 same-day csoport). Rollback: `scripts/archive/2026-12/rollback-2026-12-23-beveren-ksk-split.sql` + `ops.dedupe_archive`. Nyitott külön szelet: Ghána `Medeama`/`Medeama SC`, katari név-szétválások és a 9 db 11-29-i elavult exact `scheduled` sor. Részletek: [checkpoint](docs/checkpoints/2026-12-22/checkpoint.md).

> **Frissítés (2026-12-23, belga footballdata/v1 csapat-merge-ek + dedupe):** a 2026-12-23-i elemzés 6 azonos klub párjának 7 áldozat entitása auditáltan beolvadt a javasolt túlélőbe (`Aalst`→`Eendracht Aalst`, `Germinal`→`Beerschot VAC`, `Lokeren`+`Sporting Lokeren`→`Lokeren Oost-Vlaanderen`, `Standard`→`Standard Liège`, `KFC Lommel`→`Lommel`, `Molenbeek`→`RWD Molenbeek`; 7 `identity merge-team --via-alias --apply`, 7 új `reviewed/import` alias, `eldobva 0`), majd `dedupe fixtures --from 1958-01-01 --to 2027-12-31 --apply` 231 merge (229 biztonságos + 2 S319b dátumon-átnyúló Halmstad–Benfica 2000-09-13/14 és 09-27/28). Eredmény: `core.match` **1 234 803 → 1 234 572** (−231; kanonikus 1 227 492), `ops.dedupe_archive` **49 053 → 49 284** (+231), `ops.entity_merge_archive` **2 621 → 2 628** (+7), áldozatra mutató hivatkozás 0; `dedupe fixtures` dry-run újra 0 csoport; `reverify` 1256 érintett napra **197 509 meccs / 0 hiba**; `integrity-check match-refs` 0; globális `integrity --json` exit 0, 0 hard-fail (49 stale scheduled, 2541 withheld, 42 same-day csoport). Nyitott külön szelet: a `Beveren`/`KSK Beveren` szétválasztása, valamint a ghánai `Medeama`/`Medeama SC` és katari név-szétválások + a 9 db 11-29-i elavult exact `scheduled` sor. Részletek: [checkpoint](docs/checkpoints/2026-12-22/checkpoint.md).

> **Frissítés (2026-12-23, belga footballdata/v1 csapat-szétválás elemzése):** read-only elemzés a 2026-11-17-i `footballdata` (rövid nevek, football-data.co.uk slugok) és a 2026-12-06-i `v1-import` (hosszú nevek, `v1t-*`) réteg között; adatváltozás nem történt. Eredmény: 6 egyértelmű azonos klub pár (`Aalst`↔`Eendracht Aalst`, `Germinal`↔`Beerschot VAC`, `Lokeren`+`Sporting Lokeren`↔`Lokeren Oost-Vlaanderen`, `Standard`↔`Standard Liège`, `Lommel`↔`KFC Lommel`, `RWD Molenbeek`↔`Molenbeek`; rendre 16/16, 157/157, 62/61, 66/66, 16/16, 6/6 shared date/azonos eredmény) merge-jelölt; a `Beveren`↔`KSK Beveren` nem merge: a `Beveren` entitás a KSK Beveren (1995–2007) és a Waasland-Beveren (2007–2027) meccseit keveri, 2007–2010 között 7 direct meccs igazolja a két külön csapatot. Külön klub: `Eendracht Aalst Lede`, `Lutlommel`, `Daring Club Molenbeek`, `Jeunesse Molenbeek`, `Beerschot VA`. Következő döntési pont: a 6 merge külön auditált szeletben (`identity merge-team --via-alias --apply`, majd `dedupe fixtures`, `reverify`, `integrity`) és a `Beveren` szétválasztása külön nagyobb szelet. Részletek: [checkpoint](docs/checkpoints/2026-12-22/checkpoint.md).

> **Frissítés (2026-12-23, maradék 32 cross-day `date_only` placeholder cancel):** a 2026-12-22-i két placeholder-cancel után maradt 32 cross-day `date_only` placeholdert (12 AFCON 11-15, 2 Paraguay, 2 Ecuador, 1 Liga Portugal 2, 5 Qatar Stars League, 2 Ghána, 1 PSL, 3 12-06, 3 12-20, 1 Eerste Divisie) auditáltan cancelálta a `scripts/archive/2026-12/2026-12-23-dateonly-crossday-remaining-cancel.sql`: 32 sor `canceled` + `duplicate_placeholder=true`, 32 `duplicate_fixture_cancel` audit (`batch=dateonly-crossday-remaining-2026-12-23`, `old_row` + `winner_id` + `dday` + policy), ebből 28 lejátszott exact párra (dday −7…+2) és 4 jelenlegi/jövőbeli exact párra (12-08/12-23 `postponed`, 12-23 `scheduled`; dday +3). Bizonyíték: DB exact párok + külső források (Flashscore/PredictStats/WorldFootball, BTFStats/telefootball, The South African). Eredmény: `core.match` 1 234 803 (változatlan), cross-day `date_only` placeholder találat 0, `reverify` 9 érintett napra **3997 meccs / 0 hiba**, `dedupe fixtures --from 2026-11-01 --to 2026-12-23` dry-run 0 csoport, `integrity` ugyanarra az ablakra exit 0 (`OK — de ADATHIÁNY`, 0/0/0 hard-fail, 49 stale scheduled, 2536 withheld), `integrity-check match-refs` 0. Nyitott külön döntési pont: a belga footballdata/v1 csapat-szétválás szélesebb köre, valamint a ghánai `Medeama`/`Medeama SC` és katari név-szétválások + a 9 db 11-29-i elavult exact `scheduled` sor. Rollback: `scripts/archive/2026-12/rollback-2026-12-23-dateonly-crossday-remaining-cancel.sql`. Részletek: [checkpoint](docs/checkpoints/2026-12-22/checkpoint.md).

> **Frissítés (2026-12-23, re-ingest utáni Ciprus/Gabon javítások):** a reggeli research re-ingest 175 új entitást és 110 új meccset hozott (kezdeti SQL hard-fail 0/0/0, failed job 0), ebből 5 kimaradt forebet fixture pótlódott, pending review 0. **Ciprus:** 5 csapat-merge (`Ypsonas`, `Krasava`, `Krasava Ypsonas` → `Krasava Ypsonas FC`; `Aris` → `Aris Limassol`; `Karmiotissa Pano Polemidion` → `Karmiotissa`) és `1st Division` → `Cyprus League` verseny-merge (32 meccs, survivor 105 meccs / 1 szezon), 6 review approve + 1 reject (`tipplap mainz`). **Gabon:** `Championnat National D1` → `Championnat: Division 1` (2 meccs, survivor a dedupe-ok után 34 meccs / 1 szezon) és `Lozo Sport FC` → `Lozo` csapat-merge; a `US Oyem` forebet csapat téves `Oyem AC` kötését auditált relink javította (`US Oyem` reviewed alias + `research:forebet:13227` ref a `Union Sportive d'Oyem` entitáson, `scripts/archive/2026-12/corrections-2026-12-23-gabon-oyem-lozo.sql`, rollback szkripttel), majd 2 Gabon fixture `dedupe pair`. Eredmény: `core.match` **1 234 803**, aktív entitás **155 202**, `ops.dedupe_archive` **49 053**, `ops.entity_merge_archive` **2 621**, pending review **0**; `reverify` 140 érintett napra 0 hiba, `dedupe fixtures` dry-run 0 pár (140 napra is), `integrity` 2026-08-28…12-23 exit 0 / 0/0/0 hard-fail (50 stale scheduled, 2536 withheld), SQL hard-fail 0/0/0, `integrity-check match-refs` 0. A párhuzamos `feat/kitti-labor-backtest` és a WIP SQL érintetlen.

> **Frissítés (2026-12-22, teljes rendszerellenőrzés + bughunt):** a Forebet-integráció utáni első teljes napi ciklus lefutott: a research automatikus discovery/catchup/szinkron frissítette a napokat, a kanonikus meccsszám 12-20 **663**, 12-21 **113**, 12-22 **91**, 12-23 **25**; a `fact.match_insight.forebet` lefedettség 12-20 540/663, 12-21 75/113, 12-22 **78/91** (12-23 0/25, forebet még nincs a fájlban). A forebet-származású research UID-k 12-20…12-22 mind kanonizálva (0 hiányzó). A live API füstteszt zöld (`/v1/health` 4 ms; `/v1/day/2026-12-22` 85 publikálható meccs a 91-ből — 6 `date_only` scheduled eredmény nélkül S317 szerint rejtve; `/v1/match/{id}` adja az `insight.forebet` blokkot; search/team/ops 200), a launchd daemon (pid 917) és a SwiftUI app (pid 420) fut. **Javítva:** (1) Al Hilal Al Sudani két entitása + napi ismétlődő review (RW ghost → SD merge `--via-alias --apply`-jal, pending review 3 → 2, a maradék kettő nem forebet); (2) a 09:14-i catchup által újranyitott duplikátum gyökere a linker S318 `skip_ref` blokkja volt, amely `context_matches`-szel az országot is összevetette (RW kontextus vs SD ref → ref kihagyva → create-on-miss). A javítás után a `skip_ref` csak nem/korosztály/ág eltérésre lép, az ország-ütközést továbbra is a S259 `force_review` kezeli; 2 új linker-teszt (javítás előtt piros, utána zöld), linker suite 23/23; a frissített `footballd`/`footballctl` telepítve (`*.bak-20261222-0919`), az új catchup-2026-12-18 lefutás igazolta: nincs új entitás, a `forebet:7533` ref az SD entitáson, pending review 2, failed job 0. **Nyitott adatminőségi hibák** (külön szelet): FAR Rabat/AS FAR + CAF Confederations Cup duplikátum (12-19), PL2 U23s vs U21 duplikátumok (21 név × 2 entitás, 4 duplikált fixture), árva `Italian Supercoppa` verseny (0 meccs), valamint a globális `integrity`/`ops/status` FAIL 434 történelmi (1994–2014) duplikátum-csoport miatt (a napi ablakok zöldek). Kapuk: fmt/clippy exit 0, `cargo test --workspace` **1048 passed / 0 failed**, `check-foundation.sh` exit 0 (`db-reset.sh` után `db-check.sh` dev+test OK), `check-swift.sh` 226 teszt/36 suite zöld. Részletek: [checkpoint](docs/checkpoints/2026-12-22/checkpoint.md).

> **Frissítés (2026-12-22, same-day review 3 nyitott döntési pontja):** a 2 kockázatos dátumon-átnyúló fixture-pár külső forrással igazoltan összevonva (MAFCO 2:1 Mighty Wanderers 12-19; AmaZulu 1:0 Kruger United 12-20, elhalasztott meccs újraütemezve); 4 téves S86 híd-pending alias elutasítva (`Brito`←`Farense`, `Lokeren`←`KV Oostende`/`Verbroedering Geel`, `Lokeren Oost-Vlaanderen`←`KSV Temse`); 6 szinonima-entitás auditáltan összevonva (`Anderlecht II`←`RSCA Futures`, `KRC Genk II`←`Genk U23`, `SSU Poli Timişoara`←`ASU Politehnica Timisoara`, `Metaloglobus Bucharest`←`FC Metaloglobus Bucuresti`, `Qəbələ`←`FK Qabala`, `CSM Resita`←`CSM Reşiţa`) + `Genk U23` senior kontextusjavítás, majd 59 meccsmerge (56 `dedupe fixtures` + 3 `dedupe pair`). Eredmény: `core.match` **1 234 752 → 1 234 693**, aktív entitás **155 059 → 155 053**, SQL hard-fail **0/0/0**, 47 napra `reverify` 23 032 meccs 0 hiba, `integrity` exit 0 (2026-ra 0 same-instant / 0 same-day, 36 stale scheduled, 2536 withheld). Nyitott: a belga footballdata/v1 csapat-szétválás szélesebb köre. Rollback: `scripts/archive/2026-12/rollback-2026-12-22-pending-alias-reject.sql`, `rollback-2026-12-22-genk-u23-context-fix.sql`, valamint az `ops.dedupe_archive` / `ops.entity_merge_archive`. Részletek: [checkpoint](docs/checkpoints/2026-12-22/checkpoint.md).

> **Frissítés (2026-12-22, same-day review bezárása):** a globális `dedupe same-day` 55 csoportjából 42 false positive, 13 valódi pár (3 belga 2011/2013, 2 ír Mervue, 2 japán Tokushima, 6 2026-os név-variáns) auditáltan javítva: 8 `identity merge-team --via-alias --apply` (Mervue, Tokushima, Beerschot, Neftçi, Tomislav, Chindia Targoviste, Concordia, Brito), 14 `dedupe pair` (13 same-day + a Neftçi 11-01 után előkerült azonos-pillanatú duplikátum), a 3 belga sor visszahelyezve a `Belgian Pro League` alá (`2026-12-22-belgian-bleed-revert.sql`), a 2016-08-27-i Emperor Cup Tokushima–Tokushima önmaga elleni sor ellenfele auditáltan `FC Tokushima` (akkori FC Tokushima Celeste; `2026-12-22-tokushima-celeste-relink.sql`). Eredmény: `core.match` **1 234 766 → 1 234 752**, aktív entitás **155 067 → 155 059**, same-day csoport **55 → 42**, a 13 érintett napra `reverify` 6308 meccs 0 hiba, `integrity` 4 ablakra exit 0 (0/0/0 hard-fail; 2026-ra 38 stale scheduled, 2536 withheld), `dedupe fixtures` dry-run 0 biztonságos / 2 meglévő kockázatos pár. A `dedupe.rs` forebet `COALESCE` javítás a telepített `footballd`/`footballctl` binárisokban benne van (`footballctl` sha256 `6ead9438…`, `footballd` 10:44-es build `0873ddf0…`). Nyitott külön döntési pont: a belga footballdata/v1 csapat-szétválás szélesebb köre és a 6 merge után előkerült eltérő ellenfél-entitású átfedések. Rollback: `scripts/archive/2026-12/rollback-2026-12-22-belgian-bleed-revert.sql`, `rollback-2026-12-22-tokushima-celeste-relink.sql`, valamint az `ops.dedupe_archive` / `ops.entity_merge_archive` sorok. Részletek: [checkpoint](docs/checkpoints/2026-12-22/checkpoint.md).

> **Frissítés (2026-12-22, az ellenőrzés 5 nyitott pontjának javítása):** a fenti nyitott pontok mind lezárva auditált adatjavítással: **(F2)** FAR Rabat/AS FAR + CAF Confederations Cup — `AS FAR` LY→MA és `Ahly Cairo` XX→EG kontextus, `merge-team --via-alias --apply` (`FAR Rabat`, `Al Ahly`), `CAF Confederations Cup` → `CAF Confederation Cup` (`merge-competition --force --apply`), 2 `dedupe pair`; **(F3)** PL2/PL Cup U23s→U21 — 22 kontextus-javítás (senior→youth), 51 `merge-team --via-alias --apply`, 11 `dedupe pair`, a 11 érintett forebet blokk visszaállítva az archívumból, a `dedupe.rs` merge mostantól `COALESCE`-szal viszi át a forebet blokkot (új regressziós teszt); **(F4)** árva `Italian Supercoppa` → `Super Cup` (`merge-competition --force --apply`, 0 meccs); **(F5)** 435 történelmi duplikátum `dedupe pair` (434 exact 1994–2014 + 1 MLS 2023-09-04, survivor mindenhol a refes/helyes sor, Hearts–Rangers 1-1 és Inter Miami–LAFC 1-3 forrás-ellenőrzéssel); **(slow statement)** `entities_by_normalized_name` UNION-os átírás + 0054 index, 657,9 ms → 0,118 ms. Eredmény: `core.match` 1 235 214 → **1 234 766**, globális `footballctl integrity` **OK — de ADATHIÁNY** (0/0 hard-fail, 55 nem blokkoló same-day review-jelzés mind 2026-10-ig, 0 db 2026-12-ben, 68 stale scheduled, 2535 withheld, 2 review, 0 failed job), `/v1/ops/status` verdict OK, `reverify` 12-18…12-23: 1935 meccs, 0 hiba; a naplóban a kickstart után 0 slow statement. Új binárisok telepítve (`*.bak-20261222-1005`, footballd `926fa2ca…`, footballctl `6ead9438…`, pid 34618); 0054 migráció a test (54) és dev DB-n. Kapuk: fmt/clippy exit 0, `cargo test --workspace` **1055 passed / 0 failed**, `check-foundation.sh` exit 0. Részletek: [checkpoint](docs/checkpoints/2026-12-22/checkpoint.md).

> **Frissítés (2026-12-21, Forebet integráció):** a Forebet (forebet.db, read-only) adatai a FootballResearch `api/v1` JSON-jain át bekerültek a v2 research forrásába: napi meccslefedettség + részletes pre-match (`forebet` blokk: 10 piac előrejelzés/valószínűség/coef, forma, H2H, tabella, overall stats, trendek, sérültek, intro; plusz hiánypótlás a meglévő forma/H2H/sérült/tabella/esemény/időjárás/venue szekciókba) és eredmények/hits; a forebet nem odds-forrás. Research napi sorok: 12-18 238, 12-19 865, 12-20 680, 12-21 114, 12-22 92. v2 kanonikus meccsszám: 12-18 **220** (144→220), 12-19 **836** (533→836), 12-20 **664** (403→664), 12-21 **112** (74→112), 12-22 **90** (26→90); minden forebet-only meccs kanonikus (0 hiányzó), a forebet-csapatok review-queue-ja **0** (51 névvariáns approve, 7 új entitás approve-create, 2 U23 átkötve az U21-hez a PL2 U21 kontextusban); `fact.match_insight.forebet`: 162/704/540/75/79 meccs naponta (12-18…12-22). 5+1 v1 `date_only` placeholder duplikátum a meglévő `dedupe variants --allow-loose --cross-competition --apply`-jal merge-elve; `integrity` 12-18…12-22: **OK — de ADATHIÁNY** (12-22 OK; 0 cross-source/azonos-napi/azonos-pillanat duplikátum). A kliens meccs-részletezőjében a Pre-match szekció „Forebet előrejelzés” kártyát mutat (forrás/rögzítés, „Nem ellenőrzött előrejelzés”, kezdés utáni figyelmeztetés, talált/nem talált + tényleges érték); a frissített `footballd`/`footballctl` a launchd daemonba telepítve (sha256 `7cf534cc…` / `d788c14f…`, backup `*.bak-20261221-*`), a live API `/v1/match/{id}` ad `insight.forebet`-et, és a valódi macOS app képernyőn ellenőrizve (Chinland FC–Shan United, Pre-match → Forebet kártya). Részletek: [design](docs/superpowers/specs/2026-12-21-forebet-research-integracio-design.md), [terv](docs/superpowers/plans/2026-12-21-forebet-research-integracio.md), [checkpoint](docs/checkpoints/2026-12-21/checkpoint.md), [üzemeltetés](docs/operations/research-source.md).

> **Frissítés (2026-12-15):** a kiterjedt hibafeltárás és javítási terv lezárta az S1–S5 szeleteket. A helyi alapkapu (`check-foundation.sh`), a teljes Rust kapu (`check.sh`), a Swift Core (199 teszt) és az app unit tesztek (136 teszt) zöldek. Az `/v1/ops/status` 30 s timeout helyett kb. 2,9 s alatt válaszol, és megmutatja a `FAIL` okát; az OpenAPI 41 útvonalat dokumentál; a `next_refresh_at` a research policy valós 360 perces sávjaiból számol. A 36 feloldatlan 2015-ös cross-source duplikátum auditáltan canceledre került (`duplicates-resolve --apply`), így a `footballctl integrity` **OK — de ADATHIÁNY** (249 lejárt scheduled, 3 572 S317 hold, 12 függő review, 2 749 withheld gate, 0 cross-source duplikátum). A nyers audit-artefaktumok a nem követett `data/archive/` alá kerültek; a munkakönyvtár tiszta, a részletek a [checkpointban](docs/checkpoints/2026-12-15/checkpoint.md) és a [javítási tervben](docs/superpowers/plans/2026-12-15-kiterjedt-hibafeltaras-es-javitasi-terv.md).

> **Frissítés (2026-12-15, S6 célzott adatkorrekció):** 20 forrásellenőrzött rekord auditálva javítva: 11 végeredmény rögzítve, 9 meccs `postponed` státuszba került; két katari fixture kezdése december 11-re pontosítva. A 12-11…12-14 célablak `footballctl integrity` verdiktje **OK — de ADATHIÁNY**; 230 lejárt scheduled, 3 572 S317 hold, 12 review és 2 749 withheld maradt. Az S6 további nyitott sorai külön döntési pontot igényelnek. Részletek a [checkpointban](docs/checkpoints/2026-12-15/checkpoint.md).

> **Állapot (2026-11-29):** a kanonikus adatbázis **287 664 meccs**, **307 383 lezárt meccs** (0 lezárt eredmény nélkül); **withheld 8, duplikált fixture 0, árva provenance 0, feloldatlan konfliktus 0**, `footballctl integrity` → `OK — de ADATHIÁNY`. A v1 gap-fill most 1993–2026-ra teljes (11 korábbi és 11 újabb liga; kétkörös bootstrap, forrás-ellenőrzött fixture- és eredményrevíziókkal, minden módosítás auditálva). Az identitás ékezet- és GB-alrégió-toleráns. A napi worker-daemon (launchd, `hu.bandi86.football.v2`) a repó buildjével fut (S31d-ben újratelepítve), a SwiftUI kliens **173/173 Core + 116/116 app** tesztje zöld, a VoiceOver-címkék közös, tesztelt forrásból jönnek. Kész a kapulánc, az observáció-vezérelt kanonikus út, az Elo/odds/statisztika adapterek, a Versenyek/Csapatok oldal, a meccs-részletező, az Üzemeltetés nézet integritás-kártyája, az automatizált XCUITest UI-harness, a GitHub Actions CI (S32b–S32c, első teljes zöld futás: `44733358476`), a nap-végpont API↔Swift kontrakt, a teljes OpenAPI-dokumentum (`GET /openapi.json`) az app-szintű Tab-sorrend (S34: felső navigáció → fejléc → szűrők → kártyák, saját fókuszgyűrűvel, 7/7 UI-teszttel) a helyi AI-réteg (S35: `football-ai` crate, `footballctl ai search|ask`, Magnitude gemma 4 + helyi SearXNG) és a Tipplap-adapter liga-lefedettségének bővítése (S36a: 16 → 42 ligacím, a daemon újratelepítése után élesben 4 → 29 oddsos meccs a mai napon, 19 verseny, 17 nyitott identitás-review-val), valamint a napon belüli frissítés (S36b: 360 perces refresh-sávok a schedulerből; tipplap napi 5 kérés a 8-as keretből, élesben a slot-00 már lefutott) és a forrás-összehangolás első lépése (S37: v1-referencia felmérése + terv `docs/superpowers/plans/2026-11-20-forras-osszehangolas.md`, valamint az országkód-ekvivalencia javítása az identitás-kontextusban) és a meccs-szintű forrás-híd + név-variáns linkelés (S37b: a forrás-observáció a meglévő kanonikus meccshez linkel, ha csak a csapatnév variáns — `Újpest` / `Újpest FC` nem hoz második meccset; 320 teszt zöld), valamint a név-variáns duplikátumok felismerése és merge-elése (S37c: `footballctl dedupe variants --date … --apply`, szigorú név- és kickoff-szabállyal; a mai napon 9 duplikátum megszüntetve 131 → 122 meccsre, odds-veszteség nélkül, összesen 79 archív merge; 323 teszt zöld), valamint a football-research helyi JSON API bekötése (S38: `local_file` forrás, create-on-miss identitás, napi envelope + odds-detail fájlok; élesben 285 research meccs, a napi meccsszám 122 → 311, oddsos meccsek 29 → 163, publikált feed 46 → 95, a keletkező 22 pontos duplikátumot a dedupe motor merge-elte, az automatikus napi dedupe-pass már a research job után fut, a napi feed 95 meccs / 64 oddsos / 54 verseny, `integrity` OK; a daemon az új binárissal fut; a versenynevek kanonizálva (S38b: brit hazai nemzetek aliasai, szponzor-szuffix nélküli névhasználat, INT-fallback), továbbá az app teljes vizuális újratervezése (S39: „éjféli stadion” design-rendszer — OLED-fekete alap, borostyán hangsúly, eredménytábla-tipográfia, új meccs-részletező hero + statisztika-párbaj + odds-mátrix + ellenőrzési sáv felépítéssel, csapatmonogram-címer fallbackkel; 8/8 UI teszt, köztük a gazdag részletező szakaszait ellenőrző új teszt)valamint a csapatlogók és a maradék nézetek design-átvétele (S40: az `ops.asset` alapú logó-import két forrásból, 566 logó-sor, a `/v1/teams` végpont 60 s → 0,19 s optimalizálás, a Versenyek/Csapatok/Üzemeltetés nézet közös design-összetevőkkel); nyitott: a tényleges VoiceOver-felolvasás (emberi fül kell hozzá), a Tab-kör kiterjesztése a natív menükre/naptár-popoverre/részletezőre, valamint a soccerway JS dayPicker.

> **Frissítés (2026-12-12):** a visszatérő meccs-duplikátumok és elveszett eredmények gyökér-okait zártuk le: a research liga-ország nélküli csapatai már a kanonikus verseny országát kapják identitás-kontextusként (a spanyol/mexikói Guadalajara-ütközés megszűnt), a hiányzó ESPN-ref nem blokkolja a név-variáns linket, a v1 `date_only` helyőrzők nem jelennek meg rossz napon, és a napi feed név-alapon is deduplikál (eltérő eredmény esetén nem). Mért: a teljes research-audit után a 10-01…12-15 ablak integritása **OK — de ADATHIÁNY** (feloldatlan cross-source 0), a 12-12-i feed 749 sor / 0 névpár-duplikátum, a review-queue 2886 → 123, a globális withheld 2859 (túlnyomórészt történelmi eredményhiány), a Cruz Azul–Guadalajara lezárt 2–1; 79 azonos csapatentitás merge-elve, 521 női csapat kontextusa javítva, több mint 200 szétesett/duplikált meccs auditáltan összevonva. Részletek: [checkpoint](docs/checkpoints/2026-12-12/checkpoint.md), [döntés](docs/decisions/2026-12-12-meccs-duplikatum-es-eredmeny-gyoker.md).

> **Frissítés (2026-12-12, S317):** a francia Ligue 1 csoport 12 sora helyett **5** (a női Première Ligue meccsei már a saját női versenyükben vannak), a napi feed **0 date_only** helyőrzőt ad (csak eredményes lejátszott sor maradhat), az „Idő nélkül” chip megszűnt. Gyökér: 9 hibás verseny-alias („Première Ligue” → férfi Ligue 1, „Serie C” → Serie A stb.), a semleges INT ország miatt kikapcsolt ország-szűrés, valamint a női „Première Ligue” fel nem ismert kontextusa. Javítva: 9 alias törölve, 2 női verseny-entitás összevonva, 15 női csapat-entitás konszolidálva, 61 rossz nemű sorból 20 merge + 1 átrendelés + 40 visszatartás, 247 szigorú duplikátum merge, 612 date_only helyőrző cancel. Ellenőrzés: 12-12 **628 meccs / 0 date_only / 0 névpár**, integritás **OK — de ADATHIÁNY**. A korábbi lejárt/nyitott esetekből **103 eredmény + 47 státusz** bizonyítékból pótolva; a valóban eredmény nélküli **3572** sor nem hamis „postponed”, hanem `S317_unresolved_result` hold + `withheld` gate, ezért a napi feed nem mutatja nyitottként. Részletek: [checkpoint](docs/checkpoints/2026-12-12/checkpoint.md).

> **Frissítés (2026-12-13, S318):** a női/férfi csapat-összekeveredés gyökere a linker volt: az aktív forrás-ref (tipplap/footballdata slug) nem ellenőrizte a nem/korosztály/ág kontextust, ezért a férfi Granada/Manchester City/Everton ref női ligában is linkelt. Javítva: a ref csak egyező kontextussal linkel, a `(női)` marker bekerült az exact-name kulcsok közé, a rossz „Women's Serie A” alias törölve, a 4 WSL-entitás egybevonva. Adat: 12-13 15 sorból 5 merge + 9 átrendelés + 1 hold; december 21 sorból 8 merge + 9 átrendelés + 4 hold; a maradék 132 főleg NCAAW visszatartva. A 2026-07…2027-02 ablakban a nem-holdolt vegyes sorok száma **0**. App: 12-13 **482** meccs (open_past 2, missing_result 0), 12-12 **628**. Részletek: [checkpoint](docs/checkpoints/2026-12-12/checkpoint.md).

> **Frissítés (2026-12-13, S319):** verseny-szennyezés és tablázat-javítás: 1029 meccs átsorolva forrás-név+ország alapján (La Liga ← Primera Federación 118, Bundesliga ← 3. Liga 37, Primeira Liga ← Campeonato 383, Serie A ← Serie C 175, FA Cup ← Southern 159, 1. Division ← 3. Division 155). Eredmény: La Liga **62 → 20**, Bundesliga **22 → 18**, osztrák Bundesliga **23 → 12** csapat; a férfi Bundesligába került női meccs a Frauen-Bundesligába, a Dortmund-logó javítva (hiányzó asset törölve, a létező fe/77 megy). A 12-12-i open_past 34 → **1** (102 sor S319_unresolved_status hold). Meccs-adat: új ESPN detail adapter + import → decemberre **15 133 lineup** és **779 statisztika** (Dortmund–Augsburg: 40 lineup); a player-stats/shots továbbra is részleges. Integritás **OK — de ADATHIÁNY**. Részletek: [checkpoint](docs/checkpoints/2026-12-12/checkpoint.md).

> **Frissítés (2026-12-13, S321):** ingyenes xgtables/Understat archívum integrálva: **401 048 shot / 15 935 meccs / 6 325 játékos** a 2017/18–2025/26 öt elitligájából, xG-vel, 0–100 koordinátával és játékosnévvel (az API `/shots` már ezt adja). Forrás: `ops.source` `understat`, Understat-attribúcióval. Nincs fizetős API/API-kulcs/scraping; a Sportmonks élő xG és a predictable.world fizetős, ezért kihagyva. A napi ESPN player-import automatizálva (08:00, tegnapi nap). Nyitott: a csapat-xG a statisztika-panelben még nem jelenik meg (a shotok xG-je igen). Részletek: [checkpoint](docs/checkpoints/2026-12-12/checkpoint.md).

> **Frissítés (2026-12-13, S322):** a csapat-xG is bekerült: **15 932 xG-sor** a `fact.match_stats`-ba `understat` forrással, és a `match_detail` mezőnként coalesce-olja az xG-t bármely forrásból, miközben a shots/fouls a teljes statisztika-sorból jön (research → footballdata → understat preferencia). Ellenőrizve: Arsenal–Leicester 27/6 shot + 2.54329/1.46495 xG; Empoli–Verona 0.934289/1.54465 xG. Ingyenes adat, nincs API-kulcs/scraping. Részletek: [checkpoint](docs/checkpoints/2026-12-12/checkpoint.md).

> **Frissítés (2026-12-13, S323):** női entitás-konszolidáció és review-tisztítás: **139 női csapat-entitás** összevonva, **79 szigorú** és **105 `date_only` + 102 azonos-napos** duplikátum lezárva (globális azonos-napos 0), **63 pontos review** jóváhagyva (158 → **95** függő, emberi döntés), a 2001-es BL-döntő eredménye 1:1 + 5:4 büntetők. A 2026-os ablak integritása **OK — de ADATHIÁNY**. Részletek: [checkpoint](docs/checkpoints/2026-12-12/checkpoint.md).

> **Frissítés (2026-12-13, S324):** review-tisztítás: 13 sor lezárva (7 pontos névvariáns link, 6 téves külföldi jelzés elutasítva; Grazer AK XX-duplikátum merge-elve), majd 9 további generikus klub-szuffix egyezés jóváhagyva. A függő review **95 → 73** (52 fuzzy, 19 többjelölt, 2 bizonytalan országú); a lista exportálva: `~/.local/share/opencode/files/docs/football-app-v2-review-2026-12-13.csv`. Az integritás továbbra is **OK — de ADATHIÁNY**. Részletek: [checkpoint](docs/checkpoints/2026-12-12/checkpoint.md).

> **Frissítés (2026-12-13, S325):** további review-tisztítás ország-kontextussal: 8 U17 XX-duplikátum (Argentina, Brazil, Japan, Mali, Morocco, Senegal, Spain, Venezuela) összevonva, 9 ország-ütközéses sor a forrás-meccs versenye alapján linkelve (Al Ahli SA, Aris GR, Excelsior NL, Independiente AR, Las Palmas ES, Mirandés ES, Rangers GB, River Plate AR, Sol de América PY), 2 ázsiai klub (Al Jazira, Al Wahda) az AE-entitásra. A függő review **73 → 54** (52 fuzzy, 2 bizonytalan országú); az export frissítve. Integritás **OK — de ADATHIÁNY**. Részletek: [checkpoint](docs/checkpoints/2026-12-12/checkpoint.md).

> **Frissítés (2026-12-13, S326):** a review további tisztítása: 12 ugyanaz-a-klub névvariáns linkelve (Beerschot, Brackley Town, Cape Verde, Enosis, FC Jazz, Kyoto Sangyo, Golden Arrows, Pershore Town, RB Bragantino női, San Pedro, Svay Rieng, Young Boys II), 16 egyértelműen külön korosztály/tartalék/válogatott sor elutasítva, majd 9 további ugyanaz-a-klub variáns (Bohemians 1905, PFC CSKA Sofia II, CA Defensores de Belgrano, FC Reipas Lahti old, Rad Beograd, Shanghai Port, Ried, Talleres Remedios, Las Palmas ES). A függő review **158 → 17** (15 fuzzy + 2 bizonytalan országú); a 17-es lista exportálva. Integritás **OK — de ADATHIÁNY**. Részletek: [checkpoint](docs/checkpoints/2026-12-12/checkpoint.md).

> **Frissítés (2026-12-13, S327):** a review-queue **lezárva (17 → 0)**. Forrás-bizonyítékkal linkelve: Marsa FC → Marsa (MT; UEFA 1971/72, 0:6 Juventus), FC Ararat → Ararat (AM; BEK 1974/75, Viking 0:2), Ireland (W) → Republic of Ireland (W), China U20 (W) → China PR U20 (női). 13 sor elutasítva (más klub / más korosztály / történelmi entitás). Nyitott adathiányok külön szeletre: 2026-os U20 női VB (5 meccs) hiányzik a kanonikus táblából, 2 historikus v1-meccs nem materializálódott, `Ararat` vs `Ararat Yerevan` duplikátum-gyanú eltérő 2026-os dátumokkal. Integritás **OK — de ADATHIÁNY**. Részletek: [checkpoint](docs/checkpoints/2026-12-13/checkpoint.md).

> **Frissítés (2026-12-07):** a fenti állapotsor 2026-11-29-i, az azótai szeleteket a legutóbbi [checkpoint](docs/checkpoints/2026-12-07/checkpoint.md) rögzíti. Mért DB-állapot: **761 821 meccs**, **747 514 eredmény**, **373 051 odds-sor**, **12 156 csapat**; `integrity` kemény hibái 0 (duplikátum/árva provenance/azonos pillanat), de adathiány mutatja a lejárt scheduled és lezárt eredmény nélküli sorokat. A kanonikus kapu (`cargo test --workspace`, `clippy`, `check-foundation.sh`) zöld; a SwiftUI kliens újraépítve és telepítve. A v1-import és a ref nélküli historikus sorok külön, folyamatban lévő szeletek.

## Mi ez a projekt?

A v2 egy helyi, egygépes rendszer:

- **Rust daemon** végzi az adatgyűjtést, identitásfeloldást, ellenőrzést, ütemezést és a helyi API-t;
- **PostgreSQL** tárolja a kanonikus adatokat és az üzleti állapotot;
- **nyers, tömörített objektumtár** őrzi a forrásbizonyítékokat;
- **natív SwiftUI kliens** jeleníti meg a napi listát, meccseket, csapatokat, játékosokat és az üzemeltetési állapotot.

Minden megjelenített tény visszavezethető forráshoz és rögzítési időhöz. A hiányzó adat nem jelenik meg nullaként, a bizonytalan identitás nem kerül automatikus összevonásra, és a napi lista csak a publikálási kapun átjutott elemeket mutatja ellenőrzöttként.

## Alapelvek

- Nyers forrásadat előbb, kanonikus érték csak utána.
- Forrásidentitás és belső kanonikus identitás külön kezelve.
- Aliasok kontextussal, bizonytalan egyezés emberi review-val.
- Mezőszintű provenance és konfliktuskezelés.
- Többrétegű, L0–L8 ellenőrzési lánc a publikálás előtt.
- Csak `verified_publish` elem kerül alapértelmezésben a napi listára.
- Hiányzó eredményt a felhasználó a kliensben is felvehet — de csak ops tokennel,
  indoklással, nyers bizonyítékkal és auditáltan: [kézi adatbevitel](docs/operations/manual-entry.md).
- Minden számítás as-of; nincs jövőbeli információból származó look-ahead.
- Valódi pénzes fogadás és fogadóiroda-integráció nem része a rendszernek.
- Az ügynökök csak korlátozott, naplózott és visszafordítható műveleteket hajthatnak végre önállóan.

## Architektúra

```text
SwiftUI macOS kliens
        |
        v
localhost API (tokenes, csak 127.0.0.1)
        |
        v
Rust daemon
  |-- ingest: forrásadapterek, rate limit, retry
  |-- identity: aliasok, jelöltek, visszafordítható döntések
  |-- verification: szabálymotor és publikálási kapu
  |-- worker: ütemezett feladatok, lefedettség
  `-- storage: repository-k, SQL, objektumtár
        |
        +--> PostgreSQL
        `--> tömörített, tartalom-azonosítós nyers objektumtár
```

A részletes döntéseket a [rendszertervezési specifikáció](docs/superpowers/specs/2026-11-09-football-app-v2-design.md) tartalmazza.

## Tervezési dokumentumok

- [Rendszertervezési specifikáció](docs/superpowers/specs/2026-11-09-football-app-v2-design.md)
- [Ellenőrzött napi lista backend — megvalósítási terv](docs/superpowers/plans/2026-11-09-v2-verified-daily-list-backend.md)

A teljes program több önálló tervre bomlik: backend alap, SwiftUI kliens, teljes identitás- és forráskezelés, meccsközpont, live, predikció, papírszimuláció és autonóm üzemeltetés.

## Projekt- és ügynökszabályok

Minden emberi és AI közreműködőre az [AGENTS.md](AGENTS.md) szabályai érvényesek. Ott találhatók a kötelező olvasási sorrend, a repository- és dokumentációstruktúra, a lassú haladási és megállási pontok, a migrációs, adatvédelmi, tesztelési és git-szabályok.

A projekt tudása a repóban él, nem egy külső profilban:

- [`.dsh/skills/`](.dsh/skills/) — a DSH (és bármely más ágens-motor) automatikusan katalógusba veszi:
  `football-app-v2` (szelet-folyamat, kapu-lánc, adat-szabályok), `swiftui-macos-client`,
  `rust-workspace-backend`.
- [`agents/`](agents/README.md) — a projekt-specifikus szerepkártyák (`lead`, `rust-backend`,
  `swiftui-client`, `data-ops`, `researcher`, `verifier`) a dispatch- és handoff-protokollal.
  Alapelv: builder ≠ verifier, diszjunkt írási hatókör, „kész” csak futtatott bizonyítékkal.

## Tervezett repository-szerkezet

```text
apps/FootballApp/       SwiftUI macOS kliens (nézetek)
apps/FootballAppCore/   kliens-üzleti logika (Swift Package, tesztelt)
apps/FootballAppUITests/ XCUITest akadálymentességi/viselkedési tesztek
rust/
  crates/               domain, storage, ingest, verification, api, worker
  bins/                 footballd, footballctl
db/migrations/          ellenőrzött PostgreSQL migrációk
tests/fixtures/         parser-, integrációs és UI-fixture-ök (tests/fixtures/ui)
.dsh/skills/            projekt-specifikus skillek (automatikus katalógus)
agents/                 szerepkártyák és handoff-protokoll
docs/                   specifikációk és üzemeltetési dokumentáció
scripts/                helyi fejlesztői és ellenőrző scriptek
```

## Fejlesztői előfeltételek

- macOS
- Rust stable, `rustfmt` és `clippy`
- PostgreSQL 18 vagy újabb
- teljes Xcode a SwiftUI kliens fázisához
- SQLx CLI a migrációkhoz és a későbbi fordítás idejű SQL-ellenőrzéshez

A Rust verziót a [`rust-toolchain.toml`](rust-toolchain.toml) rögzíti.

## Helyi környezet

A backend már futtatható (a `footballd` daemon és a `footballctl` CLI; lásd a [helyi fejlesztési útmutatót](docs/operations/local-development.md)). A SwiftUI kliens natív macOS app: a `./scripts/install-football-app.sh` lefordítja és a `~/Applications/FootballApp.app`-be teszi, a `./scripts/add-football-app-to-dock.sh` pedig hozzáadja a Dock-hoz. A napi read-only ellenőrzés (tegnapi integritás, mai adat, egyéb hibák): `./scripts/daily-check.sh`. A környezeti változók mintája:

```bash
cp .env.example .env
```

A `.env` fájl helyi titkokat tartalmazhat, ezért verziókövetésbe nem kerül.

Rust ellenőrzése:

```bash
rustc --version
cargo --version
rustfmt --version
cargo clippy --version
```

## Kliens (SwiftUI) ellenőrzése

Az Xcode-projekt generált (XcodeGen), ezért előbb:

```bash
cd apps && xcodegen generate && cd ..
```

Fordítás és unit-tesztek (a `DEVELOPER_DIR` kötelező, mert az `xcode-select` a CommandLineTools-ra mutat):

```bash
cd apps/FootballAppCore && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test && cd ../..
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test \
    -project apps/FootballApp.xcodeproj -scheme FootballApp -destination 'platform=macOS'
```

Automatizált UI-tesztek (determinisztikus fixture-szerverrel, futó daemon nélkül):

```bash
./scripts/run-ui-tests.sh
```

A UI-harness a VoiceOver által is használt akadálymentességi címkéket, a billentyűparancsokat
és a betöltött/üres/offline állapotokat ellenőrzi; részletek a
[`docs/operations/ui-accessibility-checklist.md`](docs/operations/ui-accessibility-checklist.md) fájlban.

A futó kliens olvasásához/vezérléséhez (Accessibility-engedéllyel):

```bash
swift scripts/ax-press.swift FootballApp --list        # AX-fa: gombok, kártyacímkék
swift scripts/ax-press.swift FootballApp "Következő nap"  # AXPress, emberi kattintással egyenértékű
swift scripts/ax-key.swift FootballApp tab             # Tab/nyíl/Return/Escape a futó appnak
swift scripts/ax-probe.swift FootballApp match.card     # AX-elemek szűrve, szerep + érték
./scripts/app-window-shot.sh /tmp/ablak.png            # a futó ablak PNG-mentése
```

## Continuous integration

A `.github/workflows/ci.yml` két párhuzamos feladatot futtat pushra és pull requestre:

- **Rust** (`ubuntu-latest`): PostgreSQL 18 szerviz, migrációk a dev és a teszt adatbázisra,
  `./scripts/check-foundation.sh`, `cargo test --workspace -- --test-threads=1`,
  `cargo clippy --workspace --all-targets -- -D warnings`, `cargo build -p footballd -p footballctl --features obscura`.
- **Swift** (`macos-latest`): Xcode kiválasztása, `xcodegen`, `swift test --package-path apps/FootballAppCore`,
  majd `xcodebuild test … -only-testing:FootballAppTests`.

Az `FootballAppUITests` harness szándékosan nem fut CI-ben: macOS-en Accessibility/TCC engedély és futó ablak
kell hozzá; helyben a `./scripts/run-ui-tests.sh` futtatja.

## API↔kliens kontrakt

A `tests/fixtures/contract/day-response.json` a `GET /v1/day/{date}` válasz kanonikus alakja.
Két oldal méri ugyanahhoz a fájlhoz:

- `rust/crates/api/tests/day_contract.rs` — a Rust `DayResponse` szerializációja pontosan ezt adja-e;
- `apps/FootballAppCore/Tests/FootballAppCoreTests/DayContractTests.swift` — a Swift DTO-k
  ugyanezt a payloadot hiánytalanul dekódolják-e.

Mezőátnevezés vagy típusváltás így nem tud csendben elcsúszni a két oldal között.

## OpenAPI

A teljes HTTP-szerződés a **`GET /openapi.json`** útvonalon olvasható (OpenAPI 3.1, token nélkül — séma, nem adat).
A dokumentum `utoipa` derive-okból **fordítás időben** épül: a handlerek `#[utoipa::path(...)]`, a válasz- és
sor-típusok `utoipa::ToSchema` annotációt kapnak, ezért a leírás nem tud csendben elszakadni a szerializált
mezőktől, és nincs generált artifact a repóban.

A szerződést tesztek őrzik (`rust/crates/api/tests/openapi.rs`): mind a 12 dokumentált útvonal valóban routol
(ellenőrzött negatív kontrollal), minden `$ref` feloldható, a `DayResponse`/`DayMatch` séma mezői pontosan a
`tests/fixtures/contract/day-response.json` kulcsai, a bearer séma deklarálva van, és a `GET /openapi.json`
token nélkül 200-at ad. A döntés és indoklása: [docs/decisions/2026-11-20-openapi.md](docs/decisions/2026-11-20-openapi.md).

## Helyi AI (S35)

A háttérfeladatokhoz (keresés, forrás-ellenőrzés, későbbi napi összefoglaló) a gép
**helyi** AI-stackje használható; sem külső API, sem kulcs nem kell hozzá:

- **Magnitude** (OpenAI-kompatibilis Chat Completions): `http://127.0.0.1:10100/inference/v1`,
  aktív modell a gemma 4 E4B Artemis (Q4_0);
- **SearXNG** (helyi metakereső, JSON): `http://127.0.0.1:8888/search?q=…&format=json`.

A `football-ai` crate egy tool-call hurokban köti össze őket: a modell `web_search`
hívást kérhet, a hívás a SearXNG-t kérdezi, és a válasz mellett a felhasznált
forrás-URL-eket is visszaadja. CLI-ból, adatbázis nélkül:

```bash
footballctl ai search "Debrecen Paks mérkőzés" --limit 6
footballctl ai ask "Mikor játssza a Debrecen a Paks elleni következő mérkőzését?" --max-steps 2
```

A végpontok felülírhatók a `FOOTBALL_AI_MAGNITUDE_URL`, `FOOTBALL_AI_MODEL`,
`FOOTBALL_AI_SEARXNG_URL`, `FOOTBALL_AI_TIMEOUT_SECS`, `FOOTBALL_AI_MAX_TOOL_STEPS`
és `FOOTBALL_AI_REASONING_EFFORT` változókkal; a default mindegyiknél a fenti lokális cím.
A 16 GB-os M4-en a kisebb `lfm3-1.7b:gguf:q4-qat` modell a megbízható
(`FOOTBALL_AI_REASONING_EFFORT=none` — különben a reasoning modell a választokenjeit
használja el); döntés: [docs/decisions/2026-11-26-helyi-modell-memoria.md](docs/decisions/2026-11-26-helyi-modell-memoria.md).
A keresési találatokat a `football-ai` szűri: felnőtt/spam domainek, hibás
URL-ek, keresési zaj és a kérdéshez nem kapcsolódó eredmények nem kerülnek
a modellhez vagy a forráslistába.

A worker-oldali háttér-job bekötése külön szelet. Részletek:
[docs/decisions/2026-11-20-local-ai.md](docs/decisions/2026-11-20-local-ai.md).

## Adatvédelem és közzététel

Ez egy nyilvános repó. Ne kerüljön bele:

- valódi jelszó, API-kulcs, cookie vagy hozzáférési token;
- nyers forrás-payload vagy licencelt adatbázis-export;
- személyes adat vagy helyi géphez kötött titok.

A nyers adatok, a helyi `.env`, a runtime tokenek, a játékos-adatbázisok és a privát munkajegyzetek a [`.gitignore`](.gitignore) fájlban ki vannak zárva.

## Roadmap

1. Alapozás: repository, eszközlánc, migrációs fegyelem.
2. Identitás, forrásrögzítés, ellenőrzési szabályok és publikálási kapu.
3. Megbízható napi lista, meccs-, csapat- és játékosoldal.
4. Live eseménykövetés.
5. Predikciós szerződés, kalibráció és mérés.
6. Papírportfóliók és szelvénykészítés.
7. Korlátozott autonómiájú ügynökök és fejlett üzemeltetés.
