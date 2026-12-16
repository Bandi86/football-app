-- 2026-12-11 — F1 126: forrás-oldali ellenőrzés és pontos relink (A út)
--
-- FORRÁS
-- A 2026-12-11-i F1 újrafuttatás 126 refet írt át a review-név országára.
-- A review-név keresztezett esetben az ELLENFÉL csapata, ezért minden refet
-- a forrás saját csapata szerint ellenőriztünk.
--
-- BIZONYÍTÉK-MÓDSZER
-- Minden forráskódhoz a legfrissebb soccerway mérkőzés-observation adott egy
-- ellenfél kódot; a lekérés:
--   https://www.soccerway.com/match/x-<saját kód>/y-<ellenfél kód>/
--   -> 307 -> /match/<saját név>-<saját kód>/<ellenfél>-<ellenfél kód>/
-- A saját név a forrás igazsága. 126 kódból 126 név lett feloldva, 0 hiba.
-- Lekérés: 1 kérés/másodperc, robots: /match/ engedélyezett.
-- Nyers terv és audit-mentés: /tmp/f1-126-plan.json, /tmp/f1-126-audit-backup.json
-- (311 audit sor, az írás előtt mentve).
--
-- EREDMÉNY (dry-run)
--   126 ref: 124 már a forrás saját csapatán (helyes), 1 relink, 1 kézi.
--   A relink: YPyoUEU6 -> Kuwait U23 (KW, 20 meccs) a Saudi Arabia U23 (XX)
--   helyett; a forrás-oldal "kuwait".
--   A kézi: 8SuP11Tg -> South Korea (a jelenlegi cél South Korea U21, a
--   lehetséges U23 entitás 0 meccses, XX országú; a korosztály a forrás-oldalról
--   nem igazolható).
--
-- IDEMPOTENCIA
-- A relink csak akkor ír, ha a ref a listában szereplő régi entitáson áll.
-- Az audit sorok refenként egyszer jönnek létre (batch-kulcs).
--
-- FUTTATÁS
--   Dry-run (alapértelmezett):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--       -f scripts/archive/2026-12/corrections-2026-12-11-f1-126-source-relink.sql
--   Élesítés:
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--       -f scripts/archive/2026-12/corrections-2026-12-11-f1-126-source-relink.sql
--
-- VISSZAÁLLÁS
--   A fájl végén kommentelt blokk az audit old_entity_id mezőjéből állítja
--   vissza a refet; maga is idempotens.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE f1 (
    ref_id          uuid PRIMARY KEY,
    source_code     text NOT NULL,
    source_slug     text NOT NULL,
    marker          text NOT NULL,
    obs_name        text NOT NULL,
    cur_name        text NOT NULL,
    cur_cc          text NOT NULL,
    expected_entity uuid NOT NULL,
    expected_name   text NOT NULL,
    expected_cc     text NOT NULL,
    decision        text NOT NULL,
    old_entity      uuid
) ON COMMIT DROP;

INSERT INTO f1 VALUES
    ('01a1e8a9-8857-75a7-a25a-c1ce44fe9cc7','z7rsRnw9','paraguay','20','United States U20','Paraguay U20','PY','01a1e8a9-886f-744d-85a2-9f2512e22017','Paraguay U20','PY','ok'),
    ('01a1e8a9-885a-74d7-b6df-f4ac28738f23','xn5Ikgom','china','19','China U19','China U19','CN','01a1e8a9-888a-7328-bc6c-b0b3c63f0cf8','China U19','CN','ok'),
    ('01a1e8a9-885c-7220-89d4-6e5045d3dde7','xGOoeCMa','portugal','18','Portugal U18','Portugal U18','PT','01a1e8a9-885c-7220-89d4-6e4fd4da6684','Portugal U18','PT','ok'),
    ('01a1e8a9-885f-763e-82ce-5a5cfa0f0fff','tj6mRuo6','sweden','18','Netherlands U18','Sweden U18','SE','01a1e8a9-8874-7179-b962-dcb9070bbf5d','Sweden U18','SE','ok'),
    ('01a1e8a9-8860-7310-a8ea-d16cd0b3a808','tb4msrzS','switzerland','17','Czech Republic U17','Switzerland U17','CH','01a1e8a9-8880-7568-9cd8-8e3a444c73d8','Switzerland U17','CH','ok'),
    ('01a1e8a9-8861-7125-a1f8-9918838bea10','rsjjwfvJ','germany','18','Turkey U18','Germany U18','DE','01a1e8a9-8879-7329-b823-79f3d854fc84','Germany U18','DE','ok'),
    ('01a1e8a9-8867-74b6-820f-b7a44d1a186b','jRyPR8s9','georgia','18','Georgia U18','Georgia U18','GE','01a1e8a9-8867-74b6-820f-b7a3b717ad2d','Georgia U18','GE','ok'),
    ('01a1e8a9-886e-70e8-9116-121ff3b4efe6','baSuR4YE','egypt','21','Egypt U21','Egypt U21','EG','01a1e8a9-886e-70e8-9116-121e169fa306','Egypt U21','EG','ok'),
    ('01a1e8a9-8871-775b-be3b-43b2d42999cd','b7bdsGlm','ukraine','21','Ukraine U21','Ukraine U21','UA','01a1e8a9-8870-7029-a94f-52998d3cefae','Ukraine U21','UA','ok'),
    ('01a1e8a9-8872-74d9-ab58-7c2674bcf038','YR1xIaFa','germany','21','Germany U21','Germany U21','DE','01a1e8a9-8872-74d9-ab58-7c25c4fc92b4','Germany U21','DE','ok'),
    ('01a1e8a9-8874-7179-b962-dcba51865f61','WxOkfWy6','netherlands','18','Sweden U18','Netherlands U18','NL','01a1e8a9-885f-763e-82ce-5a5b6950829a','Netherlands U18','NL','ok'),
    ('01a1e8a9-8875-723f-a28d-bc00e993bbbf','WKQ6YIqa','portugal','21','Norway U21','Portugal U21','PT','01a1e8a9-8883-775b-8f35-de25ae70d03a','Portugal U21','PT','ok'),
    ('01a1e8a9-8877-72de-80e8-25df8424395c','ULvtOuns','saudi arabia','23','Kuwait U23','Saudi Arabia U23','XX','01a1e8a9-8873-763d-9400-3eda939eacdb','Saudi Arabia U23','XX','ok'),
    ('01a1e8a9-8879-7329-b823-79f1639269be','U10eCbx8','lebanon','23','Lebanon U23','Lebanon U23','LB','01a1e8a9-8878-705c-bd3c-fcb1eebc2624','Lebanon U23','LB','ok'),
    ('01a1e8a9-887b-74ab-8f61-6320761f5ce7','OjirCEwC','costa rica','17','Tanzania U17','Costa Rica U17','CR','01a1e8a9-887a-70ed-b54c-3fa158d0378c','Costa Rica U17','CR','ok'),
    ('01a1e8a9-887c-7484-8a22-607ba3fac76f','MLDw6Wec','vietnam','19','Vietnam U19','Vietnam U19','VN','01a1e8a9-887c-7484-8a22-607a39439d74','Vietnam U19','VN','ok'),
    ('01a1e8a9-8883-775b-8f35-de26c726558e','G6ZPIu0g','norway','21','Portugal U21','Norway U21','NO','01a1e8a9-8875-723f-a28d-bbff517454c3','Norway U21','NO','ok'),
    ('01a1e8a9-8887-7295-a215-6379b4c69a02','CIiph2aO','tajikistan','19','Tajikistan U19','Tajikistan U19','TJ','01a1e8a9-8886-76cf-8fcc-1438f5305c96','Tajikistan U19','TJ','ok'),
    ('01a1e8a9-8889-7300-8f23-ee6868419bc9','8SuP11Tg','south korea','23','Mexico U23','South Korea U21','XX','01a25a9c-1dbd-70aa-bc5c-4e007396ba45','South Korea U23','XX','manual'),
    ('01a1e8a9-888a-7328-bc6c-b0b4ea374180','8IZY3UEB','south korea','19','South Korea U19','South Korea U19','KR','01a1e8a9-8859-73b2-b907-e98f028a0d95','South Korea U19','KR','ok'),
    ('01a1e8a9-888b-72f8-bf39-9e974313a49b','88mfeE0h','united arab emirates','23','United Arab Emirates U23','United Arab Emirates U23','AE','01a1e8a9-888b-72f8-bf39-9e965243d3a4','United Arab Emirates U23','AE','ok'),
    ('01a1e8a9-888c-7121-834c-57b3e733c76e','6H4JTV2m','iraq','23','Iraq U23','Iraq U23','IQ','01a1e8a9-888b-72f8-bf39-9e997a272235','Iraq U23','IQ','ok'),
    ('01a1e8a9-888d-70b3-92c6-138b67a665f0','2PCIQcpd','japan','21','Japan U21','Japan U21','JP','01a1e8a9-888c-7121-834c-57b83a66a5f9','Japan U21','JP','ok'),
    ('01a1e8a9-888d-70b3-92c6-138ec38448e1','0z4nsaxi','kazakhstan','18','Kazakhstan U18','Kazakhstan U18','KZ','01a1e8a9-888d-70b3-92c6-138df20c33b3','Kazakhstan U18','KZ','ok'),
    ('01a1e8a9-888e-73aa-a6dd-8d29c3a534b6','0SM3oxRP','poland','21','Poland U21','Poland U21','PL','01a1e8a9-888e-73aa-a6dd-8d28498686f5','Poland U21','PL','ok'),
    ('01a1e8a9-88ad-7306-8d0f-be281f107eed','tbWeQksH','poland','20','Romania U20','Poland U20','PL','01a1e8a9-88ad-7306-8d0f-be2ad66af316','Poland U20','PL','ok'),
    ('01a1e8a9-88ad-7306-8d0f-be2b98921174','Io8dfmf7','romania','20','Poland U20','Romania U20','RO','01a1e8a9-88ac-713a-9f90-486f6fe37cd6','Romania U20','RO','ok'),
    ('01a1e8a9-88ae-734c-8e11-26cc6d081582','xpfOhPYB','lithuania','17','Lithuania U17','Lithuania U17','LT','01a1e8a9-88ae-734c-8e11-26cb970807ee','Lithuania U17','LT','ok'),
    ('01a1e8a9-88af-77d2-ae0b-f13ffdd382dd','rww3eRlg','kazakhstan','17','Kazakhstan U17','Kazakhstan U17','KZ','01a1e8a9-88af-77d2-ae0b-f13eb1a0d5a6','Kazakhstan U17','KZ','ok'),
    ('01a1e8a9-88b0-7552-8ecb-7891875c0870','rBpFBQ3n','netherlands','17','Netherlands U17','Netherlands U17','NL','01a1e8a9-88bf-708f-8f0d-efbe546b3fd0','Netherlands U17','NL','ok'),
    ('01a1e8a9-88b1-75e4-bde5-cec3e51bfa6a','nBoioAsQ','north macedonia','17','North Macedonia U17','North Macedonia U17','MK','01a1e8a9-88b1-75e4-bde5-cec2cf928401','North Macedonia U17','MK','ok'),
    ('01a1e8a9-88b2-71c1-8223-cf8d4543afdf','jyjuwMck','ukraine','17','Ukraine U17','Ukraine U17','UA','01a1e8a9-88b2-71c1-8223-cf8c2284c613','Ukraine U17','UA','ok'),
    ('01a1e8a9-88b3-749c-a619-150f8019e458','fVKr1esm','kosovo','17','Kosovo U17','Kosovo U17','XK','01a1e8a9-88b3-749c-a619-150e2a860bca','Kosovo U17','XK','ok'),
    ('01a1e8a9-88b4-7088-91af-b00ec018c646','f3e09r3B','portugal','17','Serbia U17','Portugal U17','PT','01a1e8a9-88b8-758e-ab92-c6d2b2c62195','Portugal U17','PT','ok'),
    ('01a1e8a9-88b4-7088-91af-b0118f1f191c','dhiCxQJI','hungary','17','San Marino U17','Hungary U17','HU','01a1e8a9-88af-77d2-ae0b-f141a5b0daae','Hungary U17','HU','ok'),
    ('01a1e8a9-88b5-715e-90f4-dc3dc367e975','dOJEWCrE','azerbaijan','17','Azerbaijan U17','Azerbaijan U17','AZ','01a1e8a9-88b5-715e-90f4-dc3c4470cd97','Azerbaijan U17','AZ','ok'),
    ('01a1e8a9-88b5-715e-90f4-dc40d9416b14','bksyrOKL','sweden','17','Sweden U17','Sweden U17','SE','01a1e8a9-88b5-715e-90f4-dc3f11d15f12','Sweden U17','SE','ok'),
    ('01a1e8a9-88b6-71d6-8fe8-305be6e8fe0c','b1yXMnzD','denmark','17','Mozambique U17','Denmark U17','DK','01a1e8a9-88b6-71d6-8fe8-305a1ee4bbe5','Denmark U17','DK','ok'),
    ('01a1e8a9-88b7-77eb-8d71-514d783a1638','YaupxtDe','wales','17','Wales U17','Wales U17','GB','01a1e8a9-88b6-71d6-8fe8-305d757f8265','Wales U17','GB','ok'),
    ('01a1e8a9-88b8-758e-ab92-c6d3afec2c7b','U9kKo6Ld','serbia','17','Serbia U17','Serbia U17','RS','01a1e8a9-88b4-7088-91af-b00d0f2dd362','Serbia U17','RS','ok'),
    ('01a1e8a9-88b8-758e-ab92-c6d6d3f27941','S83wvSZa','georgia','17','Georgia U17','Georgia U17','GE','01a1e8a9-88b8-758e-ab92-c6d517dd3d18','Georgia U17','GE','ok'),
    ('01a1e8a9-88ba-750d-be75-2453c5e711f9','QZZJApJh','northern ireland','17','Germany U17','Northern Ireland U17','GB','01a1e8a9-88b9-7547-80f4-ff06c0adf519','Northern Ireland U17','GB','ok'),
    ('01a1e8a9-88ba-750d-be75-245675e14c53','Q3L7QUzl','bulgaria','17','Bulgaria U17','Bulgaria U17','BG','01a1e8a9-88ba-750d-be75-245532f1a72b','Bulgaria U17','BG','ok'),
    ('01a1e8a9-88bb-76b6-923c-c05c7ba678bb','Ovg4vnk6','germany','17','Northern Ireland U17','Germany U17','DE','01a1e8a9-88bb-76b6-923c-c05b6d5298d5','Germany U17','DE','ok'),
    ('01a1e8a9-88bc-7610-a72d-fe9b9e5a7fe5','MHBtkEHd','scotland','17','Scotland U17','Scotland U17','GB','01a1e8a9-88bc-7610-a72d-fe9ac0570670','Scotland U17','GB','ok'),
    ('01a1e8a9-88bc-7610-a72d-fe9ec669970a','GzgSiqlI','luxembourg','17','Luxembourg U17','Luxembourg U17','LU','01a1e8a9-88be-744a-8784-c2779115ea30','Luxembourg U17','LU','ok'),
    ('01a1e8a9-88bd-7255-94d0-d65c5e1c3a7a','GIc70TBP','ireland','17','Ireland U17','Ireland U17','IE','01a1e8a9-88bd-7255-94d0-d65bd47daccf','Ireland U17','IE','ok'),
    ('01a1e8a9-88be-744a-8784-c2757feabde9','CfYmAOm5','poland','17','Montenegro U17','Poland U17','PL','01a1e8a9-88be-744a-8784-c274dbd24c8a','Poland U17','PL','ok'),
    ('01a1e8a9-88bf-708f-8f0d-efbf2a582ba7','C6rgh33O','malta','17','Malta U17','Malta U17','MT','01a1e8a9-88b0-7552-8ecb-78903aaab931','Malta U17','MT','ok'),
    ('01a1e8a9-88c0-70a5-8a90-1eeecebb5ccb','8KnmnjSJ','estonia','17','Estonia U17','Estonia U17','EE','01a1e8a9-88c0-70a5-8a90-1eeddd8801ff','Estonia U17','EE','ok'),
    ('01a1e8a9-88c1-736c-89bf-94a0b1e97518','80lOpQz3','slovakia','17','Slovakia U17','Slovakia U17','SK','01a1e8a9-88c1-736c-89bf-949fe428fe97','Slovakia U17','SK','ok'),
    ('01a1e8a9-88c2-7709-bd84-c23bbfe6a87a','4tJg8ky1','andorra','17','Andorra U17','Andorra U17','AD','01a1e8a9-88c2-7709-bd84-c23a2d467413','Andorra U17','AD','ok'),
    ('01a1e8a9-88c3-7516-87c8-b1640a5284b7','4QYN94Yb','norway','17','Norway U17','Norway U17','NO','01a1e8a9-88c3-7516-87c8-b16342d296b3','Norway U17','NO','ok'),
    ('01a1e8a9-88c4-70a1-bfd5-d90d0303c73c','zgNmUuh3','sweden','19','Portugal U19','Sweden U19','SE','01a1e8a9-88d1-755a-8601-a3165aa9942b','Sweden U19','SE','ok'),
    ('01a1e8a9-88c4-70a1-bfd5-d9103a39f871','vsCg6x0d','slovenia','19','Slovenia U19','Slovenia U19','SI','01a1e8a9-88c4-70a1-bfd5-d90fc95a0aab','Slovenia U19','SI','ok'),
    ('01a1e8a9-88c5-70d7-97e5-836695d9a59a','tdiaepP4','hungary','19','Czech Republic U19','Hungary U19','HU','01a1e8a9-88ca-77f4-b781-db29e21caaad','Hungary U19','HU','ok'),
    ('01a1e8a9-88c6-7056-9b2f-3b5cfb32a691','t6WICvNS','scotland','19','Belgium U19','Scotland U19','GB','01a1e8a9-88ca-77f4-b781-db26fdee188f','Scotland U19','GB','ok'),
    ('01a1e8a9-88c6-7056-9b2f-3b5f3b9f96fb','rRUpAB6l','wales','19','Wales U19','Wales U19','GB','01a1e8a9-88c6-7056-9b2f-3b5e74bb0359','Wales U19','GB','ok'),
    ('01a1e8a9-88c7-76df-bc98-67e694503e59','p0OyTrgi','norway','19','Ireland U19','Norway U19','NO','01a1e8a9-88c9-75ba-84d0-081803c92344','Norway U19','NO','ok'),
    ('01a1e8a9-88c8-748a-af23-e94ab31c0011','nuNK3u1p','netherlands','19','Croatia U19','Netherlands U19','NL','01a1e8a9-88c8-748a-af23-e949acbfd48a','Netherlands U19','NL','ok'),
    ('01a1e8a9-88c9-75ba-84d0-0819a7501900','hvJFgOgH','ireland','19','Norway U19','Ireland U19','IE','01a1e8a9-88c7-76df-bc98-67e512f55646','Ireland U19','IE','ok'),
    ('01a1e8a9-88c9-75ba-84d0-081cad72f017','hpG4lMWp','kazakhstan','19','Kosovo U19','Kazakhstan U19','KZ','01a1e8a9-88cf-7549-8ca5-3e54f67ef631','Kazakhstan U19','KZ','ok'),
    ('01a1e8a9-88cc-7419-ba05-a82755535d44','bX1fdQ9b','greece','19','France U19','Greece U19','GR','01a1e8a9-88cd-76dc-809a-7b7d233520ec','Greece U19','GR','ok'),
    ('01a1e8a9-88cc-7419-ba05-a82ab590f3b1','bHJBf4vB','iceland','19','Iceland U19','Iceland U19','IS','01a1e8a9-88cc-7419-ba05-a8294ac5febf','Iceland U19','IS','ok'),
    ('01a1e8a9-88ce-7252-a010-f34c8ad53bb5','WUHJhr9N','israel','19','Israel U19','Israel U19','IL','01a1e8a9-88ce-7252-a010-f34b37c0aa68','Israel U19','IL','ok'),
    ('01a1e8a9-88cf-7549-8ca5-3e527bc79431','WGQmQtwA','romania','19','Romania U19','Romania U19','RO','01a1e8a9-88cf-7549-8ca5-3e51911e4b97','Romania U19','RO','ok'),
    ('01a1e8a9-88d0-736e-90d9-3af152b96257','OMrrV4b0','kosovo','19','Kazakhstan U19','Kosovo U19','XK','01a1e8a9-88c9-75ba-84d0-081b0b2ee56d','Kosovo U19','XK','ok'),
    ('01a1e8a9-88d0-736e-90d9-3af47ee9295a','Kt3jc6fh','germany','19','Lithuania U19','Germany U19','DE','01a1e8a9-88d0-736e-90d9-3af350ecf18a','Germany U19','DE','ok'),
    ('01a1e8a9-88d1-755a-8601-a31479197767','Ik2Rwf4f','austria','19','England U19','Austria U19','AT','01a1e8a9-88d1-755a-8601-a313051809c7','Austria U19','AT','ok'),
    ('01a1e8a9-88d2-70a8-9b0d-96685ea7bcbd','IDMqRMN3','portugal','19','Sweden U19','Portugal U19','PT','01a1e8a9-88c4-70a1-bfd5-d90cca458aef','Portugal U19','PT','ok'),
    ('01a1e8a9-88d4-772c-910e-eeb0473f89da','z1spAsOG','malta','19','Malta U19','Malta U19','MT','01a1e8a9-88d7-70f7-8aa1-afe9dc8431e8','Malta U19','MT','ok'),
    ('01a1e8a9-88d5-7577-93e1-a011a7785bfe','xnkh0hmC','liechtenstein','19','Liechtenstein U19','Liechtenstein U19','LI','01a1e8a9-88d5-7577-93e1-a010fdff18ea','Liechtenstein U19','LI','ok'),
    ('01a1e8a9-88d5-7577-93e1-a01404b2c930','xC8VvRf5','denmark','19','Bosnia and Herzegovina U19','Denmark U19','DK','01a1e8a9-88da-75e6-bf8e-0aa3798a5f41','Denmark U19','DK','ok'),
    ('01a1e8a9-88d6-73b6-8573-bfcc1284a9dd','rFIp8bVq','serbia','19','Serbia U19','Serbia U19','RS','01a1e8a9-88d6-73b6-8573-bfcb0b1b1f8b','Serbia U19','RS','ok'),
    ('01a1e8a9-88d7-70f7-8aa1-afea27f67b2c','hhKXAN8A','north macedonia','19','North Macedonia U19','North Macedonia U19','MK','01a1e8a9-88d4-772c-910e-eeaf85480747','North Macedonia U19','MK','ok'),
    ('01a1e8a9-88d7-70f7-8aa1-afedf3ecf0c6','hWNE0s3I','gibraltar','19','Gibraltar U19','Gibraltar U19','GI','01a1e8a9-88d7-70f7-8aa1-afec0085a03a','Gibraltar U19','GI','ok'),
    ('01a1e8a9-88d9-70f5-bc6f-e83466e402fa','WOCEUa79','switzerland','19','Switzerland U19','Switzerland U19','CH','01a1e8a9-88d9-70f5-bc6f-e8331ba348ae','Switzerland U19','CH','ok'),
    ('01a1e8a9-88db-7714-8eea-3aed21b7e3e2','Qw8k7Ipj','slovakia','19','Estonia U19','Slovakia U19','SK','01a1e8a9-88dd-74f2-84bf-1c56304a9de6','Slovakia U19','SK','ok'),
    ('01a1e8a9-88db-7714-8eea-3af0fa289b89','QVLO2aGj','northern ireland','19','Northern Ireland U19','Northern Ireland U19','GB','01a1e8a9-88db-7714-8eea-3aef203330bb','Northern Ireland U19','GB','ok'),
    ('01a1e8a9-88dc-73ef-80e0-51a4d4bbf3d6','OjNuS28c','poland','19','Luxembourg U19','Poland U19','PL','01a1e8a9-88db-7714-8eea-3af223e401f2','Poland U19','PL','ok'),
    ('01a1e8a9-88dd-74f2-84bf-1c54620a195a','IPWl91wN','moldova','19','Bulgaria U19','Moldova U19','MD','01a1e8a9-88e1-7520-959e-cd213f2807aa','Moldova U19','MD','ok'),
    ('01a1e8a9-88dd-74f2-84bf-1c577a2d199a','CYd0v5PH','estonia','19','Slovakia U19','Estonia U19','EE','01a1e8a9-88da-75e6-bf8e-0aa6c9e6723e','Estonia U19','EE','ok'),
    ('01a1e8a9-88de-76c1-81fe-73a1f13a8523','CC3Qdnun','georgia','19','San Marino U19','Georgia U19','GE','01a1e8a9-88d8-71af-8970-19a06c82793c','Georgia U19','GE','ok'),
    ('01a1e8a9-88e0-76e2-8e9a-59a71e2fd38a','6ed4wPvO','faroe islands','19','Azerbaijan U19','Faroe Islands U19','FO','01a1e8a9-88d8-71af-8970-19a3881d9b22','Faroe Islands U19','FO','ok'),
    ('01a1e8a9-88e1-7520-959e-cd221d6ebc2d','4Eh6r9et','bulgaria','19','Moldova U19','Bulgaria U19','BG','01a1e8a9-88dd-74f2-84bf-1c5312d558cb','Bulgaria U19','BG','ok'),
    ('01a1e8a9-88e3-717a-860f-0254c8ddcb70','bVxE8OhQ','ireland','21','Finland U21','Ireland U21','IE','01a1e8a9-88e2-73f7-ac8f-5c08876c8014','Ireland U21','IE','ok'),
    ('01a1e8a9-88e4-7167-93bd-6eeb134f72b0','MqzMJLpm','netherlands','21','Denmark U21','Netherlands U21','NL','01a1e8a9-88e4-7167-93bd-6eed9a9f9cb0','Netherlands U21','NL','ok'),
    ('01a1e8a9-88e4-7167-93bd-6eeef76539c0','IFJp32Gm','denmark','21','Netherlands U21','Denmark U21','DK','01a1e8a9-88e3-717a-860f-0256f430a58e','Denmark U21','DK','ok'),
    ('01a1e8a9-88e7-766e-b6c0-72d9cdd9ee07','zcpyiG9t','kyrgyzstan','17','Mongólia U17','Kyrgyzstan U17','KG','01a1e8a9-88f2-76b4-8f5b-7175c50c38d0','Kyrgyzstan U17','KG','ok'),
    ('01a1e8a9-88e8-7493-bafc-1fcdcfcc2c8d','tvZfTvYb','malaysia','17','Malaysia U17','Malaysia U17','MY','01a1e8a9-88e8-7493-bafc-1fcf8885865a','Malaysia U17','MY','ok'),
    ('01a1e8a9-88e9-74d8-8183-ea5a897fb9ef','pCunV03n','brunei','17','Kuwait U17','Brunei U17','BN','01a1e8a9-88f3-7177-9893-92fd26d29b57','Brunei U17','BN','ok'),
    ('01a1e8a9-88ea-7554-a02f-2414d8638f9e','hOkTmCBF','iraq','17','Thailand U17','Iraq U17','IQ','01a1e8a9-88ea-7554-a02f-24138de90d61','Iraq U17','IQ','ok'),
    ('01a1e8a9-88ea-7554-a02f-241729264be2','fBHy2Vg6','syria','17','United Arab Emirates U17','Syria U17','SY','01a1e8a9-88f0-769d-bd4a-adc88450266d','Syria U17','SY','ok'),
    ('01a1e8a9-88ec-77be-87c2-84260df3e8e4','buJd1Au7','palestine','17','Singapore U17','Palestine U17','PS','01a1e8a9-88f5-7581-a120-44dc93ff4aed','Palestine U17','PS','ok'),
    ('01a1e8a9-88ed-77f4-baa7-8219fb0b2f1c','YBHnufXf','bahrain','17','Lebanon U17','Bahrain U17','BH','01a1e8a9-88ed-77f4-baa7-8218bad23362','Bahrain U17','BH','ok'),
    ('01a1e8a9-88ed-77f4-baa7-821cd0b9ccb6','QyXOtUfE','oman','17','Kuwait U17','Oman U17','OM','01a1e8a9-88ed-77f4-baa7-821b5489abee','Oman U17','OM','ok'),
    ('01a1e8a9-88f0-769d-bd4a-adc9c09ed68c','KGDPDSS6','united arab emirates','17','Bangladesh U17','United Arab Emirates U17','AE','01a1e8a9-88ea-7554-a02f-2416e8579973','United Arab Emirates U17','AE','ok'),
    ('01a1e8a9-88f2-76b4-8f5b-7173db514b56','C0NnopLD','thailand','17','Iraq U17','Thailand U17','TH','01a1e8a9-88f1-72d0-9dfa-f03bd3bea1de','Thailand U17','TH','ok'),
    ('01a1e8a9-88f2-76b4-8f5b-7176b506fdb0','6PFfwY17','yemen','17','Yemen U17','Yemen U17','YE','01a1e8a9-88e6-70c0-9fb7-c5263f411033','Yemen U17','YE','ok'),
    ('01a1e8a9-88f3-7177-9893-92fb4a105c4c','6D9LE8D0','iran','17','Iran U17','Iran U17','IR','01a1e8a9-88ee-77fc-acdd-e5f8c1eb7f25','Iran U17','IR','ok'),
    ('01a1e8a9-88f3-7177-9893-92fe6e9388bb','6BKx518d','kuwait','17','Oman U17','Kuwait U17','KW','01a1e8a9-88e9-74d8-8183-ea59bee02325','Kuwait U17','KW','ok'),
    ('01a1e8a9-88f5-7581-a120-44dda9a09a9d','2DTCnZUk','india','17','India U17','India U17','IN','01a1e8a9-88ec-77be-87c2-84259693c4ee','India U17','IN','ok'),
    ('01a1e8a9-88fb-7089-b280-773b1fe0dbf9','zyB9LDsT','libya','23','Libya U23','Libya U23','LY','01a1e8a9-88fb-7089-b280-773a6b982976','Libya U23','LY','ok'),
    ('01a1e8a9-88fc-7058-bc5f-6baa16698370','zw6Zu2I7','south africa','23','Madagascar U23','South Africa U23','ZA','01a1e8a9-88fb-7089-b280-773d9e81f136','South Africa U23','ZA','ok'),
    ('01a1e8a9-88fc-7058-bc5f-6bad5a093096','vcdDt7gf','senegal','23','Senegal U23','Senegal U23','SN','01a1e8a9-8906-76d4-8a2b-05513e269814','Senegal U23','SN','ok'),
    ('01a1e8a9-88fd-75ef-ad6e-61d91ac591bc','v3WQ1ebe','ethiopia','23','Morocco U23','Ethiopia U23','ET','01a1e8a9-8900-7222-bf81-aee8432faca5','Ethiopia U23','ET','ok'),
    ('01a1e8a9-88fd-75ef-ad6e-61dcdf659f34','tYxkbiiA','madagascar','23','Madagascar U23','Madagascar U23','MG','01a1e8a9-88fd-75ef-ad6e-61db1931508d','Madagascar U23','MG','ok'),
    ('01a1e8a9-88fe-7743-8bc5-9349a5762e38','pbQka0rj','guinea','23','Botswana U23','Guinea U23','GN','01a1e8a9-8900-7222-bf81-aeeb6910741f','Guinea U23','GN','ok'),
    ('01a1e8a9-88ff-75d4-bb29-79210435ed86','n9wOEfLB','tunisia','23','Tunisia U23','Tunisia U23','TN','01a1e8a9-88fe-7743-8bc5-934bf255a1ea','Tunisia U23','TN','ok'),
    ('01a1e8a9-88ff-75d4-bb29-79248c71c1e3','lvO1rpfl','equatorial guinea','23','Niger U23','Equatorial Guinea U23','GQ','01a1e8a9-8907-7576-84c6-3c198148b46c','Equatorial Guinea U23','GQ','ok'),
    ('01a1e8a9-8900-7222-bf81-aee9515583a6','dlZ0smvl','morocco','23','Ethiopia U23','Morocco U23','MA','01a1e8a9-88fd-75ef-ad6e-61d834579abf','Morocco U23','MA','ok'),
    ('01a1e8a9-8900-7222-bf81-aeec76fd9a07','b5SnV16L','botswana','23','Guinea U23','Botswana U23','BW','01a1e8a9-88fe-7743-8bc5-934885d93a7a','Botswana U23','BW','ok'),
    ('01a1e8a9-8901-7706-99ae-19a92e1bec04','W2nad7Mi','kenya','23','Kenya U23','Kenya U23','KE','01a1e8a9-8901-7706-99ae-19a833f842c2','Kenya U23','KE','ok'),
    ('01a1e8a9-8901-7706-99ae-19ac6509e43f','W2Ai6xwQ','ghana','23','Ghana U23','Ghana U23','GH','01a1e8a9-8901-7706-99ae-19abbe529b7a','Ghana U23','GH','ok'),
    ('01a1e8a9-8902-75f3-b77f-8af917a729dc','ULCB03hM','rwanda','23','Rwanda U23','Rwanda U23','RW','01a1e8a9-8902-75f3-b77f-8af82c38bd13','Rwanda U23','RW','ok'),
    ('01a1e8a9-8903-76a0-9bb0-7133ec6e217a','SITKoAMK','cameroon','23','Cameroon U23','Cameroon U23','CM','01a1e8a9-8903-76a0-9bb0-713241a2e75f','Cameroon U23','CM','ok'),
    ('01a1e8a9-8903-76a0-9bb0-71362a5dd373','QuI9CJ0K','nigeria','23','DR Congo U23','Nigeria U23','NG','01a1e8a9-8907-7576-84c6-3c16da858c10','Nigeria U23','NG','ok'),
    ('01a1e8a9-8904-76aa-be3d-04ff48264113','Q3dVyWWf','mali','23','Mali U23','Mali U23','ML','01a1e8a9-8904-76aa-be3d-04fe458035e2','Mali U23','ML','ok'),
    ('01a1e8a9-8904-76aa-be3d-0502dd456382','MVFsXEjP','zimbabwe','23','Zimbabwe U23','Zimbabwe U23','ZW','01a1e8a9-8904-76aa-be3d-05017e01f1b1','Zimbabwe U23','ZW','ok'),
    ('01a1e8a9-8905-7457-a249-a26a8d8c5146','Iyb3802s','gabon','23','Gabon U23','Gabon U23','GA','01a1e8a9-8905-7457-a249-a269a8f50729','Gabon U23','GA','ok'),
    ('01a1e8a9-8906-76d4-8a2b-054fab1241b4','Eu5yZiwC','ivory coast','23','Ivory Coast U23','Ivory Coast U23','CI','01a1e8a9-8905-7457-a249-a26c72cfd40b','Ivory Coast U23','CI','ok'),
    ('01a1e8a9-8906-76d4-8a2b-055211224e1f','EJ17qshG','south sudan','23','Senegal U23','South Sudan U23','SS','01a1e8a9-88fc-7058-bc5f-6bac623bfab8','South Sudan U23','SS','ok'),
    ('01a1e8a9-8907-7576-84c6-3c1ac52f40e2','4OAOHo9M','niger','23','Equatorial Guinea U23','Niger U23','NE','01a1e8a9-88ff-75d4-bb29-7923b1f9cd15','Niger U23','NE','ok'),
    ('01a1e8a9-8873-763d-9400-3edbfd46f759','YPYOUEU6','kuwait','23','Saudi Arabia U23','Saudi Arabia U23','XX','01a1e8a9-8877-72de-80e8-25debce863b2','Kuwait U23','KW','relink'),
    ('01a1e8a9-888e-73aa-a6dd-8d26e90c1291','0xAcE8M9','serbia','21','Serbia U21','Serbia U21','RS','01a1e8a9-888d-70b3-92c6-139013192e24','Serbia U21','RS','ok'),
    ('01a1e8a9-88d6-73b6-8573-bfcf439c5683','pOK7A3g4','luxembourg','19','Luxembourg U19','Luxembourg U19','LU','01a1e8a9-88d6-73b6-8573-bfce6c0e7126','Luxembourg U19','LU','ok');
UPDATE f1 SET old_entity = r.entity_id
  FROM identity.source_entity_ref r WHERE r.id = f1.ref_id;

-- 1. Őr: döntés szerinti darabszám és a jelenlegi állapot.
SELECT decision, count(*) AS refs FROM f1 GROUP BY 1 ORDER BY 1;

SELECT count(*)                                                        AS osszes,
       count(*) FILTER (WHERE r.id IS NULL)                            AS hianyzo_ref,
       count(*) FILTER (WHERE r.status <> 'active')                    AS nem_aktiv,
       count(*) FILTER (WHERE r.entity_id = f.expected_entity)         AS cel_egyezik,
       count(*) FILTER (WHERE r.entity_id <> f.expected_entity)        AS cel_elter,
       count(*) FILTER (WHERE e.id IS NULL)                            AS cel_hianyzik,
       count(*) FILTER (WHERE e.merged_into_id IS NOT NULL)            AS cel_merge_olt,
       count(*) FILTER (WHERE t.age_group <> 'youth')                  AS cel_nem_youth
  FROM f1 f
  LEFT JOIN identity.source_entity_ref r ON r.id = f.ref_id
  LEFT JOIN core.entity e ON e.id = f.expected_entity
  LEFT JOIN core.team t ON t.entity_id = e.id;

-- 2. A relinkek listája.
SELECT f.source_code, f.source_slug, f.cur_name, f.cur_cc, f.expected_name, f.expected_cc,
       'https://www.soccerway.com/match/x-' || f.source_code || '/y-' || f.marker AS minta_url
  FROM f1 f WHERE f.decision = 'relink' ORDER BY 1;

-- 3. Élesítés.
\if :apply
WITH moved AS (
    UPDATE identity.source_entity_ref r
       SET entity_id = f.expected_entity
      FROM f1 f
     WHERE r.id = f.ref_id
       AND f.decision = 'relink'
       AND r.status = 'active'
       AND r.entity_id <> f.expected_entity
    RETURNING r.id, r.source_id, r.source_entity_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_ref_relink', 'source_entity_ref', m.id,
       jsonb_build_object(
         'batch', 'f1-126-source-verified-2026-12-11',
         'reason', 'Forrás-oldali ellenőrzés: a soccerway kanonikus mérkőzés-URL a saját csapat nevét adja; a review-név keresztezett esetben az ellenfél.',
         'rule', 'source_page_slug',
         'source_code', f.source_code,
         'source_name', f.source_slug,
         'old_entity_id', f.old_entity,
         'new_entity_id', f.expected_entity,
         'old_name', f.cur_name,
         'new_name', f.expected_name,
         'source_id', m.source_id,
         'source_entity_id', m.source_entity_id),
       now()
  FROM moved m
  JOIN f1 f ON f.ref_id = m.id;

-- 4. Ellenőrző audit minden refre (refenként egyszer).
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_ref_verify', 'source_entity_ref', f.ref_id,
       jsonb_build_object(
         'batch', 'f1-126-source-verified-2026-12-11',
         'decision', f.decision,
         'source_code', f.source_code,
         'source_name', f.source_slug,
         'marker', f.marker,
         'review_name', f.obs_name,
         'expected_entity_id', f.expected_entity,
         'expected_name', f.expected_name,
         'expected_cc', f.expected_cc),
       now()
  FROM f1 f
 WHERE NOT EXISTS (SELECT 1 FROM ops.audit_event a
                    WHERE a.action = 'identity_ref_verify'
                      AND a.subject_id = f.ref_id
                      AND a.detail->>'batch' = 'f1-126-source-verified-2026-12-11');
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

-- 5. Utóellenőrzés: a nem-kézi refek a forrás szerinti célon vannak-e.
SELECT count(*) FILTER (WHERE r.entity_id = f.expected_entity)  AS ok,
       count(*) FILTER (WHERE r.entity_id <> f.expected_entity) AS nem_ok
  FROM f1 f JOIN identity.source_entity_ref r ON r.id = f.ref_id
 WHERE f.decision <> 'manual';

\if :apply
COMMIT;
\else
ROLLBACK;
\endif

-- Visszaállítás (kommentből futtatható, maga is idempotens):
--
-- BEGIN;
-- WITH applied AS (
--     SELECT a.subject_id AS id, (a.detail->>'old_entity_id')::uuid AS old_entity,
--            (a.detail->>'new_entity_id')::uuid AS new_entity
--       FROM ops.audit_event a
--      WHERE a.action = 'identity_ref_relink'
--        AND a.detail->>'batch' = 'f1-126-source-verified-2026-12-11'
--        AND NOT EXISTS (SELECT 1 FROM ops.audit_event r
--                         WHERE r.action = 'identity_ref_relink_rollback'
--                           AND r.subject_id = a.subject_id
--                           AND r.created_at > a.created_at)
-- ), restored AS (
--     UPDATE identity.source_entity_ref r
--        SET entity_id = b.old_entity
--       FROM applied b
--      WHERE r.id = b.id AND r.entity_id = b.new_entity
--     RETURNING r.id
-- )
-- INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
-- SELECT gen_random_uuid(), 'cli', 'identity_ref_relink_rollback', 'source_entity_ref', x.id,
--        jsonb_build_object('batch', 'f1-126-source-verified-2026-12-11',
--                           'reason', 'rollback: vissza a forrás-oldal előtti célra'),
--        now()
--   FROM restored x;
-- COMMIT;
