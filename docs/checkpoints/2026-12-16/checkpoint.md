# 2026-12-16 — Napi checkpoint

## 1. Induló állapot (reggeli helyzetkép)

- Git: `feat/v1-gapfill-2026-08-elott` branch, nincs upstream, 22 módosított/untracked fájl.
- Utolsó commit: `60086d7 fix(storage): csapat-merge kezeli a játékos-csapat spelleket is`.
- GitHub: 0 nyitott issue, 0 nyitott PR.
- Daemon: `footballd` fut (PID 920, port 49372, `/v1/health` ok), worker tickek zöldek.
- Adatbázis: 1 236 314 meccs; gate: 537 186 provisional / 696 365 verified / 2 761 withheld.
- Talált hibák: (a) két v1 launchd job naponta hibára fut (`hu.footballapp.hints`,
  `hu.footballapp.predictionreport`, `Cannot find module 'pg'`), (b) 82 FOREIGN-blokkolt
  withheld meccs, (c) 6 megoldatlan duplikált Mitre-fixture, (d) 11 hibás
  `ops.dedupe_archive.survivor_id`, (e) 11 985 meccs bíró nélkül.

## 2. Tervezett apró szelet

A 2026-12-14/15-i, már dry-run-olt tervek sorban történő végrehajtása, majd
checkpoint + commit; a v1 launchd jobok külön döntési pont.

## 3. Végrehajtott szeletek

- [x] S1 Primera Nacional 2016 szezon: 1 új szezon + 11 meccs áthelyezése.
- [x] S2 Al Najma hold-feloldás: Al Akhdoud → Al Okhdood merge, 2 BH duplikátum archív.
- [x] S3 Al Shorta [SY] entitás-ország pótlás.
- [x] S4 Kenya Police CAF: `Police FC` merge + 2 meccs átkötése, reverify.
- [x] S5 USL Championship országfix: 4 klub GB/FI/JM/EE → US (a blokk közben 0-ra csökkent).
- [x] S6 `referee_entity_id` backfill: 11 985 meccs, 4 dokumentált kimaradó.
- [x] S7 `ops.dedupe_archive` self-survivor: 11 A-bucket sor javítva, 2+9 szándékosan maradt.
- [x] S8 Al-Najma szaúdi repoint: 163 meccs.
- [x] S9 Mitre + Güemes entitás-merge, 6 duplikált Primera Nacional fixture összeolvasztva;
      5 további Al Okhdood fixture-pár összeolvasztva (a merge utáni kemény integritási hiba).
- [x] S10 Öt névazonos ikercsoport: 5 országpótlás + 9 merge (Mjällby 4 → 1 entitás).
- [x] S11 FOREIGN B csoport: 20 csapat országkódja (US 3, VG 3, SV 2, GD 2, YE 2, TAI→TW 8).
- [x] S12 Cross-border allowlist kód + teszt (USL/NASL/NISA; CH–LI; SG–JP–MY), `TAI`→`TW`.
- [x] S13 Két hibás v1 launchd job kikapcsolása (felhasználói döntés alapján).
- [x] S14 Daemon újratelepítése az új binárissal + az install script titok-szivárgásának javítása.
- [x] S21 Placeholder-kapu: a reverify óta 539 leállított duplikátum-placeholder
      kapott hamis `RESULT_STATUS_INVARIANT` blokkert. Kód: az
      `evaluate_and_persist_gate` nem számol kaput placeholderre (sosem
      publikálható). Adat: 1 336 derivált kapu-sor törölve (541 withheld,
      208 provisional, 587 verified) — a napi feed `status <> 'canceled'`
      szűrője miatt ez nem változtatott a megjelenésen.
- [x] S22 Természetes-kulcs számláló: a `count_duplicate_matches` a
      leállított placeholdert is élő duplikátumnak látta (16 pár). Most
      `status <> 'canceled' AND NOT duplicate_placeholder`; a 16 blokker
      eltűnt.
- [x] S23 Dedupe-győztes: a `duplicate_fix::candidates` placeholder
      győztest is választhatott, így az élő sort is leállította (KNVB Beker,
      4 pár). Most csak élő sor lehet győztes; 371 dedupe-survivorként
      ragadt placeholder visszaállítva a `dedupe_archive` státuszából
      (55 nap reverify, 0 hiba). A 9 visszaállított sorból 9 eredmény az
      archívumból pótolva (`match_result_restore`), így a „lezárt, eredmény
      nélkül” 9 → 0. Mért záró állapot: verified 695 427, provisional 537 279,
      withheld 2 607; integrity OK — de ADATHIÁNY.
- [x] S24 Duplikátum-köteg (C7): a 2026-os ablakban **439 azonos-napos** és
      **144 dátumon-átnyúló** élő fixture-pár összevonva. Két kód-hiba okozta
      a korábbi kudarcot: a csoportosítás a placeholder/canceled sort is
      jelöltnek látta, az azonosság-őr pedig a szezont a pár részének
      tekintette. Kód: `duplicate_fixture_groups` csak élő sort jelöl;
      `is_same_fixture` szezon nélkül; új `straddling_fixture_pairs` +
      `same_fixture_any_day` őr a 24 órán belüli, más UTC-napra eső párokra
      (egyező eredmény vagy date_only kell). 5 kézi pár-merge bizonyítékkal
      (3 AFCON fordított orientációjú v1-sor, ukrán Premier League,
      NCAAM postponed → lejátszott). Maradt **2** ellentmondó eredményű pár
      (Stabæk–Lyn 2026-08-08: 4-3 vs 2-0; AmaZulu–Milford 2026-11-28:
      0-2 vs 1-0) — forrás-egyeztetés kell, addig nincs merge.
- [x] S25 Anyagi forrás-konfliktus (7 meccs) feloldása: mind a 7 esetben
      ugyanaz a minta — a `v1-import` `date_only` nap-helyőrzője egy nappal
      tért el a pontos forrásoktól (Nottingham Forest U18-nál a v1 egyetlen
      12-07-i pillanatképe tért el a research 16 pillanatképből álló,
      lejátszott eredményt is rögzítő láncától). Feloldás mezőszinten
      (`kickoff_at`), a győztes mindig a `research` exact megfigyelés,
      indoklással; minden döntés `fact.conflict` + `ops.audit_event`
      (`conflict_resolve`) sorba került. Eredmény: `MATERIAL_SOURCE_CONFLICT`
      **7 → 0**, reverify 5 érintett napon (12-11…12-15), 0 hiba.
      Kapcsolódó: 6 meccs (2005–2019) `MATCH_RESULT_REQUIRED` blokkolója
      elavult kapu-sor volt, a tárolt eredmény már megvolt — a 6 érintett nap
      reverify-ja után ezek felszabadultak, a blokkoló **2 521 → 2 515**.
      A maradó 2 515 mind `S317_unresolved_result` editorial hold alatt álló
      történelmi meccs (state `finished`/`awarded`), amelyekhez **egyetlen
      forrás-sem közöl eredményt** (a provenance-ban 0 eredmény-megfigyelés):
      ez forrás-adathiány, nem javítható kitalált eredménnyel.
- [x] S26 `SAME_TEAM_BOTH_SIDES` (1 meccs) — PSV U23 vs PSV (KNVB Beker
      2008-09-23, 0-3) valódi mérkőzés: a forrás (nl.wikipedia KNVB Beker 2008/09
      + kicker.at) szerint Jong PSV – PSV 0–3. A szabály a korosztály-jelölés
      elhagyásakor a `U23`-at is letörölte, így a tartalék-oldalt a felnőtt
      csapattal azonosította. Kód: új `strip_age_markers_keep_u23` a
      `SAME_TEAM_BOTH_SIDES`-hez (a `U23` tartalék-oldal jelölő, mint a
      II/B/Jong; a `U17`/`U19` továbbra is blokkol), új teszt. Reverify
      2008-09-23 (98 meccs, 0 hiba) → `SAME_TEAM_BOTH_SIDES` 1 → **0**.
- [x] S27 XX országú csapatok ország-pótlása (B4): **956** csapat, **27 279**
      érintett meccs — 2 konzervatív, kétoldalú többségi szabállyal:
      1) `xx-team-country-majority-2026-12-16`: minden meccsre nézve az ismert
         országú ellenfelek >= 95%-a egy ország (opp_cc), és az ismert országú
         versenyek >= 90%-a ugyanaz (GB-ENG↔GB azonosítással) — 828 csapat;
      2) `xx-team-country-domestic-2026-12-16`: csak a belföldi (ismert országú
         versenyű) meccsekre ugyanez — 128 csapat (nemzetközi kupás klubok,
         pl. Hapoel Beer Sheva IL 1055/1055, Krasnodar RU 627/627).
      Minden döntés `core.team` + `core.entity` ország + `ops.audit_event`
      (team/entity_country_correction, old_row-ral, policy); rollback script
      mindkettőhöz. A szabály kizárja a vegyes/ikonikus entitásokat (pl.
      Universitario PE 808 / PA 670) és a válogatottakat (nincs ismert
      országú belföldi versenyük). XX csapat: 1 681 → **725** (ebből **639**
      meccsel bíró; 86 nulla meccses maradt). Gate-változás nincs
      (verified 695 327 / provisional 537 315 / withheld 2 522), a FOREIGN
      blokkoló maradt 2 (a C-csoportos meccsek), azaz a besorolás nem hozott
      új blokkolót.
- [x] S28 A 2 maradó ellentmondó eredményű dátumon-átnyúló pár lezárása
      forrás-ellenőrzéssel:
      - **Stabæk–Lyn 2026-08-08**: 5 független forrás (stabak.no, sbkscores.com,
        scoreslive.co.uk, scoreninety.com, footypulse.org) a **4-3**-at igazolja.
        A v1-import date_only sor (08-09 14:00, 2-0) hibás dátumú/eredményű
        duplikátum → `dedupe pair` a research sorba (survivor 16:00 exact, 4-3).
      - **AmaZulu–Milford 2026-11-28**: a meccset félidőben (0-2) leállították
        (eső, használhatatlan pálya), a PSL szabálya szerint 2026-12-09-én
        teljes egészében újrajátszották (AmaZulu 1-0 Milford) — kickoff.com,
        africasoccer.com, republictimes.co.za, thesouthafrican.com, sabcsport.com.
        A 11-28-i sor `finished` 0-2-ről `abandoned` + eredmény-sor törölve
        (auditált `match_status_fix`, old_row+old_result_row; rollback script).
        Az ESPN-kulcs dátumváltásából keletkezett 11-29-i research-sor a 12-09-i
        replay duplikátuma → `dedupe pair` a replay sorba (survivor 12-09 17:30,
        1-0, manual-ui+openfoot+research).
      Reverify 5 érintett nap (08-08, 08-09, 11-28, 11-29, 12-09), 0 hiba;
      `dedupe fixtures` 2026: 0 csoport, 0 biztonságos, **0 kockázatos** pár.
- [x] S29 Tartalékcsapat-ikrek (B = II = 2 = Jong) egyesítése: **24 pár**
      (`identity merge-team --via-alias`, azonos ország/nem/korcsztály/ág, S29
      bizonyítékkal). A legnagyobbak: Ajax II ← Jong Ajax, PSV II ← Jong PSV,
      Villarreal B ← Villarreal II, AZ II ← Jong AZ, Osasuna II ← Osasuna B,
      Espanyol II ← Espanyol B, Mallorca II ← Mallorca B, Slovan Bratislava II ← B,
      Sparta Rotterdam II ← Jong Sparta, valamint az MLS Next Pro és norvég
      tartalékcsapatok (Portland/Atlanta/Columbus/STL/Colorado/Minnesota/Houston,
      KFUM, Viking, Dinamo Zagreb, Getafe, Valencia, Real Oviedo, Asteras Tripolis,
      Sarpsborg 08). A merge-ek **99** azonos-versenyű duplikátum-meccset hoztak
      felszínre (főleg Villarreal 8, Ajax/PSV/Espanyol/Sparta/Osasuna/Mallorca
      v1-data_only vs research exact pár; azonos eredmény) → `dedupe fixtures
      --from 2000-01-01 --to 2027-12-31 --apply` 99 merge, utána dry-run 0 pár.
- [x] S30 Névvariáns-ikrek egyesítése: **24 pár** — női csapatok W/(női)/(W)
      névvariánsai (AaB, Athletic Club, Brann, Malmö FF, Switzerland U17,
      Faroe Islands U19, Lithuania U19, Ukraine U19, Heerenveen, Ter Leede II,
      Burnley, Köln, Arsenal (női)), azonos nevu/környezetű női kupa-klubok
      (Durham Cestria, Leafield Athletic, Liverpool Feds, Mancunian Unity,
      Marine Academy Plymouth, Redditch Borough, SJR Worksop, Winchester City
      Flyers), Al Fateh ← Al Fateh FC, Petrojet ← Petrojet-Suez, Burnley ←
      Burnley FC (1960–67 európai kupa). `Arsenal W` országa GB-ENG → GB
      (egységes angol klub-konvenció, adminisztrált script + rollback). A merge-ek
      11 további duplikátum-meccset hoztak felszínre → `dedupe fixtures --apply`,
      utána 0 pár.
      Az Athletic Club merge 3 cross-competition duplikátumot hozott felszínre
      (Liga F [research] vs Primera División Femenina [v1-import], 2026/27):
      3 kézi `dedupe pair` a research Liga F sorba, azonos idővel és
      eredménnyel (S30b). Reverify 274 + 173 + 3 nap, 0 hiba; integrity
      **OK — de ADATHIÁNY**. Maradó, tudatosan nyitott: a Primera División
      Femenina 2026/27 másik 21 v1-meccse (az ellenfél-csapatnevek eltérő
      névvariánsai miatt még nem azonosított duplikátumok) — külön női-Liga F
      konszolidációs szelet.
- [x] S31 Női Liga F 2026/27 konszolidáció (a S30b-ben nyitva hagyott
      szelet): a spanyol női élvonal 2026/27-e két verseny-entitás alatt élt
      (research: `Liga F`, v1-import: `Primera División Femenina`), és a
      research csapatnevei is variáltak. **10 csapatvariáns merge-elve**
      `--via-alias` bizonyítékkal: Badalona (női) ← Levante Badalona W + FC
      Badalona; Logroño (női) ← Logroño United (W); Tenerife (női) ← UD Tenerife
      (W) + UDG Tenerife W; Madrid (női) ← Madrid CFF W + Madrid CF W;
      Deportivo Alavés (női) ← Alaves N; Athletic Club (női) ← Ath. Bilbao;
      Deportivo La Coruña (női) ← Deportivo A Coruna. Ezután a maradék **21**
      `Primera División Femenina` 2026/27-es meccs átírva a `Liga F` 2026/27
      szezonba (`match_competition_reassign`, audit + old_row + rollback
      script; a régi szezonban 0 meccs maradt). A `dedupe fixtures` **12**
      duplikátum-párt (v1 vs research, azonos idő/eredmény — köztük az S30b-ben
      kézzel kezelt 3 is a szabályos úton) merge-elt; utána 0 csoport.
      A Liga F 2026/27 így **114** meccs (egyetlen verseny alatt). Reverify
      131 nap, 0 hiba; integrity **OK — de ADATHIÁNY**.
- [x] S32 v1-import idegen klub-hivatkozások átkötése (a C-csoport 2
      blokkolt meccsének forrás-egyeztetése + a vele azonos gyökerű hiba):
      a v1 crosswalk több azonos nevű külföldi klubot kötött hazai klubok
      helyére. **3 csapatiker merge** (`--via-alias`): Tigres FC → Tigres
      (CO), Leones del Norte → Leones (EC), Racing FC Union Luxembourg → Racing
      (LU). **1 523 csapat-hivatkozás** (761 home + 762 away) átkötése
      `match_team_relink` auditált scripttel (old_row + rollback), 16
      (rossz entitás → helyes entitás, verseny) párosra:
      Liverpool GB → Liverpool FC UY (Liga AUF 649 + Libertadores 2),
      Barcelona ES → Barcelona SC EC (Liga Pro 792 + Libertadores 19),
      Nacional PY → Nacional UY (3), Cerro Porteño PY → Cerro UY (3),
      Santander ES → Racing UY (4) és Racing LU (National Division 24),
      Tigres UANL MX → Tigres CO (Primera B 5 + Copa Colombia 2),
      Leones Negros MX → Leones CO (Primera B 3 + Copa Colombia 2) és Leones EC
      (Liga Pro 2), Atlético Mineiro BR → Atlético FC CO (2) és Atlético FC EC
      (Liga Pro Serie B 10), Dep. Quindio GB → Deportes Quindío CO (1).
      Ezután `dedupe fixtures --from 2000 --to 2027 --apply`: 11 merge (utána 0
      csoport, 0 kockázatos); reverify **1 401 nap, 0 hiba**.
      Eredmény: `FOREIGN_TEAMS_DOMESTIC_COMPETITION` 2 → **0** (a C-csoport
      mindkét meccse felszabadult), withheld 2 522 → 2 520 (a 2 520 blokkoló mind
      `MATCH_RESULT_REQUIRED` S317 hold). Megj.: a reverify közben a daemon
      12:38–12:44 között 36 új meccset és 2 új függő identitás-review-t
      (CD FAS, Lion City Sailors) hozott létre; a 11 ideiglenes
      `DUPLICATE_NATURAL_KEY` kapu-sor elavult volt (a jelenlegi azonos
      természetes kulcsú aktív csoport 0) — 6 nap reverify-ja után 0.
- [x] S33 XX országú válogatottak ország-pótlása: **273 csapat** (15 579 meccs)
      zárt, kézi országnév→ISO358 táblával (France → FR, Turkiye → TR, UAE → AE,
      Czechia → CZ, Congo DR → CD, Chinese Taipei → TW, Republic of Ireland → IE,
      North Macedonia → MK, Curacao → CW, St. Kitts and Nevis → KN; Anglia →
      GB-ENG, Skócia → GB-SCT, Wales → GB-WLS, Észak-Írország → GB-NIR).
      Auditált `team_country_correction` + `entity_country_correction` (273 +
      273 sor, old_row, policy, rollback script). A 273 csapat mind csak
      nemzetközi (XX/INT/EUR országú) versenyben játszik → a FOREIGN szabály nem
      érinti, a kapu-állapot változatlan. XX csapat: 725 → **452** (a maradék
      klubok — Universitario, Zamalek, Newcastle Jets, skót amatőr csapatok —,
      valamint a hiányzó ST/VI kódú Sao Tome E Principe és U.S. Virgin Islands).
      Megj. operatív: a lemez 408 MB szabadeddig telt a reverify-körök alatt
      (PostgreSQL temp), ezért a generált Cargo inkrementális cache törölve
      (`rust/target/debug/incremental`, 9,2 GB, újragenerálható) — 10 GiB
      szabad hely; a futó postgres adatbázist nem érintette.
- [x] S17 18 függő identitás-review lezárása (B5): 9 csonk-merge (Lens, Saint-Malo,
      Toulouse, Nantes, Strasbourg, Marseille, Fleury 91, Burnley, CS Dinamo), 8 új
      forrás-ref, Sporting San José ország XX→CR, 18 döntés. Függő review: **18 → 0**.
      A nagy ikerpárok (Arsenal W / Arsenal (női), Köln W / Köln (női), Al Fateh FC /
      Al Fateh, Mallorca B / Mallorca II, Villarreal B / Villarreal II, Petrojet-Suez /
      Petrojet, Burnley FC Women) szándékosan külön szeletre maradtak.
- [x] S18 Première Ligue (női): 15 duplikátum-csoport (v1 14:00 placeholder vs research
      pontos idő, azonos eredmény) merge-elve a több forrású sorba. Integritás újra zöld.
- [x] S19 Nem ISO országkódok megszüntetése: Rajasthan United IND→IN, Al Nassr KSA→SA,
      majd IND/KSA/ROM/TAI sorok törlése (0 hivatkozás). Csak az `INT` maradt.
- [x] S20 Lassú dedupe SQL javítása (`duplicate_fixture_groups`): a nap-szűrő a `keyed`
      CTE-be került (szemantikailag azonos, mert egy duplikátum-csoport minden tagja
      ugyanazon a napon van). Mért hatás: 1336,7 ms → **0,56 ms** (EXPLAIN ANALYZE,
      2026-12-10; a régi terv az egész 1 236 301 soros `core.match`-et aggregálta).
- [x] S16 Verseny-ország besorolás: 114 nemzetközi verseny NULL → `XX`, 17 hazai
      verseny NULL → valódi ország (Elite One CM, skót Ligakupa GB-SCT, Carabao GB-ENG,
      Serie C B/C IT, Copa Colombia CO, Copa Sudamericana XX, Torneo Federal AR,
      Mocambola MZ, ABFA AG, Kings Cup IT/TH, USL Championship Play Off US,
      Felkészülési XX, UEFA U19 női XX). 13 NULL maradt: mind 0 meccses, kétértelmű
      nevű sor (2. liga, Szuperliga, Vysshaya Liga, Premiere Division, …).
- [x] S15 Kuwait U23 review-pár: YPYOUEU6 → Kuwait U23 / KW, ULvtOuns → Saudi Arabia U23 / SA,
      Saudi Arabia U23 entitás+csapat ország SA; a 3 meccses Kuwait U23 [XX] duplikátum beolvasztva
      (32 meccs), a 3 érintett nap újraellenőrizve.

## 4. Audit-bizonyíték (ops.audit_event, 2026-12-16)

| Action | Policy | Sor |
|---|---|---:|
| `season_create` | primera-nacional-2016-season-2026-12-15 | 1 |
| `match_season_correction` | primera-nacional-2016-season-2026-12-15 | 11 |
| `match_dedupe_merge` | al-najma-duplicate-2026-12-15 | 2 |
| `match_dedupe_merge` | (cli `dedupe pair`: Mitre 6, Al Okhdood 5) | 11 |
| `entity_country_correction` | al-shorta-sy-2026-12-15 | 1 |
| `match_team_relink` | kenya-police-caf-2026-12-15 | 2 |
| `team_country_correction` | usl-championship-country-2026-12-15 | 4 |
| `referee_null_backfill` | referee-null-backfill-2026-12-15 | 11 985 |
| `dedupe_archive_survivor_fix` | dedupe-archive-survivor-2026-12-14 | 11 |
| `match_team_repoint` | al-najma-saudi-repoint-2026-12-15 | 163 |
| `team_merge` | (cli, merge-team) | 12 |
| `team_country_correction` | twin-country-fill-2026-12-14 | 6 |
| `team_country_correction` | foreign-withheld-team-country-2026-12-15 | 20 |

## 5. Záró mérés

- Meccsszám: 1 236 314 → **1 236 301** (a 13 összeolvasztott duplikátummal).
- Publish gate (a Kuwait-szelet után): 696 194 `verified_publish`, 537 250
  `provisional_publish`, 2 857 `withheld`.
- FOREIGN-blokkolt withheld: 82 → **2** (a 20 csapat országkódja és a cross-border
  allowlist után). A maradó 2 a C csoport rossz csapat-hivatkozása.
- `footballctl integrity`: **verdict: OK — de ADATHIÁNY** (kemény hiba nincs).
  - duplikált kickoff-csoport 0, duplikált fixture-csoport 0, feloldatlan
    cross-source duplikátum 0, árva provenance 0, aktív ref összevont entitásra 0,
    aktív match-ref meccs nélkül 0, failed job 0, nyitott breaker 0.
  - adathiány: 215 lejárt `scheduled` eredmény nélkül, 0 lezárt eredmény nélkül;
    2 azonos csapatpár azonos pillanatban és 879 azonos napon (review-jelzés,
    cross-source névváltozat), 18 függő identitás-review.
- Reverify: a 20 javított csapat érintett napjai (275 nap) + a cross-border
  ligák 26 meccsének napjai (26 nap) → **0 hiba**.
- `cargo fmt --all --check`: EXIT 0.
- `cargo clippy --workspace --all-targets -- -D warnings`: EXIT 0, 0 figyelmeztetés.
- `cargo test --workspace -- --test-threads=1`: EXIT 0, **139 teszt-bináris, 919 teszt,
  0 bukás**. (A párhuzamos futás a megosztott teszt-DB zár miatt megakadt, ezért a
  soros mód kötelező.)

**Útközben talált és javított kemény hiba:** az Al Akhdoud → Al Okhdood merge
után 5 fixture-pár duplikálódott (a v1 `date_only` 14:00 sorok + a kutató-forrás
pontos idejű sorai ugyanarra a napra). Mind az 5 pár összeolvasztva a pontos
idejű, fordulóval ellátott sorba (`match_dedupe_merge` 5); ezután a
`duplikált fixture-csoport` 0.

## 6. Üzemeltetési lépések (felhasználói jóváhagyással)

- **v1 launchd jobok kikapcsolva.** `hu.footballapp.hints` és
  `hu.footballapp.predictionreport`: `launchctl bootout`, a plistek átnevezve
  `~/Library/LaunchAgents/<label>.plist.disabled-20261216`-ra. A napi
  `Cannot find module 'pg'` hiba megszűnt. Visszaállítás: a plist
  visszanevezése `.plist`-re, majd `launchctl bootstrap gui/$UID <plist>`.
- **Daemon újratelepítve** (`scripts/install-footballd-agent.sh`): új bináris
  sha256 `bc2521ed08448f97…`, a worker PID 25106, `/v1/health` ok. Ezzel a
  cross-border szabály a napi tickekben is él; a korábbi PID 920-es példány a
  régi binárist futtatta.
- **Install script hiba javítva:** a `run.sh`-t generáló heredoc escape nélküli
  `$(security find-generic-password …)`-t tartalmazott, ezért a telepítés
  behelyettesítette az OpenFoot API-kulcsot a fájlba. Most escape-elt, a kulcs
  futásidőben a Keychainből jön; a `run.sh`-ban nincs plaintext kulcs.
  A repóban és a git historyban nincs benne a kulcs (ellenőrizve: csak az
  `of_live_` prefix szerepel a dokumentációban).

## 7. Nyitva maradt / következő döntési pont

- C csoport 2 meccse forrás-ellenőrzést igényel (nem ország-hiba, hanem rossz
  verseny- és csapat-hivatkozás). A v1-import mindkettőnél egyedüli forrás:
  - `Liga AUF` [UY] 2026-07-19, Cerro Porteño (PY) – Racing de Santander (ES), 1-0.
    Webes ellenőrzés (2026-12-16): létezik `Racing – Cerro` **barátságos** meccs
    (365scores, racingdealma.com.ar), azaz a verseny valószínűleg nem Liga AUF,
    és az ellenfél inkább Racing Club (AR), nem Racing de Santander (ES).
  - `Primera B` [CO] 2026-07-24, Tigres UANL (MX) – Leones Negros (MX), 0-1:
    mexikói csapatpár kolumbiai bajnokság alatt — a verseny vagy a csapatok
    hivatkozása hibás.
  Egyik sem javítható kitalálás nélkül: külön forrás-egyeztetés + verseny/relink
  döntés kell, addig withheld.
- A 2026-12-14-i B1 audit maradék amerikai kupa-klubjai (~30 entitás) nem blokkolnak,
  de országkódjuk hibás; külön, alacsonyabb prioritású szelet.
- `dedupe fixtures --from 2026-07-01 --to 2026-12-31` dry-run: 691 csoport,
  693 biztonságos pár, 18 kockázatos — külön jóváhagyandó szelet.
- Azonos-napos élő + `canceled` pár (387) triázs: mind a 387 `canceled` sor
  `duplicate_placeholder=true` archivált placeholder, **0** valódi (nem
  placeholder) leállított pár ugyanazon a napon ugyanarra a csapatpárra —
  nincs teendő.
- **v1 launchd jobok**: `hu.footballapp.hints` és `hu.footballapp.predictionreport`
  naponta hibára fut. A v1 repó csak olvasható referencia, ezért vagy a v1
  `node_modules` javítása (v1 írás), vagy a két agent kikapcsolása kell — külön döntés.

### Záró mérések (S16–S33 után)

- Meccs: **1 235 618** (a daemon 12:38–12:44 közötti köre 36 új meccset hozott, -
közben 18 duplikátum archiválva) (a C7 duplikátum-köteg 554 sorral csökkentette: 439
  azonos-napos, 144 dátumon-átnyúló, 5 kézi pár, 1 limit-próba; a korábbi
  19 merge ezen felül van).
- Publish gate: **695 275** `verified_publish`, **537 265**
  `provisional_publish`, **2 520** `withheld`.
- Duplikátum: `duplikált kickoff-csoport: 0`, `duplikált fixture-csoport: 0`,
  `feloldatlan cross-source duplikátum: 0`; a `dedupe fixtures` dry-run
  **0** kockázatos párt lát (a 2 ellentmondó pár S28-ban forrással lezárva).
- Függő identitás-review: **18 → 0**. FOREIGN-blokkolt withheld: **2** (a két
  forrás-ellenőrzést igénylő C-csoportos meccs).
- `XX` országú csapat: 1 727 → **452** (S27: 956 klub, S33: 273 válogatott
  ország-pótlás; a maradék 452-ből 366 meccsel bíró, többsége klub és vegyes
  entitás); nem ISO országkód: 4 → **0** (csak `INT`).
- `footballctl integrity`: hard hiba mind 0; `verdict: OK — de ADATHIÁNY`.
  Maradó, tudatosan nyitott blokkolók (S32–S33 után): `MATCH_RESULT_REQUIRED`
  2 516 (mind `S317_unresolved_result` hold alatt, forrás-adathiány).
  `FOREIGN_TEAMS_DOMESTIC_COMPETITION`, `PENS_WITHOUT_ET`,
  `MATERIAL_SOURCE_CONFLICT`, `SAME_TEAM_BOTH_SIDES` blokkoló **0**
  (`RESULT_STATUS_INVARIANT`, `DUPLICATE_NATURAL_KEY`: **0**;
  `lezárt, eredmény nélkül`: **0**). Függő identitás-review: **2** (a daemon
  12:51-i köre: CD FAS, Lion City Sailors — új, még döntés előtti).
- `lejárt, scheduled, eredmény nélkül`: **205** — mind 2026-12-10 és 12-15
  közötti meccs (a hét utolsó napjai), a források még nem publikáltak
  eredményt rájuk. Kitalált eredmény nem kerül be; a pótlás forrásból
  (`result-fill`) vagy a következő ingest-kör dolga.

---

## 8. Rendezési kör — 1. szelet: Git rendezés (2026-12-16)

- Kiinduló: a `feat/v1-gapfill-2026-08-elott` ág 88 committal a `main`/az
  `origin/main` előtt; minden más branch (7 helyi, 21 távoli) be volt épülve.
  Időközben a `bdc0730` commit (`scripts/v2-imports.sh`) a jelenlegi ágra került.
- Végrehajtva (felhasználói jóváhagyással):
  - [x] `main` fast-forward `1179288` → `bdc0730`, push `origin/main`-re.
  - [x] Új munkaág: `chore/rendezes-2026-12-16` a `main` tetejéről.
  - [x] 7 helyi branch törölve (csak a `main` és a `chore/rendezes-2026-12-16` maradt).
  - [x] 20 távoli branch törölve (`feat/*`); `origin/main` maradt, `git fetch --prune` után
    `git branch -a` csak `main` + `chore/rendezes-2026-12-16` + `origin/main`.
  - [x] Ellenőrzés: `git status --short --branch` tiszta;
    `main` = `origin/main` = `bdc0730`.
- Dokumentáció: `docs/superpowers/plans/2026-12-16-rendezes-es-refaktor-terv.md`.
- Következő döntési pont: a 2. feladat (mappák/fájlok) szeleteinek jóváhagyása.

## 9. Rendezési kör — 2. szelet: Mappák és fájlok rendezése (2026-12-16)

- [x] `scripts/`: 167 dátumozott egyszeri artefaktum `git mv`-vel
      `scripts/archive/2026-12/` (166) és `scripts/archive/2026-11/` (1) alá;
      a 38 állandó eszköz a `scripts/` gyökérben maradt. Hivatkozás-frissítés
      168 fájlban (dokumentációk + archív scriptek).
- [x] Ellenőrzés: `scripts/archive` belső `scripts/...` hivatkozásai közül
      0 nem létezik; `README.md` scripthivatkozásai mind léteznek; a maradó
      14 nem létező hivatkozás történelmi terv / külső v1-research script /
      példa, nem futó parancs.
- [x] `docs/`: `ORA-LEFEDETTSEG-2026-12-04.md` → `docs/research/2026-12-04-adatlefedettseg.md`;
      `v1-project-offboarding-2026-12-04.md` → `docs/decisions/2026-12-04-v1-project-offboarding.md`;
      hivatkozások frissítve.
- [x] Regenerálható helyi gyorsítótárak törölve (jóváhagyással):
      `rust/target` (17 GB), `apps/.build` (282 MB), `apps/FootballApp.xcodeproj`.
      Szabad hely: 9,2 GiB → 26 GiB. A futó `footballd` (PID 25106) az agent-binárból
      fut, érintetlen; `backups/`, `data/`, `notes/` érintetlen.
- Dokumentáció: a rendezési terv 2. pontja KÉSZ-re állítva.
- Következő döntési pont: 3. feladat (egyszerűsítés/refactor) felmérésének jóváhagyása.

## 10. Rendezési kör — 3. szelet: Egyszerűsítés, refactor, gyorsítás (2026-12-16)

- [x] 3a `/v1/teams`: EXPLAIN ANALYZE 3 938 ms → 83 ms (47×), azonos találatok;
      UTC-határ + `idx_match_kickoff`, jsonb aggregátum, logó top 400-ra.
      Teszt: `team_query` 2/2 zöld (új ablak/gate-határ teszt).
- [x] 3b `/v1/ops/status`: N+1 megszűnt (`list_source_statuses`), 7×2 → 1 query;
      `worker_repos` 24/24 zöld, új teszt a policy+kísérlet+breaker összevonásra.
- [x] 3c `daily-check.sh`: SC2164 javítva, shellcheck 0 warning.
- [x] 3d `footballctl` main.rs 3 983 → 1 989 sor: dedupe/backfill/identity/
      worker/v1-import modulokba bontva, clippy zöld.
- [x] Teljes Rust kapu: fmt EXIT 0, workspace clippy EXIT 0,
      `cargo test --workspace -- --test-threads=1` EXIT 0.
- Megjegyzés: közben a megosztott munkakönyvtárban külső folyamat is commitolt
      (`b981186`, `aaf00a6`), ezért néhány itteni változás azokban a commitokban
      szerepel; minden változás megvan, a fa tiszta, a branch pusholva.
- Következő döntési pont: 4. feladat (research rész) hatóköre és szeletei.

## 11. Rendezési kör — 4. szelet: Research integráció (2026-12-16)

- [x] Audit: `docs/operations/2026-12-16-research-audit.md` — integrációs
      pontok, talált hibák, adatállapot-elemzés, nyitott javaslatok.
- [x] `scripts/precheck-research-days.py`: országkód-kanonizálás a v2
      összehasonlításhoz (ISO3→ISO2, ENG/WAL/SCO/NIR→GB, INT→XX), helyi nap
      a kickoff időzónájából, `.env` betöltése, új stale-open mérőszám.
- [x] `scripts/research-sync.sh` komment + `docs/operations/research-source.md`
      és `research-sync.md` frissítve (letiltott launchd ágensek, worker
      discovery 1440 / refresh 360 perc, `v2-imports.sh`).
- [x] Adatállapot: 83 lejárt research-kapcsolt scheduled/live sor; 78 forrás-
      adathiány, 5 finished-UID esetéből mind duplikátum/placeholder/rossz
      nemi hozzárendelés -> nincs biztonságos eredménypótlás, DB nem módosult.
- [x] Ellenőrzés: `python3 -m py_compile` EXIT 0, `bash -n` EXIT 0,
      `cargo test -p football-ingest --test research --test research_materialize`
      EXIT 0 (15 + 5 teszt).
- Következő döntési pont: 5. feladat (teljes backend átnézése).

## 12. Rendezési kör — 5. szelet: Backend audit és gyorsítás (2026-12-16)

- [x] `docs/operations/2026-12-16-backend-audit.md`: crate-enkénti audit,
      auth-lefedettség (minden üzleti handler `authorize`-olt; health/openapi
      publikus), SQL-paraméterezés, production `unwrap/expect` = 0 kérésúton.
- [x] API párhuzamosítás `tokio::join!`-nal: `/v1/day/{date}`,
      `/v1/team/{id}`, `/v1/competition/{id}`, `/v1/player/{id}`,
      `/v1/ops/status` — a független olvasások együtt futnak.
- [x] Teljes Rust kapu újrafuttatva: `cargo fmt --all --check` EXIT 0,
      `cargo clippy --workspace --all-targets -- -D warnings` EXIT 0,
      `cargo test --workspace -- --test-threads=1` EXIT 0 (139 bináris,
      934 sikeres teszt, 0 bukás). Egy korábbi futásban a `worker_loop`
      időzítés-érzékeny tesztje egyszer elbukott; izoláltan és teljes
      futásban zöld (flake).
- Következő döntési pont: 6. feladat (új reform-ág előkészítése).

## 13. Rendezési kör — 6. szelet: App-reform előkészítés (2026-12-16)

- [x] `main` fast-forward `bdc0730` → `adf7c02`, pusholva; a
      `chore/rendezes-2026-12-16` ág helyi és távoli törlése (beépült).
- [x] Új ág: `feat/app-reform-2026-12-16` a `main`-ről, pusholva.
- [x] `docs/superpowers/plans/2026-12-16-app-reform-elokeszites.md`:
      kiinduló állapot, kliens-leltár, architektúra, reform-szabályok,
      nyitott kérdések a reform indulásához.
- [x] Teljes rendezési terv lezárva: mind a 6 pont KÉSZ; a rendezési kör
      teljes Rust kapuja zöld (139 bináris / 934 teszt); a Swift tesztek
      ebben a körben nem futottak (a kliensfájlok nem változtak).
- Következő döntési pont: a felhasználó válaszai a reform céljáról és
      első szeletéről.


## 14. Research advanced metrikák: teljes team_statistics feltárás és valós adatok (2026-12-16)

- [x] Adatfeltárás: 15 192 research meccs JSON, ebből 10 668 tartalmaz team_statistics
      ESPN blokkot (32 kulcs: birtoklás, passzok/pontosság, beadások, hosszú labdák, védés,
      blokkok, szerelések, labdaszerzések, felszabadítások, lapok, lesek, tizenegyesek).
      A fact.match_team_stats 0 soros volt (nem volt bekötve a kanonikus írás).
- [x] Ingest: research detail parser -> match_team_stats megfigyelés -> normalized ->
      canonicalize write_team_stats (forrásonkénti teljes csere, fact.match_team_stats).
      Új helper: research_insight::team_stats_rows (ESPN + FotMob formátum, 2 unit teszt zöld).
- [x] Backfill CLI: footballctl team-stats-import --from --to [--apply]; integrációs teszt
      a teszt-DB-n (dry-run, apply, audit, idempotencia) zöld. Dev visszatöltés:
      388 meccs / 19 286 sor (2026-12-10..15: 46-56 sor/meccs; 2026-12-16: 6 meccs 8 sor).
      A 2026-01..07 research doksik nincsenek kanonikus source-refhez kötve -> nem
      találgatunk, külön identity döntés.
- [x] Új végpont: GET /v1/match/{id}/team-stats; OpenAPI 46 útvonal, contract fixture
      (tests/fixtures/contract/match-team-stats-response.json) + Rust és Swift dekód teszt.
- [x] GET /v1/team/{id}/metrics: valós research mezők (birtoklás, passzok, passzpontosság,
      védés/védési arány, beadás, hosszú labda, blokk, szerelés, labdaszerzés, felszabadítás,
      tizenegyes, les) + team_total/league_total + 11 összefüggés (birtoklás, passzpontosság,
      passzok, lapok, tizenegyes, piros lap) W/D/L és no_win arányokkal. Éles API teszt:
      200, 0,09-0,31 s, 29-31 metrika, 5-6 összefüggés; hiányzó adat kimarad.
- [x] Kliens: ReformDetailedStatsView (birtoklás-kiemelés, kategóriás animált sávok,
      fallback alap mezőkre), radar bővítés, MatchAdvancedMetricsCard a meccs részletezőben
      (két csapat ligaátlaghoz képest, erősségek/gyengeségek, összefüggés W/D/L sávok),
      TeamMetricsCard animált sávokkal és magas/alacsony címkékkel.
- [x] Ellenőrzés: Swift Core 209 teszt / 35 suite zöld; FootballAppTests 136/136 zöld;
      cargo fmt --check EXIT 0; cargo clippy --workspace --all-targets -- -D warnings EXIT 0;
      API openapi 7/7 + match_micro_contract 4/4 zöld; footballctl team_stats_import teszt zöld.
- [x] Teljes Rust workspace teszt: cargo test --workspace -- --test-threads=1 EXIT 0
      (142 futtatott teszt-bináris/eredménysor, 946 sikeres teszt, 0 bukás).
- [x] Daemon újraépítve/telepítve (PID 61078, /v1/health OK), app újraépítve/telepítve
      és elindítva (PID 61195); élő API: /v1/match/{id}/team-stats 200, 0,01 s;
      /v1/team/{id}/metrics 200, 0,09-0,31 s. Az app UI-teszt nem futott (a UI-test
      runner TCC/automation hibája miatt külön script szükséges).
- Következő döntési pont: 2026-01..07 research doksik identity-kötése (külön döntés),
  2026-12-16-i hiányos team_statistics pótlása és a player stats Goals prevented/saves
  aggregálása a kapus metrikákba.


## 15. Research adatpótlás, advanced metrikák és teljesítmény-kör (2026-12-16 este)

- [x] 2026-01..07 research doksik kötése: új footballctl research-match-link
      (exact kickoff+csapatnév, vagy azonos helyi nap + date_only placeholder);
      fuzzy nélkül, dry-run + auditált apply. Eredmény: 3 489 link (2 199 exact +
      1 290 date_only), 0 ütközés, 6 791 nincs pár. Integrációs teszt 2/2 zöld.
- [x] team-stats-import backfill 2026-01..07: 3 489 meccs / 195 360 sor.
      A fact.match_team_stats összesen 215 058 sor / 3 881 meccs.
- [x] 2026-12-16 research collect-only frissítés: 10 meccs teljes 23 kulcs/oldal
      team_statistics (előtte 6 meccs csak 4 kulcs); team-stats-import: 460 sor /
      10 meccs. 2026-12-16: 10 meccs × 46 sor.
- [x] Kapus metrikák: játékos Saves + Goals prevented aggregálás (Aug-Nov),
      új goals_prevented metrika, valós save_pct; Arsenal élő teszt: 37 metrika,
      saves 2.0 (13), save_pct 81%, goals_prevented 0.17 (9).
- [x] xG fallback: match_shots xG, majd játékos Expected goals (xG) / xG
      Non-penalty összeg a team-metrics, meccs-részletező és pre-match xG-hez;
      a 2026-12-i ESPN xG hiány továbbra is őszintén hiány.
- [x] Teljesítmény: 0047-0050 migrációk (match csapat/verseny+kickoff indexek,
      match_player_stats keeper/xG partial indexek, source_entity_ref entity
      index, ops.integrity_cache tábla); sargable UTC-határok; verseny-játékos,
      csapatlista és játékos-adatlap lekérdezés átírva; integritás riport
      szekvenciális + tartós cache (1h TTL, stale-while-revalidate); daemon pool
      jit=off, force_custom_plan, work_mem=32MB; startup prewarm eltávolítva.
      Dev/test DB: ALTER DATABASE ... SET jit=off; lemezfelszabadítás
      (rust/target/debug/incremental + Homebrew cache, ~10 GB szabad hely).
- [x] Kliens párhuzamos betöltés: DayModel, MatchDetailModel, TeamSheet,
      CompetitionDetailModel. Mért meleg API-idők: day 0,05-0,20 s, teams
      0,04-0,15 s, team 0,05-0,33 s, metrics 0,055-0,22 s, competition 0,19-0,22 s,
      player 0,02-0,15 s, search 0,13 s, ops/status cache-ból 0,013-0,036 s.
- [x] Teljes Rust kapu: cargo fmt --all --check EXIT 0; cargo clippy --workspace
      --all-targets -- -D warnings EXIT 0; cargo test --workspace --
      --test-threads=1 EXIT 0 (143 eredménysor, 948 sikeres teszt, 0 bukás).
- [x] Swift Core 209 teszt / 35 suite zöld; FootballAppTests 136/136 zöld
      (a párhuzamos betöltés után újrafuttatva).
- [x] Daemon és app újraépítve/telepítve/újraindítva; élő ellenőrzés:
      /v1/health OK, team-stats 200, metrics 200 (37 metrika, kapus mezők),
      ops/status a cache-ból azonnali.
- [ ] Manuális UI vizuális ellenőrzés a futó appban (UI-tesztek a TCC/automation
      hiba miatt külön scripttel futtathatók).
- Következő döntési pont: a maradék 6 791 2026-01..07 research doksi párosítása
  (névváltozatok/eltérő időpontok) külön identity döntéssel; a 2026-12-i xG
  külső forrásának kérdése (FotMob 403 mellett) külön adatforrás döntés.
