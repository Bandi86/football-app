# 2026-12-16 — Cross-competition season-hivatkozások: minta és auditált javítási terv

**Státusz: TERV — adat nem változott. A mérő script futott (exit 0, ROLLBACK).**

## 1. Kérdés

Azok a `core.match` sorok, amelyeknek a `season_id`-je olyan `core.season`
sorra mutat, amelynek a tulajdonosa (`season.competition_id`) MÁS verseny, mint
a meccs versenye (`match.competition_id`). A feladat: a minta felmérése és
külön, auditált javítási terv készítése (apply nélkül).

Kapcsolódó döntés: `docs/decisions/2026-12-15-segunda-division-uy-season-merge.md`
(2. pont: 13 verseny, 14 475 sor; 7. pont: külön szelet).

## 2. Mért állapot (2026-12-16)

Mérő script: `scripts/archive/2026-12/check-2026-12-16-cross-competition-season-refs.sql`
(csak olvasás, `ROLLBACK`; futott: exit 0; napló:
`/tmp/cross_refs_check_20261216.log`).

### 2.1 Összesítő

| Mutató | Érték |
|---|---:|
| Cross-competition season-hivatkozás | **13 108 sor** |
| Érintett meccs-verseny | **12** |
| Érintett verseny-pár (meccs-verseny → season-verseny) | **12** |
| Érintett `core.season` sor (forrás) | **43** |
| `ops.editorial_hold` alatt (S317_unresolved_result) | **39** (37 CH, 1 PLIC, 1 AR) |
| Archív dedupe survivor (dedupe_archive, distinct) | **53** (186 archive sor) |
| `core.standing` sor érintett csapatra a forrás-szezonban | **0** |
| Saját, azonos címkéjű szezon NEM létezik | **391 sor** (Serie A [BR] 2005, 2006) |
| Átkötés utáni duplikátum (azonos csapatpár, ≤ 1 nap) | **0** |

Változás a 2026-12-15-i döntési doksihoz képest (13 verseny, 14 475 sor):
a `World Cup U17 [XX] → Group I/K/L [XX]` 18 sora eltűnt (ma 0 sor), a
`Segunda División [UY] → LaLiga 2 [ES]` 30 → 27 sor (a 12-16-i dedupe apply),
a `Primera Nacional [AR] → LaLiga 2 [ES]` 67 → 64 sor.

### 2.2 A 12 verseny-pár

| # | Meccs-verseny | Season-verseny | Sorok | Címkék | Saját azonos címkéjű szezon | Saját szezon meccsei most | Forrás-szezonok összes meccse / ebből marad a cross nélkül |
|---|---|---|---:|---:|---|---:|---:|
| 1 | 1. Liga Classic [CH] | Challenge League [CH] | 9 607 | 20 (2007/08 … 2026/27) | mind a 20 megvan (19 üres, 2007/08: 545) | 545 | 12 969 / 3 362 |
| 2 | Serie A [BR] | Serie A [IT] | 2 004 | 10 (2002 … 2011) | 8 megvan; hiányzik: 2005, 2006 | 187 (3, 1, 1, 36, 36, 36, 36, 38) | 2 004 / **0** |
| 3 | Serie B [BR] | Serie B [IT] | 1 206 | 6 (2006 … 2011) | mind a 6 megvan | 1 074 (140–198) | 1 206 / **0** |
| 4 | 1st Division [DK] | 1. Division [NO] | 93 | 1 (2026/27) | megvan (0 meccs) | 0 | 142 / 49 |
| 5 | 3rd Division [DK] | 3. Division [NO] | 89 | 1 (2026/27) | megvan (7 meccs) | 7 | 540 / 451 |
| 6 | Primera Nacional [AR] | LaLiga 2 [ES] | 64 | 1 (2026/27) | megvan | 324 | 547 / 547 (LaLiga 2 2026/27 közös forrás) |
| 7 | Segunda División [UY] | LaLiga 2 [ES] | 27 | 1 (2026/27) | megvan | 102 | ugyanaz a 547 |
| 8 | Primera B [CL] | LaLiga 2 [ES] | 11 | 1 (2026/27) | megvan | 112 | ugyanaz a 547 |
| 9 | Super League [ID] | Super League [UZ] | 3 | 1 (2026/27) | megvan | 110 | 133 / 130 |
| 10 | FA Women's Super League [GB-ENG] | Premier League [GB-ENG] | 2 | 1 (2026/27) | megvan | 148 | 386 / 384 |
| 11 | Premier League International Cup [XX] | Premier League Cup [GB-ENG] | 1 | 1 (2026/27) | megvan (0 meccs) | 0 | 32 / 31 |
| 12 | Serie C [IT] | Serie A [IT] | 1 | 1 (2026/27) | megvan | 1 114 | 384 / 383 |

A „Saját azonos címkéjű szezon” az `(m.competition_id, btrim(upper(s.label)))`
kulcsra illesztett `core.season` sor; a 12 pár közül egy versenyen belül sem
fordul elő két azonos címkéjű szezon.

### 2.3 Saját szezon nélküli esetek (391 sor)

| Meccs-verseny | Season-verseny | Címke | Sorok |
|---|---|---|---:|
| Serie A [BR] | Serie A [IT] | 2006 | 380 |
| Serie A [BR] | Serie A [IT] | 2005 | 11 |

A `Serie A [BR]` saját szezonjai: 2002, 2003, 2004, 2007–2026, 2026/27;
2005 és 2006 NINCS. (A `Serie B [BR]`-nél 2006-tól minden címke megvan.)

### 2.4 Csapat-országok a cross sorokon (a hazai csapat országa szerint)

| Meccs-verseny | Hazai csapat országa (db) |
|---|---|
| 1. Liga Classic [CH] | CH 9 215, LI 295, XX 97 |
| Serie A [BR] / Serie B [BR] | BR 2 004 / BR 1 206 |
| 1st Division [DK] / 3rd Division [DK] | DK 93 / DK 89 |
| Primera Nacional [AR] | AR 64 |
| Segunda División [UY] | UY 27 |
| Primera B [CL] | CL 6, **ES 5** |
| Super League [ID] | ID 2, XX 1 |
| FA Women's Super League | GB 2 |
| Serie C [IT] | IT 1 |
| Premier League International Cup | NULL 1 |

### 2.5 A kis létszámú esetek tartalma (nem CH/BR)

- **1st Division [DK] → 1. Division [NO]** (93): dán csapatok (Hillerød, Esbjerg fB,
  Kolding IF, Hvidovre IF, AaB, Vejle …), 2026-08-01 … 2026-12-06, mind
  `finished`; a cél-szezon (`1st Division` 2026/27) üres (0 meccs).
- **3rd Division [DK] → 3. Division [NO]** (89): dán csapatok, 2026-08-01 …
  2026-11-13, 89 `round_label`-lel; a saját szezonban 7 meccs (2026-11-13 … 14)
  van, átfedés nélkül.
- **Primera Nacional [AR] → LaLiga 2 [ES]** (64): argentin csapatok,
  2026-07-11 … 2026-08-15; saját 2026/27 szezon 324 meccs (2026-08-01 … 12-14).
- **Segunda División [UY] → LaLiga 2 [ES]** (27): uruguayi csapatok,
  2026-05-22 … 2026-10-12, mind `finished`; saját 2026/27 szezon 102 meccs.
  **Erre már külön, kész script létezik** (lásd 4.3).
- **Primera B [CL] → LaLiga 2 [ES]** (11): 2026-03-22 … 2026-06-28, mind
  `finished`; **mind a 12 soros chilei harmadik osztályú anomália 11 LaLiga 2-s
  sora** (General Velásquez, Colchagua, Deportes Rengo, Lota Schwager,
  Provincial Osorno, Santiago Morning + `Linares Deportivo` [ES] entitás; lásd
  `docs/superpowers/plans/2026-12-16-primera-b-cl-harmadosztaly-kivetel.md` 2.4).
  A saját Primera B [CL] 2026/27 szezon 112 meccses, de ezek a sorok NEM oda
  valók (harmadik osztályú csapatok), ezért átkötés helyett a kivétel-terv fedi
  őket.
- **Super League [ID] → Super League [UZ]** (3): indonéz csapatok (Borneo
  Samarinda, Persib Bandung, Bali United, Persita, Isenmulang Kalteng),
  2026-11-22 … 11-26, `round_label` megvan; saját 2026/27 szezon 110 meccs.
- **FA Women's Super League → Premier League [GB-ENG]** (2): női csapatok
  (Brighton & Hove Albion (női), Everton (női), Crystal Palace (női),
  Manchester United (női)), 2026-12-13, `scheduled`; saját 2026/27 szezon
  148 meccs.
- **Premier League International Cup [XX] → Premier League Cup [GB-ENG]** (1):
  Ipswich U21 – FC Porto U21, 2026-11-24, `scheduled`, `editorial_hold` alatt
  (S317_unresolved_result); saját 2026/27 szezon létezik, 0 meccs.
- **Serie C [IT] → Serie A [IT]** (1): Monopoli – Giugliano, 2026-12-07,
  `finished`; saját Serie C 2026/27 szezon 1 114 meccs.

### 2.6 Duplikáció- és standing-kockázat

- Átkötés utáni duplikátum (a cél-saját-szezonban azonos csapatpár ≤ 1 napon
  belül): **0 sor** mind a 12 párra.
- Forrás-szezon `core.standing` sor érintett csapattal: **0** (tehát a
  forrás-szezonok standing sorai nem érintettek).
- Cél-saját-szezon `core.standing` sor: **0** egyik érintett saját szezonban
  sem (a standing sorok a forrás-szezonokban vannak: Serie C 2026/27 4,
  LaLiga 2 2026/27 2, Premier League 2026/27 6, FA WSL forrás 6 — mind más
  csapatoké).
- `season_id` típus/`updated_at`: a `core.match`-en van `updated_at` (a
  rollback írja).

## 3. A minta kategorizálása

| Kategória | Párok | Sorok | Mechanizmus |
|---|---|---:|---|
| **A) Azonos nevű liga, más ország** | Serie A [BR]→[IT] 2 004; Serie B [BR]→[IT] 1 206; 1st Division [DK]→1. Division [NO] 93; 3rd Division [DK]→3. Division [NO] 89; Super League [ID]→[UZ] 3 | 3 395 | a v1-import a nevet egyeztette, az országot nem; a season_id a külföldi névrokon szezonjára mutat |
| **B) Azonos ország, más osztály / más liga** | 1. Liga Classic [CH]→Challenge League [CH] 9 607; Serie C [IT]→Serie A [IT] 1; FA WSL→Premier League 2; PL International Cup→PL Cup 1 | 9 611 | a season_id a felsőbb osztály szezonjára mutat; a saját verseny azonos címkéjű szezonja többnyire üresen létrejött |
| **C) LaLiga 2 [ES] 2026/27 gyűjtőhely** | Primera Nacional [AR] 64; Segunda División [UY] 27; Primera B [CL] 11 | 102 | a v1-import a dél-amerikai meccseket a LaLiga 2 2026/27 szezonjába tette; a verseny már a saját |

Mindhárom kategóriában a közös minta: **a meccs `competition_id`-ja a helyes, a
`season_id` a rossz** (a cross sorok csapat-országai a meccs-verseny országával
egyeznek: BR 3 210, DK 182, ID 2, CH 9 215+LI 295, IT 1, GB 2, AR 64, UY 27;
kivétel a Primera B [CL] 11 sor `Linares Deportivo` [ES] entitása és a PLIC
[XX] 1 sor). A javítás iránya ezért egységesen: **a meccs-verseny saját,
azonos címkéjű szezonjába való átkötés** — kivéve ott, ahol ilyen szezon nincs
(Serie A [BR] 2005/2006), illetve ahol a sorok másik versenybe tartoznak
(Primera B [CL] 11).

## 4. Javítási terv (auditált, idempotens, több batch)

### 4.1 Batch-ek

| Batch | Policy / batch név | Sorok | Tartalom | Fájl |
|---|---|---:|---|---|
| **1A** | `cross-competition-season-refs-2026-12-16` | **12 679** | az összes repointolható sor a 10 párból: CH 9 607; BR Serie A 1 613 (8 címke); BR Serie B 1 206; DK 1st Division 93; DK 3rd Division 89; AR 64; ID 3; WSL 2; PLIC 1; Serie C 1 | `scripts/corrections-2026-12-16-cross-competition-season-refs.sql` + `scripts/rollback-2026-12-16-cross-competition-season-refs.sql` (TERVEZET) |
| **1B** | `segunda-division-uy-season-merge-2026-12-15` | **27** | Segunda División [UY] 2026/27 (már kész script, dry-run: 27 `javítandó`) | `scripts/archive/2026-12/corrections-2026-12-15-segunda-division-uy-season-merge.sql` + rollback (KÉSZ) |
| **2** | `serie-a-br-missing-seasons-2026-12-16` | **391** | Serie A [BR] 2005 (11) + 2006 (380); a saját 2005 és 2006 szezon létrehozása, majd átkötés | `scripts/corrections-2026-12-16-serie-a-br-missing-seasons.sql` + rollback (TERVEZET) |
| **3** | `primera-b-cl-third-division-hold-2026-12-16` | **11** | NEM repoint: a Primera B [CL] 11 sor a chilei harmadik osztályú kivétel-terv alá tartozik | `scripts/archive/2026-12/corrections-2026-12-16-primera-b-cl-third-division-hold.sql` (KÉSZ, dry-run, apply nem futott) |

Összesen: 12 679 + 27 + 391 + 11 = **13 108** sor.

**Döntési pont 1 (kell-e 1B külön):** ha a batch 1A a 27 UY sort is átkötné,
akkor a 1B script 0 `javítandó`-t lát (a cél-szezon már a saját), nem ütköznek;
de a két policy/audit batch keveredne. Ajánlás: **1A kizárja a 27 UY sort**, a
1B külön fut (a saját döntési doksija szerint).

### 4.2 Batch 1A script (terv)

Tranzakció, dry-run alapból (`-v apply=true`), `ON_ERROR_STOP`.

**Cél-megfeleltetés szabálya:** soronként a cél-szezon az a `core.season`,
amelyre `competition_id = m.competition_id` ÉS
`btrim(upper(label)) = btrim(upper(forras_season.label))`.

**Guardok (a script megáll, ha nem teljesülnek):**
1. A cross sorok száma pontosan **13 108**, és a 12 verseny-pár mindegyike a
   2.2 szerinti darabszámmal szerepel (pillanatkép-ellenőrzés; eltérés →
   `RAISE EXCEPTION`, hogy a párhuzamos munkamenet változásai ne csendben
   csússzanak be).
2. A kizáráslista a várt darabszámú: 1B 27 sor (UY), batch 2 391 sor
   (Serie A [BR] 2005/2006), batch 3 11 sor (Primera B [CL] Linares) → a
   repoint-jelöltek száma pontosan **12 679**.
3. Minden jelöltnek pontosan **1** saját azonos címkéjű szezonja van (0 vagy
   ≥2 → `RAISE EXCEPTION`).
4. Átfedés-ellenőrzés: a jelöltek és a cél-saját-szezon meccsei között azonos
   csapatpár ≤ 1 napon belül **0** (ha nem 0 → `RAISE EXCEPTION`, előbb dedupe
   döntés kell).
5. A forrás-szezonban az érintett csapatokhoz tartozó `core.standing` sor 0.
6. A cél-szezon `competition_id`-ja = a meccs `competition_id`-ja
   (a 3. pontból adódik, de külön is ellenőrizve).

**Dry-run (alapértelmezett):** kiírja a pár-enkénti összesítőt (sorok,
cél-szezon, `from_season → to_season`, `old_row` hash/azonosító), a kizárt
sorok darabszámát okkal, a rollback listát (sor-szintű `UPDATE core.match SET
season_id = <from> WHERE id = <id>`), és **nem ír** (`ROLLBACK`).

**Apply (`-v apply=true`) — egy tranzakcióban:**
1. `UPDATE core.match SET season_id = cel.id, updated_at = now()`
   a jelöltekre, `WHERE m.season_id = forras_season_id` (idempotencia: a
   második futás 0 sort talál, mert a jelölt-feltétel `s.competition_id <>
   m.competition_id` már nem igaz).
2. Sor-szintű `ops.audit_event` a jelöltekre:
   - `actor = 'cli'`, `action = 'match_season_correction'`,
     `subject_kind = 'match'`, `subject_id = m.id`;
   - `detail`: `policy`/`batch = 'cross-competition-season-refs-2026-12-16'`,
     `reason` (kategória szerinti magyar mondat: „a meccs versenye X; a
     season_id korábban a Y [CC] azonos címkéjű szezonjára mutatott”),
     `competition_id`, `from_season_id`, `to_season_id`, `from_season_label`,
     `to_season_label`, `from_season_competition_id`, `to_season_competition_id`,
     `match_status`, `old_row` (a `to_jsonb(m)` teljes képe az UPDATE előtt).
3. Utóellenőrzés ugyanabban a tranzakcióban: a pár-enkénti cross-számláló a
   12 679 sorra 0 legyen; a cél-saját-szezonok meccsszámai a várt értékkel
   egyezzenek (lásd 4.4).

Megjegyzés: a 39 `ops.editorial_hold` sor (37 CH, 1 PLIC, 1 AR) és az 53
archív survivor a batch 1A-val együtt is átkötésre kerül; a hold és az archív
bejegyzések nem változnak (nem a season_id-hez kötöttek).

**Visszaállás:** `scripts/rollback-2026-12-16-cross-competition-season-refs.sql`
(minta: a 2026-12-15-i UY rollback): a batch auditjaiból, amelyekhez még nincs
későbbi `match_season_correction_rollback`, visszaírja a `from_season_id`-t,
ahol a meccs most a `to_season_id`-ban van; soronként
`match_season_correction_rollback` auditot ír; dry-run alapból, `-v apply=true`;
idempotens.

### 4.3 Batch 1B (kész, nem futott)

`scripts/archive/2026-12/corrections-2026-12-15-segunda-division-uy-season-merge.sql` — dry-run
2026-12-16: 27 `javítandó`, 0 átfedés ≤2 nap, 27 rollback UPDATE; apply-teszt
tranzakcióban + `ROLLBACK`: 27 update, 27 audit. A `core.standing`-őr teljesül.
Futtatás külön jóváhagyásra.

### 4.4 Várt hatás (apply után, batch 1A + 1B)

| Mutató | Előtte | Utána (1A+1B) |
|---|---:|---:|
| Cross-competition season-hivatkozás | 13 108 | **391** (Serie A [BR] 2005/2006) + **11** (Primera B [CL], batch 3) = **402** |
| `ops.audit_event` (`match_season_correction`, batch 1A) | 0 | **12 679** |
| `ops.audit_event` (`match_season_correction`, batch 1B) | 0 | **27** |
| LaLiga 2 [ES] 2026/27 szezon meccsei | 547 | **456** (445 saját + 11 Primera B [CL]) |
| Primera Nacional [AR] 2026/27 saját szezon | 324 | **388** |
| Segunda División [UY] 2026/27 saját szezon | 102 | **129** |
| Super League [ID] 2026/27 saját szezon | 110 | **113** |
| FA Women's Super League 2026/27 saját szezon | 148 | **150** |
| Serie C [IT] 2026/27 saját szezon | 1 114 | **1 115** |
| 1st Division [DK] 2026/27 saját szezon | 0 | **93** |
| 3rd Division [DK] 2026/27 saját szezon | 7 | **96** |
| Premier League International Cup 2026/27 saját szezon | 0 | **1** |
| 1. Liga Classic [CH] saját szezonok (20) | 545 | **10 152** (545 + 9 607) |
| Serie A [BR] saját szezonok (8 érintett) | 187 | **1 800** (187 + 1 613) |
| Serie B [BR] saját szezonok (6) | 1 074 | **2 280** (1 074 + 1 206) |
| `core.match` összes sor | 1 236 278* | változatlan |
| `core.season` sor | változatlan | változatlan (1A/1B nem hoz létre/töröl) |

\* a párhuzamos munkamenet miatt változhat; a script a saját pillanatképét méri.

### 4.5 Batch 2 (Serie A [BR] 2005/2006 — 391 sor)

A `Serie A [BR]` versenynek nincs `2005` és `2006` címkéjű szezonja. Két
lehetőség:

- **B2-a) Új szezon létrehozása + átkötés (ajánlott):** 2 új `core.season` sor
  (`Serie A [BR]`, címke `2005` és `2006`, a meglévő 2002–2004/2007–2011
  mintájára), utána a 391 sor átkötése ugyanazzal a mechanizmussal és audit
  alakkal (`season_create` + `match_season_correction`, policy/batch
  `serie-a-br-missing-seasons-2026-12-16`). Külön script, külön jóváhagyás,
  mert új entitást hoz létre.
- **B2-b) Hold:** ha nem akarunk új szezont, a 391 sor `ops.editorial_hold`
  alá kerül (`reason = CROSS_COMPETITION_SEASON_NO_OWN_SEASON`), amíg a saját
  szezon létre nem jön.

**Ajánlás: B2-a**, mert a 2005-ös és 2006-os brazil Serie A valódi szezon
(380 + 11 sor, mind `finished`, BR csapatok), és a minta szerint a többi 8 év
is saját szezont kapott.

### 4.6 Batch 3 (Primera B [CL] — 11 sor)

Nem része a repointnak. A 11 sor a
`docs/superpowers/plans/2026-12-16-primera-b-cl-harmadosztaly-kivetel.md`
szerinti hold-terv alá tartozik (a 12 soros chilei harmadik osztályú anomália
LaLiga 2-s szezonban lévő 11 sora). Ha a batch 1A ezeket is átkötné, a sorok a
Primera B [CL] 2026/27 saját szezonjába kerülnének, ami hamis versenykép
lenne — ezért a kizárás kötelező.

## 5. Végrehajtási sorrend (jóváhagyás után)

1. Batch 1B (UY 27) — vagy 1A előtt, vagy utána; a kettő nem zavar egymásba a
   kizárás miatt.
2. Batch 1A (12 679) — dry-run, majd `-v apply=true`, utóellenőrzés.
3. Batch 2 (391) — új szezonok + átkötés, külön jóváhagyás.
4. Batch 3 (11) — a Primera B hold-terv szerint (külön).
5. Ellenőrzés: cross-competition season-hivatkozás a várt maradékra (0 vagy
   csak a szándékosan kizártak); `core.match` össz-szám változatlan;
   idempotencia: mindhárom script másodszori dry-runja 0 `javítandó`.

## 6. Nyitott döntési pontok

1. **UY 27:** külön batch (1B, ajánlott) vagy 1A-ba olvasztva? (Ugyanaz az
   eredmény; a külön batch megőrzi a 2026-12-15-i döntés audit vonalát.)
2. **Serie A [BR] 2005/2006:** új szezon (B2-a, ajánlott) vagy hold (B2-b)?
3. **Serie A [IT] / Serie B [IT] forrás-szezonok:** ezekben a szezonokban
   (címkék 2002–2011) a mérés szerint **csak** a brazil cross sorok vannak
   (forrás-saját maradék = 0). Az átkötés után 16 olasz szezon-sor (10 Serie A +
   6 Serie B) 0 meccses lesz. Törlés/egyesítés nem része ennek a szeletnek —
   külön döntés.
4. **`1. Liga Classic [CH]` 2007/08:** a saját szezonban már van 545 meccs
   (2007-08-04 … 2008-04-05), a crossból 220 (2008-04-05 … 06-01) kerül át;
   az átfedés-vizsgálat 0 ≤1 napos párt talált, de az idényhatár
   (2007/08 vs 2007-08) miatt érdemes szemlézni a 2008 tavaszi sorokat.
5. **`round_label`:** a CH, BR, AR, UY, CL, WSL, PLIC, Serie C cross sorok
   `round_label` nélküliek; az átkötés nem pótolja (külön adatkérdés).

## 7. Nem ellenőrzött

- Az apply tényleges futása (a feladat írás nélküli felmérés + terv volt).
- A batch 1A script és a rollback script még nincs megírva (terv szint).
- A `core.standing` és a felületi szezon-számolás pontos viselkedése az
  átkötés után (a standing sorok a forrás-szezonokban maradnak; a target
  saját szezonokban 0 standing sor van).
- A párhuzamos munkamenet esetleges további változásai a 12 679 sor körében
  (a script pillanatkép-guardja ezt kezeli).
