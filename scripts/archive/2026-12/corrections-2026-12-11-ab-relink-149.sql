-- 2026-12-11 — A/B osztály: a 2026-12-10-i relink dry-run 149 sorának
-- idempotens, auditált scriptje (batch: team-ref-repair-2026-12-10).
--
-- FORRÁS
-- docs/superpowers/plans/2026-12-10-ab-relink-dryrun.md (5. pont, 149 sor).
-- A sorok a review-oldali nevek: a forrás markeres nevet ír (U17/U19/U21/U23),
-- a mostani cél senior vagy férfi entitás. Az új cél a markert illesztő youth
-- entitás.
--
-- AMIÉRT NEM MIND A 149 SOR MEGY
-- 149 sor -> 125 különböző ref. Ebből 21 refnél a két review-sor KÉT különböző
-- célentitást ad (pl. ugyanaz a ref "Armenia U17" és "Luxembourg U17" névvel).
-- Az ilyen ref kézi döntés, a script nem írja. A script a maradék refet írja:
-- egy ref = egy cél.
--
-- IDEMPOTENCIA
-- Az UPDATE csak akkor ír, ha a ref aktív, a mostani entitása a lista szerinti
-- RÉGI entitás, és a cél entitás létezik, nincs merge-ölve. Második futás:
-- 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run (alapértelmezett):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--       -f scripts/archive/2026-12/corrections-2026-12-11-ab-relink-149.sql
--   Élesítés (jóváhagyás után):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--       -f scripts/archive/2026-12/corrections-2026-12-11-ab-relink-149.sql
--
-- VISSZAÁLLÁS
--   A fájl végén kommentelt blokk az audit old_entity_id mezőjéből állítja
--   vissza a refet; maga is idempotens, saját rollback-audittal.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE fix (
    row_no          int  NOT NULL,
    ref_id          uuid NOT NULL,
    src_name        text NOT NULL,
    old_cc          text NOT NULL,
    new_cc          text NOT NULL,
    old_entity_id   uuid NOT NULL,
    new_entity_id   uuid NOT NULL,
    class           text NOT NULL
) ON COMMIT DROP;

INSERT INTO fix VALUES
    (1,'01a1e8a9-88c2-7709-bd84-c23bbfe6a87a','Andorra U17','AD','AD','01a1e3ca-1870-748a-a9b8-bcb0cdd6d588','01a1e8a9-88c2-7709-bd84-c23a2d467413','A'),
    (2,'01a1e8a9-88bc-7610-a72d-fe9ec669970a','Armenia U17','LU','AM','01a1e3ca-18b3-736b-91df-7b1769bbce71','01a1e8a9-88bc-7610-a72d-fe9d25745b22','A'),
    (3,'01a1e8a9-88d1-755a-8601-a31479197767','Austria U19','AT','AT','01a1e88c-19ee-7753-b58e-5eff8569a43d','01a1e8a9-88d1-755a-8601-a313051809c7','A'),
    (4,'01a1e8a9-88b5-715e-90f4-dc3dc367e975','Azerbaijan U17','AZ','AZ','01a1e3ca-1873-7685-9c9b-01a69cf56283','01a1e8a9-88b5-715e-90f4-dc3c4470cd97','A'),
    (5,'01a1e8a9-88e0-76e2-8e9a-59a71e2fd38a','Azerbaijan U19','FO','AZ','01a1e3ca-18b0-756d-9446-b6b711d6707a','01a1e8a9-88e0-76e2-8e9a-59a674cb9e30','A'),
    (6,'01a1e8a9-88ed-77f4-baa7-8219fb0b2f1c','Bahrain U17','BH','BH','01a1e8a9-886c-7082-aca4-bdbca6a82c37','01a1e8a9-88ed-77f4-baa7-8218bad23362','A'),
    (7,'01a1e8a9-88c6-7056-9b2f-3b5cfb32a691','Belgium U19','GB','BE','01a1e3ca-18b3-736b-91df-7b1d6e2ca3a4','01a1e8a9-88c5-70d7-97e5-83682f281b01','A'),
    (8,'01a1e8a9-88d5-7577-93e1-a01404b2c930','Bosnia and Herzegovina U19','DK','BA','01a1e88c-19ed-77e7-b668-64fc29c038e8','01a1e8a9-88d5-7577-93e1-a013dfc057ed','A'),
    (9,'01a1e8a9-88fe-7743-8bc5-9349a5762e38','Botswana U23','GN','BW','01a1e3d7-6654-7194-9f0a-1d5df091de51','01a1e8a9-88fe-7743-8bc5-934885d93a7a','A'),
    (10,'01a1e8a9-88f3-7177-9893-92fe6e9388bb','Brunei U17','KW','BN','01a1e8a9-886a-7388-be12-2b24090ac881','01a1e8a9-88f3-7177-9893-92fd26d29b57','A'),
    (11,'01a1e8a9-88f3-7177-9893-92fe6e9388bb','Brunei U17','KW','BN','01a1e8a9-886a-7388-be12-2b24090ac881','01a1e8a9-88f3-7177-9893-92fd26d29b57','A'),
    (12,'01a1e8a9-88ba-750d-be75-245675e14c53','Bulgaria U17','BG','BG','01a1e3ca-18b1-7197-88de-d75bdebd9ece','01a1e8a9-88ba-750d-be75-245532f1a72b','A'),
    (13,'01a1e8a9-88dd-74f2-84bf-1c54620a195a','Bulgaria U19','MD','BG','01a1e3ca-18ae-71e4-b6c2-1651550fcd91','01a1e8a9-88dd-74f2-84bf-1c5312d558cb','A'),
    (14,'01a1e8a9-8903-76a0-9bb0-7133ec6e217a','Cameroon U23','XX','CM','01a1fb4d-84ae-72ac-9363-dba4fc4ef8f9','01a1e8a9-8903-76a0-9bb0-713241a2e75f','A'),
    (15,'01a1e8a9-885a-74d7-b6df-f4ac28738f23','China U19','CN','CN','01a1e8a9-8882-72db-9400-acf624c21b17','01a1e8a9-888a-7328-bc6c-b0b3c63f0cf8','A'),
    (16,'01a1e8a9-888a-7328-bc6c-b0b4ea374180','China U19','KR','CN','01a1e8a9-8855-7307-9b21-7a37d32e3688','01a1e8a9-888a-7328-bc6c-b0b3c63f0cf8','A'),
    (17,'01a1f39f-a3cf-76ea-99a4-241056504f84','Cong An Ha Noi','XX','','01a1fa03-e777-762c-9a1c-15448edff1a7','01a1fa59-ccea-73aa-8db7-f5ac66f2da35','A'),
    (18,'01a1e8a9-887b-74ab-8f61-6320761f5ce7','Costa Rica U17','CR','CR','01a1e8a9-8887-7295-a215-637bf7e14836','01a1e8a9-887a-70ed-b54c-3fa158d0378c','A'),
    (19,'01a1e8a9-88c8-748a-af23-e94ab31c0011','Croatia U19','NL','HR','01a1e3ca-18b5-71ff-a1f2-e4afd658dc72','01a1e8a9-88c7-76df-bc98-67e8d9492935','A'),
    (20,'01a1e8a9-8860-7310-a8ea-d16cd0b3a808','Czech Republic U17','CH','CZ','01a1e3ca-18b4-77a3-b6b0-242c30285dce','01a1e8a9-8860-7310-a8ea-d16b02d91727','A'),
    (21,'01a1e8a9-88c5-70d7-97e5-836695d9a59a','Czech Republic U19','HU','CZ','01a1e88c-19ea-713f-9af1-52ba6535c18e','01a1e8a9-88c5-70d7-97e5-83651e87cc74','A'),
    (22,'01a1e8a9-88b6-71d6-8fe8-305be6e8fe0c','Denmark U17','DK','DK','01a1e88c-19ed-77e7-b668-64fc29c038e8','01a1e8a9-88b6-71d6-8fe8-305a1ee4bbe5','A'),
    (23,'01a1e8a9-88f3-7177-9893-92fb4a105c4c','Denmark U17','IR','DK','01a1e8a9-8858-7058-8778-0f49a24a4876','01a1e8a9-88b6-71d6-8fe8-305a1ee4bbe5','A'),
    (24,'01a1e8a9-88e4-7167-93bd-6eeb134f72b0','Denmark U21','NL','DK','01a1e3ca-18b5-71ff-a1f2-e4afd658dc72','01a1e8a9-88e3-717a-860f-0256f430a58e','A'),
    (25,'01a1e8a9-8903-76a0-9bb0-71362a5dd373','DR Congo U23','NG','CD','01a1e8a9-8914-7729-b56d-45788055f31a','01a1e8a9-8903-76a0-9bb0-7135c0069185','A'),
    (26,'01a1e8a9-886e-70e8-9116-121ff3b4efe6','Egypt U21','EG','EG','01a1e8a9-8909-7052-9e58-1b8a29199666','01a1e8a9-886e-70e8-9116-121e169fa306','A'),
    (27,'01a1e8a9-88d1-755a-8601-a31479197767','England U19','AT','GB','01a1e88c-19ee-7753-b58e-5eff8569a43d','01a1e8a9-88cc-7419-ba05-a82cc401fa72','A'),
    (28,'01a1e8a9-8907-7576-84c6-3c1ac52f40e2','Equatorial Guinea U23','NE','GQ','01a1e8a9-8915-72a3-98ea-9c52d32ab4d7','01a1e8a9-8907-7576-84c6-3c198148b46c','A'),
    (29,'01a1e8a9-88c0-70a5-8a90-1eeecebb5ccb','Estonia U17','EE','EE','01a1e3ca-18b1-7197-88de-d75eed4d653e','01a1e8a9-88c0-70a5-8a90-1eeddd8801ff','A'),
    (30,'01a1e8a9-88db-7714-8eea-3aed21b7e3e2','Estonia U19','XX','EE','01a1fb4c-8718-7561-935b-2fa264f0ac61','01a1e8a9-88da-75e6-bf8e-0aa6c9e6723e','A'),
    (31,'01a1e8a9-8900-7222-bf81-aee9515583a6','Ethiopia U23','MA','ET','01a1e8a9-8916-71cd-bad6-c45c2a3552fb','01a1e8a9-8900-7222-bf81-aee8432faca5','A'),
    (32,'01a1e8a9-88e3-717a-860f-0254c8ddcb70','Finland U21','IE','FI','01a1e88c-19e9-717a-b863-bf842b40fc54','01a1e8a9-88e3-717a-860f-0253fc3b4451','A'),
    (33,'01a1e8a9-88cc-7419-ba05-a82755535d44','France U19','GR','FR','01a1e3ca-18b5-71ff-a1f2-e4b27fe5b5fe','01a1e8a9-88cb-73d4-a7f0-ead90e2f6eb7','A'),
    (34,'01a1e8a9-8905-7457-a249-a26a8d8c5146','Gabon U23','GA','GA','01a1e8a9-890e-7150-990f-e641cab791a8','01a1e8a9-8905-7457-a249-a269a8f50729','A'),
    (35,'01a1e8a9-88b8-758e-ab92-c6d6d3f27941','Georgia U17','GE','GE','01a1e88c-19ec-7775-b6c5-528829f6f976','01a1e8a9-88b8-758e-ab92-c6d517dd3d18','A'),
    (36,'01a1e8a9-8867-74b6-820f-b7a44d1a186b','Georgia U18','GE','GE','01a1e88c-19ec-7775-b6c5-528829f6f976','01a1e8a9-8867-74b6-820f-b7a3b717ad2d','A'),
    (37,'01a1e8a9-88d0-736e-90d9-3af47ee9295a','Germany U19','DE','DE','01a1e3ca-18b5-71ff-a1f2-e4ac707535c3','01a1e8a9-88d0-736e-90d9-3af350ecf18a','A'),
    (38,'01a1e8a9-88d3-76a9-8486-641c4135ef81','Germany U19','LT','DE','01a1e3ca-18ad-7443-8016-3db79e46f438','01a1e8a9-88d0-736e-90d9-3af350ecf18a','A'),
    (39,'01a1e8a9-8872-74d9-ab58-7c2674bcf038','Germany U21','DE','DE','01a1e3ca-18b5-71ff-a1f2-e4ac707535c3','01a1e8a9-8872-74d9-ab58-7c25c4fc92b4','A'),
    (40,'01a1e8a9-8901-7706-99ae-19ac6509e43f','Ghana U23','GH','GH','01a1e3ca-18ab-72b3-b1fe-3acc13b3c802','01a1e8a9-8901-7706-99ae-19abbe529b7a','A'),
    (41,'01a1e8a9-88d7-70f7-8aa1-afedf3ecf0c6','Gibraltar U19','GI','GI','01a1e3ca-18ac-777f-8902-b771850d1449','01a1e8a9-88d7-70f7-8aa1-afec0085a03a','A'),
    (42,'01a1e8a9-88e8-7493-bafc-1fcdcfcc2c8d','Guam U17','MY','GU','01a1e8a9-8864-759a-baf8-435ac294d868','01a1e8a9-88e8-7493-bafc-1fcc2e0c2c43','A'),
    (43,'01a1e8a9-88e8-7493-bafc-1fcdcfcc2c8d','Guam U17','MY','GU','01a1e8a9-8864-759a-baf8-435ac294d868','01a1e8a9-88e8-7493-bafc-1fcc2e0c2c43','A'),
    (44,'01a1e8a9-8900-7222-bf81-aeec76fd9a07','Guinea U23','BW','GN','01a1e8a9-890c-7393-ac46-1f9b9efd83a4','01a1e8a9-8900-7222-bf81-aeeb6910741f','A'),
    (45,'01a1e8a9-88cc-7419-ba05-a82ab590f3b1','Iceland U19','IS','IS','01a1e3ca-18b2-72d9-9688-ae5ddc9a23a8','01a1e8a9-88cc-7419-ba05-a8294ac5febf','A'),
    (46,'01a1e8a9-88ec-77be-87c2-84260df3e8e4','India U17','PS','IN','01a1e8a9-8863-77a5-af82-795e887609db','01a1e8a9-88ec-77be-87c2-84259693c4ee','A'),
    (47,'01a1e8a9-88ea-7554-a02f-2414d8638f9e','Iraq U17','IQ','IQ','01a1e8a9-887e-7561-8765-27c695b413f6','01a1e8a9-88ea-7554-a02f-24138de90d61','A'),
    (48,'01a1e8a9-888c-7121-834c-57b3e733c76e','Iraq U23','IQ','IQ','01a1e8a9-887e-7561-8765-27c695b413f6','01a1e8a9-888b-72f8-bf39-9e997a272235','A'),
    (49,'01a1e8a9-88bd-7255-94d0-d65c5e1c3a7a','Ireland U17','IE','IE','01a1e88c-19e9-717a-b863-bf842b40fc54','01a1e8a9-88bd-7255-94d0-d65bd47daccf','A'),
    (50,'01a1e8a9-88c7-76df-bc98-67e694503e59','Ireland U19','NO','IE','01a1e88c-19e5-712f-8423-02c710e1bc91','01a1e8a9-88c7-76df-bc98-67e512f55646','A'),
    (51,'01a1e8a9-88ce-7252-a010-f34c8ad53bb5','Israel U19','IL','IL','01a1e88c-19e8-73e1-afd1-fc4f4737b665','01a1e8a9-88ce-7252-a010-f34b37c0aa68','A'),
    (52,'01a1e8a9-8906-76d4-8a2b-054fab1241b4','Ivory Coast U23','CI','CI','01a1e8a9-890d-7473-8c56-20ff72350967','01a1e8a9-8905-7457-a249-a26c72cfd40b','A'),
    (53,'01a1e8a9-888d-70b3-92c6-138b67a665f0','Japan U21','JP','JP','01a1e8a9-8877-72de-80e8-25e1381057f9','01a1e8a9-888c-7121-834c-57b83a66a5f9','A'),
    (54,'01a1e8a9-88f3-7177-9893-92fb4a105c4c','Jordan U17','IR','JO','01a1e8a9-8858-7058-8778-0f49a24a4876','01a1f823-9478-7235-8539-67a8ae14ba10','A'),
    (55,'01a1e8a9-888b-72f8-bf39-9e974313a49b','Jordan U23','AE','JO','01a1e8a9-887d-720f-8af0-eed568fe9ba3','6f0d5893-2600-4db2-a638-5be873dc5cc8','A'),
    (56,'01a1e8a9-88af-77d2-ae0b-f13ffdd382dd','Kazakhstan U17','KZ','KZ','01a1e3ca-18b0-756d-9446-b6bafa0cb856','01a1e8a9-88af-77d2-ae0b-f13eb1a0d5a6','A'),
    (57,'01a1e8a9-888d-70b3-92c6-138ec38448e1','Kazakhstan U18','KZ','KZ','01a1e3ca-18b0-756d-9446-b6bafa0cb856','01a1e8a9-888d-70b3-92c6-138df20c33b3','A'),
    (58,'01a1e8a9-88d0-736e-90d9-3af152b96257','Kazakhstan U19','XK','KZ','01a1e88c-19e7-71ec-b047-3585680674ee','01a1e8a9-88cf-7549-8ca5-3e54f67ef631','A'),
    (59,'01a1e8a9-8901-7706-99ae-19a92e1bec04','Kenya U23','KE','KE','01a1e8a9-8911-73ff-83fb-e0e713c17ebd','01a1e8a9-8901-7706-99ae-19a833f842c2','A'),
    (60,'01a1e8a9-88b3-749c-a619-150f8019e458','Kosovo U17','XK','XK','01a1e88c-19e7-71ec-b047-3585680674ee','01a1e8a9-88b3-749c-a619-150e2a860bca','A'),
    (61,'01a1e8a9-88c9-75ba-84d0-081cad72f017','Kosovo U19','KZ','XK','01a1e3ca-18b0-756d-9446-b6bafa0cb856','01a1e8a9-88c9-75ba-84d0-081b0b2ee56d','A'),
    (62,'01a1e8a9-88e9-74d8-8183-ea5a897fb9ef','Kuwait U17','BN','KW','01a1e8a9-8851-74e3-a516-569e1d8cee5f','01a1e8a9-88e9-74d8-8183-ea59bee02325','A'),
    (63,'01a1e8a9-88e7-766e-b6c0-72d9cdd9ee07','Kyrgyzstan U17','KG','KG','01a1e8a9-8864-759a-baf8-435dfdf3164a','01a1e8a9-88f2-76b4-8f5b-7175c50c38d0','A'),
    (64,'01a1e8a9-88f2-76b4-8f5b-7176b506fdb0','Kyrgyzstan U17','YE','KG','01a1e8a9-8882-72db-9400-acf9a66c55d7','01a1e8a9-88f2-76b4-8f5b-7175c50c38d0','A'),
    (65,'01a1e8a9-8879-7329-b823-79f1639269be','Lebanon U23','LB','LB','01a1e8a9-8868-73ea-bc8b-eafa437df255','01a1e8a9-8878-705c-bd3c-fcb1eebc2624','A'),
    (66,'01a1e8a9-88fb-7089-b280-773b1fe0dbf9','Libya U23','LY','LY','01a1e8a9-8908-7357-bbad-bce655cfcf50','01a1e8a9-88fb-7089-b280-773a6b982976','A'),
    (67,'01a1e8a9-88fb-7089-b280-773b1fe0dbf9','Libya U23','LY','LY','01a1e8a9-8908-7357-bbad-bce655cfcf50','01a1e8a9-88fb-7089-b280-773a6b982976','A'),
    (68,'01a1e8a9-88d5-7577-93e1-a011a7785bfe','Liechtenstein U19','LI','LI','01a1e3ca-18ab-72b3-b1fe-3ad0297546f6','01a1e8a9-88d5-7577-93e1-a010fdff18ea','A'),
    (69,'01a1e8a9-88ae-734c-8e11-26cc6d081582','Lithuania U17','LT','LT','01a1e3ca-18ad-7443-8016-3db79e46f438','01a1e8a9-88ae-734c-8e11-26cb970807ee','A'),
    (70,'01a1e8a9-88bc-7610-a72d-fe9ec669970a','Luxembourg U17','LU','LU','01a1e3ca-18b3-736b-91df-7b1769bbce71','01a1e8a9-88be-744a-8784-c2779115ea30','A'),
    (71,'01a1e8a9-88fd-75ef-ad6e-61dcdf659f34','Madagascar U23','MG','MG','01a1e8a9-8919-777c-89ea-8381492d0597','01a1e8a9-88fd-75ef-ad6e-61db1931508d','A'),
    (72,'01a1e8a9-88fc-7058-bc5f-6baa16698370','Madagascar U23','ZA','MG','01a1e8a9-8918-7618-9067-b500513312d3','01a1e8a9-88fd-75ef-ad6e-61db1931508d','A'),
    (73,'01a1e8a9-8904-76aa-be3d-04ff48264113','Mali U23','ML','ML','01a1e8a9-8919-777c-89ea-838465dd2c71','01a1e8a9-8904-76aa-be3d-04fe458035e2','A'),
    (74,'01a1e8a9-88bf-708f-8f0d-efbf2a582ba7','Malta U17','MT','MT','01a1e3ca-18ac-777f-8902-b76ee000fd2b','01a1e8a9-88b0-7552-8ecb-78903aaab931','A'),
    (75,'01a1e8a9-88b0-7552-8ecb-7891875c0870','Malta U17','NL','MT','01a1e3ca-18b5-71ff-a1f2-e4afd658dc72','01a1e8a9-88b0-7552-8ecb-78903aaab931','A'),
    (76,'01a1e8a9-88d4-772c-910e-eeb0473f89da','Malta U19','MT','MT','01a1e3ca-18ac-777f-8902-b76ee000fd2b','01a1e8a9-88d7-70f7-8aa1-afe9dc8431e8','A'),
    (77,'01a1e8a9-88d7-70f7-8aa1-afea27f67b2c','Malta U19','MK','MT','01a1e3ca-18b4-77a3-b6b0-242f33be36d1','01a1e8a9-88d7-70f7-8aa1-afe9dc8431e8','A'),
    (78,'01a1e8a9-8889-7300-8f23-ee6868419bc9','Mexico U23','KR','MX','01a1e8a9-8855-7307-9b21-7a37d32e3688','01a1e8a9-8874-7179-b962-dcbcc7018e19','A'),
    (79,'01a1e8a9-88e1-7520-959e-cd221d6ebc2d','Moldova U19','BG','MD','01a1e3ca-18b1-7197-88de-d75bdebd9ece','01a1e8a9-88e1-7520-959e-cd213f2807aa','A'),
    (80,'01a1e8a9-88be-744a-8784-c2757feabde9','Montenegro U17','PL','ME','01a1e88c-19e4-7349-93ba-0734b8516677','01a1e8a9-88b7-77eb-8d71-514fc174796a','A'),
    (81,'01a1e8a9-88fd-75ef-ad6e-61d91ac591bc','Morocco U23','ET','MA','01a1e8a9-891a-72bc-b088-5b2a517981c8','01a1e8a9-88fd-75ef-ad6e-61d834579abf','A'),
    (82,'01a1e8a9-88bf-708f-8f0d-efbf2a582ba7','Netherlands U17','MT','NL','01a1e3ca-18ac-777f-8902-b76ee000fd2b','01a1e8a9-88bf-708f-8f0d-efbe546b3fd0','A'),
    (83,'01a1e8a9-88b0-7552-8ecb-7891875c0870','Netherlands U17','NL','NL','01a1e3ca-18b5-71ff-a1f2-e4afd658dc72','01a1e8a9-88bf-708f-8f0d-efbe546b3fd0','A'),
    (84,'01a1e8a9-885f-763e-82ce-5a5cfa0f0fff','Netherlands U18','SE','NL','01a1e88c-19dd-7402-b9a2-341860481f90','01a1e8a9-885f-763e-82ce-5a5b6950829a','A'),
    (85,'01a1e8a9-88c8-748a-af23-e94ab31c0011','Netherlands U19','NL','NL','01a1e3ca-18b5-71ff-a1f2-e4afd658dc72','01a1e8a9-88c8-748a-af23-e949acbfd48a','A'),
    (86,'01a1e8a9-88e4-7167-93bd-6eeef76539c0','Netherlands U21','DK','NL','01a1e88c-19ed-77e7-b668-64fc29c038e8','01a1e8a9-88e4-7167-93bd-6eed9a9f9cb0','A'),
    (87,'01a1e8a9-88ff-75d4-bb29-79248c71c1e3','Niger U23','GQ','NE','01a1e3d7-6656-71e2-9494-bbea68590427','01a1e8a9-88ff-75d4-bb29-7923b1f9cd15','A'),
    (88,'01a1e8a9-88b1-75e4-bde5-cec3e51bfa6a','North Macedonia U17','MK','MK','01a1e3ca-18b4-77a3-b6b0-242f33be36d1','01a1e8a9-88b1-75e4-bde5-cec2cf928401','A'),
    (89,'01a1e8a9-88d4-772c-910e-eeb0473f89da','North Macedonia U19','MT','MK','01a1e3ca-18ac-777f-8902-b76ee000fd2b','01a1e8a9-88d4-772c-910e-eeaf85480747','A'),
    (90,'01a1e8a9-88d7-70f7-8aa1-afea27f67b2c','North Macedonia U19','MK','MK','01a1e3ca-18b4-77a3-b6b0-242f33be36d1','01a1e8a9-88d4-772c-910e-eeaf85480747','A'),
    (91,'01a1e8a9-88bb-76b6-923c-c05c7ba678bb','Northern Ireland U17','DE','GB','01a1e3ca-18b5-71ff-a1f2-e4ac707535c3','01a1e8a9-88b9-7547-80f4-ff06c0adf519','A'),
    (92,'01a1e8a9-88ba-750d-be75-2453c5e711f9','Northern Ireland U17','GB','GB','01a1e88c-19e6-70f1-b3a0-cf1571a9a8c1','01a1e8a9-88b9-7547-80f4-ff06c0adf519','A'),
    (93,'01a1e8a9-88db-7714-8eea-3af0fa289b89','Northern Ireland U19','GB','GB','01a1e88c-19e6-70f1-b3a0-cf1571a9a8c1','01a1e8a9-88db-7714-8eea-3aef203330bb','A'),
    (94,'01a1e8a9-88c9-75ba-84d0-0819a7501900','Norway U19','IE','NO','01a1e88c-19e9-717a-b863-bf842b40fc54','01a1e8a9-88c9-75ba-84d0-081803c92344','A'),
    (95,'01a1e8a9-8875-723f-a28d-bc00e993bbbf','Norway U21','PT','NO','01a1e88c-19e2-7073-9b88-c260f23482ac','01a1e8a9-8875-723f-a28d-bbff517454c3','A'),
    (96,'01a1e8a9-88ed-77f4-baa7-821cd0b9ccb6','Oman U17','OM','OM','01a1e8a9-8853-724e-a4ab-ba6571af33d9','01a1e8a9-88ed-77f4-baa7-821b5489abee','A'),
    (97,'01a1e8a9-88f5-7581-a120-44dda9a09a9d','Palestine U17','IN','PS','01a1e8a9-88f6-73cb-a544-39abc6d869f9','01a1e8a9-88f5-7581-a120-44dc93ff4aed','A'),
    (98,'01a1e8a9-88d6-73b6-8573-bfcf439c5683','Poland U19','LU','PL','01a1e3ca-18b3-736b-91df-7b1769bbce71','01a1e8a9-88db-7714-8eea-3af223e401f2','A'),
    (99,'01a1e8a9-88dc-73ef-80e0-51a4d4bbf3d6','Poland U19','PL','PL','01a1e88c-19e4-7349-93ba-0734b8516677','01a1e8a9-88db-7714-8eea-3af223e401f2','A'),
    (100,'01a1e8a9-88ad-7306-8d0f-be2b98921174','Poland U20','RO','PL','01a1e88c-19e0-72f7-9573-1ad29e05a22f','01a1e8a9-88ad-7306-8d0f-be2ad66af316','A'),
    (101,'01a1e8a9-888e-73aa-a6dd-8d29c3a534b6','Poland U21','PL','PL','01a1e88c-19e4-7349-93ba-0734b8516677','01a1e8a9-888e-73aa-a6dd-8d28498686f5','A'),
    (102,'01a1e8a9-88b8-758e-ab92-c6d3afec2c7b','Portugal U17','RS','PT','01a1e3ca-18b6-7253-a3ec-bacb9e2df7eb','01a1e8a9-88b8-758e-ab92-c6d2b2c62195','A'),
    (103,'01a1e8a9-885c-7220-89d4-6e5045d3dde7','Portugal U18','PT','PT','01a1e88c-19e2-7073-9b88-c260f23482ac','01a1e8a9-885c-7220-89d4-6e4fd4da6684','A'),
    (104,'01a1e8a9-88c4-70a1-bfd5-d90d0303c73c','Portugal U19','SE','PT','01a1e88c-19dd-7402-b9a2-341860481f90','01a1e8a9-88c4-70a1-bfd5-d90cca458aef','A'),
    (105,'01a1e8a9-8883-775b-8f35-de26c726558e','Portugal U21','NO','PT','01a1e88c-19e5-712f-8423-02c710e1bc91','01a1e8a9-8883-775b-8f35-de25ae70d03a','A'),
    (106,'01a1e8a9-88cf-7549-8ca5-3e527bc79431','Romania U19','RO','RO','01a1e88c-19e0-72f7-9573-1ad29e05a22f','01a1e8a9-88cf-7549-8ca5-3e51911e4b97','A'),
    (107,'01a1e8a9-88ad-7306-8d0f-be281f107eed','Romania U20','PL','RO','01a1e88c-19e4-7349-93ba-0734b8516677','01a1e8a9-88ac-713a-9f90-486f6fe37cd6','A'),
    (108,'01a1e8a9-8902-75f3-b77f-8af917a729dc','Rwanda U23','RW','RW','01a1e8a9-890c-7393-ac46-1f9e41e8948f','01a1e8a9-8902-75f3-b77f-8af82c38bd13','A'),
    (109,'01a1e8a9-88b4-7088-91af-b0118f1f191c','San Marino U17','HU','SM','01a1e88c-19ea-713f-9af1-52ba6535c18e','01a1e8a9-88b4-7088-91af-b010d1eb6cbc','A'),
    (110,'01a1e8a9-88de-76c1-81fe-73a1f13a8523','San Marino U19','GE','SM','01a1e88c-19ec-7775-b6c5-528829f6f976','01a1e8a9-88de-76c1-81fe-73a023783624','A'),
    (111,'01a1e8a9-8873-763d-9400-3edbfd46f759','Saudi Arabia U23','KW','XX','01a1e8a9-886a-7388-be12-2b24090ac881','01a1e8a9-8873-763d-9400-3eda939eacdb','B'),
    (112,'01a1e8a9-88bc-7610-a72d-fe9b9e5a7fe5','Scotland U17','GB','GB','01a1e3ca-18b3-736b-91df-7b1d6e2ca3a4','01a1e8a9-88bc-7610-a72d-fe9ac0570670','A'),
    (113,'01a1e8a9-88fc-7058-bc5f-6bad5a093096','Senegal U23','SN','SN','01a1e3ca-18aa-777a-bb4c-36832308999e','01a1e8a9-8906-76d4-8a2b-05513e269814','A'),
    (114,'01a1e8a9-8906-76d4-8a2b-055211224e1f','Senegal U23','SS','SN','01a1e8a9-8909-7052-9e58-1b8dcc6703d7','01a1e8a9-8906-76d4-8a2b-05513e269814','A'),
    (115,'01a1e8a9-88b4-7088-91af-b00ec018c646','Serbia U17','PT','RS','01a1e88c-19e2-7073-9b88-c260f23482ac','01a1e8a9-88b4-7088-91af-b00d0f2dd362','A'),
    (116,'01a1e8a9-88d6-73b6-8573-bfcc1284a9dd','Serbia U19','RS','RS','01a1e3ca-18b6-7253-a3ec-bacb9e2df7eb','01a1e8a9-88d6-73b6-8573-bfcb0b1b1f8b','A'),
    (117,'01a1e8a9-88c1-736c-89bf-94a0b1e97518','Slovakia U17','XX','SK','01a1fb4c-8718-7561-935b-2fa264f0ac61','01a1e8a9-88c1-736c-89bf-949fe428fe97','A'),
    (118,'01a1e8a9-88dd-74f2-84bf-1c577a2d199a','Slovakia U19','EE','SK','01a1e3ca-18b1-7197-88de-d75eed4d653e','01a1e8a9-88dd-74f2-84bf-1c56304a9de6','A'),
    (119,'01a1e8a9-88c4-70a1-bfd5-d9103a39f871','Slovenia U19','XX','SI','01a1fb4c-86cb-7140-8de9-9f299780e3e6','01a1e8a9-88c4-70a1-bfd5-d90fc95a0aab','A'),
    (120,'01a1e8a9-88fd-75ef-ad6e-61dcdf659f34','South Africa U23','MG','ZA','01a1e8a9-8919-777c-89ea-8381492d0597','01a1e8a9-88fb-7089-b280-773d9e81f136','A'),
    (121,'01a1e8a9-88fc-7058-bc5f-6baa16698370','South Africa U23','ZA','ZA','01a1e8a9-8918-7618-9067-b500513312d3','01a1e8a9-88fb-7089-b280-773d9e81f136','A'),
    (122,'01a1e8a9-885a-74d7-b6df-f4ac28738f23','South Korea U19','CN','KR','01a1e8a9-8882-72db-9400-acf624c21b17','01a1e8a9-8859-73b2-b907-e98f028a0d95','A'),
    (123,'01a1e8a9-888a-7328-bc6c-b0b4ea374180','South Korea U19','KR','KR','01a1e8a9-8855-7307-9b21-7a37d32e3688','01a1e8a9-8859-73b2-b907-e98f028a0d95','A'),
    (124,'01a1e8a9-8889-7300-8f23-ee6868419bc9','South Korea U21','KR','XX','01a1e8a9-8855-7307-9b21-7a37d32e3688','01a1e8a9-8889-7300-8f23-ee6714bd9681','B'),
    (125,'01a1e8a9-88fc-7058-bc5f-6bad5a093096','South Sudan U23','SN','SS','01a1e3ca-18aa-777a-bb4c-36832308999e','01a1e8a9-88fc-7058-bc5f-6bac623bfab8','A'),
    (126,'01a1e8a9-8906-76d4-8a2b-055211224e1f','South Sudan U23','SS','SS','01a1e8a9-8909-7052-9e58-1b8dcc6703d7','01a1e8a9-88fc-7058-bc5f-6bac623bfab8','A'),
    (127,'01a1e8a9-88b5-715e-90f4-dc40d9416b14','Sweden U17','SE','SE','01a1e88c-19dd-7402-b9a2-341860481f90','01a1e8a9-88b5-715e-90f4-dc3f11d15f12','A'),
    (128,'01a1e8a9-8874-7179-b962-dcba51865f61','Sweden U18','NL','SE','01a1e3ca-18b5-71ff-a1f2-e4afd658dc72','01a1e8a9-8874-7179-b962-dcb9070bbf5d','A'),
    (129,'01a1e8a9-88d2-70a8-9b0d-96685ea7bcbd','Sweden U19','PT','SE','01a1e88c-19e2-7073-9b88-c260f23482ac','01a1e8a9-88d1-755a-8601-a3165aa9942b','A'),
    (130,'01a1e8a9-88d9-70f5-bc6f-e83466e402fa','Switzerland U19','CH','CH','01a1e3ca-18b4-77a3-b6b0-242c30285dce','01a1e8a9-88d9-70f5-bc6f-e8331ba348ae','A'),
    (131,'01a1e8a9-88ea-7554-a02f-241729264be2','Syria U17','SY','SY','01a1e8a9-886f-744d-85a2-9f2826105b01','01a1e8a9-88f0-769d-bd4a-adc88450266d','A'),
    (132,'01a1e8a9-88f0-769d-bd4a-adc9c09ed68c','Syria U17','AE','SY','01a1e8a9-887d-720f-8af0-eed568fe9ba3','01a1e8a9-88f0-769d-bd4a-adc88450266d','A'),
    (133,'01a1e8a9-8887-7295-a215-6379b4c69a02','Tajikistan U19','TJ','TJ','01a1e8a9-8844-7448-bbf4-4c3d49b2f8a4','01a1e8a9-8886-76cf-8fcc-1438f5305c96','A'),
    (134,'01a1e8a9-88f2-76b4-8f5b-7173db514b56','Thailand U17','TH','TH','01a1e8a9-8852-7131-ad3e-052451648738','01a1e8a9-88f1-72d0-9dfa-f03bd3bea1de','A'),
    (135,'01a1e8a9-88ff-75d4-bb29-79210435ed86','Tunisia U23','TN','TN','01a1e8a9-8912-775f-80ff-fd781c53e54d','01a1e8a9-88fe-7743-8bc5-934bf255a1ea','A'),
    (136,'01a1e8a9-8861-7125-a1f8-9918838bea10','Turkey U18','DE','TR','01a1e3ca-18b5-71ff-a1f2-e4ac707535c3','01a1e8a9-8860-7310-a8ea-d16eec0ba54c','A'),
    (137,'01a1e8a9-88b2-71c1-8223-cf8d4543afdf','Ukraine U17','UA','UA','01a1e88c-19dc-70f7-a895-6ea443ea574e','01a1e8a9-88b2-71c1-8223-cf8c2284c613','A'),
    (138,'01a1e8a9-8871-775b-be3b-43b2d42999cd','Ukraine U21','UA','UA','01a1e88c-19dc-70f7-a895-6ea443ea574e','01a1e8a9-8870-7029-a94f-52998d3cefae','A'),
    (139,'01a1e8a9-88ea-7554-a02f-241729264be2','United Arab Emirates U17','SY','AE','01a1e8a9-886f-744d-85a2-9f2826105b01','01a1e8a9-88ea-7554-a02f-2416e8579973','A'),
    (140,'01a1e8a9-88f0-769d-bd4a-adc9c09ed68c','United Arab Emirates U17','AE','AE','01a1e8a9-887d-720f-8af0-eed568fe9ba3','01a1e8a9-88ea-7554-a02f-2416e8579973','A'),
    (141,'01a1e8a9-888b-72f8-bf39-9e974313a49b','United Arab Emirates U23','AE','AE','01a1e8a9-887d-720f-8af0-eed568fe9ba3','01a1e8a9-888b-72f8-bf39-9e965243d3a4','A'),
    (142,'01a1e8a9-8857-75a7-a25a-c1ce44fe9cc7','United States U20','PY','US','01a1e8a9-8871-775b-be3b-43b46b35661c','01a1e8a9-8856-7441-94a1-cf3977947618','A'),
    (143,'01a1e8a9-8857-75a7-a25a-c1ce44fe9cc7','USA U20','PY','XX','01a1e8a9-8871-775b-be3b-43b46b35661c','01a21302-dd80-7678-8437-0e8045e109c1','B'),
    (144,'01a1e8a9-887c-7484-8a22-607ba3fac76f','Vietnam U19','VN','VN','01a1e8a9-885d-7253-8d2e-01e234ad6fea','01a1e8a9-887c-7484-8a22-607a39439d74','A'),
    (145,'01a1e8a9-88b7-77eb-8d71-514d783a1638','Wales U17','GB','GB','01a1e88c-19cb-75c4-bd27-872c23a46511','01a1e8a9-88b6-71d6-8fe8-305d757f8265','A'),
    (146,'01a1e8a9-88c6-7056-9b2f-3b5f3b9f96fb','Wales U19','GB','GB','01a1e88c-19cb-75c4-bd27-872c23a46511','01a1e8a9-88c6-7056-9b2f-3b5e74bb0359','A'),
    (147,'01a1e8a9-88e7-766e-b6c0-72d9cdd9ee07','Yemen U17','KG','YE','01a1e8a9-8864-759a-baf8-435dfdf3164a','01a1e8a9-88e6-70c0-9fb7-c5263f411033','A'),
    (148,'01a1e8a9-88f2-76b4-8f5b-7176b506fdb0','Yemen U17','YE','YE','01a1e8a9-8882-72db-9400-acf9a66c55d7','01a1e8a9-88e6-70c0-9fb7-c5263f411033','A'),
    (149,'01a1e8a9-8904-76aa-be3d-0502dd456382','Zimbabwe U23','ZW','ZW','01a1e3d7-6652-71ef-9913-db6621955cc0','01a1e8a9-8904-76aa-be3d-05017e01f1b1','A');

-- Egy ref = egy cél. A többféle célú ref kimarad (kézi döntés).
CREATE TEMP TABLE fix_unique ON COMMIT DROP AS
SELECT DISTINCT ON (ref_id) *
  FROM fix
 WHERE ref_id NOT IN (
       SELECT ref_id FROM fix GROUP BY ref_id HAVING count(DISTINCT new_entity_id) > 1)
 ORDER BY ref_id, row_no;

-- 1. Őr: a lista és a valóság egyezése.
SELECT (SELECT count(*) FROM fix)                                     AS fix_rows,
       (SELECT count(*) FROM fix_unique)                              AS unique_refs,
       (SELECT count(*) FROM fix) - (SELECT count(*) FROM fix_unique) AS conflict_rows,
       (SELECT count(DISTINCT ref_id) FROM fix WHERE ref_id IN (
           SELECT ref_id FROM fix GROUP BY ref_id
            HAVING count(DISTINCT new_entity_id) > 1))                 AS conflict_refs,
       count(*) FILTER (WHERE r.id IS NULL)                            AS missing_ref,
       count(*) FILTER (WHERE r.status <> 'active')                    AS not_active,
       count(*) FILTER (WHERE r.entity_id = f.new_entity_id)           AS already_ok,
       count(*) FILTER (WHERE r.entity_id <> f.old_entity_id
                          AND r.entity_id <> f.new_entity_id)           AS moved_elsewhere,
       count(*) FILTER (WHERE e.id IS NULL)                            AS missing_new_entity,
       count(*) FILTER (WHERE e.merged_into_id IS NOT NULL)            AS new_is_merged,
       count(*) FILTER (WHERE t.age_group <> 'youth')                  AS new_not_youth,
       count(*) FILTER (WHERE r.entity_id = f.old_entity_id
                          AND r.status = 'active'
                          AND e.id IS NOT NULL
                          AND e.merged_into_id IS NULL
                          AND (t.age_group = 'youth' OR t.branch = 'youth')) AS would_update
  FROM fix_unique f
  LEFT JOIN identity.source_entity_ref r ON r.id = f.ref_id
  LEFT JOIN core.entity e ON e.id = f.new_entity_id
  LEFT JOIN core.team t ON t.entity_id = e.id;

-- 2. A kézi döntésre váró refek.
SELECT f.ref_id, string_agg(DISTINCT f.src_name, ' / ' ORDER BY f.src_name) AS nevek,
       count(DISTINCT f.new_entity_id) AS jeloltek
  FROM fix f
 WHERE f.ref_id IN (SELECT ref_id FROM fix GROUP BY ref_id
                    HAVING count(DISTINCT new_entity_id) > 1)
 GROUP BY f.ref_id
 ORDER BY 2;

-- 3. Élesítés.
\if :apply
WITH moved AS (
    UPDATE identity.source_entity_ref r
       SET entity_id = f.new_entity_id
      FROM fix_unique f
     WHERE r.id = f.ref_id
       AND r.status = 'active'
       AND r.entity_id = f.old_entity_id
       AND EXISTS (SELECT 1 FROM core.entity e
                     JOIN core.team t ON t.entity_id = e.id
                    WHERE e.id = f.new_entity_id
                      AND e.merged_into_id IS NULL
                      AND (t.age_group = 'youth' OR t.branch = 'youth'))
    RETURNING r.id, r.source_id, r.source_entity_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_ref_relink', 'source_entity_ref', m.id,
       jsonb_build_object(
         'batch', 'team-ref-repair-2026-12-10',
         'reason', 'A/B relink: a forrás markeres neve (U-korosztály) youth entitást kér, a mostani cél senior vagy férfi.',
         'rule', 'marker_name_single_candidate',
         'source_entity_ref_name', f.src_name,
         'class', f.class,
         'source_id', m.source_id,
         'source_entity_id', m.source_entity_id,
         'old_entity_id', f.old_entity_id,
         'new_entity_id', f.new_entity_id,
         'old_cc', f.old_cc,
         'new_cc', f.new_cc),
       now()
  FROM moved m
  JOIN fix_unique f ON f.ref_id = m.id;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

-- 4. Utóellenőrzés.
SELECT count(*) FILTER (WHERE r.entity_id = f.new_entity_id) AS ok,
       count(*) FILTER (WHERE r.entity_id <> f.new_entity_id) AS not_ok
  FROM fix_unique f JOIN identity.source_entity_ref r ON r.id = f.ref_id;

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
--        AND a.detail->>'batch' = 'team-ref-repair-2026-12-10'
--        AND NOT EXISTS (
--            SELECT 1 FROM ops.audit_event r
--             WHERE r.action = 'identity_ref_relink_rollback'
--               AND r.subject_id = a.subject_id
--               AND r.created_at > a.created_at)
-- ), restored AS (
--     UPDATE identity.source_entity_ref r
--        SET entity_id = b.old_entity
--       FROM applied b
--      WHERE r.id = b.id AND r.entity_id = b.new_entity
--     RETURNING r.id
-- )
-- INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
-- SELECT gen_random_uuid(), 'cli', 'identity_ref_relink_rollback', 'source_entity_ref', x.id,
--        jsonb_build_object('batch', 'team-ref-repair-2026-12-10',
--                           'reason', 'rollback: vissza a senior/férfi célra'),
--        now()
--   FROM restored x;
-- COMMIT;
