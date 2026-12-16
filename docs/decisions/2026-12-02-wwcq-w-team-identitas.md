# 2026-12-02 — WWCQ: (W) csapat-identitás audit és orphan-takarítás

## Probléma

A kanonikus `Women's World Cup Qualification UEFA Playoff` verseny
(`01a20db2-7453-75ec-9f1c-f4cc37ce8860`) 40 meccséből **21** még mindig a
**férfi** csapat-entitást használta (36 férfi slot), miközben a 2026-12-01-i
sorok már a `(W)` entitásokkal szerepelnek. A törölt duplikátum-versenyből
(`WWCQ - UEFA`) **8 orphan „… Women” entitás** maradt, meccs és provenance
nélkül: England, Finland, Ireland, Italy, Norway, Poland, Ukraine, Wales.

## Audit (mért)

- A 21 érintett meccs: 15 db 2026-10-09-i, 5 db 2026-10-13-i, 1 db
  2026-12-01-i (Poland–Republic of Ireland). Forrásuk a korábbi duplikátum
  versenyből repointolt kanonikus sor.
- A 25 különböző férfi entitásból **24**-nek van pontos `(W)` párja
  (`t.name || ' (W)'`, `gender='female'`, `branch='women'`) — ellenőrizve,
  név-duplikátum a női csapatok közt 0.
- **Republic of Ireland (W)** nem létezett (ez volt a korábbi R2 blokkoló).
  Az „Ireland Women” orphan pontosan ehhez a fixture-höz tartozik: a törölt
  duplikátum `Poland Women – Ireland Women` (2026-12-01 18:00) sora, amely a
  kanonikus `Poland – Republic of Ireland` párja.
- A 8 orphan közül 4 a `S81 utomerge` archív payloadokban szerepel
  (Finland–Italy, Poland–Ireland, Ukraine–England, Wales–Norway), a többi 4
  ugyanennek a duplikátum-blokknak a párja.
- Repoint utáni egyedi-kulcs ütközés a versenyben: **0**.
- Az orphanokra mutató hivatkozás: meccs 0, standing 0, season-stats 0,
  provenance 0; egy `identity.alias` soruk van (ez az entitáson marad).

## Döntés

1. **24 csapat** a név szerinti `(W)` párjára állítva (nem fuzzy, nem
   hasonlóság: pontos név-egyezés + `gender='female'`).
2. **Republic of Ireland** → az „Ireland Women” orphan átnevezve
   `Republic of Ireland (W)`-re, `gender='female'`, `branch='women'`, az
   entitás `canonical_name` is frissítve. Így nem keletkezik új entitás, és a
   korábbi duplikátum-leszármazás megmarad.
3. A maradék **7 orphan** beolvasztva a `(W)` párjába:
   `ops.entity_merge_archive` bejegyzés (survivor = `(W)` entitás, duplicate =
   orphan, payload = a teljes team + entity sor), `entity.merged_into_id`
   beállítva, majd a `core.team` sor törölve.

A meccs-repointok előképe (`home_before`, `away_before`, `home_after`,
`away_after`) `ops.audit_event` sorokban van (`action='repoint_w_team'`,
`actor='agent:wwcq-w-team-fix'`).

## Végrehajtás

```bash
scripts/archive/2026-12/replay-2026-12-02-wwcq-w-teams.sh dry-run   # tranzakció + ellenőrzés + ROLLBACK
scripts/archive/2026-12/replay-2026-12-02-wwcq-w-teams.sh apply     # ugyanaz + COMMIT
```

A script idempotens: férfi slot 36 / meccs 40 / orphan 7 preflight után fut,
és a tranzakción belül ellenőrzi, hogy férfi slot = 0, meccs = 40,
eredmény = 39, orphan = 0, `Republic of Ireland (W)` = 1.

**Állapot (2026-12-03): végrehajtva.** A merge-terv B fázisa (18 sor) előbb
lefutott, ezért a preflight a hátralévő 6 férfi slotra igazodik, és az eredmény
ellenőrzés 40 (a Poland–RoI pótlás óta). A futás: dry-run → apply, 3 repoint
(`repoint_w_team`), 1 átnevezés (`rename_team_w`), 7 orphan soft merge +
archívum, majd a 7 forrás-ref és 7 alias áthelyezése a survívorra
(`wwcq_orphan_identity_moved`) — enélkül az integritás „aktív ref összevont
entitásra” kemény hibát adott. Záró ellenőrzés: 40 meccs / 40 eredmény /
0 férfi sor / 0 megmaradt S81 orphan / 0 aktív ref összevont entitáson;
integrity OK; a három érintett nap listája és gaps-e változatlan.

## Visszaállítási út

1. Meccsek: `ops.audit_event` `repoint_w_team` sorai alapján
   `UPDATE core.match SET home_team_id = detail->>'home_before', ... WHERE id = subject_id;`
2. Átnevezés: `UPDATE core.team SET name='Ireland Women', gender='male', branch='senior'
   WHERE name='Republic of Ireland (W)';` + az entitás `canonical_name` vissza.
3. Orphanok: `ops.entity_merge_archive` payloadjából a `core.team` és
   `core.entity` sor visszaállítása, `merged_into_id = NULL`, majd a
   `delete` visszavonása (a payload a teljes sort tartalmazza).

## Nem érintett

A `Netherlands Women`, `Sweden Women`, `Switzerland Women` orphanok **nem**
S81-leszármazékok (archív hivatkozás 0), ezért ebben a szeletben nem
törlődnek; külön döntést igényelnek, ha takarítani kell őket.
