# C-lista: a 6 tartott csapat ország- és verseny-döntése (2026-12-12)

**Státusz: TERV + dry-run. Adatváltozás nem történt.**

Kiindulás: `docs/superpowers/plans/2026-12-11-team-country-code-fix.md` 4.3.1
(a 6 tartott sor webes döntése). Ez a dokumentum a **futtatható** változat a
2026-12-12-i méréssel: pontos meccsszámok, lépések, audit, visszaállítás.

A 6 tartott sor valójában **7 entitás** (az Al Ansar két külön klub), és ezek
blokkolják a `FOREIGN_TEAMS_DOMESTIC_COMPETITION` gate-et **39 meccsen /
40 oldalon**.

## 1. Döntés (bizonyíték a `core.match → core.competition.country_id` láncból)

| # | Entitás | Most | Döntés | Bizonyíték (mért) |
|---|---|---|---|---|
| 1 | Al Ansar `01a1fdc9-30f8` | LB | **ország → SA** | 317 / 320 meccs SA-versenyben: First Division League 244, Saudi League 68, King's Cup 3, Division 2 2. A 3 AFC Challenge League meccs semleges (XX). Ez a szaúdi Al-Ansar (Medina). |
| 2 | Al Ansar `01a259cc-98a2` | SA | **ország → LB** | 168 / 168 meccs a libanoni Premier League-ben. Ez az Al Ansar (Beirut). |
| 3 | Al Najma `01a1fc04-fc3b` | SA | **ország → BH** + 14 SA meccs át a SA-entitásra | 22 meccs a bahreini Premier League 2025/26-ban, bahreini ellenfelekkel (Al-Riffa, A'Ali, Sitra, Al Ahli, Al-Hidd, Al Shabab, Budaiya, Malkiya, Muharraq, Bahrain SC, Al Khaldiya). A 14 SA meccs 2026/27 SA. |
| 4 | Al-Najma `01a22601-ab38` | BH | **ország → SA** + 3 BH meccs át a BH-entitásra | 171 / 174 meccs SA-versenyben (First Division League 128, Saudi League 32, Saudi First Division 7, King's Cup 4). A 3 BH meccs 2026/27 bahreini. |
| 5 | Al Shorta `01a1f823-93a4` | IQ | **ország marad IQ**; a 34 SD meccs → **új SD entitás** `Al-Shorta Al-Qadarif` | 34 meccs a Sudani Premier League-ben, 18 sudani ellenféllel. Az iraki Al-Shorta meccsei (Iraq Stars League 17, AFC 20) helyesek. |
| 6 | Police United `01a24b7b-7449` | TH | **ország marad TH**; 12 MR → **új MR entitás** `ASC Police`; 6 UG → **új UG entitás** `Police FC (Uganda)` | 164+30 TH meccs helyes; 12 MR meccs 6 mauritániai ellenféllel; 6 UG meccs 6 ugandai ellenféllel. A meglévő `Police FC` entitás **KE** országú, 0 meccsel → más klub, nem használható. |
| 7 | Villa Dalmine `01a1fa06-1849` | AR | **ország marad AR**; a 9 UG meccs → **SC Villa** `01a25578-ece2` | 330 AR meccs helyes; 9 UG meccs az ugandai Premier League-ben. Az SC Villa [UG] entitás már létezik, 186 UG meccsel. |

Összeg: **4 ország-UPDATE**, **3 új entitás**, **77 meccs-átírás**
(14+3+34+12+6+9 = 78, ebből 1 duplikátum-gyanús kimarad).

## 2. HOLD — ehhez külön döntés kell (a script nem nyúl hozzá)

| Elem | Miért |
|---|---|
| Al Najma: 1 darab 2026/27 SA meccs | A cél-entitásnak ugyanazon a napon, ugyanazzal az ellenféllel már van meccse → duplikátum-gyanú, nem átírás. A script kihagyja és listázza. |
| Al Shorta `01a1f398` [SY], 1 meccs (2026-11-19, Al Shorta – Tishreen) | Valószínűleg az Al-Shorta (Damascus), harmadik klub. Forrás-ellenőrzés kell. |
| Police United, 2 CAF Champions League meccs (2025-10-17, 10-24, Al Hilal Omdurman ellen) | Nem derül ki, melyik Police klubé. Forrás-ellenőrzés kell. |
| Al Ansar 3 AFC Challenge League meccs (XX verseny) | Semleges verseny, a gate-et nem blokkolja; a klub-besorolás külön kérdés. |

## 3. Script

`scripts/corrections-2026-12-12-c-list-team-fix.sql`

Alapból **dry-run** (csak SELECT, a végén `ROLLBACK`). Íráshoz:
`-v apply=true`. Egyetlen tranzakció, lépések:

1. **Új entitások** (3): `core.entity` (`kind='team'`, fix UUID) + `core.team`
   (ország, név) + `identity.alias` (`reviewed`, `manual_review`). Csak akkor,
   ha az adott entitás még nem létezik → idempotens. Audit: `team_create`.
2. **Meccs-átírások** (6 csoport): `UPDATE core.match` a verseny országa
   szerint, kihagyva a duplikátum-gyanús sorokat. Audit: `match_team_relink`,
   `detail.old_row`-ral (teljes előtte-állapot).
3. **Ország-javítás** (4 sor): `UPDATE core.team SET country_id` a régi kód
   feltételével → idempotens. Audit: `team_country_correction`,
   `detail.old_row`-ral.
4. **Utóellenőrzés**: entitásonként ország + verseny-ország eltérések,
   audit-számok.

A sorrend nem véletlen: előbb a meccsek, aztán az ország, így az
utóellenőrzés már a végleges állapotot méri.

## 4. Ellenőrzés apply után (elvárt)

| Mutató | Elvárt |
|---|---|
| Új entitás (`core.entity` + `core.team` + alias) | 3 / 3 / 3 |
| Audit `team_create` | 3 |
| Audit `match_team_relink` | 77 |
| Kihagyott duplikátum-gyanú | 1 (listázva) |
| Audit `team_country_correction` | 4 |
| Entitás, ahol az ország ≠ a meccsei verseny-országa | **1** (a kihagyott Al Najma duplikátum-gyanú; HOLD) |
| `withheld` meccs a C-lista entitásaival | 39 → **0** (a 2 CAF és az 1 SY meccs nem blokkoló, mert semleges verseny) |

## 4b. Dry-run eredmény (2026-12-12, csak SELECT + ROLLBACK)

| Lépés | Eredmény |
|---|---|
| Új entitás (`core.entity` + `core.team` + alias) | 3 / 3 / 3 |
| Meccs-átírás | **77** |
| Kihagyott duplikátum-gyanú | 1 (`Al Najma – Al Jabalain`, 2026-09-01, `01a21285-abc3`) |
| Ország-javítás | 4 |
| Audit (dry-run után) | 0 — a tranzakció ROLLBACK |
| Maradó eltérés | 1 (a kihagyott sor) |

Egy meccsnek két érintett oldala is lehet (`Police United – Villa Dalmine`,
UG): a script meccsenként egy UPDATE-et futtat, oldalanként a saját
cél-entitással, ezért ez a meccs egyszerre kerül a `Police FC (Uganda)` és az
`SC Villa` entitásra.

## 5. Visszaállítás

`scripts/corrections-2026-12-12-c-list-team-fix-rollback.sql` (egy tranzakció):

1. meccsek vissza az `old_row`-ból (`match_team_relink`);
2. országok vissza az `old_row`-ból (`team_country_correction`);
3. a 3 új entitás törlése — **csak** ha nincs rájuk meccs, alias és ref;
4. záró audit sorok (`*_rollback`).

## 6. Kockázatok és nyitott pontok

- Az Al Najma két entitása **időben kevert** (a bahreini és a szaúdi klub
  meccsei is szétosztva). A döntés a verseny országát követi, nem a nevet.
  Ha a 2026/27 SA meccsek egy része duplikátum, az a HOLD soron derül ki.
- Az új SD/MR/UG entitások neve forrás-alapú; hivatalos klubnév (pl.
  „Al-Shorta Al-Qadarif”, „ASC Police Nouakchott”, „Police FC Uganda”) webes
  ellenőrzése a 4.3.1-ben megtörtént, de a `canonical_name` ettől eltérhet.
- Az Al Ansar AFC-meccsek és a Police CAF-meccsek klub-besorolása nyitott.

## 7. Nem ellenőrzött

- Az `--apply` nem futott; a 77 átírás és a 3 létrehozás valós hatása ismeretlen.
- A gate újramérése apply után kötelező; a 39 → 0 csak a HOLD elemek
  változatlansága mellett várható.

## 8. Megvalósítás (2026-12-13) — módosított döntés

**Státusz: APPLY megtörtént, ellenőrizve.** A 2026-12-12-i terv helyett a
2026-12-13-i döntés érvényes: a 12 MR és 6 UG meccs **nem** új entitásra megy,
hanem a már létező `Police` [MR] és `Police` [UG] entitásra. Új entitás csak az
`Al-Shorta Al-Qadarif` (SD). Országot ez a szelet nem írt.

**Miért:** a „3 hiányzó entitás” közül 2 valójában létezik más néven:
`Police` [MR] `01a264a3-11f0` (10 meccs, 2017, v1-import `v1t-6147`) és
`Police` [UG] `01a1f823-921d` (130 meccs, 2015–2026, soccerway `O6V1NhPB`).
Új entitás létrehozása kettévágta volna a két klubot.

Script: `scripts/corrections-2026-12-13-c-list-relink.sql`
(dry-run alapból, `-v apply=true` ír), rollback:
`scripts/corrections-2026-12-13-c-list-relink-rollback.sql`.

Futtatott eredmény (2026-12-13):

| Mutató | Érték |
|---|---|
| Átírt meccs | **83** (22 BH, 9 UG, 34 SD, 12 MR, 6 UG) |
| Kihagyott duplikátum-gyanú | 0 |
| Új entitás + alias | 1 + 1 (`Al-Shorta Al-Qadarif`, SD) |
| Audit | `match_team_relink` 83, `team_create` 1 |
| Duplikált meccs az átírtakra | **0** |
| Második futás | 0 INSERT, 0 UPDATE (idempotens) |
| Rollback dry-run | 82 meccs visszaállítható, entitás törölhető |

Végállapot entitásonként: Al Najma [SA] 14 SA; Al-Najma [BH] 171 SA + 25 BH;
Al Shorta [IQ] 17 IQ + 20 AFC; Al-Shorta Al-Qadarif [SD] 34 SD;
Police [UG] 136 UG; Police [MR] 22 MR; Police United [TH] 194 TH + 2 CAF;
SC Villa [UG] 195 UG; Villa Dalmine [AR] 330 AR.

**Nyitott:** az `Al-Najma` [BH] entitás továbbra is kevert (171 SA + 25 BH).
Az országa BH, de a meccseinek nagy része SA-versenyben van. Ez külön döntés
(ország-csere vagy a 171 SA meccs átírása az Al Najma [SA] entitásra), és
a régi `corrections-2026-12-12-c-list-team-fix.sql` ezért **elavult**.
