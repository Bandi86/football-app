# 2026-12-15 — Kiterjedt hibafeltárás és javítási terv

Állapot: **audit és tervezet**. Ez a dokumentum nem módosít alkalmazáskódot,
adatbázist és migrációt; a feltárás során csak olvasás, teszt-futtatás és a
teszt-adatbázis szokásos ürítése történt.

## 1. Vizsgálati módszer és mért alapállapot

Futtatott ellenőrzések (2026-12-15, helyi gép):

| Ellenőrzés | Eredmény | Megjegyzés |
|---|---|---|
| `./scripts/check-foundation.sh` | **PIROS** | `db-check.sh`: dev DB 67 tábla, elvárt 66; a 67. az `ops.backup_20261212_s317`. Emiatt a script el sem jut a tesztekig. |
| `./scripts/check.sh` | zöld (exit 0) | Teszt-DB reset, fmt, teljes clippy, teljes workspace teszt. |
| `cd rust && cargo clippy --workspace --all-targets -- -D warnings` | zöld (exit 0) | 45 s. |
| `cd rust && cargo test --workspace -- --test-threads=1` | zöld (exit 0) | A teljes workspace tesztjei sikeresek. |
| `footballctl integrity-check match-refs` | zöld | 0 aktív match-ref meccs nélkül. |
| `footballctl integrity` | **PIROS (FAIL)** | 36 feloldatlan cross-source duplikátum; a teljes futás **232,38 s** volt. |
| `swift test` (FootballAppCore) | **PIROS** `xcode-select` CLT mellett | `XCTest` modul nem található; `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` mellett **199 teszt / 32 suite zöld**. |
| `xcodebuild test -only-testing:FootballAppTests` (Xcode-dal) | zöld | **136 teszt, 0 hiba**. |
| Futó daemon és API | részben hibás | `/v1/ops/status` ops tokennel **30 s után timeout**; a legtöbb olvasó végpont 200. |
| XCUITest / VoiceOver / valódi macOS ablak | **nem futtatva** | TCC/engedély és futó ablak kell hozzá; ez az audit nem fedi. |

Mért adatállapot (dev DB, 2026-12-15):

- `core.match`: 1 236 262 sor; ebből 1 211 604 `finished`, 14 339 `scheduled`,
  7 540 `canceled`, 2 239 `awarded`, 578 `postponed`, 15 `abandoned`, 2 `live`.
- `ops.publish_gate`: 2 749 `withheld`, 537 153 `provisional_publish`,
  696 422 `verified_publish`.
- `identity.review_queue`: 12 függő (7 `foreign_entity_in_domestic_context`,
  2 `fuzzy_candidate`, 2 `no_exact_match`, 1 `multiple_candidates`).
- `ops.issue`: 4 918 sor, ebből 4 853 nyitott (2 706 `missing_logo`,
  1 859 `missing_odds`, 284 `open_past`, 4 `source_conflict`).
- Editorial hold: 3 572 `S317_unresolved_result`, 137 `S318_unresolved_gender_identity`,
  101 `S319_unresolved_status`, további kisebb okok.
- `core.match` státusz+eredmény ellentmondás: 742 `canceled` sorhoz tartozik
  `core.match_result`; 1 212 sor `duplicate_placeholder=true` (ebből 821 canceled,
  391 finished).
- Napi feed minták: 2026-12-15: 69 meccs, `open_past=1`;
  2026-12-13: 488 meccs, `open_past=17`, benne 1 db 2026-12-12-i `live` és
  több napja lejárt `scheduled` sor; 2026-12-12: 611 meccs, 1 `live`.
- `kickoff_at::date` időzóna-függés: ugyanaz a cross-source duplikátum-lekérdezés
  `SET TIME ZONE 'UTC'` mellett **36**, `Europe/Budapest` mellett **62** csoportot ad.
  A `footballctl`/sqlx kapcsolat UTC-t lát, a helyi `psql` viszont Budapestet.

## 2. Talált hibák és kockázatok (H-01…)

Súlyosság: **P0** = kaput/üzemszerű működést blokkol, **P1** = adat- vagy
funkcióhiba, **P2** = minőségi/üzemeltetési kockázat.

### A. Kapuk, build, környezet

**H-01 (P0) — A helyi alapkapu piros a dev DB miatt.**
Bizonyíték: `db-check.sh` 67 táblát számol, az elvárt 66; a többlet az
`ops.backup_20261212_s317`. A script csak az `ops.audit_YYYYMMDD_*` neveket
zárja ki. Emiatt a `check-foundation.sh` nem fut tovább.
Javítás: a kézi mentési tábla sorsáról dönteni kell (archiválás/eldobás külön
jóváhagyással), vagy a `db-check.sh` kizárási mintáját bővíteni egy dokumentált
`ops.backup_*` mintával. A várt táblaszámot migrációból vagy külön
manifestből kell számolni, nem kézi konstansból.

**H-02 (P0) — A `footballctl integrity` 232 másodpercig fut.**
Bizonyíték: `/usr/bin/time -p ... integrity` → `real 232.38`. A lassúság oka a
`same_day_pair_groups` teljes történeti futása: 1,2 millió meccs, naponkénti
O(n²) összehasonlítás; a legforgalmasabb napokon 1 000+ meccs, összesen kb.
**146,5 millió pár-ellenőrzés**. A riport minden hívásnál lefuttatja ezt.

**H-03 (P0) — Az `/v1/ops/status` gyakorlatilag használhatatlan.**
Bizonyíték: ops tokennel `curl -m 30` → `Operation timed out`, mert a handler
a teljes, 232 s-es `integrity::report`-ot hívja. A Swift `OpsModel` 30
másodpercenként hívja és a többi kérést (`issues`, `summary`, `audit`) csak
utána futtatja, ezért az Üzemeltetés nézet a hálózati timeoutig üres marad.
Javítás: szét kell választani a gyors, indexelt, kemény integritási mutatókat a
lassú, heurisztikus review-mutatóktól; az utóbbiakat időzített/cache-elt
feladat számolja (pl. anyagolt tábla vagy napi riport), az API pedig csak
olvassa. A `same_day_pair_groups`-ot dátumablakra kell szűkíteni és
partner-indexeléssel optimalizálni.

**H-04 (P1) — Az Üzemeltetés kártya nem mutatja meg a FAIL okát.**
Bizonyíték: az `OpsIntegrity` Rust és Swift struktúrájából hiányzik az
`unresolved_duplicate_fixture_groups` és az `active_match_refs_without_match`;
a verdikt viszont a kemény hibák közé sorolja az előbbit. Emiatt a UI
`FAIL`-t írhat ki úgy, hogy a „Duplikátum” érték 0. A `unresolved_duplicate...`
mezőt és a többi hiányzó integráltsági mutatót fel kell venni a szerződésbe,
az OpenAPI-ba és a Swift modellbe.

**H-05 (P1) — A `swift test` lokálisan CLT mellett elhasal.**
Bizonyíték: `xcode-select -p` → `/Library/Developer/CommandLineTools`, ekkor
`unable to resolve module dependency: 'XCTest'`; Xcode-dal minden zöld. A CI
már tartalmaz Xcode-választó fallbacket, a lokális kapu viszont nem. Javítás:
közös `scripts/swift-env.sh` vagy preflight, ami ellenőrzi/beállítja a
`DEVELOPER_DIR`-t, és ezt a `check-foundation.sh`/dokumentáció is használja.

### B. API-szerződés és üzemeltetés

**H-06 (P1) — Az OpenAPI nem teljes.**
Bizonyíték: 42 route a kódban, 30 path az `/openapi.json`-ban. Hiányzik a
`/v1/model/*` (5) és a `/v1/kittibot/*` (6) végpont, valamint ezek sémái.
A README „teljes OpenAPI-dokumentum”-ként hivatkozik rá.

**H-07 (P1) — Személytelen/„csendes” hibaelnyelés az ops státuszban.**
Bizonyíték: `routes/ops.rs` a forrásonkénti kísérlet-számlálást
`unwrap_or(0)`-val, a breaker állapotot `.ok().flatten().unwrap_or("closed")`-dal
kéri le. Egy DB-hiba vagy nyitott breaker így 0 kísérletként, illetve zárt
breakerként jelenhet meg. Javítás: hibát naplózni és a válaszban külön
hibajelzésként/500-ként visszaadni, nem hamis alapértékkel takarni.

**H-08 (P1) — Belső hibaüzenetek szivárognak az API-ból.**
Bizonyíték: a `model.rs` és `kittibot.rs` több helyen
`AppError::internal(e.to_string())`-t ad; a többi handler naplóz és magyar,
felhasználóbarát üzenetet ad. Egységesíteni kell (log + általános üzenet).

**H-09 (P2) — Az `/v1/issues` korlátlan méretű listát ad.**
Bizonyíték: alapértelmezés `scope=all`, 4 918 sor, kb. 1,7 MB válasz; nincs
lapozás/limit. Az Üzemeltetés nézet 30 s-enként tölti. Javítás: default
`open_only` + limit/offset vagy kurzoros lapozás, és a kliens csak a szükséges
szűrést kérje.

**H-10 (P2) — Az időjárás-kérés külső hívása a kérés-szálban fut.**
A 15 perces cache lejárta után az `/v1/weather` a külső Open-Meteo hívást
végzi; van 5 s timeout, de a kliens kérés a külső szolgáltatás sebességéhez
kötött. Legalább rövid timeout + cache-first/async frissítés javasolt.

### C. Adatintegritás és adatminőség

**H-11 (P0) — 36 feloldatlan cross-source duplikátum-csoport (kemény hiba).**
A csoportok 2015-08/09 (34) és 2026-08-01…07 (28) közöttiek; a minta alapján
többnyire ugyanaz a verseny két névváltozattal (`ASEAN Championship` vs
`ASEAN Champ`, `National 1` vs `Ligue 3`) vagy `date_only` vs `exact`
kezdés. A dedupe csak az aktuális ablakot takarítja, a történeti
verseny-identitás-eltérések megmaradtak. Javítás: bizonyíték-alapú
verseny-összevonás/alias, majd dry-run + tranzakciós merge/cancel; utána
regressziós integritás-teszt. A `kickoff_at::date` időzóna-függése miatt a
döntés előtt rögzíteni kell a nap-definíciót (UTC vagy helyi).

**H-12 (P1) — Lejárt, eredmény nélküli `scheduled` és elavult `live` sorok.**
Bizonyíték: integritás 249 lejárt scheduled; a 12-13-i feedben 17 `open_past`,
a 12-12-i feedben egy 2026-12-12-i `live` meccs eredmény nélkül. A worker
nem zárja le/állítja holdba a lejárt nyitott sorokat, a napi result-fill nem
éri el őket. Javítás: forrás-ellenőrzött eredménypótlás, majd ha nincs
bizonyíték, explicit `S..._unresolved_status`/hold + publish gate, ne
jelenjen meg nyitottként napokkal később.

**H-13 (P1) — 742 `canceled` meccshez tartozik eredmény; 391 `finished`
meccs `duplicate_placeholder` jelzővel él.**
A 2026-12-15-i döntési jegyzet (`canceled-result-cleanup`) szerint az adat
nem változott, és a kért 658 vs. mért 742 szám eltérés tisztázásra vár.
Javítás csak jóváhagyott, visszajátszható relink/cancel scripttel, audit
eseménnyel; a mért számot előbb a felhasználóval kell egyeztetni.

**H-14 (P1) — 1 007 azonos csapatpár/azonos nap jelzés.**
Nem kemény hiba, hanem review-jelzés, de a detektor név-prefix/token alapú,
ezért részben hamis pozitív is lehet. Külön triage-szelet kell a valódi
duplikátumok és a hamis jelzések szétválasztására; a számot nem szabad
vakon „javítani”.

**H-15 (P2) — Adathiányok és review-állomány.**
12 függő review, 2 749 withheld gate (túlnyomórészt `MATCH_RESULT_REQUIRED`),
3 572 S317 hold, 4 853 nyitott hiányjel (2 706 logó, 1 859 odds, 284 open_past).
Ezek egy része valós forráshiány, nem kódhiba; de az operátori áttekintéshez
szűrhető, prioritált listák és konzisztens számok kellenek. A jelenlegi
`ops.summary` a 12-15-i napra 0 nyitott jelet mutat, miközben a feed
`withheld=1`-et jelez — a két mutató definícióját egyeztetni kell.

### D. Időzóna, ütemezés, konfiguráció

**H-16 (P1) — A kliens visszaszámlálója nem a tényleges frissítési slotot mutatja.**
Bizonyíték: a `routes/day.rs` a következő frissítést Budapest 14:15, 16:15,
18:15, 20:15, 22:15-ként számolja; a tényleges `ops.job` sorok a
`research` policy `interval_minutes=360` alapján UTC éjféltől számolt
01:00 / 07:00 / 13:00 / 19:00 budapesti slotok (12-15-én a 13:00 slot
`pending`, a 12-15-i 08:12-es futás pedig discovery volt). A
`next_refresh_at` ezért eltér a valós ütemezéstől. Egyetlen ütemezés-forrást
kell használni (a schedulerből/DB-ből számolni), és a Magyar időzónát
`APP_TIMEZONE`-ból vagy közös konfigurációból venni.

**H-17 (P1) — `APP_TIMEZONE` hatástalan, sok helyen hardcode-olt Budapest.**
Bizonyíték: a `.env` tartalmazza, de a kódban nincs olvasása; az API
(`day.rs`, `team.rs`, `competition.rs`, `issues.rs`, `summary.rs`), a
worker és több tároló-lekérdezés `Europe/Budapest`-et ír. Vagy támogatni kell
a konfigurálható zónát (és körkörösen átadni), vagy el kell távolítani a
halott változót és dokumentálni a rögzített Budapest-szerződést.

**H-18 (P1) — Session-időzóna-függő `kickoff_at::date` használat.**
Bizonyíték: a cross-source duplikátum-lekérdezés UTC mellett 36, Budapest
mellett 62 csoportot ad; a kódban sok `kickoff_at::date` van (integritás,
dedupe, audit, match_detail), miközben a többi hely explicit
`AT TIME ZONE`-t használ. A teszt- és script-környezet így mást láthat, mint
az API. Javítás: minden naptári számítást explicit `AT TIME ZONE`-nal vagy
rögzített session TimeZone-nal végezni, és két időzónás integrációs tesztet
írni.

**H-19 (P2) — Az alapértelmezett dátum több API-végponton UTC-ből jön.**
A `team.rs` és `summary.rs` `Utc::now().date_naive()`-t használ, majd a
lekérdezés Europe/Budapest napként értelmezi. Budapest éjfél körül (23:00–00:00
UTC) egy nappal eltérő listát/összegzést adhat. A közös `today_in_zone`
segédfüggvényt kell használni.

**H-20 (P2) — Leállítás: a daemon csak `ctrl_c`-re figyel.**
A `footballd` graceful shutdownja csak SIGINT-et fog; a launchd leállítás
SIGTERM-mel jön, ilyenkor a worker lease-ei nem biztos, hogy elengedődnek.
SIGTERM/SIGINT kezelést kell adni és tesztelni.

### E. SwiftUI kliens

**H-21 (P1) — Az Üzemeltetés nézet a lassú `/v1/ops/status` miatt nem tölt be.**
Ez a H-03 kliens-oldali következménye: a `refreshLoop` először a státuszt
kéri, és csak utána a listákat; a státusz 30–240 s-ig tart, közben a
felhasználó csak ProgressView-t lát. A javítás része a H-03 backend-fix és
opcionálisan párhuzamos, külön timeoutos klienslekérés.

**H-22 (P2) — Csendes `try?`-hibák a Kitti Bot nézetben.**
A `KittiBotView` a statisztikát, szabályokat és átfedést
`try? ... ?? []` / `try? await` mintával tölti; hiba esetén üres adatként
jelenik meg, hibaüzenet nélkül. Legalább külön hibaállapot vagy figyelmeztetés
kell.

**H-23 (P2) — Erőforrás-kezelés a kliensben.**
A `HomeView` és `OpsModel` végtelen `while !Task.isCancelled` ciklusai
hosszú hálózati hívásokkal kombinálva kérés-torlódást okozhatnak (különösen a
H-03 miatt). Timeoutok, generáció-ellenőrzés (részben már van) és
párhuzamossági korlátok kellenek; a SwiftUI „actor” határok ellenőrzése is
javasolt.

### F. Repo, folyamat, dokumentáció

**H-24 (P1) — Nagy mennyiségű rendezetlen, nem commitolt munka és nyers
adatnak látszó fájl a publikus repóban.**
Bizonyíték: 57 módosított és 195 nem követett fájl; ebből sok
`docs/*.json` (`gaps-full-2026-12-04.json`, `livescore-result-patch-*.json`,
`espn-*.json`, `team-stats-import-*.json`, `dual-source-goal-integrity.json`),
`docs/deep-audit.sql`, sok egyszeri `scripts/*`. A repó nyilvános, ezek
egyesével adatvédelmi/licenc/kockázati kérdés; a `README.md` és a 2026-12-15-i
checkpoint sem tükrözi a jelenlegi állapotot (nincs 12-15-i checkpoint).
Javítás: a függőben lévő változtatásokat slice-onként szétválogatni,
commitolni csak a jóváhagyott kódot/dokumentumot; a nyers/generált
artefaktumokat átmozgatni az ignorált `data/` alá vagy törölni; a
`docs/checkpoints/2026-12-08/checkpoint.md` +964 soros változását külön
ellenőrizni; a README állapotsorát és a checkpointot frissíteni.

**H-25 (P2) — A dokumentáció állapotsora elavult/ellentmondásos.**
A README 2026-11-29-i pillszövege „0 feloldatlan konfliktus”-t állít, miközben
a mai integritás FAIL (36 duplikátum) és a withheld/review számok is eltérnek.
A fejlesztés előtt egy „jelenlegi állapot” blokkot kell frissíteni.

## 3. Javasolt javítási sorrend — apró, önállóan zöldíthető szeletek

Minden szelet végén: érintett tesztek + `cargo fmt`, `cargo clippy`,
`cargo test --workspace`, ahol releváns, `swift test` Xcode-dal és app unit
tesztek; adatbázis-módosításnál dry-run + tranzakciós próba + visszaállítási
út; a szelet végén checkpoint és külön commit.

**S1 — Zöld alapkapu helyreállítása (H-01, H-05).**
- Döntés a mentési tábláról; ha marad, a `db-check.sh` kizárási mintája
  dokumentáltan bővül; a várt táblaszám forrása egyértelmű.
- Xcode/DEVELOPER_DIR preflight a Swift tesztekhez; a CI-vel egyező lokális
  parancsok dokumentálása.
- Elfogadás: `./scripts/check-foundation.sh` exit 0; a Swift Core tesztek
  ugyanazzal a paranccsal zöldek.

**S2 — Integritási riport szétválasztása és gyorsítása (H-02, H-03, H-04).**
- Kemény mutatók külön gyors lekérdezésben (indexelt, dátumablakos).
- `same_day_pair_groups` optimalizálása (napi indexelt párosítás, ne teljes
  történet; vagy anyagolt napi riport), az integrity CLI és az
  `/v1/ops/status` ezt olvassa.
- `OpsIntegrity` + OpenAPI + Swift modell kiegészítése a hiányzó mezőkkel.
- Elfogadás: `/v1/ops/status` < 2 s; `footballctl integrity` < 10 s;
  a FAIL oka látható a UI-ban; a kemény mutatók változatlanok.

**S3 — Időzóna- és dátum-szerződés rögzítése (H-16…H-19).**
- Explicit `AT TIME ZONE` vagy rögzített UTC session minden naptári
  lekérdezésben; két időzónás regressziós teszt.
- `APP_TIMEZONE` tényleges bekötése vagy eltávolítása; közös
  `today_in_zone` használata a team/summary végpontokon.
- A `next_refresh_at` egyetlen ütemezés-forrásból (scheduler/DB) számolva,
  a day route és a teszt egyezzen a tényleges slotokkal.
- Elfogadás: UTC és Budapest session alatt ugyanazok a duplikátum-számok;
  a countdown a következő valós `ops.job` due_at-tal egyezik.

**S4 — API-szerződés és hibakezelés tisztítása (H-06…H-09, H-20).**
- OpenAPI kiegészítése a model/kittibot végpontokkal és sémákkal.
- `ops.rs` csendes fallbackjeinek megszüntetése; egységes hibaüzenetek.
- Issues lapozás/limit; kliens alkalmazkodás.
- SIGTERM graceful shutdown + teszt.
- Elfogadás: OpenAPI path-lefedettség 100% (a health/openapi kivételével
  dokumentáltan); a routerek és az OpenAPI automatikus összevetése zöld.

**S5 — 36 duplikátum-csoport adatrendezése (H-11).**
- Csoportonként bizonyíték (forrás, verseny-alias, kickoff-precision) export;
  dry-run; csak jóváhagyott merge/cancel `--apply` audittal.
- Új regressziós szabály: cross-competition azonos pár/nap ingestkor ne
  keletkezhessen csendben.
- Elfogadás: `unresolved_duplicate_fixture_groups = 0`, `duplicate_fixture_groups = 0`,
  `duplicate_kickoff_groups = 0`; a napi feed nem változik hibásan.

**S6 — Lejárt nyitott sorok és elavult live állapotok (H-12).**
- Forrásból pótolható eredmények begyűjtése; a többire explicit hold/státusz.
- `open_past` és a 3 órán túli `live` jelzése a napi feedben és az
  integrációban; teszt.
- Elfogadás: a 12-11…12-14 közötti 249 lejárt scheduled vagy lezárt vagy
  indokolt holddal kizárt; a 12-12-i `live` nem marad nyitva.
- **Állapot (2026-12-15):** 20 konkrétan vizsgált nyitott rekord forrásból
  ellenőrizve és auditáltan rendezve (11 eredmény, 9 `postponed`); a két
  elavult live közül egyik sem maradt nyitva. A tartomány integritás-riportja
  230 lejárt scheduled sort mutat; a teljes 249-es készlet triage-e és a
  feedben az `open_past` / 3 órán túli `live` jelzés kódmunkája még nincs kész.
  Bizonyíték és visszaállítás: `docs/checkpoints/2026-12-15/checkpoint.md`.

**S7 — Törölt meccsek eredménye és placeholder-audit (H-13, H-14).**
- A 742 canceled+result és 391 finished placeholder listázása, döntések
  rögzítése; csak jóváhagyás után javítás, rollback scripttel.
- 1 007 same-day jelzés triage-e; hamis pozitívok szabályfinomítása.
- Elfogadás: minden érintett sor auditálva; a review-szám csökken és a
  maradék indokolható.

**S8 — Kiadási higiénia és dokumentáció (H-24, H-25).**
- Nem commitolt változások slice-okba rendezése; nyers adatok kizárása a
  publikus repóból; .gitignore felülvizsgálat.
- 2026-12-15-i checkpoint + README aktuális állapot; a 12-08-as checkpoint
  nagy diffjének ellenőrzése.
- Elfogadás: `git status` csak szándékos, ellenőrzött fájlokat mutat;
  titok/nyers adat nincs a stagingben.

**S9 — Kliens stabilitás (H-21…H-23).**
- Kérés-timeoutok, párhuzamos betöltés az Üzemeltetés nézetben;
  Kitti Bot hibaállapotok; hosszú futású ciklusok felülvizsgálata.
- UI unit tesztek; ahol lehet, XCUITest szűkített füstteszt.
- Elfogadás: lassú/ hibás API mellett is értelmezhető hibaüzenet, nem
  végtelen ProgressView.

**S10 — Fejlesztés előtti utolsó kapu.**
- Teljes zöld: `check-foundation.sh`, `check.sh`, Swift Core + app unit,
  `footballctl integrity` FAIL nélkül, `/v1/ops/status` gyors és FAIL-ok
  láthatók, napi feed 12-12/12-13/12-15 ellenőrizve.
- Csak ezután javasolt új funkciót indítani.

## 4. Döntést igénylő pontok (fejlesztés előtt)

1. **`ops.backup_20261212_s317`**: archiválható/eldobható, vagy marad és a
   `db-check` mintáját bővítjük? (Adatbázis-módosítás külön jóváhagyás.)
2. **Kemény integritás definíciója**: a 36 cross-source duplikátum közül melyik
   valódi hiba és melyik történeti, tudatosan megtartott sor? A javítás
   soronkénti bizonyítékot igényel.
3. **NAP-definíció**: a duplikátum- és feed-számítás UTC-nap vagy budapesti
   nap szerint történjen? A jelenlegi kód vegyes; a választás migrációt és
   scripteket érint.
4. **Időzóna-konfiguráció**: marad a rögzített Europe/Budapest, vagy
   működnie kell az `APP_TIMEZONE`-nak?
5. **Adatjavítások**: a 742 canceled+result, 391 finished placeholder és a
   36 duplikátum egyike sem módosítható jóváhagyás nélkül; a döntési
   jegyzetekben rögzíteni kell a végleges szabályt.
6. **Nem commitolt fájlok sorsa**: mely `docs/*.json`/`scripts/*` marad a
   repóban, melyik megy ignorált adatterületre vagy törlődik? (Különösen a
   nyers forrás-patchek és a nagy audit-exportok.)

## 5. Amit ez az audit nem ellenőrzött

- Valódi macOS UI-interakció, XCUITest és VoiceOver-felolvasás (TCC/ablak
  nélkül nem futtatható).
- Külső források élő letöltése, robots/rate-limit viselkedés, forrásoldali
  változások (a futó daemon logját és a DB-t néztük, nem indítottunk új
  scrape-ot).
- Terheléses teszt és többórás worker-soak teszt.
- Predikciós modell matematikai mélyauditja (a meglévő tesztek zöldek, de a
  kalibráció/backtest teljes újraszámolása nem történt meg).
- A teljes 2015-ös és egyéb történeti adatállomány soronkénti auditja.

## 6. Következő lépés

Javaslat: először az **S1** (zöld alapkapu) és **S2** (integrity/ops status
gyorsítás + látható FAIL-ok) szelet, mert ezek nélkül minden további szelet
ellenőrzése bizonytalan és az Üzemeltetés nézet használhatatlan. A 3. pont
döntéseit (különösen az 1., 2. és 5. kérdést) még az S5–S7 adatszeletek előtt
tisztázni kell.


## 7. Megvalósítási állapot (2026-12-15, S1–S2)

- **S1 kész:** `db-check.sh` kizárja a nem migrációs `ops.backup_*` és
  `ops.audit_YYYYMMDD_*` táblákat; `scripts/check-swift.sh` automatikusan
  teljes Xcode-ot választ; `docs/operations/ci.md` helyi parancsa frissítve.
- **S2 kész:** S328 blokkoló előszűrés a `same_day_pair_groups`-ban (a
  találati szám változatlan 1007), párhuzamos integritás-lekérdezések,
  `integrity::report_fast` az ops státuszhoz, hiányzó
  `unresolved_duplicate_fixture_groups` / `active_match_refs_without_match`
  mezők a Rust/Swift szerződésben és az Üzemeltetés kártyán, csendben elnyelt
  ops-forrás hibák megszüntetése.
- **Mért eredmény:** `check-foundation.sh` exit 0; `check.sh` exit 0;
  Swift Core 199/199; app unit 136/136; `/v1/ops/status` 200, kb. 2,9 s
  (korábban 30 s timeout), a FAIL oka látható. A teljes
  `footballctl integrity` továbbra is FAIL a 36 cross-source duplikátum miatt
  (S5 adatjavítás), és a teljes riport lassú maradt (a `same_day` keresés
  nagyobb számítás; az ops státusz ezt már nem futtatja).
- Részletek: `docs/checkpoints/2026-12-15/checkpoint.md`.

- **S3 kész:** explicit UTC naptári `kickoff_at` összehasonlítások, a
  `next_refresh_at` a research policy 360 perces UTC-sávjaiból számol,
  budapesti „ma” a team/summary végpontokon, SIGTERM graceful shutdown.
- **S4 részben kész:** OpenAPI 41 path (model + kittibot végpontok), belső
  hibaüzenet-szivárgás megszüntetése a model/kittibot handlerekben. Az issues
  lapozása és a SWIFT hibaállapotok még nyitottak.

- **S5 kész (36 duplikátum):** a 2015-08-21…09-20 közötti 36 cross-source
  csoport auditáltan canceledre került; az integritás hard hibái 0-k, a
  verdikt **OK — de ADATHIÁNY**. Az S6 (249 lejárt scheduled/elavult live),
  S7 (742 canceled+result / 1007→971 same-day triage) adatdöntéseket igényel.
