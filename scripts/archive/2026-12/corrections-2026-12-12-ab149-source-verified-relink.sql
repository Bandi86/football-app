-- 2026-12-12 — A/B 149 relink: a 2026-12-11-i F1 javítás után „máshol álló” refek
-- forrás-oldali ellenőrzése (batch: ab149-source-verified-2026-12-12).
--
-- HÁTTÉR
-- A 2026-12-11-ab-relink-149.sql 149 sorából 125 különböző ref; 21 ref többcélu
-- (kézi). A maradék 104 refből a régi script csak azt írja, amelyik még a lista
-- szerinti RÉGI entitáson áll. A 2026-12-11-i F1 javítás
-- (f1-relink-fix-2026-12-11) 58 refet már a forrás szerinti célra tett, ezért
-- ezek „máshol” állnak. Mai mérés: 47 ilyen ref (a felhasználói 46-hoz képest
-- +1; a script futáskori számát a DB-ből nem lehet visszaellenőrizni).
--
-- BIZONYÍTÉK (forrás-oldal, 2026-12-12)
-- Minden refhez a soccerway mérkőzés-URL kanonikus slugja:
--   https://www.soccerway.com/match/x-<saját kód>/y-<ellenfél kód>/
--     -> 307 -> /match/<saját név>-<saját kód>/<ellenfél>-<ellenfél kód>/
-- A slug a forrás saját neve. A korosztály-jelölő (U17…U23) az A/B sorból jön,
-- mert a slug azt nem tartalmazza. Lekérés: 1 kérés/másodperc; robots a
-- /match/-et engedi. Fetcher: scripts/archive/2026-12/audit-2026-12-12-ab149-source-check.py.
-- Eredmény: 47/47 kód feloldva, 0 hiba.
--
-- DÖNTÉS
--   ok (45): a forrás országa = a mostani cél országa → nincs relink.
--   manual (2): ugyanarra a névre két valódi országú youth entitás él
--               (duplikátum), ezért a cél nem egyértelmű: kézi döntés.
--   A relink ág csak akkor ír, ha egy ref később mégis más célon áll.
-- Az `ok` sorokra ellenőrző audit készül (identity_ref_verify) a bizonyíték
-- URL-jével; a refet a script nem írja.
--
-- IDEMPOTENCIA
--   - Relink: aktív ref, a cél létezik, nincs merge-ölve, youth, és a ref
--     entitása eltér a céltól. Második futás: 0 UPDATE, 0 audit.
--   - Verify audit: NOT EXISTS ugyanarra a batchre és refre. Második futás: 0.
--
-- FUTTATÁS
--   Dry-run (alapértelmezett):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--       -f scripts/archive/2026-12/corrections-2026-12-12-ab149-source-verified-relink.sql
--   Élesítés (jóváhagyás után):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--       -f scripts/archive/2026-12/corrections-2026-12-12-ab149-source-verified-relink.sql
--
-- VISSZAÁLLÁS
--   A relink audit old_entity_id mezőjéből; a fájl végén kommentelt blokk,
--   maga is idempotens, saját rollback-audittal. A verify audit nem ír adatot,
--   ezért nincs mit visszaállítani.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE fix (
    ref_id           uuid NOT NULL PRIMARY KEY,
    code             text NOT NULL,
    ab_name          text NOT NULL,
    cur_cc           text NOT NULL,
    cur_name         text NOT NULL,
    source_slug      text NOT NULL,
    age              text NOT NULL,
    target_entity_id uuid,
    target_name      text NOT NULL,
    target_cc        text NOT NULL,
    evidence_url     text NOT NULL,
    verdict          text NOT NULL
) ON COMMIT DROP;

INSERT INTO fix VALUES
    ('01a1e8a9-885f-763e-82ce-5a5cfa0f0fff'::uuid,'tj6mRuo6','Netherlands U18','SE','Sweden U18','sweden','U18','01a1e8a9-8874-7179-b962-dcb9070bbf5d'::uuid,'Sweden U18','SE','https://www.soccerway.com/match/x-tj6mRuo6/y-WxOkfWy6/','ok'),
    ('01a1e8a9-8860-7310-a8ea-d16cd0b3a808'::uuid,'tb4msrzS','Czech Republic U17','CH','Switzerland U17','switzerland','U17','01a1e8a9-8880-7568-9cd8-8e3a444c73d8'::uuid,'Switzerland U17','CH','https://www.soccerway.com/match/x-tb4msrzS/y-GxnSNSK6/','ok'),
    ('01a1e8a9-8861-7125-a1f8-9918838bea10'::uuid,'rsjjwfvJ','Turkey U18','DE','Germany U18','germany','U18','01a1e8a9-8879-7329-b823-79f3d854fc84'::uuid,'Germany U18','DE','https://www.soccerway.com/match/x-rsjjwfvJ/y-S41ewKjm/','ok'),
    ('01a1e8a9-8873-763d-9400-3edbfd46f759'::uuid,'YPYOUEU6','Saudi Arabia U23','KW','Kuwait U23','kuwait','U23','01a1e8a9-8877-72de-80e8-25debce863b2'::uuid,'Kuwait U23','KW','https://www.soccerway.com/match/x-YPYOUEU6/y-ULvtOuns/','ok'),
    ('01a1e8a9-8874-7179-b962-dcba51865f61'::uuid,'WxOkfWy6','Sweden U18','NL','Netherlands U18','netherlands','U18','01a1e8a9-885f-763e-82ce-5a5b6950829a'::uuid,'Netherlands U18','NL','https://www.soccerway.com/match/x-WxOkfWy6/y-tj6mRuo6/','ok'),
    ('01a1e8a9-8875-723f-a28d-bc00e993bbbf'::uuid,'WKQ6YIqa','Norway U21','PT','Portugal U21','portugal','U21','01a1e8a9-8883-775b-8f35-de25ae70d03a'::uuid,'Portugal U21','PT','https://www.soccerway.com/match/x-WKQ6YIqa/y-G6ZPIu0g/','ok'),
    ('01a1e8a9-8883-775b-8f35-de26c726558e'::uuid,'G6ZPIu0g','Portugal U21','NO','Norway U21','norway','U21','01a1e8a9-8875-723f-a28d-bbff517454c3'::uuid,'Norway U21','NO','https://www.soccerway.com/match/x-G6ZPIu0g/y-WKQ6YIqa/','ok'),
    ('01a1e8a9-88ad-7306-8d0f-be281f107eed'::uuid,'tbWeQksH','Romania U20','PL','Poland U20','poland','U20','01a1e8a9-88ad-7306-8d0f-be2ad66af316'::uuid,'Poland U20','PL','https://www.soccerway.com/match/x-tbWeQksH/y-Io8dfmf7/','ok'),
    ('01a1e8a9-88ad-7306-8d0f-be2b98921174'::uuid,'Io8dfmf7','Poland U20','RO','Romania U20','romania','U20','01a1e8a9-88ac-713a-9f90-486f6fe37cd6'::uuid,'Romania U20','RO','https://www.soccerway.com/match/x-Io8dfmf7/y-tbWeQksH/','ok'),
    ('01a1e8a9-88b4-7088-91af-b00ec018c646'::uuid,'f3e09r3B','Serbia U17','PT','Portugal U17','portugal','U17','01a1e8a9-88b8-758e-ab92-c6d2b2c62195'::uuid,'Portugal U17','PT','https://www.soccerway.com/match/x-f3e09r3B/y-U9kKo6Ld/','ok'),
    ('01a1e8a9-88b4-7088-91af-b0118f1f191c'::uuid,'dhiCxQJI','San Marino U17','HU','Hungary U17','hungary','U17','01a1e8a9-88af-77d2-ae0b-f141a5b0daae'::uuid,'Hungary U17','HU','https://www.soccerway.com/match/x-dhiCxQJI/y-rRCxjf2j/','ok'),
    ('01a1e8a9-88b8-758e-ab92-c6d3afec2c7b'::uuid,'U9kKo6Ld','Portugal U17','RS','Serbia U17','serbia','U17','01a1e8a9-88b4-7088-91af-b00d0f2dd362'::uuid,'Serbia U17','RS','https://www.soccerway.com/match/x-U9kKo6Ld/y-lvM7LW5K/','ok'),
    ('01a1e8a9-88bb-76b6-923c-c05c7ba678bb'::uuid,'Ovg4vnk6','Northern Ireland U17','DE','Germany U17','germany','U17','01a1e8a9-88bb-76b6-923c-c05b6d5298d5'::uuid,'Germany U17','DE','https://www.soccerway.com/match/x-Ovg4vnk6/y-QZZJApJh/','ok'),
    ('01a1e8a9-88be-744a-8784-c2757feabde9'::uuid,'CfYmAOm5','Montenegro U17','PL','Poland U17','poland','U17','01a1e8a9-88be-744a-8784-c274dbd24c8a'::uuid,'Poland U17','PL','https://www.soccerway.com/match/x-CfYmAOm5/y-WzsBC6lt/','ok'),
    ('01a1e8a9-88c4-70a1-bfd5-d90d0303c73c'::uuid,'zgNmUuh3','Portugal U19','SE','Sweden U19','sweden','U19','01a1e8a9-88d1-755a-8601-a3165aa9942b'::uuid,'Sweden U19','SE','https://www.soccerway.com/match/x-zgNmUuh3/y-IDMqRMN3/','ok'),
    ('01a1e8a9-88c5-70d7-97e5-836695d9a59a'::uuid,'tdiaepP4','Czech Republic U19','HU','Hungary U19','hungary','U19','01a1e8a9-88ca-77f4-b781-db29e21caaad'::uuid,'Hungary U19','HU','https://www.soccerway.com/match/x-tdiaepP4/y-f3oJu7ua/','ok'),
    ('01a1e8a9-88c6-7056-9b2f-3b5cfb32a691'::uuid,'t6WICvNS','Belgium U19','GB','Scotland U19','scotland','U19','01a1e8a9-88ca-77f4-b781-db26fdee188f'::uuid,'Scotland U19','GB','https://www.soccerway.com/match/x-t6WICvNS/y-h8fvyhlD/','ok'),
    ('01a1e8a9-88c7-76df-bc98-67e694503e59'::uuid,'p0OyTrgi','Ireland U19','NO','Norway U19','norway','U19','01a1e8a9-88c9-75ba-84d0-081803c92344'::uuid,'Norway U19','NO','https://www.soccerway.com/match/x-p0OyTrgi/y-hvJFgOgH/','ok'),
    ('01a1e8a9-88c9-75ba-84d0-0819a7501900'::uuid,'hvJFgOgH','Norway U19','IE','Ireland U19','ireland','U19','01a1e8a9-88c7-76df-bc98-67e512f55646'::uuid,'Ireland U19','IE','https://www.soccerway.com/match/x-hvJFgOgH/y-p0OyTrgi/','ok'),
    ('01a1e8a9-88c9-75ba-84d0-081cad72f017'::uuid,'hpG4lMWp','Kosovo U19','KZ','Kazakhstan U19','kazakhstan','U19','01a1e8a9-88cf-7549-8ca5-3e54f67ef631'::uuid,'Kazakhstan U19','KZ','https://www.soccerway.com/match/x-hpG4lMWp/y-OMrrV4b0/','ok'),
    ('01a1e8a9-88cc-7419-ba05-a82755535d44'::uuid,'bX1fdQ9b','France U19','GR','Greece U19','greece','U19','01a1e8a9-88cd-76dc-809a-7b7d233520ec'::uuid,'Greece U19','GR','https://www.soccerway.com/match/x-bX1fdQ9b/y-YL4McSPu/','ok'),
    ('01a1e8a9-88d0-736e-90d9-3af152b96257'::uuid,'OMrrV4b0','Kazakhstan U19','XK','Kosovo U19','kosovo','U19','01a1e8a9-88c9-75ba-84d0-081b0b2ee56d'::uuid,'Kosovo U19','XK','https://www.soccerway.com/match/x-OMrrV4b0/y-hpG4lMWp/','ok'),
    ('01a1e8a9-88d2-70a8-9b0d-96685ea7bcbd'::uuid,'IDMqRMN3','Sweden U19','PT','Portugal U19','portugal','U19','01a1e8a9-88c4-70a1-bfd5-d90cca458aef'::uuid,'Portugal U19','PT','https://www.soccerway.com/match/x-IDMqRMN3/y-zgNmUuh3/','ok'),
    ('01a1e8a9-88d3-76a9-8486-641c4135ef81'::uuid,'6XL3Bqvb','Germany U19','LT','Lithuania U19','lithuania','U19','01a1e8a9-88d2-70a8-9b0d-966d5f4cc75d'::uuid,'Lithuania U19','LT','https://www.soccerway.com/match/x-6XL3Bqvb/y-Kt3jc6fh/','manual'),
    ('01a1e8a9-88d5-7577-93e1-a01404b2c930'::uuid,'xC8VvRf5','Bosnia and Herzegovina U19','DK','Denmark U19','denmark','U19','01a1e8a9-88da-75e6-bf8e-0aa3798a5f41'::uuid,'Denmark U19','DK','https://www.soccerway.com/match/x-xC8VvRf5/y-SlVx0yRD/','ok'),
    ('01a1e8a9-88d6-73b6-8573-bfcf439c5683'::uuid,'pOK7A3g4','Poland U19','LU','Luxembourg U19','luxembourg','U19','01a1e8a9-88d6-73b6-8573-bfce6c0e7126'::uuid,'Luxembourg U19','LU','https://www.soccerway.com/match/x-pOK7A3g4/y-OjNuS28c/','ok'),
    ('01a1e8a9-88db-7714-8eea-3aed21b7e3e2'::uuid,'Qw8k7Ipj','Estonia U19','SK','Slovakia U19','slovakia','U19','01a1e8a9-88dd-74f2-84bf-1c56304a9de6'::uuid,'Slovakia U19','SK','https://www.soccerway.com/match/x-Qw8k7Ipj/y-CYd0v5PH/','ok'),
    ('01a1e8a9-88dd-74f2-84bf-1c54620a195a'::uuid,'IPWl91wN','Bulgaria U19','MD','Moldova U19','moldova','U19','01a1e8a9-88e1-7520-959e-cd213f2807aa'::uuid,'Moldova U19','MD','https://www.soccerway.com/match/x-IPWl91wN/y-4Eh6r9et/','ok'),
    ('01a1e8a9-88dd-74f2-84bf-1c577a2d199a'::uuid,'CYd0v5PH','Slovakia U19','EE','Estonia U19','estonia','U19','01a1e8a9-88da-75e6-bf8e-0aa6c9e6723e'::uuid,'Estonia U19','EE','https://www.soccerway.com/match/x-CYd0v5PH/y-Qw8k7Ipj/','ok'),
    ('01a1e8a9-88de-76c1-81fe-73a1f13a8523'::uuid,'CC3Qdnun','San Marino U19','GE','Georgia U19','georgia','U19','01a1e8a9-88d8-71af-8970-19a06c82793c'::uuid,'Georgia U19','GE','https://www.soccerway.com/match/x-CC3Qdnun/y-dlw5OK7M/','ok'),
    ('01a1e8a9-88e0-76e2-8e9a-59a71e2fd38a'::uuid,'6ed4wPvO','Azerbaijan U19','FO','Faroe Islands U19','faroe islands','U19','01a1e8a9-88d8-71af-8970-19a3881d9b22'::uuid,'Faroe Islands U19','FO','https://www.soccerway.com/match/x-6ed4wPvO/y-Wh6VxEJ0/','manual'),
    ('01a1e8a9-88e1-7520-959e-cd221d6ebc2d'::uuid,'4Eh6r9et','Moldova U19','BG','Bulgaria U19','bulgaria','U19','01a1e8a9-88dd-74f2-84bf-1c5312d558cb'::uuid,'Bulgaria U19','BG','https://www.soccerway.com/match/x-4Eh6r9et/y-IPWl91wN/','ok'),
    ('01a1e8a9-88e3-717a-860f-0254c8ddcb70'::uuid,'bVxE8OhQ','Finland U21','IE','Ireland U21','ireland','U21','01a1e8a9-88e2-73f7-ac8f-5c08876c8014'::uuid,'Ireland U21','IE','https://www.soccerway.com/match/x-bVxE8OhQ/y-ziUu4r1s/','ok'),
    ('01a1e8a9-88e4-7167-93bd-6eeb134f72b0'::uuid,'MqzMJLpm','Denmark U21','NL','Netherlands U21','netherlands','U21','01a1e8a9-88e4-7167-93bd-6eed9a9f9cb0'::uuid,'Netherlands U21','NL','https://www.soccerway.com/match/x-MqzMJLpm/y-IFJp32Gm/','ok'),
    ('01a1e8a9-88e4-7167-93bd-6eeef76539c0'::uuid,'IFJp32Gm','Netherlands U21','DK','Denmark U21','denmark','U21','01a1e8a9-88e3-717a-860f-0256f430a58e'::uuid,'Denmark U21','DK','https://www.soccerway.com/match/x-IFJp32Gm/y-MqzMJLpm/','ok'),
    ('01a1e8a9-88e8-7493-bafc-1fcdcfcc2c8d'::uuid,'tvZfTvYb','Guam U17','MY','Malaysia U17','malaysia','U17','01a1e8a9-88e8-7493-bafc-1fcf8885865a'::uuid,'Malaysia U17','MY','https://www.soccerway.com/match/x-tvZfTvYb/y-2DTCnZUk/','ok'),
    ('01a1e8a9-88e9-74d8-8183-ea5a897fb9ef'::uuid,'pCunV03n','Kuwait U17','BN','Brunei U17','brunei','U17','01a1e8a9-88f3-7177-9893-92fd26d29b57'::uuid,'Brunei U17','BN','https://www.soccerway.com/match/x-pCunV03n/y-6BKx518d/','ok'),
    ('01a1e8a9-88ec-77be-87c2-84260df3e8e4'::uuid,'buJd1Au7','India U17','PS','Palestine U17','palestine','U17','01a1e8a9-88f5-7581-a120-44dc93ff4aed'::uuid,'Palestine U17','PS','https://www.soccerway.com/match/x-buJd1Au7/y-YFMvvvwA/','ok'),
    ('01a1e8a9-88f3-7177-9893-92fe6e9388bb'::uuid,'6BKx518d','Brunei U17','KW','Kuwait U17','kuwait','U17','01a1e8a9-88e9-74d8-8183-ea59bee02325'::uuid,'Kuwait U17','KW','https://www.soccerway.com/match/x-6BKx518d/y-QyXOtUfE/','ok'),
    ('01a1e8a9-88f5-7581-a120-44dda9a09a9d'::uuid,'2DTCnZUk','Palestine U17','IN','India U17','india','U17','01a1e8a9-88ec-77be-87c2-84259693c4ee'::uuid,'India U17','IN','https://www.soccerway.com/match/x-2DTCnZUk/y-tvZfTvYb/','ok'),
    ('01a1e8a9-88fd-75ef-ad6e-61d91ac591bc'::uuid,'v3WQ1ebe','Morocco U23','ET','Ethiopia U23','ethiopia','U23','01a1e8a9-8900-7222-bf81-aee8432faca5'::uuid,'Ethiopia U23','ET','https://www.soccerway.com/match/x-v3WQ1ebe/y-dlZ0smvl/','ok'),
    ('01a1e8a9-88fe-7743-8bc5-9349a5762e38'::uuid,'pbQka0rj','Botswana U23','GN','Guinea U23','guinea','U23','01a1e8a9-8900-7222-bf81-aeeb6910741f'::uuid,'Guinea U23','GN','https://www.soccerway.com/match/x-pbQka0rj/y-b5SnV16L/','ok'),
    ('01a1e8a9-88ff-75d4-bb29-79248c71c1e3'::uuid,'lvO1rpfl','Niger U23','GQ','Equatorial Guinea U23','equatorial guinea','U23','01a1e8a9-8907-7576-84c6-3c198148b46c'::uuid,'Equatorial Guinea U23','GQ','https://www.soccerway.com/match/x-lvO1rpfl/y-4OAOHo9M/','ok'),
    ('01a1e8a9-8900-7222-bf81-aee9515583a6'::uuid,'dlZ0smvl','Ethiopia U23','MA','Morocco U23','morocco','U23','01a1e8a9-88fd-75ef-ad6e-61d834579abf'::uuid,'Morocco U23','MA','https://www.soccerway.com/match/x-dlZ0smvl/y-v3WQ1ebe/','ok'),
    ('01a1e8a9-8900-7222-bf81-aeec76fd9a07'::uuid,'b5SnV16L','Guinea U23','BW','Botswana U23','botswana','U23','01a1e8a9-88fe-7743-8bc5-934885d93a7a'::uuid,'Botswana U23','BW','https://www.soccerway.com/match/x-b5SnV16L/y-pbQka0rj/','ok'),
    ('01a1e8a9-8903-76a0-9bb0-71362a5dd373'::uuid,'QuI9CJ0K','DR Congo U23','NG','Nigeria U23','nigeria','U23','01a1e8a9-8907-7576-84c6-3c16da858c10'::uuid,'Nigeria U23','NG','https://www.soccerway.com/match/x-QuI9CJ0K/y-EBipkxUe/','ok'),
    ('01a1e8a9-8907-7576-84c6-3c1ac52f40e2'::uuid,'4OAOHo9M','Equatorial Guinea U23','NE','Niger U23','niger','U23','01a1e8a9-88ff-75d4-bb29-7923b1f9cd15'::uuid,'Niger U23','NE','https://www.soccerway.com/match/x-4OAOHo9M/y-lvO1rpfl/','ok');

-- 1. Őr: lista, valóság és bizonyíték egyezése.
SELECT count(*)                                                 AS sorok,
       count(*) FILTER (WHERE f.verdict = 'ok')                 AS ok,
       count(*) FILTER (WHERE f.verdict = 'manual')             AS manual,
       count(*) FILTER (WHERE r.id IS NULL)                     AS hianyzo_ref,
       count(*) FILTER (WHERE r.status <> 'active')             AS nem_aktiv,
       count(*) FILTER (WHERE r.entity_id = f.target_entity_id) AS mar_a_celon,
       count(*) FILTER (WHERE f.verdict = 'ok'
                          AND r.entity_id <> f.target_entity_id) AS relink_van,
       count(*) FILTER (WHERE f.verdict = 'ok'
                          AND r.entity_id = f.target_entity_id)  AS verify_van
  FROM fix f
  LEFT JOIN identity.source_entity_ref r ON r.id = f.ref_id;

-- 2. Relink (ma 0 sor; a kapu csak a valóban eltérő refet írja).
\if :apply
CREATE TEMP TABLE fix_old ON COMMIT DROP AS
SELECT f.ref_id, r.entity_id AS old_entity_id
  FROM fix f JOIN identity.source_entity_ref r ON r.id = f.ref_id;

WITH moved AS (
    UPDATE identity.source_entity_ref r
       SET entity_id = f.target_entity_id
      FROM fix f
     WHERE r.id = f.ref_id
       AND f.verdict = 'ok'
       AND r.status = 'active'
       AND r.entity_id <> f.target_entity_id
       AND EXISTS (SELECT 1 FROM core.entity e
                     JOIN core.team t ON t.entity_id = e.id
                    WHERE e.id = f.target_entity_id
                      AND e.merged_into_id IS NULL
                      AND (t.age_group = 'youth' OR t.branch = 'youth'))
    RETURNING r.id, r.source_id, r.source_entity_id, r.entity_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_ref_relink', 'source_entity_ref', m.id,
       jsonb_build_object(
         'batch', 'ab149-source-verified-2026-12-12',
         'reason', 'A/B 149: a forrás kanonikus mérkőzés-URL-je szerinti ország a helyes cél; az A/B sor a keresztezett review-név miatt elavult.',
         'rule', 'source_page_slug',
         'source_entity_id', m.source_entity_id,
         'evidence_url', f.evidence_url,
         'source_slug', f.source_slug,
         'ab_name', f.ab_name,
         'old_entity_id', o.old_entity_id,
         'new_entity_id', m.entity_id),
       now()
  FROM moved m
  JOIN fix f ON f.ref_id = m.id
  JOIN fix_old o ON o.ref_id = m.id;

-- 3. Ellenőrző audit a helyes sorokra (a ref nem változik).
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_ref_verify', 'source_entity_ref', f.ref_id,
       jsonb_build_object(
         'batch', 'ab149-source-verified-2026-12-12',
         'decision', 'confirmed',
         'reason', 'A forrás kanonikus mérkőzés-URL-je szerinti ország megegyezik a mostani céllal; nincs relink.',
         'rule', 'source_page_slug',
         'source_entity_id', f.code,
         'evidence_url', f.evidence_url,
         'source_slug', f.source_slug,
         'source_name', replace(f.source_slug, '-', ' ') || ' ' || f.age,
         'ab_name', f.ab_name,
         'entity_id', f.target_entity_id,
         'entity_name', f.target_name,
         'entity_cc', f.target_cc),
       now()
  FROM fix f
 WHERE f.verdict = 'ok'
   AND NOT EXISTS (SELECT 1 FROM ops.audit_event a
                    WHERE a.action = 'identity_ref_verify'
                      AND a.subject_id = f.ref_id
                      AND a.detail->>'batch' = 'ab149-source-verified-2026-12-12');

\else
\echo 'DRY-RUN: írás nincs (relink és audit kimarad).'
\endif

-- 4. Kézi döntésre váró sorok (duplikált youth entitás).
SELECT ref_id, code, ab_name, cur_cc, cur_name, source_slug, age
  FROM fix WHERE verdict = 'manual' ORDER BY 1;

-- 5. Utóellenőrzés.
SELECT count(*) FILTER (WHERE r.entity_id = f.target_entity_id)  AS celon,
       count(*) FILTER (WHERE r.entity_id <> f.target_entity_id) AS nem_celon,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action = 'identity_ref_verify'
           AND a.detail->>'batch' = 'ab149-source-verified-2026-12-12') AS verify_audit,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action = 'identity_ref_relink'
           AND a.detail->>'batch' = 'ab149-source-verified-2026-12-12') AS relink_audit
  FROM fix f JOIN identity.source_entity_ref r ON r.id = f.ref_id
 WHERE f.verdict = 'ok';

\if :apply
COMMIT;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
ROLLBACK;
\endif

-- Visszaállítás (kommentből futtatható, maga is idempotens):
--
-- BEGIN;
-- WITH applied AS (
--     SELECT a.subject_id AS id, (a.detail->>'old_entity_id')::uuid AS old_entity,
--            r.entity_id AS new_entity
--       FROM ops.audit_event a
--       JOIN identity.source_entity_ref r ON r.id = a.subject_id
--      WHERE a.action = 'identity_ref_relink'
--        AND a.detail->>'batch' = 'ab149-source-verified-2026-12-12'
--        AND NOT EXISTS (SELECT 1 FROM ops.audit_event x
--                         WHERE x.action = 'identity_ref_relink_rollback'
--                           AND x.subject_id = a.subject_id
--                           AND x.created_at > a.created_at)
-- ), restored AS (
--     UPDATE identity.source_entity_ref r
--        SET entity_id = b.old_entity
--       FROM applied b
--      WHERE r.id = b.id AND r.entity_id = b.new_entity
--     RETURNING r.id
-- )
-- INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
-- SELECT gen_random_uuid(), 'cli', 'identity_ref_relink_rollback', 'source_entity_ref', x.id,
--        jsonb_build_object('batch', 'ab149-source-verified-2026-12-12',
--                           'reason', 'rollback: vissza a relink előtti célra'),
--        now()
--   FROM restored x;
-- COMMIT;
