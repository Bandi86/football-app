# USL Championship: a 23 FOREIGN-blokkolt meccs (2026-12-15)

**Státusz: VÉGREHAJTVA (2026-12-16)** — a 4 amerikai klub országa US lett; a FOREIGN blokk a javítás idejére már 0-ra csökkent, a maradó CA–CA meccs a cross-border szabály része.

A maradék FOREIGN-blokkolt (`FOREIGN_TEAMS_DOMESTIC_COMPETITION`, `withheld`)
meccsek legnagyobb csoportja: **USL Championship, 23 meccs**. Mérő script
(read-only, `ROLLBACK`):
`scripts/archive/2026-12/check-2026-12-15-usl-championship-foreign.sql`.

## 1. Kiinduló állapot (mérés: 2026-12-15)

| Mutató | Érték |
|---|---:|
| FOREIGN-blokkolt `withheld` meccs összesen | **88** |
| ebből USL Championship | **23** |
| USL Championship: 4 rossz országú amerikai klub meccse | 22 |
| USL Championship: valódi cross-border (kanadai–kanadai) | 1 |

Megjegyzés a számhoz: a kérés „83”-at mond, a 2026-12-15-i mérés 88-at ad
(86-ot és 88-at is mértünk ugyanazon a napon, percen belül: a daemon
folyamatosan tölt be új adatot, ezért az összes FOREIGN-szám mozog). A
**USL Championship csoport stabil: 23 meccs**, és pontosan ez a kérés tárgya.

## 2. A 23 meccs hibaosztálya

A 23 meccs mind a USL Championship [US] versenyben van (verseny-hozzárendelés
helyes, 5 790 meccs a versenyben). A meccsek 6 csapatot tartalmaznak:

| Csapat | Team id | Mostani ország | Helyes | Meccs a 23-ban | Összes meccs (mind US verseny) | Döntés |
|---|---|---|---:|---:|---:|---|
| Penn | `01a2509f-1e19-72bf-8aaf-f4a0cbc02335` | GB | **US** | 10 | 245 | országjavítás |
| Rio Grande Valley | `01a2509f-1a76-7010-a8aa-114a0268e3fd` | FI | **US** | 10 | 253 | országjavítás |
| Reno 1868 | `01a2509f-3b7d-7139-bc19-d9e1e4d2f966` | JM | **US** | 8 | 126 | országjavítás |
| Birmingham Legion | `01a2509f-44bd-72ae-a034-197886d62c6c` | EE | **US** | 1 | 251 | országjavítás |
| Vancouver Whitecaps II | `01a25054-ed9c-72f5-b9cf-5bc5c7346057` | CA | CA (helyes) | 6 | 210 | cross-border, nem adatírás |
| Toronto II | `01a25054-ee5d-711d-b417-fcdfdf6df1e2` | CA | CA (helyes) | 11 | 299 | cross-border, nem adatírás |

A 23-ból **22 meccset** a 4 amerikai klub országa okoz (legalább az egyik
oldalon GB/FI/JM/EE szerepel, a másik CA vagy egy másik rossz országú amerikai
klub). A maradék **1 meccs** valódi cross-border:
`2015-04-19 Vancouver Whitecaps II – Toronto II` (`01a250d6-d30c-72eb-9f97-8099104369d3`),
mindkét csapat CA, a liga US. Ez nem ország-hiba: a liga cross-border
allowlistje (US + CA) hiányzik a szabályból (külön kód-szelet).

### 2.1. Forrásbizonyíték a 4 amerikai klubra

Mind a négy klub amerikai; a mostani GB/FI/JM/EE országkód hibás:

| Klub | Város | Forrás |
|---|---|---|
| Penn FC (korábban Harrisburg City Islanders) | Harrisburg, Pennsylvania, US | USL Championship csapatoldal: „Location: Harrisburg, Pennsylvania”; Wikipedia: „American professional soccer team based in Harrisburg, Pennsylvania” |
| Rio Grande Valley FC | Edinburg, Texas, US | Wikipedia: „American professional soccer team based in Edinburg, Texas”; rgvfc.com: „American professional soccer team” |
| Reno 1868 FC | Reno, Nevada, US | Wikipedia: „American professional soccer team based in Reno, Nevada”; USL Championship: Greater Nevada Field, Reno, Nevada |
| Birmingham Legion FC | Birmingham, Alabama, US | Wikipedia: „American professional soccer club based in Birmingham, Alabama”; USL Championship: Protective Stadium, Birmingham, Alabama |

URL-ek:
- https://www.uslchampionship.com/penn-fc , https://en.wikipedia.org/wiki/Harrisburg_City_Islanders
- https://en.wikipedia.org/wiki/Rio_Grande_Valley_FC , https://www.rgvfc.com/aboutusl
- https://en.wikipedia.org/wiki/Reno_1868_FC , https://www.uslchampionship.com/reno-1868-fc
- https://en.wikipedia.org/wiki/Birmingham_Legion_FC , https://www.uslchampionship.com/birmingham-legion-fc

A kanadai klubok ellenőrzése: https://en.wikipedia.org/wiki/USL_Championship
(a liga országa US, a listában Toronto FC II és Vancouver Whitecaps FC 2 kanadai
klubként), https://www.uslchampionship.com/toronto-fc-ii (Toronto, Ontario),
https://en.wikipedia.org/wiki/Whitecaps_FC_2 (Vancouver, British Columbia).

### 2.2. Belső bizonyíték

- A 4 klub **összes** meccse US versenyben van: 245 / 253 / 126 / 251 = 875
  meccs, mind `comp_cc = US` (0 nem-US verseny).
- A forrás-ref (v1-import `v1t-24643`, `v1t-24551`, `v1t-26136`, `v1t-26758`,
  `manual_review`, aktív) review-kontextusa a hibás országkódot (GB/FI/JM/EE)
  ismétli, ezért az nem független bizonyíték; a döntés alapja a klubok valós
  hovatartozása (2.1) és a meccseik verseny-országa (2.2).
- Nincs olyan meccsük, amelyet a javítás rontana: ha az ország US lesz, a
  FOREIGN szabály nem tüzelhet (a szabály csak akkor tüzel, ha *egyik* csapat
  sem a verseny országáé; US versenyben az US csapat hazai).

## 3. Javaslat

1. **Csapat-ország javítás (4 sor):** `core.team.country_id` → US a 4 klubra,
   audit `action='team_country_correction'`, `policy='usl-championship-country-2026-12-15'`,
   `detail.old_row` (teljes csapat-sor), `detail.reverify_match_ids`.
2. **Kötelező utólépés:** a gate sorok a régi országokkal számolt FOREIGN
   blokkolót tartják, ezért a javítás után a 22 érintett meccs napjára (UTC nap;
   2015-06-06 … 2023-09-18, 22 nap) `footballctl reverify --from D --to D` kell.
3. **Nem része ennek a szeletnek:** a maradó 1 USL-meccs (CA–CA) cross-border
   allowlist (US + CA) — szabály-módosítás, külön kód-szelet; addig withheld
   marad. Verseny-hozzárendelést nem kell javítani.

Hatás (mért szimuláció): FOREIGN 88 → **66**; USL Championship 23 → **1**
(a CA–CA meccs). A 4 klub 22 érintett meccse mind USL Championship.

## 4. Scriptek

| Fájl | Szerep |
|---|---|
| `scripts/archive/2026-12/check-2026-12-15-usl-championship-foreign.sql` | read-only mérés + szimuláció (`ROLLBACK`) |
| `scripts/archive/2026-12/corrections-2026-12-15-usl-championship-country-fix.sql` | a 4 sor javítása; dry-run alapból, `-v apply=true` ír; őrök; `old_row` audit; idempotens |
| `scripts/archive/2026-12/corrections-2026-12-15-usl-championship-country-fix-rollback.sql` | visszaállítás az audit `old_row`-jából; dry-run alap; idempotens |
| `scripts/archive/2026-12/run-2026-12-15-usl-championship-country-fix.sh` | wrapper: dry-run / `--apply` (apply + auto reverify a 22 napra + ellenőrzés) / `--reverify` |

Futtatás:

```bash
cd /Users/susleczandras/Documents/Code/football-app-v2
set -a && . ./.env && set +a
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -f scripts/archive/2026-12/check-2026-12-15-usl-championship-foreign.sql
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -f scripts/archive/2026-12/corrections-2026-12-15-usl-championship-country-fix.sql
# apply (külön jóváhagyás): scripts/archive/2026-12/run-2026-12-15-usl-championship-country-fix.sh --apply
```

## 5. Dry-run eredménye (2026-12-15, adatírás nélkül)

| Ellenőrzés | Eredmény |
|---|---|
| `check` script exit | 0 (ROLLBACK) |
| FOREIGN-blokkolt `withheld` (összesen) | 88 |
| USL Championship FOREIGN-blokkolt | 23 |
| 22 meccs 4 amerikai klubbal / 1 meccs CA–CA | 22 / 1 |
| A 4 klub meccsei US versenyben | 245 / 253 / 126 / 251, mind US |
| Szimuláció: feloldott / maradó (összes) | 22 / 66 |
| Szimuláció: USL feloldott / maradó | 22 / 1 |
| Érintett meccs / UTC reverify nap | 22 / 22 |
| `corrections` dry-run exit | 0 (ROLLBACK); javítandó 4, UPDATE 4, audit 4 a tranzakcióban |
| `rollback` dry-run exit | 0 (ROLLBACK); visszaállítandó 0 (még nincs apply) |
| Adat az dry-run után | változatlan: a 4 csapat országa GB/FI/JM/EE; 0 audit a policy-ra |

## 6. Kockázatok és megjegyzések

- A reverify nap-szintű: a 22 napon más meccsek gate-sora is újraszámolódik
  (a `footballctl reverify` a nap összes meccsét méri).
- A forrás-ref review-kontextusa a régi országkódot tartalmazza; nem írjuk
  (nem ennek a szeletnek a hatóköre), de a későbbi auditban eltérhet.
- Az összes FOREIGN-szám a háttér-ingest miatt mozog (86 → 88 egy napon); a
  csoportalapú döntés (USL 23 = 22 + 1) ettől független.
- A `--apply` és a reverify nem futott; a javítás valós hatása ismeretlen.
- Visszaállítás: a rollback script `old_row`-ból ír vissza, majd ugyanaz a
  22 napos reverify kell.

## 7. Következő döntési pont

1. Jóváhagyod-e az `--apply`-t (4 csapat országa → US + automatikus reverify a
   22 napra), avagy előbb a cross-border allowlist szeletet (US+CA) szeretnéd?
2. A maradó 1 USL-meccs (Vancouver Whitecaps II – Toronto II) a cross-border
   allowlisttel oldódik fel; kéred-e külön szeletként (kód + teszt)?
