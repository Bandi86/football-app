# C-lista: a 6 withheld meccs átírása — terv (2026-12-13)

**Állapot:** terv, adat nem változott.
**Hatókör (2026-12-13-i döntés):** a C-lista által okozott **6 most withheld
meccs** meccs-átírása, plusz az ehhez szükséges ország-javítás.
**Nem része:** a másik 84 withheld meccs (más hibaosztály), a C-lista
ország nélküli meccseinek teljes átmozgatása, entitás-merge, új entitások.

---

## 1. Kiinduló állapot (mért)

Mérés: `scripts/archive/2026-12/check-2026-12-13-c-list-withheld.sql` (csak olvasás).

| Mérce | Érték |
|---|---|
| `withheld` meccs összesen | 3 764 |
| ebből `FOREIGN_TEAMS_DOMESTIC_COMPETITION` blokkolóval | **90** |
| ebből C-lista csapat érintett | **6** |

A 6 meccs mind a `First Division League [SA]` versenyben van, és mind az
`Al-Najma` (BH) entitáson áll:

| Nap | Hazai | Vendég | Blokkoló oldal |
|---|---|---|---|
| 2010-10-27 | Al-Najma (BH) | Al Ansar (SA) | mindkettő |
| 2011-02-24 | Al Ansar (SA) | Al-Najma (BH) | mindkettő |
| 2012-09-13 | Al-Najma (BH) | Al Ansar (SA) | mindkettő |
| 2013-01-23 | Al Ansar (SA) | Al-Najma (BH) | mindkettő |
| 2023-09-01 | Al Taraji (PS) | Al-Najma (BH) | mindkettő |
| 2024-02-13 | Al-Najma (BH) | Al Taraji (PS) | mindkettő |

### 1.1. A kiinduló számok korrekciója

A 2026-12-11-i terv 5.3/10.3 pontja **29** maradék meccset és **39** érintett
meccset említett (Al Ansar 34, Al Najma 2, Al Shorta 2, Police United 1,
Villa Dalmine 1). Ez a szám ma **nem áll fenn**:

- Az Al Ansar országcseréje 2026-12-12-én lefutott
  (`policy='team-country-al-ansar-swap-2026-12-12'`, 2 audit-sor), ezért a
  két Al Ansar entitás országa már helyes: `…30f8` = SA, `…98a2` = LB.
- Al Shorta, Police United és Villa Dalmine meccsei ma nem withheld
  állapotúak.
- A maradék egyetlen valódi blokkoló a **Bahreini Al-Najma** entitás a szaúdi
  bajnokságban, és két esetben az **Al Taraji** rossz országa (PS).

### 1.2. Országok most (csapat-szint)

| Entitás | `core.team.country_id` | Döntés szerinti helyes |
|---|---|---|
| Al Ansar `01a1fdc9-30f8-…` | SA | SA ✔ |
| Al Ansar `01a259cc-98a2-…` | LB | LB ✔ |
| Al Najma `01a1fc04-fc3b-…` | SA | SA ✔ |
| Al-Najma `01a22601-ab38-…` | BH | BH ✔ |
| Al Shorta `01a1f823-93a4-…` | IQ | IQ ✔ |
| Police United `01a24b7b-7449-…` | TH | TH ✔ |
| Villa Dalmine `01a1fa06-1849-…` | AR | AR ✔ |
| **Al Taraji `01a2644a-380f-…`** | **PS** | **SA** (javítandó) |

Megjegyzés: a `core.entity.country_id` csapatoknál **nem** használt mező
(27 870 csapat-entitásból 2 kitöltött); a csapat országa a `core.team` soron
él. Ezért itt nincs entitás-oldali országírás, csak a `core.team` sor.

## 2. Bizonyíték

- **Al-Najma (Unaizah, Szaúd-Arábia)** a szaúdi First Division tagja volt
  2010–11-ben (16., kiesett) és 2012–13-ban (15., kiesett); 2011–12-ben a
  Second Division győztese. Forrás:
  [RSSSF 2010/11](https://www.rsssf.org/tabless/sau2011.html),
  [RSSSF 2012/13](https://www.rsssf.org/tabless/sau2013.html),
  [2011–12 Saudi Second Division](https://en.wikipedia.org/wiki/2011%E2%80%9312_Saudi_Second_Division),
  [Al-Najma SC (Saudi Arabia)](https://en.wikipedia.org/wiki/Al-Najma_SC_(Saudi_Arabia)).
  → A 2010–2013-as `First Division League [SA]` meccsek a **szaúdi**
  Al-Najmáé, nem a bahreinié.
- **A bahreini Al-Najma** (Manama) külön klub, a Bahraini Premier League-ben
  játszik: [Al-Najma SC (Bahrain)](https://en.wikipedia.org/wiki/Al-Najma_SC_(Bahrain)).
- **Al Ansar (Medina)** szintén szaúdi: 2010–11-ben 2. (feljutott), 2012–13-ban
  9. a First Divisionban (RSSSF-táblák fent).
- **Al-Taraji** szaúdi klub (Qatif, Second Division):
  [Wikipedia](https://en.wikipedia.org/wiki/Al-Taraji_Club),
  [SAFF](https://www.saff.com.sa/en/team.php?id=93).

## 3. Végrehajtás (3 lépés, egyenként auditálva)

### 3.1. A lépés — Al Taraji országa: PS → SA

- Hatókör: `core.team.country_id` 1 sor + `ops.audit_event` 1 sor.
- Őr: csak akkor ír, ha a mostani ország `PS`.
- Audit: `action='team_country_correction'`,
  `policy='c-list-match-rewrite-2026-12-13'`, `old_row`, `from/to_country_id`,
  `evidence='SAFF + Wikipedia: Al-Taraji szaúdi klub (Qatif), Second Division'`.

### 3.2. B lépés — a 6 meccs Al-Najma oldalának átírása

- Cél: `01a22601-ab38-70af-9fd9-1429e3ade6ba` (Al-Najma, BH) →
  `01a1fc04-fc3b-7395-a9b9-d1b699c38ec1` (Al Najma, SA).
- Érintett sor: `core.match.home_team_id` vagy `away_team_id` a 6 meccsen.
- Őr soronként: a meccs kickoff-dátuma a listán van; a mostani oldal pontosan
  `ab38`; a cél csapat sora létezik (`fc3b`), és nincs merge-ölve.
- Audit meccsenként: `action='match_team_repoint'`, `subject_kind='match'`,
  `subject_id=match_id`, detail: `side` (`home`/`away`), `from_team_id`,
  `to_team_id`, `old_row`, `policy`, `evidence`.

```sql
-- vázlat (a végrehajtó scriptbe kerül, dry-run alapból)
CREATE TEMP TABLE repaint (match_id uuid, side text, from_team uuid, to_team uuid);
INSERT INTO repaint VALUES
  ('01a2644b-5e27-764f-a535-1b305b3e3a38','home','01a22601-ab38-70af-9fd9-1429e3ade6ba','01a1fc04-fc3b-7395-a9b9-d1b699c38ec1'),
  ('01a2644b-9758-7188-9cdb-a5e78efe936a','away','01a22601-ab38-70af-9fd9-1429e3ade6ba','01a1fc04-fc3b-7395-a9b9-d1b699c38ec1'),
  ('01a2644c-8da3-74c1-951f-56f64416b471','home','01a22601-ab38-70af-9fd9-1429e3ade6ba','01a1fc04-fc3b-7395-a9b9-d1b699c38ec1'),
  ('01a2644c-d462-705e-a1fd-52790cf63e25','away','01a22601-ab38-70af-9fd9-1429e3ade6ba','01a1fc04-fc3b-7395-a9b9-d1b699c38ec1'),
  ('01a26452-4eb1-74c2-a866-704cca22e6be','away','01a22601-ab38-70af-9fd9-1429e3ade6ba','01a1fc04-fc3b-7395-a9b9-d1b699c38ec1'),
  ('01a26452-76c5-76ac-81b0-3561a1adcd36','home','01a22601-ab38-70af-9fd9-1429e3ade6ba','01a1fc04-fc3b-7395-a9b9-d1b699c38ec1');
-- UPDATE core.match SET home_team_id = … WHERE id = … AND home_team_id = …;
-- UPDATE core.match SET away_team_id = … WHERE id = … AND away_team_id = …;
```

Miért nem elég az ország: a bhreini Al-Najma országa helyes (BH), a hiba a
meccs hozzárendelésében van. Ha csak az országot írnánk, a bahreini klub
maradna a szaúdi ligában.

### 3.3. C lépés — újraellenőrzés (gate újraszámítás)

A gate állapot derivált adat: a meccs adatának változása után újra kell
számolni. Eszköz: `footballctl reverify` (nap-tartomány).

```bash
for d in 2010-10-27 2011-02-24 2012-09-13 2013-01-23 2023-09-01 2024-02-13; do
  (cd rust && cargo run -q -p footballctl --bin footballctl -- \
     reverify --from "$d" --to "$d")
done
```

A teljes, apply utáni lánc (írás → reverify → ellenőrzés) az **5.1** pontban
van, a futó ellenőrzéssel együtt.

Megjegyzés: a parancs az adott **nap összes** meccsét újraellenőrzi, nem csak
a 6 érintettet. Ez idempotens, de a napi gate-sorokat is újraírja.

## 4. Elvárt eredmény (szimuláció, mért)

A `scripts/archive/2026-12/check-2026-12-13-c-list-withheld.sql` 3–4. pontja a terv utáni
állapotot számolja:

| Mérce | Most | Terv után |
|---|---|---|
| C-lista miatt blokkolt meccs | 6 | **0** |
| `withheld` + FOREIGN blokkoló | 90 | **84** |
| Ebből Al Taraji érintett | 2 | 0 |

A 84 maradó meccs más hibaosztály (főleg ország nélküli csapatok nemzeti
bajnokságban: Balzers 16, Eschen/Mauren 16, Toronto II 11, Penn 10, …).

## 5. Apply utáni újramérés — kötelező lépés

A `ops.publish_gate` **nem** számolja újra magát: a csapat-ország és a
meccs-oldal írása csak a `reverify` után jelenik meg a gate sorokon. Ezért a
végrehajtás három parancsból áll; a harmadik a kapu, és hibánál **nem 0** a
kilépési kódja, így a lépés nem lehet „csendben zöld”.

### 5.1. Pontos parancsok

```bash
cd /Users/susleczandras/Documents/Code/football-app-v2
set -a && . ./.env && set +a

# 1) Írás (jóváhagyás után; lásd 3. pont, a script ott készül el)
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -f scripts/archive/2026-12/corrections-2026-12-13-c-list-match-rewrite.sql

# 2) Gate újraszámítás a 6 érintett napra
for d in 2010-10-27 2011-02-24 2012-09-13 2013-01-23 2023-09-01 2024-02-13; do
  (cd rust && cargo run -q -p footballctl --bin footballctl -- \
     reverify --from "$d" --to "$d")
done

# 3) Ellenőrzés: 8 PASS várt; hibánál nem 0 a kilépés
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
  -f scripts/archive/2026-12/verify-2026-12-13-c-list-match-rewrite.sql
```

### 5.2. Az ellenőrzés 8 pontja

Script: `scripts/archive/2026-12/verify-2026-12-13-c-list-match-rewrite.sql` (csak olvasás,
`ROLLBACK`-kel zárul).

| # | Ellenőrzés | Várt |
|---|---|---|
| 1 | audit sorok (`policy='c-list-match-rewrite-2026-12-13'`) | 7 |
| 2 | audit bontás `match_team_repoint` / `team_country_correction` | 6 / 1 |
| 3 | a 6 meccsen Al-Najma (BH) oldal | 0 |
| 4 | a 6 meccs a helyes csapatokkal | 6 |
| 5 | withheld + FOREIGN blokkoló a 6 meccsen | 0 |
| 6 | gate sorok a 6 meccsre (meccsenként 1) | 6 |
| 7 | withheld + FOREIGN blokkoló összesen | 84 |
| 8 | Al Taraji csapat országa | SA |

Ha bármelyik pont eltér, a script `RAISE EXCEPTION`-nel megáll, és a
hibalista a hibaüzenetben van (ellenőrzésenként a várt és kapott értékkel).

### 5.3. Mért próba (2026-12-13, apply előtt)

A script a mostani állapoton lefutott: **1 PASS** (6. pont: meccsenként egy
gate sor), **7 FAIL** — helyesen jelzi, hogy az írás még nem történt meg.
`psql` kilépési kód: **3** (nem 0), tehát a lánc megáll.

### 5.4. Maradék

A Bahreini Al-Najma entitáson a 6 átírt meccs után még **128** szaúdi
`First Division League` meccs marad. Ezek tudatosan kívül esnek (6. pont);
ha később reverify éri őket, blokkolhatnak.

### 5.5. Végrehajtás (2026-12-13, lefutott)

| Lépés | Parancs | Eredmény |
|---|---|---|
| Apply | `psql … -v apply=true -f scripts/archive/2026-12/corrections-2026-12-13-c-list-match-rewrite.sql` | 1 ország + 6 meccs, `INSERT 0 1` + `INSERT 0 6`, audit 7 sor |
| Reverify | `footballctl reverify` 6 napra | 557 meccs, **0 hiba** |
| Ellenőrzés | `psql … -f scripts/archive/2026-12/verify-2026-12-13-c-list-match-rewrite.sql` | **8 / 8 PASS** |

Mért állapot apply után:

- a 6 meccs gate-állapota `verified_publish`, `blockers = []`;
- `withheld` + FOREIGN blokkoló: **90 → 84**;
- audit: `match_team_repoint` 6, `team_country_correction` 1;
- Al Taraji csapat-országa: **SA**.

A 2013-01-23-i napon maradt 1 `withheld` meccs **másik** meccs
(`01a24c1b-4fbe-…`, `MATCH_RESULT_REQUIRED`: lezárt meccshez nincs érvényes
eredmény), nem a C-lista meccse.

Nem változott: az Al-Najma (BH) entitáson maradó **171** szaúdi versenyű
meccs (128 First Division + 32 Saudi League + 7 Saudi First Division +
4 King's Cup). Ez a következő szelet.

## 6. Kockázatok

- **A 128 maradó SA-meccs a BH entitáson.** A terv csak a 6 withheld meccset
  írja át, ezért a BH Al-Najma entitáson marad 128 szaúdi meccs. Ha ezeket
  később újraellenőrzik, blokkolhatnak. Ez a következő szelet (teljes
  átmozgatás az SA entitásra).
- **A reverify nap-szintű.** A 6 napon más meccsek gate-sora is újraszámolódik.
- **Meccs-identitás.** A csapatcsere nem változtatja a meccs azonosítóját, de
  a dedupe-kulcs a csapatokra épül; a 6 meccsnél nincs ismert ütközés, ezt az
  apply előtti ellenőrzés kimutatja (nincs más meccs ugyanazzal a párossal és
  nappal).
- **Al Taraji országa** csak webes bizonyítékon alapul (SAFF, Wikipedia); a
  forrás-adatból nem igazolt.

## 7. Visszaállítás

- A meccs-átírás auditja `old_row`-t tartalmaz, ezért a visszaállítás:
  `core.match.home_team_id` / `away_team_id` vissza a `from_team_id`-ra, a
  `policy='c-list-match-rewrite-2026-12-13'` audit-sorokból.
- Az Al Taraji ország visszaállítása a `from_country_id`-ból (PS).
- A visszaállítás után újra kell futtatni a C lépés `reverify`-t ugyanazokra
  a napokra, különben a gate a régi állapotot mutatja.
- Új záró audit-sor: `match_team_repoint_rollback`, ugyanazzal a policy-val.

## 8. Nyitott / nem ellenőrzött

- A 84 más okú withheld meccs rendezése nincs tervben.
- A 6 meccs forrás-adata (source observation) nem változik; a forrás továbbra
  is `Al-Najma` néven hozza a csapatot. Új ingest után a hiba visszajöhet, ha
  a linker ismét a BH entitásra oldja.
- Az Al Shorta SD, Police MR/UG, Villa Dalmine UG meccsek (a 2026-12-12-i
  döntés szerinti átmozgatás) nincsenek benne; ma nem blokkolnak.

## 9. Következő döntési pont

1. Jóváhagyod-e a 3 lépést (Al Taraji ország, 6 meccs átírás, reverify)?
2. Készüljön-e külön szelet a 128 maradó SA-meccs átmozgatására a BH
   entitásról?
