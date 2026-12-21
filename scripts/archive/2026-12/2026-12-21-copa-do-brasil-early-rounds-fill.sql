-- 2026-12-21 — Copa do Brasil 2026: a v1-importbol hianyzo 50 korai fordulomeccs
-- potlasa (Wikipédia 2026 Copa do Brasil + CBF meccsriportok).
-- Policy: copa-do-brasil-early-rounds-fill-2026-12-21
--
-- HATTER
--   A verseny 2026-os szezona a mai szezon-osszevonas utan 107 meccset
--   tartalmaz, mig a Wikipédia 155-et. A hiany 50 meccs az 1-4. fordulobol
--   (2026-02-17..03-19); a fordulok eredmenyeit es kezdesi idejet a Wikipédia
--   footballbox-bejegyzesei (CBF report URL-lel) adjak. A kickoff BRT (UTC-3)
--   helyi ido UTC-re konvertalva, kickoff_precision='exact'.
--   Ket kis klub (Ji-Parana, Vasco da Gama-AC) nem szerepelt a DB-ben: uj
--   BR/male/senior entitast kapnak a Wikipédia teljes klubneve alapjan.
--
-- HATOKOR
--   * 2 uj core.entity + core.team + identity.alias;
--   * 50 core.match + 50 core.match_result + 50 fact.match_link;
--   * 52 ops.audit_event (team_entity_create 2, identity_alias_add 2,
--     match_create_fill 50).
--
-- FUTTATAS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fajl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fajl> (ir)
-- VISSZAALLITAS
--   scripts/archive/2026-12/rollback-2026-12-21-copa-do-brasil-early-rounds-fill.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE new_team (
  entity_id uuid, team_id uuid, alias_id uuid, canonical_name text, alias text
) ON COMMIT DROP;
INSERT INTO new_team VALUES
 ('4be3bddf-ae8e-4a3f-b6c6-8c69ad8fe6cf','e7634735-196e-4d65-b1a7-294c305d5d5b','6c78a0c8-2c0c-4eb0-9c26-f335373bb62b','Ji-Paraná','Ji-Paraná'),
 ('47a70be4-a99f-4cf0-9b41-acd0d9c5810b','0247b6c7-f560-4da7-a716-68220108e92a','c510cb2d-290f-4ae4-ba2c-e3f45d789fec','Vasco da Gama-AC','Vasco da Gama-AC');

CREATE TEMP TABLE fill_match (
  match_id uuid PRIMARY KEY, round_label text, home_team_id uuid, away_team_id uuid,
  kickoff_at timestamptz, home_ft integer, away_ft integer, source_url text
) ON COMMIT DROP;
INSERT INTO fill_match VALUES
 ('f9bc6ce4-cf24-434d-bbee-029f3f85fb99','1','e7634735-196e-4d65-b1a7-294c305d5d5b','01a26996-f74b-7346-8d10-484553593577','2026-02-18 23:30:00+00',2,0,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/ji-parana-x-pantanal-saf/832702'),
 ('7e26d370-f4d6-4641-bebc-eb504c974cbb','1','01a26997-3f8f-70ed-831a-b3b44104d4b3','01a26997-002d-75ec-a2d5-7b74e7fd19d0','2026-02-18 23:30:00+00',1,0,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/ivinhema-futebol-clube-x-independente/832703'),
 ('75c0acbc-0646-455a-8564-65effcf75116','1','01a26997-4c4e-70b4-8018-6797cdd701e2','01a2501b-1d1c-715e-9b1d-613a2467fb98','2026-02-18 20:00:00+00',0,3,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/bare-x-madureira/832704'),
 ('e8a0a2d3-ab8e-4c92-9978-cf7e48c11b0c','1','01a21295-a7d0-71fb-aba5-c8bdbaa258ee','01a26996-f393-77e0-87e1-f528656371e1','2026-02-18 23:00:00+00',2,0,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/gama-x-monte-roraima/832705'),
 ('ce72dc2b-f714-4506-854c-e8342695e97a','1','01a2501b-56fa-7632-89f7-2b5bb40288cd','01a26996-f690-71fc-bf59-5e4cb626d417','2026-02-19 00:00:00+00',1,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/galvez-x-guapore-fc/832706'),
 ('853d3e60-dc5d-46bb-af2c-36557a0bc4d4','1','0247b6c7-f560-4da7-a716-68220108e92a','01a2501b-15fb-70cc-820d-cf6f0c2f4359','2026-02-20 00:00:00+00',1,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/vasco-da-gama-x-velo-clube/832707'),
 ('e0a52717-5a32-4a83-81e6-a35bc62aaf12','1','01a26997-500d-7768-b927-39210884e7f1','01a2121e-cd55-7040-9b4d-88415a38e811','2026-02-18 22:30:00+00',0,3,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/araguaina-futebol-e-regatas-x-primavera-saf/832708'),
 ('ebc0bff7-4464-4367-9006-c3b75342e1cb','1','01a2501b-22b8-7635-baca-a4819b6aa3e6','01a26997-3d51-7740-99f7-c6fdd0258d3c','2026-02-17 23:00:00+00',1,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/sampaio-correa-x-desportiva-ferroviaria/832709'),
 ('f3beafed-c5b3-4e08-a2b7-6a6ad2b47d89','1','01a26997-493c-7717-b491-886d6589087a','ba1de6d8-8f8e-479a-8b71-7446a35224ef','2026-02-18 23:00:00+00',1,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/america-de-propria-x-tirol/832711'),
 ('b55f5e51-db42-4a2f-a678-f19411c938e4','1','01a26996-f44f-755c-9130-ae946405a516','01a26997-2b64-75e2-8fa0-510080229239','2026-02-18 23:00:00+00',2,0,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/santa-catarina-clube-x-iape/832712'),
 ('2e8d1994-835e-47a2-b2bf-ee6a56f76e10','1','01a26996-f50e-77c9-b14f-3c81c19dcfd9','01a26996-f154-772c-ab05-e65f7ec9fb2e','2026-02-18 19:00:00+00',2,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/porto-sport-club-x-serra-branca-esporte-clube/832713'),
 ('3d3ceb4a-5af9-4562-b6ad-3f29e7138e2d','1','01a26996-f5cd-7576-9dae-636645e5c89d','01a26996-f097-726d-83d1-9916e898eebc','2026-02-18 19:30:00+00',1,0,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/maguary-x-laguna/832714'),
 ('7d6b8f4d-28ec-415e-a3a9-04c0f8941184','1','01a26996-efdb-745a-a514-8716ea5cfeb0','01a26997-0e4c-779b-94fb-7611cb6b067c','2026-02-19 23:00:00+00',2,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/primavera-atletico-clube-x-bragantino/832715'),
 ('d3ac6ae0-0a8a-4514-b102-086fd7963f2b','2','01a26997-3f8f-70ed-831a-b3b44104d4b3','01a212a2-df94-7238-84c6-5d84a0f38e46','2026-03-04 23:30:00+00',2,4,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/ivinhema-futebol-clube-x-volta-redonda/832879'),
 ('09a572ab-379c-49cd-ab8f-e005c1f06f9f','2','01a2501a-f9b8-7218-93de-1f49c0d40bcb','01a26997-00eb-75d6-a36d-4d68bbcf7e7c','2026-02-25 00:30:00+00',3,0,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/america-fc-saf-x-sampaio/832880'),
 ('812e9f52-7906-44de-9a6e-78d4fa393d5c','2','01a212a2-e0ee-7347-b801-b104a1598c16','01a26997-5f0e-7168-bc3c-b430485c9b82','2026-02-25 22:30:00+00',3,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/anapolis-x-leao-do-vale-cianorte/832881'),
 ('cc39cc58-f491-46a5-adcb-791f44b297c9','2','01a26997-3d51-7740-99f7-c6fdd0258d3c','01a1ea25-afa1-76fe-afb8-bd430715d2dc','2026-03-05 22:00:00+00',0,0,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/desportiva-ferroviaria-x-sport-recife/832882'),
 ('1fa282d5-7418-40cd-a0cf-0b7a27583597','2','01a212a2-de2f-7428-9c82-a2c92be4ec72','e7634735-196e-4d65-b1a7-294c305d5d5b','2026-02-25 23:00:00+00',2,0,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/ypiranga-x-ji-parana/832883'),
 ('66f49c66-2caa-4636-8f4d-1d95ea0b41a1','2','01a2501b-57ac-70a6-8644-66f0dd1286e3','01a208f6-032c-77cb-b5dc-e9d2f278f031','2026-03-04 23:00:00+00',1,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/rio-branco-a-c-saf-x-athletic-club/832884'),
 ('42f5d7de-cefb-4997-9932-4864e42f06ef','2','01a26996-fd31-765c-a577-f74c68617e89','01a212a2-db43-74d8-9447-0d4368f5f9d8','2026-03-05 00:00:00+00',3,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/manauara-x-itabaiana/832885'),
 ('6c194ca6-b0fb-44f3-9842-d2fe17ee1c97','2','01a1ea25-af98-7596-9116-881030f4c0da','01a26996-f5cd-7576-9dae-636645e5c89d','2026-02-25 00:30:00+00',4,3,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/fortaleza-x-maguary/832886'),
 ('1bbd7135-b613-4bcf-a162-1a277dd9a167','2','01a26997-0871-729b-9f68-ef63a7f3fd1b','01a212a2-e250-72db-b9fb-6e04159cfa6e','2026-02-25 18:30:00+00',1,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/castanhal-x-guarani/832887'),
 ('b0e1e4d2-2f7c-4a2a-9549-4cc22d68d4b7','2','01a26997-5607-7640-a0a4-3eb7326858f3','01a2501b-461f-7154-bf13-291360f77c02','2026-02-25 22:45:00+00',1,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/ceilandia-saf-x-jacuipense/832889'),
 ('1f1666fb-41d9-4bfc-8bbb-95b767e57f6f','2','01a26996-f44f-755c-9130-ae946405a516','01a1ea25-af97-71e0-b96d-73e79b37fd21','2026-03-04 23:00:00+00',1,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/santa-catarina-clube-x-cuiaba-saf/832890'),
 ('04842e04-bad6-4801-908b-1949cafa72f1','2','01a26997-3e14-747e-83ac-44052a27448a','01a20dd0-103e-7220-9334-790e8157a8c2','2026-02-26 00:00:00+00',1,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/mixto-x-botafogo-pb-saf/832892'),
 ('e72638ab-b128-4855-a67b-9ecfaa67fd15','2','01a21243-9884-7500-bac7-0c902e00e90d','01a26997-554c-717d-b882-bc14fda43870','2026-02-25 23:00:00+00',1,2,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/asa-x-operario/832897'),
 ('d6a6e113-3fff-421f-aa3d-78901558c337','2','01a2501b-038b-75e6-a678-c876120b3870','01a26997-20fa-737d-9d59-04855dc8a38e','2026-02-25 22:00:00+00',1,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/tombense-x-oratorio/832899'),
 ('53386549-f2a9-4fc6-bd7c-3af5de26de2b','2','01a212a2-d9d7-7094-8dee-81aa9ab4b5bf','01a2501b-2ce3-7657-a0cd-4e1de1719f26','2026-02-25 23:00:00+00',0,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/caxias-x-guarany-fc/832900'),
 ('9a5b9941-767a-499a-ae56-fd73e495e3d4','2','01a26997-0b5d-7182-a3a3-3fa8afca05c1','01a26997-092c-74a0-8ca7-a480a8738d69','2026-02-27 00:00:00+00',1,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/operario-x-gazin-porto-velho/832901'),
 ('d2b515dc-21b5-4587-b73e-4fa7bb66163d','2','01a208f6-afa6-7616-94e5-fceeccd4edbd','01a26996-efdb-745a-a514-8716ea5cfeb0','2026-02-25 19:00:00+00',1,0,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/atletico-goianiense-saf-x-primavera-atletico-clube/832902'),
 ('f4934aac-6c74-4c0a-bb56-f8852c0976d7','2','01a26997-49f9-71ba-96ad-13060a9b5631','01a2501b-453a-72b7-8913-74da4ebeb39b','2026-03-05 19:00:00+00',0,0,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/trem-x-fluminense/832905'),
 ('3cafa095-2b96-4c14-92ff-354098267329','2','01a26997-4106-7210-8fd5-13b6b783d4a4','01a2501b-598d-73e6-8f2e-a13c2fd02f25','2026-02-25 23:00:00+00',2,0,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/aguia-de-maraba-x-independencia/832908'),
 ('1de2cbfa-f609-407a-a9c7-b89cef3894b3','2','01a26997-41c2-7181-8904-b816cb097fe6','01a26997-1743-76ec-b2e5-94c3b437cfb2','2026-03-04 22:00:00+00',4,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/tuna-luso-x-tocantinopolis/832909'),
 ('1e79968f-b3d6-4a11-ada9-710a290ea8ce','2','01a1ea25-af97-71e0-b96d-73e4e599a5d6','01a26996-f690-71fc-bf59-5e4cb626d417','2026-03-06 00:30:00+00',5,0,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/juventude-x-guapore-fc/832910'),
 ('3786cb8a-460c-4f7b-ad73-6c2aa8c68fa8','2','01a208e9-8797-7595-8e5c-7591b6cebf74','01a26996-ef1d-7776-9c14-2222773f24d0','2026-02-25 22:00:00+00',1,0,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/londrina-esporte-clube-saf-x-penedense/832911'),
 ('5aca0497-8261-407a-a4b1-e33ab62d66f2','2','01a26996-fded-7152-8b40-0a45342010e3','01a2501b-0d1d-76ae-9e71-7148e87d8c76','2026-03-04 22:30:00+00',1,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/capital-futebol-clube-x-manaus/832912'),
 ('71363e22-c41b-4539-bdb7-ac4b44e12854','2','01a2501b-4393-7790-8c4f-53c943e244ea','01a26996-fa43-7018-8116-a6229480e605','2026-02-25 18:30:00+00',1,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/juazeirense-x-capital/832913'),
 ('e82e9288-9b0f-4b00-add9-2bfab2357dda','2','01a1ea25-afaf-7619-8b69-a846e799a44d','01a26997-03e8-75a5-a554-4c30ed11d8f8','2026-03-04 00:30:00+00',1,0,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/figueirense-x-azuriz/832916'),
 ('2b78e3b6-701e-40f5-b4db-5bfd70e3e00b','2','01a1fb4c-a363-733e-bad1-59f8f93a0d40','01a26996-f50e-77c9-b14f-3c81c19dcfd9','2026-03-03 23:00:00+00',6,0,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/crb-x-porto-sport-club/832918'),
 ('988d35f0-5b4b-4306-82fd-0247f23dda41','2','01a1fb4c-a3ab-7363-b0cc-762f1ad3112e','01a26996-f2d5-727d-801d-839512b49530','2026-03-04 22:30:00+00',3,0,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/avai-x-porto-vitoria-f-c/832919'),
 ('5ad68836-c2f4-4a62-b387-cd9a0cfe756c','3','01a26996-fd31-765c-a577-f74c68617e89','01a1ea25-af98-7596-9116-881030f4c0da','2026-03-11 22:30:00+00',0,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/manauara-x-fortaleza/833313'),
 ('a348fc44-b08f-42e1-8aa7-ce24ca436784','3','01a26997-0871-729b-9f68-ef63a7f3fd1b','01a2501b-1993-723f-a57a-2f93763a5922','2026-03-11 23:00:00+00',0,4,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/castanhal-x-nova-iguacu-saf/833314'),
 ('5b335180-9b8d-49ca-af58-1d6a9530af5e','3','01a26996-f44f-755c-9130-ae946405a516','01a2501b-461f-7154-bf13-291360f77c02','2026-03-11 23:00:00+00',0,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/santa-catarina-clube-x-jacuipense/833315'),
 ('57852340-038e-4900-801b-83bf54c8aef6','3','01a26997-3e14-747e-83ac-44052a27448a','01a1fb4c-a387-743e-ae50-3e851671f188','2026-03-12 23:30:00+00',0,3,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/mixto-x-gremio-novorizontino-saf/833316'),
 ('adbe940e-e8c4-48f8-907f-901ebc6f2f3e','3','01a1fb4c-a3d6-76a9-bd38-18b8de21c35b','01a26997-554c-717d-b882-bc14fda43870','2026-03-12 22:00:00+00',1,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/vila-nova-x-operario/833319'),
 ('b76b1535-3f99-49c9-a300-66b6e57a76f6','3','01a26997-092c-74a0-8ca7-a480a8738d69','01a208f6-afa6-7616-94e5-fceeccd4edbd','2026-03-11 23:30:00+00',0,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/gazin-porto-velho-x-atletico-goianiense-saf/833322'),
 ('848ed325-4ecc-43a3-9a92-13b5e482652f','3','01a2501b-1d1c-715e-9b1d-613a2467fb98','01a26997-4106-7210-8fd5-13b6b783d4a4','2026-03-12 21:00:00+00',0,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/madureira-x-aguia-de-maraba/833325'),
 ('30c9c929-7009-4a74-ac40-87149746345d','3','01a26997-41c2-7181-8904-b816cb097fe6','01a1ea25-af97-71e0-b96d-73e4e599a5d6','2026-03-13 00:30:00+00',1,1,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/tuna-luso-x-juventude/833326'),
 ('a7ae4148-0b3c-47a6-bf54-79cf4c7bf7d4','3','01a208e0-7fa8-730a-a538-9248398aa882','01a26996-fded-7152-8b40-0a45342010e3','2026-03-12 22:30:00+00',2,0,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/operario-x-capital/833328'),
 ('fe316ddf-5ffb-434d-aaff-417886b6e89b','4','01a1ea25-af97-71e0-b96d-73e4e599a5d6','01a26997-4106-7210-8fd5-13b6b783d4a4','2026-03-19 22:30:00+00',3,0,'https://www.cbf.com.br/futebol-brasileiro/jogos/copa-do-brasil/masculino/2026/juventude-x-aguia-de-maraba/833533');

\echo '== POTLANDO MECCSEK =='
SELECT f.round_label, f.kickoff_at at time zone 'UTC' AS kickoff_utc,
       h.name || ' - ' || a.name AS fixture, f.home_ft || '-' || f.away_ft AS result
  FROM fill_match f
  JOIN core.team h ON h.id = f.home_team_id
  JOIN core.team a ON a.id = f.away_team_id
 ORDER BY f.kickoff_at, f.round_label;

DO $$
DECLARE n integer;
BEGIN
  IF (SELECT count(*) FROM fill_match) <> 50 THEN
    RAISE EXCEPTION 'elofeltetel: 50 sor helyett %', (SELECT count(*) FROM fill_match);
  END IF;
  SELECT count(*) INTO n FROM fill_match f WHERE EXISTS (SELECT 1 FROM core.match m WHERE m.id=f.match_id);
  IF n<>0 THEN RAISE EXCEPTION 'elofeltetel: % match id mar foglalt', n; END IF;
  SELECT count(*) INTO n FROM new_team t
   WHERE EXISTS (SELECT 1 FROM core.entity e WHERE e.id=t.entity_id)
      OR EXISTS (SELECT 1 FROM core.team x WHERE x.id=t.team_id)
      OR EXISTS (SELECT 1 FROM identity.alias a WHERE a.id=t.alias_id)
      OR EXISTS (SELECT 1 FROM core.team x JOIN core.country c ON c.id=x.country_id
                  WHERE x.name=t.canonical_name AND c.code='BR');
  IF n<>0 THEN RAISE EXCEPTION 'elofeltetel: % uj entitas/csapat/alias mar letezik', n; END IF;
  SELECT count(*) INTO n FROM fill_match f
   WHERE NOT EXISTS (SELECT 1 FROM core.team t WHERE t.id=f.home_team_id)
        AND NOT EXISTS (SELECT 1 FROM new_team t WHERE t.team_id=f.home_team_id)
      OR (NOT EXISTS (SELECT 1 FROM core.team t WHERE t.id=f.away_team_id)
        AND NOT EXISTS (SELECT 1 FROM new_team t WHERE t.team_id=f.away_team_id));
  IF n<>0 THEN RAISE EXCEPTION 'elofeltetel: % sor hianyzo csapattal', n; END IF;
  SELECT count(*) INTO n FROM fill_match f
   WHERE EXISTS (SELECT 1 FROM core.match m
                  WHERE m.competition_id='01a208f6-b076-71e4-a07c-c2815a439dd4'
                    AND m.home_team_id=f.home_team_id AND m.away_team_id=f.away_team_id
                    AND abs(extract(epoch from (m.kickoff_at - f.kickoff_at))) <= 86400);
  IF n<>0 THEN RAISE EXCEPTION 'elofeltetel: % par mar szerepel a szezonban (+/-1 nap)', n; END IF;
  SELECT count(*) INTO n FROM fill_match f WHERE length(btrim(f.source_url))<20;
  IF n<>0 THEN RAISE EXCEPTION 'elofeltetel: % sor hianyzo forras-url', n; END IF;
END $$;

\if :apply
INSERT INTO core.entity (id, kind, canonical_name, country_id)
SELECT t.entity_id, 'team', t.canonical_name, (SELECT id FROM core.country WHERE code='BR') FROM new_team t;

INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch, active)
SELECT t.team_id, t.entity_id, (SELECT id FROM core.country WHERE code='BR'),
       t.canonical_name, 'male', 'senior', 'senior', true FROM new_team t;

INSERT INTO identity.alias
  (id, entity_id, alias, lang, country_code, gender, age_group, branch, status, method, reviewed_by, reviewed_at)
SELECT t.alias_id, t.entity_id, t.alias, 'pt', 'BR', 'male', 'senior', 'senior',
       'reviewed', 'manual_review', 'cli:copa-do-brasil-early-rounds-fill-2026-12-21', now()
  FROM new_team t;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_entity_create', 'team', t.team_id,
       jsonb_build_object('policy','copa-do-brasil-early-rounds-fill-2026-12-21',
         'name',t.canonical_name,'country','BR','evidence','https://en.wikipedia.org/wiki/2026_Copa_do_Brasil'),
       now() FROM new_team t;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_alias_add', 'alias', t.alias_id,
       jsonb_build_object('policy','copa-do-brasil-early-rounds-fill-2026-12-21',
         'alias',t.alias,'country_code','BR'), now() FROM new_team t;

INSERT INTO core.match (id, competition_id, season_id, round_label, home_team_id, away_team_id,
                        kickoff_at, competition_timezone, status, created_at, updated_at,
                        kickoff_precision, duplicate_placeholder)
SELECT f.match_id, '01a208f6-b076-71e4-a07c-c2815a439dd4',
       '01a2501f-627d-74bf-acd7-0405950790bd', f.round_label, f.home_team_id, f.away_team_id,
       f.kickoff_at, 'UTC', 'finished', now(), now(), 'exact', false FROM fill_match f;

INSERT INTO core.match_result (match_id, home_ft, away_ft, validity, decided_by)
SELECT f.match_id, f.home_ft, f.away_ft, 'valid', 'ft' FROM fill_match f;

INSERT INTO fact.match_link (id, match_id, kind, label, url, source_id, captured_at)
SELECT gen_random_uuid(), f.match_id, 'source', 'CBF meccsriport (Wikipédia forráshivatkozás)',
       f.source_url, (SELECT id FROM ops.source WHERE code='v1-import'), now()
  FROM fill_match f
ON CONFLICT (match_id, kind, url, source_id) DO NOTHING;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_create_fill', 'match', f.match_id,
       jsonb_build_object('policy','copa-do-brasil-early-rounds-fill-2026-12-21',
         'round',f.round_label,'kickoff_utc',f.kickoff_at,
         'result',f.home_ft || '-' || f.away_ft,'source_url',f.source_url), now()
  FROM fill_match f;
\echo 'apply kesz'
\else
\echo 'dry-run: ellenorzesek lefutottak, iras nem tortent (add -v apply=true)';
\endif
COMMIT;
