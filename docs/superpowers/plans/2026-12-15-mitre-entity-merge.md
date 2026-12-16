# 2026-12-15 — Mitre (Santiago del Estero): helyes sor és entitás-merge terv

**Státusz: VÉGREHAJTVA (2026-12-16)** — Mitre + Güemes merge, 6 duplikált fixture pár a valódi sorba olvasztva. Read-only mérés + `identity merge-team`
dry-run. Ellenőrző script: `scripts/archive/2026-12/check-2026-12-15-mitre-entity-merge.sql`
(csak SELECT).

## 1. A két 2026-10-11-i Mitre – Colón sor

| | **A sor (helyes)** | B sor (duplikátum) |
|---|---|---|
| id | `01a20dc5-78bc-77ee-8009-dde4076cdc29` | `01a25b55-1892-7418-92af-e1eddea70be7` |
| Csapatnév | Club Atlético Mitre – Colón | Mitre Santiago d. Estero – Colón |
| Forduló | **33** | nincs (NULL) |
| Kezdés (UTC) | **2026-10-11 19:00** | 2026-10-11 20:00 |
| Kezdés (Budapest) | 21:00 | 22:00 |
| Pontosság / tz | exact / Europe/Budapest | exact / UTC |
| Eredmény | 0-0 | 0-0 |
| Eredmény-forrás | research (5 selected provenance sor) | v1-import (5 selected provenance sor) |
| Kapu | verified_publish | provisional_publish (TRUST_LEVEL warning) |
| Létrehozva | 2026-11-24 | 2026-12-09 (v1 import) |

**Döntés: az A sor a helyes** (`01a20dc5-…`). Források (2026-12-15):

- FotMob: <https://www.fotmob.com/en-GB/matches/colon-vs-club-atletico-mitre/24y96oh1>
  — „Club Atlético Mitre vs Colón, Sun 11 October, 19:00 UTC, Primera Nacional Round 33", 0-0, Estadio Aurinegro.
- Wikipedia (es), Campeonato de Primera Nacional 2026, Fecha 33: Mitre (SdE) 0-0 Colón,
  11 de octubre, **16:00** helyi (UTC-3 → 19:00 UTC).
- A klub hivatalos oldala (camitre.com): „Oct 11, 2026 16:00 Atletico Mitre 0-0 Colon".
- El Litoral / TN élő közvetítés: a meccs 17:54–17:55 helyi idő szerint ért véget (16:00-s kezdéshez illik).
- Megjegyzés: az AFA arbitral-designációs listája ezen a fordulón 17:00-t írt; a
  Wikipedia, a kluboldal, az élő közvetítés és a FotMob egyaránt 16:00 helyi /
  19:00 UTC mellett szól. A 20:00 UTC (B sor) egyikkel sem egyezik, és a B sorból
  hiányzik a forduló is.

A B sor a v1-importból származó pár: ugyanaz a meccs, 1 órával eltolt kezdéssel,
forduló nélkül, `date_only`-ból származó idővel. Nem ez a kanonikus sor.

## 2. A két csapat-entitás

| | **B entitás (túlélő javaslat)** | A entitás (áldozat) |
|---|---|---|
| entitás id | `01a25b4d-8e9f-7028-b9c6-68a523475092` | `01a20d19-5fc4-75ad-bed1-df3f024f8269` |
| kanonikus név | Mitre Santiago d. Estero | Club Atlético Mitre |
| team id | `01a25b4d-8e9f-7028-b9c6-68a523475092` | `01a20d19-5fc4-75ad-bed1-df3f024f8269` |
| kontextus | AR, male, senior, senior | AR, male, senior, senior |
| meccs | **268** (2017/18 – 2026/27) | **14** (2026/27, 23–36. forduló) |
| forrás-híd | v1-import `v1t-19945` (active) | research `fm:568714` (active) |
| alias | „Mitre Santiago d. Estero" (reviewed) | „Club Atlético Mitre" (reviewed), „Mitre Santiago d. Estero" (pending) |
| szezon-statisztika | 0 | 11 |
| tabella / asset | 0 / 0 | 0 / 0 |
| létrehozva | 2026-12-09 (v1) | 2026-11-24 (research) |

Ugyanaz a klub (Club Atlético Mitre, Santiago del Estero, Estadio Aurinegro):

- mindkét entitás kizárólag a Primera Nacional [AR]-ban szerepel, azonos
  kontextusban (AR, férfi, senior);
- 2026/27-ben **6 közös meccs** párja egyezik (ellenfél, irány, eredmény):

| # | A sor (round, UTC) | B sor (UTC) | eredmény | azonos UTC-nap | azonos szezon | azonos ellenfél-entitás |
|---|---|---|---|---|---|---|
| 1 | r23 `01a21322-…` 08-02 18:00 | `01a25b54-84cc-…` 08-01 12:00 | 0-2 | nem | nem | igen (Ciudad de Bolivar) |
| 2 | r25 `01a212f2-…` 08-15 19:00 | `01a25b54-aaa4-…` 08-15 12:00 | 1-1 | igen | nem | **nem** (Atlético Güemes vs Güemes) |
| 3 | r26 `01a212c8-…` 08-21 22:00 | `01a25b54-b5a8-…` 08-22 12:00 | 4-0 | nem | igen | igen (Deportivo Madryn) |
| 4 | r27 `01a21295-…` 08-30 18:00 | `01a25b54-c916-…` 08-29 12:00 | 2-2 | nem | igen | igen (Central Norte) |
| 5 | r28 `01a21276-…` 09-04 23:00 | `01a25b54-cfee-…` 09-05 12:00 | 0-0 | nem | igen | igen (Ferro Carril Oeste) |
| 6 | r33 `01a20dc5-…` 10-11 19:00 | `01a25b55-1892-…` 10-11 20:00 | 0-0 | igen | igen | igen (Colón) |

- A B entitáson a 2026-12-09-i import mellett megjelent egy **pending** alias
  „Mitre Santiago d. Estero" az A entitáson is – ez is ugyanerre a névtalálatra
  utal.
- Más „Mitre" entitások nem téveszthetők össze: Villa Mitre (97 meccs, Federal A /
  Copa Argentina), CA Bartolome Mitre (9), Bartolomé Mitre (50), Mitre de Salta
  (18, Torneo Regional Federal Amateur).

## 3. Javasolt merge (irány, parancs, számok)

**Irány:** túlélő = B (`01a25b4d-…`, Mitre Santiago d. Estero, 268 meccs,
történeti sor), áldozat = A (`01a20d19-5fc4-…`, Club Atlético Mitre, 14 meccs).
A név eltér, ezért `--via-alias` kell (az áldozat neve reviewed alias lesz a
túlélőn; a kontextus-egyezés adott).

Dry-run (futott, írás nélkül):

```
footballctl identity merge-team \
  --to 01a25b4d-8e9f-7028-b9c6-68a523475092 \
  --from 01a20d19-5fc4-75ad-bed1-df3f024f8269 \
  --via-alias "FotMob 568714 Club Atlético Mitre (Santiago del Estero) = v1 Mitre Santiago d. Estero; 6 közös 2026/27 Primera Nacional meccs azonos ellenféllel és eredménnyel (r23/25/26/27/28/33)"
```

Mért előnézet: `meccsek: 14 | lehetséges duplikált meccs: 0 | alias: 2 | ref: 1 |
tabella: 0 | szezon-stat: 11 | asset: 0`.

- A „lehetséges duplikált meccs: 0" csak a **pontos** kickoff-egyezést nézi; a 6
  valódi fixture-pár a 2. táblázatban látható (mind a hat B oldali sor `date_only`
  vagy eltolt időpont, ezért nem pontos egyezés).
- A folyamat a `merge_team_impl`: `ops.entity_merge_archive` archív sor (a teljes
  áldozat-entitás, team, aliasok, refek, `match_ids` JSON) → meccsek átmozgatása →
  standing / szezon-stat / asset / aliasok / refek átmozgatása → áldozat team-sor
  törlése → áldozat `merged_into_id` jelölés → `ops.audit_event` `team_merge`.
  Mindez egy tranzakcióban.

### Lépések

1. **Jóváhagyás** (ez a doksi): irány és `--via-alias` bizonyíték-szöveg.
2. **Merge** (fentebbi parancs `--apply`-jal).
3. **Ellenőrzés**:
   - B entitás meccsszáma 268 → **282**; A entitás `merged_into_id` beállítva,
     team-sor nincs; `identity duplicates`-ben a pár nem jelenik meg (a nevek
     eltérnek, ezért eddig sem látta);
   - B-n 2 ref: `v1t-19945` (v1-import) és `fm:568714` (research);
   - B-n 3 alias: „Mitre Santiago d. Estero" reviewed, „Club Atlético Mitre"
     reviewed (via-alias + átmozgatott), „Mitre Santiago d. Estero" pending (átmozgatott);
   - 11 `fact.season_team_stats` sor A → B (ütközés nincs, B-nek 0 volt);
   - audit: 1 `team_merge` esemény (subject = B entitás), `detail->>duplicate_entity_id` = A;
   - `ops.entity_merge_archive`: 1 új sor, `payload->'match_ids'` 14 id;
   - meccsszám összesen változatlan (nem nő, nem csökken).

## 4. A merge utáni nyitott következmények (külön szeletek)

A merge önmagában nem tünteti el a 6 duplikált fixture-párt (mindkét oldal más team id-val volt, most közös team id lesz). A párok a 2. táblázat szerint:
**túlélő mindig az A sor** (fordulóval, exact idővel, research forrással,
verified_publish kapuval), **áldozat a B sor** (v1, `date_only`, forduló nélkül,
provisional).

1. **Güemes entitás-pár (külön döntés kell):** a r25 B sora „Güemes"
   (`01a2507d-95c9-70f1-bc31-a70276a981d7`, 213 meccs, v1) ellenfelet használ, az
   A sor „Atlético Güemes"-t (`01a20d19-6236-76a2-a73c-e08d1e4c6f97`, 15 meccs,
   research). A r25 pár csak a Güemes-entitások merge-e után lesz látható párként.
2. **6 duplikátum-pár rendezése:**
   - 2 pár azonos UTC-napon (r25, r33) → `footballctl dedupe fixtures --from 2026-08-15 --to 2026-10-11 --apply`
     (a r25 csak a Güemes merge után);
   - 4 pár külön UTC-napon (r23, r26, r27, r28) → `dedupe fixtures` nem látja;
     `footballctl dedupe pair --survivor <A> --duplicate <B> --note "<bizonyíték>"`
     (kézi, ellenőrzött pár; az archívumba kerül).
3. **Rossz szezon 5 B soron:** a B 2026/27-es sorai közül 5 a LaLiga 2 2026/27
   szezonjában (`01a1e933-6b8a-771b-ad14-028c852c8904`) van (júl 11, júl 18,
   júl 25, aug 1, aug 15) – ugyanaz a season-mapping hiba, mint a Segunda
   División [UY]-nál. A duplikátum-takarítás után maradó 3 sor (júl 11/18/25)
   szezonját a Primera Nacional 2026/27 szezonjára
   (`01a1fa06-171a-7657-b300-a524fe3e2b8a`) kell állítani, külön auditált scripttel.
4. **A 3 B-sor forduló nélkül** (júl 11, júl 18, júl 25) fordulócímkéje pótolható
   (várhatóan 20–22; a szomszédos A sorok r23-tól indulnak) – külön, forrásellenőrzéssel.

## 5. Kockázat és visszaállás

- Az entitás-merge nem scripttel visszafordítható: az áldozat team-sora törlődik,
  az entitás `merged_into_id` lenyomat marad. A visszaállítás kézi újraépítés az
  `ops.entity_merge_archive` payloadból (entity, team, aliasok, refek, 14
  `match_ids`), plusz a 14 meccs `home_team_id`/`away_team_id` visszaírása az
  archív `match_ids` alapján. Ezért a merge csak jóváhagyás után, külön lépésként
  fusson.
- A merge után a csapat neve „Mitre Santiago d. Estero" marad (B); a „Club
  Atlético Mitre" név reviewed aliasként érdemes el.
- A fenti 2. pont (6 pár) nélkül a Colón 2026-10-11-i meccse a túlélő oldalon
  duplikáltan látszódna (a B sor a duplikátum).
- A r25 pár ellenfelének két entitása (Güemes) külön döntés; a merge-őr ott is
  `--via-alias`-t fog kérni (eltérő név: „Atlético Güemes" vs „Güemes").

## 6. Nem ellenőrzött / nyitott

- A 6 pár közül csak a r33 (2026-10-11) időpontja van webes forrással igazolva
  (19:00 UTC). A r23/25/26/27/28 A-oldali időpontjai a research-forrásból
  (FotMob) származnak; a dedupe `pair` lépések előtt érdemes legalább 1 külső
  forrással ellenőrizni (különösen: r25 aug 15, r26 aug 21, r27 aug 30, r28
  szept 4).
- A merge `--via-alias` bizonyíték-szövege a fenti mérésen alapul, a v1
  `team_aliases` táblát nem olvastam ki (a v1 adatbázis read-only referencia).
- A merge-t követő `reverify` / `identity duplicates` / `integrity` futás
  változásai még nincsenek mérve (a merge még nem történt meg).

## 7. Következő döntési pontok

1. Jóváhagyod-e az entitás-merge-et a fenti irányban (`--to 01a25b4d-… --from
   01a20d19-5fc4-… --via-alias …`) — most egyedül, a 6 pár takarítása nélkül?
2. A 6 duplikátum-pár rendezése együtt menjen a merge után (Güemes merge + 2
   fixtures + 4 pair), vagy külön szeletként?
3. A Güemes entitás-párnál is a több meccses v1-entitás legyen a túlélő?
