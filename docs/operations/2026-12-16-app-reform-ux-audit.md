# Főoldal és inspector UX-audit / redesign (2026-12-16)

## Kiindulás és minta
A Football Manager 27 / modern sportadat-appok (FotMob, Sofascore) közös tanulsága:
- **egy képernyő = egy fő történet**: bal oldalon a böngészhető lista, jobb oldalon
  a kijelölt elem részletes kontextusa;
- a részletek nem modális ablakokban nyílnak, hanem **ugyanabban a jobb oldali
  panelben navigálnak** (meccs → csapat → verseny → meccs), visszaúttal;
- a widgetek egységesek: minden kártya egy kérdésre válaszol (mikor? kik? mi az
  esély? mi a forma? mi történt? mi hiányzik?);
- a felső sáv a navigációé, a tartalom a listáé és az inspectoré.

## Mi volt jó a jelenlegi főoldalon
- bal lista / jobb részletező kiosztás már megvolt széles ablakban;
- napi KPI-sáv, érdekességek, értékjelölt szűrő, kompakt/kártyás nézet;
- a meccs-részletező 10 szekciója és az Elemzés/Összefüggések tartalom gazdag;
- a keresés, kedvencek, összecsukható ligák jó alapot adnak.

## Mi zavaró / mi hiányzott
- a csapat- és versenyhivatkozások a meccs-részletezőből **modális sheetet**
  nyitottak, elveszítve a bal oldali listát és a kontextust;
- a jobb panel üres állapota csak ennyi volt: „Válassz meccset”;
- nem volt navigációs útvonal (honnan jöttem, hogyan megyek vissza);
- a jobb panel egyetlen nézetet mutatott, nem tudott csapatot/versenyt váltani;
- a meccs-részletező hosszú volt, de az Elemzés már külön szekcióba került.

## Új működés (most beépítve)
- **Inspector stack** a jobb oldali panelen:
  - `match → team / competition / match` célpontok,
  - a meccs-részletező csapat-, verseny- és meccslinkjei nem sheetet nyitnak,
    hanem a panelen belül navigálnak;
  - vissza gomb (⌘[), útvonal-felirat (pl. „Meccs / Csapat”), bezárás;
  - a `TeamSheet` és `CompetitionSheet` beágyazható módban (`embedded`) fut,
    saját fejléc/keret nélkül, ugyanazokkal az adatokkal és fülökkel;
  - a bal oldali lista kijelölése megmarad, a jobb panel vált.
- **Üres állapot** magyarázattal: válassz meccset, a részletezőből csapatra és
  versenyre is ugorhatsz.

## Következő widget-ötletek (a minta alapján, későbbi szeletekre)
1. Csapat-adatlap a jobb panelen widget-rácsban: forma, következő 3 meccs,
   Elo-trend, hazai/idegen mérleg, keret, sérülések.
2. Verseny-adatlap: tabella + következő forduló + legnagyobb value-jelek.
3. Meccs-kártyán közvetlen csapat/liga link (kattintható címer/név), hogy a
   listából is lehessen váltani.
4. Panel összecsukható szekciói és „kedvenc widgetek” beállítás.
5. Kanonikus piac-nevek egységesítése az odds-mátrixban (dc/double_chance stb.).

## Érintett fájlok
- `MatchDetailPanel.swift` — inspector stack, útvonal-sáv, beágyazott nézetek.
- `MatchDetailSheet.swift` — `MatchDetailPane` külső link-callbackjei.
- `TeamSheet.swift`, `CompetitionSheet.swift` — `embedded` mód és navigációs
  callbackek (`onOpenMatch`, `onOpenTeam`, `onOpenPlayer`).
- `ReformComponents.swift`, `ReformMatchVisuals.swift` — korábbi reform-widgetek.

## Frissítés — teljes ablakos főoldal és dashboard (2026-12-16)

A felhasználói visszajelzés alapján a kétoszlopos felosztás megszűnt a
főoldalon:

- a főoldal **100% széles**; a napi lista a teljes szélességet használja;
- a meccsre kattintva **teljes ablakos részletező** nyílik meg, bal felül
  „Vissza” gombbal (⌘[);
- a részletezőből csapatra/versenyre/meccsre kattintva ugyanez a teljes
  ablakos útvonal-stack navigál (meccs → csapat → verseny → meccs), felül
  útvonal-felirattal és vissza gombbal;
- a főoldal tetején **FM27-inspirált dashboard** van:
  - KPI-k (meccs, élő, következő, lezárt, oddsos, modell, érték),
  - értékjelölt szűrő és kártyás/kompakt nézetváltó,
  - widgetek: Nap fókusza, Értékjelöltek (top 3 edge), Adatlefedettség
    (odds/modell/érték arányok), Ezen a napon régen (top 3 történelmi meccs),
  - minden widget kattintható, a megfelelő meccs részletezőjét nyitja.

## Frissítés — 6 widget-es dashboard (2026-12-16)

Az „Ezen a napon régen” widget eltávolítva; helyette a főoldali dashboard
6 azonos méretű widgetet rendez 3 oszlopos rácsban:

1. Nap fókusza (élő most / következő kezdés / legnagyobb Elo-különbség),
2. Értékjelöltek (top 3 modell–piac edge),
3. Adatlefedettség (odds / modell / érték arányok),
4. Piacmélység (top 3 meccs a legtöbb elérhető piaccal),
5. Legnagyobb Elo-különbség (top 3, Elo-értékekkel),
6. Ligák a napon (top versenyek meccsszámmal, kattintásra verseny-adatlap).

Minden widget azonos magasságú, kattintható, és a valós napi adatokból dolgozik.

## Frissítés — teljes ablakos meccs-részletező elrendezés (2026-12-16)

A teljes ablakos részletező a nagyobb felületet kihasználva widget-rácsot kapott:

- a hero alatt 5 azonos magas KPI-widget: Elo, Forma (utolsó 5 pöttyei),
  Tabella-helyezés, Modell 1X2 valószínűségi sáv, H2H-összesítő;
- az Áttekintés kártyái (Bevezető, Hiányzók/sérülések, Kulcsjátékosok)
  adaptív rácsban, egymás mellett;
- a Pre-match, Statisztika (tabella + statisztika) és H2H (H2H + következő
  meccsek) szekciók kétoszlopos adaptív rácsban;
- az Elemzés piac-csoportjai (1X2, kétesély, BTTS, O/U, kapott gól nélkül)
  többoszlopos kártyarácsban jelennek meg.

## Frissítés — meccs-részletező átrendezés és kupa-tabellavédelem (2026-12-16)

- a bajnoki tabella csak liga-formátumú versenyhez jelenik meg: a backend
  a kupákhoz/sorozatokhoz (tier = 0 vagy cup/kupa/copa/coupe/pokal/trophy
  név) nem számol tabellát (home_position/away_position/table_slice üres),
  és a kliens is rejti; a KPI-sávban ilyenkor „Sorozat” kártya jelenik meg
  a fordulóval;
- a KPI-sáv 6 kártyás: Elo, Forma, Tabella/Sorozat, Piaci 1X2, Modell 1X2, H2H;
- az Áttekintés, Pre-match, Statisztika, H2H, Elemzés és Odds szekciók
  adaptív rácsokban rendezve (nem egybefolyó széles sorok);
- az Összefüggések/Elemzés/Elemzési piacok és az Összefüggések kártyák a
  valószínűségek/összehasonlítások mellett animáltan jelennek meg;
- a régi „Saját predikció” kártya csak akkor látszik, ha nincs új Elemzés.

## Frissítés — kreatív vizualizációk a meccs-részletezőben (2026-12-16)

- **Csapat-radar**: ötszögletű Canvas-radar a lövés, kaput talált, szöglet,
  szabálytalanság és xG arányokkal, animált megjelenéssel (Reduce Motion
  esetén azonnali).
- **xG-idővonal**: kumulatív hazai/vendég xG görbe a lövések percei alapján.
- **Lövés-hőtérkép**: 3×2 zónás hőtérkép (kapu előtt / távolabb × bal/közép/jobb)
  darabszámmal és intenzitással.
- A Lövések szekció három kártyás adaptív rácsban jeleníti meg a lövésképet,
  az xG-idővonalat és a hőtérképet.

## Frissítés — csapat advanced metrikák (2026-12-16)

- Új backend végpont: GET /v1/team/{id}/metrics (opcionális competition_id):
  a legutóbbi befejezett verseny/szezon alapján számol csapat- és
  ligaátlagokat a fact.match_stats és core.match_result adataiból.
- Kategóriák: Támadás (gól, xG, lövés, kaput talált, konverzió), Védelem
  (kapott gól, kapott xG, kapott lövés/kaput talált, kapott gól nélküli
  meccsek), Kapus (becsült védés és védési arány a kaput talált lövésekből),
  Középpálya/fegyelem (szögletek, szabálytalanságok, lapok), Eredmény (pont,
  győzelmi arány, BTTS%, O2.5%).
- Minden metrikánál: csapatátlag, ligaátlag, eltérés % és irány (magas/alacsony),
  valamint top erősségek és gyengeségek; összefüggés-mutatók (több lövés /
  kaput talált / xG / szöglet / lap mint az ellenfél -> győzelmi arány és
  pont/meccs az összesített arányhoz képest).
- A TeamSheet (csapat-adatlap, a meccs-részletezőből is elérhető) új
  „Advanced metrikák” kártyát kapott; birtoklás hiányában ezt a UI is
  kimondja, nem talál ki értéket.


## Frissítés — teljes research adatfeltárás és valós advanced metrikák (2026-12-16)

### Adatfeltárás: mi van a research rendszerben és mi hiányzott a kanonikus táblából

- A helyi research JSON-készlet 15 192 meccs-dokumentumot tartalmaz (2026-01-01..2026-12-17).
  Ebből 10 668 doksiban van team_statistics (ESPN formátum, oldalanként 23-32 numerikus kulcs:
  possessionPct, totalShots, shotsOnTarget, shotPct, totalPasses, accuratePasses, passPct,
  totalCrosses/accurateCrosses/crossPct, totalLongBalls/accurateLongBalls/longballPct,
  saves, blockedShots, totalTackles/effectiveTackles/tacklePct, totalClearance/effectiveClearance,
  interceptions, offsides, foulsCommitted, yellowCards, redCards, penaltyKickShots, penaltyKickGoals).
- A kanonikus fact.match_team_stats tábla eddig 0 soros volt: a research parser csak a 7 mezős
  fact.match_stats öszvérbe képezte le a statisztikát, a többi 25+ mező elveszett.
- Javítva: a research detail parser minden numerikus team_statistics értéket match_team_stats
  megfigyelésként ad tovább, a normalizáló és a kanonizáló éles úton a fact.match_team_stats
  key/value táblába írja (side, period=all, stat_key, value; forrásonkénti teljes csere).
- Új offline visszatöltő: footballctl team-stats-import --from --to [--apply]
  (dry-run alapból, auditált, idempotens). Teszt: footballctl/tests/team_stats_import.rs (zöld).
- Dev visszatöltés 2026-12-01..2026-12-17: 469 ESPN fájl, 388 kanonikus meccs, 19 286 stat sor
  (32 különböző kulcs). A 2026-12-10..15 közötti meccseknél 46-56 sor/meccs (teljes készlet),
  2026-12-16-án 6 meccsnél csak 8 sor (4 kulcs/oldal) - a forrás ezt adta, ezt nem toldottuk ki.
- Kapcsolási korlát (nem találgatás): a 2026-01..07 közötti 10 280 research doksi espn: id-ja
  nincs a kanonikus identity.source_entity_ref táblában (azokat a meccseket v1-import refek
  kötik), ezért ezeket a szabály szerint nem töltöttük vissza. A kanonikus pótlásuk külön
  identity döntés (nem fuzzy merge).
- Egyéb lefedettség 2026-12-ben: player stats 988 meccs, felállás 1 031 meccs, lövések 0
  (az ESPN detail shotmap nélkül jön), xG 0 (ESPN nem ad xG-t; a FotMob forrás 403 miatt áll).
  A research adat ilyenkor hiányt jelez, nem becsül.

### Backend

- Új végpont: GET /v1/match/{id}/team-stats (OpenAPI 46 útvonal). A legjobb forrásból
  (research első, majd legfrissebb) adja vissza a teljes kulcs/érték listát, source és
  captured_at mezővel; 404 ismeretlen meccsre, üres stats ha nincs adat.
- GET /v1/team/{id}/metrics átírva valós adatra: a fake/becsült védés helyett a research
  saves/save_pct, birtoklás, passzok, passzpontosság, beadások, hosszú labdák, blokkok,
  szerelések, labdaszerzések, felszabadítások, tizenegyesek, lesek is bekerültek. A hiányzó
  metrika kimarad (nem 0, nem becsült). Új mezők: team_total, league_total, team_stats_matches,
  valamint az összefüggéseknél draw_pct, loss_pct, no_win_pct.
- Összefüggések (11 feltétel, csak ahol van adat): több lövés, több kaput talált, több xG,
  több birtoklás, jobb passzpontosság, több passz, több szöglet, több/kevesebb lap,
  tizenegyeshez jutott, piros lapot kapott -> győzelem/döntetlen/vereség arány, pont/meccs
  az összesített győzelmi arányhoz képest; minden sor mutatja a minta elemszámát és
  figyelmeztet, ha a feltétel nem hozott győzelmet.

### Kliens (UI)

- Meccs részletező Statisztika szekció: új Részletes meccsstatisztika kártya a research
  teljes mezőkészletével, kategóriákra bontva (Támadás, Birtoklás/passzok, Védelem/kapus,
  Fegyelem), animált összehasonlító sávokkal, birtoklás-kiemeléssel, hiányzó adatnál
  őszinte alap-nézeti fallbackkel (nem kitalált érték).
- Csapat-radar: birtoklás, lövés, kaput talált, passzpontosság, szöglet, xG/védés tengelyek,
  a research részletes mezőit használja ha vannak.
- Meccs részletező: új Advanced csapatmetrikák kártya a két csapat szezon/verseny átlagainak
  és összegeinek ligaátlaghoz hasonlításával, kategória-választóval, magas/alacsony/átlagos
  címkékkel, erősség/gyengeség chipekkel és mindkét csapat összefüggéseivel (W/D/L sávok).
- Csapat oldal Advanced metrikák kártya: animált csapat-vs-liga sávok, ligaátlag és
  összeg (Σ) megjelenítés, magas/alacsony címkék, W/D/L összefüggés-sávok, erősségek/gyengeségek.
- Minden animáció tiszteletben tartja az accessibilityReduceMotion beállítást; a meglévő
  accessibility azonosítók (match.detail.stats, block.stats, team.metrics.*) megmaradtak.


## Frissítés — 3 következő lépés és teljesítmény-kör (2026-12-16 este)

### 1) 2026-01..07 research doksik determinisztikus kötése + backfill

- Új CLI: footballctl research-match-link --from --to [--apply], alapból dry-run,
  auditált (identity.source_entity_ref + ops.audit_event action=research_match_link).
  Két szigorú szabály, fuzzy nélkül:
  - exact_kickoff_team_names: research kickoff UTC-időpont másodpercig + hazi/vendég
    csapatnév foldolva pontosan egyezik egy kanonikus meccsel;
  - same_local_date_date_only_team_names: ugyanaz a két csapat ugyanazon a helyi
    (Europe/Budapest) napon, és a kanonikus meccs kickoff_precision='date_only'.
  Több jelölt vagy már meglévő research ref esetén nincs link (conflict).
- Futtatás 2026-01-01..2026-07-31: 13 092 ESPN fájl / 10 280 alkalmas doksi /
  2 199 exact kickoff / 1 290 azonos napú date_only / 0 ütközés / 6 791 nincs pár /
  3 489 írt link.
- Utána team-stats-import 2026-01-01..2026-07-31 --apply: 3 489 meccs /
  195 360 stat sor visszatöltve. A fact.match_team_stats tábla így 215 058 sor /
  3 881 meccs (2026-01..07 + 2026-12).
- Integrációs tesztek: research_match_link 2/2 (exact + date_only, dry-run/apply/
  idempotencia, audit, majd team-stats-import a friss refen), team_stats_import 1/1.

### 2) 2026-12-16-i research frissítés és hiányos team_statistics pótlása

- Lecsatoltam a football-research collect-only pipeline-t 2026-12-16-ra
  (fetch --force + enrich --refresh + export): az új exportban 50 ESPN doksi van,
  ebből 10 meccs tartalmaz teljes team_statistics blokkot (23 kulcs/oldal,
  possessionPct, passzok, védések, lapok, tizenegyesek stb.). Előtte 6 meccsnél
  csak 4 kulcs volt (8 sor/meccs).
- team-stats-import 2026-12-16 --apply: 460 stat sor / 10 meccs frissítve.
  2026-12-16-ra így 10 meccs × 46 sor (teljes készlet) szerepel.

### 3) Kapus-metrikák a játékos-statisztikából + xG fallback

- A team-metrics most a FotMob játékos-statisztikából összesíti a kapus Saves és
  Goals prevented értékeket (Aug-Nov), ha a team_statistics nem adja; a Dec ESPN
  player stat sorai minden játékosra ismétlik a csapatértéket, ezért azokat nem
  összegezzük (a Dec kapusérték a team_statistics saves mezőjéből jön).
- Új metrika: goals_prevented (Megelőzött gól / meccs), a save_pct a valós
  védésekből és kaput talált ellenfelekből számol. Éles minta: Arsenal metrics
  37 metrika, Kapus: saves 2.0 (13 meccs), save_pct 81%, goals_prevented 0.17 (9).
- xG fallback: ha a fact.match_stats xG hiányzik, a team-metrics, a meccs-részletező
  és a pre-match statisztika a fact.match_shots xG-jét, majd a játékos Expected
  goals (xG) / xG Non-penalty összegét használja. A 2026-12-i ESPN xG továbbra sem
  elérhető (a forrás nem adja, FotMob 403); ezt a UI/API hiányként kezeli.

### Teljesítmény-kör (mi okozta a hosszú töltéseket és mi változott)

- Gyökér okok: (a) a napi/csapat/verseny lekérdezések (m.kickoff_at AT TIME ZONE)::date
  BETWEEN alakja nem volt indexelhető -> teljes 1,2 M soros tábla beolvasása hideg
  cache-nél; (b) 14 párhuzamos integritás-lekérdezés (16 M provenance sor) indult
  a daemon indulásakor és telítette a lemezt/CPU-t; (c) a lemez 98%-ig megtelt
  (rust/target/debug/incremental 8,7 GB + Homebrew cache), emiatt a Postgres
  temp file írások és a lekérdezések 10-30 s-ra lassultak / 500-at adtak.
- DB migrációk:
  - 0047_perf_match_indexes: core.match (home_team_id, kickoff_at),
    (away_team_id, kickoff_at), (competition_id, kickoff_at);
  - 0048_keeper_xg_indexes: részleges indexek a match_player_stats Saves/Goals
    prevented és Expected goals (xG)/xG Non-penalty soraira;
  - 0049_source_ref_entity_index: részleges index az aktív source_entity_ref
    (entity_kind, entity_id) lekérésekre;
  - 0050_integrity_cache: ops.integrity_cache tábla a tartós integritás-pillanatképhez.
- Lekérdezés-javítások: sargable UTC-határ minden érintett napi/csapat/verseny
  szűrőnél; fetch_competition_players átírva (stat_key szűrés + csapat-meccsszám
  aggregáció, Serie C 2,07 s -> ~0,2 s); fetch_teams a publish_gate dátumindexére
  támaszkodva (0,7 s -> 0,02-0,06 s); játékos-adatlap a source_entity_ref
  source_player_id indexein keres (2,0 s -> 0,02-0,15 s); integritás-riport
  szekvenciális (nincs 14 párhuzamos teljes-tábla szkennelés).
- Daemon pool: SET jit=off, SET plan_cache_mode=force_custom_plan,
  SET work_mem='32MB' (a dev/test DB-n ALTER DATABASE ... SET jit=off is beállítva).
- Integritás cache: ops.integrity_cache JSON sor (1 óra TTL), a report_fast_cached
  memória + DB cache-ből azonnal válaszol; lejárat után stale-while-revalidate
  (a régi értéket adja, háttérben frissít). A startup prewarm kikerült, hogy a
  daemon indulása ne indítson teljes-tábla szkennelést az app első oldalai alatt.
- Kliens: DayModel (napi feed + summary párhuzamos), MatchDetailModel (micro,
  markets, prediction, analysis, team metrics, collaboration párhuzamos),
  TeamSheet (detail + metrics párhuzamos), CompetitionDetailModel (detail +
  seasons párhuzamos).
- Mért eredmények (meleg API, daemon restarted): /v1/day 0,05-0,20 s;
  /v1/teams 0,04-0,15 s; /v1/team 0,05-0,33 s; /v1/team/{id}/metrics 0,055-0,22 s;
  /v1/competition/{id} 0,19-0,22 s; /v1/player 0,02-0,15 s; /v1/search 0,13 s;
  /v1/ops/status cache-ból 0,013-0,036 s; /v1/issues ~0,43 s.
- Megjegyzés: az ops integritás első kiszámítása üres cache-nél egyszeri, lassú
  lehet (hideg lemez, 16 M provenance sor); utána a DB-cache miatt azonnali.
