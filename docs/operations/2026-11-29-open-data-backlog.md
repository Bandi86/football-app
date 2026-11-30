# 2026-11-29 — Nyitott adathátralék (P2-8)

Ez a jelentés a 2026-11-29-i mérés eredménye. **Nem tartalmaz adatírást**:
a cél a sorrend és a bizonyíték, nem a tömeges javítás. Minden szám a dev
adatbázisból, read-only lekérdezéssel készült.

## 1. Lejárt, de nyitott meccsek

Státusz `scheduled`/`confirmed`/`live`, a kezdés több mint 3 órával ezelőtt:

| Státusz | Darab |
|---|---|
| `scheduled` | 177 |
| `live` | 28 |
| **Összesen** | **205** |

Legérintettebb versenyek: Persha Liga 19, Premier League 16, J3 League 8,
Cup 8, J2 League 8, K League 2 6, Championnat: Division 1 6,
Friendly International 5.

Értelmezés: ezek a sorok a napi listán „nyitott” állapotban maradnak, miközben
a kezdés már elmúlt. A 28 `live` sor a lista `isLiveNow` szabálya miatt nem
„ÉLŐ”-t, hanem „Eredmény várható” jelzést kap (S130), tehát nem hazudik, de a
státusz forrás-oldalon elavult.

Javasolt sorrend:

1. Versenyenkénti forrás-ellenőrzés (Persha Liga, Premier League): a forrás
   ad-e egyáltalán eredményt, vagy a meccs elmaradt/halasztva van.
2. A `postponed`/`canceled` státusz revertálása, ha a forrás azt mondja.
3. Csak ezután eredmény-pótlás; a státusz és az eredmény együtt mozogjon
   (S90 szabály).

## 2. Függő identitás-review

| Ok | Darab | Első | Utolsó |
|---|---|---|---|
| `no_exact_match` | 2 663 | 2026-11-25 | 2026-11-29 |
| `fuzzy_candidate` | 207 | 2026-11-24 | 2026-11-29 |
| `multiple_candidates` | 24 | 2026-11-24 | 2026-11-27 |
| **Összesen** | **2 894** | | |

Értelmezés: a `no_exact_match` a legnagyobb, de jellemzően alacsony kockázatú
(új csapat/verseny a forrásban). A `multiple_candidates` a legdrágább: itt
több kanonikus jelölt közül kell választani, és a téves összevonás
visszafordíthatatlan adatvesztés lehet.

Javasolt sorrend:

1. `multiple_candidates` (24) — kézi döntés, mert itt a tévedés drága.
2. `fuzzy_candidate` (207) — mintaellenőrzés, majd alias-jóváhagyás.
3. `no_exact_match` (2 663) — forrásonként csoportosítva; a tömeges
   „létrehozás” csak akkor, ha a forrás megbízhatósága indokolja.

## 3. Withheld publikációs kapu

| Blocker | Darab |
|---|---|
| `MATERIAL_SOURCE_CONFLICT` | 4 |
| `FOREIGN_TEAMS_DOMESTIC_COMPETITION` | 3 |
| `DUPLICATE_NATURAL_KEY` | 1 |
| **Összesen** | **8** |

Értelmezés: a 8 withheld szándékosan nem jelenik meg ellenőrzöttként. A
`DUPLICATE_NATURAL_KEY` egyedi eset; a `MATERIAL_SOURCE_CONFLICT` forrás-
összehangolást igényel; a `FOREIGN_TEAMS_DOMESTIC_COMPETITION` valószínűleg
verseny-ország hiba, nem meccshiba.

Javasolt sorrend: duplikátum → verseny-ország → anyagi konfliktus.

## 4. Amit ez a jelentés nem tartalmaz

- Nem módosított státuszt, eredményt, identitást vagy gate-et.
- Nem hozott létre új kanonikus sort.
- A `competition_timezone='UTC'` (95 241 meccs / 133 verseny) külön adat-
  szelet; a `date_only` soroknál nincs megjelenítési hatása, ezért itt nem
  szerepel tételként.

## 5. Lekérdezések

```sql
-- lejárt, nyitott meccsek
select status, count(*) from core.match
where status in ('scheduled','confirmed','live')
  and kickoff_at < now() - interval '3 hours'
group by 1 order by 2 desc;

-- review okok szerint
select reason, count(*) from identity.review_queue
where status = 'pending' group by 1 order by 2 desc;

-- withheld okok szerint
select jsonb_array_elements_text(blockers) as blocker, count(*)
from ops.publish_gate where state = 'withheld'
group by 1 order by 2 desc;
```
