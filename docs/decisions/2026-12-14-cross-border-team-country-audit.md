# 2026-12-14 — Határon átnyúló csapat-országok döntési listája

**Státusz: DÖNTÉSI LISTA — adat nem változott.**

## 1. Kérdés és módszer

Mely entitásoknak van ismert országkódja, és minden meccsük más országú versenyben van?

Mérés a `football_v2_dev` adatbázison, 2026-12-14-én:

- entitás: élő (`merged_into_id IS NULL`), van `core.team` sora, országkódja nem `XX`;
- meccs: a verseny országkódja ismert (nem `XX`), és eltér a csapat országkódjától;
- a csapat minden ismert országú versenybeli meccse ilyen (saját országú versenyben 0 meccs).

| Szűrés | Entitás | Meccs |
|---|---|---|
| ismert országú verseny, mind idegen (GB-en belüli párok nélkül) | **113** | 18 471 |
| ebből GB-en belüli kódpár (`GB` vs `GB-ENG` stb.) | 1 349 | 323 157 |
| minden ismert országpár, `XX` versenyekkel együtt | 1 462 | 341 628 |
| `XX` verseny is benne (nem ismert verseny-ország) | 2 179 | — |

A 113-as szám a kiinduló. A kért 107-hat nem sikerült pontosan reprodukálni; a legközelebbi mérés 113, illetve 99, ha a 113-ból a 14 GB-kódos entitást (GB, GB-WLS, GB-NIR, GB-SCT) kivesszük. A 113 négy kategóriába esik: A = 30, B1 = 39, B2 = 10, B3 = 34.

## 2. A kategóriák

| Kategória | Entitás | Meccs | Jelentés |
|---|---|---|---|
| A — szándékos határon átnyúló részvétel | 30 | 3267 | |
| B1 — valódi hiba: amerikai klub, rossz országkód | 39 | 1080 | |
| B2 — valódi hiba: cseh alsó ligás klub, rossz országkód | 10 | 76 | |
| B3 — valódi hiba: egyedi eset | 34 | 14048 | |
| C — nem hiba: GB-kódpár | 1349 | 323157 | |

## 3. A — szándékos határon átnyúló részvétel (30 entitás, 3 267 meccs)

Ezeknél a csapat országa és a verseny országa valóban eltér, és ez helyes. **Nem kell javítani.**

| Ország | Entitás | Meccs | Verseny | Indok |
|---|---|---|---|---|
| CA | Toronto II | 299 | MLS Next Pro [US] × 132; USL Championship [US] × 111; USL League One [US] × 56 | Észak-amerikai ligában (MLS Next Pro, USL, NASL) játszik |
| CA | Vancouver Whitecaps II | 210 | MLS Next Pro [US] × 117; USL Championship [US] × 93 | Észak-amerikai ligában (MLS Next Pro, USL, NASL) játszik |
| GB-NIR | Derry City | 993 | Premier Division [IE] × 960; First Division [IE] × 33 | Az ír ligában (League of Ireland) játszik |
| GF | Macouria | 1 | Coupe de France [FR] × 1 | Francia tengerentúli terület, a Coupe de France-ban indul |
| GP | Gosier | 4 | Coupe de France [FR] × 4 | Francia tengerentúli terület, a Coupe de France-ban indul |
| GP | Jeunesse Evolution | 3 | Coupe de France [FR] × 3 | Francia tengerentúli terület, a Coupe de France-ban indul |
| GP | Sporting Baie-Mahault | 1 | Coupe de France [FR] × 1 | Francia tengerentúli terület, a Coupe de France-ban indul |
| GP | Vieux-Habitants | 1 | Coupe de France [FR] × 1 | Francia tengerentúli terület, a Coupe de France-ban indul |
| JP | Albirex Niigata S | 563 | Premier League [SG] × 550; Singapore Premier League [SG] × 13 | Szingapúri ligában játszik |
| LI | Balzers | 261 | 1. Liga Classic [CH] × 242; 2. Liga Interregional [CH] × 19 | Svájci ligarendszerben játszik |
| LI | Eschen / Mauren | 375 | 1. Liga Classic [CH] × 375 | Svájci ligarendszerben játszik |
| MQ | AS Club Colonial | 1 | Coupe de France [FR] × 1 | Francia tengerentúli terület, a Coupe de France-ban indul |
| MQ | Aiglon | 6 | Coupe de France [FR] × 6 | Francia tengerentúli terület, a Coupe de France-ban indul |
| MQ | Bélimois | 1 | Coupe de France [FR] × 1 | Francia tengerentúli terület, a Coupe de France-ban indul |
| MQ | Case-Pilote | 1 | Coupe de France [FR] × 1 | Francia tengerentúli terület, a Coupe de France-ban indul |
| MQ | Club Colonial | 2 | Coupe de France [FR] × 2 | Francia tengerentúli terület, a Coupe de France-ban indul |
| MQ | Golden Star | 2 | Coupe de France [FR] × 2 | Francia tengerentúli terület, a Coupe de France-ban indul |
| MY | Harimau Muda B | 40 | Premier League [SG] × 40 | Szingapúri ligában játszik |
| NC | Gaïca | 1 | Coupe de France [FR] × 1 | Francia tengerentúli terület, a Coupe de France-ban indul |
| NC | Hienghène Sport | 5 | Coupe de France [FR] × 5 | Francia tengerentúli terület, a Coupe de France-ban indul |
| NC | Lössi | 2 | Coupe de France [FR] × 2 | Francia tengerentúli terület, a Coupe de France-ban indul |
| NC | Magenta | 6 | Coupe de France [FR] × 6 | Francia tengerentúli terület, a Coupe de France-ban indul |
| NZ | Wellington Phoenix | 416 | A-League [AU] × 416 | A-League (ausztrál liga) tagja |
| PF | Pirae | 3 | Coupe de France [FR] × 3 | Francia tengerentúli terület, a Coupe de France-ban indul |
| PF | Tefana | 5 | Coupe de France [FR] × 5 | Francia tengerentúli terület, a Coupe de France-ban indul |
| PR | Puerto Rico | 32 | NASL [US] × 32 | Észak-amerikai ligában (MLS Next Pro, USL, NASL) játszik |
| PR | Puerto Rico Islanders | 30 | USSF Division 2 [US] × 30 | Észak-amerikai ligában (MLS Next Pro, USL, NASL) játszik |
| RE | Makes | 1 | Coupe de France [FR] × 1 | Francia tengerentúli terület, a Coupe de France-ban indul |
| RE | Stade Tamponnaise | 1 | Coupe de France [FR] × 1 | Francia tengerentúli terület, a Coupe de France-ban indul |
| UA | Zhemchuzhyna Yalta | 1 | Cup [RU] × 1 | Krím-félszigeti klub, orosz kupában (történelmi eset) |

## 4. B1 — amerikai klubok rossz országkóddal (39 entitás, 1 080 meccs)

Mind amerikai versenyben (US Open Cup, USL, NISA) játszik, de az országkódjuk más. A helyes ország: **US**.

| Ország | Entitás | Meccs | Versenyek | Entitás-azonosító |
|---|---|---|---|---|
| AR | Midland-Odessa | 5 | US Open Cup [US] × 5 | `01a255a5-df5b-7266-bf79-9754f35fa215` |
| AR | Moreno Valley | 2 | US Open Cup [US] × 2 | `01a255a5-c15e-7685-b6b2-c33a59be2afb` |
| AR | San Nicolas | 1 | US Open Cup [US] × 1 | `01a255a5-78be-7224-8aed-cfa1b90553d7` |
| AU | Southern Indiana | 2 | US Open Cup [US] × 2 | `01a255a5-d59a-77ad-9b28-7c10f8aefb7a` |
| AU | Southern States | 2 | US Open Cup [US] × 2 | `01a255a5-d683-726b-a089-21eb8d134c05` |
| AW | Dakota Fusion | 1 | US Open Cup [US] × 1 | `01a255a6-1298-70ff-bae7-fa5171c9c0fd` |
| BE | Gold Star | 1 | US Open Cup [US] × 1 | `01a255a6-60c4-75ab-8984-612e3340f1ec` |
| CR | Santa Ana Winds | 1 | US Open Cup [US] × 1 | `01a255a6-66d1-7773-8790-9671ded78ef9` |
| CY | Doxa Italia | 2 | US Open Cup [US] × 2 | `01a255a5-8c19-7215-a677-2c1cd7fe2d94` |
| DE | Schwaben | 1 | US Open Cup [US] × 1 | `01a255a6-2f20-750c-ae26-71d6f476edcb` |
| EE | Birmingham Legion | 251 | USL Championship [US] × 239; US Open Cup [US] × 12 | `01a2509f-44bd-72ae-a034-197886d62c6c` |
| EE | Charlottesville Alliance | 2 | US Open Cup [US] × 2 | `01a255a6-23d9-7468-adeb-40e382ee6272` |
| EE | New Jersey Alliance | 1 | US Open Cup [US] × 1 | `01a255a5-da76-700b-894b-3c237a30af27` |
| EG | Western Mass Pioneers | 14 | US Open Cup [US] × 14 | `01a255a6-16d9-776f-bb19-bd43ccfff0a7` |
| ES | Laredo Heat | 11 | US Open Cup [US] × 11 | `01a255a5-f4b9-77bf-a145-024360b83c31` |
| ES | San Fernando Valley | 2 | US Open Cup [US] × 2 | `01a255a6-8371-7228-a354-68429d4bfffe` |
| FI | Rio Grande Valley | 253 | USL Championship [US] × 250; US Open Cup [US] × 3 | `01a2509f-1a76-7010-a8aa-114a0268e3fd` |
| FR | New Orleans Jesters | 1 | US Open Cup [US] × 1 | `01a255a6-6c72-7250-aa4d-46722432c094` |
| GB | Penn | 245 | USL Championship [US] × 212; US Open Cup [US] × 33 | `01a2509f-1e19-72bf-8aaf-f4a0cbc02335` |
| GB | Washington Athletic | 1 | US Open Cup [US] × 1 | `01a255a5-9b04-757a-9c79-8e91c859c409` |
| GE | Georgia Revolution | 6 | US Open Cup [US] × 6 | `01a255a5-d473-76b0-b948-effbf01bd22e` |
| GM | Aegean Hawks | 2 | US Open Cup [US] × 2 | `01a255a6-5959-7423-b1d0-6a49a4b97090` |
| GR | Boston Olympiakos | 1 | US Open Cup [US] × 1 | `01a255a5-5b17-7020-bce7-e6eb3286f2b8` |
| GU | Colorado Rovers | 2 | US Open Cup [US] × 2 | `01a255a6-5358-7303-a63d-8a7492bbd5b2` |
| GY | BYU Cougars | 2 | US Open Cup [US] × 2 | `01a255a6-5107-75ea-919e-002c7c4e17a5` |
| IT | Capo | 26 | NISA [US] × 23; US Open Cup [US] × 3 | `01a255a5-6864-755f-9e27-2cbaa774c155` |
| JM | Reno 1868 | 126 | USL Championship [US] × 122; US Open Cup [US] × 4 | `01a2509f-3b7d-7139-bc19-d9e1e4d2f966` |
| JM | Savannah Clovers | 26 | NISA [US] × 23; US Open Cup [US] × 3 | `01a255a5-b1f9-7527-9e49-9ee5862d0fac` |
| KY | CASL Elite | 1 | US Open Cup [US] × 1 | `01a255a5-dd9e-7097-a642-d108a9f8e0d9` |
| KY | PSA Elite | 9 | US Open Cup [US] × 9 | `01a255a6-2c2c-7493-999a-a12825fde62c` |
| LK | DV8 Defenders | 1 | US Open Cup [US] × 1 | `01a255a5-6036-71cf-91e1-0a71591c7fd4` |
| NO | Flint City Bucks | 17 | US Open Cup [US] × 17 | `01a255a5-6fec-759d-a913-3a143d2a67fa` |
| PA | San Francisco City | 3 | US Open Cup [US] × 3 | `01a255a6-71cd-73d6-93a6-c3aa5cd4b3f3` |
| PA | San Francisco Deltas | 37 | NASL [US] × 34; US Open Cup [US] × 3 | `01a255a5-8220-76bd-857a-de2478527dac` |
| PE | UDA Soccer | 2 | US Open Cup [US] × 2 | `01a255a6-6db8-7020-9e9e-a3c295454665` |
| SI | RWB Adria | 6 | US Open Cup [US] × 6 | `01a255a5-9d5a-7251-86ff-6cac5de4d745` |
| SV | California Utd Strikers | 3 | US Open Cup [US] × 3 | `01a255a5-ee39-77dc-ad99-54baeffb43bf` |
| SV | California Victory | 3 | US Open Cup [US] × 3 | `01a255a6-1d25-76dc-a78b-38f3bb6aa76e` |
| TR | Cal | 8 | US Open Cup [US] × 8 | `01a255a6-6a87-7252-be19-b37a40ed4679` |

## 5. B2 — cseh alsó ligás klubok rossz országkóddal (10 entitás, 76 meccs)

Cseh kupában és cseh alsó ligában játszanak, az országkódjuk BG, PL, SK vagy RS. A helyes ország: **CZ**.

| Ország | Entitás | Meccs | Versenyek | Entitás-azonosító |
|---|---|---|---|---|
| BG | Olympia HK - Kratonohy | 5 | Cup [CZ] × 5 | `01a2556c-66bf-729d-879c-b8e2acc4e4b8` |
| BG | Olympia Ráječko | 3 | Cup [CZ] × 3 | `01a2556b-dcae-7500-991e-b029de26a42e` |
| BG | Slavoj Olympia Bruntál | 28 | 4. liga [CZ] × 22; Cup [CZ] × 6 | `01a25022-2bc3-778d-85f7-08b16c6ad3dc` |
| PL | Kunice | 11 | Cup [CZ] × 11 | `01a2556c-5246-70ed-9a1f-801c1bc88eac` |
| PL | Odra Petřkovice | 12 | Cup [CZ] × 12 | `01a2556c-08f0-748e-b460-1845bbc1895e` |
| RS | Nový Bor | 10 | Cup [CZ] × 10 | `01a2556c-7659-76cb-941c-d27c033cf350` |
| SK | Dolany | 4 | Cup [CZ] × 4 | `01a2556b-f318-7733-8c97-d460d0ede02b` |
| SK | Dukla Jižní Město | 1 | Cup [CZ] × 1 | `01a2556b-aebd-74f2-b3c1-d8973b892603` |
| SK | Poruba | 1 | Cup [CZ] × 1 | `01a2556b-d8b0-74bb-9933-3b7226c592c5` |
| SK | Rájec-Jestrebí | 1 | Cup [CZ] × 1 | `01a2556c-0d65-764e-b063-09ced16c6ad1` |

## 6. B3 — egyedi esetek (34 entitás, 14 048 meccs)

| Ország | Entitás | Meccs | Verseny | Javasolt ország | Entitás-azonosító |
|---|---|---|---|---|---|
| AE | Al Wahda Aden | 26 | Yemeni League [YE] × 26 | YE | `01a26470-3445-71f0-8781-df5afc31eb17` |
| AE | Al Wahda San'a | 26 | Yemeni League [YE] × 26 | YE | `01a26470-3529-777c-bf7f-98235a95e6e9` |
| AR | Argentina | 2 | Portugal Cup [PT] × 2 | PT vagy törlés | `01a1e8a9-886b-76ea-91b8-4a497648ea6c` |
| AT | Hard Rock | 36 | Premier Division [GD] × 36 | GD | `01a26486-b554-72dd-a0dd-f42e88a3807a` |
| AU | Panthers | 28 | BVIFA National League [VG] × 28 | VG | `01a264a3-3d5d-7750-9524-dd878682f218` |
| CD | Aigles du Congo | 1 | Ligue 1 [CG] × 1 | CG | `01a1fa59-c6a3-72ea-af6d-7e96f5ff5801` |
| CR | Costa Rica | 2 | Copa do Brasil [BR] × 2 | BR vagy törlés | `01a1e8a9-8887-7295-a215-637bf7e14836` |
| DK | CSC Champa | 38 | Lao League [LA] × 38 | LA | `01a255b2-9346-71cf-8afb-6c2f5c3fc497` |
| ES | Old Madrid | 28 | BVIFA National League [VG] × 28 | VG | `01a264a3-3a9d-7791-8d2a-509c1c2d8bdb` |
| GB | Arsenal | 4618 | First Division (1888–1992) [GB-ENG] × 3052; Premier League [GB-ENG] × 1343; Premier League [BY] × 112; FA Cup [GB-ENG] × 36; League One [GB-ENG] × 28; Division d'Honneur [GP] × 26; Championship [GB-ENG] × 12; National League [GB-ENG] × 3; EFL Cup [GB-ENG] × 2; League Two [GB-ENG] × 2; English Premier League [GB-ENG] × 1; Community Shield [GB-ENG] × 1 | verseny-ország hiba, nem csapat-ország (lásd B4) | `01a1da40-aae1-7149-b6eb-f436150d150f` |
| GB | Crystal Palace | 1916 | Championship [GB-ENG] × 793; Premier League [GB-ENG] × 691; First Division (1888–1992) [GB-ENG] × 364; FA Cup [GB-ENG] × 28; League One [GB-ENG] × 17; Super League [LK] × 14; League Two [GB-ENG] × 5; EFL Cup [GB-ENG] × 2; English Premier League [GB-ENG] × 1; National League [GB-ENG] × 1 | verseny-ország hiba, nem csapat-ország (lásd B4) | `01a1da40-aacf-77f9-8d2a-dce5675f11f7` |
| GB | Dep. Quindio | 1 | Primera B [CO] × 1 | CO | `01a25bfe-3eca-76b5-be72-5d5786b7603f` |
| GB | Independiente SF | 2 | Primera A: Clausura [CO] × 2 | CO | `01a25a70-e0c9-746a-b6fe-192f02f88389` |
| GB | Liverpool | 5052 | First Division (1888–1992) [GB-ENG] × 2972; Premier League [GB-ENG] × 1342; Liga AUF [UY] × 647; FA Cup [GB-ENG] × 45; League One [GB-ENG] × 24; National League [GB-ENG] × 8; Championship [GB-ENG] × 6; League Two [GB-ENG] × 3; Liga AUF Uruguaya Clausura [UY] × 2; EFL Cup [GB-ENG] × 2; FA Kupa [GB-ENG] × 1 | verseny-ország hiba, nem csapat-ország (lásd B4) | `01a1da40-aac5-7020-949a-01d3a4d972d0` |
| GB | Port Vale | 1798 | League One [GB-ENG] × 753; League Two [GB-ENG] × 558; Championship [GB-ENG] × 283; First Division (1992–2004) [GB-ENG] × 91; EFL Trophy [GB-ENG] × 54; FA Cup [GB-ENG] × 34; Thai League [TH] × 17; EFL Trophy - Northern Group D [GB-ENG] × 3; National League [GB-ENG] × 2; Second Division (1992–2004) [GB-ENG] × 2; EFL Cup [GB-ENG] × 1 | verseny-ország hiba, nem csapat-ország (lásd B4) | `01a1e934-24e0-76c1-b456-1bafd41fe030` |
| GB-SCT | SAB Spartans | 36 | Premier Division [GD] × 36 | GD | `01a26486-b232-76ca-bcb8-3da82f47cb2f` |
| GT | Municipal Limeño | 31 | El Salvador Primera Division Apertura [SV] × 31 | SV | `01a2649c-d6d2-7746-b9d1-5ddc531ed58f` |
| GU | Islanders | 28 | BVIFA National League [VG] × 28 | VG | `01a264a3-3c81-7724-b93f-5da2bf5fce96` |
| HR | Vitez | 154 | Premijer Liga [BA] × 154 | BA | `01a25ab3-9f88-7469-bb57-f42a3afcdd04` |
| IN | Sungai Ara | 2 | Liga A1 [MY] × 2 | MY | `01a264a2-6d3a-76cd-a86c-39a1906390de` |
| IND | Rajasthan United | 1 | I League [IN] × 1 | IN (kód-javítás) | `01a1fdc9-3a1f-7218-b80f-1cf688c030e2` |
| IS | SLNA U19 | 13 | U19 Championship [VN] × 13 | VN | `01a264a7-1963-71ca-af59-7a7d5a5944a4` |
| JO | Jazeera | 23 | Somali Premier League [SO] × 23 | SO | `01a264a4-0e1d-74d5-823b-ead32015443a` |
| KSA | Al Nassr | 1 | Saudi Pro League [SA] × 1 | SA (kód-javítás) | `01a1fdc9-3a33-7412-a2cb-1a0449c85efc` |
| LB | Al Salam | 1 | Sultan Cup [OM] × 1 | OM | `01a25c12-23b4-776d-b287-8e3c4ec28a22` |
| MX | Mexico | 1 | Copa del Rey [ES] × 1 | ES vagy törlés | `01a1fa03-1dc6-7593-beaa-7d78598bc462` |
| PT | Casa de Portugal | 25 | 1a Divisió [AD] × 25 | AD | `01a25055-6321-7234-b50c-92e1941226e1` |
| QA | Khor Fakkan U18 | 22 | U18 League [AE] × 22 | AE | `01a255eb-93dd-732c-9ac8-f30c4fc3c0bf` |
| RO | Scholars International | 33 | CIFA Premier League [KY] × 33 | KY vagy FR | `01a255fb-e3b0-71c0-8b63-6db7870e91e1` |
| RO | Vénus | 3 | Coupe de France [FR] × 3 | KY vagy FR | `01a25532-3579-72cd-8cb6-7da18da52c2b` |
| ROM | CS Dinamo Bucuresti | 1 | Liga II [RO] × 1 | RO (kód-javítás) | `01a1fdc9-398c-7739-8300-10725611932b` |
| SV | Dragon | 6 | Coupe de France [FR] × 6 | FR | `01a25530-e436-769d-a2c4-99db29bf4aeb` |
| TR | FAS | 30 | El Salvador Primera Division Apertura [SV] × 30 | SV | `01a25a37-5c26-7355-b92a-18b6fc2611a6` |
| ZA | Royal Blues | 63 | Taiwan Football Premier League [TW] × 63 | TW | `01a250a7-041c-744c-a0ce-8293bb520c5f` |

Kiemelt esetek:

- **Arsenal, Liverpool, Crystal Palace, Port Vale** (`GB`): a GB vs GB-ENG kódpár miatt kerültek a listára. Az Arsenalnál 112 meccs „Premier League [BY]”, a Liverpoolnál 647 meccs „Liga AUF [UY]” versenyben van: ez **verseny-ország hiba**, nem csapat-ország hiba (B4).
- **Argentina, Costa Rica, Mexico** válogatott rossz kupában (Portugal Cup, Copa do Brasil, Copa del Rey): valószínűleg hibás sor, nem ország-javítás kell.
- **Al Wahda Aden / Al Wahda San'a** (`AE`): jemeni klubok, a helyes ország `YE`.

## 7. B4 — verseny-ország hibák (külön szelet)

Nem a csapat országa rossz, hanem a versenyé. Példák a listáról:

- `Premier League` [BY] az Arsenalnál (112 meccs) — valószínűleg fehérorosz liga rossz névvel vagy rossz verseny-hozzárendelés;
- `Liga AUF` [UY] a Liverpoolnál (647 meccs);
- `Premier League` [SG] és `Singapore Premier League` [SG] ugyanarra a ligára (Albirex Niigata S, Harimau Muda B).

## 8. C — GB-kódpár, nem hiba (1 349 entitás, 323 157 meccs)

A csapat országa `GB`, a versenyé `GB-ENG`, `GB-SCT`, `GB-WLS` vagy `GB-NIR`. Ez a kódrendszer eltérése, nem adathiba. Két lehetőség:

1. a csapatok országát a verseny alországára állítjuk (GB → GB-ENG stb.);
2. a GB-ENG/SCT/WLS/NIR kódot GB-re képezzük le a riportokban.

Ez nagy volumenű változás (1 349 entitás), ezért külön döntés kell rá. A listában 4 GB-entitás van (Arsenal, Crystal Palace, Liverpool, Port Vale), mert náluk idegen verseny is szerepel.

## 9. Nem szabványos országkódok

A `core.country` táblában ezek a kódok nem ISO 3166-1 alpha-2 szerintiek:

| Kód | Név | Státusz | Javaslat |
|---|---|---|---|
| `GB-ENG` | Anglia | szándékos alország | megtartható, de a riportokban kezelni kell |
| `GB-NIR` | Észak-Írország | szándékos alország | ugyanaz |
| `GB-SCT` | Skócia | szándékos alország | ugyanaz |
| `GB-WLS` | Wales | szándékos alország | ugyanaz |
| `KSA` | KSA | **hibás** — Szaúd-Arábia | `SA`; érintett: Al Nassr `01a1fdc9-…` |
| `ROM` | ROM | **hibás** — Románia | `RO`; érintett: CS Dinamo Bucuresti `01a1fdc9-…` |
| `IND` | IND | **hibás** — India | `IN`; érintett: Rajasthan United `01a1fdc9-…` |
| `TAI` | Taiwan | **hibás** — Taiwan | `TW` (a versenykód már TW) |
| `INT` | INT | gyűjtő | nem ország; nem használható csapat-országként |
| `XX` | ismeretlen | gyűjtő | maradhat, de nem „ismert ország” |

## 10. Javasolt sorrend

1. Kód-javítás: `KSA → SA`, `ROM → RO`, `IND → IN`, `TAI → TW` (négy kód, kis volumen).
2. B1: 39 amerikai klub országa `US` (1 080 meccs).
3. B2: 10 cseh klub országa `CZ` (76 meccs).
4. B3: 34 egyedi eset, egyenként ellenőrzött forrással.
5. B4: verseny-ország hibák (Arsenal, Liverpool stb.) — külön szelet.
6. C: GB-kódpár döntés (1 349 entitás) — nagy volumenű, külön jóváhagyás.

## 11. Nem ellenőrzött

- A 113 entitás egyikénél sem néztem meg a forrás-oldalt (refek, aliasok); a besorolás a verseny és a csapat országkódjára épül.
- A `Premier League [BY]` és `Liga AUF [UY]` versenyek valódi tartalma nem lett ellenőrizve.
- A 107-es szám forrása nem tisztázott.

