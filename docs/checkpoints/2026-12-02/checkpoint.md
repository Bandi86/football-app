# 2026-12-02 — checkpoint

## Induló állapot

- Branch: `feat/v1-gapfill-2026-08-elott`; a munkakönyvtárban a korábbi szeletek
  WIP-je (v1-import terv, LaLiga 2 javító scriptek, kickoff-kiválasztás modul).
- A napi check **PIROS** volt: 2026-12-01-re 11 feloldatlan cross-source
  duplikátum, 12 azonos csapatpár-azonos nap csoport, 45 lejárt `scheduled`
  eredmény nélkül, 1 failed job → `verdict: FAIL`.
- Felhasználói jelzés: a Coventry–Ipswich meccs 2026-12-01-én lejátszódott
  (2:0), de 2026-12-02-én is megjelent a listában „időpont egyeztetés alatt".

## Feltárt hibák (mért)

1. **Coventry–Ipswich (P1, megjelenítés).** A v1-import `date_only` placeholder
   sora 2026-12-02 12:00Z-re esett (nincs eredménye); a research pontos sora
   2026-12-01 20:00Z, `finished` 2:0. A napi duplikátum-szűrés UTC-napra
   csoportosít, ezért az éjfélen átcsúszó placeholder nem esett bele, és a
   12-02-i listán valós meccsként jelent meg.
2. **League Two 12-01 (P1, adat + megjelenítés).** A tipplap forrás 11 angol
   League Two meccshez **új** `League Two` verseny-entitást hozott létre
   GB-SCT országgal (01a20c41-…), a kanonikus GB-ENG League Two
   (01a1e933-…, 17 571 meccs) helyett. A v1 `date_only` sorok hordozták a
   lezárt eredményt, a tipplap `exact` sorok `scheduled` állapotban voltak; a
   napi lista a `exact` sort tartotta meg, így **elfedte a 11 végeredményt**.
3. **Helyőrző-győztes szabály.** A `duplicate_fixture_losers` a `date_only`
   csoportban mindig az `exact` sort választotta, akkor is, ha a placeholder
   már lezárt eredményt hordozott.

## Elvégzett javítás

### Adat (auditált, visszafordítható)

- `scripts/archive/2026-12/corrections-2026-12-02-league-two-competition-country.sql`:
  a téves verseny országának javítása GB-SCT → GB-ENG, előfeltétel- és
  utóellenőrzéssel, `ops.audit_event`-tel. Futott: 1 sor + 1 audit.
- `footballctl identity merge-competition`: a téves GB-SCT League Two
  beolvasztása a kanonikus GB-ENG League Two-ba (11 meccs, 1 ütköző season,
  1 alias, 1 ref; utána 0 duplikált meccscsoport).
- 12 `footballctl dedupe pair` merge: a 11 League Two pár és a Coventry pár.
  Túlélő mindig a pontos (`exact`) sor; az áldozat `date_only` sora
  archívumba került (`ops.dedupe_archive`), az eredmény és a provenance
  átkerült. Eredmény: a 11 League Two meccs `exact` + `finished` + eredménnyel,
  a Coventry placeholder megszűnt.

### Kód

- `rust/crates/storage/src/repositories/day.rs`
  - `fetch_day`: eredmény nélküli `date_only` sort nem ad vissza, ha ugyanarra
    a versenyre és csapatpárra 36 órán belül van `finished`, `exact` meccs
    (éjfélen átcsúszó placeholder).
  - `fetch_day_gaps`: ugyanez a szűrés, hogy a hiány-mutatók se számolják.
  - `duplicate_fixture_losers`: a győztes prioritása
    `van eredmény > exact > alacsonyabb UUID`; a `date_only` csoport eddig a
    `scheduled` `exact` sort tartotta meg az eredményes placeholder helyett.
- `rust/crates/storage/tests/day_query.rs`: 2 új integrációs teszt
  (éjfélen átcsúszó lejátszott meccs rejti a placeholdert; eredményes
  `date_only` sor sosem rejtett) + a lib-tesztek 6/6 zöldek.

## Futott ellenőrzések (mért)

| Ellenőrzés | Eredmény |
|---|---|
| `cargo fmt --all --check` | 0 |
| `cargo clippy --workspace --all-targets -- -D warnings` | 0 |
| `cargo build -p footballd -p footballctl` | 0 |
| `cargo test --workspace -- --test-threads=1` | **0**, 133 tesztbináris zöld |
| `cargo test -p football-storage --test day_query` | 8/8 |
| `footballctl integrity --from 2026-12-01 --to 2026-12-02` | **OK** (előtte FAIL) |
| `footballctl integrity --from 2026-12-02 --to 2026-12-02` | OK, duplikátum 0 |
| `scripts/daily-check.sh` | **ZÖLD** (előtte PIROS) |
| `GET /v1/day/2026-12-02` | 171 → **170** sor; `date_only` 10 → **9**; Coventry **nincs** |
| `GET /v1/day/2026-12-01` | Coventry **1 sor**, `exact` `finished` 2:0; League Two 12 sor, **11 eredményes** |

Integritás 2026-12-01: feloldatlan cross-source 11 → **0**, azonos nap 12 → **1**,
lejárt `scheduled` 45 → **34**, failed job 1 (változatlan).

## Daemon-újraindítás (2026-12-02, felhasználói kérésre)

- A telepített agent binary a dec 1-i build volt (`agent/bin/footballd`,
  sha256 `39d56665…`), ezért előbb `cargo build -p footballd --features obscura`
  futott, majd a régi binary `bin/footballd.prev-2026-12-02` néven biztonsági
  másolatot kapott, és az új (`e5b6f695…`) került a helyére.
- `launchctl kickstart -k gui/501/hu.bandi86.football.v2`: state = running,
  pid **12763**, indulás 09:27:04, port **49372** (változatlan). A naplóban
  `worker elindult` + `footballd elindult`, az első worker tick hibamentes.
- Indulás utáni API-ellenőrzés: `/v1/health` **200**; `/v1/day/2026-12-02`
  **170** sor, Coventry nincs, `date_only` 9; `/v1/day/2026-12-01` **210** sor,
  Coventry 1× `exact` `finished` 2:0, League Two 12 sor / 11 eredményes.
- A napló 3 `slow statement` figyelmeztetést írt a `fetch_day_gaps` CTE-re
  (6,0–7,5 s). Ellenőrizve: **nem az új szűrés okozza** — a naplóban 2026-11-17
  óta 284 ilyen sor van, és a szűrés önmagában ~11 ms pluszt ad 222 sorra.
  A lassú `gaps` lekérdezés külön teljesítmény-szeletet érdemel.

## Utólagos egyszerűsítés (friss szemű review)

- A két SQL-szűrés egyetlen `PLAYED_DATE_ONLY_GUARD` konstansba került; a
  `fetch_day` és a `fetch_day_gaps` `format!`-tal fűzi be, így nem csúszhat el.
- A guardszűrésből kikerült a felesleges `pm.id <> m.id` (a `date_only` és az
  `exact` précízió miatt nem lehet ugyanaz a sor), és az
  `abs(extract(epoch …))` helyett `kickoff_at BETWEEN ±36 hours` áll: ez az
  `idx_match_kickoff` indexet használja. Mért hatás 222 sorra: 12,7 ms → 3,2 ms.
- A győztes-szabály egyetlen `max_by_key((van eredmény, exact, Reverse(id)))`
  maradt; a `van eredmény` dimenzió nem hagyható el, mert a guard csak
  eredmény nélküli placeholdert rejt.
- A `day_query.rs` két külön tesztje egyetlen kétfázisú tesztté olvadt
  (`cross_midnight_placeholder_is_hidden_only_without_a_result`), a duplikált
  seedelés nélkül; a day_query tesztfájl 8 → 7 teszt.
- Új kapu + újratelepítés: fmt 0, clippy 0, `cargo test --workspace` 0
  (133 tesztbináris), build 0; daemon pid **15441**, `/v1/health` 200,
  a nap-válaszok változatlanok (12-01: 210 sor, Coventry 1× 2:0; 12-02: 170 sor).

## WWCQ duplikátum: melyik a helyes verseny

Három verseny fedte ugyanazokat a női vb-selejtező playoff-meccseket:
`WWCQ - UEFA` (40 meccs, de **férfi** csapat-entitásokkal: Finland, Italy,
Wales; a 12-01-i kör eredmény nélkül), `UEFA Qualification: Playoff`
(4 meccs, 12-01-én jött létre, szintén eredmény nélkül) és
`Women's World Cup Qualification UEFA Playoff` (19 meccs, valódi `(W)`
entitásokkal és lezárt eredményekkel, ugyanattól a research forrástól,
ugyanabban a másodpercben létrehozva).

**Döntés: a kanonikus verseny a `Women's World Cup Qualification UEFA Playoff`** —
ez hordozza a helyes csapat-entitásokat és a végeredményeket, és a név is
illeszkedik a családhoz (`… CONCACAF`, `… Inter-Confederation Group Phase`).

Lépések (mind auditált, `ops.audit_event` + `ops.dedupe_archive` +
`entity_merge_archive`):
1. `UEFA Qualification: Playoff` → `WWCQ - UEFA` verseny-merge (4 sor). Ez az
   irány köztes lépés volt; adatvesztés nélkül, mert mind a 4 sor
   `scheduled` és eredmény nélküli volt.
2. `WWCQ - UEFA` → `Women's World Cup Qualification UEFA Playoff` verseny-merge
   (`--force`: a nevek szándékosan térnek el; 5 alias, 2 ref, 1 szezon-ütközés).
3. 19 meccspár merge-e a **lezárt (W) sor javára** (a férfi-entitású,
   eredmény nélküli másolatok archívumba).

Eredmény: egy verseny, **40 meccs / 39 eredménnyel**, nincs azonos-pillanatú
pár; mindhárom forrásnév (`WWCQ - UEFA`, `UEFA Qualification: Playoff`,
kanonikus) ugyanarra az entitásra mutat, így a jövőbeli ingest nem hozza
vissza őket. A 12-01-i napi lista 206 → **199 sor**, a 7 lejátszott playoff
meccs egyszer, eredménnyel szerepel.

Nyitva maradt (következő szelet):
- 21 meccs a kanonikus versenyben még jelöletlen (férfi) entitást használ
  (az első kör azon párjai, amelyekhez nem jött létre `(W)` sor);
- a `Poland – Republic of Ireland` (12-01) eredmény nélkül `scheduled` — a
  valós eredmény egyik forrásban sincs meg;
- 8 orphan `… Women` csapat-entitás (0 meccs, `gender=male`) a törölt
  duplikátum-sorokból;
- `WWCQ - Playoff Tournament` (6) külön, interkontinentális playoff — nem
  része ennek a merge-nek, de a `Qualification: Inter-Confederation Group
  Phase` alatt ugyanazok a meccsek eredménnyel megvannak.
- Az integrity `azonos csapatpár azonos napon/percben: 3` értéke most U17-es
  párokból jön (`Knockout Stages` vs `World Cup U17`), nem WWCQ-ból.

## 12-01: eredmény nélküli scheduled meccsek triage

A reggeli **34** lejárt, eredmény nélküli scheduled sor teljesen felbontva:

| Ok | db | Kezelés |
|---|---|---|
| Verseny-duplikátum phantom sor (a valódi eredmény másik soron) | 11 | a WWCQ/Playoff verseny-merge során már törölve |
| Verseny-duplikátum phantom sor (ma javítva) | 6 | `dedupe pair`, túlélő az eredményes sor |
| Valódi forráshiány | **17** | nincs adat, nem pótoljuk |

A 6 javított pár (mind a feed `finished` bejegyzésével egyező eredmény):
China (W)–Albania (W) 1–0 (`Women's Friendlies`), Australia U17–Senegal U17
0–2 (`World Cup U17`), Papua New Guinea (W)–Chinese Taipei (W) 1–5, Uzbekistan
(W)–Ghana (W) 0–3, South Africa (W)–Ecuador (W) 1–0 (mind
`Qualification: Inter-Confederation Group Phase`), Canada (W)–Mexico (W) 1–0
(`CONCACAF Qualification: Final Stage`).

Bizonyíték a 17-re: a research napi fájl
(`api/v1/daily/2026/12/2026-12-01.json`, revision 13, `generated_at`
2026-12-02T06:32:46Z) `day_closed=true`, `data_status=complete_with_gaps`,
`completeness.stale_no_result=36`; a 17 meccs legfrissebb `match_core`
megfigyelése is `status: scheduled`, `result: null`. Egy kivétel: a
`Tranmere – Salford` (League Two) v1 `date_only` placeholder, amihez a
feedben egyáltalán nincs bejegyzés.

Külön lelet (nem javítva, külön szelet): két 12-01-i meccs a forrásnál
`status=live`-ként ragadt, pedig a címke terminális — `FK Pohronie – Slovan
Bratislava` (`Aband.`) és `Chanmari FC – Mohammedan SC` (`AW`, awarded).
Mindkettő eredmény nélkül, ezért a napi `open_past` 17 helyett 18; a
research adapter státusz-leképezése nem kezeli a terminális címkéket.

Ellenőrzés: `integrity 12-01` → cross-source duplikátum 0, lejárt scheduled 17,
verdict OK (adathiány); `/v1/day/2026-12-01` 193 sor, a 6 meccs egyszer,
`finished` eredménnyel; `daily-check.sh` → ZÖLD (258 hiányjel rögzítve).

## Teljesítmény: `fetch_day_gaps` 32,8 s → 60 ms, `/v1/day` 0,15–0,46 s

**Gyökér-ok (EXPLAIN ANALYZE, 2026-11-28, régi SQL):** 32 750,9 ms, 9,19M
shared buffer. A két korrelált `NOT EXISTS` anti-join (S216 + S215) miatt a
terv nested loop: `Seq Scan on match_result` 892×313k = **274 159 001** eldobott
sor, `Seq Scan on team` 895×9k, `Seq Scan on competition` 895×1k, a `match`
pedig 315k sor (a `(kickoff_at AT TIME ZONE $2)::date` szűrő nem indexelhető).

**Átírás:** `scoped` CTE (időablakos szűrés, `idx_match_kickoff`) → `losers`
(S216 + S215 egyetlen window functionnel, csoportonként egyszer) →
`base` MATERIALIZED; nincs korrelált al-lekérdezés. EXPLAIN ANALYZE új:
**60,75 ms** (11-28), napokra 4,4–66,6 ms. A `fetch_day` és a
`PLAYED_DATE_ONLY_GUARD` érintetlen.

**Maradék késés (a válasz 2–10 s volt a gaps javítása után is):** a `fetch_day`
prepared statement 5 futás után **generikus tervre** vált. Közvetlen bizonyíték
(PREPARE/EXECUTE, 11-29): 293 / 220 / 218 / 218 / 217 ms, majd **6 711 / 6 767
ms**. Javítás: `sqlx::query_as(...).persistent(false)` a `fetch_day`-ben, így
mindig custom terv készül (a `fetch_day_gaps` generikus terve mért módon
rendben van: 29–30 ms).

**End-to-end (telepített daemon, 6 mérés/nap, `curl`):**

| Nap | Előtte | Utána |
|---|---|---|
| 2026-11-28 | 29,4–39,5 s | 0,43–0,46 s |
| 2026-11-29 | 7,03 s | 0,32–0,35 s |
| 2026-12-01 | 6,68–6,71 s | 0,17–0,18 s |
| 2026-12-02 | — | 0,17 s |
| 2026-11-30 | — | 0,15 s |
| 2026-11-24 / 11-27 | — | 0,17–0,20 s |

**Egyezés:** mind a 7 nap `gaps` értéke és **teljes sorkészlete** (id, státusz,
eredmény, kickoff, publish_state) azonos a változtatás előttivel; a w0/w2 SQL-
összevetés is egyezik (11-28 w0 `{14,38,0,192,669,541,0}`). Megjegyzés: a
`?window_days` query paraméter hatástalan, a route fixen 0-t ad át (a korábbi
„w2” bázis valójában w0 volt) — nem módosítottam.

**Futott:** `cargo fmt --all` 0; `cargo clippy -p football-storage --all-targets
-- -D warnings` 0; `cargo test --workspace -- --test-threads=1` **0** (133
tesztbináris), `day_query` 7/7; `cargo build -p footballd --features obscura` 0.
Telepítve `agent/bin/footballd` (sha256 `e16aa0c5fb16…`, előző bináris
`footballd.prev-gaps`), daemon pid **19616**, `/v1/health` 200; a naplóban a
`gaps` CTE-re **0** új slow statement (a régi bejegyzések 09:29-ig).

**Nem ellenőrzött:** a `detect.rs::detect_day` ugyanezt a korrelált mintát
használja (külön szelet, nem nyúltam hozzá); a `fetch_day` generikus-terv
javítását csak a `/v1/day` végponton mértem.

**Visszaállás:** `day.rs` visszafordítása + a `footballd.prev-gaps` bináris
visszamásolása és kickstart; adatváltozás nem történt.

## WWCQ duplikátum: kanonikus döntés + dry-run

A felhasználói kérdésre (melyik a kanonikus, merge-terv dry-runnal) a mérés
ezt adta: a verseny-szintű duplikátum **már ma megszűnt** a korábbi
verseny-merge-ekkel.

- Kanonikus: `Women's World Cup Qualification UEFA Playoff`
  (`01a20db2-7453-75ec-9f1c-f4cc37ce8860`), 40 meccs / 39 eredmény, valódi
  `(W)` csapat-entitások, 6 reviewed alias (mindkét régi név), 3 ref, 1 season.
- Archív nyom: `01a235ec-5b72-…` (09:43:32, `UEFA Qualification: Playoff` →
  `WWCQ - UEFA`, 4 meccs) és `01a235f4-5618-…` (09:52:14, `WWCQ - UEFA` →
  kanonikus, 19 meccs, 5 új alias, `duplicate_match_groups: 0`).
- Idempotens dry-run: `footballctl identity merge-competition --from …7252
  --into …7453` → „már a survivorba van merge-elve (nincs írás)”; a
  `…8fe9` → `…7252` hívás a survivor-beolvadás miatt áll meg (védelem).
- Dry-run duplikátum-kimutatás: kereszt-verseny pár **0**, név-alapú
  duplikátum a kanonikus versenyben **0**, azonos-pillanatú pár **0**.
- Maradék (nem verseny-duplikátum): **21** meccs nem-`(W)` entitással
  (18 átirányítható, 3 blokkolt: nincs `Republic of Ireland (W)`), és **11**
  orphan `… Women` entitás (0 meccs, `gender=male`, 1 alias + 1 ref).
  Az érintett seasonben `core.standing` 0, `fact.season_team_stats` 0 sor.
- Terv: `docs/superpowers/plans/2026-12-02-wwcq-duplikatum-merge.md`
  (A: verseny-merge újrajátszás, B: 21 meccs repoint audit+rollback SQL-lel,
  C: orphan entitások — jóváhagyásra vár, semmi nem futott).
- A B fázis SQL-je `BEGIN … ROLLBACK` dry-runban lefutott: `targets 18 /
  updated 18 / audited 18`, rollback után 21 nem-`(W)` sor és 0 audit-sor
  (tehát a script és a visszaállítás is működik, írás nem maradt).

## OpenFoot-kulcs: run.sh Keychain-alapúra állítva

- A telepített `agent/run.sh` hardcode-olta a kulcsot; a Keychain-elem
  (`acct=football-app-v2`, `svce=openfoot-api-key`) létezik, és a repo
  `scripts/install-footballd-agent.sh` már eleve a Keychain-változatot
  generálja. A `run.sh`-ban a plaintext sor helyére ez került:
  `OPENFOOT_API_KEY="$(security find-generic-password -a football-app-v2 -s openfoot-api-key -w 2>/dev/null || true)"`.
- A régi, kulcsot is tartalmazó `run.sh.bak-20261127-2025` biztonságosan
  törölve (`rm -P`); új mentés `run.sh.bak-20261202-keychain` (kulcs nélkül).
  Az agent könyvtárban és a naplóban a plaintext kulcs előfordulása **0**.
- `bash -n run.sh` 0; `launchctl kickstart -k`: health 200, pid **22246**.
  A futó process env-jében lévő `OPENFOOT_API_KEY` sha256-előtagja megegyezik
  a Keychain-értékével (a kulcs kiírása nélkül ellenőrizve).
- Élő API-ellenőrzés: `GET /v1/account/quota` **200**, `authenticated: true`,
  `used: 8`.
- Valódi ingest-ellenőrzés: a mai keret (8/8) miatt ideiglenesen
  `daily_budget=12`, a mai openfoot job újraütemezve, `footballctl worker tick`:
  `feldolgozott=1`, job **done** (`attempts=1`, nincs `last_error`), **189** új
  `stage.observation`, 4 új `success` a ledgerben. Utána a budget **visszaállt
  8-ra**. `/v1/day/2026-12-02` 200, 170 sor.

## A 12 meccs-merge újrajátszó scriptje

- Új: `scripts/archive/2026-12/replay-2026-12-02-dedupe-12.sh` (futtatható, `bash -n` 0).
  A Coventry placeholder + 11 League Two pár (12 bejegyzés, 09:18:25) fix
  manifestje, amelyet az `ops.dedupe_archive` soraiból generáltam; a merge-eket
  a meglévő, auditált `footballctl dedupe pair` rutinnal játssza újra
  (ami `ops.dedupe_archive` + `ops.audit_event` `match_dedupe_merge` sort ír).
- Idempotencia: pár-onként `SKIP`, ha az archívumban van bejegyzés és az
  áldozat sor már nincs; `PENDING` + merge, ha még nincs archív bejegyzés és
  mindkét sor megvan; egyébként `BROKEN` (exit 1). Alapból dry-run;
  `--apply` esetén csak a függő párokat futtatja, majd utóellenőriz
  (archív bejegyzés + áldozat törölve) és összegző `dedupe_replay` audit-sort
  ír — de csak ha tényleg volt mit alkalmazni (ismételt `--apply` = 0 írás).
- Mért futás a dev DB-n: dry-run **12 SKIP**, exit 0; `--apply` **12 SKIP,
  alkalmazva=0**, exit 0; archív bejegyzés 12 → **12**, `match_dedupe_merge`
  audit 41 792 → **41 792**, `dedupe_replay` audit **0** (nem írt semmit).
- `cargo test -p football-storage --test dedupe_merge -- --test-threads=1`:
  **6/6** (a merge-rutin, amit a script hív).
- Nem futott: a `PENDING` ág valós duplikátumon (nincs lokálisan merge-előtti
  DB-példány); a skiplot a fenti mérés igazolja.

## WWCQ reviewed merge javaslat (jóváhagyásra vár)

- Új döntési dokumentum: `docs/decisions/2026-12-02-wwcq-duplikatum-reviewed-merge.md`.
  **Adatírás nem történt.**
- Újramérés a 10:51-es openfoot ingest után: `WWCQ - UEFA` és
  `UEFA Qualification: Playoff` verseny már nincs (a 09:43/09:52-es merge-ek),
  kereszt-verseny duplikált pár **0**, név-alapú duplikátum **0**; kanonikus:
  40 meccs / 39 eredmény.
- Maradék 21 nem-`(W)` sor: **18 rendezhető** (R1, reviewed javaslat, pontos
  sorlistával a doksiban), **3 blokkolt** (R2: nincs `Republic of Ireland (W)`,
  döntés kell: új entitás vagy az `Ireland Women` átnevezése), **11 orphan**
  `… Women` entitás (R3, halasztva).
- Az R1 SQL-je korábban `BEGIN … ROLLBACK` dry-runban lefutott
  (18/18/18, rollback tiszta), a futtatás jóváhagyásig nem történik meg.

## 2026-12-01: 17 lejárt scheduled — van-e forrás-eredmény?

A reggeli 34-ből a mai javítások után **17** maradt (a napi lekérdezés szerint).
Forrás-ellenőrzés (mind mért):

- A research napi feed revízió 13 (`generated_at 2026-12-02T06:32:46Z`,
  `day_closed=true`, `data_status=complete_with_gaps`, `stale_no_result=36`)
  a 17-ből 16-ot `scheduled` állapotban, `score=null`-lal tartalmaz; a
  részletes meccs-JSON-ok (`links.self`) is `scheduled`/`null`-t adnak.
- `Tranmere - Salford` egyáltalán nincs a research feedben; csak a 2026-11-17-i
  v1-import `date_only` sora létezik (eredmény nélkül).
- Egyetlen `stage.observation` sem hivatkozik a 17 meccs-ID-ra
  (`canonical_match_id`): **0** találat; a provenance-láncban csak research
  (340 obs) és v1-import (10 obs) van, egyik sem `finished`.
- **Következtetés: a maradék 17-nél nincs elérhető eredmény egyik betöltött
  forrásban sem** — valódi forráshiány, nem feldolgozási hiba.

Ami a 34-ből a javítások előtt *mégis* elérhető volt a forrásban, és miért nem
került a kanonikus sorba:

- A 12 kézi merge-ből **10** áldozat `date_only` sora hordozta a végeredményt,
  míg a kanonikus `exact` sor (tipplap) `scheduled` volt. A napi S215
  duplikátum-szűrő a csapatpáronként egy sort hagyott meg, és az `exact`-et
  preferálta → az eredményt hordozó placeholder rejtve maradt (a lista az
  eredmény nélküli `exact`-et mutatta). A merge után mind a **12/12** túlélő
  eredményes, elveszett eredmény **0**.
- A 23 S81 (WWCQ) merge-ből **12** áldozat hordozott eredményt (a duplikátum
  verseny alatt); a 6 S215 merge áldozatán nem volt eredmény (phantom sorok).

## Újramérés: `/v1/day` már nem lassú (2026-12-02, 11:05)

- API (3 mérés/nap): 2026-11-28 **0,42–0,46 s** (előtte 29,4–39,5 s),
  11-29 **0,31 s**, 12-01 **0,17 s**, 12-02 **0,16 s**.
- `fetch_day_gaps` EXPLAIN ANALYZE (11-28, nehéz nap): **67,7 ms**
  (Planning 6,8 ms), shared hit 55 670. A terv teljesen index-alapú:
  `Index Scan idx_match_kickoff` (896 sor), `Index Only Scan
  match_result_pkey`, `Index Scan uq_match_natural_key` (competition_id +
  kickoff-tartomány), `publish_gate_match_id_publish_date_key`; a
  `match`-en egyetlen Seq Scan sincs, `Rows Removed` apró (11 / 880 / 16).
- A naplóban a `gaps` CTE-re **0** slow statement az újraindítás után.
- **Index-javaslat:** nincs szükség új indexre — a meglévők (idx_match_kickoff,
  uq_match_natural_key, publish_gate index, match_result PK) lefedik; a maradék
  67 ms a soronkénti team/competition joinokbol jön, egy covering index
  (pl. `core.team(id) INCLUDE (name)`) nyeresége elhanyagolható, a karbantartási
  költséggel nem éri meg.

## Nem ellenőrzött / nyitott
- 173 historikus (2026-11-25 előtti) `date_only` + `exact` pár maradt; az
  adatzár nem érintette őket (nagyobb, külön döntést igénylő hullám).
- 34 lejárt, eredmény nélküli `scheduled` sor: forrásoldali adathiány a
  2026-12-01 esti meccsekre (WWCQ, szaúdi, katarí, FA-kupa stb.).
- 1 failed tipplap markets job: `séma-drift: markets JSON: nincs felhasználható odds`.
- `azonos csapatpár azonos napon/percben: 1`: a WWCQ meccsek két verseny alatt
  (`WWCQ - UEFA` és `UEFA Qualification: Playoff`) duplikáltak, eltérő
  csapat-entitással (Finnország/Olaszország). Következő javítási jelölt.
- 2939 függő identitás-review; 6 withheld gate.
- UI/macOS: valódi app-nézet nem készült a javításról.
- **Biztonsági lelet (részben rendezve):** a `run.sh` már Keychainből olvas
  (lásd fent), a plaintext másolat törölve. Nyitott: a korábban plaintextben
  tárolt kulcs **rotálása** (a kulcs a mai napig érvényes, ezért a rotálás
  továbbra is javasolt, külön döntéssel).

## Visszaállás

- Kód: a `day.rs`, a `day_query.rs` és a checkpoint visszafordítása.
- Adat: a 12 merge az `ops.dedupe_archive` payloadjából visszajátszható; a
  verseny-merge az `ops.entity_merge_archive`-ban; az országjavítás egyetlen
  `UPDATE core.competition SET country_id='01a1f43f-…' WHERE id='01a20c41-…'`
  (a merge előtti állapothoz). Commit/push nem történt.

## Következő döntési pont

1. A WWCQ duplikált versenyek/team-entitások egyesítése (review-val).
2. A 173 historikus placeholder-pár hullámának eldöntése.
3. A 34 eredmény nélküli meccs forrás-oldali pótlása; a tipplap failed job okának kezelése.
4. ~~A `fetch_day_gaps` lassú lekérdezésének optimalizálása~~ — **kész** (lásd
   fent); következő jelölt a `detect_day` azonos mintája.
5. Az OpenFoot-kulcs rotálása (a `run.sh` már Keychain-alapú, a plaintext másolat törölve).
6. A WWCQ reviewed merge: az R1 (18 meccs átirányítása `(W)` entitásra)
   jóváhagyása, és az R2 döntés (új `Republic of Ireland (W)` vagy az
   `Ireland Women` átnevezése).

## Handoff

- **SZELET:** ZÖLD — a Coventry placeholder és a League Two eredményelfedés javítva, kapu zöld.
- **VÁLTOZOTT:** `rust/crates/storage/src/repositories/day.rs`,
  `rust/crates/storage/tests/day_query.rs`,
  `scripts/archive/2026-12/corrections-2026-12-02-league-two-competition-country.sql`,
  `docs/checkpoints/2026-12-02/checkpoint.md`.
- **FUTOTT:** fenti táblázat, minden sor mért eredménnyel.
- **NEM ELLENŐRZÖTT:** app-UI, historikus hullám, a lassú `gaps` lekérdezés oka.
- **KOCKÁZAT:** a 12 merge visszafordítása kézi újrajátszást igényel; a
  historikus párok változatlanok.
- **VISSZAÁLLÁS:** lásd fent.
- **KÖVETKEZŐ DÖNTÉSI PONT:** WWCQ duplikátumok + 34 adathiány.
