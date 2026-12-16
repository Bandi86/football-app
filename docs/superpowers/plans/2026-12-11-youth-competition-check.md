# Youth-ra állított csapatok: verseny-korosztály ellenőrzés (2026-12-11)

**Státusz: ELLENŐRZÉS, adat nem változott.**

## 1. Hatókör

A `team-marker-fix-2026-12-10` batch 246 entitást javított; ebből **234**
csapat `age_group` értéke lett `senior` → `youth` (a többi 12 csak `branch`
vagy `gender` mezőt kapott). Mind a 234 él, és mind a 234 youth.

| Mutató | Érték |
|---|---|
| Érintett csapat | 234 |
| Van meccse | 224 |
| Nincs meccse | 10 |

## 2. Módszer

- Csapat markere: a névből (`U17`, `U19`, …).
- Verseny markere: a verseny nevéből (`U19`, `Youth`, `Primavera`, …).
- Ha a verseny nevében nincs marker, a verseny **résztvevői** döntenek: a
  youth csapatok aránya a versenyben. 50 % felett youth-többség (tartalék- vagy
  ifjúsági liga), alatta senior-többség.
- Nem használtam hasonlóságot vagy becslést; minden szám a `core.match` és
  `core.competition` sorain alapul.

## 3. Eredmény (meccs szint)

| Eset | Meccs | Csapat |
|---|---|---|
| A verseny markere egyezik a csapatéval | 999 | 67 |
| A verseny nevében youth szó van, marker nincs | 1 791 | 88 |
| Nincs marker, de a verseny youth-többségű | 102 pár | 81 |
| Nincs marker, senior-többségű verseny | 45 pár | 27 |
| Más korosztály | 2 | 2 |

## 4. Eltérések

### 4.1. Senior-többségű verseny (45 pár, 27 csapat)

Ebből **3 pár ellenőrizendő**, **42 pár tartalékcsapat-verseny**
(EFL Trophy, Serie C, Challenger Pro League, Oberliga, Campionato Sammarinese,
National Division 1 ACFF, Club Friendly). A tartalékcsapatok senior ligában
játszanak, ez szándékos.

| Csapat | Marker | Ország | Verseny | Verseny országa | Meccs | Youth arány | Verdikt |
|---|---|---|---|---|---|---|---|
| Gimnàstic Manresa U19 | 19 | ES | LaLiga 2 | ES | 277 | 0.01 | ELLENŐRIZENDŐ |
| Chelsea U21 | 21 | GB | EFL Trophy | GB-ENG | 31 | 0.06 | rendben (tartalékcsapat) |
| Arsenal U21 | 21 | GB | EFL Trophy | GB-ENG | 24 | 0.06 | rendben (tartalékcsapat) |
| Everton U21 | 21 | GB | EFL Trophy | GB-ENG | 23 | 0.06 | rendben (tartalékcsapat) |
| CD Cacahuatique U20 | 20 | SV | Primera Division: Apertura | SV | 20 | 0.08 | ELLENŐRIZENDŐ |
| Leicester City U21 | 21 | GB | EFL Trophy | GB-ENG | 20 | 0.06 | rendben (tartalékcsapat) |
| Wolves U21 | 21 | GB | EFL Trophy | GB-ENG | 18 | 0.06 | rendben (tartalékcsapat) |
| Atalanta U23 | 23 | IT | Serie C | IT | 16 | 0.01 | rendben (tartalékcsapat) |
| Fulham U21 | 21 | GB | EFL Trophy | GB-ENG | 16 | 0.06 | rendben (tartalékcsapat) |
| Inter U23 | 23 | IT | Serie C | IT | 16 | 0.01 | rendben (tartalékcsapat) |
| Liverpool U21 | 21 | GB | EFL Trophy | GB-ENG | 16 | 0.06 | rendben (tartalékcsapat) |
| Genk U23 | 23 | BE | Challenger Pro League | BE | 12 | 0.04 | rendben (tartalékcsapat) |
| Gent U23 | 23 | BE | Challenger Pro League | BE | 12 | 0.04 | rendben (tartalékcsapat) |
| Southampton U21 | 21 | GB | EFL Trophy | GB-ENG | 12 | 0.06 | rendben (tartalékcsapat) |
| Nottingham Forest U21 | 21 | GB | EFL Trophy | GB-ENG | 11 | 0.06 | rendben (tartalékcsapat) |
| Stoke City U21 | 21 | GB | EFL Trophy | GB-ENG | 7 | 0.06 | rendben (tartalékcsapat) |
| Middlesbrough U21 | 21 | GB | EFL Trophy | GB-ENG | 6 | 0.06 | rendben (tartalékcsapat) |
| West Bromwich Albion U21 | 21 | GB | EFL Trophy | GB-ENG | 6 | 0.06 | rendben (tartalékcsapat) |
| San Marino Academy U22 | 22 | SM | Campionato Sammarinese | SM | 5 | 0.06 | rendben (tartalékcsapat) |
| Eintracht Braunschweig U23 | 23 | DE | Oberliga: Niedersachsen | DE | 4 | 0.06 | rendben (tartalékcsapat) |
| Standard Liege U23 | 23 | BE | National Division 1 ACFF | BE | 4 | 0.25 | rendben (tartalékcsapat) |
| Union St.Gilloise U23 | 23 | BE | National Division 1 ACFF | BE | 4 | 0.25 | rendben (tartalékcsapat) |
| Arsenal U21 | 21 | GB | EFL Trophy - Southern Group F | GB-ENG | 3 | 0.25 | rendben (tartalékcsapat) |
| Brentford U21 | 21 | GB | EFL Trophy - Southern Group H | GB-ENG | 3 | 0.40 | rendben (tartalékcsapat) |
| Chelsea U21 | 21 | GB | EFL Trophy - Southern Group C | GB-ENG | 3 | 0.31 | rendben (tartalékcsapat) |
| Everton U21 | 21 | GB | EFL Trophy - Northern Group E | GB-ENG | 3 | 0.25 | rendben (tartalékcsapat) |
| Fulham U21 | 21 | GB | EFL Trophy - Southern Group B | GB-ENG | 3 | 0.25 | rendben (tartalékcsapat) |
| Ipswich Town U21 | 21 | GB | EFL Trophy - Southern Group D | GB-ENG | 3 | 0.25 | rendben (tartalékcsapat) |
| Liverpool U21 | 21 | GB | EFL Trophy - Northern Group H | GB-ENG | 3 | 0.25 | rendben (tartalékcsapat) |
| Nottingham Forest U21 | 21 | GB | EFL Trophy - Northern Group F | GB-ENG | 3 | 0.25 | rendben (tartalékcsapat) |
| Reading U21 | 21 | GB | EFL Trophy | GB-ENG | 3 | 0.06 | rendben (tartalékcsapat) |
| Sunderland U21 | 21 | GB | EFL Trophy | GB-ENG | 3 | 0.06 | rendben (tartalékcsapat) |
| Sunderland U21 | 21 | GB | EFL Trophy - Northern Group A | GB-ENG | 3 | 0.25 | rendben (tartalékcsapat) |
| Gimnàstic Manresa U19 | 19 | ES | La Liga | ES | 2 | 0.01 | ELLENŐRIZENDŐ |
| Arsenal U21 | 21 | GB | EFL Trophy - Southern Group C | GB-ENG | 1 | 0.31 | rendben (tartalékcsapat) |
| Atalanta U23 | 23 | IT | Serie C - Girone B | IT | 1 | 0.06 | rendben (tartalékcsapat) |
| Brentford U21 | 21 | GB | Club Friendly | XX | 1 | 0.00 | rendben (tartalékcsapat) |
| Brentford U21 | 21 | GB | EFL Trophy - Southern Group C | GB-ENG | 1 | 0.31 | rendben (tartalékcsapat) |
| Chelsea U21 | 21 | GB | EFL Trophy - Southern Group H | GB-ENG | 1 | 0.40 | rendben (tartalékcsapat) |
| Fulham U21 | 21 | GB | EFL Trophy - Southern Group H | GB-ENG | 1 | 0.40 | rendben (tartalékcsapat) |
| Fulham U21 | 21 | GB | EFL Trophy - Southern Group C | GB-ENG | 1 | 0.31 | rendben (tartalékcsapat) |
| Inter U23 | 23 | IT | Serie C - Girone C | IT | 1 | 0.06 | rendben (tartalékcsapat) |
| Internazionale U23 | 23 | XX | Club Friendly | XX | 1 | 0.00 | rendben (tartalékcsapat) |
| Nottingham Forest U21 | 21 | GB | EFL Trophy - Southern Group H | GB-ENG | 1 | 0.40 | rendben (tartalékcsapat) |
| Nottingham Forest U21 | 21 | GB | EFL Trophy - Southern Group C | GB-ENG | 1 | 0.31 | rendben (tartalékcsapat) |

**Ellenőrizendő esetek:**
- `Gimnàstic Manresa U19`: 277 meccs a LaLiga 2-ben és 2 a La Ligában,
  2004–2026 között. Egy U19 csapat nem játszik ott; valószínűleg a felnőtt
  klub meccsei kerültek erre a csapatra (vagy a csapat neve téves).
- `CD Cacahuatique U20`: 20 meccs a salvadori Primera Divisiónban (2026).
  A Primera División felnőtt liga.

### 4.2. Más korosztály (2 pár)

| Csapat | Marker | Verseny | Verseny markere | Meccs |
|---|---|---|---|---|
| Real Madrid U19 | 19 | FIFA U20 Intercontinental Cup | 20 | 1 |
| Republic of Ireland U17 | 17 | U18 National Team Friendlies | 18 | 1 |

Mindkettő barátságos vagy nemzetközi kupa; kis hatás, de a marker eltér.

### 4.3. Csapat meccs nélkül (10)

| Csapat |
|---|
| Australia U17 |
| Austria U21 |
| Belarus U21 |
| Bosnia-Herzegovina U21 |
| Egypt U17 |
| Kazakhstan U21 |
| Serbia U21 |
| Tajikistan U17 |
| Uganda U17 |
| Uruguay U17 |

## 5. Amit nem ellenőriztem

- A tartalékcsapatok senior ligás szereplése szándékos; ezt nem jelöltem
  hibának.
- A `Gimnàstic Manresa U19` és a `CD Cacahuatique U20` esetében nem néztem meg
  a forrást; a meccsszám és az időtartam alapján jelöltem.
- A 10 meccs nélküli csapatnak nincs ellenőrizhető versenye.

## 6. Újrafuttatás

```bash
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
  -f scripts/archive/2026-12/audit-2026-12-11-youth-competition-check.sql
```
