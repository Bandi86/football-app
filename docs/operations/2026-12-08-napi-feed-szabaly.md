# A napi feed szabálya (melyik meccs kerül a listára)

Dátum: 2026-12-08 (S273)
Hatályos forrás: `rust/crates/storage/src/repositories/day.rs` (`fetch_day`),
`rust/crates/api/src/routes/day.rs`, `ops.publish_gate`.

## A szabály egy mondatban

A napi lista azokat a meccseket mutatja, amelyek a **kérés helyi napjára**
(Europe/Budapest) esnek, **nincsenek leállítva**, van rájuk **publikált
publish-gate** arra a napra, **nincs rajtuk editorial hold**, nem
**helyettesítő csapatnevű** sorok, és nem **elavult dátum-helyőrzők**.

## Szűrők sorrendben

| # | Szabály | Hol | Megjegyzés |
|---|---|---|---|
| 1 | `(kickoff_at AT TIME ZONE 'Europe/Budapest')::date = :nap` | `day.rs` | A nap **helyi**; télen 23:00 UTC-kor vált, nyáron 22:00 UTC-kor. A `window_days` (alap 0) tágítja. |
| 2 | `status <> 'canceled'` | S216 | A leállított meccs nem valós fixture. `postponed` **bent marad** (halasztva, de létezik). |
| 3 | `JOIN ops.publish_gate g ON g.match_id = m.id AND g.publish_date = (kickoff_at AT TIME ZONE tz)::date` | gate | A gate a **helyi napra** szól; enélkül a sor nem jelenik meg. |
| 4 | `g.state IN ('verified_publish','provisional_publish')` | gate | `include_all=true` (`?include=all`) esetén ez a szűrő kikapcsol. |
| 5 | `NOT EXISTS (ops.editorial_hold)` | szerkesztői | Kézi visszatartás. |
| 6 | `date_only` publikálás | 2026-12-12 (S317) | A napi feed **nem** publikál `date_only` helyőrzőt; kivétel: ha már van végeredménye (a lejátszott meccs adata nem tűnhet el). A korábbi `PLAYED_DATE_ONLY_GUARD` továbbra is véd. |
| 7 | helyettesítő csapatnév tiltása | gate | `TBD`, `4th ranked`, `5th ranked`, `to be determined`, `winner of …`, `loser of …`, `winner/loser of …` — a helyőrző sor nem valós meccs. |
| 8 | determinisztikus cross-source dedupe (S215) | `day.rs` utófeldolgozás | Feloldatlan duplikátum-párból csak egy sor kerül a listára; az adat nem íródik át. |
| 9 | `S317_unresolved_result` hold | 2026-12-12 | A forrásból nem pótolható eredményhiányos meccs nem számít nyitottnak: editorial hold + `withheld` gate; az integritás külön sorban mutatja. |

`kickoff_precision`: a `date_only` sor önmagában **nem** kerül a napi listára;
kivétel a már eredményes (lejátszott) sor, amelynek adata nem tűnhet el. A sor a
DB-ben megmarad későbbi pontosításra. A `date_only` idő placeholder (12:00Z), ezért
a nap-határ a helyi dátum alapján dől el.

## Mérés (2026-12-08)

| lépés | db |
|---|---|
| `core.match` a helyi napon, minden státusz | **146** |
| `status <> 'canceled'` | **138** |
| + gate a napra | 138 |
| + gate `verified/provisional` | 138 |
| + nincs editorial hold | 138 |
| végleges feed (`/v1/day/2026-12-08`) | **138** |

**A 147 vs 139 eltérés magyarázata:** a naiv DB-számlálás a 8 `canceled` sort is
beszámolja, a feed nem. A 8 sor mind a National League 13:00-s (időjárás miatt
leállított) fordulója — a napi feed ezeket szándékosan kihagyja. A mérés
pillanatától függően a pár **147 / 139** vagy **146 / 138** (a nap sorai a futó
ingest miatt mozognak), a delta mindkét esetben pontosan **8**.

```
-- a feed száma (a fenti szabályokkal)
SELECT count(*) FROM core.match m
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.team a ON a.id = m.away_team_id
  JOIN ops.publish_gate g ON g.match_id = m.id
    AND g.publish_date = (m.kickoff_at AT TIME ZONE 'Europe/Budapest')::date
 WHERE m.status <> 'canceled'
   AND (m.kickoff_at AT TIME ZONE 'Europe/Budapest')::date = '2026-12-08'
   AND g.state IN ('verified_publish','provisional_publish')
   AND NOT EXISTS (SELECT 1 FROM ops.editorial_hold eh WHERE eh.match_id = m.id);
```

## Teszt

`rust/crates/storage/tests/day_feed_rule.rs` — integrációs teszt a
tesztadatbázison: 9 szándékos sor (normál, canceled, editorial hold, withheld
gate, gate nélküli, elavult dátum-helyőrző, 12-08 00:30 BP határ, 12-09 00:30 BP
határ, TBD csapatnév), majd a feed **2** sort ad, és a DB-ből függetlenül
számolt érték ugyanaz.

```
cd rust && cargo test -p football-storage --test day_feed_rule
```

## 2026-12-12 kiegészítés — orphan helyőrző és név-variáns duplikátumok

Két további, determinisztikus szűrő került a `fetch_day` utánfeldolgozásába
(az adatot egyik sem írja át):

9. **Orphan `date_only` guard.** Ha egy eredmény nélküli `date_only`
   helyőrzőnek ±3 napon belül **pontosan egy** `exact` testvére van ugyanarra
   a csapatpárra — **bármely versenyben** —, a helyőrző nem jelenik meg. A
   pontos sor a saját napján marad. Batch-elt lekérdezés a nap helyőrzőire
   (`core.idx_match_pair_kickoff` index), nem korrelált `count` a fő SQL-ben.
10. **Név-alapos azonos-napos szűrés.** A `NameKey` (előre számolt fold/token)
    és egy blokkoló token-index csoportosítja a névrokon sorokat. Egy csoportból
    egy marad, de **eltérő eredmény esetén semmit nem rejt el**, és két pontos,
    eredmény nélküli sort nem von össze. Ez a megjelenítés szűrése; az
    `dedupe same-day` továbbra is csak jelez, merge nem történik.

Mérés 2026-12-12: a 12-13-i lista 204 → **191** (13 rossz napos helyőrző
elrejtve), a 12-12-i 768 → **750**, a 12-11/12-12/12-13 listán **0** pontos
névpár-duplikátum. Az integritás a 12-09…12-12 ablakban **OK — de ADATHIÁNY**
(feloldatlan cross-source 0, azonos pillanat 0). A maradék 31 azonos-napos
név-variáns pár adatszintű merge-e külön, emberi döntést igényel (eltérő
eredmények).

## Ismert korlát

- A `postponed` bent marad a listán (szándékos: a meccs létezik, csak később
  lesz). Ha a termék ezt másképp kéri, az itt dokumentált szabály módosítandó.
- A gate a **helyi napra** szól; ha a forrás átmozgatja a kickoffot más napra,
  a régi napon a sor eltűnik, az új napon megjelenik (a gate újraértékelésével).
