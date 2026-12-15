# 2026-12-12 — checkpoint

## Induló állapot (mért)

A felhasználó jelzése: sok meccs nem kap végleges eredményt, duplikált, időpont
nélküli vagy rossz napon jelenik meg; a korábbi javítások után is fennáll.

Mérés a dev DB-n és a futó API-n (2026-12-12 08:25):

- 12-12: **781** sor, ebből **130** `date_only`, **0** eredmény a nap elején;
- 12-13: **204** sor, ebből **203** `date_only` — ebből **13** valójában
  12-11/12-12-i meccs volt (rossz nap);
- 12-11: **196** sor, **40** lejárt `scheduled` (30 `date_only`);
- a 12-09…12-12 ablak integritása: **12 feloldatlan cross-source duplikátum**,
  1 azonos pillanatú pár, **FAIL**;
- a research forrás JSON-ja a Cruz Azul–Guadalajara meccset **lezárt 2–1**-ként
  tartalmazta, a kanonikus sor mégis `scheduled` volt, 0 eredménnyel;
- a daemon logban óránként ismétlődött:
  `ismeretlen csapat: review-sor nyílt, a meccsek kimaradnak — team=Guadalajara`.

## Feltárt gyökér-okok

1. **Csapat-ország inferencia név-ütközéssel.** A research liga JSON-jában nincs
   ország; a „Guadalajara" névre a spanyol `Guadalajara` (ES) entitás volt az
   egyetlen pontos találat, ezért a mexikói csapat ES kontextust kapott. Az
   identitás-őr emiatt a helyes `espn:219 → Chivas (MX)` refet is „idegennek"
   látta, review-ba tette, és a **teljes meccs kimaradt** (eredmény nem íródott).
2. **A kanonikus verseny országa nem került a kontextusba.** A research
   verseny-országa `INT`, a feloldott `Liga MX` entitás viszont MX. A
   csapat-kontextus csak a nyers `INT`-et látta.
3. **ESPN-linkelési őr túl szigorú.** A név-variáns link akkor is elutasította a
   jelöltet, ha annak **nem volt** ESPN-refje (csak livescore-ból jött). Emiatt a
   frissített research rekord második kanonikus sort hozott létre (Cruz Azul).
4. **A v1 `date_only` helyőrzők rossz napon/versenyben.** 665 történelmi és 13
   közeli esetben a helyőrző más napra esett, mint a pontos testvér; a feed
   ID-alapú dedupe-je ezt nem látta, mert más csapat-/versenyentitás alatt élt.
5. **A feed ID-alapú duplikátum-szűrése nem látja a név-variánsokat.** Azonos
   meccs két csapatentitás alatt (Machida / Machida Zelvia, J. League /
   Japanese J1 League) két sorral jelent meg.
6. **A korrelált SQL-guard teljesítménye.** Az új orphan-guard beágyazott
   `count(*)`-ja a teljes meccstáblát pásztázta (mért: 27 s / 768 sor).

## Elvégzett javítások

### Kód

- `ingest::canonicalize`
  - a csapat identitás-kontextusa hazai ligában a **liga országa** (cross-border
    ligáknál, pl. MLS US/CA, a tagországé); a tárolt ország továbbra is a
    megfigyelt kódból jön, így az `INT` nem lesz alias-ország;
  - a feloldott kanonikus verseny országa akkor is használt, ha a forrás `INT`;
  - `espn_id_conflicts`: csak **eltérő ismert** ESPN-ID esetén utasít el; a
    hiányzó ESPN-ref nem ütközés (a rekord kiegészíti a livescore-sort).
- `identity::linker` + `domain::identity`
  - determinisztikus klub-szuffix exact kulcs (`Perth Glory FC` → `perthglory`),
    csak azonos kontextusban és pontosan egy entitásnál; nem fuzzy merge.
- `storage::day`
  - orphan `date_only` guard: ±3 napon belül egyetlen pontos testvér esetén a
    helyőrző nem jelenik meg (versenytől függetlenül), batch-elt lekérdezéssel;
  - név-alapos azonos-napos feed-szűrés (`NameKey` előre számolva, blokkoló
    token-indexszel): csak akkor von össze, ha az egyik sor `date_only` vagy már
    van eredménye; **eltérő eredmény esetén nem rejt el semmit**.
- `db/migrations/0045_match_pair_kickoff_index.sql`
  - `(least(home,away), greatest(home,away), kickoff_at)` index a guardhoz.
- Tesztek: domain klub-token (1), linker klub-szuffix (1), storage feed-guard
  (2 integrációs + 11 unit), ingest ESPN/ország (2 unit), API routes változatlan.

### Adat (auditált)

- 4 célzott research refresh (12-09…12-12) az új binárissal; a 12-11-i futásnál
  **0** kimaradt csapat.
- Cruz Azul–Guadalajara: a research lezárt 2–1 eredménye a meglévő sorra került;
  a keletkezett második sor `dedupe pair`-ral archiválva (túlélő 10 provenance,
  lezárt 2–1).
- Austria Lustenau–TSV Hartberg: a DE `Bundesliga` alatti második sor az AT
  `Austrian Bundesliga` sorba merge-elve (azonos 0–5).
- 12 `date_only` helyőrző `canceled` + audit event (`duplicates-resolve --apply`).

## Mért eredmény (2026-12-12)

| mérőszám | előtte | utána |
|---|---|---|
| 12-12 feed | 768 | **750** |
| 12-12 `date_only` | 130 | **112** |
| 12-13 feed | 204 | **191** (13 rossz napos helyőrző elrejtve) |
| 12-11 duplikált névpár | 1 | **0** |
| 12-12 / 12-13 duplikált névpár | — | **0 / 0** |
| feloldatlan cross-source (12-09…12-12) | 12 | **0** |
| azonos pillanatú pár | 1 | **0** |
| integritás verdict | FAIL | **OK — de ADATHIÁNY** |
| Cruz Azul–Guadalajara | scheduled, nincs eredmény | **finished 2–1** |
| API /v1/day (meleg) | 0,4–0,7 s | **0,4–0,7 s** |

## Kapuk

- [x] `cargo fmt --all --check` → EXIT 0
- [x] `cargo clippy --workspace --all-targets -- -D warnings` → EXIT 0
- [x] `cargo test --workspace -- --test-threads=1` → **EXIT 0**
- [x] `cargo test -p football-storage --test day_feed_rule` → 2/2
- [x] `cargo test -p football-identity --test linker` → 14/14
- [x] `cargo test -p football-api --test routes` → 10/10
- [x] daemon újratelepítve és újraindítva (`scripts/install-footballd-agent.sh`)
- [x] `footballctl integrity --from 2026-12-09 --to 2026-12-12` → OK — de ADATHIÁNY

## Nem ellenőrzött / nyitott

- [!] **31 azonos-napos név-variáns pár** maradt az adatban a 12-09…12-12
  ablakban. A feed ezek közül a bizonyítottan azonosakat elrejti; az **eltérő
  eredményű** párok emberi döntést kérnek (nem olvasztottam össze).
- [!] **75 lejárt `scheduled`** a 12-09…12-12 ablakban, többségében `date_only`;
  a forrás JSON-ja is `scheduled`-et mond rájuk (valódi forrás-hiány).
- [!] **2586 lezárt, eredmény nélküli** sor a teljes archívumban; ez történelmi
  forrás-hiány, nem e szelet terméke.
- [!] **2870 függő review**, **3 failed job**, **3284 withheld gate** — változatlan
  backlog.
- [!] A név-alapos feed-szűrés **csak megjelenítés**; az adatot nem írja át.
- [!] A daemon indulásakor futó ingest alatt az első API-kérés lassabb lehet
  (mért 16 s), a worker befejezése után 0,4–0,7 s. Nem per-request regresszió.
- [!] A `date_only` jövőbeli meccseknél (12-13: 190/191) a forrás tényleg csak
  dátumot ad; ezért ott nincs idő, amit meg lehetne jeleníteni.

## Visszaállás

- Kód: az érintett fájlok `git checkout --`-tal visszaállíthatók (a munkafán
  korábbi, nem commitolt változtatásai megőrzendők).
- Index: `DROP INDEX core.idx_match_pair_kickoff;`
- Adat: a két merge az `ops.dedupe_archive`-ban teljes JSONB-vel megvan; a
  cancellet helyőrzők `ops.audit_event`-ben dokumentáltak; a research napi
  JSON-jából újraingestelhetők.
- Daemon: `scripts/install-footballd-agent.sh --uninstall`, illetve a
  `agent/bin/footballd.bak-*` mentések visszamásolhatók.

## Adatminőségi szeletek (S307–S313)

Ez a szakasz a nap közbeni adatminőségi munkát rögzíti. A fenti, feed-javító
szelet egy másik szálon készült, és ezt a fájlt közben felülírta; az itteni
sorok rövidített, mért összefoglalók, a részletes terv a hivatkozott
`docs/superpowers/plans/` fájlokban van.

- **S307 referee bootstrap:** 2 660 új referee entitás (audit 2 660, alias
  2 660, ref 2 660), pending 2 756 → 96; a 96 kizárt név a referee-canonical
  batché. Referee entitás 1 195 → 3 855. Ismert kódhiba: 4 `GB-SCT` sornál az
  `approve_create` nem ír országot (`review.rs`, `ctx` csak teamnél épül).
- **S307 referee canonical terv:** 47 csoport, 45 kanonikus, 45 variáns,
  6 HOLD; dry-run 0 írás.
- **S308 alias-lista:** 15 batch-pár, 12 elavult id javítva a túlélőre,
  utána 15/15 OK; új jelöltek: `Libertas` (3. entitás), `Saarbrücken` (3 élő).
- **S308b Al Ansar–Salam Zgharta:** 5 sor 5 külön szezon, nem duplikátum;
  18 azonos-szezonos csoport read-only ellenőrzése.
- **S309 C-lista:** 6 tartott csapat döntése (Al Ansar SA/LB, Al Najma
  BH/SA, Al Shorta + új SD, Police United + 2 új, Villa Dalmine); dry-run:
  3 új entitás, 77 meccs, 4 ország, 1 kihagyott. Apply nem futott.
- **S309b 37-es fix:** 2026-12-12 07:54-kor már lefutott (37 audit, 37/37
  helyes); újrafuttatás `INSERT 0 0`. A `withheld` FOREIGN halmaz 295 sorból
  144 valóban blokkolt, **151 elavult gate-sor** (értékelve a javítás előtt).
- **S310 XX-pótlás:** 33 sor, `to_fix 27`, `conflict 1` (`Kuwait U23`),
  `skipped 5` (névazonos iker), apply + rollback tranzakciós szimuláció OK.
- **S311 Linares:** ES 176 / CL 12 meccs; dry-run `to_fix 1`, szimulált
  apply + rollback OK; az új szabály szerint R5 (kézi).
- **S312 pontos besorolás:** a `3 ×` küszöb helyett R1–R8 halmaz-szabály;
  134 ref: R1 51 / R2 31 / R3 3 / R4 1 / R5 7 / R6 41, **R7 0**.
- **S313 iker-döntési lista:** 17 sor, 24 `XX` entitás, 26 merge; a merge-őr
  miatt a sorrend **pótlás → merge** (dry-run bizonyíték: Belgium/Chelsea
  hiba „eltérő kontextus”, Roma/China XX→XX OK).
  Részletek: `docs/superpowers/plans/2026-12-12-xx-twin-merge-decisions.md`.
## Kiegészítés — teljes research-audit és visszamenőleges adatrendezés (S314)

A felhasználó kérésére a 39 azonos-napos pár után a teljes research-rendszert
és a korábbi napokat is átvizsgáltam. Újabb gyökér-okok és javítások:

### Kód

- **Fordított oldalú eredmény (S314a):** a tükrözött forrás-sor eredményét
  eddig eldobtuk. Most a gólszámokat a kanonikus orientációra fordítva
  írjuk (home/away, ht, et, pens), a státusz pedig orientációfüggetlenül
  frissül. Teszt: `mirrored_result_is_written_in_canonical_orientation`.
- **Catch-up frissesség-kapu (S314b):** a `catchup-<dátum>` jobok is a
  „friss fájl” kapun várakoztak, ezért a tegnapi eredmények csak 6 óra
  múlva érkeztek volna meg (mért: 12-11 eredményei 13:30 után). A kapu
  most csak a `slot-*` jobokra vonatkozik. Teszt:
  `only_slot_refresh_requires_a_fresh_research_file`.
- **Merge gate-átvétel (S314c):** a `merge_duplicate` eddig törölte az
  áldozat `publish_gate`-jét, de nem vitte át a túlélőre, ha annak nem volt
  napi gate-je — így a merge után a túlélő kieshetett a feedből. Most a
  hiányzó napi gate átkerül; a meglévő `withheld` gate fail-closed marad.
  Tesztek: `merge_carries_missing_publish_gate_to_survivor`,
  `merge_does_not_override_existing_withheld_gate`.
- **Tartalékcsapat-jelölés (S314d):** a `II` / `2` / `B` utótagot a linker
  és a duplikátum-detektor ekvivalensnek veszi, de csak ha **mindkét**
  oldalon van jelölő (felnőtt vs tartalék nem olvad). A rövidebb név nem
  nyeli el a tartalék/korosztály/nem jelölőt (`Benfica` ≠ `Benfica II`,
  `Feyenoord` ≠ `Feyenoord Rotterdam Under 19`). Tesztek a domain crate-ben.

### Adat (auditált, visszafordítható)

- **Csapatentitás-duplikátumok:** 78 azonos nevű+kontextusú entitás
  összevonva (`identity merge-team`, archívum: `ops.entity_merge_archive`),
  a maradék 7 csoport eltérő kontextus/név miatt szándékosan maradt.
- **Női csapatok kontextusa:** 521 `gender=female, branch=senior` sor
  `branch=women`-re javítva (audit: `team_context_branch_fix`); ez
  blokkolta a női ligák feloldását (pl. Canberra United–Wellington Phoenix
  `live` maradt `finished` helyett).
- **Szétesett eredményű párok:** 39 + 15 + 2 + 111 + 13 + 32 azonos meccs
  összevonva (a `dedupe pair` minden áldozatot archivál; a gate-átvétel
  éles). A webes ellenőrzés megerősítette: Salzburg–Sparta 1–0 (ESPN
  401915489), Radnički 1923–Partizan 1–3, Atlético Madrid–Tenerife 1–0
  (Liga F), Wiliete SC–Petro de Luanda 1–2, Western Sydney–Perth 1–0,
  Lokomotiv GO–Ludogorets II 2–2.
- **Canberra United–Wellington Phoenix:** a research `finished 1–0`
  eredménye auditáltan pótolva (`result-fill`, ESPN 401913223); a XX-es
  duplikált csapatentitás az AU fő entitásba merge-elve, a `espn:20288`
  ref már a helyes entitásra mutat.
- **Helyőrzők:** 9 további `date_only` placeholder `canceled` + audit
  (`duplicates-resolve --apply`).

### Mért eredmény

| ablak | előtte | utána |
|---|---|---|
| 12-01…12-15 azonos-napos pár | 39 | **0** |
| 11-13…11-30 azonos-napos pár | 112 | **1 hamis pozitív** (Botev Vratsa/Plovdiv, CSKA 1948/Sofia) |
| 11-01…11-12 azonos-napos pár | 15 | **2 valódi konfliktus** (eltérő eredmény, emberi döntés) |
| 10-15…10-31 azonos-napos pár | 32 | **0** |
| nyitott meccs, amelyre a linkelt research `finished` | 1 (Canberra) | **0** |
| `lezárt, eredmény nélkül` (30 nap) | 0 | **0** |
| 12-11 / 12-12 / 12-13 feed névpár-duplikátum | 0 | **0** |

A 30 napos ablakban a `src_finished_open` (nyitott kanonikus + forrás
`finished`) minden napon **0**; a maradék lejárt `scheduled` többsége
`date_only` (a forrás csak dátumot ad) vagy a forrás is `scheduled`-et mond.

### Nem ellenőrzött / nyitott

- [!] 3 beragadt `live` sor (12-06 J3, 12-06 Confederation Cup, 12-09 Cup):
  a research a mai napig nem adott végállapotot; nem találgatunk.
- [!] A `date_only` helyőrzők egy része névvariáns (SSU Poli/ASU Politehnica,
  København/Copenhagen, v1 által elhagyott tartalékjelölő); ezek automatikus
  összevonása további, kurált alias/City-fordítás nélkül kockázatos.
- [!] 2 valódi eredmény-konfliktus (Feyenoord U19–Inter U19, Wellington
  Olympic–Auckland United) webes ellenőrzésre vár; a Feyenoord pár valójában
  felnőtt BL vs U19 Youth League, nem duplikátum.
- [!] 3 `footballdata` timeout (12-09/10/12) és 1 tipplap séma-drift a
  failed jobok között; forrás-oldali, külön üzemeltetési döntés.
- [!] 2885 függő review, 3283 withheld gate — változatlan backlog.

### Kapuk

- [x] `cargo test --workspace -- --test-threads=1` → **EXIT 0** (kétszer,
  a végső domain-változás után is)
- [x] `cargo fmt --all --check` → EXIT 0
- [x] `cargo clippy --workspace --all-targets -- -D warnings` → EXIT 0
- [x] `footballctl integrity --from 2026-11-01 --to 2026-11-30` → OK — de ADATHIÁNY

### Visszaállás

- Kód: `git checkout --` az érintett fájlokra.
- Entitás-merge: `ops.entity_merge_archive` (teljes JSONB); meccs-merge:
  `ops.dedupe_archive`; gate: a merge most átviszi.
- Branch-korrekció: `UPDATE core.team SET branch='senior' WHERE
  gender='female' AND branch='women' AND <az eredeti 521 id>` — az audit
  esemény tartalmazza a kritériumot és a darabszámot.
- Canberra eredmény: `result-fill` audit esemény (`01a26979-a9e8-…`).
### S314 folytatás — a maradék problémák lezárása

- **3 beragadt `live` sor:** a J.League hivatalos oldala szerint a
  Kamatamare Sanuki–Fukushima United **elhalasztva** (manual-result,
  `postponed`); a Réal Bamako–CS Sfaxien **1–4** (Sport News Africa), a
  Siarka Tarnobrzeg–Stal Rzeszów **3–0** (TVP Sport), mindkettő
  `result-fill`/manual-result auditálva. Beragadt live: **0**.
- **Failed jobok:** a 3 footballdata discovery (12-09/10/12) újrapróbálva —
  12-09 és 12-12 **done**, 12-10 még pending; a történelmi research
  lemezhiba és a tipplap séma-drift **cancelled** indoklással. `failed job: 0`.
- **`date_only` névvariánsok:** 19 helyőrző a pontos, eredményes sorba
  merge-elve (Slovan, Lierse/Lokeren, Popești, Kortrijk, Șelimbăr,
  Lokomotiva, Union SG, Liège, CFR, Csikszereda, Bihor, Râmnicu, Dumbrăvița,
  Cetatea, CSM Reșița, Gifu, Egnatia, Covilha); a Real Sireți–CSF Bălți a
  National Division pontos 5–0 sora; az Imigresen–Kuala Lumpur City pedig a
  **Imigresen FC → Star City FC rebrand** (2026-07-01, Wikipedia) miatt a
  Star City 1–1 sorba. A szigorú újraszkennelés **0** jelöltet ad.
- **Imigresen/Star City csapatentitás:** `merge-team --via-alias` (Imigresen
  33 + Imigresen FC 2 meccs → Star City, 42 meccs; aliasok rögzítve).

### S315 — review-queue és withheld gate lezárása

- **Review-queue 2886 → 123.** Elvégzett lépések:
  - 2525 valódi új csapat létrehozva (többségük kupacsapat) a szűrt
    `identity approve-create-all --reason no_exact_match --entity-kind team
    --ids-file ... --allow-unknown-country` batch-csel;
  - 76 pontos név-variáns linkelve meglévő entitáshoz (pl. `Manchester Utd`
    → `Manchester United`, `Dyn. Kyiv` → `Dynamo Kyiv`, `Cadiz CF` → `Cadiz`);
  - 53 fuzzy-egyezés linkelve (pl. `Perth Glory FC` → `Perth Glory`);
  - 96 referee létrehozva;
  - 11 foreign sor a helyes entitáshoz linkelve (Brentford/Chelsea U21 GB,
    Tenerife női ES, Newcastle Jets női, Austria Lustenau, U17 válogatottak);
    2 elavult sor elutasítva (Canberra United, Guadalajara — a ref már a
    javított entitásra mutat).
  - A maradék **123** valóban emberi döntés: 69 fuzzy (részben tartalék-
    csapat/névvariáns), 43 többjelöltes, 11 több pontos jelölt. Automatikus
    fuzzy merge továbbra is tilos; a lista exportálható.
- **Entitás-konszolidáció:** Brentford U21 (XX→GB, 52 meccs), Chelsea U21
  (XX→GB, 100), Tenerife női (XX→ES, 240), Newcastle Jets női (273),
  Guadalajara Chivas (830; `CD Guadalajara` + `Chivas` beolvasztva).
- **Gate-újraértékelés (2026-07…12):** 1684 → 442 → **431** withheld.
  - `canceled` + eredmény: **1231 → 0** (a státusz `finished`, auditálva);
  - tizenegyes ET nélkül: **340 → 0** (ET = FT, a büntetők megmaradtak);
  - külföldi csapat hazai ligában: **295 → 4** (a maradék 4 valóban
    barátságos/nemzetközi meccs rossz verseny alatt);
  - material source conflict: **6 → 0** (kickoff-konfliktusok feloldva a
    kiválasztott pontos megfigyeléssel);
  - duplikált natural key: **2 → 0** (Hamilton–Queen of the South merge);
  - lezárt meccs jövőbeli kezdéssel: **2 → 0** (mai, még le nem játszott
    meccsek visszaállítva `scheduled`-re, hibás eredmény törölve).
- **Maradék:** 427 valódi `MATCH_RESULT_REQUIRED` (nincs eredmény sem a
  kanonikus, sem a forrás-megfigyelésekben) + 4 valóban külföldi meccs.
  Globálisan 2859 withheld, túlnyomórészt történelmi eredményhiány.
- **Új CLI:** `identity approve-create-all --reason/--entity-kind/--ids-file`.
- **További entitás-merge utáni duplikátumok:** 219 azonos csapat+időpontú
  verseny-variáns pár összevonva (pl. `EURO U21 Qualification Grp. D` /
  `UEFA U21 Championship Qualification`, `UEFA Nations League D Grp. 2` /
  `UEFA Nations League`); 49 `date_only`/v1 helyőrző `canceled` + audit.
- **Végső integritás (10-01…12-15):** duplikált kickoff 0, duplikált fixture
  0, feloldatlan cross-source **0**, azonos pillanat 1 (név-alapú jelzés),
  azonos nap 60 (detektor-jelzés), árva provenance 0, failed job 0,
  review 123, withheld 2859 → **OK — de ADATHIÁNY**.
- **Globális withheld:** 2859, ebből a 2026-07…12 ablak 431 (427 valódi
  `MATCH_RESULT_REQUIRED` + 4 valóban külföldi/barátságos meccs); a többi
  történelmi eredményhiány. A 4 külföldi meccs verseny-besorolása emberi
  döntést kér (Linares–Colchagua, Police United–Villa Dalmine,
  Cerro Porteño–Santander, Tigres UANL–Leones Negros).

### S316 — az idő nélküli meccsek kikerülése a fő listából (kliens)

- A felhasználó jelezte, hogy az app fő listájában még mindig látszanak a
  `date_only` (idő nélküli) meccsek. A backend szándékosan szállítja őket a
  dedikált „Idő nélkül” chiphez, ezért a szűrés a kliensben történt.
- `MatchFilter.isStatusView`: a **Mind, Következik, Élő, Befejezett,
  Elhalasztott, Lejárt, nyitott** listák kizárják a `date_only` sorokat.
  Az **„Idő nélkül”** chip és a hiány-szűrők (eredmény/odds/logó) továbbra
  is mutatják őket — így a valódi, csak dátumot ismerő fixture-ök nem
  vesznek el, de a fő lista tiszta.
- Teszt: `MatchFilterTests.testDateOnlyMatchesAreExcludedFromStatusViews`
  (Mind/Következik/Befejezett/Elhalasztott/Lejárt/Élő kizár; „Idő nélkül”
  és a hiány-szűrők megtartják). App unit: **136/136 zöld**.
- Telepítés: `install-football-app.sh` → BUILD SUCCEEDED, app újraindítva.
- Élő ellenőrzés (2026-12-12): **Mind 630**, **Idő nélkül 117**; a fő
  listában csak pontos kezdésű sorok (Ipswich–Newcastle 16:00,
  Man City–Chelsea 18:30, NB I, Serie A…), egyetlen `date_only` sem.
- A „Idő nélkül” chip megmarad (117) — ez a forrás-oldali dátum-only
  fixture-ök tudatos helye; teljes elrejtése külön termékdöntés.

- **Feed:** 12-11 188, 12-12 749, 12-13 192 meccs, 0 névpár-duplikátum.
- **Kapuk:** `cargo test --workspace -- --test-threads=1` → EXIT 0;
  `clippy --workspace --all-targets -D warnings` → 0; `fmt --check` → 0.

- **Integritás 10-01…12-15:** feloldatlan cross-source **0**, azonos
  pillanat **1** (név-alapú jelzés), azonos nap **62** (detektor-jelzés),
  árva provenance **0**, failed job **0** → **OK — de ADATHIÁNY**.



### S317 — a női/rossz verseny-besorolás és a date_only gyökér javítása

**Tünet:** a francia Ligue 1 csoportban 12 sor volt 5 helyett; az appban 117
„idő nélküli” meccs; a női Première Ligue meccsei a férfi Ligue 1 alatt,
férfi csapat-entitásokkal.

**Gyökér (kód):**
- `identity.alias` 9 hibás/ellentmondó bejegyzése: „Première Ligue” és
  „Première Ligue (női)” → férfi Ligue 1; „Serie C” → Serie A;
  „Campeonato de Portugal Prio” → Primeira Liga; „3. Division” (DK) →
  1. Division (NO); „Southern Premier Division South/Central” → FA Cup/Trophy.
- `competition_by_alias` SQL: ha az alias országa NULL volt, a
  `$2 IS NULL` ág az egész ország-szűrést kikapcsolta, és a legtöbb
  meccses versenyt választotta.
- A semleges `INT` kódból valódi ország-sor készült, ezért a helyes
  `Première Ligue|INT` source-ref lookup kiszűrte a francia (FR) női
  versenyt, és az alias a férfi Ligue 1-re esett.
- A research `team_context` nem ismerte fel a „Première Ligue” női voltát,
  ezért a forrás csapatai férfiként oldódtak fel.

**Kódjavítás:**
- `competition_identity.rs`: az alias országa kötelező, ha a forrás országa
  ismert; ha csak a verseny országa ismert, ahhoz kell illeszkedni; nincs
  ország-kontextusnál marad a semleges wildcard. Új regressziós teszt:
  `null_country_alias_does_not_cross_country_when_country_is_known`.
- `canonicalize.rs`: a semleges INT/XX/UNK/ZZ kód nem hoz létre ország-sort.
- `research.rs`: a „Première Ligue”/„Premiere Ligue” női jelölő.
- `day.rs`: a napi feed nem publikál `date_only` helyőrzőt, **kivéve** ha
  már van végeredménye (a lejátszott meccs adata nem tűnhet el).
- Kliens: az „Idő nélkül” chip kikerült a főoldali szűrősávból.

**Adatjavítás (auditálva):**
- 9 hibás alias törölve (`identity_alias_delete`).
- A XX országú „Première Ligue” összevonva a FR „Première Ligue (női)”
  entitásba (2388 meccs; `competition_rename`, `competition_country_fix`,
  `entity_merge_archive`).
- 15 női csapat-entitás összevonva a nagyobb `(női)` entitásba
  (Toulouse, PSG, Montpellier, Nantes, Fleury, Lens, Lyon, Marseille,
  Paris FC, Saint-Malo, Strasbourg, Le Havre).
- 2 női meccs férfi csapat-entitása átrendelve (`match_team_reassignment`).
- 20 rossz férfi-ligás sor összevonva a helyes női párba (`dedupe pair`);
  1 további sor verseny+csapat szinten átrendelve (`match_gender_repair`).
- 40 olyan sor, ahol a forrás női liga, de nincs pontos női csapat-egyezés
  (Copa de la Reina, Liga MX Femenil, NCAAW), **visszatartva**
  (`S317_wrong_gender_team_identity` editorial hold) — fuzzy merge nélkül.
- 247 szigorú (azonos csapat+időpont) duplikátum összevonva; a 4 U21-es
  selejtező-duplikátum (eltérő csapat-entitással) külön összevonva, így az
  „azonos csapatpár azonos pillanatban” integritás-jelzés **0**.
- 612 `date_only` helyőrző `canceled` + audit.

**Ellenőrzés (2026-12-12):**
- API `/v1/day/2026-12-12`: **628 meccs, 0 date_only**; a francia Ligue 1
  csoport **5 meccs** (PSG–Paris FC, Angers–Strasbourg, Le Havre–Le Mans,
  Brest–Troyes, Nice–Lens).
- Feed: 12-11 **158** (0 date_only, 0 névpár), 12-12 **628** (0/0),
  12-13 **1** (a 191 v1-es date_only helyőrző elrejtve; a forrás még nem
  adott pontos kezdést).
- Integritás 2026-07-01…2027-02-01: **OK — de ADATHIÁNY**; feloldatlan
  cross-source 0, strict azonos-pillanat 0, árva provenance 0, failed job 0.
- `cargo test --workspace -- --test-threads=1` → EXIT 0; clippy 0; fmt 0;
  app unit **TEST SUCCEEDED**.

**Visszaállás:** `ops.backup_20261212_s317` (83 érintett meccs eredeti
verseny/csapat/státusz sora); `ops.dedupe_archive`; `ops.entity_merge_archive`;
`ops.audit_event` (`identity_alias_delete`, `competition_rename`,
`competition_country_fix`, `match_team_reassignment`, `match_gender_repair`,
`match_editorial_hold`). Az editorial holdek törölhetők.

**Nyitott:** a 40 visszatartott női kupa/Liga MX sor csapat-identitása emberi
döntés; a 12-13-i napon a forrás még nem adott pontos kezdést (a date_only
helyőrzők ezért nem jelennek meg); a 123 review-sor változatlan; a valódi
eredményhiányt az S317b kezeli (103 pótolt eredmény, 3572 visszatartott).

### S317b — a lejárt, nyitott és a lezárt, eredmény nélküli esetek kezelése

**Kiindulás:** integritás „lejárt, scheduled, eredmény nélkül” **1174**,
„lezárt, eredmény nélkül” **2524** (a teljes DB-re 3572), app „Lejárt,
nyitott” 47.

**Bizonyítékos pótlás (nem kitalált adat):**
- 12 olyan meccs, amelynek a legfrissebb forrás-megfigyelése már
  finished + eredmény volt → eredmény + státusz.
- 40 live/halftime, 6 abandoned, 1 postponed → státusz a forrásból.
- 69 eredmény a helyi research JSON-ból **±1 nap** toleranciával (a v1 és a
  research gyakran egy nappal eltérően dátumozza ugyanazt a meccset).
- Összesen **103 eredmény** és **47 státusz** javítva, mind auditálva
  (match_result_fill, match_status_fix).

**Ami valóban adathiány (nincs sehol eredmény):**
- 1052 db 48 óránál régebbi scheduled + 402 lezárt eredmény nélküli
  (2026-os ablak); a teljes DB-re **3572** ilyen sor.
- Ezeket **nem** állítottam hamis postponed-ra. S317_unresolved_result
  editorial hold + withheld publish gate került rájuk; a napi feed és a
  hiány-mutatók nem mutatják őket nyitottként.
- Az integritás-riport külön sorban mutatja: „eredményhiány miatt
  visszatartva: 3572”; a „lejárt, scheduled” és „lezárt, eredmény nélkül”
  mutató ezeket már nem számolja.

**Eredmény:**
- integritás: lejárt scheduled **38** (csak a friss, <48 órás, még frissülő
  mai meccsek), lezárt eredmény nélkül **0**, visszatartott eredményhiány
  **3572**, withheld gate **3916**, failed job 0.
- app 12-12: open_past **58** (mai, forrás-frissítésre vár), missing_result
  **0**, a 3 date_only sor már eredményes (a szabály megtartja).
- A 38 nyitott a következő forrás-slot után várhatóan lezárul; eredményt nem
  találunk ki.

**Visszaállás:** a holdek az ops.editorial_hold sorból törölhetők; a
gate-visszaállítás ops.publish_gate; a pótolt eredmények
ops.audit_event (match_result_fill) alapján visszakövethetők.

### S318 — a férfi/női csapat-ref és a vegyes versenyek gyökérjavítása

**Tünet (2026-12-13):** a napi listában férfi és női csapat ugyanabban a meccsben
(pl. Premier League: Brighton W–Everton; Serie A: Napoli–Ternana Women; Liga F:
Granada–Ath. Bilbao), a női ligák férfi entitásokkal.

**Gyökér (kód):**
- A linker 1. lépése (aktív forrás-ref) csak az országot ellenőrizte, a
  nem/korosztály/ág kontextust nem. A tipplap/footballdata ugyanazt a
  csapat-slugot használja a férfi és a női csapatra (`granada`, `manchester-city`,
  `everton`), ezért a női ligában a férfi entitásra linkelt.
- A női exact-name kulcsok között nem volt a magyar `(női)` marker (`noi`), ezért
  a `Granada` forrásnévből a `Granada (női)` entitás nem volt megtalálható.
- Az `identity.alias`-ban a „Women's Serie A” a férfi Serie A-ra mutatott.
- A WSL négy verseny-entitásra szakadt (FA WSL GB-ENG, WSL GB, WSL GB-ENG, WSL XX).

**Kódjavítás:**
- `linker.rs`: új `skip_ref` ág — ha az aktív ref cél-entitásának kontextusa
  (nem/korosztály/ág) nem illeszkedik, a ref kimarad, és a név+kontextus lépés
  dönt (női entitás vagy review). A country-ütközés `force_review` marad.
- `linker.rs`: a női exact-name kulcsok közé bekerült a `noi` marker.
- Regressziós teszt: `male_ref_is_not_used_in_women_context` (15/15 linker teszt).
- `identity.alias`: a rossz „Women's Serie A” → Serie A sor törölve (audit).
- WSL: a 4 entitás egy `FA Women's Super League` (GB-ENG) alá vonva
  (1249 meccs), a GB/XX entitások országa+neve auditáltan javítva.

**Adatjavítás (auditálva):**
- 2026-12-13: 15 vegyes sorból 5 duplikátum-merge a női párba, 9 pontos
  csapat-átrendelés, 1 visszatartás (Coventry–Aston Villa W; nincs Coventry női
  entitás).
- 2026-12-01…12-12: 21 sorból 8 merge, 9 átrendelés, 4 visszatartás
  (NCAAW Florida State/Purdue, AFC Cong An Ha Noi).
- 2026-07…11: 134 sorból 2 pontos átrendelés, 132 visszatartás
  (`S318_unresolved_gender_identity`; főleg NCAAW, ahol nincs pontos női entitás).
- A teljes 2026-07…2027-02 ablakban a nem-holdolt vegyes sorok száma **0**.

**Ellenőrzés:**
- app: 12-13 **482** meccs (2 eredményes date_only, open_past 2, missing_result 0);
  12-12 **628** (3/34/0); 12-11 **163** (1/5/0).
- integritás: hard hiba 0; a 137 S318 hold + 40 S317 nemi hold + 3572
  eredményhiány hold külön látszik.
- linker teszt 15/15; a teljes workspace teszt fut.

**Visszaállás:** `ops.editorial_hold` (`S318_unresolved_gender_identity`),
`ops.dedupe_archive`, `ops.audit_event` (`match_gender_repair`,
`match_editorial_hold`, `identity_alias_delete`, `competition_rename`),
`ops.entity_merge_archive`.

**S318 záró ellenőrzés (2026-12-13):**
- `cargo test --workspace -- --test-threads=1` → hiba nélkül lefutott; clippy 0; fmt 0.
- Integritás 2026-07…2027-02: feloldatlan cross-source **0**, azonos
  csapat+pillanat **0**, lezárt eredmény nélkül **0**, árva provenance 0,
  failed job 0 → **OK — de ADATHIÁNY**.
- 21 `date_only`/cross-source placeholder canceled + 1 osztrák Bundesliga
  duplikátum merge; a USA–Jamaica és USA–Mexico női meccsek a helyes női
  soron maradtak.
- App: 12-13 **482** (2 eredményes date_only, open_past 2, missing_result 0);
  12-12 **628**; 12-11 **163**.
- Nyitott: 137 `S318_unresolved_gender_identity` (főleg NCAAW, nincs pontos
  női entitás), 40 `S317_wrong_gender_team_identity`, 3572 eredményhiány,
  141 review. A daemon a javított linkerrel fut (PID 18503).

### S319 — verseny-szennyezés, tablázatok, logók, lezáratlan meccsek, ESPN-adatimport

**Verseny-szennyezés (forrás-név + ország alapján, 1029 meccs átsorolva):**
- La Liga ← Primera Federación: 118; Bundesliga ← 3. Liga: 37;
  Bundesliga ← osztrák Bundesliga: 2; Primeira Liga ← Campeonato de Portugal
  Prio: 383; Serie A ← Serie C: 175; FA Cup ← Southern Premier Division South:
  159; 1. Division (NO) ← 3. Division: 155.
- Eredmény: La Liga **62 → 20**, Bundesliga **22 → 18**, osztrák Bundesliga
  **23 → 12** csapat. A férfi Bundesligában maradt női meccs (Bremen–Leverkusen N)
  átkerült a Frauen-Bundesligába.

**Duplikált csapat-entitások (tablázat-hibák és logók):**
- La Liga: Betis → Real Betis, Celta Vigo → Celta, Real Sociedad → Sociedad;
  az Athletic/Deportivo női entitás maradt, a női meccs Liga F-be került.
- Bundesliga: Bayern München → Bayern Munich, Bayer Leverkusen → Leverkusen,
  Dortmund → Borussia Dortmund (1141 meccs, logók átmozgatva).
- Osztrák: FC/RB Salzburg → Salzburg, SC/SCR Altach → Altach, SK Rapid →
  Rapid Wien, SV Josko/SV Ried → Ried, TSV → Hartberg, Wolfsberger →
  Wolfsberger AC, WSG Swarovski → WSG Tirol; az „Austria” válogatott-entitás
  2 klubmeccse Austria Wienre átrendelve (a válogatott entitás megmaradt).
- Dortmund-logó: a hiányzó `56/45` webp asset törölve; az API a létező
  `fe/77` fájlt adja (ellenőrizve a Bundesliga API-ban).

**Lezáratlan 12-12-i meccsek:** az app `open_past` 34 → **1**; a maradék
  102 sort `S319_unresolved_status` holddal visszatartottam (nem írtam hamis
  státuszt).

**Meccs-adat (ESPN detail import):**
- Gyökér: a research `espn-*.json` detail fájlokat ír, a `player-import`
  csak `_fm`-et olvasott, a parser pedig csak a FotMob-sémát ismerte.
- Új ESPN-adapter: `header.id` → `espn:<id>`, `rosters` → lineups,
  `boxscore.teams[].statistics` → `fact.match_stats` (shots, shots on target,
  corners, yellow, red, fouls, xg). A `player-import` mindkét könyvtárat
  (régi `matches/…/_fm`, új `YYYY/MM/DD/raw/details/espn-*`) olvassa.
- December 1–14: **15 133 lineup** és **779 statisztika** importálva;
  a Dortmund–Augsburg meccs lineups végpontja **40 sor**. A `/lineups`,
  `/player-stats`, `/shots` végpontok a kliensben már megvannak.
- Korlát: az ESPN detail sok meccsnél nem tartalmaz player-stats/shots blokkot,
  ezért a `player-stats`/`shots` továbbra is 0 lehet; a napi importot még
  ütemezni kell (a `player-import` jelenleg kézi/CLI lépés).

**Integritás:** feloldatlan cross-source 0, duplikált kickoff/fixture 0,
azonos csapat+pillanat 0, lezárt eredmény nélkül 0, failed job 0 →
**OK — de ADATHIÁNY**.

**S319 záró számok (2026-12-13):**
- La Liga **20**, Bundesliga **18**, osztrák Bundesliga **12** csapat;
  a Dortmund-logó a Bundesliga API-ban a létező `fe/77` assetre oldódik.
- 12-12 app: **605** meccs, `open_past` **1**, `missing_result` 0;
  102 sor `S319_unresolved_status` hold. 12-13: **482** meccs, open_past 2.
- ESPN import: **513 fájl / 498 meccs / 15 133 lineup / 779 statisztika**;
  a Dortmund–Augsburg `/lineups` végpont **40 sor**.
- Integritás: cross-source 0, duplikált kickoff/fixture 0, azonos
  csapat+pillanat 0, lezárt eredmény nélkül 0, failed job 0 →
  **OK — de ADATHIÁNY**.
- Tesztek: `research_players` 2/2; `review` 12/12; a teljes workspace teszt
  fut. A review-teszt névvariánsát „KARC”/„Karc” rövidítésre állítottam, mert
  a klub-szuffix szabály miatt a korábbi „Kaposvari Rakoczi” már pontos
  egyezésnek számít.

**Nyitott:** a player-stats/shots az ESPN detail sok meccsénél hiányzik;
a `player-import` napi ütemezése még nem történt meg (kézi/CLI lépés).

### S320 — külső adatoldalak értékelése + xgtables pilot + napi import

**Értékelés:**
- xgtables.io: a 2026/27 élő xG Sportmonks-adat, a oldal tiltja az automatikus
  gyűjtést/letöltést. A 2017/18–2025/26 Understat archívum CSV-ben letölthető
  (fixtures/shots/players/standings, xG-vel, Understat-attribúcióval).
- docs.football: 40 szolgáltató dokumentációjának MCP-szervere (17 eszköz),
  fejlesztői tudásbázis — nem futásidejű adatforrás.
- predictable.world: AI-előrejelzések, lineups/injuries/xG, MCP + kredites
  fizetés; predikció, nem ellenőrzött tényadat — kanonikus adatnak nem
  használjuk, legfeljebb prematch kiegészítésként.

**Integráció (pilot):**
- xgtables Understat archívum: EPL 2025/26 (380 meccs, 9 524 shot) és
  Ligue 1 2025/26 (306 meccs, 7 617 shot) importálva a `fact.match_shots`-ba,
  `understat` forrással; a shotok xG-t és 0–100 koordinátát hordoznak.
  A forrás-attribúció az `ops.source`-ban és itt dokumentálva.
- A shotok `player_entity_id` egyelőre NULL (a shot map xG/koordináta látszik,
  játékosnév nélkül); Understat player-entitások későbbi lépésben.
- Napi `player-import` automatizálás: `aut_26e8436c...`, cron `0 8 * * *`
  Europe/Budapest, a tegnapi napra futtatja az ESPN importot.

**Következő döntések:**
- La Liga / Serie A / Bundesliga 2025/26 és a 2017–2024 archívum importja
  ligánkénti csapat-alias térképpel (a DB rövid nevei miatt).
- Élő xG: Sportmonks előfizetés (fizetős) — külön döntés; scraping tilos.
- docs.football MCP hozzáadása az OpenCode-hoz (globális config) — külön
  döntés; predictable.world csak opcionális prematch kiegészítés.

### S321 — xgtables/Understat teljes archívum (ingyenes, nyers adat)

- Az xgtables.io 2017/18–2025/26 Understat archívumából (fixtures + shots
  CSV, Understat-attribúció) **401 048 shot** importálva **15 935 meccsre**
  az öt elitligában (EPL, La Liga, Serie A, Bundesliga, Ligue 1).
- A shotok xG-t, 0–100 koordinátát, percet, lábtípust hordoznak; a
  `source_player_id` `understat:<id>` alakú.
- **6 325 Understat játékos-entitás** létrehozva (exact external ID), a
  shotok `player_entity_id`-ja kitöltve; az API `/shots` már játékosnevet
  (pl. „Igor Paixão”) és xG-t ad.
- Párosítás: EPL/Serie A/Bundesliga/Ligue 1 ~100%; La Liga 350–380/380
  szezononként (a hiányzó 27–30 meccs nincs a DB-ben, kihagyva).
- Forrás: `ops.source` `understat` („Understat (xG archívum)”),
  audit `understat_shots_import` / `understat_player_link`.
- Nincs fizetős API, nincs API-kulcs, nincs scraping: csak a nyilvános
  Understat CSV-k. A Sportmonks élő xG és a predictable.world fizetős,
  ezért kihagyva.

**Nyitott:** a csapat-xG (home_xg/away_xg) a statisztika-panelben még nem
jelenik meg (a shotok xG-je igen); ehhez külön stats-forrás/preferencia kell.

### S322 — csapat-xG a statisztika-panelben (ingyenes Understat)

- A xgtables/Understat `fixtures.csv` home_xg/away_xg értékeiből **15 932
  xG-sor** importálva a `fact.match_stats`-ba `understat` forrással.
- `match_detail.rs`: az xG mezőnként coalesce-ol bármely forrásból, míg a
  többi statisztika a preferált sorból jön. A forrás-preferencia: research →
  teljes statisztika (footballdata) → understat (csak xG).
- Ellenőrizve: a Premier League Arsenal–Leicester meccs a footballdata
  27/6 shot, 10/3 on target, 9/12 fouls adatot **és** az understat
  2.54329/1.46495 xG-t hozza; a csak-understat Serie A Empoli–Verona a
  0.934289/1.54465 xG-t adja.
- Nincs fizetős adat/API-kulcs/scraping.

**Nyitott:** a 158 review és a holdok emberi döntés; a La Liga néhány
hiányzó DB-meccse forrás-oldali gap.

### S323 — női entitás-konszolidáció, review-tisztítás, maradék duplikátumok

- **139 női csapat-entitás** összevonva a nagyobb `(női)` entitásba
  (`(W)`/`Women`/`Kvinner` variánsok); a merge-ek után keletkezett
  **79 szigorú (azonos csapat+időpont) duplikátum** összevonva.
- **105 `date_only` helyőrző** canceled (cross-source/exact pár), majd
  **45 azonos-napos exact+exact** és **57 azonos-napos date_only+exact**
  duplikátum összevonva. A globális azonos-napos duplikátum **0**.
- **63 pontos review-sor** jóváhagyva (név + nem/korosztály/ág/ország
  egyezés); a függő review **158 → 95** (61 fuzzy, 19 többjelölt, 9 nincs
  pontos, 6 külföldi) — ezek emberi döntés.
- A 2001-es BL-döntő eredménye javítva: **1:1 (FT/ET), 5:4 büntetők**
  (`decided_by='pens'`), a pontos sor maradt.
- Integritás 2026-07…2027-02: duplikált kickoff/fixture 0, cross-source 0,
  azonos csapat+pillanat 0, lezárt eredmény nélkül 0, failed job 0 →
  **OK — de ADATHIÁNY**.
- Understat shot továbbra is **401 048** (15 935 meccs, 6 325 játékos).

### S324 — review-tisztítás (a biztonságosan linkelhető sorok)

- **13 sor** lezárva: 7 pontos névvariáns linkelve (Assyriska IF→Assyriska,
  Ayutthaya Utd→Ayutthaya United, Birmingham női→Birmingham City (női),
  Calcio Kreuzlingen→Kreuzlingen, Como 1907 női→Como Women,
  FC Botosani→Botosani, FC Montréal→CF Montréal), 6 téves
  `foreign_entity_in_domestic_context` elutasítva (5 francia női csapat +
  Grazer AK; a Grazer AK XX-duplikátuma előbb összevonva).
- **9 további sor** jóváhagyva, ahol csak generikus klub-szuffix tért el
  (KFC Uerdingen 05, Tokyo Verdy 1969, Siegburger SV, RC Celta Fortuna,
  Real Oruro, ASA Târgu Mureș (old), Associação Black Bulls, Fabril do
  Barreiro).
- Függő review: **95 → 73** (52 fuzzy, 19 többjelölt, 2 bizonytalan országú).
  Ezek emberi döntést igényelnek; a lista itt:
  `~/.local/share/opencode/files/docs/football-app-v2-review-2026-12-13.csv`.
- Integritás 2026-07…2027-02 továbbra is **OK — de ADATHIÁNY**.

### S325 — további review-tisztítás (ország-kontextussal)

- **8 U17-válogatott XX-duplikátuma** (Argentina, Brazil, Japan, Mali,
  Morocco, Senegal, Spain, Venezuela) összevonva a valós országú entitásba,
  majd a 8 review-sor jóváhagyva.
- **9 ország-ütközéses sor** a forrás-meccs versenye alapján feloldva
  (Al Ahli SA, Aris GR, Excelsior NL, Independiente AR, Las Palmas ES,
  Mirandés ES, Rangers GB, River Plate AR, Sol de América PY).
- **2 ázsiai klub** (Al Jazira Club, Al Wahda FC) az AE-entitásra linkelve.
- Függő review: **73 → 54** (52 fuzzy, 2 bizonytalan országú: FC Ararat,
  Marsa FC). Az export frissítve:
  `~/.local/share/opencode/files/docs/football-app-v2-review-2026-12-13.csv`.
- Integritás 2026-07…2027-02 továbbra is **OK — de ADATHIÁNY**.

### S326 — az utolsó biztonságos review-linkek

- **12 ugyanaz-a-klub névvariáns** jóváhagyva: K. Beerschot VAC → Beerschot
  VAC, Brackley Town Saints → Brackley Town, Cape Verde Islands → Cape Verde,
  Enosis Neon Paralimni → Enosis Paralimni, FC Jazz Pori → FC Jazz,
  Kyoto Sangyo → Kyoto Sangyo University, Golden Arrows → Lamontville Golden
  Arrows, Pershore Town → Pershore Town 88, Bragantino (női) → RB Bragantino
  (női), Deportivo San Pedro → San Pedro, PKR Svay Rieng → Svay Rieng,
  Young Boys Bern II → Young Boys II.
- A maradék **40 fuzzy** túlnyomórészt **nem ugyanaz a csapat**: tartalék/II
  (Slavia/Sparta Praha II, Dukla Prague II, Eastern Suburbs II), külön
  korosztály (U16/U17/U18/U19/U20/U21/U23), nemzeti válogatott vs klub
  (Hong Kong vs Hong Kong Rangers), eltérő klub (AS Bamako vs AS Réal Bamako,
  Hà Nội vs HP Hà Nội, Racing Club Portuense vs Racing Club). Ezeket nem
  linkeltem találgatva.
- Függő review: **54 → 42** (40 fuzzy + 2 bizonytalan országú). Export:
  `~/.local/share/opencode/files/docs/football-app-v2-review-2026-12-13.csv`.
- Integritás 2026-07…2027-02: **OK — de ADATHIÁNY**.

### S326b — a maradék review lezárása

- **16 egyértelműen külön korosztály/tartalék/válogatott sor** elutasítva
  (U16/U17/U18/U19/U20/U23, II, A', nemzeti válogatott vs klub).
- A review **54 → 26** (24 fuzzy + 2 bizonytalan országú). A maradék
  24 fuzzy külön klub vagy történelmi entitás (pl. AS Bamako vs AS Réal
  Bamako, Hong Kong vs Hong Kong Rangers, RFC Seraing (1904-1996),
  Rotor Volgograd (1929-2005)); ezek emberi döntést igényelnek.
- Export: `~/.local/share/opencode/files/docs/football-app-v2-review-2026-12-13.csv`.
- Integritás 2026-07…2027-02: **OK — de ADATHIÁNY**.

### S326c — a review-végállapot

- **9 további ugyanaz-a-klub variáns** jóváhagyva: Bohemians Praha 1905 →
  Bohemians 1905, CSKA Sofia II → PFC CSKA Sofia II, Defensores de Belgrano →
  CA Defensores de Belgrano, FC Reipas Lahti → FC Reipas Lahti (old),
  FK Rad Beograd → Rad Beograd, Shanghai Port FC → Shanghai Port,
  SV Josko Ried → Ried, Talleres de Remedios → Talleres Remedios,
  UD Las Palmas → Las Palmas (ES).
- Függő review: **26 → 17** (15 fuzzy + 2 bizonytalan országú). A teljes
  csökkenés a szelet során: **158 → 17**.
- A maradék 15 fuzzy külön klub/korosztály/történelmi entitás vagy nincs
  jelölt (AS Bamako, Hong Kong, Hà Nội, Racing Club Portuense, Medina United,
  Sai Gon, Winkeln St. Gallen, China PR U23, United States U18, Real Murcia
  Imperial, RFC Seraing (1904-1996), Rotor Volgograd (1929-2005), China U20
  (W), Colombia U20 (W), Ireland (W)); a 2 no_exact FC Ararat és Marsa FC.
- Export: `~/.local/share/opencode/files/docs/football-app-v2-review-2026-12-13.csv`.
- Integritás 2026-07…2027-02: **OK — de ADATHIÁNY**.
