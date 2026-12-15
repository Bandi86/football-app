# XX-pótlás — a 17 iker-sor döntési listája (2026-12-12, S313)

**Státusz: DÖNTÉSI LISTA, adat nem változott.**

Kiindulás: `docs/superpowers/plans/2026-12-11-country-only-refs.md` 4. pontja.
17 XX-pótlás sornál él névazonos, azonos nemű és korosztályú (és ágú) iker.
A kérdés: melyiket kell összevonni a pótlás **előtt**?

## 1. Mért korlát: a sorrend nem szabadon választható

Az `identity merge-team` őre megköveteli, hogy a két entitás országa,
neme, korosztálya és ága egyezzen
(`rust/crates/storage/src/repositories/identity_merge.rs`, „eltérő kontextus”
ellenőrzés). A GB home nation kódok kivételével a `XX` és a valós kód **nem**
egyezik.

Mért bizonyíték (dry-run, 2026-12-12, nincs írás):

| Pár | Eredmény |
|---|---|
| Belgium U17 `01a22b2c-583a…` → BE `01a1e8a9-88c0…` | **hiba:** `eltérő kontextus (ország/nem/korosztály/ág): (Some("BE")…) vs (Some("XX")…)` |
| Chelsea U21 `01a2545c-3e17…` → GB `01a1fc05-510b…` | **hiba:** ugyanaz |
| Roma U19 `01a2545c-6787…` → Roma U19 `01a1fc05-18a5…` (XX → XX) | OK: 178 meccs, 1 alias, 2 ref, duplikált meccs 0 |
| China U17 `01a2304d-89ab…` → China U17 `01a1f9ee-2524…` (XX → XX) | OK: 1 meccs, 1 alias, 1 ref, duplikált meccs 0 |

**Következmény:** a helyes sorrend **pótlás → összevonás**. A 2026-12-11-i
lista „előbb merge-döntés” megfogalmazása a döntés jogosságára igaz, a
végrehajtás sorrendjére nem. Ahol nincs országos iker (China, Roma), ott a két
`XX` entitás összevonható, és a pótlás a túlélőre megy.

## 2. Túlélő választása

A túlélő a **gazdagabb** entitás (több meccs, majd több ref), nem feltétlenül
az országos iker. Ellenpélda a 17-en kívül: `Mjällby` `XX` 701 meccs,
`Mjallby` `SE` 0 meccs — ott a `XX` a túlélő, és az `SE` a áldozat.

## 3. Döntési lista (17 sor)

`XX` = a pótlandó entitás, `iker` = névazonos, azonos nem/korosztály/ág.

| # | Név | XX entitás (meccs) | Iker (cc, meccs) | Túlélő | Lépések |
|---|---|---|---|---|---|
| 1 | Belgium U17 | `01a22b2c-583a…` (1) | BE `01a1e8a9-88c0…` (161) | BE | pótlás XX→BE, merge XX→BE |
| 2 | Brentford U21 | `01a2545c-3c9e…` (32) | GB `01a208eb-4dac…` (20) | **XX (32)** | pótlás XX→GB, merge GB→XX |
| 3 | Chelsea U21 | `01a2545c-3e17…` (23) | GB `01a1fc05-510b…` (77) | GB | pótlás XX→GB, merge XX→GB |
| 4 | China U17 | `01a2304d-89ab…` (1) + `01a1f9ee-2524…` (3) | nincs országos iker | XX (3) | merge XX→XX (OK ma), majd pótlás XX→CN |
| 5 | Croatia U17 | `01a22b2c-56cf…` (1) | HR `01a1e8a9-88c3…` (117) | HR | pótlás XX→HR, merge XX→HR |
| 6 | Egypt U17 | `01a23b23-9b75…` (0) | EG `01a1f398-e49d…` (2, WC) és EG `01a26036-61fe…` (24, CAF) | EG (24) | pótlás XX→EG; merge XX→EG(24); merge EG(2)→EG(24) |
| 7 | France U17 | `01a2304d-8c82…` (3) | FR `01a1e8a9-88c2…` (182) | FR | pótlás XX→FR, merge XX→FR |
| 8 | Italy U17 | `01a22b2c-63e4…` (2) | IT `01a1e8a9-88b1…` (182) | IT | pótlás XX→IT, merge XX→IT |
| 9 | Luxembourg U19 | `01a22601-d9f6…` (3) | LU `01a1e8a9-88d6…` (59) | LU | pótlás XX→LU, merge XX→LU |
| 10 | Mali U17 | `01a1f9ee-241c…` (7) + `01a2304d-8836…` (2) | ML `01a26036-5eed…` (50) | ML | pótlás mindkettőre XX→ML; 2 merge → ML |
| 11 | Morocco U17 | `01a1f9ee-250e…` (3) + `01a22b2c-5bb7…` (2) | MA `01a26036-62c2…` (38) | MA | pótlás XX→MA; 2 merge → MA |
| 12 | Roma U19 | `01a2545c-6787…` (178) + `01a1fc05-18a5…` (121) | nincs országos iker | XX (178) | merge XX(121)→XX(178) (OK ma), majd pótlás XX→IT |
| 13 | Senegal U17 | `01a1f9ee-238e…` (10) + `01a2304d-8f5a…` (2) | SN `01a26036-7159…` (41) | SN | pótlás XX→SN; 2 merge → SN |
| 14 | Spain U17 | `01a22b2c-60cb…` (3) | ES `01a1f9ee-253a…` (4, WC) és ES `01a25feb-de18…` (165) | ES (165) | pótlás XX→ES; merge XX→ES(165); merge ES(4)→ES(165) |
| 15 | Tajikistan U17 | `01a1f9ee-23d0…` (4) + `01a22b2c-674c…` (0) | TJ `01a2603e-3984…` (17) | TJ | pótlás XX→TJ; 2 merge → TJ |
| 16 | Uganda U17 | `01a23b23-9c29…` (0) | UG `01a1f398-e4a6…` (2, WC) és UG `01a26036-72dc…` (23, CAF) | UG (23) | pótlás XX→UG; merge XX→UG(23); merge UG(2)→UG(23) |
| 17 | Uzbekistan U17 | `01a1f9ee-2668…` (3) + `01a1f9ee-3326…` (2) | UZ `01a2603e-38c5…` (19) | UZ | pótlás XX→UZ; 2 merge → UZ |

## 4. Összegzés

| Tétel | db |
|---|---|
| Érintett sor | 17 |
| Érintett `XX` entitás | 24 |
| Összevonás | **26** (17 sor; 6 sornál két `XX` vagy két országos iker) |
| Pótlás az összevonás előtt | **20** `XX` (a merge-őr miatt kötelező; benne Brentford, mert ott a `XX` a túlélő) |
| Pótlás az összevonás után | 2 (China, Roma — nincs országos iker, előbb a két `XX` olvad) |

A 26 merge mind azonos névre, nemre, korosztályra és ágra megy; a 4 dry-run
minta szerint a duplikált meccs száma 0, tehát a merge nem von össze meccset,
csak entitást és refet.

## 5. Ugyanez az 5 klubpárnál (S310)

A `2026-12-11-country-only-refs.md` 7. szakaszában szereplő 5 klubpár
(`Al Ahli Tripoli`, `La Baule-Le Pouliguen`, `Mjällby`, `Sablé FC`,
`Saint-Pierre Milizac`) ugyanígy megy, csak a túlélő iránya változik:

| Név | XX (meccs) | Országos iker (meccs) | Túlélő |
|---|---|---|---|
| Al Ahli Tripoli | 6 | LY 3 | **XX (6)** |
| La Baule-Le Pouliguen | 1 | FR 1 | FR (döntetlen meccsszám; a ref szám dönt) |
| Mjällby | **701** | SE 0 | **XX (701)** |
| Sablé FC | 1 | FR 1 | FR (döntetlen; ref szám dönt) |
| Saint-Pierre Milizac | 1 | FR 4 | FR |

Ezek a sorok ma kimaradnak az S310 scriptből az iker-őr miatt. A döntés után a
script iker-őrét ki kell egészíteni: az iker nem tiltó ok, hanem a következő
lépés (merge) célpontja.

## 6. Nem ellenőrzött

- A 26 merge-ből 4 volt dry-run (2 hiba, 2 OK); a többi 22 nem futott, még
  dry-runban sem.
- A 24 `XX` entitás pótlásának forrás-kódja (BE, GB, HR, EG, …) a
  review-kontextusból jön; külső webes megerősítés nem történt.
- A Brentford U21 és a Chelsea U21 esetében a két entitás más ligacímkét hordoz
  (`Professional Development League` vs `Premier League 2`, illetve
  `U21 Premier League Division 1` vs `PL2`). Ez szezononkénti liga-átnevezés
  lehet, de nincs rá külön bizonyíték; a merge ezt egyesíti.
- A 6 sornál a második országos iker (EG 2, ES 4, UG 2) összevonása külön
  döntés; a lista javasolja, de a meccseik egyediek.

## 7. Következő döntési pont

1. Jóváhagyod-e a 17 sor (26 merge) tervét a fenti sorrendben?
2. Az S310 script iker-őre ezután engedje-e a pótlást, ha a merge be van
   tervezve (különben a 22 sor örökre kimarad)?
