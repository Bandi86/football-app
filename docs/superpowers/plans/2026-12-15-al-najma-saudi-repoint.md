# Al-Najma (BH): maradó szaúdi versenyű meccsek rendezése (2026-12-15)

**Státusz: VÉGREHAJTVA (2026-12-16)** — 163 meccs a szaúdi Al Najmára írva; a BH entitáson 25 bahreini PL-meccs maradt.
A cél: a bahreini Al-Najma (`01a22601-ab38-70af-9fd9-1429e3ade6ba`) entitáson
maradt szaúdi versenyű meccsek oldalának átírása a szaúdi Al Najma
(`01a1fc04-fc3b-7395-a9b9-d1b699c38ec1`, Unaizah) csapatra, auditáltan,
visszaállíthatóan.

Ez a terv **felülírja a 2026-12-15-i, csak First Division League-re szóló
122 meccses tervet** (`docs/superpowers/plans/2026-12-15-al-najma-first-division-repoint.md`):
a mostani hatókör a 4 szaúdi verseny minden szezonja. A két script közül csak
ezt (a kombináltat) szabad futtatni; a 122-es script a kombinált futás után
már nem talál BH-oldalt.

Fájlok:
- javítás: `scripts/archive/2026-12/corrections-2026-12-15-al-najma-saudi-repoint.sql`
- visszaállítás: `scripts/archive/2026-12/rollback-2026-12-15-al-najma-saudi-repoint.sql`
- ellenőrzés (read-only): `scripts/archive/2026-12/check-2026-12-15-al-najma-saudi-repoint.sql`

## 1. Kiinduló állapot és eltérés a kérés számaitól

A kérés 171 meccset említ (128 First Division + 32 Saudi League + 7 Saudi
First Division + 4 King's Cup). A mai mérés:

| Verseny (SA) | Kérés | Mért maradó BH-oldal | Eltérés oka |
|---|---:|---:|---|
| First Division League | 128 | **122** | a 6 C-lista meccs már átkerült 2026-12-13-án |
| Saudi League | 32 | 32 | — |
| Saudi First Division | 7 | 7 | ebből 2 duplikátum-gyanús (lásd 2.3) |
| King's Cup | 4 | 4 | — |
| **Összesen** | **171** | **165** | 6 meccs már átkerült |

További mért tények a 165 meccsről:
- ellenfél mind a 165 esetben szaúdi csapat (`SA`), a BH csapat országa `BH`;
- a 4 versenyben a szaúdi Al Najma jelenlegi meccsei: 20 (FDL 6, SFL 13,
  King's Cup 1);
- gate-állapot a 165 meccsen: 164 `verified_publish`, 1 `withheld`
  (`MATCH_RESULT_REQUIRED`), 0 `FOREIGN_TEAMS_DOMESTIC_COMPETITION` blokkoló;
- a BH entitás összes meccse: 190 = 165 szaúdi versenyű + 25 bahreini
  Premier League.

## 2. Hibaosztályok és mit ír át a script

### 2.1. Átírható meccsek: 163

| Verseny | Szezon | Meccs |
|---|---|---:|
| First Division League | 2010/11 | 28 |
| First Division League | 2012/13 | 28 |
| First Division League | 2023/24 | 32 |
| First Division League | 2024/25 | 34 |
| Saudi League | 2025/26 | 32 |
| Saudi First Division | 2026/27 | 5 |
| King's Cup | 2023/24 | 2 |
| King's Cup | 2024/25 | 1 |
| King's Cup | 2025/26 | 1 |
| **Összesen** | | **163** (82 home oldal, 81 away oldal) |

Minden sor: `core.match.home_team_id` vagy `away_team_id` a BH entitásról a
szaúdi Al Najmára. A script soronként ellenőrzi:
- a meccs a 4 verseny valamelyikében van;
- pontosan az egyik oldal a BH Al-Najma (a másik nem a SA Al Najma);
- a BH csapat országa BH, a cél csapat országa SA és nem merge-ölt;
- az átírás után nincs természetes kulcs ütközés és nincs azonos napi azonos
  páros másik meccs a versenyben.

A 163 meccsen 0 kulcsütközés és 0 azonos napi páros ütközés van.

Az írás egy tranzakcióban történik: `UPDATE ... FOR UPDATE` soronként + 1-1
`ops.audit_event` (`action='match_team_repoint'`, `detail`: policy, batch,
reason, competition, side, from_team_id, to_team_id, **old_row = teljes
meccs-sor**). Nem nyúl: csapatok, entitások, eredmények, játékvezetők,
`fact.match_link`, kapu-sorok.

### 2.2. Kihagyott meccsek: 2 (duplikátum-gyanú, külön döntés)

A Saudi First Division 2026/27 két BH-sora ugyanannak a fordulónak felel meg,
mint a SA entitáson már meglévő meccs (eltérő kickoff-idővel):

| Meccs | Nap | BH-sor | SA-pár |
|---|---|---|---|
| `01a26453-8021-7112-9e91-682ab6af1686` | 2026-09-01 | Al-Najma – Al Jabalain, 02:00 | Al Najma – Al Jabalain, 19:40 (`01a21285-abc3-700a-8441-9c4049da7271`) |
| `01a26453-85ff-77da-901f-247f3a7291b5` | 2026-09-07 | Al Okhdood – Al-Najma, 14:00 | Al Akhdoud – Al Najma, 19:20 (`01a2125e-f5c7-7719-9c14-92a0328ed016`) |

A másodiknál az ellenfél is duplikátum entitás (Al Okhdood / Al Akhdoud).
Ezért ezt a 2 BH-sort a script **nem írja át**, BH oldalon marad. Rendezésük
külön duplikátum-döntés: a korábbi javaslat szerint a SA-sor marad, a BH-sor
archiválandó az obszervációk átvezetésével; ehhez entitás-merge (Al Okhdood →
Al Akhdoud) is kell. Amíg nincs döntés, a 2 sor nem kerül a szaúdi csapathoz.

### 2.3. Amit a script nem érint

- A bahreini Al-Najma 25 bahreini Premier League meccse.
- A 2 kihagyott duplikátum-sor.
- Gate-sorok: nem íródnak. A `FOREIGN_TEAMS_DOMESTIC_COMPETITION` szabály a
  BH-oldalnál sem tüzelt (az ellenfél SA), a SA-oldalnál sem fog (mindkét
  csapat SA; a King's Cup kupa, eleve kivétel). Ezért a 163 meccsen a gate
  állapot várhatóan változatlan (162 `verified_publish` + 1 `withheld`);
  reverify nem szükséges, de a check script ellenőrzi.

## 3. Dry-run (adatírás nélkül)

```bash
cd /Users/susleczandras/Documents/Code/football-app-v2
set -a && . ./.env && set +a

psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -f scripts/archive/2026-12/corrections-2026-12-15-al-najma-saudi-repoint.sql

psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -f scripts/archive/2026-12/rollback-2026-12-15-al-najma-saudi-repoint.sql

psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -f scripts/archive/2026-12/check-2026-12-15-al-najma-saudi-repoint.sql
```

Alapértelmezés a dry-run: a javítás és a rollback csak SELECT + temp táblákat
használ, a tranzakció `ROLLBACK`-kel zárul. Nincs `UPDATE`, nincs `INSERT`
audit.

## 4. A dry-run mért eredménye (2026-12-15, exit 0)

- javítás: hatókör 165; **javítandó 163** (82 home, 81 away); kihagyott 2
  (a 2 duplikátum-pár); ütközés 0; már jó 0; utána BH-oldal a 4 versenyben
  165 marad (dry-run), SA-oldal 20; audit 0.
- rollback dry-run (audit nélkül): 0 visszaállítandó, 0 audit; exit 0.
- check: BH-oldal 165, SA-oldal 20; audit 0; integritás 0/0/0; gate 164
  verified + 1 withheld, 0 FOREIGN; BH maradék: 122 FDL + 32 Saudi League +
  7 SFL + 4 King's Cup + 25 bahreini PL.

## 5. Tranzakciós apply → check → rollback próba

A két script `BEGIN/COMMIT/ROLLBACK` sorait kivéve, egy `BEGIN; … ROLLBACK;`
burkolóban, `-v apply=true`-val, a dev DB-n; a végén a tranzakció visszagördül.

Eredmény (exit 0):
- **apply után:** BH-oldal a 4 versenyben **2** (a 2 tartott SFL-sor),
  SA-oldal **183** (FDL 128, King's Cup 5, SFL 18, Saudi League 32);
  audit `match_team_repoint` **163** (82 home, 81 away), rollback audit 0;
  audit-konzisztencia 0/0/0 (nincs hiányzó old_row, nincs eltérő aktuális
  oldal); integritás 0 azonos csapat, 0 SA azonos napi páros, 0 kulcsütközés;
  gate a 163 célon: 162 verified + 1 withheld, 0 FOREIGN; a BH-n maradt
  2 tartott SFL-sor + 25 bahreini PL.
- **rollback után:** BH-oldal **165**, SA-oldal **20** (vissza az eredeti
  bontásra: FDL 6/122, King's Cup 1/4, SFL 13/7, Saudi League 0/32);
  rollback audit **163**; a javítás audit 163 megmarad (append-only), a
  check 8. pontja 163 rollback auditot és 163 BH-oldalt mutat.
- **a próba után a DB változatlan:** BH entitás 190 meccs, 0 repoint audit,
  0 rollback audit (a teljes tranzakció visszagördült).

Hiba a próbában: a rollback első változata `WHERE m.id = b.id` nélkül
frissített, és több meccset írt át; a javítás után a fenti eredmény zöld.
A hiba a `ROLLBACK` miatt nem érintett adatot.

## 6. Élesítés és visszaállítás (jóváhagyás után)

Élesítés egy tranzakcióban:

```bash
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -v apply=true -f scripts/archive/2026-12/corrections-2026-12-15-al-najma-saudi-repoint.sql
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -f scripts/archive/2026-12/check-2026-12-15-al-najma-saudi-repoint.sql
```

Elvárt check-értékek élesítés után: BH-oldal 2 / SA-oldal 183; audit 163
(82 home, 81 away), rollback 0; gate 162 verified + 1 withheld; a 2 tartott
sor BH oldalon.

Visszaállítás (ha kell), szintén egy tranzakcióban:

```bash
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -v apply=true -f scripts/archive/2026-12/rollback-2026-12-15-al-najma-saudi-repoint.sql
```

A rollback az audit `old_row`-jából állítja vissza mindkét csapatoldalt és az
`updated_at`-et, csak akkor, ha a meccs még a szaúdi Al Najmára mutat azon az
oldalon; a repoint auditot nem törli, külön `match_team_repoint_rollback`
auditot ír. Utána a check-értékek: BH 165 / SA 20, audit repoint 163,
rollback audit 163, check 8. pont 163/163.

## 7. Kockázatok és megjegyzések

- **171 vs 165:** a 6 First Division League meccs már a szaúdi csapaton van
  (2026-12-13-i C-lista apply); ezeket a script nem érinti.
- **2 duplikátum-sor:** a Saudi First Division 2026/27 két BH-sora nem íródik
  át; külön duplikátum-döntés kell (SA-sor megtartása, BH-sor archiválás,
  Al Okhdood/Al Akhdoud entitás-merge). Addig a BH entitáson maradnak.
- **Nincs reverify:** a gate-sorok nem változnak (0 FOREIGN blokkoló); a check
  ezt méri.
- **Két párhuzamos terv:** a korábbi 122 meccses FDL-script nem futtatandó
  e terv helyett; a kombinált script a teljes hatókört lefedi.
- **Ismételt apply rollback után:** a javítás a mostani BH-oldalra szűr, így
  rollback után újra futtatva újra átírja a 163 sort és új audit sort ír
  (a policy nem tiltja); csak szándékosan, külön döntéssel futtatandó.

## 8. Következő döntési pont

1. Jóváhagyod-e a 163 meccs élesítését (`-v apply=true` a kombinált javító
   scripten) a fenti check-értékekkel?
2. A 2 duplikátum-gyanús Saudi First Division sorhoz (2026-09-01, 2026-09-07)
   indítsam-e a külön duplikátum-döntési/entitás-merge szeletet?
