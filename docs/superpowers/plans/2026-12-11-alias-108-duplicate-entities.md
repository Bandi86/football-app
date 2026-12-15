# 108 alias-pár — két entitásra mutató nevek (2026-12-11)

**Státusz: JAVASLAT — adatváltozás nem történt.** A merge-ek külön jóváhagyást
igényelnek. Kiindulás: `docs/superpowers/plans/2026-12-10-alias-108-list.md`
(a lista 112 sort tartalmaz, ebből 109 fedett alias-pár, 3 szándékos kivétel).

## 1. Vizsgálat

Minden alias-párnál (`forrásnév` → `kanonikus név`) megnéztük, hogy a
`forrásnév`-vel azonos foldolt nevű, **másik** csapat-entitás létezik-e,
ugyanabban a kontextusban (ország, nem, korosztály, ág).

| Mutató | Érték |
|---|---|
| Pár a listán | 112 |
| Fedett alias-pár | 109 |
| **Két entitásra mutató pár** | **15** |
| Egy entitásra mutató pár | 94 |
| Szándékos kivétel (nincs alias) | 3 |

Az `Alashkert` pár (#4 a listán) már nem szerepel: a 2026-12-11-i merge után
az `Alashkert FC` áldozat `merged_into_id`-vel lezárt, nincs külön entitás.

A szabály determinisztikus, nem hasonlósági: foldolt név egyezés + azonos
kontextus + nem merge-ölt entitás.

## 2. Merge-javaslatok

Irány: a **több meccses** entitás a túlélő, a másik az áldozat. A nevek
eltérnek, ezért a merge csak `--via-alias` bizonyítékkal futhat; az áldozat
kanonikus neve reviewed aliasként a túlélőre kerül. A kontextus minden párnál
egyezik, ezért a `merge_team` őre átengedi. A duplikált meccsek előre mért
száma minden párnál **0**.

| # | Pár | Túlélő (id, meccs, ref) | Áldozat (id, meccs, ref) |
|---|---|---|---|
| 5 | Juventud Unida Univ. → Juventud Unida Universitario | **Juventud Unida Univ.** `01a25b4d-8896-7257-827d-c2712a7ea914` (50, 1) | Juventud Unida Universitario `01a20d7f-017f-7708-a329-7b14f2fd7c52` (11, 1) |
| 9 | CSKA 1948 Sofia → CSKA 1948 | **CSKA 1948 Sofia** `01a25581-732d-7354-a6ee-bfe45096e952` (22, 1) | CSKA 1948 `01a1fc04-9db0-717f-8c0e-c31260bda14f` (17, 2) |
| 24 | 1. FC Saarbrücken → Saarbrücken | **Saarbrücken** `01a1f43b-c8be-7278-8a32-438f3e270e5d` (550, 3) | 1. FC Saarbrucken `01a201f4-d78b-755f-ba11-6bd5213b3c69` (3, 1) |
| 26 | Temouchent → CR Temouchent | **Témouchent** `01a25568-591a-712e-a16b-acf19580dc72` (23, 1) | CR Temouchent `01a1f398-e56e-704f-98ae-6b9cb6176e35` (13, 3) |
| 28 | El Qanah → Al Qanah | **El Qanah** `01a24b6b-c8ea-7092-a307-dec41340b455` (28, 1) | Al Qanah `01a1f398-e4ef-74e5-b23e-10dcbf7a4b21` (2, 2) |
| 48 | Bali United → Bali United FC | **Bali United** `01a25027-c638-7367-965d-588606361d6b` (209, 3) | Bali United FC `01a1fc04-9234-7710-b049-df51ee0839ad` (12, 2) |
| 60 | C-Osaka N → C-Osaka (W) | **C-Osaka N** `01a207b9-0dcd-7499-954c-33662e0900f4` (1, 0) | C-Osaka (W) `01a1f398-e558-7356-8487-551ccbdf3e96` (0, 1) |
| 61 | Saitama N → Saitama (W) | **Saitama N** `01a207b9-0dff-77ad-ba4d-7d11a71fe235` (1, 0) | Saitama (W) `01a1f398-e559-776b-b79a-43cf367a05e8` (0, 1) |
| 62 | St. Lucia → Saint Lucia | **St. Lucia** `01a255d1-30db-75d3-a2e7-18c919e6e119` (113, 1) | Saint Lucia `01a1e8a9-88a9-7582-b47c-f1926ceec6a4` (6, 3) |
| 66 | Marsaxlokk → Marsaxlokk FC | **Marsaxlokk** `01a24a52-b0c0-7025-bd57-436da126d744` (364, 1) | Marsaxlokk FC `01a201f5-5f26-72fa-9d85-90161af2bc8c` (3, 2) |
| 86 | Murata → S.S. Murata | **Murata** `01a25b00-f16c-7211-bedf-fa81cca16b79` (425, 1) | S.S. Murata `01a201f5-71b9-70eb-8e7f-08fe889b9e3e` (4, 2) |
| 87 | Libertas → SP Libertas | **Libertas** `01a25b00-edc9-707b-a437-a299f232405c` (422, 1) | SP Libertas `01a201f5-73bb-758f-b916-6ad344e79275` (4, 2) |
| 88 | Pennarossa → SS Pennarossa | **Pennarossa** `01a25b00-ea01-7769-8aaa-1eb29e37b57c` (409, 1) | SS Pennarossa `01a201f5-7633-7225-a588-2ec127b9be1b` (4, 2) |
| 89 | Tre Penne → Tre Penne Galazzano | **Tre Penne** `01a25b76-d26d-74eb-86dd-bc351795b48c` (451, 1) | Tre Penne Galazzano `01a201f5-7506-7678-910a-039041af4574` (4, 2) |
| 95 | Chicago Fire → Chicago Fire FC | **Chicago Fire** `01a24b4f-6b85-73ad-b999-934ced1887b0` (949, 1) | Chicago Fire FC `01a1fc04-e28c-73af-b437-5548f6b5c8eb` (24, 2) |

A 60/61 párnál a `(W)` név a jobb kanonikus, de a meccs és a forrás-ref a
`N` soron van; ezeknél kézi döntés kell a túlélő névről. A többi 13 párnál a
meccsszám dönt.

**Megoldva (2026-12-12):** a két pár merge-elve, túlélő a `(W)` entitás;
bizonyíték és utóellenőrzés: `docs/decisions/2026-12-12-c-osaka-saitama-canonical.md`.

## 2.1 Végrehajtás (2026-12-12)

Mind a 15 pár merge-elve `--via-alias … --apply` jelöléssel. Minden párnál
dry-run: `lehetséges duplikált meccs: 0`; apply után: `merge utáni duplikált
meccsek: 0`. Archívum: `ops.entity_merge_archive` (15 új sor), audit:
`ops.audit_event` `team_merge` (15 sor, 2026-12-12).

Újraellenőrzés (`scripts/check-alias-two-entities.py`, 2026-12-12):

| Mutató | Előtte | Utána |
|---|---|---|
| Két entitásra mutató pár | 15 | **0** |
| `integrity-check match-refs` | 0 | 0 |
| Nem-youth duplikált csapat-entitás | — | 0 |

**Dry-run ellenőrzés (2026-12-11):** mind a 15 párra lefutott a
`merge-team` `--via-alias` dry-run, `--apply` nélkül. Mind exit 0, a merge-őr
(azonos kontextus) átengedte, és mindegyiknél `lehetséges duplikált meccs: 0`.
Adatváltozás nem történt.

## 3. Végrehajtás (páronként, jóváhagyás után)

```bash
footballctl identity merge-team \
  --from <áldozat-id> --to <túlélő-id> \
  --via-alias "<bizonyíték: alias-pár + forrás-refek>" --apply
```

A merge tranzakciós: `ops.entity_merge_archive` (teljes előtte-állapot) +
`ops.audit_event` `team_merge` sor. A visszaállítás az archívumból játszható
vissza, a `team_merge` audit rögzíti az áldozatot.

## 4. Ellenőrzés minden merge után

```bash
footballctl integrity-check match-refs        # várt: 0
```

- Aktív ref merge-ölt entitásra: 0.
- Merge utáni duplikált meccs: 0 (a javaslatoknál előre mért érték 0).
- A két név ezután ugyanarra az entitásra mutat (alias + kanonikus).

## 5. Kockázatok

- A `C-Osaka N` / `Saitama N` nevek jelentése nem bizonyított („N” utótag);
  ezeknél a merge előtt kézi ellenőrzés kell.
- A `Témouchent` / `CR Temouchent` és `El Qanah` / `Al Qanah` átírás-változat;
  a foldolt név egyezik, de a kanonikus nevet emberi döntés erősítse meg.
- A merge a jövőbeli ingest célját változtatja; a meglévő meccsek csapata a
  túlélőre kerül.
