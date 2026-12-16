# C-lista: 18 azonos szezonú duplikátum-gyanú — forrás-elemzés és kezelési terv (2026-12-13)

**Állapot: elemzés + dry-run. Adat nem változott.**

Mérés: `scripts/archive/2026-12/check-2026-12-13-c-list-same-season-duplicates.sql` (csak
olvasás, `ROLLBACK`).

---

## 1. Mért állapot

| Mutató | Érték |
|---|---|
| Azonos szezon + azonos pár + azonos hazai-vendég állás | **18 csoport** |
| Érintett sor | **39** |
| **Valódi import-duplikátum** | **0** |
| Szezon-határ gyanú | **1** sor |
| Rendes visszavágó / második kör | **38** sor |

A csoportok megoszlása:

| Csapat | Csoport |
|---|---|
| Al Ansar (LB) | 12 |
| Police United | 2 |
| Villa Dalmine | 4 |

## 2. Bizonyíték: miért nincs import-duplikátum

1. **Minden sor külön forrás-azonosító.** A 39 sor mindegyike `v1-import`
   ref, `exact_external_id` módszerrel, és **nincs ismétlődő** azonosító
   (ellenőrzés: a script 3. pontja, 0 sor). Két külön v1-azonosító két külön
   forrás-meccs.
2. **A dátumok hónapokra esnek, az eredmények eltérnek.** Pl. Al Ansar –
   Al Akhaa 2016/17: 2016-12-06 `1:0` és 2017-01-22 `1:5`.
3. **Webes ellenőrzés, Villa Dalmine:**
   - 2015-04-12, Independiente Rivadavia 1–0 Villa Dálmine = Primera B
     Nacional 2015, 10. forduló;
   - 2016-01-31, Independiente Rivadavia 0–0 Villa Dálmine = Primera B
     Nacional **2016**, **1. forduló**.
   Forrás: [Wikipedia: Primera B Nacional 2015](https://es.wikipedia.org/wiki/Primera_B_Nacional_2015),
   [Wikipedia: Primera B Nacional 2016](https://es.wikipedia.org/wiki/Campeonato_de_Primera_B_Nacional_2016),
   [Global Sports Archive 2016-01-31](https://globalsportsarchive.com/en/soccer/match/2016-01-31/cs-independiente-rivadavia-vs-club-villa-dalmine/573203),
   [Villa Dálmine: Temporada 2016](http://www.elviola.com.ar/2016/06/temporada-2016.html).
4. **Thai League 2007: dupla kör.** 16 csapat, csapatonként 30 meccs, tehát
   minden pár kétszer játszik. Forrás:
   [2007 Thailand Premier League](https://en.wikipedia.org/wiki/Thai_Premier_League_2007),
   [RSSSF Thailand 2007](https://rsssf.org/tablest/thai07.html).

**Következtetés:** a 18 csoport nem import-duplikátum, hanem visszavágó vagy
második szakasz. Egy sor szezon-címkéje hibás, egy másiknál a hazai-vendég
állás gyanús.

## 3. A két javítási jelölt

### 3.1. Villa Dalmine, 2016-01-31 — rossz szezon

- Meccs: `01a2458c-65f5-770b-a09b-0a4cd008abb7`, most a `2015` szezonban
  (`01a2458c-4f3e-766c-8555-56f515209e8b`).
- A forrás payload maga is `season: "2015"`-öt mond, tehát nem DB-hiba, hanem
  **forrás-címke hiba**. A valóság: Primera B Nacional 2016, 1. forduló.
- Cél szezon: `2016` (`01a24b79-3f3c-7755-b0a5-c0316644a52a`).
- Javaslat: szezon-áthelyezés, auditálva. A meccs azonosítója nem változik,
  így a forrás-ref és az eredmény is marad.

### 3.2. Police United, 2007-04-21 — hazai-vendég állás gyanús

- Meccs: `01a24bf2-65a3-70ac-afda-c176373e8e2f`, `Police United – Chonburi`
  `0:0`. Ugyanabban a szezonban a másik sor
  (`01a24bf2-7e66-7589-a46c-cd692bbf2a1a`) szintén `Police United – Chonburi`,
  `0:2`.
- A 2007-es tabella szerint **Chonburi otthon 0–0**, **Police otthon 0–2**
  Chonburi ellen. Tehát a 2007-04-21-i sor valószínűleg fordítva van rögzítve
  (`Chonburi – Police United 0:0`).
- Nyers payload ellenőrzés (megtörtént): a `v1-1638063` egyetlen forrás-sor
  (`2007-04-21`, `0:0`), ket capture-rel; a `v1-1070223` a másik sor
  (`2007-11-13`, `0:2`). Tehát **nem** duplikátum, hanem két külön fixture.
  A payload `home`/`away` mezője üres, ezért az állás-irány a payloadból nem
  dönthető el.
- Javaslat: **forrás-oldali ellenőrzés** (v1 meccs-oldal), és csak utána
  állás-csere, auditálva.

### 3.3. Nem javaslok változtatást

- A 38 többi sor: rendes visszavágó / második szakasz. Különösen az Al Ansar
  2024/25 hárommeccses csoportjai: a libanoni bajnokságban a második szakasz
  miatt három találkozó is lehet.
- Villa Dalmine 2021-10-09: a DB-ben a `2021` szezon csak 2021-11-01-től indul,
  ezért került a `2020/21`-be. Ez **szezon-modell** kérdés (két címke ugyanarra
  a bajnokságra), nem meccs-duplikátum.

## 4. Kezelési terv (auditált, idempotens)

### 4.1. Lépések

1. **Szezon-áthelyezés** (1 sor): `core.match.season_id` 2015 → 2016, csak ha
   a mostani érték a régi, és a meccs `kickoff_at` 2016-01-31.
   Audit: `action='match_season_correction'`, `policy='c-list-dup-2026-12-13'`,
   detail: `from_season_id`, `to_season_id`, `old_row`, `evidence`.
2. **Állás-ellenőrzés** (1 sor, csak bizonyíték után): ha a forrás
   `Chonburi – Police United 0:0`, akkor `home_team_id`/`away_team_id` csere.
   Audit: `action='match_side_correction'`, ugyanaz a policy.
3. **Utóellenőrzés:** a 18 csoport újrafuttatása; elvárt: 0 import-duplikátum,
   0 szezon-határ gyanú, a 2007-es pár állása a forrással egyezik.

### 4.2. Idempotencia

- Minden UPDATE feltételes a mostani értékre (`WHERE season_id = régi`,
  `WHERE home_team_id = régi`). Második futás: 0 UPDATE, 0 audit.
- A dry-run alapból fut (`-v apply=true` nélkül `ROLLBACK`), a minta a
  `scripts/archive/2026-12/corrections-2026-12-13-c-list-match-rewrite.sql` szerint.

### 4.3. Gate

A szezon nem része a gate-számításnak (a `publish_date` a kickoffból jön),
ezért itt **nem kell** reverify. Az állás-csere viszont érinti a meccset:
utána a 2007-04-21-i napra `footballctl reverify --from 2007-04-21 --to 2007-04-21`
kötelező.

## 5. Dry-run eredmény (lefutott)

```
csoportok: 18   sorok: 39
import_duplikatum: 0
szezon_hatar: 1     (Villa Dalmine, 2016-01-31, v1-1845966)
rendes_visszavago: 38
forras-azonosito tobbszor: 0
```

## 6. Visszaállítás

- A szezon-áthelyezés auditja `from_season_id`-t tartalmaz → visszaírás abból.
- Az állás-csere auditja `old_row`-t tartalmaz → a teljes korábbi sor
  visszaállítható.
- Visszaállítás után a 2007-04-21-i napra újra reverify kell.

## 7. Nem ellenőrzött

- A Police United 2007-04-21-i sor nyers payloadjában nincs csapatnév
  (`home`/`away` üres), ezért az állás-csere iránya forrás-oldali ellenőrzést
  igényel; a javaslat iránya a 2007-es tabella alapján Chonburi otthon.
- Az Al Ansar 12 csoportjából csak a mintát ellenőriztem weben, a többit a
  forrás-azonosítók egyedisége alapján sorolom „rendes visszavágó”-nak.
- A libanoni 2024/25 második szakasz fordulószáma nincs ellenőrizve.

## 8. Következő döntési pont

1. Jóváhagyod a szezon-áthelyezést (Villa Dalmine, 2016-01-31 → 2016)?
2. Megnyissam-e a v1-1638063 nyers payloadot az állás-csere eldöntéséhez?
