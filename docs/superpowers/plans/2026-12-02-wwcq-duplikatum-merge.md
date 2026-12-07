# 2026-12-02 — WWCQ duplikált versenyek: kanonikus döntés és merge-terv

## Cél

A `WWCQ - UEFA` és az `UEFA Qualification: Playoff` verseny alatt ugyanazok a
női vb-selejtező playoff-meccsek jelentek meg, eltérő csapat-entitásokkal
(pl. Finnország–Olaszország: `Finland`/`Italy` a férfi entitással, illetve
`Finland (W)`/`Italy (W)`). A dokumentum rögzíti

1. melyik verseny-entitás a kanonikus és miért (mért bizonyíték),
2. az elvégzett verseny-merge auditálható nyomát és idempotens dry-runját,
3. a még nyitott duplikátum-maradék (21 meccs nem-`(W)` entitással, 11 orphan
   `… Women` entitás) visszafordítható végrehajtási tervét.

**Státusz:** a verseny-merge 2026-12-02-én már lefutott (lásd 3. pont); a
4–6. pontban leírt lépések **jóváhagyásra várnak**, nem futottak.

## 1. Kiinduló állapot (mért, 2026-12-02)

| Entitás | ID | Állapot | Meccs | Eredmény |
|---|---|---|---|---|
| `Women's World Cup Qualification UEFA Playoff` | `01a20db2-7453-75ec-9f1c-f4cc37ce8860` | élő verseny, kanonikus | 40 | 39 |
| `WWCQ - UEFA` | `01a20db2-7252-73c0-8f92-2161d5ed54fb` | beolvadt, verseny-sor törölve | 0 | — |
| `UEFA Qualification: Playoff` | `01a2304d-8fe9-773b-b7d7-b801655fab20` | beolvadt, verseny-sor törölve | 0 | — |

A megmaradt entitás-lánc (`core.entity.merged_into_id`):
`UEFA Qualification: Playoff` → `WWCQ - UEFA` → `Women's World Cup
Qualification UEFA Playoff`. A beolvadt versenyek `core.competition` sorai már
nincsenek meg; a teljes tartalmuk az `ops.entity_merge_archive` payloadjában van.

## 2. Kanonikus döntés

**Kanonikus: `Women's World Cup Qualification UEFA Playoff`
(`01a20db2-7453-75ec-9f1c-f4cc37ce8860`).**

Bizonyíték:

- **Valódi csapat-entitások és eredmények:** a 40 meccsből 39 lezárt, a
  csapatok `(W)` utótagú női entitások (pl. `Finland (W)`–`Italy (W)`, 0:1,
  2026-12-01 17:30 UTC).
- **A másik két verseny ugyanazokat a fixture-öket tartotta** férfi
  csapat-entitásokkal, illetve a 2026-12-01-i kör eredmény nélkül; a
  `UEFA Qualification: Playoff` mindössze 4 sort hozott (azonos párok, azonos
  kickoff), a `WWCQ - UEFA` 19-et.
- **Névcsalád:** illeszkedik a testvér-versenyekhez (`… CONCACAF`,
  `… Inter-Confederation Group Phase`).
- **Alias-lefedettség:** a kanonikus entitáson 6 reviewed alias van, köztük
  mindkét régi név (kétszer, a két ingest-futásból), ezért a jövőbeli ingest
  ugyanarra az entitásra oldódik.
- **Refek:** 3 aktív `exact_external_id` ref (`WWCQ - UEFA|INT`,
  `UEFA Qualification: Playoff|INT`), 1 season.

Ellenpélda, amiért nem a `WWCQ - UEFA` lett a kanonikus: ott a csapatok férfi
entitások (`Finland`, `Italy`), és a 12-01-i kör eredmény nélküli.

## 3. Elvégzett verseny-merge (audit-nyom)

Két archív rekord (`ops.entity_merge_archive`), tranzakciósan, a
`competition_merge::merge_competition` útvonalon:

| ID | Időpont (CET) | Survivor | Beolvadt | Meccs | Season | Alias | Ref | Merge utáni duplikált csoport |
|---|---|---|---|---|---|---|---|---|
| `01a235ec-5b72-761c-9d0c-4a1d69f4ed46` | 2026-12-02 09:43:32 | `WWCQ - UEFA` | `UEFA Qualification: Playoff` | 4 | 1 (ütköző) | 5 (ebből 1 új) | 2 | 0 |
| `01a235f4-5618-7551-895f-b41f7fd5b8d9` | 2026-12-02 09:52:14 | `Women's World Cup Qualification UEFA Playoff` | `WWCQ - UEFA` | 19 | 1 (ütköző) | 6 (ebből 5 új) | 3 | 0 |

A payload mindkét rekordban tartalmazza a beolvadt season-, alias-, ref- és
meccs-sorokat (`match_ids`, `aliases`, `seasons`, `competition`), ezért a merge
auditálható és kézi újrajátszással visszafordítható.

### Idempotens dry-run (2026-12-02, mostani mérés)

```
$ footballctl identity merge-competition \
    --from 01a2304d-8fe9-773b-b7d7-b801655fab20 \
    --into 01a20db2-7252-73c0-8f92-2161d5ed54fb
Error: a survivor entitás már merge-ölt: 01a20db2-7252-73c0-8f92-2161d5ed54fb

$ footballctl identity merge-competition \
    --from 01a20db2-7252-73c0-8f92-2161d5ed54fb \
    --into 01a20db2-7453-75ec-9f1c-f4cc37ce8860
a beolvadó verseny már a survivorba van merge-elve:
01a20db2-7252-73c0-8f92-2161d5ed54fb → 01a20db2-7453-75ec-9f1c-f4cc37ce8860 (nincs írás)
```

Az első hívás azért áll meg hibával, mert a survivor (`WWCQ - UEFA`) maga is
beolvadt a kanonikusba — ez a parancs saját védelme, nem hiba. A második hívás
igazolja: **nincs írás, a merge megtörtént**.

## 4. Dry-run kimutatás a duplikátumokra (mostani állapot)

| Ellenőrzés | Eredmény |
|---|---|
| Kereszt-verseny duplikált pár (azonos csapat-ID + nap, a három verseny között) | **0** |
| Név-alapú duplikátum a kanonikus versenyben (`(W)` utótag nélkül, azonos nap) | **0** |
| Azonos pillanatú (`exact`) duplikált fixture a kanonikus versenyben | **0** |
| Kanonikus verseny meccsszáma / eredményes | **40 / 39** |
| Kanonikus verseny alias / ref / season | **6 / 3 / 1** |

A verseny-szintű duplikáció tehát megszűnt. A maradék két tétel nem
verseny-duplikátum, hanem entitás-minőségi maradék:

### 4.1 Nem-`(W)` csapat-entitással futó meccsek (21 sor)

Mind a kanonikus versenyben; jellemzően az első kör párjai, amelyekhez nem jött
létre `(W)` sor (pl. `Belarus`–`Italy` a `Belarus (W)`–`Italy (W)` helyett).
Dry-run bontás:

- **18 sor** mindkét oldalon átirányítható a létező `… (W)` entitásra;
- **3 sor blokkolt:** `Kazakhstan`–`Republic of Ireland` (2026-10-09),
  `Republic of Ireland`–`Kazakhstan` (2026-10-13), `Poland`–`Republic of
  Ireland` (2026-12-01) — nincs `Republic of Ireland (W)` entitás.

A 3 blokkolt sorhoz jelölt: a 0 meccses, `gender=male` orphan
`Ireland Women` (`01a2304d-99cb-72e9-83c9-5504229253ca`) — ez azonban
**név alapján nem azonosítható egyértelműen** az Ír Köztársasággal
(Írország vs. Észak-Írország), ezért külön emberi döntés kell; nem fuzzy merge.

Kapcsolódó sorok dry-runja: az érintett season
(`01a20db2-7455-7762-8be5-55825caee098`) és a férfi entitások között
`core.standing` **0**, `fact.season_team_stats` **0** sor — az átirányítás nem
hagy maga után árva tabell-sort.

### 4.2 Orphan `… Women` entitások (11)

0 meccses, `gender=male`, `branch=senior` entitások, egyenként 1 aliasszal és
1 forrás-ref-fel: England, Finland, Ireland, Italy, Netherlands, Norway, Poland,
Sweden, Switzerland, Ukraine, Wales (`01a2304d-9dc6-…` … `01a2304d-9b27-…`).
Ezek a törölt duplikátum-sorokból maradtak; a valódi női entitás a
`… (W)` név. Tisztításuk külön döntés (merge a `(W)` entitásba, vagy
archiválás) — a jelen terv nem végzi el.

## 5. Terv — A fázis: verseny-merge újrajátszása (ha a duplikátum visszatér)

Új duplikátum esetén (új ID-vel) a meglévő, auditált paranccsal:

```bash
# először dry-run (alapból az; --apply nélkül nincs írás)
footballctl identity merge-competition \
  --from <új duplikátum verseny-id> \
  --into 01a20db2-7453-75ec-9f1c-f4cc37ce8860 \
  --note "S81: WWCQ playoff duplikátum → kanonikus Women's World Cup Qualification UEFA Playoff"

# jóváhagyás után
footballctl identity merge-competition ... --apply
```

A parancs ellenőrzi a meccsszám-őrt (survivor legalább annyi meccset hozzon;
különben `--force` + indoklás), a season-/alias-/ref-ütközéseket, és
`ops.entity_merge_archive`-ba ír. Utána kötelező:

```sql
-- 0 kereszt-verseny duplikált pár, 0 név-alapú duplikátum, 0 azonos-pillanatú pár
-- (a 4. pont három lekérdezése), valamint a napi lista és a gaps változatlansága.
```

## 6. Terv — B fázis: a 21 meccs átirányítása `(W)` entitásra (jóváhagyandó)

Adatjavítás, nem migráció. Új tábla nem készül; a visszaállítás alapja az
`ops.audit_event` detail (régi/új entitás-ID-k) + a meccs-ID-k.

Előfeltételek (a script ellenőrzi):

- a kanonikus versenyben pontosan **21** nem-`(W)` sor van;
- a kanonikus verseny meccsszáma **40**, eredményes **39**;
- a 18 átirányítható sorból egyik sem hivatkozik olyan `(W)` névre, amely nem
  létezik (a 3 blokkolt sor változatlan marad).

Végrehajtás (a `scripts/corrections-*.sql` mintát követve, `ON_ERROR_STOP=1`):

```sql
BEGIN;

DO $$
DECLARE
    canon uuid := '01a20db2-7453-75ec-9f1c-f4cc37ce8860';
    cand  int;
BEGIN
    SELECT count(*) INTO cand
      FROM core.match m
      JOIN core.team th ON th.id = m.home_team_id
      JOIN core.team ta ON ta.id = m.away_team_id
     WHERE m.competition_id = canon
       AND (th.name NOT LIKE '%(W)' OR ta.name NOT LIKE '%(W)');
    IF cand <> 21 THEN
        RAISE EXCEPTION 'előfeltétel: 21 nem-(W) sor várt, talált: %', cand;
    END IF;
END $$;

WITH targets AS (
    SELECT m.id,
           m.home_team_id AS old_home, m.away_team_id AS old_away,
           COALESCE(hw.id, m.home_team_id) AS new_home,
           COALESCE(aw.id, m.away_team_id) AS new_away
      FROM core.match m
      JOIN core.team th ON th.id = m.home_team_id
      JOIN core.team ta ON ta.id = m.away_team_id
      LEFT JOIN core.team hw ON th.name NOT LIKE '%(W)' AND hw.name = th.name || ' (W)'
      LEFT JOIN core.team aw ON ta.name NOT LIKE '%(W)' AND aw.name = ta.name || ' (W)'
     WHERE m.competition_id = '01a20db2-7453-75ec-9f1c-f4cc37ce8860'
       AND (th.name NOT LIKE '%(W)' OR ta.name NOT LIKE '%(W)')
       AND (th.name LIKE '%(W)' OR hw.id IS NOT NULL)
       AND (ta.name LIKE '%(W)' OR aw.id IS NOT NULL)
), upd AS (
    UPDATE core.match m
       SET home_team_id = t.new_home, away_team_id = t.new_away
      FROM targets t
     WHERE m.id = t.id
       AND (m.home_team_id, m.away_team_id)
           IS DISTINCT FROM (t.new_home, t.new_away)
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'wwcq_team_repoint', 'match', t.id,
       jsonb_build_object(
           'reason', 'WWCQ playoff: férfi csapat-entitás helyett (W) női entitás',
           'policy', 'wwcq-duplikatum-2026-12-02',
           'old_home_team_id', t.old_home,
           'old_away_team_id', t.old_away,
           'new_home_team_id', t.new_home,
           'new_away_team_id', t.new_away
       ), now()
  FROM targets t JOIN upd u ON u.id = t.id;

DO $$
DECLARE
    left_over int;
BEGIN
    SELECT count(*) INTO left_over
      FROM core.match m
      JOIN core.team th ON th.id = m.home_team_id
      JOIN core.team ta ON ta.id = m.away_team_id
     WHERE m.competition_id = '01a20db2-7453-75ec-9f1c-f4cc37ce8860'
       AND (th.name NOT LIKE '%(W)' OR ta.name NOT LIKE '%(W)');
    IF left_over <> 3 THEN
        RAISE EXCEPTION 'utóellenőrzés: 3 blokkolt sor várt, talált: %', left_over;
    END IF;
    IF (SELECT count(*) FROM core.match WHERE competition_id = '01a20db2-7453-75ec-9f1c-f4cc37ce8860') <> 40 THEN
        RAISE EXCEPTION 'utóellenőrzés: a meccsszám megváltozott';
    END IF;
END $$;

COMMIT;
```

Visszaállítás (az auditból):

```sql
BEGIN;
WITH a AS (
    SELECT subject_id AS match_id,
           (detail->>'old_home_team_id')::uuid AS old_home,
           (detail->>'old_away_team_id')::uuid AS old_away
      FROM ops.audit_event
     WHERE action = 'wwcq_team_repoint'
       AND detail->>'policy' = 'wwcq-duplikatum-2026-12-02'
)
UPDATE core.match m SET home_team_id = a.old_home, away_team_id = a.old_away
  FROM a WHERE m.id = a.match_id;
COMMIT;
```

**Dry-run mérés (2026-12-02, `BEGIN … ROLLBACK`):** a fenti blokk változatlan
formában lefutott írás nélkül — `targets: 18`, `updated: 18`, `audited: 18`.
A `ROLLBACK` után a nem-`(W)` sorok száma ismét **21**, a
`wwcq_team_repoint` audit-sorok száma **0**, tehát a terv végrehajtható és a
visszaállítási út működik.

Ellenőrzések a B fázis után:

- `GET /v1/day/2026-12-01` (és a 10-09 / 10-13 napok) sorai változatlanok,
  a csapatnevek `(W)` alakúak;
- a 4. pont három duplikátum-lekérdezése továbbra is 0;
- `footballctl integrity --from 2026-10-09 --to 2026-12-02`: nincs új
  duplikátum/árva hiba;
- a `gaps` értékek változatlanok (a logó/odds hiány a `(W)` entitásra öröklődik).

## 7. Nyitott döntések

1. **3 blokkolt sor:** `Republic of Ireland (W)` létrehozása vagy az
   `Ireland Women` orphan átnevezése/merge-elése — emberi döntés, mert a név
   Írország vs. Észak-Írország kétértelmű.
2. **11 orphan `… Women` entitás:** merge a `(W)` entitásba vagy archiválás.
3. A B fázis futtatása (18 sor) jóváhagyás után; a mostani mérés szerint
   adatvesztés nélkül, egyetlen `UPDATE`-del és audit-sorral.

## 8. Kockázat és nem ellenőrzött

- **Kockázat:** a repoint után a `(W)` entitások logója/odds-a eltérhet a férfi
  entitásétól (a napi lista megjelenése változhat, nem az adat); a 3 blokkolt
  sor továbbra is férfi entitással jelenik meg.
- **Nem ellenőrzött:** app-UI; a 3 blokkolt sor valós női entitásának
  azonosítása; az ingest jövőbeli viselkedése az aliasokra (csak a meglévő
  alias-lefedettséget mértem).
- A verseny-merge visszafordítása nem egyetlen paranccsal megy: a beolvadt
  verseny-sorok törölve vannak, ezért az archív payloadból kézi újrajátszás
  szükséges (season + competition sor újralétrehozása, meccsek visszamozgatása,
  alias/ref visszaállítás).
