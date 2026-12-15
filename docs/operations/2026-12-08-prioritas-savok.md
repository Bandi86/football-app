# Verseny-prioritás sávok és az „ismeretlen” szenzor

Dátum: 2026-12-08 (S274), mérés frissítve: 2026-12-09 (S266 utóellenőrzés)
Adatforrás: `core.competition.priority`, `tier`, `core.match` (dev DB)
Kód: `rust/crates/ingest/src/competitions.rs` (kanonikus szótár),
`rust/crates/ingest/src/{research,soccerway,tipplap,fotmob}.rs` (forrás-defaultok),
`rust/crates/storage/src/repositories/competition_identity.rs` (materializer).

## A szabály

`priority`: **kisebb = előrébb**. A megjelenítés `priority`, majd ország, majd
versenynév szerint rendez; a „Kiemelt kör" szűrő `priority <= 10`
(`LeagueGroup.featured`). A `tier` csak dekoratív besorolás (0 = nemzetközi/kupa,
1 = bajnokság), a rendezésbe nem szól bele.

## Sávok (2026-12-09-i mérés, a szótár-javítás után)

| sáv | db | tier 0 | tier 1 | meccs | jelentés |
|---|---|---|---|---|---|
| 6 | 6 | 0 | 6 | 73 473 | top-5 liga + NB I (kézzel rangsorolt mag) |
| 9 | 1 | 0 | 1 | 1 963 | UEFA Konferencia-liga |
| 12 | 3 | 0 | 0 | 43 031 | másodosztályok (Championship, NB II, LaLiga 2, …) |
| 13–18 | 5 | 4 | 0 | 79 | másodosztály-variánsok, regionális ligák |
| **30** | **706** | **702** | 4 | 407 859 | **ismeretlen besorolás** (lásd lentebb) |
| 40 | 29 | 29 | 0 | 114 | kupák (kupa-név → tier 0) |
| 50 | 127 | 0 | 127 | 518 | ismert, de nem rangsorolt (soccerway-unknown, UEFA Nations League) |
| 55 | 2 | 0 | 2 | 20 | kézi kivétel |
| **60** | **313** | 2 | 309 | 475 429 | ismert, de alacsony prioritású (v1-import, tipplap default) |
| 70 | 19 | 6 | 13 | 92 | utánpótlás / női |
| 100 | 2 | 0 | 2 | 7 | oszlop-default, sosem sorolt be |

Összes meccs a méréskor: **1 002 585**. Az 5, 8 és 10 sáv **üres**.

A 2026-12-08-i (készítéskori) mérés ugyanígy: 6 → 7 db / 73 511 meccs,
9 → 1 / 1 963, 12 → 5 / 64 755, 13–18 → 9 / 37 534, 30 → 710 / 289 606,
40 → 32 / 118, 50 → 146 / 219, 55 → 2 / 20, 60 → 276 / 439 119,
70 → 19 / 92, 100 → 2 / 7. A futó ingest naponta mozgatja a sorokat, ezért a
létszám önmagában nem hiba; a lényeg változatlan: a katalógus nagy része a két
„nem rangsorolt" sávban él, nem a kiemelt körben.

A felhasználó által mért **719 / 264** ugyanez a két sáv egy korábbi pillanatban.

## Az „ismeretlen" szenzor

Nincs külön szenzor-tábla: az **ismeretlen besorolás maga a szenzor**.
A forrásadapter, ha a verseny-cím nem szerepel a kanonikus szótárban, **nem
találgat**, hanem a default sávba tesz:

- `research` → `tier 0`, `priority 30` („Ismeretlen verseny" fallback),
- `soccerway` → ismeretlen csoport → `priority 50`,
- `tipplap` → ismeretlen ligacím → a sor **kimarad** (nincs új entitás),
- kupa-név → `tier 0`, `priority 40`.

Ebből a **30-as sáv létszáma (706) az ismeretlen besorolású versenyek aránya** —
ez a lefedettségi jelző, nem hibaverdikt. Fontos olvasási szabály: a sáv
létszámát **a meccsszámmal együtt** kell nézni (407 859 meccs a 30-asban, az
összes meccs ~41%-a), különben a „706 ismeretlen verseny" katasztrofálisnak
tűnik, holott jellemzően kis volumenű, egzotikus ligákról van szó.

Ami a szenzort „elsütné" (és nem teszi): ha egy **kiemelt** verseny (top-5, NB I,
UEFA klubverseny) kerülne a 30/60-as sávba. Ez történt a BL-lel és az EL-lel
az S266 előtt, és a 2026-12-09-i mérés szerint még mindig fennáll
(BL 30, EL 60) — lásd lentebb.

## A BL 5 / EL 8 / UECL 9 igazolása

A kért értékek **megfelelnek a politikának**:

| érték | indok |
|---|---|
| **BL 5** | Egyedül a legkisebb érték → a napi lista élén; a top-5 liga (6) előtt, mert a nemzetközi főverseny a legfontosabb kör. |
| **EL 8** | A kiemelt körön belül (`<= 10`), de az összes hazai mag (6) **után**; a Konferencia-liga előtt. |
| **UECL 9** | Ugyanaz, a sor végén; a 12-es másodosztály-sáv előtt marad. |

- **Ütközés nincs**: az 5, 8, 10 sáv üres, a 6-os sáv 6 tagú (top-5 + NB I),
  ezért a sorrend egyértelmű: BL 5 → hazai mag 6 → EL 8 → UECL 9 →
  másodosztály 12/13. (A korábbi 7. tag, a `Primera División` ES 2026-12-09-én
  auditáltan a 30-as sávba került: a `La Liga` legacy duplikátuma volt.)
- **Kiemelt kör**: mindhárom bekerül (a kör 6 → 9 versenyre bővül) — ez a
  szándékolt termékviselkedés.
- **Tartósság**: a `priority` a **forrás tulajdona**; a materializer
  `priority = COALESCE($4, priority)` módon minden ingestnél felülírja
  (`competition_identity.rs`). Ezért a kézzel beállított értéket a szótárban
  (`competitions.rs` `Entry.priority`) is rögzíteni kell, különben a következő
  import visszaállítja.

### Mért állapot

| verseny | kért | 2026-12-08 | 2026-12-09 (szótár-javítás után) |
|---|---|---|---|
| Champions League | 5 | **60** (visszaállt) | **30** |
| Europa League | 8 | **60** (visszaállt) | **60** |
| Conference League | 9 | **9** ✓ | **9** ✓ |
| UEFA Champions League (duplikátum) | 5 | **30** (visszaállt) | megszűnt (entitás-merge a `Champions League`-be) |

Vagyis a **szándék helyes, a végrehajtás még nem tartós**: a 30/60-as sávban
ülő BL/EL pontosan az a jelenség, amire az „ismeretlen" szenzor való — egy
kiemelt verseny a nem rangsorolt sávban. A javítás helye a szótár, nem az SQL.

A szótár-javítás (S266) a forrásban kész van: `competitions.rs` `Entry`-k
BL 5 / EL 8 / UECL 9, teszttel
(`uefa_club_competitions_keep_their_featured_priority`). A DB-ben a 2026-12-09-i
mérés szerint **még nem látszik**, mert a futó ingest a 2026-12-07-i
`agent/bin/footballd` binárist használja, amiben a szótár még nincs benne
(`strings` → 0 találat). Amíg az agent-bináris nem épül újra, a materializer a
forrás 60/30-as értékét írja. A szenzor tehát **helyesen jelez**: ezt a két sort
a szótár-javítás után sem szabad a 30/60-as sávban látni egy újabb ingest után.

## Ellenőrző lekérdezés

```sql
SELECT priority, count(*) AS n,
       count(*) FILTER (WHERE tier = 0) AS tier0,
       sum((SELECT count(*) FROM core.match m WHERE m.competition_id = c.id)) AS meccs
  FROM core.competition c
 GROUP BY priority ORDER BY priority;

-- a szenzor: kiemelt verseny nem rangsorolt sávban?
SELECT name, priority FROM core.competition
 WHERE priority IN (30, 60)
   AND lower(name) LIKE '%champions league%';
```
