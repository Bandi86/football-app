# Rossz csapat-országkód — javítási terv (2026-12-11)

**Státusz: TERV, nem futott. Adat nem változott.** Minden szám a mai
`football_v2_dev` read-only méréséből jön. A dry-run parancsok a dokumentum
végén olvashatók.

## 1. Probléma és gyökérök

A `core.team.country_id` egy csapatnál **egyszer** áll be, később nem javul:

```rust
-- rust/crates/ingest/src/canonicalize.rs:1224-1229 (és review.rs:304, repair.rs:301)
ON CONFLICT (entity_id) DO UPDATE SET
  name = EXCLUDED.name,
  country_id = COALESCE(EXCLUDED.country_id, core.team.country_id),
```

A `COALESCE` szándékos (a NULL megfigyelés nem írhatja felül a meglévő
országot), de a **rossz, nem NULL** értéket sem javítja. A 2026-12-08…12-10-i
`v1-import` kör ezért több tucat csapatot a rossz zászlóval hozott létre, és a
későbbi források (soccerway, research) ezt már nem tudták kijavítani.

Következmény: a hazai bajnokságban a két csapat „külföldi”, ezért a
`FOREIGN_TEAMS_DOMESTIC_COMPETITION` szabály `withheld` állapotba teszi a
meccset. A hiba nem a szabályban van, hanem a csapat országkódjában.

## 2. Hatókör és mérés

A 2026-12-10-i S296 mérés **132 meccset** sorolt a „T csapat-ország rossz”
osztályba (11 verseny). A mai újramérés ugyanezzel a szabállyal:

| Osztály | Meccs | Jelentés | Javítás |
|---|---|---|---|
| V — verseny-hozzárendelés | 57 | LaLiga 2 [ES] 54, Primera B [CO] 3 | nem ez a szelet |
| L — valódi cross-border | 48 | 1. Liga Classic [CH] 16, Premier League [SG] 9, USL 23 | nincs hiba |
| **T — csapat-ország rossz** | **135** | 11 verseny (18 ország-pár) | ez a terv |
| Összes `withheld` ezzel a blokkolóval | 240 | | |

A 132 → 135 eltérés oka: 2026-12-10 óta új `v1-import` napok érkeztek
(12-09, 12-10), és néhány korábbi meccs gate-állapota újraértékelődött. A terv
a **mai 135 meccses halmazt** fedi le; a szám a következő mérésnél ismét
változhat, ezért a javítás nem a meccsszámra, hanem a `core.team` soraira hat.

A 135 meccs **48 csapat–verseny párt** érint, **43 entitáson** (egy csapat
több versenyben is szerepel). A `core.team` sorok száma 43, tehát a javítás
43 sorból 37-et ír:

| Forrás (a csapat egyetlen aktív refje) | Csapat–verseny pár | Entitás |
|---|---|---|
| `v1-import` | 45 | 40 |
| `research` | 2 | 2 |
| több forrás (`openfoot`+`research`+`soccerway`+`tipplap`) | 1 | 1 |
| **Összesen** | **48** | **43** |

A rossz kód minden érintett csapatnál a **létrehozáskor** került be; a
`v1-import` ref a domináns forrás. Ezért a javítás forrásonként nem más
szabályt kap, hanem ugyanazt a bizonyíték-alapú korrekciót; a forrás csak a
csoportosítást és az audit `source_code` mezőjét adja.

## 3. Bizonyíték-szabály (nem találgatás)

Egy sor akkor javítható, ha **mindhárom** feltétel áll:

1. a csapat összes meccse olyan versenyben van, amelynek országa **egyetlen**
   kód (kupánál legfeljebb `FR`/`XX` kivétel), és ez a kód ≠ a mostani;
2. ez az egyetlen kód megegyezik a blokkoló verseny országával;
3. nincs olyan másik forrás-ref, amely más országot állítana (a refek száma 1,
   vagy mind ugyanazt a kódot adja).

Ha bármelyik nem áll, a sor a **C (tartás)** listára kerül, nem javítjuk.

A jelöltet a `core.match` → `core.competition.country_id` lánc adja, nem
név-hasonlóság. Ez determinisztikus és visszajátszható.

## 4. Besorolás (dry-run eredmény)

### 4.1. A — országkód-javítás (27 entitás; 31 csapat–verseny pár)

| Verseny | Csapat | Régi → új | Entitás |
|---|---|---|---|
| Challenge League [MT] | Santa Lucia | GT → MT | `01a24a53-4230-755e-9b7c-ae9a60e961fa` |
| Challenge League [MT] | Victoria Hotspurs | ES → MT | `01a24a54-282d-731e-ae5b-ee5881029c21` |
| Challenge League [MT] | Zejtun Corinthians | BR → MT | `01a24a52-bf6c-730a-8e52-8cdf17f0896a` |
| Division 2 [SA] | Al Ula | VE → SA | `01a25602-4b51-75d3-a61c-c679cdc7a189` |
| Division di Honor [AW] | Britannia | GI → AW | `01a25a36-8bbb-7307-8ef5-530f5e361088` |
| Division di Honor [AW] | Dakota | US → AW | `01a25a36-8a14-73f9-8ce8-485c9e42c065` |
| Division di Honor [AW] | RCA | GB → AW | `01a25a36-86f7-73f3-af4e-6be3585f4e28` |
| Liga 1 [MD] | Floreşti | RO → MD | `01a255ed-d9a8-7671-806c-75685c67350c` |
| Liga 1 [MD] | Victoria Bardar | ES → MD | `01a25a2e-7072-7629-b061-74ee9ef46fc0` |
| Liga 2 [MD] | Anina-ŞS | RO → MD | `01a25f4a-9608-70ac-af92-fee4dbf5d74b` |
| Liga 2 [MD] | Codru 1962 Călărași | RO → MD | `01a25f4a-9216-7125-9afd-d38a954ae43e` |
| Premier League [BH] | A'Ali | DZ → BH | `01a25a36-372b-703d-baf9-c1e063406ae4` |
| Premier League [LB] | Salam Zgharta | OM → LB | `01a259cc-9ec9-74cc-a4b1-bb095cf41693` |
| Premier League [LB] | Tripoli SC | LY → LB | `01a259cc-8d6c-767c-a369-92d3d121507c` |
| Premier League [BW] | Gilport Lions | AU → BW | `01a25a36-ab68-72b0-9f72-bec59831a4c9` |
| Premier League [BW] | Sankoyo Bush Bucks | ZA → BW | `01a25a36-a3b3-74d3-b925-4351690d2136` |
| Premier League [BD] | Mohammedan Dhaka | IN → BD | `01a25a38-2018-7490-b74c-4f976673ea4a` |
| Premier League [RW] | Kiyovu Sports | GB → RW | `01a25a2e-e4ae-7068-9a59-d0d70cc99396` |
| Premier League [RW] | Rayon Sports | GB → RW | `01a25a2e-e814-7789-b6b1-583a4b84f1f7` |
| Régional 1 [GF] | CSC Cayenne | DK → GF | `01a24bab-eafe-7360-85e2-754425b8e26a` |
| Régional 1 [GF] | Olympique Cayenne | GI → GF | `01a25a24-08b5-7481-ab7a-10ba0e344ef5` |
| Regionale 1 [RE] | Jeanne d'Arc | NL → RE | `01a24bab-d476-72f9-af3a-fc28e753f3fe` |
| Regionale 1 [RE] | OCSA Leopards | KE → RE | `01a25a22-10ea-743a-9af3-fb69c127eb49` |
| Regionale 1 [RE] | Saint-Denis | FR → RE | `01a24bab-dc16-722c-8bee-28311936d082` |
| Sudani Premier League [SD] | Al Amal Atbara | SE → SD | `01a255e3-46f9-77bc-b6c0-bcdab7a13c28` |
| U19 League [AE] | Al Khaleeg U19 | IS → AE | `01a255f5-4463-7251-a16f-093b8121b824` |
| U19 League [AE] | Ras Al Khaimah U19 | IS → AE | `01a255f5-3921-753f-b6bf-2e8d417a57ac` |

A táblázat entitásonként egy sort mutat. Három entitás több versenyben is
szerepel (Santa Lucia, Victoria Hotspurs, Zejtun Corinthians), ezért 31
csapat–verseny pár; a javítás entitásonként egyszer fut, nem versenyenként.

### 4.2. B — országkód-javítás + duplikátum-merge (10 entitás; 11 csapat–verseny pár)

Ugyanaz, mint A, de van egy azonos foldolt nevű, **már a helyes országú**
ikertestvér. Az országjavítás után a két entitás azonos kontextusú, ezért
összevonhatók.

| Verseny | Csapat | Régi → új | Entitás (nagyobb) | Ikertestvér (kisebb) |
|---|---|---|---|---|
| Challenge League [MT] | Rabat Ajax | NL → MT | `01a24a52-a889-7147-912d-a8e2805a2651` (258 meccs) | `01a25b00-a1dc-7508-a2b2-5b637e48a11a` (8) |
| Challenge League [MT] | Zabbar St. Patrick | IE → MT | `01a24a52-9539-7309-aab1-51be949e4b41` (222) | `01a1f9ee-3b58-7517-bc4a-f17d108c3d73` (3) |
| Division 2 [SA] | Al Sahel | KW → SA | `01a25602-4e17-7313-a2d2-e7d11a2ba3fd` (2) | `01a1f823-926d-73c6-a08c-07535e3b5119` (0) |
| Division 2 [SA] | Al-Kawkab | MA → SA | `01a25602-4a2b-73f3-a36d-2a60e64c6120` (2) | `01a1fdc9-2d87-71eb-ad04-1c7424932e6e` (0) |
| Division di Honor [AW] | La Fama | SI → AW | `01a25a36-8436-71fc-b1d4-f5dc2a0626b4` (24) | `01a1e8a9-88f7-776e-b634-e2d9ba485154` (1) |
| Premier League [BW] | BDF XI | BB → BW | `01a25a36-a4fa-7223-8a7f-347f8a47ceca` (28) | `01a1fdc9-36ac-7654-bdc0-20d795a53c1a` (1) |
| Premier League [SL] | Diamond Stars | EG → SL | `01a25a35-be43-7770-b395-fe04afe47617` (29) | `01a1f398-e537-74c1-8f93-1c9557d3ef73` (0) |
| Premier League [SL] | East End Lions | AU → SL | `01a255fe-1363-7151-b9c9-260a060039cd` (29) | `01a1fdc9-2e32-707a-8e29-829d204a4cf0` (2) |
| Premier League [SL] | Mighty Blackpool | GB → SL | `01a25a35-cc37-750c-87db-c7a2335ea5cd` (29) | `01a1fdc9-2e2a-7208-9e5a-f2243f981233` (0) |
| Premier League [BD] | Fortis | IT → BD | `01a25a38-2904-75a5-8b38-8810568be92d` (75) | `01a1fc05-407f-7449-8793-8b8cb544a94d` (7) |

A B az A-val **azonos országjavítás**, utána külön lépésben merge. A merge
nem része ennek a scriptnek: külön szelet, `merge-team` dry-runnal, mert a
meccseket mozgat.

### 4.3. C — tartás (6 entitás)

| Csapat | Mostani | Verseny | Ok |
|---|---|---|---|
| Al Ansar | SA | Division 2 [SA] | két Al Ansar entitás él (SA: 73 SA-meccs, LB: 168 LB-meccs) — nem bizonyított, hogy egy klub |
| Al Ansar | LB | Premier League [LB] | ugyanaz a pár; a merge külön döntés |
| Al Najma | SA | Premier League [BH] | 22 BH + 14 SA meccs; a két ország keveredik |
| Al Shorta | IQ | Sudani Premier League [SD] | 34 SD + 20 XX + 16 IQ meccs, 4 forrás |
| Police United | TH | Premier League [UG] | 194 TH + 6 UG meccs: verseny-hozzárendelés, nem ország |
| Villa Dalmine | AR | Premier League [UG] | 330 AR + 9 UG meccs: verseny-hozzárendelés, nem ország |

Ezeknél a hiba nem (vagy nem csak) a csapat országkódja. Külön döntés kell.

#### 4.3.1. Webes ellenőrzés és döntés (2026-12-12)

Mind a hat sorra igazoltuk, hogy **két külön klub** viseli ugyanazt a nevet, vagy a
meccsek verseny-hozzárendelése hibás. A csapat országkódja ezért **nem** írandó
át; a meccseket kell a helyes entitásra tenni. Adat ma nem változott.

| # | Entitás (most) | Helyes ország | Helyes verseny | Bizonyíték | Döntés |
|---|---|---|---|---|---|
| 1 | Al Ansar `01a1fdc9-30f8-…` (LB, 320 meccs) | SA | Saudi First/Second Division | a meccsei mind SA-versenyűek (First Division League 244, Saudi League 68, King's Cup 3, Division 2 2); [Al-Ansar FC (Saudi Arabia)](https://en.wikipedia.org/wiki/Al-Ansar_FC_(Saudi_Arabia)) Medina; [SAFF](https://saff.com.sa/en/team.php?id=117) | **országcsere**: ez az entitás lesz SA (az ország most fordítva áll) |
| 2 | Al Ansar `01a259cc-98a2-…` (SA, 168 meccs) | LB | Lebanese Premier League | a 168 meccse mind LB Premier League (2015–2026, ellenfelek: Tadamon Sour, Al Mabarrah, Safa, Racing…); [Al Ansar FC](https://en.wikipedia.org/wiki/Al_Ansar_FC) Beirut | **országcsere**: ez az entitás lesz LB |
| 3 | Al Najma `01a1fc04-fc3b-…` (SA, 36 meccs) | SA (saját) | Saudi First Division | [Al-Najma SC (Saudi Arabia)](https://en.wikipedia.org/wiki/Al-Najma_SC_(Saudi_Arabia)) Unaizah | az SA ország marad; a 22 BH meccs át a BH entitásra |
| 4 | Al-Najma `01a22601-ab38-…` (BH, 174 meccs) | BH | Bahraini Premier League | [Al-Najma SC (Bahrain)](https://en.wikipedia.org/wiki/Al-Najma_SC_(Bahrain)) Manama | a BH entitás a Bahraini Al-Najma; ide jön a 22 meccs |
| 5 | Al Shorta `01a1f823-93a4-…` (IQ, 71 meccs) | IQ | Iraq Stars League | az iraki Al-Shorta a 2026-os AFC-meccsein is szerepel | az IQ ország marad; a 34 SD meccs új SD entitásra |
| 6 | Al Shorta SD (nincs entitás) | SD | Sudan Premier League 2017 | [Al-Shorta Al-Qadarif](https://en.wikipedia.org/wiki/2017_Sudan_Premier_League) (Kassala), 8. hely 2017-ben | **új** SD entitás kell az Al-Shorta Al-Qadarif névvel |
| 7 | Police United `01a24b7b-7449-…` (TH, 214 meccs) | TH | Thai League 1/2 | a thaiföldi Police United a Thai League-ben játszott | a TH ország marad; a 12 MR és 6 UG meccs külön entitásra |
| 8 | Police MR (nincs entitás) | MR | Mauritania Super D1 | [ASC Police Nouakchott](https://www.ffrim.org/equipes/as-police); a 12 MR-ellenfél (Ksar, Tevragh-Zeïne, SNIM, Nouadhibou, Kaédi) mind Super D1 klub | **új** MR entitás: ASC Police (Nouakchott) |
| 9 | Police UG (nincs entitás) | UG | Uganda Premier League | [Police FC](https://upl.co.ug/team/police-fc/), UPL 2026/27, 6. hely; a 6 UG-ellenfél (Mbarara City, Blacks Power, Lugazi, Entebbe UPPC, Kitara) mind UPL-klub | **új** UG entitás: Police FC (Uganda) |
| 10 | Villa Dalmine `01a1fa06-1849-…` (AR) | AR | Primera B Metropolitana | a Villa Dalmine argentin klub, Buenos Aires | az AR ország marad; a 9 UG meccs át az SC Villa entitásra |
| 11 | SC Villa `01a25578-ece2-…` (UG, 186 meccs) | UG | Uganda Premier League | [SC Villa](https://upl.co.ug/team/sc-villa/), UPL 2026/27; a „Villa Dalmine” UG-ellenfelek (Kitara, Express, Mbarara City, Blacks Power, Lugazi, BUL, Maroons, Entebbe UPPC) mind SC Villa ellenfelei | a 9 UG meccs ide kerül |

**Következtetés:** a 6 tartott sor **egyike sem** ugyanaz a hiba, ami a 37-es
listán volt.

- **Al Ansar (1–2):** a két entitás országkódja fel van cserélve. A soccerway
  entitás (`01a1fdc9-30f8`) minden meccse SA-versenyű, mégis LB a kódja; a
  v1-import entitás (`01a259cc-98a2`) minden meccse LB Premier League, mégis
  SA a kódja. Döntés: **országcsere** a két entitás között, meccs nem mozdul.
- **Al Najma (3–4), Al Shorta (5–6), Police United (7–9), Villa Dalmine
  (10–11):** a csapat országkódja helyes; a **meccsek** rossz entitáson
  vannak. Döntés: meccs-átírás meglévő (Al-Najma BH, SC Villa UG) vagy új
  (Al-Shorta Al-Qadarif SD, ASC Police MR, Police FC UG) entitásra.

**Nyitott:**

- Al Shorta SY entitáson 1 `Premier League [SY]` meccs (2026-11-19) — ez
  valószínűleg az Al-Shorta (Damascus), külön klub; ellenőrzés kell.
- A 3 AFC Challenge League meccs a soccerway Al Ansar entitáson (2026-10-
  17…23: Paro FC, Ahal, Al Ittihad) — a libanoni Al Ansar AFC-szereplése
  lehet; a csere után külön döntés, maradjon-e az SA entitáson vagy
  átkerüljön az LB-re.
- A 2 CAF Champions League meccs a Police United entitáson (2025-10) —
  forrás-ellenőrzés kell, melyik Police klubé.

**Nem ellenőrzött:** a 3 új entitás (Al-Shorta Al-Qadarif, ASC Police,
Police FC Uganda) még nem létezik a DB-ben; a meccs-átírás scriptje nem
készült el. Adat ma nem változott.

## 5. Végrehajtás

### 5.1. Dry-run (ma lefutott, csak SELECT)

A 4.1–4.3 listák a dry-run eredménye. A közvetlen mérés szerint a 135
T-meccsből **106 oldódik fel**, **29 marad `withheld`** (mind a C-lista
entitásait tartalmazza).

> **Javítás (2026-12-11, későbbi mérés):** a dokumentum első változata itt
> tévesen 1 maradék meccset írt. A hiba a szimulációban volt: a tartott
> csapatokra is a verseny országát használta. A helyes érték 29; a részletes
> meccs-szintű dry-run a 10. pontban van.

### 5.2. Apply (jóváhagyás után, egy tranzakció)

```sql
BEGIN;
CREATE TEMP TABLE fix(entity uuid PRIMARY KEY, old_cc text, new_cc text,
                      source_code text, competition text) ON COMMIT DROP;
INSERT INTO fix VALUES
  ('01a24a53-4230-755e-9b7c-ae9a60e961fa','GT','MT','v1-import','Challenge League [MT]'),
  -- … a 4.1 és 4.2 teljes listája …
  ('01a25a38-2904-75a5-8b38-8810568be92d','IT','BD','v1-import','Premier League [BD]');

WITH upd AS (
  UPDATE core.team t
     SET country_id = nc.id
    FROM fix f
    JOIN core.country oc ON oc.code = f.old_cc
    JOIN core.country nc ON nc.code = f.new_cc
   WHERE t.entity_id = f.entity
     AND t.country_id = oc.id          -- idempotencia + versenyhelyzet elleni őr
  RETURNING t.id, t.entity_id, oc.id old_id, nc.id new_id
)
INSERT INTO ops.audit_event (actor, action, subject_kind, subject_id, detail)
SELECT 'corrections-2026-12-11-team-country', 'team_country_correction', 'team', u.id,
       jsonb_build_object(
         'policy','team-country-fix-2026-12-11',
         'old_country_id', u.old_id, 'new_country_id', u.new_id,
         'team_entity_id', u.entity_id,
         'source_code', f.source_code, 'competition', f.competition,
         'evidence','a csapat összes meccse a verseny országának bajnokságában van')
  FROM upd u JOIN fix f ON f.entity = u.entity_id;
COMMIT;
```

- **Idempotens:** a `WHERE t.country_id = oc.id` miatt a második futás
  `UPDATE 0`, audit sem íródik.
- **Nincs széles szabály:** csak a 37 explicit entitás, listából.
- **Őr:** ha egy sor időközben más országot kapott, kimarad (nem írjuk felül).

### 5.3. Ellenőrzés

```sql
-- 1) maradt-e javítandó sor a listából
SELECT count(*) FROM fix f JOIN core.team t ON t.entity_id=f.entity
 JOIN core.country c ON c.id=t.country_id WHERE c.code <> f.new_cc;   -- várt: 0

-- 2) audit = tényleges UPDATE
SELECT count(*) FROM ops.audit_event
 WHERE action='team_country_correction'
       AND detail->>'policy'='team-country-fix-2026-12-11';               -- várt: 37

-- 3) gate újramérés (a withheld T-halmaz lekérdezése, 2. pont)
--    várt: 135 → 29 (a 10. pont szerint)
```

## 6. Visszaállítás

Minden érintett sor auditja tartalmazza az `old_country_id`-t, ezért a
visszaállítás egy lekérdezés:

```sql
UPDATE core.team t SET country_id = (a.detail->>'old_country_id')::uuid
  FROM ops.audit_event a
 WHERE a.action='team_country_correction'
       AND a.detail->>'policy'='team-country-fix-2026-12-11'
   AND a.subject_id = t.id;
```

A visszaállítás után új audit sor készül (`team_country_correction_rollback`,
ugyanazzal a `policy`-kulccsal), hogy a lánc teljes legyen. Törlés nem történik.

> **Kulcs-egyeztetés (2026-12-13):** a script a batch-nevet a `detail->>'policy'`
> kulcsba írja (`scripts/archive/2026-12/corrections-2026-12-11-team-country-fix.sql`), nem a
> `batch` kulcsba. Ezért a fenti ellenőrző és visszaállító lekérdezés is a
> `policy` kulcsot használja. A dev adatbázisban a `team_country_correction`
> sorok `policy` értéke `team-country-fix-2026-12-11` (37 sor), a `batch`
> kulcs üres — a korábbi `batch`-es lekérdezés ezért 0-t adott volna.

## 7. Kockázatok

- **A verseny országa is rossz lehet.** A bizonyíték-szabály ezt kizárja: a
  csapat meccseinek országa és a verseny országa egyezik, tehát a javítás
  önmagához konzisztens. Ha a verseny országa lenne rossz, az a V-osztály.
- **A v1-import újrafuttatása visszahozhatja a rossz kódot?** Nem: a
  `COALESCE` miatt a meglévő (javított) országot nem írja felül.
- **A B-lista ikertestvére későbbi merge-nél ütközhet:** a merge előtt
  `merge-team` dry-run kötelező; a mostani országjavítás után a kontextus
  egyezik, ezért az őr átengedi.
- **Al Ansar / Al Najma:** valódi külön klub is lehet; ezért C, nem merge.
- **A szám 135, nem 132:** a különbség új v1-import sorokból jön; a terv
  entitáslistát rögzít, nem meccsszámot.

## 8. Nem ellenőrzött

- A 37 ország valódi, külső (webes) megerősítése nem történt meg; a bizonyíték
  belső konzisztencia (meccstörténet + verseny országa).
- A B-lista merge-je nem futott, csak a számok mérése készült el.
- A C-lista hat sorának helyes értéke nyitott döntés.

## 9. Nyitott döntési pont

1. Jóváhagyod-e a 37 országjavítást (A + B ország-lépés) egy batch-ben?
2. A 10 ikertestvér merge-e külön szelet legyen-e (javaslom: igen)?
3. A C-lista 6 sora: melyik a helyes ország / verseny?

## 10. Meccs-szintű dry-run, forrásonként (2026-12-11)

A 2026-12-10-i S296 mérés **132 meccset** sorolt ide. A mai újramérés
**135 meccs**, **11 verseny**, 43 entitás. A 3 többlet a 12-09/12-10-i új
`v1-import` napokból jön.

### 10.1. Forrás szerint

A rossz országot adó forrás a csapat egyetlen aktív source-refje. Egy meccsnek
két oldala van, ezért a „rossz oldal” oszlop összege 270 (135 × 2).

| Forrás | Entitás | Rossz oldal | Javítható | Tartott |
|---|---|---|---|---|
| `v1-import` | 39 | 263 | 240 | 23 |
| `research` | 2 | 3 | 0 | 3 |
| `soccerway` | 1 | 2 | 0 | 2 |
| több forrás (`openfoot`+`research`+`soccerway`+`tipplap`) | 1 | 2 | 0 | 2 |
| **Összesen** | **43** | **270** | **240** | **30** |

### 10.2. Verseny szerint (meccs)

| Verseny | Meccs | Feloldódik | Marad |
|---|---|---|---|
| Premier League | 59 | 34 | 25 |
| Division di Honor [AW] | 24 | 24 | 0 |
| Challenge League [MT] | 20 | 20 | 0 |
| Regionale 1 [RE] | 10 | 10 | 0 |
| Division 2 [SA] | 6 | 4 | 2 |
| Régional 1 [GF] | 4 | 4 | 0 |
| National Amateur League [MT] | 3 | 3 | 0 |
| Liga 1 [MD] | 3 | 3 | 0 |
| Liga 2 [MD] | 2 | 2 | 0 |
| Sudani Premier League [SD] | 2 | 0 | 2 |
| U19 League [AE] | 2 | 2 | 0 |
| **Összesen** | **135** | **106** | **29** |

### 10.3. A maradék 29 meccs

Mind a C-lista (tartott) entitásait tartalmazza:

| Tartott entitás | Rossz oldal |
|---|---|
| `Al Ansar` (két entitás, SA és LB) | 24 |
| `Al Najma` | 2 |
| `Al Shorta` | 2 |
| `Police United` | 1 |
| `Villa Dalmine` | 1 |

A 29 meccsből egyben **mindkét** oldal tartott (`Police United – Villa
Dalmine`). Az `Al Ansar` 24 oldala 22 meccsen van.

> **Javítás (2026-12-12):** az első változat itt azt írta, hogy az
> `Al Ansar – Salam Zgharta` fixture ötször szerepel, és ez duplikátum-kérdés.
> Ez téves. A mérés szerint 5 sor van, de **5 különböző szezonban**
> (2015/16, 2016/17, 2017/18, 2018/19, 2020/21), különböző napon és
> eredménnyel; a fordított páros is 5 szezonban. Duplikátum nincs, merge nem
> kell. Ellenőrzés: `scripts/archive/2026-12/check-2026-12-12-c-list-fixture-duplicates.sql`.

### 10.4. Dry-run parancsok

A fenti számok read-only lekérdezésekből jönnek: a `withheld` gate-sorok
szűrése a `FOREIGN_TEAMS_DOMESTIC_COMPETITION` blokkra, a V- és L-osztály
kizárása, majd oldalanként a csapat országának összevetése a verseny
országával. A javítási lista (37 entitás) a 4.1–4.2 táblában van.

> **Frissítés (2026-12-13):** a 10.3 pont 29-es száma és a 4.3.1 szerinti
> 39 meccs már nem áll fenn. Az Al Ansar országcsere 2026-12-12-én lefutott,
> a C-lista miatt ma **6** meccs van `withheld` állapotban (mind az Al-Najma
> BH entitáson, szaúdi First Division League-ben). A mérés és a meccs-átírás
> terve: `docs/superpowers/plans/2026-12-13-c-list-match-rewrite.md`, a
> méréshez `scripts/archive/2026-12/check-2026-12-13-c-list-withheld.sql`.

## 11. Futtatható javítási script (2026-12-11)

A terv végrehajtható változata: `scripts/archive/2026-12/corrections-2026-12-11-team-country-fix.sql`.
Alapból **dry-run** (csak SELECT, a végén `ROLLBACK`), íráshoz `-v apply=true` kell.

```bash
# dry-run
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
  -f scripts/archive/2026-12/corrections-2026-12-11-team-country-fix.sql
# élesítés (jóváhagyás után)
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
  -f scripts/archive/2026-12/corrections-2026-12-11-team-country-fix.sql
```

### 11.1. A script felépítése

1. `fix` temp tábla: 37 sor (entitás, régi kód, új kód, A/B csoport, bizonyító
   verseny) — a 4.1 és 4.2 táblából generálva.
2. Őr: hiányzó csapat, merge-ölt entitás, nem létező országkód, ütközés.
3. Soronkénti kép: `javítandó` / `már jó` / `ÜTKÖZÉS`.
4. Gate-hatás szimuláció a `withheld` + `FOREIGN_TEAMS_DOMESTIC_COMPETITION`
   sorokon, a javított országokkal.
5. Élesítés (`apply=true`): `UPDATE ... WHERE country_id = régi` + audit
   (`policy=team-country-fix-2026-12-11`, `old_row`, `from/to_country_id`).
6. Utóellenőrzés; a visszaállítás kommentből futtatható.

### 11.2. Dry-run eredmény (2026-12-11, futtatva)

| Mérés | Érték |
|---|---|
| `fix` sorok | 37 |
| hiányzó csapat / merge-ölt / rossz kód / ütközés | 0 / 0 / 0 / 0 |
| javítandó | 37 |
| `withheld` sor ezzel a blokkolóval | 240 |
| ebből a szimuláció szerint blokkoló | 238 |
| blokkoló oldala a javítási listán (meccs) | **134** |
| ebből feloldódik | **134** |
| javítás után is blokkoló (listán lévő oldallal) | **0** |
| listán kívüli (V/L/C) meccs | 104 |

A 240-ből 104 meccs marad `withheld`: ezek a V-osztály (LaLiga 2 54,
Primera B 3), az L-osztály (USL Championship 23, 1. Liga Classic 16,
Premier League [SG] 9) és a C-lista (Al Ansar [LB], Al Najma, Al Shorta,
Police United, Villa Dalmine).

### 11.3. Eltérés a korábbi 135 / 106 / 29 méréshez

A 10. pont meccsszintű mérése 135 T-meccset és 106 feloldódó / 29 maradó
meccset adott. A script ma **134** listán lévő oldalú meccset és **0**
maradékot mér a saját, szűkebb definíciójával (blokkoló oldal csapata a
javítási listán). A különbség oka a definíció: a 10. pont oldalanként
számolt, és a C-lista oldalait is a T-osztályba tette. A script a
`publish_gate` soraira mér, ezért a javítás hatását pontosan mutatja:
a 37 ország javítása a listán lévő oldalú meccsek közül mindet feloldja.
A 132 (2026-12-10) → 134 (2026-12-11) növekedés új `v1-import` napokból jön.

### 11.4. Idempotencia (bizonyítva)

Két azonos apply ugyanabban a tranzakcióban (majd `ROLLBACK`, adat nem
változott):

```text
INSERT 0 37   -- első futás: 37 UPDATE + 37 audit
INSERT 0 0    -- második futás: 0 UPDATE, 0 audit
```

Az adatbázisban az `ops.audit_event` sorok száma ehhez a policyhoz: **0**.

### 11.5. Élesítés utáni teendő

A script csak a `core.team.country_id`-t írja. A `publish_gate` sorok nem
változnak maguktól: a 134 meccset **újra kell értékeltetni** (reverify), és
csak utána lesz a gate állapota `verified_publish`. A reverify külön lépés,
nem része ennek a scriptnek.

### 11.6. Nem ellenőrzött

- Az élesítés (`apply=true`) valódi adaton nem futott; csak a dry-run és a
  rollback-olt idempotencia-teszt.

## 12. Élesítés (2026-12-12)

Jóváhagyás után a script `-v apply=true` jelöléssel, **egy tranzakcióban**, a
37 explicit entitás listájával lefutott.

| Mérés | Érték |
|---|---|
| `fix` sorok | 37 |
| hiányzó csapat / merge-ölt / rossz kód / ütközés | 0 / 0 / 0 / 0 |
| `UPDATE` | 37 |
| `team_country_correction` audit (`policy=team-country-fix-2026-12-11`) | **37** |
| utóellenőrzés: rossz ország / jó ország | 0 / 37 |
| ismételt apply | `UPDATE 0`, új audit 0 (idempotens) |

T-halmaz (a blokkoló oldal csapata a 37-es listán, `withheld` +
`FOREIGN_TEAMS_DOMESTIC_COMPETITION`):

| Mérés | Előtte | Utána |
|---|---|---|
| T-halmaz (meccs) | **144** | **0** |
| blokkolt `withheld` meccs ezzel a blokkolóval | 288 | 144 |

A terv 135-ös száma 2026-12-11-i mérés volt; 2026-12-12-re a `v1-import` új
napjai miatt 144-re nőtt. A javítás után a listán lévő csapatok egyike sem
blokkol.

A maradék 144 `withheld` meccs a V-osztály (LaLiga 2 54, Primera B 3), az
L-osztály (USL Championship 23, 1. Liga Classic 16, Premier League [SG] 9,
BVIFA 12, NASL 6, NISA 1, Premier Division [GD] 5, First Division League [SA]
16, Saudi First Division 1, El Salvador 6, Yemeni League 2, Liga AUF 4+2) és a
C-lista (Al Ansar [LB] 32, Al Najma, Al Shorta, Police United, Villa Dalmine).

**Következő lépés:** a gate sorai maguktól nem változnak; a 144 korábbi
T-meccset `reverify`-vel újra kell értékeltetni (11.5). Az élesítés után a
`core.team` országa helyes, a gate állapota a reverify-ig marad `withheld`.

Visszaállítás: a script végén kommentelt blokk az audit `old_row` mezőjéből
állítja vissza az országot, és saját rollback audit-sort ír.
- A 37 ország külső (webes) megerősítése nem történt meg; a bizonyíték belső
  konzisztencia (meccstörténet + verseny országa).
- A B-lista 10 ikertestvérének merge-je továbbra is külön szelet.

## 13. Reverify (2026-12-13)

A 37 országjavítás után a `publish_gate` sorai maguktól nem változnak (11.5).
A reverify a T-halmaz napjaira futott, nem a teljes 2008–2026 tartományra.

- T-halmaz a futtatás előtt: **142 meccs** (nem 144: a 2026-12-13-i C-lista
  relink 2 meccset már kivett a blokkoló-készletből), 131 nap, 42 773 meccs.
- Futtatás: `footballctl reverify --from D --to D` naponként, 132 nap
  (2008-11-15 … 2026-06-21), **0 hiba**.
- T-halmaz a futtatás után: **0**.

`withheld` blokkolónként:

| Blokkoló | Előtte | Utána |
|---|---|---|
| MATCH_RESULT_REQUIRED | 2530 | 2529 |
| FOREIGN_TEAMS_DOMESTIC_COMPETITION | 243 | **101** |
| PENS_WITHOUT_ET | 86 | 85 |
| DUPLICATE_NATURAL_KEY | 1 | 1 |
| SAME_TEAM_BOTH_SIDES | 1 | 1 |
| **Összes withheld** | **3911** | **3763** |

Állapot-összeg: verified 696 060, provisional 536 593, withheld 3 763
(összesen 1 236 416 = `core.match`).

## 14. B-lista merge (2026-12-13)

A 4.2 B-lista 10 ikertestvére. Ebből 4 már 2026-12-12 09:42–09:43-kor
beolvadt (`S-dup-2026-12-12`), a maradék 6 most.

| Csapat | Túlélő | Áldozat | Átvitt meccs |
|---|---|---|---|
| Rabat Ajax [MT] | `01a24a52-a889` | `01a25b00-a1dc` | 8 |
| Al Sahel [SA] | `01a25602-4e17` | `01a1f823-926d` | 0 |
| Al-Kawkab [SA] | `01a25602-4a2b` | `01a1fdc9-2d87` | 0 |
| Diamond Stars [SL] | `01a25a35-be43` | `01a1f398-e537` | 0 |
| East End Lions [SL] | `01a255fe-1363` | `01a1fdc9-2e32` | 2 |
| Mighty Blackpool [SL] | `01a25a35-cc37` | `01a1fdc9-2e2a` | 0 |

Dry-run (mind a 6): lehetséges duplikált meccs **0**. Apply után:
meccs 10, alias 1, ref 6, asset 1, tabella 0, szezon-stat 0; eldobva 0;
merge utáni duplikált meccs **0**. Audit: 6 `team_merge` sor,
`note = B-lista-2026-12-13: …`.

**Fortis előzetes ellenőrzés:** a 2026-12-12-i merge után a túlélőn
`fact.season_team_stats` = **22** sor (2 szezon × 11 kulcs: matches, wins,
draws, losses, goals_for, goals_against, goal_difference, points, position,
goals_per_game, goals_conceded_per_game). Az áldozaton 0 sor, eldobott sor 0.

**Ellenőrzés:** a 20 B-lista entitásból 10 él, 10 beolvadt, 0 hiányzik.
A 10 csoportban egyenként pontosan 1 élő entitás → B-lista duplikátum **0**.
Globálisan 2 duplikált csoport maradt, egyik sem B-lista:
`gotham fc` [US, női] és `utah royals` [US, női] (2026-11-21 és 2026-12-09).
`integrity`: duplikált fixture-csoport 188 (változatlan), cross-source 63;
a merge nem hozott új duplikált meccset.
