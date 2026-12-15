# Primera Federación 2026/27 csapat- és duplikátumtisztítás (2026-12-15)

## Kiinduló állapot

A spanyol Primera Federación 2026/27 szezon 53 csapatot és 669 aktív meccset
mutatott; a valós szerkezet 40 csapat (két 20 csapatos csoport) és teljes
double round-robin esetén 760 meccs lenne. A problémát elsősorban a
több forrásból származó eltérő csapat-entitások és a csoport-versenyekkel
párhuzamosan létrejött duplikátumok okozták.

## Változások (auditált adatrendezés, kódváltozás nélkül)

### Csapat-entitás merge-ek (7 merge)

- Leonesa → Cultural Leonesa
- Real Avilés CF → Real Avilés
- Real Aviles Industrial → Real Avilés
- Real Madrid B → Real Madrid Castilla
- Ath Madrid B → Atlético Madrileño
- CE Europa → Europa
- Gimnàstic → Gimnàstic Tarragona

(Murcia → Real Murcia nem lett merge-elve: 158 lehetséges történelmi
duplikátum miatt csak a 2026/27-es meccs lett átkötve.)

### Meccsek átkötése (98 meccs)

Az ops.audit_20261215_primera_fed_team_relink tábla szerint 94 + 4 meccs
csapata lett átkötve a Primera Federación 2026/27 szezonban:

- La Coruna első csapat ID → RC Deportivo Fabril (17 meccs)
- Real Madrid első csapat ID → Real Madrid Castilla (9)
- Villarreal első csapat ID → Villarreal B (10)
- Águilas Doradas (CO) → CDA Aguilas FC (ES) (29)
- Unión (AR) → Real Unión (ES) (25)
- Extremadura UD → CD Extremadura 1924 (8 + 4 a group merge utáni körből)
- Murcia → Real Murcia (1)

### Csoportversenyek és duplikátumok

- Primera Division RFEF: Group 1 (56 meccs) és Group 2 (48 meccs)
  beolvasztva a Primera Federación fő versenybe.
- duplicates-resolve --apply a 2026-07-01…2027-06-30 tartományban:
  31 placeholder duplikátum leállítása (főleg date_only main sorok az exact
  group sorok mellett).
- Azonos hazai-vendég pár szerinti szezon-duplikátumok: 35 további sor
  leállítása (ops.audit_20261215_primera_fed_dup_pair; győztes: eredmény >
  finished > exact > round_label > forrás-ref > korábbi időpont).

## Eredmény és ellenőrzés

- Primera Federación 2026/27: **40 csapat** (53 → 40).
- Aktív meccsek: **707** (319 finished, 387 scheduled, 1 postponed);
  ebből 43 pár egyszeri, 332 pár kétszeri találkozó, 3+ találkozó nincs.
- A teljes 760-as double round-robinhoz képest **53 fixture adathiány**
  maradt (a forrásban nincs meg; a csapatkör és a meglévő meccsek rendben).
- Globális duplicates-resolve dry-run: **0** placeholder duplikátum.

## Visszaállítás

- Csapat-merge-ek: ops.entity_merge_archive + team_merge audit események.
- Meccs-átkötések: ops.audit_20261215_primera_fed_team_relink (old_home /
  old_away / new_home / new_away).
- Duplikátum-leállítások: ops.audit_20261215_primera_fed_dup_pair és a
  duplicate_fixture_cancel audit események (old_status, winner_id).
- A Group 1/2 verseny-merge-ek: ops.entity_merge_archive payload és
  competition_merge audit események (Group 1/2 entitás, szezonok, aliasok,
  refek, meccs-azonosítók).

## Ismert maradékok

- A 53 hiányzó 2026/27 fixture forrásból pótolandó.
- Murcia → Real Murcia történelmi entitás-merge nyitott (158 lehetséges
  duplikátum miatt tudatosan elhalasztva).
- A többi spanyol alsóbb osztály (Segunda Federación csoportok, Tercera)
  és a competition.id nélküli név-ütközések maradékai továbbra is külön
  szeletet igényelnek.
