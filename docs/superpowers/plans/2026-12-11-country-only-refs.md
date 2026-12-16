# „Csak ország" team-refek — lista és javítási javaslat (2026-12-11)

**Státusz: LISTA, adat nem változott.**

## 1. Mit jelent ez az osztály

A 2026-12-10-i `docs/superpowers/plans/2026-12-10-different-team-refs.md`
szerint: aktív team-ref, ahol

1. a forrás országkódja (`review_queue.context->>'country_code'`) és a cél
   team országkódja ismert, kétbetűs kód, és **eltér** (GB / GB-SCT / GB-WLS
   egy országnak számít);
2. a két név normalizált token-halmaza **egyezik** (nem hasonlóság).

## 2. Számok

| Mutató | Érték |
|---|---|
| 2026-12-10-i mérés | 128 sor |
| Mai mérés | **104 sor / 95 ref / 94 entitás** |
| Különbség oka | a 2026-12-11-i F1 relink 24 ilyen refet már helyre tett |

A soronkénti és a ref szerinti szám eltér, mert egy refhez több review-sor
tartozhat.

## 3. Osztályok és javaslat

| Osztály | Ref | Javaslat |
|---|---|---|
| XX-pótlás (cél országa `XX`) | 50 | csapat-ország pótlása a forrás kódjával (17 refnél előbb merge-döntés kell) |
| forrás-XX (forrás országa `XX`) | 30 | nincs írás: a forrás hiányos |
| forrás-ország (a forrás kódja téves) | 9 | nincs írás: a csapat országa jó |
| cross-border liga (MLS) | 3 | nincs írás: a klub országa jó, a liga országa más |
| kézi (verseny-ország keveredik) | 2 | kézi döntés |
| team-ország (a csapat országa téves) | 1 | csapat-ország javítása |

Az osztály alapja a cél team meccseinek verseny-országa: `mq` = meccs a forrás
országának versenyeiben, `me` = meccs a cél országának versenyeiben.
~~`mq > 3 × me` → a csapat országa téves; `me > 3 × mq` → a forrás kódja téves.~~
**A `3 ×` küszöb visszavonva (2026-12-12, S312):** önkényes, nincs adat-alapja,
és a kontinentális tornákon játszó válogatottakat félreoszthatja. Helyette a
9. szakasz pontos szabálya (R1–R8) érvényes; az alábbi táblázatok osztályai
csak történeti értékűek.

## 4. Javasolt sorrend

1. **team-ország (1 ref):** `Linares Deportivo` CL → ES. A klub spanyol
   versenyekben játszik (Primera Federación, La Liga, Copa del Rey), a 12
   chilei meccs a LaLiga 2 verseny-hozzárendelési hiba miatt került oda.
2. **XX-pótlás (50 ref):** a csapat országa hiányzik, a forrás adja. 33 refnél
   nincs névazonos iker, ezek egy batch-ben pótolhatók. 17 refnél él
   névazonos, azonos nemű és korosztályú iker, ezért előbb merge-döntés kell.
3. **forrás-XX (30), forrás-ország (9), cross-border (3):** nincs adatírás.
   A forrás hiányos vagy téves; a review-kontextus javítása forrás-oldali
   feladat.
4. **kézi (2):** `Tanganyika`, `Novakin` (CG ↔ CD), 1–1 meccs; valószínűleg
   DR Kongó-i klubok.

## 5. A lista (95 ref)

| Forrásnév | Cél | Forrás cc | Cél cc | Forrás | Meccs | Osztály | Javaslat | Ref |
|---|---|---|---|---|---|---|---|---|
| Al Ahli Tripoli | Al Ahli Tripoli | LY | XX | research | 6 | XX-pótlás | csapat-ország: XX → LY | `01a1fc05-44b3-7580-8016-c3e36b48b02c` |
| Arosa | Arosa | ES | XX | tipplap | 36 | XX-pótlás | csapat-ország: XX → ES | `01a254f3-6f0f-71eb-8b08-37eb18c64027` |
| Belgium U17 | Belgium U17 | BE | XX | research | 1 | XX-pótlás | előbb merge-döntés (névazonos iker él) | `01a22b2c-583b-7598-8b88-e0141a2f99fe` |
| Bermuda | Bermuda | BM | XX | soccerway | 151 | XX-pótlás | csapat-ország: XX → BM | `01a1e3d7-661f-74b2-9a4a-ef4837d25a37` |
| Borneo FC Samarinda | Borneo Samarinda | ID | XX | research | 16 | XX-pótlás | csapat-ország: XX → ID | `01a202b5-d98b-7230-bb13-82cb176afdcc` |
| Brentford U21 | Brentford U21 | GB | XX | research | 32 | XX-pótlás | előbb merge-döntés (névazonos iker él) | `01a2545c-3ca0-7247-929f-20db77294213` |
| Cameroon | Cameroon | CM | XX | soccerway | 178 | XX-pótlás | csapat-ország: XX → CM | `01a1e3ca-18aa-777a-bb4c-368162981b30` |
| Chelsea U21 | Chelsea U21 | GB | XX | research | 1 | XX-pótlás | előbb merge-döntés (névazonos iker él) | `01a2545c-3e1a-75b2-846c-a645c4bcb5b9` |
| China U17 | China U17 | CN | XX | soccerway | 3 | XX-pótlás | előbb merge-döntés (névazonos iker él) | `01a1f823-91e8-70dc-850c-dea36fbef50d` |
| Club Brugge U23 | Club Brugge U23 | BE | XX | soccerway | 0 | XX-pótlás | csapat-ország: XX → BE | `01a1f823-9476-761d-a786-d7c6e50b49e4` |
| Croatia U17 | Croatia U17 | HR | XX | research | 1 | XX-pótlás | előbb merge-döntés (névazonos iker él) | `01a22b2c-56d0-7143-9ab4-db22d30f83f3` |
| Dinamo Minsk U19 | Dinamo Minsk U19 | BY | XX | v1-import | 13 | XX-pótlás | csapat-ország: XX → BY | `01a259d5-536b-73f7-af8b-acf77bc09c37` |
| Dominican Republic U17 | Dominican Republic U17 | DO | XX | soccerway | 26 | XX-pótlás | csapat-ország: XX → DO | `01a1fdc9-2c28-7684-b83a-d1f3b063b0c3` |
| Egypt U17 | Egypt U17 | EG | XX | research | 0 | XX-pótlás | előbb merge-döntés (névazonos iker él) | `01a23b23-9b77-7791-a039-e733518551ce` |
| El Salvador | El Salvador | SV | XX | soccerway | 382 | XX-pótlás | csapat-ország: XX → SV | `01a1f398-e563-762d-bc80-a88cddc4e2a0` |
| FC Santa Coloma U19 | FC Santa Coloma U19 | AD | XX | v1-import | 4 | XX-pótlás | csapat-ország: XX → AD | `01a259d5-4a9a-76af-8115-f63d351c73c1` |
| France U17 | France U17 | FR | XX | research | 3 | XX-pótlás | előbb merge-döntés (névazonos iker él) | `01a2304d-8c84-7244-a3b0-b57082ae5de1` |
| Guadeloupe | Guadeloupe | GP | XX | soccerway | 103 | XX-pótlás | csapat-ország: XX → GP | `01a1e3d7-6622-726d-88d9-e6fcdb1a4bb7` |
| Guyana | Guyana | GY | XX | soccerway | 175 | XX-pótlás | csapat-ország: XX → GY | `01a1e3d7-6623-739d-8740-8186bdee0359` |
| Haiti | Haiti | HT | XX | soccerway | 318 | XX-pótlás | csapat-ország: XX → HT | `01a1f398-e561-7646-8471-2a580e9ad40e` |
| Italy U17 | Italy U17 | IT | XX | research | 2 | XX-pótlás | előbb merge-döntés (névazonos iker él) | `01a22b2c-63e6-7342-ab36-fac30a3cae51` |
| Ivory Coast U17 | Ivory Coast U17 | CI | XX | soccerway | 3 | XX-pótlás | csapat-ország: XX → CI | `01a1f823-91db-709e-b72a-14c86ba87061` |
| Jamaica U17 | Jamaica U17 | JM | XX | soccerway | 66 | XX-pótlás | csapat-ország: XX → JM | `01a1e8a9-88c2-7709-bd84-c23eb0be1713` |
| La Baule-Le Pouliguen | La Baule-Le Pouliguen | FR | XX | research | 1 | XX-pótlás | csapat-ország: XX → FR | `01a1fc05-705e-7522-9573-8861c4096eb5` |
| Lincoln Red Imps | Lincoln Red Imps FC | GI | XX | openfoot | 12 | XX-pótlás | csapat-ország: XX → GI | `01a202b5-dad0-779c-bfab-73d95c295062` |
| Luxembourg U19 | Luxembourg U19 | LU | XX | research | 3 | XX-pótlás | előbb merge-döntés (névazonos iker él) | `01a22601-d9f7-73a4-af89-53270ba28dee` |
| Mali U17 | Mali U17 | ML | XX | soccerway | 7 | XX-pótlás | előbb merge-döntés (névazonos iker él) | `01a1f823-91e6-755f-9b51-dc5ff14963da` |
| Mexico | Mexico | MX | XX | soccerway | 703 | XX-pótlás | csapat-ország: XX → MX | `01a1f398-e562-779b-b766-d20cb6e7ddb4` |
| Mjällby | Mjällby | SE | XX | research | 701 | XX-pótlás | csapat-ország: XX → SE | `01a1fc05-33a9-7489-b431-869a8c3e6cc0` |
| Montserrat | Montserrat | MS | XX | soccerway | 58 | XX-pótlás | csapat-ország: XX → MS | `01a1f398-e564-7070-897f-98980c220569` |
| Morocco U17 | Morocco U17 | MA | XX | soccerway | 3 | XX-pótlás | előbb merge-döntés (névazonos iker él) | `01a1f823-91ea-7435-aa95-932dc234fea6` |
| Namibia | Namibia | NA | XX | soccerway | 101 | XX-pótlás | csapat-ország: XX → NA | `01a1e3d7-6652-71ef-9913-db64c58ec4de` |
| Nicaragua | Nicaragua | NI | XX | soccerway | 151 | XX-pótlás | csapat-ország: XX → NI | `01a1f398-e563-762d-bc80-a88f2477df21` |
| Puerto Rico | Puerto Rico | PR | XX | soccerway | 112 | XX-pótlás | csapat-ország: XX → PR | `01a1e3d7-6620-7230-998f-1377dd67d8b3` |
| Republic of Ireland | Republic of Ireland (W) | IE | XX | research | 4 | XX-pótlás | csapat-ország: XX → IE | `01a20db2-7390-71cc-8aa3-b9b4cba4534b` |
| Roma U19 | Roma U19 | IT | XX | v1-import | 178 | XX-pótlás | előbb merge-döntés (névazonos iker él) | `01a254f6-31e7-7327-a875-96348e7d5e89` |
| Sablé FC | Sablé FC | FR | XX | research | 1 | XX-pótlás | csapat-ország: XX → FR | `01a1fc05-6db0-73ff-b26c-f3cabe3d8956` |
| Saint-Pierre Milizac | Saint-Pierre Milizac | FR | XX | research | 1 | XX-pótlás | csapat-ország: XX → FR | `01a1fc05-6e7b-7122-ada1-6746b35bae94` |
| Saudi Arabia U17 | Saudi Arabia U17 | SA | XX | soccerway | 13 | XX-pótlás | csapat-ország: XX → SA | `01a1f398-e4a9-7733-8a70-9c6fb847452a` |
| Saudi Arabia U23 | Saudi Arabia U23 | SA | XX | soccerway | 72 | XX-pótlás | csapat-ország: XX → SA | `01a1e8a9-8873-763d-9400-3edbfd46f759` |
| Senegal U17 | Senegal U17 | SN | XX | soccerway | 10 | XX-pótlás | előbb merge-döntés (névazonos iker él) | `01a1e8a9-88c0-70a5-8a90-1ef14ef3a300` |
| Slovakia | Slovakia | SK | XX | soccerway | 260 | XX-pótlás | csapat-ország: XX → SK | `01a1e3ca-18b2-72d9-9688-ae5b1742eb3c` |
| Slovenia | Slovenia | SI | XX | soccerway | 219 | XX-pótlás | csapat-ország: XX → SI | `01a1e3ca-18b3-736b-91df-7b1b3d5c103e` |
| South Korea U21 | South Korea U21 | KR | XX | soccerway | 1 | XX-pótlás | csapat-ország: XX → KR | `01a1e8a9-8889-7300-8f23-ee6868419bc9` |
| Spain U17 | Spain U17 | ES | XX | research | 3 | XX-pótlás | előbb merge-döntés (névazonos iker él) | `01a22b2c-60cc-7447-935a-df4d6c99e062` |
| St Helens | FC St. Helens | GB | XX | v1-import | 2 | XX-pótlás | csapat-ország: XX → GB | `01a25b1f-8f8d-74ed-9fdc-9031dca422cc` |
| Tajikistan U17 | Tajikistan U17 | TJ | XX | soccerway | 4 | XX-pótlás | előbb merge-döntés (névazonos iker él) | `01a1f823-91e1-76f6-888b-de4176bcf965` |
| Uganda U17 | Uganda U17 | UG | XX | research | 0 | XX-pótlás | előbb merge-döntés (névazonos iker él) | `01a23b23-9c2a-745b-9abe-2ba3e942a74b` |
| Uzbekistan U17 | Uzbekistan U17 | UZ | XX | soccerway | 3 | XX-pótlás | előbb merge-döntés (névazonos iker él) | `01a1f823-91e4-7068-96c9-07071603a2ea` |
| Vietnam U17 | Vietnam U17 | VN | XX | soccerway | 12 | XX-pótlás | csapat-ország: XX → VN | `01a1f823-91df-727f-b855-a00dbc4abced` |
| CF Montréal | CF Montréal | US | CA | research | 516 | cross-border liga | nincs írás (klub országa jó) | `01a20c91-001f-746b-b18d-2519c50cb756` |
| Toronto FC | Toronto FC | US | CA | research | 672 | cross-border liga | nincs írás (klub országa jó) | `01a20c91-01ff-7746-b260-d9482c506aeb` |
| Vancouver Whitecaps | Vancouver Whitecaps | US | CA | research | 570 | cross-border liga | nincs írás (klub országa jó) | `01a1fc04-e260-72df-9564-527ab7883dcc` |
| Adelaide United  | Adelaide United W | XX | AU | research | 7 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a1fd96-36d6-76d3-bbfa-f22e78cf4157` |
| Al Ahly | Al Ahly | XX | EG | research | 660 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a254f3-720c-722b-8409-3226dc59beb1` |
| Al Ahly | Al Ahly | XX | EG | research | 660 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a254f3-721b-7726-ad82-bd83c9d71091` |
| Alavés | Alaves N | XX | ES | research | 1 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a1fd96-35c6-7000-a531-a984e55b79c2` |
| Atletico Madrid U19 | Atletico Madrid U19 | XX | ES | research | 21 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a25980-27d8-741a-ab27-03f60fc43d82` |
| Australia (W) | Australia (W) | XX | AU | research | 0 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a20dd7-3859-724c-9382-0956456f471a` |
| Ayutthaya United | Ayutthaya United | XX | TH | research | 267 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a254f3-7064-7620-a5f0-8da4f41c79f2` |
| Bali United | Bali United | XX | ID | research | 209 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a254f3-70a3-717d-8b3b-c2fcfe7cb764` |
| Colombia (W) | Colombia (W) | XX | CO | research | 0 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a220f1-4b3d-7024-94a2-900f23c70de0` |
| Croydon Athletic | Croydon Athletic | XX | GB | research | 4 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a254f3-7034-77db-a544-24e9b821d99a` |
| Dinamo Tbilisi U19 | Dinamo Tbilisi U19 | XX | GE | research | 9 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a25980-1816-71e9-bd76-c19b4ce630e5` |
| Dynamo Kyiv U19 | Dynamo Kyiv U19 | XX | UA | research | 41 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a20ccf-4a43-74ed-bedb-0e50a76e719d` |
| Egham Town | Egham Town | XX | GB | research | 21 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a254f3-7043-76e3-b78a-dde0a3611acf` |
| FC Atert Bissen | Atert Bissen | XX | LU | research | 58 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a20e02-7e7e-7409-b5b9-61903a627db1` |
| Fenerbahce U19 | Fenerbahce U19 | XX | TR | research | 2 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a25980-1ab9-74ed-9ada-61990aea9a6e` |
| Harborough Town | Harborough Town | XX | GB | research | 23 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a254f3-6f3c-7113-b78d-99109d723274` |
| Heaton Stannington | Heaton Stannington | XX | GB | research | 11 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a254f3-6fc6-753b-a135-f5d58cb3cff6` |
| Hemel Hempstead Town | Hemel Hempstead Town | XX | GB | research | 36 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a254f3-6f96-77cd-bad9-dd28b26ad7dc` |
| Inter D'Escaldes | Inter Club d'Escaldes | XX | AD | research | 464 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a20cc3-5cfa-7109-bd51-7ed21bbbbd18` |
| Ivory Coast | Ivory Coast | XX | CI | research | 7 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a1f9ee-333d-751a-b2d4-7be19ebcb4a6` |
| Jeonbuk Hyundai Motors | Jeonbuk Hyundai Motors | XX | KR | research | 911 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a254f3-7650-7240-b5cb-86b2d6ac5137` |
| Liverpool U19 | Liverpool U19 | XX | GB | research | 15 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a25980-2d56-71ca-bb21-c342991f3b78` |
| Morpeth Town | Morpeth Town | XX | GB | research | 19 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a254f3-7084-766f-ab26-95dd2da7c780` |
| Newcastle Jets  | Newcastle Jets W | XX | AU | research | 6 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a1fd96-3706-72e1-ae1a-c81767757d82` |
| NK Veres Rivne | Veres Rivne | XX | UA | research | 229 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a20cb8-d8fb-74d2-b8ca-02895885a363` |
| Peacehaven & Telscombe | Peacehaven & Telscombe | XX | GB | research | 16 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a254f3-7074-707a-bbd5-39e9d88b2385` |
| Police Tero | Police Tero | XX | TH | research | 576 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a254f3-7053-77ff-a2df-c719d93fa234` |
| Rumilly Vallières | Rumilly Vallières | XX | FR | research | 11 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a254f3-6efe-756c-a087-2362a38d8ad8` |
| Salzburg U19 | Salzburg U19 | XX | AT | research | 11 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a25980-2b7e-70d1-92c2-25c44a52f87b` |
| Zbrojovka Brno | Zbrojovka Brno | XX | CZ | research | 876 | forrás-XX | nincs írás (forrás országa hiányzik) | `01a254f3-6f76-7485-a6c4-361f85a5cd61` |
| Al Jazeera Amman | Al Jazeera Amman | DK | JO | soccerway | 1 | forrás-ország | nincs írás (forrás kódja téves) | `01a1f398-e4de-71aa-91e9-465ae49abe5a` |
| Al Salt | Al Salt | DK | JO | soccerway | 4 | forrás-ország | nincs írás (forrás kódja téves) | `01a1f398-e4dc-762b-b9b8-9726ddd87d79` |
| Al Yarmouk | Al Yarmouk | DK | JO | soccerway | 1 | forrás-ország | nincs írás (forrás kódja téves) | `01a1f398-e4dc-762b-b9b8-97234ca71177` |
| Butras | Butras | CG | CD | soccerway | 1 | forrás-ország | nincs írás (forrás kódja téves) | `01a1e8a9-8899-734a-b13c-4e0719dda582` |
| Hay Al Amir | Hay Al Amir | DK | JO | soccerway | 1 | forrás-ország | nincs írás (forrás kódja téves) | `01a1f398-e4dd-7629-bd22-e3e41581d004` |
| Lubumbashi Sport | Lubumbashi Sport | CG | CD | soccerway | 5 | forrás-ország | nincs írás (forrás kódja téves) | `01a1e8a9-8899-734a-b13c-4e0a27e488d8` |
| Monaco | Monaco | MC | FR | v1-import | 1554 | forrás-ország | nincs írás (forrás kódja téves) | `01a1e9e6-e84d-77cc-8f7c-b3418883bb8f` |
| Ufalya Simba | Ufalya Simba | CG | CD | soccerway | 1 | forrás-ország | nincs írás (forrás kódja téves) | `01a1f398-e4da-7123-9dcd-ae55064b03c0` |
| Vitesse | Vitesse | CN | NL | soccerway | 1954 | forrás-ország | nincs írás (forrás kódja téves) | `01a1fdc9-366e-7123-8ee2-a47398670fda` |
| Novakin | Novakin | CG | CD | soccerway | 2 | kézi | kézi döntés | `01a1f398-e4db-76ef-9f44-6627e74166a1` |
| Tanganyika | Tanganyika | CG | CD | soccerway | 2 | kézi | kézi döntés | `01a1e8a9-8898-72ba-ad06-3703d014871b` |
| Linares Deportivo | Linares Deportivo | ES | CL | v1-import | 188 | team-ország | csapat-ország: CL → ES | `01a1e9e6-e870-74d6-889f-af870a678ef5` |

## 6. Nem ellenőrzött

- A forrásnevek és a klubok valódi országa webes ellenőrzést nem kapott; a
  bizonyíték belső (verseny-ország + meccsszám).
- Az 50 XX-pótlásnál a csapat országa a forrás kódjából jön; ezt entitásonként
  ellenőrizni kell, mielőtt batch készül.
- A 17 névazonos iker merge-je külön szelet.

## 7. Kiegészítés (2026-12-12): a 33 iker nélküli sor újramérése (S310)

Script: `scripts/archive/2026-12/corrections-2026-12-12-xx-country-fill.sql` (dry-run alapból),
rollback: `scripts/archive/2026-12/corrections-2026-12-12-xx-country-fill-rollback.sql`.
A script a ref id-t oldja fel `identity.source_entity_ref`-en át, és öt őrt
futtat minden sorra (aktív ref, élő nem merge-ölt entitás, mostani ország `XX`,
név-egyezés, forrás-kontextus kódja, nincs névazonos iker).

A 2026-12-11-i 33-as lista ma már **nem 33 írható sor**: a mai mérés szerint

| Eredmény | db | Megjegyzés |
|---|---|---|
| javítandó | **27** | `XX` → forrás kód |
| kihagyva: névazonos iker él | **5** | `Al-Ahli Tripoli` LY, `La Baule Le Pouliguen` FR, `Mjallby` SE, `Sable FC` FR, `Saint Pierre Milizac` FR — ékezet/hyphen variáns ikrek, merge-jelöltek |
| ütközés (más ország) | **1** | a `Saudi Arabia U17` ref ma `Kuwait U23`-ra mutat, országa KW → a lista sora elavult |

Az 5 iker és az 1 ütközés a 12-11-i mérés óta keletkezett (relink, illetve új
entitás), ezért a batch csak a 27 sorra ír. Az ikreknél előbb merge-döntés
kell, a `Kuwait U23` sornál a listát kell javítani.

Dry-run: `to_fix 27`, `already_fixed 0`, `conflict 1`, `skipped 5`,
`with_twin 5`, utána `ROLLBACK`, adatváltozás 0. Apply még nem futott.

## 8. Kiegészítés (2026-12-12): Linares Deportivo országjavítás (S311)

Script: `scripts/archive/2026-12/corrections-2026-12-12-linares-country-fix.sql` (dry-run
alapból), rollback: `…-linares-country-fix-rollback.sql`.

Meccs-verseny bizonyíték (188 meccs, 2026-12-12):

| Verseny-ország | Meccs | Nem lezárt | Bontás |
|---|---|---|---|
| ES | 176 | **164** | Primera Federación 77, Segunda División RFEF 36, Copa del Rey 22, La Liga 16, Segunda Division RFEF: Group 4 13, LaLiga 2 12 (mind `canceled`) |
| CL | 12 | **12** | Primera B (mind `finished`) |

`164 > 3 × 12` → a csapat országa ES.

**Mért korrekció a 4. ponthoz:** a 12 chilei meccs nem a LaLiga 2-hiba
miatt került ide. A 12 `Primera B` [CL] sor `finished`, és ugyanezeknek a
meccseknek a 12 `LaLiga 2` [ES] párja `canceled` helyőrző. Vagyis a meccsek a
chilei `Linares` klubhoz tartoznak (a DB-ben van külön `Linares` [CL] entitás is
28 meccsel) — ez **identitás/duplikátum** kérdés, nem ország-kérdés. A 12 meccs
entitás-hozzárendelése külön szelet; az országjavítás ezt nem érinti.

Dry-run: `to_fix 1`, `already_fixed 0`, `conflict 0`; apply + rollback
tranzakciós szimulációban 1 + 1 audit sor, utána `ROLLBACK`, adatváltozás 0.
Éles apply még nem futott.

> **Figyelem (S312):** a 9. szakasz szabálya ezt a sort **R5 (kézi)** alá
teszi, mert a csapatnak két hazai verseny-országa van (ES 176, CL 12). A script
tehát nem automatikus javítás, hanem tudatos kézi döntés eszköze.

## 9. A `3 ×` küszöb helyett pontos szabály (2026-12-12, S312)

Script: `scripts/archive/2026-12/check-2026-12-12-country-only-rule.sql` (csak olvasás).

### 9.1. Fogalmak

| Fogalom | Definíció |
|---|---|
| hazai verseny | `core.competition.country_id` kódja valós országkód: nem `XX`, `NULL`, `EUR`, `INT`, `UNK`, `ZZ` |
| nemzetközi verseny | a fenti kód `XX` vagy `NULL` (BL, Libertadores, válogatott-meccsek) |
| cross-border liga | a `domain::identity::cross_border_member_countries` szerint: MLS / MLS Next Pro / Major League Soccer → US + CA; a script ugyanezt a feltételt használja |
| `D` | a csapat **nem lezárt** meccseinek hazai verseny-országkód-halmaza |

### 9.2. Szabály (sorrendben, az első találat dönt; szám- és arányküszöb nincs)

| # | Feltétel | Döntés |
|---|---|---|
| R1 | a csapat országa `XX`/NULL | a forrás kontextus kódja pótolja; név-egyezés és névazonos iker őr kell (S310) |
| R2 | a forrás kódja hiányzik (`XX`/NULL) | nincs írás |
| R3 | cross-border liga, a mostani ország tagországa | nincs írás (a klub országa jó) |
| R4 | `D` üres | nincs írás: a meccs nem ad országot (kontinentális tornák, válogatottak) |
| R5 | `|D| ≥ 2` | nincs írás, kézi döntés |
| R6 | `|D| = 1`, a kód = mostani ország | nincs írás, a ref rendben |
| R7 | `|D| = 1`, a kód ≠ mostani ország, és a forrás kódja = a kód | javítás: két független bizonyíték egyezik |
| R8 | `|D| = 1`, a kód ≠ mostani ország, de a forrás kódja ≠ a kód | nincs írás, kézi döntés |

Miért pontos ez: az állítás nem arány, hanem **halmaz-egyenlőség** („a csapat
minden hazai versenye egyetlen országban van-e”), és az íráshoz két független
bizonyíték kell (meccs-verseny + forrás kód). A válogatottak és a kontinentális
tornák automatikusan R4 alá esnek, nem döntenek országról.

### 9.3. A 95 doksi-sor új besorolása (2026-12-12)

| Új | db | Mi változott |
|---|---|---|
| R1 | 49 | 32 egyenes XX-pótlás + 17 névazonos iker (az iker-őr miatt továbbra sem írható) |
| R2 | 30 | változatlan (forrás hiányos) |
| R3 | 3 | változatlan (CF Montréal, Toronto FC, Vancouver Whitecaps) |
| R4 | 0 | — |
| R5 | 4 | **Linares Deportivo** és **Lubumbashi Sport** új ide került; Novakin, Tanganyika maradt |
| R6 | 8 | a régi „nincs írás (forrás kódja téves)” megerősítve: a csapat a saját országa versenyeiben játszik |
| R7 | 0 | nincs olyan sor, ahol a meccs és a forrás egyaránt javítást indokol |
| R8 | 0 | — |

Egy doksi-sor kimaradt: `01a1e8a9-8873-…` („Saudi Arabia U23”) refje ma
`Kuwait U23`-ra mutat, ezért a név-őr kizárja az osztályból.

Változások oka:

- **Linares Deportivo:** `D = {ES, CL}` (ES 176, CL 12). A régi `164 > 3 × 12`
arány „javítsd ES-re” döntést adott; az új szabály szerint két hazai ország van,
vagyis a meccsadat ellentmond → R5. Ez egyezik a 8. szakasz mérésével: a 12
CL-meccs más klubhoz tartozik.
- **Lubumbashi Sport:** `D = {CD, CG}` (a forrás CG) → R5; korábban „forrás
kódja téves, nincs írás” volt. A két ország a meccsadatban is megjelenik, tehát
nem csak a forrás téves.
- **8 „forrás-ország” sor:** eddig is „nincs írás” volt, de indoklás nélkül;
most R6, mert a csapat a saját országa bajnokságában játszik.

### 9.4. A mai teljes osztály (95 → 134 ref)

A 12-11-i 95 sorból 94 ma is az osztályban van (egy kimaradt, lásd 9.3), és
40 ref került bele (főleg v1-import, illetve a 37-es országjavítás után
megváltozott review-kontextus). Ref-enként egy sor, **134 ref**:

| Új | ref | Meccs |
|---|---|---|
| R1 | 51 | 4 681 |
| R2 | 31 | 6 379 |
| R3 | 3 | 1 773 |
| R4 | 1 | 16 (Ras Al Khaimah U19, mind `canceled`) |
| R5 | 7 | 368 |
| R6 | 41 | 5 955 |
| R7 | 0 | — |

A 40 új refből 33 R6 (a ref rendben: többnyire máltai, botswanai, moldáv
csapat), 2 R1, 1 R2 (`Lugano`), 1 R4 (`Ras Al Khaimah U19`), 3 R5 (francia
tengerentúli klubok: CSC Cayenne, Jeanne d'Arc, Saint-Denis).

### 9.5. Következmények

- **Nincs automatikus országjavítás** a listán: R7 = 0. Az egyetlen írható
blokk továbbra is az R1/S310 (27 sor, iker-őrrel).
- **S311 (Linares) nem automatikus:** R5; a script csak tudatos döntéssel
futtatható, és előbb a 12 CL-meccs entitását kell rendezni.
- A küszöb eltávolítása **nem változtatta meg** az R2/R3 sorokat, tehát a régi
besorolás ezeknél helyes volt; a hiba a Linares- és Lubumbashi-típusú soroknál
jelentkezett.
