# Al-Najma: a szaúdi First Division League meccsek átmozgatása (2026-12-15)

**Státusz: FELÜLÍRVA (2026-12-16)** — a kombinált `al-najma-saudi-repoint` lépett helyébe, az 163 meccses kör futott le.
A cél: a bahreini Al-Najma (`01a22601-ab38-70af-9fd9-1429e3ade6ba`, BH)
oldalának átírása a szaúdi Al Najma (`01a1fc04-fc3b-7395-a9b9-d1b699c38ec1`,
SA) entitásra a szaúdi **First Division League** versenyben maradt meccseken.

Fájlok:

| Fájl | Szerep |
|---|---|
| `scripts/archive/2026-12/corrections-2026-12-15-al-najma-first-division-repoint.sql` | repoint, alapból dry-run (`-v apply=true` ír), egy tranzakció, `FOR UPDATE` + `old_row` audit |
| `scripts/archive/2026-12/rollback-2026-12-15-al-najma-first-division-repoint.sql` | visszaállítás az auditból, alapból dry-run (`-v apply=true` ír) |
| `scripts/archive/2026-12/check-2026-12-15-al-najma-first-division-repoint.sql` | read-only záró ellenőrzés |

## 1. Mért állapot (dev DB, 2026-12-15, read-only)

| Mutató | Érték |
|---|---|
| Célmeccsek (First Division League [SA], 4 szezon, BH-oldal) | **122** |
| Ebből home / away oldal | 61 / 61 |
| Szezonok | 2010/11: 28, 2012/13: 28, 2023/24: 32, 2024/25: 34 |
| Dátumtartomány | 2010-09-23 … 2025-05-18 |
| `round_label` / `kickoff_precision` | mind NULL / mind `date_only` |
| Ellenfelek országa | mind SA (31 csapat) |
| Ütközés az átírás után (természetes kulcs / azonos napi páros) | **0 / 0** |
| A szaúdi Al Najma meccsei a 4 szezonban most | 6 |
| A 122 meccs gate-állapota most | 121 `verified_publish`, 1 `withheld` (`MATCH_RESULT_REQUIRED`), 0 `FOREIGN` |
| Audit `match_team_repoint` (policy) most | 0 |

**Eltérés a kérésben szereplő 128-tól:** a 2026-12-13-i C-lista 6 meccse
már átkerült a szaúdi Al Najmára (a 6-ból mind a First Division League-ben
volt), ezért a maradék **128 − 6 = 122**. A mért állapot a 122.

A BH entitáson maradó további szaúdi versenyű meccsek (nem része ennek a
szeletnek): Saudi League 32, Saudi First Division 7, King's Cup 4 = **43**;
mellette a bahreini Premier League-ben 25 meccse van.

## 2. Bizonyíték (2026-12-13-i döntés, változatlan)

- Az Al-Najma (Unaizah) a szaúdi First Division tagja volt 2010–11-ben
  (16., kiesett) és 2012–13-ban (15., kiesett); a 2023/24 és 2024/25 szezonok
  szaúdi First Division League-meccsei is ehhez a klubhoz tartoznak.
  Forrás: RSSSF 2010/11, RSSSF 2012/13, Al-Najma SC (Saudi Arabia) Wikipedia.
- A bahreini Al-Najma (Manama) külön klub, a Bahraini Premier League-ben
  játszik (Al-Najma SC (Bahrain) Wikipedia).
- A 4 szezon minden ellenfele SA országú csapat (31 csapat), tehát az átírás
  után minden meccs szaúdi csapatok között van.

## 3. Hatókör és művelet

Egy tranzakcióban, csak `-v apply=true` esetén:

1. `core.match`: ahol a First Division League [SA] (`01a26449-fd82-70b3-bf2a-9ad2aae6aca7`)
   2010/11, 2012/13, 2023/24 vagy 2024/25 szezonjában a BH-oldal
   `01a22601-ab38-70af-9fd9-1429e3ade6ba`, ott `home_team_id` vagy
   `away_team_id` = `01a1fc04-fc3b-7395-a9b9-d1b699c38ec1`, `updated_at = now()`
   — csak a `javítandó` sorok, `FOR UPDATE OF m` alatt.
2. `ops.audit_event` meccsenként 1 sor:
   - `action = 'match_team_repoint'`
   - `subject_kind = 'match'`, `subject_id = match.id`, `actor = 'cli'`
   - `detail`: `policy = 'al-najma-first-division-repoint-2026-12-15'`,
     `batch`, `reason`, `side` (`home`/`away`), `from_team_id`, `to_team_id`,
     `old_row` = `to_jsonb(m)` teljes előtte-állapot.
3. Nem nyúl: `fact.match_official`, `core.team`, `core.entity`,
   `identity.alias`, `ops.publish_gate`, `core.match_result`.

Őrök (soronként, `verdict`): megjelölt verseny + 4 szezon; pontosan az egyik
oldal a BH csapat; a másik oldal nem a SA csapat; forrás ország BH, cél ország
SA, cél entitás nem merge-ölt; nincs természetes kulcs ütközés és nincs azonos
napi azonos páros a versenyben. Bármelyik sérülése → a sor kimarad és
listázódik. Várt írás apply esetén: **122** UPDATE + **122** audit INSERT.

Idempotencia: a lista csak a BH-oldalú sorokat veszi fel; a 2. `apply`
0 UPDATE, 0 audit.

Gate-hatás: a 122 meccs ellenfele SA, ezért a `FOREIGN_TEAMS_DOMESTIC_COMPETITION`
szabály előtte sem tüzelt (az egyik csapat már a verseny országában volt), és
utána sem fog; a gate-állapotok változatlanok (121 verified + 1 withheld).
`reverify` ezért ehhez a szelethez nem kötelező; ha valaki mégis futtatja,
122 napot érintenék (13 191 meccs), ami külön döntés.

## 4. Dry-run lépések (adatírás nélkül)

```bash
cd /Users/susleczandras/Documents/Code/football-app-v2
set -a && . ./.env && set +a

# 1) Ütemterv dry-run (alapértelmezett: csak SELECT + temp táblák, ROLLBACK)
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -f scripts/archive/2026-12/corrections-2026-12-15-al-najma-first-division-repoint.sql

# 2) Záró ellenőrzés (read-only; a jelenlegi állapotot méri)
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -f scripts/archive/2026-12/check-2026-12-15-al-najma-first-division-repoint.sql

# 3) Rollback terv dry-run (jelenleg 0 visszaállítandó)
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -f scripts/archive/2026-12/rollback-2026-12-15-al-najma-first-division-repoint.sql
```

Élesítés (csak jóváhagyás után, ugyanezekkel a scriptekkel):

```bash
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -v apply=true -f scripts/archive/2026-12/corrections-2026-12-15-al-najma-first-division-repoint.sql
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -f scripts/archive/2026-12/check-2026-12-15-al-najma-first-division-repoint.sql
```

## 5. Dry-run eredmény (2026-12-15, lefutott, írás nélkül)

- `corrections...sql` dry-run: exit 0. Összesítő: hatókör 122, javítandó 122,
  már jó 0, kihagyott 0, home 61 / away 61. Szezononként:
  2010/11 14+14, 2012/13 14+14, 2023/24 16+16, 2024/25 17+17.
  Utóellenőrzés: `hatokor_bh_oldal_maradt = 122`,
  `bh_oldal_a_4_szezonban = 122`, `sa_oldal_a_4_szezonban = 6`, `audit_sor = 0`.
- `check...sql`: exit 0. 1. szakasz 122 / 6; audit 0/0/0/0; 3. szakasz 0/0/0;
  4. szakasz 0/0; 5. szakasz 121 verified + 1 withheld (0 FOREIGN);
  6. szakasz BH maradék: King's Cup 4, Saudi First Division 7, Saudi League 32;
  7. szakasz 0/0.
- `rollback...sql` dry-run: exit 0; 0 repoint audit, 0 visszaállítandó.

## 6. Apply + rollback próba tranzakcióban (nem perzisztens)

A két script `apply=true` ága egyetlen `BEGIN … ROLLBACK` tranzakcióban futott
(a `COMMIT` sorok `ROLLBACK`-re cserélve; a dev DB nem változott):

- repoint: 122 UPDATE + 122 audit INSERT; utána a check:
  1. szakasz **0 / 128**; 2. szakasz audit 122 (home 61 / away 61), rollback 0;
  3. szakasz 0/0/0; 4. szakasz 0/0; 5. szakasz 121 verified + 1 withheld,
  0 FOREIGN;
- rollback apply: 122 visszaállítandó, `visszaallitando_maradt = 0`,
  `audit_rollback_sor = 122`;
- tranzakció után mérve: audit sorok 0, a dev DB változatlan (122 BH-oldal,
  6 SA-oldal).

## 7. Visszaállítás (rollback)

`scripts/archive/2026-12/rollback-2026-12-15-al-najma-first-division-repoint.sql`:

- alapból dry-run, `-v apply=true` ír, egy tranzakció;
- minden `match_team_repoint` audit-sorra (policy), amelyet még nem állítottunk
  vissza (nincs `match_team_repoint_rollback` ugyanarra az audit id-ra);
- csak akkor ír, ha a meccs érintett oldala most is a szaúdi Al Najmára mutat
  (különben `kihagyva: időközben változott`);
- visszaállítja `home_team_id` / `away_team_id`-t az `old_row`-ból (BH oldal)
  és `updated_at`-et az `old_row.updated_at`-ból, majd meccsenként
  `match_team_repoint_rollback` auditot ír (`repoint_audit_id`, `side`,
  `from_team_id`, `to_team_id`, `restored_home_team_id`, `restored_away_team_id`);
- idempotens: 2. futás 0 sort állít vissza.

## 8. Záró ellenőrzés (elvárt értékek)

`scripts/archive/2026-12/check-2026-12-15-al-najma-first-division-repoint.sql` (read-only):

| Szakasz | Repoint előtt (most) | Repoint után | Teljes rollback után |
|---|---:|---:|---:|
| 1) 4 szezon First Division [SA]: BH-oldal / SA-oldal | 122 / 6 | 0 / 128 | 122 / 6 |
| 2) audit repoint / home / away / rollback | 0 / 0 / 0 / 0 | 122 / 61 / 61 / 0 | 122 / 61 / 61 / 122 |
| 3) `old_row` hiány / hiányos / aktuális eltér | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 |
| 4) azonos csapat mindkét oldalon / SA azonos napi páros | 0 / 0 | 0 / 0 | 0 / 0 |
| 5) a 122 célmeccs gate-állapota | 121 verified + 1 withheld | 121 verified + 1 withheld | 121 verified + 1 withheld |
| 6) BH maradék más szaúdi versenyekben | 43 (4+7+32) | 43 | 43 |
| 7) rollback audit / BH-oldal | 0 / 0 | 0 / 0 | 122 / 122 |

## 9. Kockázatok és megjegyzések

- **Eltérés a 128-tól:** a 6 C-lista meccs már átkerült; a maradék 122.
- **1 withheld meccs:** `01a26452-4c23-7020-b52b-688ba9413f34` (2023-08-26,
  `awarded`) `MATCH_RESULT_REQUIRED` blokkolóval; ez az átírástól független,
  továbbra is withheld marad.
- **BH entitáson marad 43 szaúdi versenyű meccs** (Saudi League 32,
  Saudi First Division 7, King's Cup 4), ezek nem részei ennek a szeletnek;
  a 2026-os `Saudi First Division`-ben két duplikátum-pár is van (BH-sor vs
  SA-sor, eltérő kickoff), ezek külön döntést kérnek.
- **Forrás-adata nem változik:** a forrás továbbra is `Al-Najma` néven hozhatja
  a csapatot; új ingest után a hiba visszajöhet, ha a linker ismét a BH
  entitásra oldja.
- **Nincs reverify:** a gate-blokkerek változatlanok (0 FOREIGN a 122-n);
  a reverify 122 napot / 13 191 meccset érintene, ezért külön döntés.
- **Nem migráció:** tudatos, auditált adatjavítás scripttel; a visszaállítás
  útja az auditból biztosított.

## 10. Következő döntési pont

1. Jóváhagyod-e a 122 meccs repointját (`--apply`) a fenti scripttel és utána
   a záró ellenőrzést?
2. Készüljön-e külön szelet a BH entitáson maradó 43 szaúdi versenyű meccsre
   (és a 2 duplikátum-párra a Saudi First Divisionben)?
