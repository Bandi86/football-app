# Duplikált korosztályos csapat-entitások és auditált merge-sorrend (2026-12-11)

**Státusz: TERV, adat nem változott.**

## 1. Mérés

| Mutató | Érték |
|---|---|
| Youth csapat | 2 294 |
| Különböző név | 2 138 |
| Azonos név + azonos nem, több entitás | 111 csoport / 242 csapat (131 felesleg) |
| Azonos név, eltérő nem | 25 név (női csapat — **nem** duplikátum) |
| Csoport, amelyben `XX` országú tag van | 86 |

Kockázati osztály (azonos név + nem):

| Osztály | Csoport | Csapat | Jelentés |
|---|---|---|---|
| C1 | 18 | 43 | van 0 meccses tag |
| C2 | 77 | 167 | a kisebbik oldal < 20 meccs |
| C3 | 16 | 32 | mindkét oldal ≥ 20 meccs |

## 2. Példa: Argentina U17 (4 entitás)

| Entitás | Nem | Ország | Meccs | Létrehozva |
|---|---|---|---|---|
| `01a2603e-…-394eda2c95c2` | male | AR | 70 | 2026-12-10 |
| `01a1f398-…-1f2fc6244bb5` | male | AR | 3 | 2026-11-19 |
| `01a22b2c-…-752b9f81219e` | male | XX | 3 | 2026-11-30 |
| `01a20d2a-…-b46d52ac2363` | female | XX | 4 | 2026-11-24 |

A három férfi entitás egy csapat; a női külön entitás. A férfi survivor a
70 meccses, 2026-12-10-i sor.

## 3. Kapcsolat a 12 kétjelöltes refel

A relink jelöltjei között több duplikátum-tag van: `Kuwait U23` (XX, 3),
`Luxembourg U19` (XX, 3), `Serbia U21` (XX, 0), `Germany U17` (XX, női, 4).
Ezért a sorrend: **előbb merge, aztán relink** — különben a ref egy olyan
entitásra kerül, amely később áldozat lesz, és kétszer kell mozgatni.

## 4. Túlélő kiválasztása (determinisztikus, találgatás nélkül)

Sorrend, az első döntetlen-feloldó nyer:

1. több meccs;
2. több aktív `source_entity_ref`;
3. régebbi `core.entity.created_at`;
4. ha mind egyezik: **nem** merge, kézi döntés.

Ország: a túlélő országa marad. Ha a túlélő `XX` és az áldozat valódi országú,
az országot előbb javítani kell (külön, auditált lépés), különben a merge
`XX`-t hagy a kanonikus soron.

## 5. Merge-sorrend (fázisok)

Minden fázis: dry-run → egy csoport apply → ellenőrzés → következő csoport.
Egy csoport = egy név + nem.

### P1 — 0 meccses tag (2026-12-11-i C1: 18 csoport, 43 csapat; **2026-12-14-i valós: 4 csoport / 8 csapat** — lásd 10. szakasz)
- Feltétel: a csoportban van 0 meccses tag, a másik oldalon van meccs.
- Parancs: `footballctl identity merge-team --from <áldozat> --to <túlélő>`
  (dry-run), majd `--apply`.
- Kockázat: kicsi. A meccs nélküli tag csak refet és aliast hoz.

### P2 — kicsi oldal + `XX` ország (C2 része)
- Feltétel: a kisebbik oldal < 20 meccs ÉS országa `XX`.
- Előtte ország-javítás, ha a túlélő `XX`.
- Kockázat: kicsi. A kis oldal meccsei jellemzően barátságos vagy selejtező
  sorok.

### P3 — kicsi oldal, valódi ország (C2 maradéka)
- Feltétel: a kisebbik oldal < 20 meccs, mindkettő valódi ország.
- A preview `potential_duplicate_matches` értéke > 0 esetén a merge után
  ellenőrizni kell, nem keletkezett-e két sor ugyanarra a meccsre
  (`ops.dedupe` listával), és csak utána mehet a következő csoport.
- Kockázat: közepes.

### P4 — mindkét oldal ≥ 20 meccs (C3: 16 csoport, 32 csapat)
- **Nem** merge-elünk előbb, mint a meccs-szintű dedupe: itt a v1 seed és az
  ingest párhuzamos sorai állnak (pl. `Fiorentina U19` 185 vs 108 meccs).
- Sorrend csoporton belül: azonos verseny + szezon meccseinek dedupe-ja, majd a
  csapat-merge.
- Kockázat: nagy; külön jóváhagyás kell rá.

## 6. Ellenőrzés minden fázis után

- `footballctl identity duplicates`: a csoportszám a fázis előtti érték mínusz
  a feldolgozott csoportok száma.
- `ops.entity_merge_archive`: soronként egy új sor (teljes előtte-állapot).
- `ops.audit_event` `team_merge`: darabszám = mergelt csapatok száma.
- `footballctl integrity-check match-refs`: 0.
- `./scripts/check-foundation.sh`: exit 0.

## 7. Visszaállítási út

Minden merge a `ops.entity_merge_archive.payload`-ba írja az entitást, a
meccseket, a refeket és az aliasokat. Visszaállítás: célzott script, amely a
payloadból visszaírja az áldozat entitását, a meccs-hivatkozásokat és a
refeket, `entity_merge_restore` audittal — ugyanaz a minta, mint a
`dedupe_merge_restore` esetében.

## 8. Nyitott döntés

- A 25 azonos nevű, eltérő nemű név (női csapat) név-konvenciója külön döntés.
- A P4 köre (16 csoport) csak a meccs-szintű dedupe után indulhat.
- Az `XX` ország javítása a merge előtt külön jóváhagyást igényel.

## 9. P1 végrehajtás (2026-12-12)

**Státusz: RÉSZBEN VÉGREHAJTVA — 1 csoport mergelve, 6 csoport blokkolva.**

Mérés a dev DB-ből (azonos `canonical_name` + nem, `age_group='youth'` vagy
`branch='youth'`, élő entitás): **7 csoport / 14 csapat**, nem 18. A terv 12-11-i
száma azóta csökkent (relink + merge szeletek).

Minden csoportban 2 tag: 1 db 0 meccses áldozat, 1 meccses túlélő.

| Csoport | Áldozat ország | Túlélő ország | Dry-run |
|---|---|---|---|
| Australia U17 | XX | AU | **blokkolt**: „eltérő kontextus” |
| Austria U21 | XX | XX | OK — apply megtörtént |
| Egypt U17 | XX | EG | blokkolt |
| Fulham U21 | XX (nincs ország) | GB | blokkolt |
| Serbia U21 | XX | RS | blokkolt |
| Uganda U17 | XX | UG | blokkolt |
| Uruguay U17 | XX | UY | blokkolt |

Ok: a `identity merge-team` őre azonos országot követel, az áldozat viszont
`XX`. A 4. szakasz szerinti sorrend érvényes: **előbb ország-pótlás, aztán
merge** (a `scripts/archive/2026-12/corrections-2026-12-12-xx-country-fill.sql` dry-runja
27 javítandót mért).

Apply (Austria U21):
`identity merge-team --from 01a20ddf-24ba-766f-943d-ab5d008e9881 --to 01a20ddf-3254-72a9-bf08-e767d00828c0 --apply`
→ meccs 0 | alias 1 | ref 1 | asset eldobva 1 | merge utáni duplikált meccs 0.

Ellenőrzés:

| Mutató | Előtte | Utána |
|---|---|---|
| `ops.entity_merge_archive` | 1 494 | **1 495** |
| `ops.audit_event` `team_merge` | 1 298 | **1 299** |
| P1 csoport (2 tagú, 0 meccses) | 7 | **6** |
| Az áldozat `merged_into_id` | – | `Austria U21` |

`footballctl integrity --from 2026-12-12 --to 2026-12-12`: aktív ref összevont
entitásra 0, aktív match-ref meccs nélkül 0, verdict OK (adathiány jelzéssel).

Következő lépés: a 6 blokkolt csoportnál előbb ország-pótlás kell, utána a
merge. Ehhez külön jóváhagyás.

## 10. P1 újramérés (2026-12-14) — 4 csoport / 8 csapat

**Státusz: MÉRÉS KÉSZ, DRY-RUN NEM INDULT.**

A P1 definíciója változatlan (azonos `canonical_name` + azonos nem, élő entitás,
`age_group='youth'` vagy `branch='youth'`, 2 tag, az egyik 0 meccses, a másik
meccses). Mai mérés: **4 csoport / 8 csapat**, nem 18 és nem 8.

| Csoport | Áldozat (0 meccs) | Áldozat ország | Túlélő ország | Túlélő meccs |
|---|---|---|---|---|
| Australia U17 | `01a2304d-8df5-7785-9e71-9b075ba035c2` | XX | AU | 28 |
| Fulham U21 | `01a1f823-9689-75ac-903e-bcc6f8cb8027` | nincs ország (`NULL`) | GB | 89 |
| Serbia U21 | `01a208e0-6fdf-7262-8fad-64e11f6eace3` | XX | RS | 56 |
| Uruguay U17 | `01a22b2c-5d43-70ec-b46d-e3c9f36a565a` | XX | UY | 83 |

Mind a 4 csoport ugyanaz a helyzet, mint 2026-12-12-én: az áldozat országa `XX`
vagy hiányzik, ezért a `identity merge-team` őre `eltérő kontextus` hibát ad.
**P1 ország-pótlás nélkül nem futtatható.** A `NULL` országú Fulham U21-re a
`XX → valódi ország` javítás nem hat, külön kezelés kell.

### Miért 18 a tervben és miért 4 ma

| Dátum | C1 / P1 csoport | Ok |
|---|---|---|
| 2026-12-11 | 18 csoport / 43 csapat | alapmérés: azonos név + nem, van 0 meccses tag (2 294 youth csapat) |
| 2026-12-12 | 7 csoport / 14 csapat | relink- és merge-szeletek után; Austria U21 apply → 6 |
| 2026-12-14 | **4 csoport / 8 csapat** | Egypt U17 és Uganda U17 merge-ölve ma |

Az utolsó két csoport eltűnésének bizonyítéka (`ops.audit_event`, `team_merge`):
`01a273f4-af5d-7445-846c-959d3ec3554e` (Egypt U17) és
`01a273f4-b889-7361-97e7-efa888d7306a` (Uganda U17), 2026-12-14.

Közben a youth csapatok száma nőtt (2 294 → 2 966), mert 2026-12-12-én nagy
tömegű, 0 meccses youth entitás jött létre (`01a26992…` blokk). Ezek nem
növelik a P1 kört: nincs azonos nevű párjuk.

### A 8 csoport / 16 csapat szám nem jött ki

A 2026-12-14-i mérés nem adott 8 csoportot egyik definícióval sem:

| Definíció | Csoport | Csapat |
|---|---|---|
| youth + név + nem (a P1 szabály) | 4 | 8 |
| youth + név (nem nélkül — férfi és női egy csoportban) | 7 | 15 |
| youth + név + nem + ország (a `identity duplicates` kulcsa) | 0 | 0 |
| minden csapat + név + nem | 58 | 116 |
| minden csapat + név + nem + ország | 1 | 2 |

A 8/16 tehát vagy korábbi állapot, vagy más kulcs. A terv a mérhető, reprodukálható
számot (**4 csoport / 8 csapat**) használja addig, amíg a 8/16 forrása nem tisztázott.

### Végrehajtás (2026-12-14)

**Státusz: KÉSZ — 4 csoport ország-pótolva és merge-ölve.**

1. Ország-pótlás: `scripts/archive/2026-12/corrections-2026-12-14-p1-country-fill.sql`.
   Dry-run: 4 `javítandó`, 0 ütközés, 0 kihagyás. Apply: 4 UPDATE +
   4 `team_country_correction` audit (policy `team-country-p1-fill-2026-12-14`,
   batch `youth-p1-blocked-2026-12-14`).
2. Merge 4 dry-run: mind `meccsek: 0`, `lehetséges duplikált meccs: 0`, 1 ref,
   0–1 alias, 0–1 asset. Apply: 4 merge, meccs 0, ref 4, alias 3, asset eldobva 2,
   merge utáni duplikált meccs 0.

Ellenőrzés:

| Mutató | Előtte | Utána |
|---|---|---|
| `ops.entity_merge_archive` | 1 700 | **1 704** |
| `ops.audit_event` `team_merge` | 1 500 | **1 504** |
| `team_country_correction` (ebből policy) | 0 | **4** |
| `core.match` | 1 236 282 | **1 236 282** |
| `XX` csapat | 1 741 | **1 738** |
| P1 csoport | 4 | **0** |

Idempotencia: a pótlás második futása 0 `to_fix` / 4 `kihagyva: merge-ölt`;
a merge újrafuttatása `Error: valamelyik entitás már merge-ölt`.

### Következő lépés

1. P2 fázis: kicsi oldal + `XX` ország (C2 részhalmaza).
2. A `NULL` országú csapatok (96 db) külön szelete: a `XX`-javítás rájuk nem hat.
3. A 12-11-i C1 maradék (C2/C3) csak a meccs-szintű dedupe után indul.

## 11. P2 felmérés (2026-12-14) — 21 csoport, apply előtt megállva

**Státusz: FELMÉRVE, ELŐNÉZET KÉSZ, APPLY NEM INDULT.**

Definíció: azonos `canonical_name` + nem, élő youth entitás, a kisebbik oldal
20 meccs alatt, és az országa `XX`. Mérőszkript:
`scripts/archive/2026-12/check-2026-12-14-p2-preview.sql` (olvasó, ROLLBACK).

Összesen **21 csoport / 42 csapat**. Mind 2 tagú, a kisebbik oldal 1–8 meccses.
A csoportokban a kisebbik oldal országa `XX`, a túlélőé valódi ország, ezért a
`identity merge-team` mind a 21 esetben `eltérő kontextus` hibát ad (dry-run
bizonyíték: 21/21 hiba). **P2 is ország-pótlás nélkül nem futtatható.**

| Csoport | Áldozat meccs | Túlélő ország | Túlélő meccs | Alias | Ref | Szezon-stat | Asset |
|---|---|---|---|---|---|---|---|
| Arsenal U19 | 4 | GB | 19 | 1 | 1 | 11 | 1 |
| Aston Villa U19 | 5 | GB | 11 | 1 | 1 | 11 | 1 |
| Bodø/Glimt U19 | 5 | NO | 10 | 1 | 1 | 11 | 1 |
| Chelsea U19 | 2 | GB | 8 | 1 | 1 | 0 | 1 |
| Dinamo Tbilisi U19 | 3 | GE | 9 | 1 | 1 | 0 | 2 |
| Ecuador U17 | 2 | EC | 71 | 1 | 1 | 0 | 1 |
| Galatasaray U19 | 5 | TR | 10 | 1 | 1 | 11 | 1 |
| Genk U19 | 2 | BE | 6 | 1 | 1 | 0 | 1 |
| Kuwait U23 | 3 | KW | 29 | 1 | 1 | 11 | 1 |
| Liverpool U19 | 5 | GB | 15 | 1 | 1 | 11 | 2 |
| Luxembourg U19 | 1 | LU | 59 | 1 | **0** | 0 | 0 |
| Maccabi Tel Aviv U19 | 3 | IL | 31 | 1 | 1 | 0 | 2 |
| Manchester City U19 | 5 | GB | 19 | 1 | 1 | 11 | 1 |
| Mozambique U17 | 4 | MZ | 14 | 3 | 2 | 11 | 1 |
| Qatar U17 | 1 | QA | 32 | 1 | 1 | 0 | 1 |
| Real Betis U19 | 5 | ES | 49 | 1 | 1 | 11 | 1 |
| Salzburg U19 | 3 | AT | 11 | 1 | 1 | 0 | 2 |
| Shakhtar Donetsk U19 | 5 | UA | 41 | 1 | 1 | 11 | 2 |
| Slovan Bratislava U19 | 8 | SK | 36 | 1 | 1 | 11 | 1 |
| Valletta U19 | 2 | MT | 4 | 1 | 1 | 0 | 0 |
| Žilina U19 | 5 | SK | 35 | 1 | 1 | 0 | 1 |

Összesített előnézet: **78 meccs**, **0 lehetséges duplikált meccs**, 21 ref,
23 alias, 121 szezon-stat, 24 asset.

### Kockázatok

- A Luxembourg U19 `01a22601-d9f6-7525-ae73-8b63ed387cdc` 0 aktív refje van, és a
  korábbi döntés szerint az egyetlen meccse női kvalifikációs verseny: **kihagyandó**.
- Több csoportban a túlélő is kicsi (Valletta U19 4 meccs, Genk U19 6, Chelsea U19 8).
  Itt a „kisebbik oldal < 20” feltétel mindkét oldalra igaz lehet: érdemes
  ellenőrizni, hogy a túlélő valóban a nagyobb entitás.
- 0 duplikált meccs: a merge nem hoz létre két sort ugyanarra a meccsre.

### Következő lépés

1. Ország-pótlás a 20 áldozatra (`XX` → a túlélő országa), a Luxembourg U19
   kihagyásával, a P1-nél használt minta szerint, saját policy-vel.
2. Utána csoportonként dry-run → apply → ellenőrzés a 6. szakasz szerint.
