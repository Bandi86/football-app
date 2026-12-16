-- 2026-12-11 — F1 ifjúsági relink: a keresztezett refek javítása (A opció)
--
-- PROBLÉMA
-- A 2026-12-11-i F1 újrafuttatás a review-név országának youth entitására
-- relinkelt. Keresztezett refeknél a review-név az ELLENFÉL csapata, ezért a
-- ref rossz ország youth csapatára mutat. Az audit sorok elvesztek, a hiba
-- SQL-ből nem látszik. Részletek:
-- docs/decisions/2026-12-11-f1-relink-incident.md
--
-- BIZONYÍTÉK (forrás-oldal)
-- A soccerway mérkőzés-URL a csapat kódját és nevét tartalmazza:
--   https://www.soccerway.com/match/x-<kód>/y-<ellenfél kód>
-- A szerver a kanonikus URL-re irányít: /match/<saját név>-<kód>/<ellenfél>-<kód>/
-- A saját név a forrás igazsága; ezt hasonlítjuk a mostani célhoz.
-- robots.txt: a /match/ útvonal engedélyezett; a lekérés 1 kérés/másodperc.
-- 126 forráskódból 165 kód neve lett feloldva, 0 hiba.
--
-- EREDMÉNY
--   126 ref: 67 helyes (a mostani cél neve = a forrás neve), 59 keresztezett
--   59-ből 58 egyértelműen javítható, 1 kézi döntés (Kuwait U23 két entitás)
--
-- IDEMPOTENCIA
--   Az UPDATE csak akkor ír, ha a ref mostani entitása a régi. Második futás:
--   0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run (alapértelmezett):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--       -f scripts/archive/2026-12/corrections-2026-12-11-f1-relink-fix.sql
--   Élesítés (jóváhagyás után):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--       -f scripts/archive/2026-12/corrections-2026-12-11-f1-relink-fix.sql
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
    ref_id          uuid PRIMARY KEY,
    source_entity_id text NOT NULL,
    old_name        text NOT NULL,
    old_cc          text NOT NULL,
    old_entity_id   uuid NOT NULL,
    new_name        text NOT NULL,
    new_entity_id   uuid NOT NULL,
    source_slug     text NOT NULL,
    other_code      text NOT NULL
) ON COMMIT DROP;

INSERT INTO fix VALUES
    ('01a1e8a9-88bc-7610-a72d-fe9ec669970a','GzgSiqlI','AM','Armenia U17','01a1e8a9-88bc-7610-a72d-fe9d25745b22','Luxembourg U17','01a1e8a9-88be-744a-8784-c2779115ea30','luxembourg','CAIJ89j7'),
    ('01a1e8a9-88e0-76e2-8e9a-59a71e2fd38a','6ed4wPvO','AZ','Azerbaijan U19','01a1e8a9-88e0-76e2-8e9a-59a674cb9e30','Faroe Islands U19','01a1e8a9-88d8-71af-8970-19a3881d9b22','faroe-islands','Wh6VxEJ0'),
    ('01a1e8a9-88c6-7056-9b2f-3b5cfb32a691','t6WICvNS','BE','Belgium U19','01a1e8a9-88c5-70d7-97e5-83682f281b01','Scotland U19','01a1e8a9-88ca-77f4-b781-db26fdee188f','scotland','h8fvyhlD'),
    ('01a1e8a9-88d5-7577-93e1-a01404b2c930','xC8VvRf5','BA','Bosnia and Herzegovina U19','01a1e8a9-88d5-7577-93e1-a013dfc057ed','Denmark U19','01a1e8a9-88da-75e6-bf8e-0aa3798a5f41','denmark','SlVx0yRD'),
    ('01a1e8a9-88fe-7743-8bc5-9349a5762e38','pbQka0rj','BW','Botswana U23','01a1e8a9-88fe-7743-8bc5-934885d93a7a','Guinea U23','01a1e8a9-8900-7222-bf81-aeeb6910741f','guinea','b5SnV16L'),
    ('01a1e8a9-88f3-7177-9893-92fe6e9388bb','6BKx518d','BN','Brunei U17','01a1e8a9-88f3-7177-9893-92fd26d29b57','Kuwait U17','01a1e8a9-88e9-74d8-8183-ea59bee02325','kuwait','QyXOtUfE'),
    ('01a1e8a9-88dd-74f2-84bf-1c54620a195a','IPWl91wN','BG','Bulgaria U19','01a1e8a9-88dd-74f2-84bf-1c5312d558cb','Moldova U19','01a1e8a9-88e1-7520-959e-cd213f2807aa','moldova','4Eh6r9et'),
    ('01a1e8a9-888a-7328-bc6c-b0b4ea374180','8IZY3UEB','CN','China U19','01a1e8a9-888a-7328-bc6c-b0b3c63f0cf8','South Korea U19','01a1e8a9-8859-73b2-b907-e98f028a0d95','south-korea','xn5Ikgom'),
    ('01a1e8a9-8860-7310-a8ea-d16cd0b3a808','tb4msrzS','CZ','Czech Republic U17','01a1e8a9-8860-7310-a8ea-d16b02d91727','Switzerland U17','01a1e8a9-8880-7568-9cd8-8e3a444c73d8','switzerland','GxnSNSK6'),
    ('01a1e8a9-88c5-70d7-97e5-836695d9a59a','tdiaepP4','CZ','Czech Republic U19','01a1e8a9-88c5-70d7-97e5-83651e87cc74','Hungary U19','01a1e8a9-88ca-77f4-b781-db29e21caaad','hungary','f3oJu7ua'),
    ('01a1e8a9-88f3-7177-9893-92fb4a105c4c','6D9LE8D0','DK','Denmark U17','01a1e8a9-88b6-71d6-8fe8-305a1ee4bbe5','Iran U17','01a1e8a9-88ee-77fc-acdd-e5f8c1eb7f25','iran','GliqNKD1'),
    ('01a1e8a9-88e4-7167-93bd-6eeb134f72b0','MqzMJLpm','DK','Denmark U21','01a1e8a9-88e3-717a-860f-0256f430a58e','Netherlands U21','01a1e8a9-88e4-7167-93bd-6eed9a9f9cb0','netherlands','IFJp32Gm'),
    ('01a1e8a9-8903-76a0-9bb0-71362a5dd373','QuI9CJ0K','CD','DR Congo U23','01a1e8a9-8903-76a0-9bb0-7135c0069185','Nigeria U23','01a1e8a9-8907-7576-84c6-3c16da858c10','nigeria','EBipkxUe'),
    ('01a1e8a9-8907-7576-84c6-3c1ac52f40e2','4OAOHo9M','GQ','Equatorial Guinea U23','01a1e8a9-8907-7576-84c6-3c198148b46c','Niger U23','01a1e8a9-88ff-75d4-bb29-7923b1f9cd15','niger','lvO1rpfl'),
    ('01a1e8a9-88db-7714-8eea-3aed21b7e3e2','Qw8k7Ipj','EE','Estonia U19','01a1e8a9-88da-75e6-bf8e-0aa6c9e6723e','Slovakia U19','01a1e8a9-88dd-74f2-84bf-1c56304a9de6','slovakia','CYd0v5PH'),
    ('01a1e8a9-8900-7222-bf81-aee9515583a6','dlZ0smvl','ET','Ethiopia U23','01a1e8a9-8900-7222-bf81-aee8432faca5','Morocco U23','01a1e8a9-88fd-75ef-ad6e-61d834579abf','morocco','v3WQ1ebe'),
    ('01a1e8a9-88e3-717a-860f-0254c8ddcb70','bVxE8OhQ','FI','Finland U21','01a1e8a9-88e3-717a-860f-0253fc3b4451','Ireland U21','01a1e8a9-88e2-73f7-ac8f-5c08876c8014','ireland','ziUu4r1s'),
    ('01a1e8a9-88cc-7419-ba05-a82755535d44','bX1fdQ9b','FR','France U19','01a1e8a9-88cb-73d4-a7f0-ead90e2f6eb7','Greece U19','01a1e8a9-88cd-76dc-809a-7b7d233520ec','greece','YL4McSPu'),
    ('01a1e8a9-88e8-7493-bafc-1fcdcfcc2c8d','tvZfTvYb','GU','Guam U17','01a1e8a9-88e8-7493-bafc-1fcc2e0c2c43','Malaysia U17','01a1e8a9-88e8-7493-bafc-1fcf8885865a','malaysia','2DTCnZUk'),
    ('01a1e8a9-8900-7222-bf81-aeec76fd9a07','b5SnV16L','GN','Guinea U23','01a1e8a9-8900-7222-bf81-aeeb6910741f','Botswana U23','01a1e8a9-88fe-7743-8bc5-934885d93a7a','botswana','pbQka0rj'),
    ('01a1e8a9-88ec-77be-87c2-84260df3e8e4','buJd1Au7','IN','India U17','01a1e8a9-88ec-77be-87c2-84259693c4ee','Palestine U17','01a1e8a9-88f5-7581-a120-44dc93ff4aed','palestine','YFMvvvwA'),
    ('01a1e8a9-88c7-76df-bc98-67e694503e59','p0OyTrgi','IE','Ireland U19','01a1e8a9-88c7-76df-bc98-67e512f55646','Norway U19','01a1e8a9-88c9-75ba-84d0-081803c92344','norway','hvJFgOgH'),
    ('01a1e8a9-88d0-736e-90d9-3af152b96257','OMrrV4b0','KZ','Kazakhstan U19','01a1e8a9-88cf-7549-8ca5-3e54f67ef631','Kosovo U19','01a1e8a9-88c9-75ba-84d0-081b0b2ee56d','kosovo','hpG4lMWp'),
    ('01a1e8a9-88c9-75ba-84d0-081cad72f017','hpG4lMWp','XK','Kosovo U19','01a1e8a9-88c9-75ba-84d0-081b0b2ee56d','Kazakhstan U19','01a1e8a9-88cf-7549-8ca5-3e54f67ef631','kazakhstan','OMrrV4b0'),
    ('01a1e8a9-88e9-74d8-8183-ea5a897fb9ef','pCunV03n','KW','Kuwait U17','01a1e8a9-88e9-74d8-8183-ea59bee02325','Brunei U17','01a1e8a9-88f3-7177-9893-92fd26d29b57','brunei','6BKx518d'),
    ('01a1e8a9-8877-72de-80e8-25df8424395c','ULvtOuns','KW','Kuwait U23','01a1e8a9-8877-72de-80e8-25debce863b2','Saudi Arabia U23','01a1e8a9-8873-763d-9400-3eda939eacdb','saudi-arabia','YPYOUEU6'),
    ('01a1e8a9-88f2-76b4-8f5b-7176b506fdb0','6PFfwY17','KG','Kyrgyzstan U17','01a1e8a9-88f2-76b4-8f5b-7175c50c38d0','Yemen U17','01a1e8a9-88e6-70c0-9fb7-c5263f411033','yemen','zcpyiG9t'),
    ('01a1e8a9-88b0-7552-8ecb-7891875c0870','rBpFBQ3n','MT','Malta U17','01a1e8a9-88b0-7552-8ecb-78903aaab931','Netherlands U17','01a1e8a9-88bf-708f-8f0d-efbe546b3fd0','netherlands','C6rgh33O'),
    ('01a1e8a9-88d7-70f7-8aa1-afea27f67b2c','hhKXAN8A','MT','Malta U19','01a1e8a9-88d7-70f7-8aa1-afe9dc8431e8','North Macedonia U19','01a1e8a9-88d4-772c-910e-eeaf85480747','north-macedonia','z1spAsOG'),
    ('01a1e8a9-88e1-7520-959e-cd221d6ebc2d','4Eh6r9et','MD','Moldova U19','01a1e8a9-88e1-7520-959e-cd213f2807aa','Bulgaria U19','01a1e8a9-88dd-74f2-84bf-1c5312d558cb','bulgaria','IPWl91wN'),
    ('01a1e8a9-88fd-75ef-ad6e-61d91ac591bc','v3WQ1ebe','MA','Morocco U23','01a1e8a9-88fd-75ef-ad6e-61d834579abf','Ethiopia U23','01a1e8a9-8900-7222-bf81-aee8432faca5','ethiopia','dlZ0smvl'),
    ('01a1e8a9-88bf-708f-8f0d-efbf2a582ba7','C6rgh33O','NL','Netherlands U17','01a1e8a9-88bf-708f-8f0d-efbe546b3fd0','Malta U17','01a1e8a9-88b0-7552-8ecb-78903aaab931','malta','rBpFBQ3n'),
    ('01a1e8a9-885f-763e-82ce-5a5cfa0f0fff','tj6mRuo6','NL','Netherlands U18','01a1e8a9-885f-763e-82ce-5a5b6950829a','Sweden U18','01a1e8a9-8874-7179-b962-dcb9070bbf5d','sweden','WxOkfWy6'),
    ('01a1e8a9-88e4-7167-93bd-6eeef76539c0','IFJp32Gm','NL','Netherlands U21','01a1e8a9-88e4-7167-93bd-6eed9a9f9cb0','Denmark U21','01a1e8a9-88e3-717a-860f-0256f430a58e','denmark','MqzMJLpm'),
    ('01a1e8a9-88ff-75d4-bb29-79248c71c1e3','lvO1rpfl','NE','Niger U23','01a1e8a9-88ff-75d4-bb29-7923b1f9cd15','Equatorial Guinea U23','01a1e8a9-8907-7576-84c6-3c198148b46c','equatorial-guinea','4OAOHo9M'),
    ('01a1e8a9-88d4-772c-910e-eeb0473f89da','z1spAsOG','MK','North Macedonia U19','01a1e8a9-88d4-772c-910e-eeaf85480747','Malta U19','01a1e8a9-88d7-70f7-8aa1-afe9dc8431e8','malta','hhKXAN8A'),
    ('01a1e8a9-88c9-75ba-84d0-0819a7501900','hvJFgOgH','NO','Norway U19','01a1e8a9-88c9-75ba-84d0-081803c92344','Ireland U19','01a1e8a9-88c7-76df-bc98-67e512f55646','ireland','p0OyTrgi'),
    ('01a1e8a9-8875-723f-a28d-bc00e993bbbf','WKQ6YIqa','NO','Norway U21','01a1e8a9-8875-723f-a28d-bbff517454c3','Portugal U21','01a1e8a9-8883-775b-8f35-de25ae70d03a','portugal','G6ZPIu0g'),
    ('01a1e8a9-88f5-7581-a120-44dda9a09a9d','2DTCnZUk','PS','Palestine U17','01a1e8a9-88f5-7581-a120-44dc93ff4aed','India U17','01a1e8a9-88ec-77be-87c2-84259693c4ee','india','tvZfTvYb'),
    ('01a1e8a9-88ad-7306-8d0f-be2b98921174','Io8dfmf7','PL','Poland U20','01a1e8a9-88ad-7306-8d0f-be2ad66af316','Romania U20','01a1e8a9-88ac-713a-9f90-486f6fe37cd6','romania','tbWeQksH'),
    ('01a1e8a9-88b8-758e-ab92-c6d3afec2c7b','U9kKo6Ld','PT','Portugal U17','01a1e8a9-88b8-758e-ab92-c6d2b2c62195','Serbia U17','01a1e8a9-88b4-7088-91af-b00d0f2dd362','serbia','lvM7LW5K'),
    ('01a1e8a9-88c4-70a1-bfd5-d90d0303c73c','zgNmUuh3','PT','Portugal U19','01a1e8a9-88c4-70a1-bfd5-d90cca458aef','Sweden U19','01a1e8a9-88d1-755a-8601-a3165aa9942b','sweden','IDMqRMN3'),
    ('01a1e8a9-8883-775b-8f35-de26c726558e','G6ZPIu0g','PT','Portugal U21','01a1e8a9-8883-775b-8f35-de25ae70d03a','Norway U21','01a1e8a9-8875-723f-a28d-bbff517454c3','norway','WKQ6YIqa'),
    ('01a1e8a9-88ad-7306-8d0f-be281f107eed','tbWeQksH','RO','Romania U20','01a1e8a9-88ac-713a-9f90-486f6fe37cd6','Poland U20','01a1e8a9-88ad-7306-8d0f-be2ad66af316','poland','Io8dfmf7'),
    ('01a1e8a9-88b4-7088-91af-b0118f1f191c','dhiCxQJI','SM','San Marino U17','01a1e8a9-88b4-7088-91af-b010d1eb6cbc','Hungary U17','01a1e8a9-88af-77d2-ae0b-f141a5b0daae','hungary','rRCxjf2j'),
    ('01a1e8a9-88de-76c1-81fe-73a1f13a8523','CC3Qdnun','SM','San Marino U19','01a1e8a9-88de-76c1-81fe-73a023783624','Georgia U19','01a1e8a9-88d8-71af-8970-19a06c82793c','georgia','dlw5OK7M'),
    ('01a1e8a9-8906-76d4-8a2b-055211224e1f','EJ17qshG','SN','Senegal U23','01a1e8a9-8906-76d4-8a2b-05513e269814','South Sudan U23','01a1e8a9-88fc-7058-bc5f-6bac623bfab8','south-sudan','vcdDt7gf'),
    ('01a1e8a9-88b4-7088-91af-b00ec018c646','f3e09r3B','RS','Serbia U17','01a1e8a9-88b4-7088-91af-b00d0f2dd362','Portugal U17','01a1e8a9-88b8-758e-ab92-c6d2b2c62195','portugal','U9kKo6Ld'),
    ('01a1e8a9-88dd-74f2-84bf-1c577a2d199a','CYd0v5PH','SK','Slovakia U19','01a1e8a9-88dd-74f2-84bf-1c56304a9de6','Estonia U19','01a1e8a9-88da-75e6-bf8e-0aa6c9e6723e','estonia','Qw8k7Ipj'),
    ('01a1e8a9-885a-74d7-b6df-f4ac28738f23','xn5Ikgom','KR','South Korea U19','01a1e8a9-8859-73b2-b907-e98f028a0d95','China U19','01a1e8a9-888a-7328-bc6c-b0b3c63f0cf8','china','8IZY3UEB'),
    ('01a1e8a9-88fc-7058-bc5f-6bad5a093096','vcdDt7gf','SS','South Sudan U23','01a1e8a9-88fc-7058-bc5f-6bac623bfab8','Senegal U23','01a1e8a9-8906-76d4-8a2b-05513e269814','senegal','EJ17qshG'),
    ('01a1e8a9-8874-7179-b962-dcba51865f61','WxOkfWy6','SE','Sweden U18','01a1e8a9-8874-7179-b962-dcb9070bbf5d','Netherlands U18','01a1e8a9-885f-763e-82ce-5a5b6950829a','netherlands','tj6mRuo6'),
    ('01a1e8a9-88d2-70a8-9b0d-96685ea7bcbd','IDMqRMN3','SE','Sweden U19','01a1e8a9-88d1-755a-8601-a3165aa9942b','Portugal U19','01a1e8a9-88c4-70a1-bfd5-d90cca458aef','portugal','zgNmUuh3'),
    ('01a1e8a9-88f0-769d-bd4a-adc9c09ed68c','KGDPDSS6','SY','Syria U17','01a1e8a9-88f0-769d-bd4a-adc88450266d','United Arab Emirates U17','01a1e8a9-88ea-7554-a02f-2416e8579973','united-arab-emirates','MoUvh4LL'),
    ('01a1e8a9-8861-7125-a1f8-9918838bea10','rsjjwfvJ','TR','Turkey U18','01a1e8a9-8860-7310-a8ea-d16eec0ba54c','Germany U18','01a1e8a9-8879-7329-b823-79f3d854fc84','germany','S41ewKjm'),
    ('01a1e8a9-88ea-7554-a02f-241729264be2','fBHy2Vg6','AE','United Arab Emirates U17','01a1e8a9-88ea-7554-a02f-2416e8579973','Syria U17','01a1e8a9-88f0-769d-bd4a-adc88450266d','syria','6LtrWtlt'),
    ('01a1e8a9-8857-75a7-a25a-c1ce44fe9cc7','z7rsRnw9','US','United States U20','01a1e8a9-8856-7441-94a1-cf3977947618','Paraguay U20','01a1e8a9-886f-744d-85a2-9f2512e22017','paraguay','bJ4urFwb'),
    ('01a1e8a9-88e7-766e-b6c0-72d9cdd9ee07','zcpyiG9t','YE','Yemen U17','01a1e8a9-88e6-70c0-9fb7-c5263f411033','Kyrgyzstan U17','01a1e8a9-88f2-76b4-8f5b-7175c50c38d0','kyrgyzstan','MLPb1fyc');

-- 1. Őr: a lista és a valóság egyezése.
SELECT count(*)                                                        AS fix_rows,
       count(*) FILTER (WHERE r.id IS NULL)                            AS missing_ref,
       count(*) FILTER (WHERE r.status <> 'active')                    AS not_active,
       count(*) FILTER (WHERE r.entity_id <> f.old_entity_id)          AS moved_since,
       count(*) FILTER (WHERE e.id IS NULL)                            AS missing_new_entity,
       count(*) FILTER (WHERE e.merged_into_id IS NOT NULL)            AS new_is_merged,
       count(*) FILTER (WHERE t.age_group <> 'youth')                  AS new_not_youth,
       count(*) FILTER (WHERE e.id = f.old_entity_id)                  AS already_same
  FROM fix f
  LEFT JOIN identity.source_entity_ref r ON r.id = f.ref_id
  LEFT JOIN core.entity e ON e.id = f.new_entity_id
  LEFT JOIN core.team t ON t.id = e.id;

-- 2. Soronkénti kép.
SELECT f.old_cc AS cc, f.old_name AS mostani, f.new_name AS uj,
       f.source_slug AS forras_neve,
       'https://www.soccerway.com/match/x-' || f.source_entity_id
         || '/y-' || f.other_code AS bizonyitek
  FROM fix f
 ORDER BY 1, 2;

-- 3. Élesítés.
\if :apply
WITH moved AS (
    UPDATE identity.source_entity_ref r
       SET entity_id = f.new_entity_id
      FROM fix f
     WHERE r.id = f.ref_id
       AND r.status = 'active'
       AND r.entity_id = f.old_entity_id
    RETURNING r.id, r.source_id, r.source_entity_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_ref_relink', 'source_entity_ref', m.id,
       jsonb_build_object(
         'batch', 'f1-relink-fix-2026-12-11',
         'reason', 'A 2026-12-11-i F1 futás a review-név országára relinkelt; keresztezett refnél ez az ellenfél csapata. A forrás csapatoldalának neve adja a helyes célt.',
         'rule', 'source_page_slug',
         'evidence_url', 'https://www.soccerway.com/match/x-' || f.source_entity_id
                          || '/y-' || f.other_code,
         'source_name', f.source_slug,
         'old_entity_id', f.old_entity_id,
         'new_entity_id', f.new_entity_id,
         'old_name', f.old_name,
         'new_name', f.new_name,
         'source_id', m.source_id,
         'source_entity_id', m.source_entity_id),
       now()
  FROM moved m
  JOIN fix f ON f.ref_id = m.id;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

-- 4. Utóellenőrzés.
SELECT count(*) FILTER (WHERE r.entity_id = f.new_entity_id) AS ok,
       count(*) FILTER (WHERE r.entity_id <> f.new_entity_id) AS not_ok
  FROM fix f JOIN identity.source_entity_ref r ON r.id = f.ref_id;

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
--        AND a.detail->>'batch' = 'f1-relink-fix-2026-12-11'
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
--        jsonb_build_object('batch', 'f1-relink-fix-2026-12-11',
--                           'reason', 'rollback: vissza a keresztezett célra'),
--        now()
--   FROM restored x;
-- COMMIT;
