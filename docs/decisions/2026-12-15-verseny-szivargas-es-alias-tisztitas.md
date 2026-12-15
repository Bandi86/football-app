# Verseny-szivárgás és alias-tisztítás (2026-12-15)

## Indoklás és tünetek

A 2026-12-15-i verseny-/szezon-audit során kiderült, hogy több nagy liga
mesterségesen felfújt meccs- és csapatszámmal szerepelt:

- La Liga (ES) 2026/27: 332 meccs / 21 csapat (helyesen 380 / 20)
- Premier League (GB-ENG): 306 / 24 (helyesen 380 / 20)
- Primeira Liga (PT): 1 598 / 109 (helyesen 306 / 18)
- több történelmi szezonban és alsóbb ligában több ezer idegen verseny
  meccse (pl. Campeonato de Portugal Prio a Primeira Ligában, FA Cup a
  Championshipben, Primera Federación a La Ligában).

## Gyökeres okok

1. **Többes reviewed alias (S328).** Ugyanaz az alias+ország több élő
   versenyre is beíródott; a régi lookup a legtöbb meccses versenyt
   választotta találomra. Javítás: a competition_identity::competition_by_alias
   csak akkor fogad el alias-találatot, ha pontosan egy élő versenyre mutat.
2. **Cross-source híd szivárgás (S331).** A kanonizálás fixture-ciklusában a
   híd átírta a nap competition_id / season_id változóját, és a következő, új
   meccseket is a híd versenyébe/szezonjába írta. Ráadásul létező, másik
   versenyre mutató hídnál reviewed verseny-aliast írt a túlélőre.
   Javítás: a nap versenye/szezonja csak akkor veszi át a hídét, ha a nap
   újonnan létrehozott versenyét a híd ténylegesen beolvasta; az alias
   írása is csak ehhez az esethez kötött.
3. **Elkorcsosult verseny-aliasek.** Több mint 260 élő verseny más élő
   verseny kanonikus nevére mutató reviewed aliasa maradt a korábbi
   importokból (pl. FA Cup a Championshipen, Liga 3 a Primeira Ligán).
   Ezeket archiváltan töröltük (ops.audit_20261215_comp_alias_delete).

## Kódváltozás

Commit: 702190e — fix(ingest): verseny-szivárgás és többes alias híd a kanonizálásban.

- rust/crates/storage/src/repositories/competition_identity.rs
- rust/crates/storage/tests/competition_identity.rs (új teszt:
  ambiguous_alias_does_not_shadow_canonical_competition)
- rust/crates/ingest/src/canonicalize.rs
- rust/crates/ingest/tests/cross_source_bridge.rs (új teszt:
  bridge_does_not_bleed_competition_into_following_new_matches)

## Adatjavítások (auditált, visszafordítható)

Minden lépés ops.audit_event eseményt és/vagy archive táblát hozott létre.

### Verseny-entitások

- **43 duplikált verseny merge** (ops.audit_20261215_competition_merge_plan):
  szaúdi, román, thaiföldi, MLS, szlovén, kínai, maláj, albán, macedón,
  norvég, litván, azeri, izraeli, svájci, andorrai, kanadai, feröeri,
  bosnyák, ecuadori, bolgár, cseh, montenegrói, szlovák, norvég, olasz,
  skót, olasz női, dán U19, costa rica-i, paraguayi, moldovai, Libertadores,
  Ettan csoportok, francia harmadosztály, japán J1, UEFA Nations League,
  dán, tajvani, spanyol Primera División → La Liga.
- **5 történelmi/csoport merge**: Second Division (1992–2004) → League One,
  First Division (1992–2004) → Championship, Serie C - Girone A/B/C → Serie C.
- **14 névvariáns / üres szellem-verseny merge**: pl. English Premier League
  → Premier League, EFL Championship → Championship, EFL League One → League
  One, EFL League Two → League Two, Keuken Kampioen Divisie → Eerste Divisie,
  Superliga României → Liga I, Greek Super League → Super League,
  Croatian Football League (HNL) → HNL, LaLiga2 → LaLiga 2, NPFL/Persha Liga/
  Super League 2/Persian Gulf Pro League üres országú változatai.
- **3 verseny-ország javítás** (ops.audit_20261215_competition_country_fix):
  Danish Superliga XX→DK, Premier League TAI→TW, Japanese J1 League XX→JP.
- **265 különböző elavult verseny-alias törlése** (archív:
  ops.audit_20261215_comp_alias_delete, 271 sor a join miatt).

### Meccsek áthelyezése

- **37 359 meccs** az első körben (v1-import cél-verseny eltérés, id-hint
  alapján), **1 498 meccs** a második körben (0.9 bizalmi szintű híd-obs),
  összesen **38 857 meccs** áthelyezése a megfigyelés cél-versenyébe és
  azonos szezoncímkéjű szezonjába. Archív:
  ops.audit_20261215_comp_move_archive és
  ops.audit_20261215_comp_move_new_seasons (13 új szezon).
- **8 LaLiga 2 → Segunda Federacion - Group 2** meccs
  (ops.audit_20261215_laliga2_sf2_move).
- **1 osztrák Bundesliga meccs** a német Bundesliga alól az Austrian
  Bundesliga alá (ops.audit_20261215_comp_move_archive_extra).
- **12 LaLiga 2 B-csapat meccs** a Celta első csapat ID-járól Celta Fortuna
  csapatra (ops.audit_20261215_laliga2_celta_relink).

### Duplikátumok és csapat-entitások

- **19 demo forrású szintetikus meccs** leállítása
  (ops.audit_20261215_demo_cancel).
- **24 azonos verseny+szezon azonos hazai-vendég pár duplikátum** leállítása
  11 élvonalbeli 2026/27 versenyben
  (ops.audit_20261215_duplicate_same_pair_2026_27), valamint
  duplicates-resolve futtatásával további placeholder duplikátumok
  (Premier League Hull–Tottenham, Coventry–Aston Villa női másolat, és a
  merge-ek utáni duplikátumok).
- **1 hibás v1 LaLiga2 fixture** (Linares Deportivo–Colchagua, chilei csapat)
  leállítása (ops.audit_20261215_invalid_match_cancel).
- **12 duplikált csapat-entitás merge**:
  Nijmegen→NEC Nijmegen, Deportivo→La Coruna, FC Porto→Porto,
  Celta B/Celta Vigo B→Celta Fortuna, Real Sociedad II→Real Sociedad B,
  US Avellino→Avellino, Sheffield Wednesday→Sheffield Weds,
  TSV Hartberg→Hartberg, AFC Bournemouth→Bournemouth,
  Brighton & Hove Albion→Brighton, Peterborough United→Peterborough.
- **6 örökölt merged team-rowra mutató meccs** átkötése élő csapatra
  (ops.audit_20261215_match_team_fix), valamint a Premier League
  Hull–Tottenham téves női Tottenham hivatkozásának javítása.
- **Csapat-ország/ág javítások** (ops.audit_20261215_team_country_fix*,
  ops.audit_20261215_team_branch_fix).

## Ellenőrzés (2026-12-15)

A 2026/27-es nagy ligák aktív meccs- és csapatszámai a javítás után:

| Verseny | Meccs | Csapat | Megjegyzés |
|---|---:|---:|---|
| La Liga (ES) | 380 | 20 | rendben |
| Premier League (GB-ENG) | 380 | 20 | rendben |
| Primeira Liga (PT) | 306 | 18 | rendben |
| Ligue 1 (FR) | 306 | 18 | rendben |
| Bundesliga (DE) | 306 | 18 | rendben |
| Eredivisie (NL) | 306 | 18 | rendben |
| Championship (GB-ENG) | 552 | 24 | rendben |
| League One (GB-ENG) | 542 | 24 | 10 meccs adathiány a forrásból |
| League Two (GB-ENG) | 552 | 24 | rendben |
| Serie A (IT) | 380 | 20 | rendben |
| Serie B (IT) | 380 | 20 | rendben |
| Austrian Bundesliga (AT) | 95 | 12 | rendben |
| LaLiga 2 (ES) | 437 | 22 | Celta Fortuna / B-csapat fixture adathiány (~25 meccs) |

- duplicates-resolve globális dry-run: 0 placeholder duplikátum (a futások után).
- Élő API: /v1/health 200, /v1/day/2026-12-15 200,
  /v1/competition/<La Liga> 200; tabella 20 csapat, played 13–16.
- Kódellenőrzés: scripts/check.sh sikeres (fmt, clippy, workspace tesztek,
  köztük az új S328/S331 regressziós tesztek).

## Visszaállítási út

Minden adatváltozás visszafordítható az archive/audit táblákból:

1. **Meccs áthelyezés**: ops.audit_20261215_comp_move_archive / _extra /
   _laliga2_sf2_move / _laliga2_celta_relink alapján az old_*_id értékek
   visszaírása a core.match sorokra; az új szezonok a
   ..._comp_move_new_seasons táblából törölhetők, ha üresek.
2. **Duplikátum-leállítások**: az audit események winner_id, old_status és ok
   mezői alapján a status/duplicate_placeholder visszaállítása; a saját
   tábláink (..._demo_cancel, ..._duplicate_cancel_manual,
   ..._duplicate_same_pair_2026_27, ..._invalid_match_cancel) megőrzik az
   eredeti státuszt.
3. **Verseny- és csapat-merge-ek**: ops.entity_merge_archive payloadja és a
   merge-audit események tartalmazzák az áldozat entitásokat, szezonokat,
   aliasokat, refeket és meccs-azonosítókat; az áldozat entitás merged_into_id
   mezőjének nullázása és az entitás/szezon/alias sorok visszaírása szükséges.
   A törölt aliasok az ops.audit_20261215_comp_alias_delete táblából
   visszaszúrhatók.
4. **Csapat-javítások**: ops.audit_20261215_match_team_fix, ..._team_country_fix*,
   ..._team_branch_fix őrzik az előtte lévő mezőértékeket.

## Ismert maradékok / következő döntési pont

- A competition.id nélküli, név-alapú források (research/footballdata stb.)
  esetében még ~2 600 név-változati ütközés van (pl. Segunda Federación -
  Group 2 vs Segunda Division RFEF: Group 2, csoport/fázis versenyek,
  lokalizált nevek). Ezek rendezése külön szelet: a szülő- és csoport-versenyek
  egyesítése + kanonikus név/alias stratégia.
- Néhány ország nélküli (NULL/XX) régi szellem-verseny és elavult verseny-sor
  megmaradt; a látható nagy ligák már tiszták.
- Adathiány: LaLiga 2 Celta Fortuna-fixture-ök és League One néhány 2026/27-es
  fixture; forrásból pótolandó.
- A logóimport továbbra is blokkolt (v1 football_app DB hiányzik;
  import-luukhopman-logos.py idempotenciajavítása nyitott).
- A tipplap csapat-ID-k ütközése (férfi/női Tottenham) forrásoldali mapping
  javítást igényel; a konkrét Premier League meccs javítva, a forrás-ref még
  a női entitásra mutat.
