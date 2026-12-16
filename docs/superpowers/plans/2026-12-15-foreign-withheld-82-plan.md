# A FOREIGN-blokkolt withheld meccsek rendezési terve (2026-12-15)

**Státusz: RÉSZBEN VÉGREHAJTVA (2026-12-16)** — B csoport 20 csapat országa javítva, A csoport cross-border szabály kész (kód + teszt); C csoport (4 meccs) nyitva.
A cél: a `FOREIGN_TEAMS_DOMESTIC_COMPETITION` blokkolóval `withheld` meccsek
hibaosztály szerinti csoportosítása és annak megmutatása, melyik csoportot mi
oldja fel.

Mérő script (read-only, `ROLLBACK`):
`scripts/archive/2026-12/check-2026-12-15-foreign-withheld-plan.sql`.

## 1. Kiinduló állapot és eltérés a 84-től

Mérés a dev DB-n 2026-12-15-én:

| Mutató | Érték |
|---|---|
| `withheld` meccs összesen | 2 749 |
| ebből `FOREIGN_TEAMS_DOMESTIC_COMPETITION` blokkolóval | **82** |
| ebből ismeretlen országú csapat (`XX`/`UNK`/`ZZ`/`INT`/`EUR`) | **0** |
| ebből egynél több blokkolóval | 0 |

Két eltérés a kérés szövegétől:

1. **Nem 84, hanem 82.** A 84 a 2026-12-13-i állapot volt (a C-lista
   ellenőrzésének várt értéke); azóta 2 meccs kikerült a blokkból (más
   szeletek javításai miatt). A 2026-12-13-i `verify` script 7. pontja ezért
   is bukott 84 vs 82 arányban.
2. **Nem „ország nélküli” csapatok.** A 82 meccs egyikén sincs ismeretlen
   országú (`XX`) csapat. A csapatoknak ismert országkódjuk van (LI, CA, GB,
   JP, MY, …), de az **eltér a verseny országától**. A hiba háromféle lehet:
   szándékos határon átnyúló részvétel, rossz csapat-országkód, vagy rossz
   csapat-hivatkozás.

## 2. Hibaosztályok és mi oldja fel őket

| Csoport | Meccs | Érintett | Mi a hiba | Mi oldja fel |
|---|---:|---|---|---|
| **A — szándékos határon átnyúló** | 26 | 3 verseny | Valódi cross-border liga: a csapatok hazaiak a ligában | **Szabály-módosítás** (cross-border allowlist) — adatírás nem kell |
| **B — rossz csapat-országkód** | 54 | 16 entitás | A csapat `core.team.country_id`-ja rossz | **`team_country_correction`** a 16 entitásra (audit + reverify) |
| **C — rossz csapat-hivatkozás** | 2 | 2 meccs | A meccs más klubot tartalmaz (nem ország-hiba) | **Külön forrás-ellenőrzés + csapat-link döntés**; nem országjavítás |
| Összesen | **82** | | | |

### 2.1. A csoport — szándékos cross-border (26 meccs)

| Verseny | Verseny országa | Csapatok | Meccs |
|---|---|---|---:|
| 1. Liga Classic | CH | Balzers (LI) ↔ Eschen / Mauren (LI) | 16 |
| Premier League | SG | Harimau Muda / Harimau Muda B (MY) ↔ Albirex Niigata S (JP) | 9 |
| USL Championship | US | Vancouver Whitecaps II (CA) ↔ Toronto II (CA) | 1 |

A jelenlegi szabály (`rust/crates/verification/src/rules/mod.rs`,
`ForeignTeamsDomesticCompetitionRule`) csak akkor engedi el a blokkolást, ha a
verseny neve alapján ismert a cross-border tagország-lista
(`cross_border_member_countries`: jelenleg csak MLS / MLS Next Pro → US, CA).
A fenti 3 liga nincs a listában, ezért blokkol.

**Feloldás:** a cross-border tagországok körének bővítése (kód + teszt,
külön szelet):
- 1. Liga Classic [CH]: tagországok CH, LI (liechtensteini klubok a svájci
  ligarendszerben);
- USL Championship [US]: US, CA (kanadai klubok az amerikai ligában);
- Premier League [SG]: SG, JP, MY (Albirex Niigata S, Harimau Muda).

Figyelem: a verseny neve „Premier League” önmagában nem elég (összekeverhető
az angol Premier League-gel); a feloldást a verseny országával (SG) együtt
kell kezelni, vagy verseny-azonosító szerinti listával.

### 2.2. B csoport — rossz csapat-országkód (54 meccs / 16 entitás)

A 2026-12-14-i cross-border audit B1/B3 listája szerint; mind a 16 entitás
mostani `core.team.country_id`-ja egyezik az audit `old_cc` értékével
(ellenőrzés: 0 eltérés).

**B1 — amerikai klubok (7 entitás, mind US):**

| Entitás | Most | Helyes | FOREIGN-blokkolt meccs | Összes meccs |
|---|---|---:|---:|---:|
| Penn | GB | US | 10 | 245 |
| Rio Grande Valley | FI | US | 10 | 253 |
| Reno 1868 | JM | US | 8 | 126 |
| San Francisco Deltas | PA | US | 6 | 37 |
| Birmingham Legion | EE | US | 1 | 251 |
| Capo | IT | US | 1 | 26 |
| Savannah Clovers | JM | US | 1 | 26 |

**B3 — egyedi esetek (9 entitás):**

| Entitás | Most | Helyes | FOREIGN-blokkolt meccs | Összes meccs |
|---|---:|---:|---:|---:|
| Panthers | AU | VG | 8 | 28 |
| Old Madrid | ES | VG | 8 | 28 |
| Islanders | GU | VG | 8 | 28 |
| FAS | TR | SV | 6 | 34 |
| Municipal Limeño | GT | SV | 6 | 31 |
| Hard Rock | AT | GD | 5 | 36 |
| SAB Spartans | GB-SCT | GD | 5 | 36 |
| Al Wahda Aden | AE | YE | 2 | 26 |
| Al Wahda San'a | AE | YE | 2 | 26 |

A B csoport 54 meccse versenyenként: USL Championship 22, BVIFA National
League 12, El Salvador Primera Division Apertura 6, NASL 6, Premier Division
(GD) 5, Yemeni League 2, NISA 1. A meccsek 54 különböző napon vannak
(2014-09-05 … 2026-06-21); ezeken a napokon összesen 15 927 meccs van (a
reverify nap-szintű lenne). A 16 entitás összes meccse 1 204 (762
`provisional_publish`, 385 `verified_publish`, 57 `withheld` — ebből 54 a
FOREIGN, 3 más ok).

**Feloldás:** 16 soros `team_country_correction` (`core.team.country_id`,
`old_row` audit, policy), majd gate-újraszámítás (`footballctl reverify` a
54 napra). A B fix önmagában **54 meccset old fel**; utána 28 FOREIGN-blokkolt
marad (26 A + 2 C).

### 2.3. C csoport — rossz csapat-hivatkozás (2 meccs)

| Meccs | Nap | Verseny | Mostani oldalak | Miért gyanús |
|---|---|---|---|---|
| `01a26442-786e-7249-85a9-5fa7b0ddde15` | 2026-07-19 | Liga AUF [UY] | Cerro Porteño (PY) – Santander (ES) | ugyanaznapi Liga AUF-fordulóban minden más csapat uruguayi; valószínűleg CA Cerro – Racing Montevideo hibás link |
| `01a24b68-2c3a-77d0-9077-88b9eaa98be9` | 2026-07-24 | Primera B [CO] | Tigres UANL (MX) – Leones Negros (MX) | ugyanaznapi Primera B-meccsek mind kolumbiai csapatok; valószínűleg Tigres FC – Leones FC hibás link |

Mindkét meccsnek **0 `fact.match_link` sora** van. Ez nem országjavítás:
a csapatok országa valójában helyes (Cerro Porteño PY, Tigres UANL MX stb.),
a meccs rossz klubentitást tartalmaz. **Feloldás:** forrás-ellenőrzés
(valódi csapatnevek a forrásban), majd csapat-link csere/újra-linkelés külön
auditált szeletben; addig a 2 meccs withheld marad.

## 3. Feloldás-szimuláció (mért, adatírás nélkül)

| Állapot | FOREIGN-blokkolt meccs |
|---|---:|
| Most | 82 |
| B csoport országjavítása után (16 entitás) | 28 (= 26 A + 2 C) |
| B fix + A cross-border allowlist (3 verseny) után | 2 (= C) |
| C csapat-link rendezése után (külön szelet) | 0 |

## 4. Dry-run lépések (adatírás nélkül)

```bash
cd /Users/susleczandras/Documents/Code/football-app-v2
set -a && . ./.env && set +a

# Hibaosztályozás + feloldás-szimuláció (read-only, ROLLBACK)
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -f scripts/archive/2026-12/check-2026-12-15-foreign-withheld-plan.sql
```

A script minden szakasza csak SELECT + temp táblák; a végén `ROLLBACK`.
Nem ír adatbázist.

## 5. A dry-run mért eredménye (2026-12-15, exit 0)

- 1. szakasz: FOREIGN-blokkolt withheld 82; ismeretlen országú csapat 0;
  több blokkolóval 0; withheld összesen 2 749.
- 2. szakasz: B 54 meccs / 54 nap; A 26 meccs / 26 nap; C 2 meccs / 2 nap.
- 3. szakasz: most 82; B fix 54; B fix után marad 28 (A 26 + C 2);
  allowlist után marad 2.
- 4. szakasz: 16 entitás soronként (old_cc → new_cc, 54 FOREIGN meccs);
  4b: 7 verseny bontása; 4c: `old_cc`-eltérés 0.
- 5. szakasz: A 3 verseny (CH 16, SG 9, US 1); 5b: szükséges tagországok
  (LI; JP,MY; CA).
- 6. szakasz: C 2 meccs, mindkettőnél 0 forráslink.
- 7. szakasz: B napok 54, napi meccsterhelés 15 927; a 16 entitás 57
  withheld meccse (54 FOREIGN + 3 más); 7b gate: 762 provisional,
  385 verified, 57 withheld.

## 6. Javasolt sorrend / következő szeletek

1. **B csoport (54 meccs):** `team_country_correction` script a 16 entitásra
   (dry-run alapból, `old_row` audit, rollback), majd `reverify` a 54 napra,
   záró ellenőrzés (FOREIGN 82 → 28). Ehhez külön jóváhagyás kell.
2. **A csoport (26 meccs):** szabály-módosítás a cross-border tagországokra
   (CH+LI, US+CA, SG+JP+MY), tesztekkel; adatírás nem kell. Utána gate
   újraszámítás a 26 napra (vagy a szabály-verzió miatti reverify).
3. **C csoport (2 meccs):** forrás-ellenőrzés + csapat-link csere külön
   szeletben; addig marad withheld.

## 7. Kockázatok és megjegyzések

- **A „84” és az „ország nélküli” kiindulás pontatlan:** a mai mért szám 82,
  és a csapatok országa ismert, csak a verseny országától eltér.
- **B fix mellékhatása:** a 16 entitás összesen 1 204 meccsén újraszámolható a
  gate (54 nap, 15 927 napi meccs); a reverify nap-szintű, más versenyek
  gate-sorait is újraírja.
- **A allowlist név-alapú:** a „Premier League” [SG] neve ütközik az angol
  Premier League-gel; a bővítést verseny-országgal vagy azonosítóval kell
  kötni, különben rossz meccseket engedne el.
- **C nem ország-hiba:** automatikus országjavítás tilos és félrevezető;
  forrás-bizonyíték kell a helyes csapatnevekre.
- **Nem migráció:** mindhárom csoport tudatos, auditált szelet; a B
  országjavítás visszaállítása az audit `old_row`-jából lehetséges, utána
  reverify kell.

## 8. Következő döntési pont

1. Jóváhagyod-e a B csoport (16 entitás / 54 meccs) országjavító scriptjének
   elkészítését és dry-runját (majd külön apply + reverify)?
2. Jóváhagyod-e az A csoport szabály-módosítását (cross-border allowlist
   CH+LI, US+CA, SG+JP+MY) külön kód-szeletként?
3. A C csoport 2 meccsénél indítsam-e a forrás-ellenőrzést a helyes csapatok
   azonosítására?
