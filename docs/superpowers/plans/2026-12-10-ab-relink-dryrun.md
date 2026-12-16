# A/B osztály — relink dry-run (2026-12-10)

Állapot: **dry-run, nem futott**. Adat nem változott.

## 1. Szabály (amit a dry-run használ)

A forrás-sor markeres nevet (`U<szám>`, `W`/`Women`/`női`) ír, de a mostani cél
entitás senior vagy férfi. Jelölt: azonos kisbetűs név, markere illik
(`age_group='youth'` U-nál, `gender='female'` nőinél), nincs merge, és nem a
mostani entitás. **Egy ref = egy sor** (a review-sorokat ref-re vonjuk össze,
különben egy ref többször szerepel).

- **A:** a forrás országkódja egyezik a jelölt országával (vagy üres).
- **B:** a jelölt országa más, mint a forrás kontextusa.

## 2. Eredmény

| Mutató | Érték |
|---|---|
| Markeres forrás-sor senior/férfi célon | 649 sor |
| Különböző ref | 161 |
| **Egy jelölt (relinkelhető)** | **149** (146 A, 3 B) |
| Két jelölt (kézi döntés) | 12 |
| Különböző új entitás | 129 |
| Olyan sor, ahol a mostani és az új entitás országa eltér | 89 |

A terv 285/229-es számai **sorokra** vonatkoztak (egy refhez több review-sor
tartozhat). Ref-re összevonva 149 relinkelhető sor van.

## 3. Megjegyzés a 89 „más ország" sorról

Ezeknél a mostani cél egy másik ország csapata (`Armenia U17` → `Luxembourg`,
`Azerbaijan U19` → `Faroe Islands`). A relink ezeket a helyes korosztályos
csapatra állítja. A jelenlegi link nagy valószínűséggel a fixture másik
oldalára mutat.

## 4. Kézi lista (12 ref, két jelölt)

Külön döntés kell: melyik entitás a helyes (a név azonos, de két entitás is
van, pl. `Argentina U17` férfi duplikátum).

## 5. A lista

| Forrásnév | Mostani cél | Mostani ország | Új ország | Osztály | ref-id | régi entitás | új entitás |
|---|---|---|---|---|---|---|---|
| Andorra U17 | Andorra | AD | AD | A | `01a1e8a9-88c2-7709-bd84-c23bbfe6a87a` | `01a1e3ca-1870-748a-a9b8-bcb0cdd6d588` | `01a1e8a9-88c2-7709-bd84-c23a2d467413` |
| Armenia U17 | Luxembourg | LU | AM | A | `01a1e8a9-88bc-7610-a72d-fe9ec669970a` | `01a1e3ca-18b3-736b-91df-7b1769bbce71` | `01a1e8a9-88bc-7610-a72d-fe9d25745b22` |
| Austria U19 | Austria | AT | AT | A | `01a1e8a9-88d1-755a-8601-a31479197767` | `01a1e88c-19ee-7753-b58e-5eff8569a43d` | `01a1e8a9-88d1-755a-8601-a313051809c7` |
| Azerbaijan U17 | Azerbaijan | AZ | AZ | A | `01a1e8a9-88b5-715e-90f4-dc3dc367e975` | `01a1e3ca-1873-7685-9c9b-01a69cf56283` | `01a1e8a9-88b5-715e-90f4-dc3c4470cd97` |
| Azerbaijan U19 | Faroe Islands | FO | AZ | A | `01a1e8a9-88e0-76e2-8e9a-59a71e2fd38a` | `01a1e3ca-18b0-756d-9446-b6b711d6707a` | `01a1e8a9-88e0-76e2-8e9a-59a674cb9e30` |
| Bahrain U17 | Bahrain | BH | BH | A | `01a1e8a9-88ed-77f4-baa7-8219fb0b2f1c` | `01a1e8a9-886c-7082-aca4-bdbca6a82c37` | `01a1e8a9-88ed-77f4-baa7-8218bad23362` |
| Belgium U19 | Scotland | GB | BE | A | `01a1e8a9-88c6-7056-9b2f-3b5cfb32a691` | `01a1e3ca-18b3-736b-91df-7b1d6e2ca3a4` | `01a1e8a9-88c5-70d7-97e5-83682f281b01` |
| Bosnia and Herzegovina U19 | Denmark | DK | BA | A | `01a1e8a9-88d5-7577-93e1-a01404b2c930` | `01a1e88c-19ed-77e7-b668-64fc29c038e8` | `01a1e8a9-88d5-7577-93e1-a013dfc057ed` |
| Botswana U23 | Guinea | GN | BW | A | `01a1e8a9-88fe-7743-8bc5-9349a5762e38` | `01a1e3d7-6654-7194-9f0a-1d5df091de51` | `01a1e8a9-88fe-7743-8bc5-934885d93a7a` |
| Brunei U17 | Kuwait | KW | BN | A | `01a1e8a9-88f3-7177-9893-92fe6e9388bb` | `01a1e8a9-886a-7388-be12-2b24090ac881` | `01a1e8a9-88f3-7177-9893-92fd26d29b57` |
| Brunei U17 | Kuwait | KW | BN | A | `01a1e8a9-88f3-7177-9893-92fe6e9388bb` | `01a1e8a9-886a-7388-be12-2b24090ac881` | `01a1e8a9-88f3-7177-9893-92fd26d29b57` |
| Bulgaria U17 | Bulgaria | BG | BG | A | `01a1e8a9-88ba-750d-be75-245675e14c53` | `01a1e3ca-18b1-7197-88de-d75bdebd9ece` | `01a1e8a9-88ba-750d-be75-245532f1a72b` |
| Bulgaria U19 | Moldova | MD | BG | A | `01a1e8a9-88dd-74f2-84bf-1c54620a195a` | `01a1e3ca-18ae-71e4-b6c2-1651550fcd91` | `01a1e8a9-88dd-74f2-84bf-1c5312d558cb` |
| Cameroon U23 | Cameroon | XX | CM | A | `01a1e8a9-8903-76a0-9bb0-7133ec6e217a` | `01a1fb4d-84ae-72ac-9363-dba4fc4ef8f9` | `01a1e8a9-8903-76a0-9bb0-713241a2e75f` |
| China U19 | China | CN | CN | A | `01a1e8a9-885a-74d7-b6df-f4ac28738f23` | `01a1e8a9-8882-72db-9400-acf624c21b17` | `01a1e8a9-888a-7328-bc6c-b0b3c63f0cf8` |
| China U19 | South Korea | KR | CN | A | `01a1e8a9-888a-7328-bc6c-b0b4ea374180` | `01a1e8a9-8855-7307-9b21-7a37d32e3688` | `01a1e8a9-888a-7328-bc6c-b0b3c63f0cf8` |
| Cong An Ha Noi | Công An Hà Nội | XX |  | A | `01a1f39f-a3cf-76ea-99a4-241056504f84` | `01a1fa03-e777-762c-9a1c-15448edff1a7` | `01a1fa59-ccea-73aa-8db7-f5ac66f2da35` |
| Costa Rica U17 | Costa Rica | CR | CR | A | `01a1e8a9-887b-74ab-8f61-6320761f5ce7` | `01a1e8a9-8887-7295-a215-637bf7e14836` | `01a1e8a9-887a-70ed-b54c-3fa158d0378c` |
| Croatia U19 | Netherlands | NL | HR | A | `01a1e8a9-88c8-748a-af23-e94ab31c0011` | `01a1e3ca-18b5-71ff-a1f2-e4afd658dc72` | `01a1e8a9-88c7-76df-bc98-67e8d9492935` |
| Czech Republic U17 | Switzerland | CH | CZ | A | `01a1e8a9-8860-7310-a8ea-d16cd0b3a808` | `01a1e3ca-18b4-77a3-b6b0-242c30285dce` | `01a1e8a9-8860-7310-a8ea-d16b02d91727` |
| Czech Republic U19 | Hungary | HU | CZ | A | `01a1e8a9-88c5-70d7-97e5-836695d9a59a` | `01a1e88c-19ea-713f-9af1-52ba6535c18e` | `01a1e8a9-88c5-70d7-97e5-83651e87cc74` |
| Denmark U17 | Denmark | DK | DK | A | `01a1e8a9-88b6-71d6-8fe8-305be6e8fe0c` | `01a1e88c-19ed-77e7-b668-64fc29c038e8` | `01a1e8a9-88b6-71d6-8fe8-305a1ee4bbe5` |
| Denmark U17 | Iran | IR | DK | A | `01a1e8a9-88f3-7177-9893-92fb4a105c4c` | `01a1e8a9-8858-7058-8778-0f49a24a4876` | `01a1e8a9-88b6-71d6-8fe8-305a1ee4bbe5` |
| Denmark U21 | Netherlands | NL | DK | A | `01a1e8a9-88e4-7167-93bd-6eeb134f72b0` | `01a1e3ca-18b5-71ff-a1f2-e4afd658dc72` | `01a1e8a9-88e3-717a-860f-0256f430a58e` |
| DR Congo U23 | Nigeria | NG | CD | A | `01a1e8a9-8903-76a0-9bb0-71362a5dd373` | `01a1e8a9-8914-7729-b56d-45788055f31a` | `01a1e8a9-8903-76a0-9bb0-7135c0069185` |
| Egypt U21 | Egypt | EG | EG | A | `01a1e8a9-886e-70e8-9116-121ff3b4efe6` | `01a1e8a9-8909-7052-9e58-1b8a29199666` | `01a1e8a9-886e-70e8-9116-121e169fa306` |
| England U19 | Austria | AT | GB | A | `01a1e8a9-88d1-755a-8601-a31479197767` | `01a1e88c-19ee-7753-b58e-5eff8569a43d` | `01a1e8a9-88cc-7419-ba05-a82cc401fa72` |
| Equatorial Guinea U23 | Niger | NE | GQ | A | `01a1e8a9-8907-7576-84c6-3c1ac52f40e2` | `01a1e8a9-8915-72a3-98ea-9c52d32ab4d7` | `01a1e8a9-8907-7576-84c6-3c198148b46c` |
| Estonia U17 | Estonia | EE | EE | A | `01a1e8a9-88c0-70a5-8a90-1eeecebb5ccb` | `01a1e3ca-18b1-7197-88de-d75eed4d653e` | `01a1e8a9-88c0-70a5-8a90-1eeddd8801ff` |
| Estonia U19 | Slovakia | XX | EE | A | `01a1e8a9-88db-7714-8eea-3aed21b7e3e2` | `01a1fb4c-8718-7561-935b-2fa264f0ac61` | `01a1e8a9-88da-75e6-bf8e-0aa6c9e6723e` |
| Ethiopia U23 | Morocco | MA | ET | A | `01a1e8a9-8900-7222-bf81-aee9515583a6` | `01a1e8a9-8916-71cd-bad6-c45c2a3552fb` | `01a1e8a9-8900-7222-bf81-aee8432faca5` |
| Finland U21 | Ireland | IE | FI | A | `01a1e8a9-88e3-717a-860f-0254c8ddcb70` | `01a1e88c-19e9-717a-b863-bf842b40fc54` | `01a1e8a9-88e3-717a-860f-0253fc3b4451` |
| France U19 | Greece | GR | FR | A | `01a1e8a9-88cc-7419-ba05-a82755535d44` | `01a1e3ca-18b5-71ff-a1f2-e4b27fe5b5fe` | `01a1e8a9-88cb-73d4-a7f0-ead90e2f6eb7` |
| Gabon U23 | Gabon | GA | GA | A | `01a1e8a9-8905-7457-a249-a26a8d8c5146` | `01a1e8a9-890e-7150-990f-e641cab791a8` | `01a1e8a9-8905-7457-a249-a269a8f50729` |
| Georgia U17 | Georgia | GE | GE | A | `01a1e8a9-88b8-758e-ab92-c6d6d3f27941` | `01a1e88c-19ec-7775-b6c5-528829f6f976` | `01a1e8a9-88b8-758e-ab92-c6d517dd3d18` |
| Georgia U18 | Georgia | GE | GE | A | `01a1e8a9-8867-74b6-820f-b7a44d1a186b` | `01a1e88c-19ec-7775-b6c5-528829f6f976` | `01a1e8a9-8867-74b6-820f-b7a3b717ad2d` |
| Germany U19 | Germany | DE | DE | A | `01a1e8a9-88d0-736e-90d9-3af47ee9295a` | `01a1e3ca-18b5-71ff-a1f2-e4ac707535c3` | `01a1e8a9-88d0-736e-90d9-3af350ecf18a` |
| Germany U19 | Lithuania | LT | DE | A | `01a1e8a9-88d3-76a9-8486-641c4135ef81` | `01a1e3ca-18ad-7443-8016-3db79e46f438` | `01a1e8a9-88d0-736e-90d9-3af350ecf18a` |
| Germany U21 | Germany | DE | DE | A | `01a1e8a9-8872-74d9-ab58-7c2674bcf038` | `01a1e3ca-18b5-71ff-a1f2-e4ac707535c3` | `01a1e8a9-8872-74d9-ab58-7c25c4fc92b4` |
| Ghana U23 | Ghana | GH | GH | A | `01a1e8a9-8901-7706-99ae-19ac6509e43f` | `01a1e3ca-18ab-72b3-b1fe-3acc13b3c802` | `01a1e8a9-8901-7706-99ae-19abbe529b7a` |
| Gibraltar U19 | Gibraltar | GI | GI | A | `01a1e8a9-88d7-70f7-8aa1-afedf3ecf0c6` | `01a1e3ca-18ac-777f-8902-b771850d1449` | `01a1e8a9-88d7-70f7-8aa1-afec0085a03a` |
| Guam U17 | Malaysia | MY | GU | A | `01a1e8a9-88e8-7493-bafc-1fcdcfcc2c8d` | `01a1e8a9-8864-759a-baf8-435ac294d868` | `01a1e8a9-88e8-7493-bafc-1fcc2e0c2c43` |
| Guam U17 | Malaysia | MY | GU | A | `01a1e8a9-88e8-7493-bafc-1fcdcfcc2c8d` | `01a1e8a9-8864-759a-baf8-435ac294d868` | `01a1e8a9-88e8-7493-bafc-1fcc2e0c2c43` |
| Guinea U23 | Botswana | BW | GN | A | `01a1e8a9-8900-7222-bf81-aeec76fd9a07` | `01a1e8a9-890c-7393-ac46-1f9b9efd83a4` | `01a1e8a9-8900-7222-bf81-aeeb6910741f` |
| Iceland U19 | Iceland | IS | IS | A | `01a1e8a9-88cc-7419-ba05-a82ab590f3b1` | `01a1e3ca-18b2-72d9-9688-ae5ddc9a23a8` | `01a1e8a9-88cc-7419-ba05-a8294ac5febf` |
| India U17 | Palestine | PS | IN | A | `01a1e8a9-88ec-77be-87c2-84260df3e8e4` | `01a1e8a9-8863-77a5-af82-795e887609db` | `01a1e8a9-88ec-77be-87c2-84259693c4ee` |
| Iraq U17 | Iraq | IQ | IQ | A | `01a1e8a9-88ea-7554-a02f-2414d8638f9e` | `01a1e8a9-887e-7561-8765-27c695b413f6` | `01a1e8a9-88ea-7554-a02f-24138de90d61` |
| Iraq U23 | Iraq | IQ | IQ | A | `01a1e8a9-888c-7121-834c-57b3e733c76e` | `01a1e8a9-887e-7561-8765-27c695b413f6` | `01a1e8a9-888b-72f8-bf39-9e997a272235` |
| Ireland U17 | Ireland | IE | IE | A | `01a1e8a9-88bd-7255-94d0-d65c5e1c3a7a` | `01a1e88c-19e9-717a-b863-bf842b40fc54` | `01a1e8a9-88bd-7255-94d0-d65bd47daccf` |
| Ireland U19 | Norway | NO | IE | A | `01a1e8a9-88c7-76df-bc98-67e694503e59` | `01a1e88c-19e5-712f-8423-02c710e1bc91` | `01a1e8a9-88c7-76df-bc98-67e512f55646` |
| Israel U19 | Israel | IL | IL | A | `01a1e8a9-88ce-7252-a010-f34c8ad53bb5` | `01a1e88c-19e8-73e1-afd1-fc4f4737b665` | `01a1e8a9-88ce-7252-a010-f34b37c0aa68` |
| Ivory Coast U23 | Ivory Coast | CI | CI | A | `01a1e8a9-8906-76d4-8a2b-054fab1241b4` | `01a1e8a9-890d-7473-8c56-20ff72350967` | `01a1e8a9-8905-7457-a249-a26c72cfd40b` |
| Japan U21 | Japan | JP | JP | A | `01a1e8a9-888d-70b3-92c6-138b67a665f0` | `01a1e8a9-8877-72de-80e8-25e1381057f9` | `01a1e8a9-888c-7121-834c-57b83a66a5f9` |
| Jordan U17 | Iran | IR | JO | A | `01a1e8a9-88f3-7177-9893-92fb4a105c4c` | `01a1e8a9-8858-7058-8778-0f49a24a4876` | `01a1f823-9478-7235-8539-67a8ae14ba10` |
| Jordan U23 | United Arab Emirates | AE | JO | A | `01a1e8a9-888b-72f8-bf39-9e974313a49b` | `01a1e8a9-887d-720f-8af0-eed568fe9ba3` | `6f0d5893-2600-4db2-a638-5be873dc5cc8` |
| Kazakhstan U17 | Kazakhstan | KZ | KZ | A | `01a1e8a9-88af-77d2-ae0b-f13ffdd382dd` | `01a1e3ca-18b0-756d-9446-b6bafa0cb856` | `01a1e8a9-88af-77d2-ae0b-f13eb1a0d5a6` |
| Kazakhstan U18 | Kazakhstan | KZ | KZ | A | `01a1e8a9-888d-70b3-92c6-138ec38448e1` | `01a1e3ca-18b0-756d-9446-b6bafa0cb856` | `01a1e8a9-888d-70b3-92c6-138df20c33b3` |
| Kazakhstan U19 | Kosovo | XK | KZ | A | `01a1e8a9-88d0-736e-90d9-3af152b96257` | `01a1e88c-19e7-71ec-b047-3585680674ee` | `01a1e8a9-88cf-7549-8ca5-3e54f67ef631` |
| Kenya U23 | Kenya | KE | KE | A | `01a1e8a9-8901-7706-99ae-19a92e1bec04` | `01a1e8a9-8911-73ff-83fb-e0e713c17ebd` | `01a1e8a9-8901-7706-99ae-19a833f842c2` |
| Kosovo U17 | Kosovo | XK | XK | A | `01a1e8a9-88b3-749c-a619-150f8019e458` | `01a1e88c-19e7-71ec-b047-3585680674ee` | `01a1e8a9-88b3-749c-a619-150e2a860bca` |
| Kosovo U19 | Kazakhstan | KZ | XK | A | `01a1e8a9-88c9-75ba-84d0-081cad72f017` | `01a1e3ca-18b0-756d-9446-b6bafa0cb856` | `01a1e8a9-88c9-75ba-84d0-081b0b2ee56d` |
| Kuwait U17 | Brunei | BN | KW | A | `01a1e8a9-88e9-74d8-8183-ea5a897fb9ef` | `01a1e8a9-8851-74e3-a516-569e1d8cee5f` | `01a1e8a9-88e9-74d8-8183-ea59bee02325` |
| Kyrgyzstan U17 | Kyrgyzstan | KG | KG | A | `01a1e8a9-88e7-766e-b6c0-72d9cdd9ee07` | `01a1e8a9-8864-759a-baf8-435dfdf3164a` | `01a1e8a9-88f2-76b4-8f5b-7175c50c38d0` |
| Kyrgyzstan U17 | Yemen | YE | KG | A | `01a1e8a9-88f2-76b4-8f5b-7176b506fdb0` | `01a1e8a9-8882-72db-9400-acf9a66c55d7` | `01a1e8a9-88f2-76b4-8f5b-7175c50c38d0` |
| Lebanon U23 | Lebanon | LB | LB | A | `01a1e8a9-8879-7329-b823-79f1639269be` | `01a1e8a9-8868-73ea-bc8b-eafa437df255` | `01a1e8a9-8878-705c-bd3c-fcb1eebc2624` |
| Libya U23 | Libya | LY | LY | A | `01a1e8a9-88fb-7089-b280-773b1fe0dbf9` | `01a1e8a9-8908-7357-bbad-bce655cfcf50` | `01a1e8a9-88fb-7089-b280-773a6b982976` |
| Libya U23 | Libya | LY | LY | A | `01a1e8a9-88fb-7089-b280-773b1fe0dbf9` | `01a1e8a9-8908-7357-bbad-bce655cfcf50` | `01a1e8a9-88fb-7089-b280-773a6b982976` |
| Liechtenstein U19 | Liechtenstein | LI | LI | A | `01a1e8a9-88d5-7577-93e1-a011a7785bfe` | `01a1e3ca-18ab-72b3-b1fe-3ad0297546f6` | `01a1e8a9-88d5-7577-93e1-a010fdff18ea` |
| Lithuania U17 | Lithuania | LT | LT | A | `01a1e8a9-88ae-734c-8e11-26cc6d081582` | `01a1e3ca-18ad-7443-8016-3db79e46f438` | `01a1e8a9-88ae-734c-8e11-26cb970807ee` |
| Luxembourg U17 | Luxembourg | LU | LU | A | `01a1e8a9-88bc-7610-a72d-fe9ec669970a` | `01a1e3ca-18b3-736b-91df-7b1769bbce71` | `01a1e8a9-88be-744a-8784-c2779115ea30` |
| Madagascar U23 | Madagascar | MG | MG | A | `01a1e8a9-88fd-75ef-ad6e-61dcdf659f34` | `01a1e8a9-8919-777c-89ea-8381492d0597` | `01a1e8a9-88fd-75ef-ad6e-61db1931508d` |
| Madagascar U23 | South Africa | ZA | MG | A | `01a1e8a9-88fc-7058-bc5f-6baa16698370` | `01a1e8a9-8918-7618-9067-b500513312d3` | `01a1e8a9-88fd-75ef-ad6e-61db1931508d` |
| Mali U23 | Mali | ML | ML | A | `01a1e8a9-8904-76aa-be3d-04ff48264113` | `01a1e8a9-8919-777c-89ea-838465dd2c71` | `01a1e8a9-8904-76aa-be3d-04fe458035e2` |
| Malta U17 | Malta | MT | MT | A | `01a1e8a9-88bf-708f-8f0d-efbf2a582ba7` | `01a1e3ca-18ac-777f-8902-b76ee000fd2b` | `01a1e8a9-88b0-7552-8ecb-78903aaab931` |
| Malta U17 | Netherlands | NL | MT | A | `01a1e8a9-88b0-7552-8ecb-7891875c0870` | `01a1e3ca-18b5-71ff-a1f2-e4afd658dc72` | `01a1e8a9-88b0-7552-8ecb-78903aaab931` |
| Malta U19 | Malta | MT | MT | A | `01a1e8a9-88d4-772c-910e-eeb0473f89da` | `01a1e3ca-18ac-777f-8902-b76ee000fd2b` | `01a1e8a9-88d7-70f7-8aa1-afe9dc8431e8` |
| Malta U19 | North Macedonia | MK | MT | A | `01a1e8a9-88d7-70f7-8aa1-afea27f67b2c` | `01a1e3ca-18b4-77a3-b6b0-242f33be36d1` | `01a1e8a9-88d7-70f7-8aa1-afe9dc8431e8` |
| Mexico U23 | South Korea | KR | MX | A | `01a1e8a9-8889-7300-8f23-ee6868419bc9` | `01a1e8a9-8855-7307-9b21-7a37d32e3688` | `01a1e8a9-8874-7179-b962-dcbcc7018e19` |
| Moldova U19 | Bulgaria | BG | MD | A | `01a1e8a9-88e1-7520-959e-cd221d6ebc2d` | `01a1e3ca-18b1-7197-88de-d75bdebd9ece` | `01a1e8a9-88e1-7520-959e-cd213f2807aa` |
| Montenegro U17 | Poland | PL | ME | A | `01a1e8a9-88be-744a-8784-c2757feabde9` | `01a1e88c-19e4-7349-93ba-0734b8516677` | `01a1e8a9-88b7-77eb-8d71-514fc174796a` |
| Morocco U23 | Ethiopia | ET | MA | A | `01a1e8a9-88fd-75ef-ad6e-61d91ac591bc` | `01a1e8a9-891a-72bc-b088-5b2a517981c8` | `01a1e8a9-88fd-75ef-ad6e-61d834579abf` |
| Netherlands U17 | Malta | MT | NL | A | `01a1e8a9-88bf-708f-8f0d-efbf2a582ba7` | `01a1e3ca-18ac-777f-8902-b76ee000fd2b` | `01a1e8a9-88bf-708f-8f0d-efbe546b3fd0` |
| Netherlands U17 | Netherlands | NL | NL | A | `01a1e8a9-88b0-7552-8ecb-7891875c0870` | `01a1e3ca-18b5-71ff-a1f2-e4afd658dc72` | `01a1e8a9-88bf-708f-8f0d-efbe546b3fd0` |
| Netherlands U18 | Sweden | SE | NL | A | `01a1e8a9-885f-763e-82ce-5a5cfa0f0fff` | `01a1e88c-19dd-7402-b9a2-341860481f90` | `01a1e8a9-885f-763e-82ce-5a5b6950829a` |
| Netherlands U19 | Netherlands | NL | NL | A | `01a1e8a9-88c8-748a-af23-e94ab31c0011` | `01a1e3ca-18b5-71ff-a1f2-e4afd658dc72` | `01a1e8a9-88c8-748a-af23-e949acbfd48a` |
| Netherlands U21 | Denmark | DK | NL | A | `01a1e8a9-88e4-7167-93bd-6eeef76539c0` | `01a1e88c-19ed-77e7-b668-64fc29c038e8` | `01a1e8a9-88e4-7167-93bd-6eed9a9f9cb0` |
| Niger U23 | Equatorial Guinea | GQ | NE | A | `01a1e8a9-88ff-75d4-bb29-79248c71c1e3` | `01a1e3d7-6656-71e2-9494-bbea68590427` | `01a1e8a9-88ff-75d4-bb29-7923b1f9cd15` |
| North Macedonia U17 | North Macedonia | MK | MK | A | `01a1e8a9-88b1-75e4-bde5-cec3e51bfa6a` | `01a1e3ca-18b4-77a3-b6b0-242f33be36d1` | `01a1e8a9-88b1-75e4-bde5-cec2cf928401` |
| North Macedonia U19 | Malta | MT | MK | A | `01a1e8a9-88d4-772c-910e-eeb0473f89da` | `01a1e3ca-18ac-777f-8902-b76ee000fd2b` | `01a1e8a9-88d4-772c-910e-eeaf85480747` |
| North Macedonia U19 | North Macedonia | MK | MK | A | `01a1e8a9-88d7-70f7-8aa1-afea27f67b2c` | `01a1e3ca-18b4-77a3-b6b0-242f33be36d1` | `01a1e8a9-88d4-772c-910e-eeaf85480747` |
| Northern Ireland U17 | Germany | DE | GB | A | `01a1e8a9-88bb-76b6-923c-c05c7ba678bb` | `01a1e3ca-18b5-71ff-a1f2-e4ac707535c3` | `01a1e8a9-88b9-7547-80f4-ff06c0adf519` |
| Northern Ireland U17 | Northern Ireland | GB | GB | A | `01a1e8a9-88ba-750d-be75-2453c5e711f9` | `01a1e88c-19e6-70f1-b3a0-cf1571a9a8c1` | `01a1e8a9-88b9-7547-80f4-ff06c0adf519` |
| Northern Ireland U19 | Northern Ireland | GB | GB | A | `01a1e8a9-88db-7714-8eea-3af0fa289b89` | `01a1e88c-19e6-70f1-b3a0-cf1571a9a8c1` | `01a1e8a9-88db-7714-8eea-3aef203330bb` |
| Norway U19 | Ireland | IE | NO | A | `01a1e8a9-88c9-75ba-84d0-0819a7501900` | `01a1e88c-19e9-717a-b863-bf842b40fc54` | `01a1e8a9-88c9-75ba-84d0-081803c92344` |
| Norway U21 | Portugal | PT | NO | A | `01a1e8a9-8875-723f-a28d-bc00e993bbbf` | `01a1e88c-19e2-7073-9b88-c260f23482ac` | `01a1e8a9-8875-723f-a28d-bbff517454c3` |
| Oman U17 | Oman | OM | OM | A | `01a1e8a9-88ed-77f4-baa7-821cd0b9ccb6` | `01a1e8a9-8853-724e-a4ab-ba6571af33d9` | `01a1e8a9-88ed-77f4-baa7-821b5489abee` |
| Palestine U17 | India | IN | PS | A | `01a1e8a9-88f5-7581-a120-44dda9a09a9d` | `01a1e8a9-88f6-73cb-a544-39abc6d869f9` | `01a1e8a9-88f5-7581-a120-44dc93ff4aed` |
| Poland U19 | Luxembourg | LU | PL | A | `01a1e8a9-88d6-73b6-8573-bfcf439c5683` | `01a1e3ca-18b3-736b-91df-7b1769bbce71` | `01a1e8a9-88db-7714-8eea-3af223e401f2` |
| Poland U19 | Poland | PL | PL | A | `01a1e8a9-88dc-73ef-80e0-51a4d4bbf3d6` | `01a1e88c-19e4-7349-93ba-0734b8516677` | `01a1e8a9-88db-7714-8eea-3af223e401f2` |
| Poland U20 | Romania | RO | PL | A | `01a1e8a9-88ad-7306-8d0f-be2b98921174` | `01a1e88c-19e0-72f7-9573-1ad29e05a22f` | `01a1e8a9-88ad-7306-8d0f-be2ad66af316` |
| Poland U21 | Poland | PL | PL | A | `01a1e8a9-888e-73aa-a6dd-8d29c3a534b6` | `01a1e88c-19e4-7349-93ba-0734b8516677` | `01a1e8a9-888e-73aa-a6dd-8d28498686f5` |
| Portugal U17 | Serbia | RS | PT | A | `01a1e8a9-88b8-758e-ab92-c6d3afec2c7b` | `01a1e3ca-18b6-7253-a3ec-bacb9e2df7eb` | `01a1e8a9-88b8-758e-ab92-c6d2b2c62195` |
| Portugal U18 | Portugal | PT | PT | A | `01a1e8a9-885c-7220-89d4-6e5045d3dde7` | `01a1e88c-19e2-7073-9b88-c260f23482ac` | `01a1e8a9-885c-7220-89d4-6e4fd4da6684` |
| Portugal U19 | Sweden | SE | PT | A | `01a1e8a9-88c4-70a1-bfd5-d90d0303c73c` | `01a1e88c-19dd-7402-b9a2-341860481f90` | `01a1e8a9-88c4-70a1-bfd5-d90cca458aef` |
| Portugal U21 | Norway | NO | PT | A | `01a1e8a9-8883-775b-8f35-de26c726558e` | `01a1e88c-19e5-712f-8423-02c710e1bc91` | `01a1e8a9-8883-775b-8f35-de25ae70d03a` |
| Romania U19 | Romania | RO | RO | A | `01a1e8a9-88cf-7549-8ca5-3e527bc79431` | `01a1e88c-19e0-72f7-9573-1ad29e05a22f` | `01a1e8a9-88cf-7549-8ca5-3e51911e4b97` |
| Romania U20 | Poland | PL | RO | A | `01a1e8a9-88ad-7306-8d0f-be281f107eed` | `01a1e88c-19e4-7349-93ba-0734b8516677` | `01a1e8a9-88ac-713a-9f90-486f6fe37cd6` |
| Rwanda U23 | Rwanda | RW | RW | A | `01a1e8a9-8902-75f3-b77f-8af917a729dc` | `01a1e8a9-890c-7393-ac46-1f9e41e8948f` | `01a1e8a9-8902-75f3-b77f-8af82c38bd13` |
| San Marino U17 | Hungary | HU | SM | A | `01a1e8a9-88b4-7088-91af-b0118f1f191c` | `01a1e88c-19ea-713f-9af1-52ba6535c18e` | `01a1e8a9-88b4-7088-91af-b010d1eb6cbc` |
| San Marino U19 | Georgia | GE | SM | A | `01a1e8a9-88de-76c1-81fe-73a1f13a8523` | `01a1e88c-19ec-7775-b6c5-528829f6f976` | `01a1e8a9-88de-76c1-81fe-73a023783624` |
| Saudi Arabia U23 | Kuwait | KW | XX | B | `01a1e8a9-8873-763d-9400-3edbfd46f759` | `01a1e8a9-886a-7388-be12-2b24090ac881` | `01a1e8a9-8873-763d-9400-3eda939eacdb` |
| Scotland U17 | Scotland | GB | GB | A | `01a1e8a9-88bc-7610-a72d-fe9b9e5a7fe5` | `01a1e3ca-18b3-736b-91df-7b1d6e2ca3a4` | `01a1e8a9-88bc-7610-a72d-fe9ac0570670` |
| Senegal U23 | Senegal | SN | SN | A | `01a1e8a9-88fc-7058-bc5f-6bad5a093096` | `01a1e3ca-18aa-777a-bb4c-36832308999e` | `01a1e8a9-8906-76d4-8a2b-05513e269814` |
| Senegal U23 | South Sudan | SS | SN | A | `01a1e8a9-8906-76d4-8a2b-055211224e1f` | `01a1e8a9-8909-7052-9e58-1b8dcc6703d7` | `01a1e8a9-8906-76d4-8a2b-05513e269814` |
| Serbia U17 | Portugal | PT | RS | A | `01a1e8a9-88b4-7088-91af-b00ec018c646` | `01a1e88c-19e2-7073-9b88-c260f23482ac` | `01a1e8a9-88b4-7088-91af-b00d0f2dd362` |
| Serbia U19 | Serbia | RS | RS | A | `01a1e8a9-88d6-73b6-8573-bfcc1284a9dd` | `01a1e3ca-18b6-7253-a3ec-bacb9e2df7eb` | `01a1e8a9-88d6-73b6-8573-bfcb0b1b1f8b` |
| Slovakia U17 | Slovakia | XX | SK | A | `01a1e8a9-88c1-736c-89bf-94a0b1e97518` | `01a1fb4c-8718-7561-935b-2fa264f0ac61` | `01a1e8a9-88c1-736c-89bf-949fe428fe97` |
| Slovakia U19 | Estonia | EE | SK | A | `01a1e8a9-88dd-74f2-84bf-1c577a2d199a` | `01a1e3ca-18b1-7197-88de-d75eed4d653e` | `01a1e8a9-88dd-74f2-84bf-1c56304a9de6` |
| Slovenia U19 | Slovenia | XX | SI | A | `01a1e8a9-88c4-70a1-bfd5-d9103a39f871` | `01a1fb4c-86cb-7140-8de9-9f299780e3e6` | `01a1e8a9-88c4-70a1-bfd5-d90fc95a0aab` |
| South Africa U23 | Madagascar | MG | ZA | A | `01a1e8a9-88fd-75ef-ad6e-61dcdf659f34` | `01a1e8a9-8919-777c-89ea-8381492d0597` | `01a1e8a9-88fb-7089-b280-773d9e81f136` |
| South Africa U23 | South Africa | ZA | ZA | A | `01a1e8a9-88fc-7058-bc5f-6baa16698370` | `01a1e8a9-8918-7618-9067-b500513312d3` | `01a1e8a9-88fb-7089-b280-773d9e81f136` |
| South Korea U19 | China | CN | KR | A | `01a1e8a9-885a-74d7-b6df-f4ac28738f23` | `01a1e8a9-8882-72db-9400-acf624c21b17` | `01a1e8a9-8859-73b2-b907-e98f028a0d95` |
| South Korea U19 | South Korea | KR | KR | A | `01a1e8a9-888a-7328-bc6c-b0b4ea374180` | `01a1e8a9-8855-7307-9b21-7a37d32e3688` | `01a1e8a9-8859-73b2-b907-e98f028a0d95` |
| South Korea U21 | South Korea | KR | XX | B | `01a1e8a9-8889-7300-8f23-ee6868419bc9` | `01a1e8a9-8855-7307-9b21-7a37d32e3688` | `01a1e8a9-8889-7300-8f23-ee6714bd9681` |
| South Sudan U23 | Senegal | SN | SS | A | `01a1e8a9-88fc-7058-bc5f-6bad5a093096` | `01a1e3ca-18aa-777a-bb4c-36832308999e` | `01a1e8a9-88fc-7058-bc5f-6bac623bfab8` |
| South Sudan U23 | South Sudan | SS | SS | A | `01a1e8a9-8906-76d4-8a2b-055211224e1f` | `01a1e8a9-8909-7052-9e58-1b8dcc6703d7` | `01a1e8a9-88fc-7058-bc5f-6bac623bfab8` |
| Sweden U17 | Sweden | SE | SE | A | `01a1e8a9-88b5-715e-90f4-dc40d9416b14` | `01a1e88c-19dd-7402-b9a2-341860481f90` | `01a1e8a9-88b5-715e-90f4-dc3f11d15f12` |
| Sweden U18 | Netherlands | NL | SE | A | `01a1e8a9-8874-7179-b962-dcba51865f61` | `01a1e3ca-18b5-71ff-a1f2-e4afd658dc72` | `01a1e8a9-8874-7179-b962-dcb9070bbf5d` |
| Sweden U19 | Portugal | PT | SE | A | `01a1e8a9-88d2-70a8-9b0d-96685ea7bcbd` | `01a1e88c-19e2-7073-9b88-c260f23482ac` | `01a1e8a9-88d1-755a-8601-a3165aa9942b` |
| Switzerland U19 | Switzerland | CH | CH | A | `01a1e8a9-88d9-70f5-bc6f-e83466e402fa` | `01a1e3ca-18b4-77a3-b6b0-242c30285dce` | `01a1e8a9-88d9-70f5-bc6f-e8331ba348ae` |
| Syria U17 | Syria | SY | SY | A | `01a1e8a9-88ea-7554-a02f-241729264be2` | `01a1e8a9-886f-744d-85a2-9f2826105b01` | `01a1e8a9-88f0-769d-bd4a-adc88450266d` |
| Syria U17 | United Arab Emirates | AE | SY | A | `01a1e8a9-88f0-769d-bd4a-adc9c09ed68c` | `01a1e8a9-887d-720f-8af0-eed568fe9ba3` | `01a1e8a9-88f0-769d-bd4a-adc88450266d` |
| Tajikistan U19 | Tajikistan | TJ | TJ | A | `01a1e8a9-8887-7295-a215-6379b4c69a02` | `01a1e8a9-8844-7448-bbf4-4c3d49b2f8a4` | `01a1e8a9-8886-76cf-8fcc-1438f5305c96` |
| Thailand U17 | Thailand | TH | TH | A | `01a1e8a9-88f2-76b4-8f5b-7173db514b56` | `01a1e8a9-8852-7131-ad3e-052451648738` | `01a1e8a9-88f1-72d0-9dfa-f03bd3bea1de` |
| Tunisia U23 | Tunisia | TN | TN | A | `01a1e8a9-88ff-75d4-bb29-79210435ed86` | `01a1e8a9-8912-775f-80ff-fd781c53e54d` | `01a1e8a9-88fe-7743-8bc5-934bf255a1ea` |
| Turkey U18 | Germany | DE | TR | A | `01a1e8a9-8861-7125-a1f8-9918838bea10` | `01a1e3ca-18b5-71ff-a1f2-e4ac707535c3` | `01a1e8a9-8860-7310-a8ea-d16eec0ba54c` |
| Ukraine U17 | Ukraine | UA | UA | A | `01a1e8a9-88b2-71c1-8223-cf8d4543afdf` | `01a1e88c-19dc-70f7-a895-6ea443ea574e` | `01a1e8a9-88b2-71c1-8223-cf8c2284c613` |
| Ukraine U21 | Ukraine | UA | UA | A | `01a1e8a9-8871-775b-be3b-43b2d42999cd` | `01a1e88c-19dc-70f7-a895-6ea443ea574e` | `01a1e8a9-8870-7029-a94f-52998d3cefae` |
| United Arab Emirates U17 | Syria | SY | AE | A | `01a1e8a9-88ea-7554-a02f-241729264be2` | `01a1e8a9-886f-744d-85a2-9f2826105b01` | `01a1e8a9-88ea-7554-a02f-2416e8579973` |
| United Arab Emirates U17 | United Arab Emirates | AE | AE | A | `01a1e8a9-88f0-769d-bd4a-adc9c09ed68c` | `01a1e8a9-887d-720f-8af0-eed568fe9ba3` | `01a1e8a9-88ea-7554-a02f-2416e8579973` |
| United Arab Emirates U23 | United Arab Emirates | AE | AE | A | `01a1e8a9-888b-72f8-bf39-9e974313a49b` | `01a1e8a9-887d-720f-8af0-eed568fe9ba3` | `01a1e8a9-888b-72f8-bf39-9e965243d3a4` |
| United States U20 | Paraguay | PY | US | A | `01a1e8a9-8857-75a7-a25a-c1ce44fe9cc7` | `01a1e8a9-8871-775b-be3b-43b46b35661c` | `01a1e8a9-8856-7441-94a1-cf3977947618` |
| USA U20 | Paraguay | PY | XX | B | `01a1e8a9-8857-75a7-a25a-c1ce44fe9cc7` | `01a1e8a9-8871-775b-be3b-43b46b35661c` | `01a21302-dd80-7678-8437-0e8045e109c1` |
| Vietnam U19 | Vietnam | VN | VN | A | `01a1e8a9-887c-7484-8a22-607ba3fac76f` | `01a1e8a9-885d-7253-8d2e-01e234ad6fea` | `01a1e8a9-887c-7484-8a22-607a39439d74` |
| Wales U17 | Wales | GB | GB | A | `01a1e8a9-88b7-77eb-8d71-514d783a1638` | `01a1e88c-19cb-75c4-bd27-872c23a46511` | `01a1e8a9-88b6-71d6-8fe8-305d757f8265` |
| Wales U19 | Wales | GB | GB | A | `01a1e8a9-88c6-7056-9b2f-3b5f3b9f96fb` | `01a1e88c-19cb-75c4-bd27-872c23a46511` | `01a1e8a9-88c6-7056-9b2f-3b5e74bb0359` |
| Yemen U17 | Kyrgyzstan | KG | YE | A | `01a1e8a9-88e7-766e-b6c0-72d9cdd9ee07` | `01a1e8a9-8864-759a-baf8-435dfdf3164a` | `01a1e8a9-88e6-70c0-9fb7-c5263f411033` |
| Yemen U17 | Yemen | YE | YE | A | `01a1e8a9-88f2-76b4-8f5b-7176b506fdb0` | `01a1e8a9-8882-72db-9400-acf9a66c55d7` | `01a1e8a9-88e6-70c0-9fb7-c5263f411033` |
| Zimbabwe U23 | Zimbabwe | ZW | ZW | A | `01a1e8a9-8904-76aa-be3d-0502dd456382` | `01a1e3d7-6652-71ef-9913-db6621955cc0` | `01a1e8a9-8904-76aa-be3d-05017e01f1b1` |

## 6. Kézi (két jelölt) refek

| Forrásnév | Mostani cél | Jelölt | ref-id |
|---|---|---|---|
| Faroe Islands U19 | Azerbaijan | 2 | `01a1e8a9-88d8-71af-8970-19a4ab6f8dea` |
| Germany U17 | Northern Ireland | 2 | `01a1e8a9-88ba-750d-be75-2453c5e711f9` |
| Germany U17 | Germany | 2 | `01a1e8a9-88bb-76b6-923c-c05c7ba678bb` |
| Kuwait U23 | Saudi Arabia | 2 | `01a1e8a9-8877-72de-80e8-25df8424395c` |
| Lithuania U19 | Germany | 2 | `01a1e8a9-88d0-736e-90d9-3af47ee9295a` |
| Lithuania U19 | Lithuania | 2 | `01a1e8a9-88d3-76a9-8486-641c4135ef81` |
| Luxembourg U19 | Poland | 2 | `01a1e8a9-88dc-73ef-80e0-51a4d4bbf3d6` |
| Luxembourg U19 | Luxembourg | 2 | `01a1e8a9-88d6-73b6-8573-bfcf439c5683` |
| Norway U17 | Norway | 2 | `01a1e8a9-88c3-7516-87c8-b1640a5284b7` |
| Poland U17 | Poland | 2 | `01a1e8a9-88be-744a-8784-c2757feabde9` |
| Serbia U21 | Serbia | 2 | `01a1e8a9-888e-73aa-a6dd-8d26e90c1291` |
| Ukraine U19 | Ukraine | 2 | `01a1e8a9-88d4-772c-910e-eeadf5d5d341` |

## 7. Script és dry-run (2026-12-11)

Script: `scripts/archive/2026-12/corrections-2026-12-11-ab-relink-149.sql` (dry-run alapból,
`-v apply=true` íráshoz; audit `identity_ref_relink`, batch
`team-ref-repair-2026-12-10`).

Fontos: a fenti 5. pont táblázata 149 **sort** ad, de csak 125 különböző refet.
21 refnél a két review-sor két különböző célentitást ad (pl. ugyanaz a ref
`Armenia U17` és `Luxembourg U17` névvel). Ezek kézi döntésre várnak, a script
nem írja őket.

Dry-run (2026-12-11):

| Mutató | Érték |
|---|---|
| Sor a listában | 149 |
| Egyedi ref (egy cél) | 104 |
| Kétjelöltes ref (kézi) | 21 |
| Sor, ami a kétjelöltes refekhez tartozik | 45 |
| Ref hiányzik / nem aktív | 0 / 0 |
| Már a helyes célon | 57 |
| Azóta más célra mozdult | 46 (ebből 42 az F1 javítás miatt) |
| Cél entitás hiányzik / merge-ölt | 0 / 0 |
| Cél nem youth | 1 (`Cong An Ha Noi`, senior/women) |
| **Írna** | **0** |

Tehát a script kész és idempotens, de a 2026-12-10-i lista mára elavult: a
megmaradt 46 ref a 2026-12-11-i F1 javítás után keresztezett célon áll, a
script pedig csak a listában szereplő „régi entitás"-ról ír. A 46 refhez friss,
forrás-oldali bizonyíték (soccerway csapatoldal neve) kell, ugyanúgy, ahogy az
F1 javításnál.

### 7.1. Apply futás (2026-12-11)

`psql -v apply=true -f scripts/archive/2026-12/corrections-2026-12-11-ab-relink-149.sql`

- Eredmény: **0 UPDATE, 0 audit** (`identity_ref_relink`, batch
  `team-ref-repair-2026-12-10` = 0 sor). A tranzakció COMMIT-tal zárt, írás nélkül.
- Ok: a lista elavult. 57 ref már a helyes célon van, 46 ref a 2026-12-11-i F1
  javítás után más célon áll (a script a lista szerinti régi entitásról ír),
  21 ref kétjelöltes, 1 cél nem youth.
- Utóellenőrzés: `U` markeres ref senior célon = **0**, youth célon = 2 614.
  `W/Women` markeres ref női célon = 782, nem női célon = 1 (`H&W Welders`).
  `integrity-check match-refs` = 0, `db-check.sh` zöld.
- Következtetés: a markeres refek senior célon már a futás előtt sem voltak;
  ezt a batch nem javította, mert nem volt mit írnia. A 46 elavult refhez friss
  forrás-oldali bizonyíték kell.

## 8. Az elavult refek forrás-oldali ellenőrzése (2026-12-12)

**Státusz: MEGMÉRVE, script dry-run zöld, adat nem változott.**

| Mutató | Érték |
|---|---|
| Elcsúszott ref mai mérése | **47** (a fenti 46-hoz képest +1) |
| Forrás-oldali bizonyíték | 47/47 kód feloldva, 0 hiba |
| Forrás országa = mostani cél | **45** |
| Két valódi országú youth entitás ugyanarra a névre (kézi) | **2** |
| Relink szükséges | **0** |

A bizonyíték ugyanaz a módszer, mint az F1 126-nál: a soccerway mérkőzés-URL
`x-<saját kód>/y-<ellenfél kód>` alakja 307-tel a kanonikus
`/match/<saját név>-<saját kód>/…` URL-re megy, és a slug a forrás saját neve.
Lekérés: 1 kérés/másodperc. Fetcher: `scripts/archive/2026-12/audit-2026-12-12-ab149-source-check.py`.

Következtetés: az A/B lista 47 sora **elavult**, mert a benne szereplő nevek a
keresztezett review-nevek. A mostani célok a forrás szerint helyesek, ezért a
relink 0 sor. A script a bizonyítékot auditálja (`identity_ref_verify`,
batch `ab149-source-verified-2026-12-12`), és a relink ág csak akkor ír, ha egy
ref később mégis más célon áll.

Két kézi sor (duplikált youth entitás, ezért a cél nem egyértelmű):

| Ref | Kód | Név | Entitás |
|---|---|---|---|
| `01a1e8a9-88d3-76a9-8486-641c4135ef81` | `6XL3Bqvb` | Germany U19 (forrás: lithuania) | `Lithuania U19` LT ×2 |
| `01a1e8a9-88e0-76e2-8e9a-59a71e2fd38a` | `6ed4wPvO` | Azerbaijan U19 (forrás: faroe islands) | `Faroe Islands U19` FO ×2 |

Script: `scripts/archive/2026-12/corrections-2026-12-12-ab149-source-verified-relink.sql`.
Dry-run: `sorok 47 / ok 45 / manual 2 / relink_van 0 / verify_van 45`.
Szimulált apply (a végén ROLLBACK): 0 relink, 45 `identity_ref_verify` audit,
DB-ben 0 sor maradt.
