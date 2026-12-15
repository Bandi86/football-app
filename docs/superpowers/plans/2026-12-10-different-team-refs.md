# „Más csapatra mutató" team-refek — szabály és lista (2026-12-10)

## 1. Szabály (determinisztikus, nem hasonlóság)

Egy **aktív team-ref** akkor számít „más csapatra mutatónak", ha **mindkettő** igaz:

1. **Ország-egyezés:** a forrás megadott országkódja
   (`review_queue.context->>'country_code'`) és a cél team országkódja
   (`core.team.country_id -> core.country.code`) is ismert kétbetűs ISO-kód,
   és **nem egyezik**. A GB / GB-SCT / GB-WLS hármas egy országnak számít.
2. **Név-token egyezés:** a két név normalizált token-halmaza **diszjunkt**.
   Normalizálás: kisbetű, ékezet levetése; token = 2+ karakteres szó; a
   generikus tokenek (fc, cf, sc, afc, fk, cd, ac, club, …) kimaradnak.

Nincs hasonlósági pontszám, nincs fuzzy illesztés. A szabály SQL-je a
dokumentum végén van, újrafuttatható.

## 2. Számok

| Mutató | Érték |
|---|---|
| Aktív team-ref review-sorral | 24 849 |
| Csak név-token diszjunkt | 815 sor / 217 entitás |
| Csak ország eltér (név egyezik) | 128 sor |
| **Mindkettő (a lista)** | **395 sor / 101 entitás / 136 pár** |

A 224-es szám ettől eltér: valószínűleg más pillanatkép vagy más
normalizálás. A fenti szám a mai adatból jön, a mellékelt SQL-lel
ellenőrizhető.

## 3. A lista (136 pár, ellenőrizhető ref-id-vel)

| # | Forrásnév | Cél (kanonikus) | Forrás-ország | Cél-ország | Forrás | ref-id (minta) |
|---|---|---|---|---|---|---|
| 1 | Algeria | Togo | DZ | TG | soccerway | `01a1e8a9-890b-7361-b1d4-a3a43b3a03f2` |
| 2 | Angola | South Sudan | AO | SS | soccerway | `01a1e8a9-8910-7255-a8b0-659c62d1b948` |
| 3 | Armenia U17 | Luxembourg | AM | LU | soccerway | `01a1e8a9-88bc-7610-a72d-fe9ec669970a` |
| 4 | Aruba | Martinique | AW | MQ | soccerway | `01a1e8a9-88a6-705a-ad57-0fa43c0432b5` |
| 5 | AS New Soger | Lubumbashi Sport | CG | CD | soccerway | `01a1e8a9-8897-74db-9785-3a143cb43225` |
| 6 | Australia | Jordan | AU | JO | soccerway | `01a1e8a9-885e-7620-977a-ecbc5b767581` |
| 7 | Azerbaijan U19 | Faroe Islands | AZ | FO | soccerway | `01a1e8a9-88e0-76e2-8e9a-59a71e2fd38a` |
| 8 | Bahrain | China | BH | CN | soccerway | `01a1e8a9-886d-7620-9645-9c7fe30d84d4` |
| 9 | Barbados | Saint Lucia | BB | LC | soccerway | `01a1e8a9-88aa-7493-93d8-60367c7fd263` |
| 10 | Belgium U19 | Scotland | BE | GB | soccerway | `01a1e8a9-88c6-7056-9b2f-3b5cfb32a691` |
| 11 | Bolivia | Ecuador | BO | EC | soccerway | `01a1e8a9-8888-76c6-a4ca-29e2c4e459ee` |
| 12 | Bonaire | Saint Kitts and Nevis | BQ | KN | soccerway | `01a1e8a9-88a8-75d3-a0ea-c73f672dae12` |
| 13 | Bosnia and Herzegovina U19 | Denmark | BA | DK | soccerway | `01a1e8a9-88d5-7577-93e1-a01404b2c930` |
| 14 | Botswana U23 | Guinea | BW | GN | soccerway | `01a1e8a9-88fe-7743-8bc5-9349a5762e38` |
| 15 | Brazil | Singapore | BR | SG | soccerway | `01a1e8a9-8884-7644-94f4-c5a3bfa498ec` |
| 16 | Brunei U17 | Kuwait | BN | KW | soccerway | `01a1e8a9-88f3-7177-9893-92fe6e9388bb` |
| 17 | Bulgaria U19 | Moldova | BG | MD | soccerway | `01a1e8a9-88dd-74f2-84bf-1c54620a195a` |
| 18 | Burkina Faso | Mauritania | BF | MR | soccerway | `01a1e8a9-8913-715b-8855-970e0ca8bbd7` |
| 19 | Canada | Guatemala | CA | GT | soccerway | `01a1e8a9-889f-7296-8a41-fed2b64b10dc` |
| 20 | Cape Verde | Liberia | CV | LR | soccerway | `01a1e8a9-8911-73ff-83fb-e0eba93b659a` |
| 21 | China | Bahrain | CN | BH | soccerway | `01a1e8a9-8882-72db-9400-acf71a3d41cd` |
| 22 | China | Mauritania | CN | MR | soccerway | `01a1e8a9-8913-715b-8855-970e0ca8bbd7` |
| 23 | China U19 | South Korea | CN | KR | soccerway | `01a1e8a9-888a-7328-bc6c-b0b4ea374180` |
| 24 | Comoros | Congo | KM | CG | soccerway | `01a1e8a9-8918-7618-9067-b50460c31398` |
| 25 | Congo | Comoros | CG | KM | soccerway | `01a1e8a9-8913-715b-8855-970b804626a5` |
| 26 | Cook Islands | Tahiti | CK | PF | soccerway | `01a1e8a9-8881-772a-b150-b3951a4cab5e` |
| 27 | Croatia U19 | Netherlands | HR | NL | soccerway | `01a1e8a9-88c8-748a-af23-e94ab31c0011` |
| 28 | Czech Republic U17 | Switzerland | CZ | CH | soccerway | `01a1e8a9-8860-7310-a8ea-d16cd0b3a808` |
| 29 | Czech Republic U19 | Hungary | CZ | HU | soccerway | `01a1e8a9-88c5-70d7-97e5-836695d9a59a` |
| 30 | Denmark U17 | Iran | DK | IR | soccerway | `01a1e8a9-88f3-7177-9893-92fb4a105c4c` |
| 31 | Denmark U21 | Netherlands | DK | NL | soccerway | `01a1e8a9-88e4-7167-93bd-6eeb134f72b0` |
| 32 | Dominica | Cayman Islands | DM | KY | soccerway | `01a1e8a9-88a8-75d3-a0ea-c742c9086122` |
| 33 | Dominica | Uruguay | DM | UY | soccerway | `01a1e8a9-885b-7516-89b2-c850078ab665` |
| 34 | Dominican Republic | Uruguay | DO | UY | soccerway | `01a1e8a9-885b-7516-89b2-c850078ab665` |
| 35 | DR Congo | Sierra Leone | CD | SL | soccerway | `01a1e8a9-891c-73be-880a-aaaf27f60e5f` |
| 36 | DR Congo U23 | Nigeria | CD | NG | soccerway | `01a1e8a9-8903-76a0-9bb0-71362a5dd373` |
| 37 | Dux Logroño | Logrono W | XX | ES | research | `01a1fd96-3596-7283-961c-1c53e4d54e8b` |
| 38 | Ecuador | Bolivia | EC | BO | soccerway | `01a1e8a9-8866-77ae-9268-3fa1bb75ad2f` |
| 39 | Egypt | Malawi | EG | MW | soccerway | `01a1e8a9-8909-7052-9e58-1b8bb9e66388` |
| 40 | England U19 | Austria | GB | AT | soccerway | `01a1e8a9-88d1-755a-8601-a31479197767` |
| 41 | Equatorial Guinea U23 | Niger | GQ | NE | soccerway | `01a1e8a9-8907-7576-84c6-3c1ac52f40e2` |
| 42 | Estonia U19 | Slovakia | EE | XX | soccerway | `01a1e8a9-88db-7714-8eea-3aed21b7e3e2` |
| 43 | Ethiopia U23 | Morocco | ET | MA | soccerway | `01a1e8a9-8900-7222-bf81-aee9515583a6` |
| 44 | Faroe Islands U19 | Azerbaijan | FO | AZ | soccerway | `01a1e8a9-88d8-71af-8970-19a4ab6f8dea` |
| 45 | Finland U21 | Ireland | FI | IE | soccerway | `01a1e8a9-88e3-717a-860f-0254c8ddcb70` |
| 46 | France U19 | Greece | FR | GR | soccerway | `01a1e8a9-88cc-7419-ba05-a82755535d44` |
| 47 | Gabon | Lesotho | GA | LS | soccerway | `01a1e8a9-890e-7150-990f-e6423c952f31` |
| 48 | Gambia | Ivory Coast | GM | CI | soccerway | `01a1e8a9-8916-71cd-bad6-c45afaa45f7c` |
| 49 | Germany U17 | Northern Ireland | DE | GB | soccerway | `01a1e8a9-88ba-750d-be75-2453c5e711f9` |
| 50 | Germany U19 | Lithuania | DE | LT | soccerway | `01a1e8a9-88d3-76a9-8486-641c4135ef81` |
| 51 | Guadalajara | Chivas | ES | MX | research | `01a1fc04-e10e-720b-bb68-88471f8e82e2` |
| 52 | Guam U17 | Malaysia | GU | MY | soccerway | `01a1e8a9-88e8-7493-bafc-1fcdcfcc2c8d` |
| 53 | Guatemala | Canada | GT | CA | soccerway | `01a1e8a9-889f-7296-8a41-fecf6532eae8` |
| 54 | Guinea U23 | Botswana | GN | BW | soccerway | `01a1e8a9-8900-7222-bf81-aeec76fd9a07` |
| 55 | Honduras | Kuwait | HN | KW | soccerway | `01a1e8a9-8876-72ff-a896-203359fdc4c5` |
| 56 | India U17 | Palestine | IN | PS | soccerway | `01a1e8a9-88ec-77be-87c2-84260df3e8e4` |
| 57 | Iran | Iraq | IR | IQ | soccerway | `01a1e8a9-887e-7561-8765-27c7c34d6ff3` |
| 58 | Iraq | Iran | IQ | IR | soccerway | `01a1e8a9-8858-7058-8778-0f4a5f994f06` |
| 59 | Ireland U19 | Norway | IE | NO | soccerway | `01a1e8a9-88c7-76df-bc98-67e694503e59` |
| 60 | Ivory Coast | Gambia | CI | GM | soccerway | `01a1e8a9-890d-7473-8c56-2100303f407f` |
| 61 | Jordan | Australia | JO | AU | soccerway | `dc05a38f-b3c3-49fa-9635-0c1da53c5ec6` |
| 62 | Jordan U17 | Iran | JO | IR | soccerway | `01a1e8a9-88f3-7177-9893-92fb4a105c4c` |
| 63 | Jordan U23 | United Arab Emirates | JO | AE | soccerway | `01a1e8a9-888b-72f8-bf39-9e974313a49b` |
| 64 | Kazakhstan U19 | Kosovo | KZ | XK | soccerway | `01a1e8a9-88d0-736e-90d9-3af152b96257` |
| 65 | Kenya | South Africa | KE | ZA | soccerway | `01a1e8a9-8911-73ff-83fb-e0e8e14f1a53` |
| 66 | Kosovo U19 | Kazakhstan | XK | KZ | soccerway | `01a1e8a9-88c9-75ba-84d0-081cad72f017` |
| 67 | Kuwait | Honduras | KW | HN | soccerway | `01a1e8a9-886a-7388-be12-2b25fa6853c9` |
| 68 | Kuwait U17 | Brunei | KW | BN | soccerway | `01a1e8a9-88e9-74d8-8183-ea5a897fb9ef` |
| 69 | Kuwait U23 | Saudi Arabia | KW | SA | soccerway | `01a1e8a9-8877-72de-80e8-25df8424395c` |
| 70 | Kyrgyzstan U17 | Yemen | KG | YE | soccerway | `01a1e8a9-88f2-76b4-8f5b-7176b506fdb0` |
| 71 | Lesotho | Gabon | LS | GA | soccerway | `01a1e8a9-8910-7255-a8b0-659f8afb366e` |
| 72 | Liberia | Cape Verde | LR | CV | soccerway | `01a1e8a9-8914-7729-b56d-4576d11807bb` |
| 73 | Lithuania U19 | Germany | LT | DE | soccerway | `01a1e8a9-88d0-736e-90d9-3af47ee9295a` |
| 74 | Luxembourg U19 | Poland | LU | PL | soccerway | `01a1e8a9-88dc-73ef-80e0-51a4d4bbf3d6` |
| 75 | Madagascar U23 | South Africa | MG | ZA | soccerway | `01a1e8a9-88fc-7058-bc5f-6baa16698370` |
| 76 | Malawi | Egypt | MW | EG | soccerway | `01a1e8a9-890e-7150-990f-e6455e91f574` |
| 77 | Malaysia | Yemen | MY | YE | soccerway | `01a1e8a9-8883-775b-8f35-de23c99fe4e7` |
| 78 | Mali | Rwanda | ML | RW | soccerway | `01a1e8a9-891a-72bc-b088-5b2810a1ff84` |
| 79 | Malta U17 | Netherlands | MT | NL | soccerway | `01a1e8a9-88b0-7552-8ecb-7891875c0870` |
| 80 | Malta U19 | North Macedonia | MT | MK | soccerway | `01a1e8a9-88d7-70f7-8aa1-afea27f67b2c` |
| 81 | Martinique | Aruba | MQ | AW | soccerway | `01a1e8a9-88a7-710a-833c-2171c8d8fa20` |
| 82 | Mexico U23 | South Korea | MX | KR | soccerway | `01a1e8a9-8889-7300-8f23-ee6868419bc9` |
| 83 | Moldova U19 | Bulgaria | MD | BG | soccerway | `01a1e8a9-88e1-7520-959e-cd221d6ebc2d` |
| 84 | Montenegro U17 | Poland | ME | PL | soccerway | `01a1e8a9-88be-744a-8784-c2757feabde9` |
| 85 | Morocco | Niger | MA | NE | soccerway | `01a1e8a9-8917-7049-a755-6d9838eb99a7` |
| 86 | Morocco U23 | Ethiopia | MA | ET | soccerway | `01a1e8a9-88fd-75ef-ad6e-61d91ac591bc` |
| 87 | Netherlands U17 | Malta | NL | MT | soccerway | `01a1e8a9-88bf-708f-8f0d-efbf2a582ba7` |
| 88 | Netherlands U18 | Sweden | NL | SE | soccerway | `01a1e8a9-885f-763e-82ce-5a5cfa0f0fff` |
| 89 | Netherlands U21 | Denmark | NL | DK | soccerway | `01a1e8a9-88e4-7167-93bd-6eeef76539c0` |
| 90 | Niger | Morocco | NE | MA | soccerway | `01a1e8a9-8916-71cd-bad6-c4575664698d` |
| 91 | Niger U23 | Equatorial Guinea | NE | GQ | soccerway | `01a1e8a9-88ff-75d4-bb29-79248c71c1e3` |
| 92 | Nigeria | Tanzania | NG | TZ | soccerway | `01a1e8a9-8914-7729-b56d-45792f3f9045` |
| 93 | North Macedonia U19 | Malta | MK | MT | soccerway | `01a1e8a9-88d4-772c-910e-eeb0473f89da` |
| 94 | Northern Ireland U17 | Germany | GB | DE | soccerway | `01a1e8a9-88bb-76b6-923c-c05c7ba678bb` |
| 95 | Norway U19 | Ireland | NO | IE | soccerway | `01a1e8a9-88c9-75ba-84d0-0819a7501900` |
| 96 | Norway U21 | Portugal | NO | PT | soccerway | `01a1e8a9-8875-723f-a28d-bc00e993bbbf` |
| 97 | Palestine U17 | India | PS | IN | soccerway | `01a1e8a9-88f5-7581-a120-44dda9a09a9d` |
| 98 | Poland U19 | Luxembourg | PL | LU | soccerway | `01a1e8a9-88d6-73b6-8573-bfcf439c5683` |
| 99 | Poland U20 | Romania | PL | RO | soccerway | `01a1e8a9-88ad-7306-8d0f-be2b98921174` |
| 100 | Portugal U17 | Serbia | PT | RS | soccerway | `01a1e8a9-88b8-758e-ab92-c6d3afec2c7b` |
| 101 | Portugal U19 | Sweden | PT | SE | soccerway | `01a1e8a9-88c4-70a1-bfd5-d90d0303c73c` |
| 102 | Portugal U21 | Norway | PT | NO | soccerway | `01a1e8a9-8883-775b-8f35-de26c726558e` |
| 103 | Qatar | South Korea | QA | KR | soccerway | `01a1e8a9-887f-76a3-a248-8cf302dc1ada` |
| 104 | Romania U20 | Poland | RO | PL | soccerway | `01a1e8a9-88ad-7306-8d0f-be281f107eed` |
| 105 | Rwanda | Mali | RW | ML | soccerway | `01a1e8a9-890c-7393-ac46-1f9fa02a9680` |
| 106 | Saint Kitts and Nevis | Bonaire | KN | BQ | soccerway | `01a1e8a9-88a9-7582-b47c-f196e82fb4d2` |
| 107 | Saint Lucia | Barbados | LC | BB | soccerway | `01a1e8a9-88a9-7582-b47c-f193e3751e8a` |
| 108 | San Marino U17 | Hungary | SM | HU | soccerway | `01a1e8a9-88b4-7088-91af-b0118f1f191c` |
| 109 | San Marino U19 | Georgia | SM | GE | soccerway | `01a1e8a9-88de-76c1-81fe-73a1f13a8523` |
| 110 | Saudi Arabia U23 | Kuwait | SA | KW | soccerway | `01a1e8a9-8873-763d-9400-3edbfd46f759` |
| 111 | Senegal U23 | South Sudan | SN | SS | soccerway | `01a1e8a9-8906-76d4-8a2b-055211224e1f` |
| 112 | Serbia U17 | Portugal | RS | PT | soccerway | `01a1e8a9-88b4-7088-91af-b00ec018c646` |
| 113 | Singapore | Brazil | SG | BR | soccerway | `01a1e8a9-8880-7568-9cd8-8e382f328407` |
| 114 | Slovakia U19 | Estonia | SK | EE | soccerway | `01a1e8a9-88dd-74f2-84bf-1c577a2d199a` |
| 115 | South Africa | Kenya | ZA | KE | soccerway | `01a1e8a9-8918-7618-9067-b50185b34d6e` |
| 116 | South Africa U23 | Madagascar | ZA | MG | soccerway | `01a1e8a9-88fd-75ef-ad6e-61dcdf659f34` |
| 117 | South Korea | Qatar | KR | QA | soccerway | `01a1e8a9-8855-7307-9b21-7a3896b166e5` |
| 118 | South Korea U19 | China | KR | CN | soccerway | `01a1e8a9-885a-74d7-b6df-f4ac28738f23` |
| 119 | South Sudan | Angola | SS | AO | soccerway | `01a1e8a9-8909-7052-9e58-1b8e13bb6c20` |
| 120 | South Sudan U23 | Senegal | SS | SN | soccerway | `01a1e8a9-88fc-7058-bc5f-6bad5a093096` |
| 121 | Sweden U18 | Netherlands | SE | NL | soccerway | `01a1e8a9-8874-7179-b962-dcba51865f61` |
| 122 | Sweden U19 | Portugal | SE | PT | soccerway | `01a1e8a9-88d2-70a8-9b0d-96685ea7bcbd` |
| 123 | Syria | United Arab Emirates | SY | AE | soccerway | `01a1e8a9-887d-720f-8af0-eed631618c59` |
| 124 | Syria U17 | United Arab Emirates | SY | AE | soccerway | `01a1e8a9-88f0-769d-bd4a-adc9c09ed68c` |
| 125 | Tahiti | Cook Islands | PF | CK | soccerway | `01a1e8a9-888c-7121-834c-57b6538dc201` |
| 126 | Tajikistan | Thailand | TJ | TH | soccerway | `01a1e8a9-8847-7671-b8c1-e07a39b0b4ac` |
| 127 | Tanzania | Nigeria | TZ | NG | soccerway | `01a1e8a9-8917-7049-a755-6d9b12195584` |
| 128 | Thailand | Tajikistan | TH | TJ | soccerway | `01a1e8a9-8852-7131-ad3e-0525070c83b2` |
| 129 | Togo | Algeria | TG | DZ | soccerway | `01a1e8a9-890b-7361-b1d4-a3a7e6c70a47` |
| 130 | Turkey U18 | Germany | TR | DE | soccerway | `01a1e8a9-8861-7125-a1f8-9918838bea10` |
| 131 | United Arab Emirates | Syria | AE | SY | soccerway | `01a1e8a9-8870-7029-a94f-52978a93f691` |
| 132 | United Arab Emirates U17 | Syria | AE | SY | soccerway | `01a1e8a9-88ea-7554-a02f-241729264be2` |
| 133 | United States U20 | Paraguay | US | PY | soccerway | `01a1e8a9-8857-75a7-a25a-c1ce44fe9cc7` |
| 134 | Uruguay | Dominican Republic | UY | DO | soccerway | `01a1e8a9-8867-74b6-820f-b7a1d862a9db` |
| 135 | USA U20 | Paraguay | US | PY | soccerway | `01a1e8a9-8857-75a7-a25a-c1ce44fe9cc7` |
| 136 | Yemen U17 | Kyrgyzstan | YE | KG | soccerway | `01a1e8a9-88e7-766e-b6c0-72d9cdd9ee07` |

## 4. Minták magyarázattal

- **Nemzeti csapatok, rossz oldal:** `Algeria` → `Togo` (DZ→TG), `Bahrain` →
  `China` (BH→CN), `Bolivia` → `Ecuador` (BO→EC). Két válogatott meccsénél a
  hivatkozás a másik csapatra mutat.
- **Korosztály keveredés:** `Azerbaijan U19` → `Faroe Islands` (AZ→FO),
  `Belgium U19` → `Scotland` (BE→GB), `Yemen U17` → `Kyrgyzstan` (YE→KG).
- **Klub, más ország ligája:** `AS New Soger` → `Lubumbashi Sport` (CG→CD).

## 5. Nem ebbe a listába tartozik

- **Országkód-formátum:** pl. `FC Syunik` (ARM) → `Syunik` (AM). Ugyanaz az
  ország, 3 vs 2 betűs kód. 8 sor, nem hiba, hanem kód-normalizálás.
- **Név-token eltér, ország egyezik:** 420 sor. Ezek lehetnek ugyanazon klub
  más írásmódjai, ezért külön név-alias döntés kell rájuk.

## 6. A szabály SQL-je

```sql
-- "Más csapatra mutató" team-ref szabály (2026-12-10).
-- Determinisztikus, nem hasonlóság alapú.
CREATE OR REPLACE FUNCTION pg_temp.plain(n text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT translate(lower(coalesce(n,'')),
    'áàâäãåāăąéèêëēėęěíìîïīįóòôöõøōőúùûüūűůýÿñńçčćžšśğışţțđðłæ',
    'aaaaaaaaaeeeeeeeiiiiiooooooouuuuuuuuyncccczgisttddla')
$$;

CREATE OR REPLACE FUNCTION pg_temp.toks(n text) RETURNS text[] LANGUAGE sql IMMUTABLE AS $$
  SELECT coalesce(array_agg(DISTINCT t ORDER BY t), '{}')
    FROM unnest(regexp_split_to_array(pg_temp.plain(n), '[^a-z0-9]+')) t
   WHERE length(t) > 1
     AND t NOT IN ('fc','cf','sc','afc','fk','cd','ac','ca','club','de','of',
                   'the','sv','sk','bk','if','ff','bc','nk','hk','us','as','ss',
                   'ssc','kf','mfk','pfc','pfk','gks','lks','mks','ok')
$$;

CREATE TEMP VIEW base AS
SELECT r.id AS ref_id, r.source_id,
       q.proposed_name AS sname, e.canonical_name AS ename, e.id AS ent,
       pg_temp.toks(q.proposed_name) AS st, pg_temp.toks(e.canonical_name) AS et,
       upper(btrim(coalesce(q.context->>'country_code',''))) AS q_cc,
       coalesce(upper(c.code),'') AS e_cc,
       s.code AS source
  FROM identity.source_entity_ref r
  JOIN identity.review_queue q
    ON q.source_id = r.source_id AND q.entity_kind = 'team'
   AND q.source_entity_id = r.source_entity_id
  JOIN core.entity e ON e.id = r.entity_id AND e.kind = 'team'
  JOIN core.team t ON t.entity_id = e.id
  LEFT JOIN core.country c ON c.id = t.country_id
  LEFT JOIN ops.source s ON s.id = r.source_id
 WHERE r.entity_kind = 'team' AND r.status = 'active';
```
