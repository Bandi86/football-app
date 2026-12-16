# 2026-12-16 — A nyitott döntések végrehajtása, referee-backfill, iker-merge-ök és FOREIGN-blokk

**Státusz: VÉGREHAJTVA (2026-12-16), auditált scriptekkel.**

Ebben a szeletben a 2026-12-14/15-i tervek közül a már dry-run-olt, bizonyított
tételek élesítése történt meg, plusz a kód-szintű cross-border szabály javítása.
Minden adatváltozás tranzakciós, `ops.audit_event`-tel és rollback scripttel.

## 1. Végrehajtott adatjavítások

| # | Szelet | Eredmény | Audit / visszaállás |
|---|---|---|---|
| 1 | Primera Nacional 2016 szezon | 1 új szezon, 11 meccs áthelyezve (2015 → 2016), 0 maradt a 2015-ben | `season_create` 1 + `match_season_correction` 11; `corrections-2026-12-15-primera-nacional-2016-season-rollback.sql` |
| 2 | Al Najma duplikátum-párok | Al Akhdoud → Al Okhdood merge (13 meccs, 209 spell), 2 BH duplikátum archiválva, túlélők 10 provenance-szal, reverify 2 nap | `team_merge`, `match_dedupe_merge` 2; `rollback` + `run … --reverify` |
| 3 | Al Shorta [SY] | entitás-ország NULL → SY (csapat már SY) | `entity_country_correction` 1; rollback script |
| 4 | Kenya Police CAF | Police FC → Kenya Police merge, 2 CAF-meccs átkötve, reverify; mindkettő `verified_publish` | `team_merge`, `match_team_relink` 2; rollback script |
| 5 | USL Championship országfix | 4 amerikai klub GB/FI/JM/EE → US (a FOREIGN blokk a mérés idejére már 0 volt, a javítás adathelyesség) | `team_country_correction` 4; rollback script |
| 6 | `referee_entity_id` backfill | 11 985 meccs kapott egyértelmű bíró-entitást; 4 meccs kimaradt (több név / eltérő forrás) | `referee_null_backfill` 11 985; `rollback-2026-12-15-referee-null-backfill.sql` |
| 7 | `ops.dedupe_archive` self-survivor | 11 A-bucket sor valódi túlélőre állítva; 2 self-helyes + 9 HOLD érintetlen | `dedupe_archive_survivor_fix` 11; új rollback script |
| 8 | Al-Najma szaúdi repoint | 163 meccs BH → SA Al Najma (FDL 127, King's Cup 4, Saudi League 32); a BH entitáson csak 25 bahreini PL-meccs maradt | `match_team_repoint` 163; `rollback-2026-12-15-al-najma-saudi-repoint.sql` |
| 9 | Mitre (SdE) entitás-merge | Club Atlético Mitre → Mitre Santiago d. Estero (14 meccs, 278 spell); Güemes iker merge; 6 duplikált Primera Nacional fixture pár a valódi sorba olvasztva | `team_merge` 2, `match_dedupe_merge` 6 (archív payload) |
| 10 | 5 névazonos iker-csoport | 5 XX országpótlás + 9 merge (Mjällby 4→1: 702 meccs; Al Ahli Tripoli, La Baule, Sablé, Saint Pierre Milizac) | `team_country_correction` 6, `team_merge` 9 |
| 11 | FOREIGN B csoport | 20 csapat országkódja javítva (US 3, VG 3, SV 2, GD 2, YE 2, TAI→TW 8) | `team_country_correction` 20; rollback script |
| 12 | Al Okhdood merge utáni duplikátumok | 5 fixture-pár összeolvasztva (v1 `date_only` 14:00 + kutató pontos idő); `duplikált fixture-csoport` 0 | `match_dedupe_merge` 5 (archív payload) |

## 2. Kódváltozás: cross-border allowlist

`football_domain::identity::cross_border_member_countries` mostantól
verseny-országot is kap, és a következő ligákat ismeri el szándékos
határon átnyúlóként:

| Liga | Tagországok |
|---|---|
| MLS / MLS Next Pro / Major League Soccer | US, CA (változatlan) |
| USL Championship / USL League One / USL League Two / NASL / NISA / USSF Division 2 | US, CA, PR |
| 1. Liga Classic, 2. Liga Interregional **és CH verseny** | CH, LI |
| Premier League / Singapore Premier League **és SG verseny** | SG, JP, MY |

A „Premier League” név egyedül nem elég (ütközik az angol bajnoksággal): a
szabály csak a verseny országával együtt fogadja el. A hívók (worker tick,
canonicalize, footballctl vérify) a verseny országkódját is átadják.

Új tesztek: `north_american_leagues_allow_canada_and_puerto_rico`,
`swiss_lower_leagues_allow_liechtenstein`,
`singapore_premier_league_allows_japan_and_malaysia`, a régi MLS- és
„nem cross-border” tesztek frissítve. A `TAI` ISO3-kód mostantól `TW`-re
oldódik.

## 3. Ellenőrzések

- A B csoport javítása után a 20 csapat minden érintett napjára
  `footballctl reverify` fut (az audit `reverify_match_ids` alapján): 275 nap, 0 hiba.
- A cross-border allowlist hatására a 26 érintett FOREIGN-napot külön
  újraellenőriztük: 0 hiba, a FOREIGN-blokkolt withheld 82 → 2.
- `footballctl integrity`: **OK — de ADATHIÁNY** (kemény hiba nincs;
  duplikált kickoff 0, duplikált fixture 0, feloldatlan cross-source 0,
  árva provenance 0, összevont entitásra mutató aktív ref 0, meccs nélküli
  match-ref 0).
- A záró mérések és a kód-kapuk (`cargo fmt`, `clippy -D warnings`, workspace
  teszt) eredménye a checkpointban.

## 4. Nyitva maradt

- A C csoport 4 meccse (Liga AUF Cerro Porteño/Santander, Primera B Tigres
  UANL/Leones Negros): rossz csapat-hivatkozás, forrás-ellenőrzés + relink kell,
  addig withheld.
- Az 1. Liga Classic / SG Premier League / USL CA–CA meccsek a szabály és a
  reverify után várhatóan felszabadulnak; a mérés a checkpointban.
- A 2026-12-14-i audit B1 listájának maradék amerikai kupa-klubjai (US Open
  Cup, ~30 entitás) nem blokkolnak, de országkódjuk továbbra is hibás; külön,
  alacsonyabb prioritású szelet.
- A v1 launchd jobok (`hu.footballapp.hints`, `hu.footballapp.predictionreport`)
  továbbra is naponta hibára futnak (a v1 `node_modules`-ból hiányzó `pg`);
  a javításuk a v1 repó írása vagy a jobok kikapcsolása — külön döntés.

## 5. Duplikátum-rendezés (S24) — bizonyíték-szabály

A fixture-duplikátum csak akkor vonható össze, ha az azonosság bizonyított:

1. **Azonos napon** (UTC): azonos verseny + csapatpár + orientáció, és az
   eredmény egyezik vagy az egyik oldalon hiányzik. A szezon **nem** része a
   kulcsnak: ugyanaz a verseny + csapatpár + nap nem lehet két külön szezonban
   valódi, a `season_id` eltérés forrás-feloldási hiba. Tükrözött orientáció
   (A–B / B–A) soha nem auto-merge.
2. **Dátumon átnyúló** (24 órán belül, más UTC-nap): ugyanaz a szabály, de az
   eredmény-őr szigorúbb: vagy mindkét oldalon van eredmény és azonos, vagy csak
   az egyik oldalon van eredmény és a másik `date_only`. Ez a v1-import
   helyi-dátum + 13:00/14:00 UTC placeholder idejű sorait fedi le.
3. **Leállított (`canceled`) és archivált placeholder sor nem jelölt** — sem
   túlélőként, sem áldozatként. Korábban egy placeholder győztes az élő sort is
   leállította, és a fixture mindkét sorból eltűnt.
4. **Ellentmondó eredmény → nincs merge, amíg forrás nem dönt.** A két
   maradó pár (S28) forrás-ellenőrzéssel lezárult:
   - Stabæk–Lyn 2026-08-08: több független forrás (stabak.no, sbkscores.com,
     scoreslive.co.uk, scoreninety.com, footypulse.org) a 4-3-at igazolja; a
     v1-import date_only sor (08-09, 2-0) hibás dátumú és eredményű duplikátum
     → merge a research sorba.
   - AmaZulu–Milford 2026-11-28: a meccset félidőben (0-2) leállították (eső,
     használhatatlan pálya), a PSL szabályai szerint 2026-12-09-én teljesen
     újrajátszották (AmaZulu 1-0 Milford) — a 11-28-i sor `abandoned`, eredmény
     nélkül; az ESPN idény-kulcs dátumváltásából keletkezett 11-29-i sor a
     12-09-i replay duplikátuma → merge a replay sorba.
5. **Fordított orientációjú, de azonos eredményű v1-sor** (3 AFCON-selejtező,
   ukrán Premier League) kézi merge, jegyzettel: a v1-sor eredménye a kanonikus
   irányban szerepel, tehát a csapat-orientáció a hiba, nem az eredmény. A
   túlélő mindig a pontos idejű, provenance-szel bíró research sor.

## 6. Iker- és névvariáns-csapatok (S29–S30) — mi miért egy csapat

- **Tartalékcsapat-jelölések ekvivalensek**: `B`, `II`, `2` és `Jong …`
  ugyanannak a klubnak a tartalékcsapatát jelöli (pl. Villarreal B = Villarreal II,
  Ajax II = Jong Ajax, PSV II = Jong PSV, Portland Timbers 2 = Portland Timbers II).
  A névvariánsok merge-elve, a meglévő szabály szerinti azonos kontextussal
  (ország/nem/korosztály/ág) és `--via-alias` bizonyítékkal; az áldozat neve
  reviewed aliasként marad a túlélőn, így a forrás-linker továbbra is megtalálja.
- **Női névvariánsok**: `W`, `(W)`, `(női)` ugyanazt a női csapatot jelöli
  (Arsenal W = Arsenal (női), Burnley FC Women (W) = Burnley (női), FC Köln (W)
  = Köln (női) stb.). Az azonos nevu, de két forrásból külön létrejött angol női
  kupacsapatok szintén merge-elve.
- **Burnley FC = Burnley** (a v1 1960–67-es európai kupa-meccsei), **Al Fateh FC =
  Al Fateh**, **Petrojet-Suez = Petrojet**. Az `Arsenal W` országa GB-ENG → GB,
  hogy az angol klubok konvenciójához (GB, 1462 klub) illeszkedjen.
- **Merge utáni duplikátum-meccsek**: a merge-ek azonossá teszik a két érintett
  csapat v1-data_only és research exact sorait ugyanarra a napra; ezeket a
  `dedupe fixtures` (eredmény-egyezés mellett) rendezte. Ahol a verseny-entitás
  is eltért (Liga F vs Primera División Femenina), kézi `dedupe pair` döntött a
  research (kanonikus nevű) Liga F sor javára.
- **Liga F 2026/27 konszolidáció (S31)**: ugyanaz a spanyol női élvonal a
  researchben `Liga F`, a v1-importban `Primera División Femenina` néven élt.
  10 csapatnévvariáns merge-elve (Badalona ← Levante Badalona W / FC Badalona;
  Logroño ← Logroño United W; Tenerife ← UD Tenerife W / UDG Tenerife W;
  Madrid ← Madrid CFF W / Madrid CF W; Deportivo Alavés ← Alaves N;
  Athletic Club ← Ath. Bilbao; Deportivo La Coruña ← Deportivo A Coruna), a
  maradék 21 v1-meccs átírva a Liga F 2026/27 szezonba, a 12 duplikátum-párt a
  szabályos `dedupe fixtures` merge-elte. A régi `Primera División Femenina`
  entitás megmaradt a történelmi szezonjaihoz (2013–2025/26).

## 7. v1 foreign-club crosswalk szennyezés (S32) — minta és nyitva maradó

A v1-import crosswalkja néhány általános klubnevet (Racing, Cerro, Liverpool,
Barcelona, Tigres, Leones, Nacional) nagy külföldi klubhoz kötött, ezért a
hazai liga meccsei rossz entitás alatt éltek (pl. uruguayi Liverpool = angol
Liverpool; ecuadori Barcelona SC = spanyol Barcelona; kolumbiai Tigres FC =
mexikói Tigres UANL). A szennyezett sorok a verseny országához képest külföldi
csapatot mutattak; a FOREIGN szabály csak akkor bukott, ha mindkét oldal
külföldi volt.

S32-ben javítva a 4 érintett verseny (Liga AUF, National Division LU,
Primera B/Copa Colombia, Liga Pro EC) + a Barcelona/Liverpool Libertadores
sorai: 3 iker-merge + 1 523 csapat-hivatkozás auditált `match_team_relink`-kel
(policy `v1-foreign-club-relink-2026-12-16`, 1 523 audit sor, old_row,
rollback script).

**Nyitva maradó, azonos mintájú szennyezés** (globális szűrés, 2026-12-16;
csak a nagyobb, egyoldalú külföldi klasszterek):
- Al Ittihad [SA] a Premier League [EG] versenyben (597 sor) — egyiptomi
  Al Ittihad Alexandria klub, nem a szaúdi;
- Uruguay [UY] a Primera División [CR] versenyben (176) — Costa Rica-i
  Municipal Uruguay;
- Arsenal [GB] a Premier League [BY] versenyben (112) — fehérorosz Arsenal
  Dzerzhinsk;
- Juventus [IT] a Paulista A1 [BR] versenyben (47) — brazil Juventus (SP);
- Lugano [CH] a Primera C [AR] versenyben (55);
- Royal Blues [ZA] a Taiwan Football Premier League [TW] versenyben (63);
- Velež [BA] a Segunda División RFEF [ES] versenyben (98);
- Vitez [HR] a Premijer Liga [BA] versenyben (154).

Ezek külön, forrás-ellenőrzött relink-szeletet igényelnek (a helyes cél-entitás
azonosítása + a meccsek átkötése; a Budapest-országkódoktól eltekintve a
GB-*/skót/norvég stb. sorok legitim kivételek: Derry City [IE], Toronto/Vancouver/
Montreal [MLS US], Wellington Phoenix [AU], Eschen/Balzers [CH 1. Liga]).