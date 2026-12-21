-- 2026-12-21 — K League 2 2026: a hivatalos K League menetrendből hiányzó
-- 79 korai (1-19. fordulós) mérkőzés pótlása.
-- Policy: kleague2-missing-matches-fill-2026-12-21
--
-- HÁTTÉR
--   A 2026 K League 2 szezon 17 csapat × 32 meccs = 272 mérkőzés; a kanonikus
--   szezonban csak 193 volt (73 v1-import korai + 120 research 20-34. forduló).
--   A hiányzó 79 mérkőzés mind az 1-19. fordulóból való, mind lejátszott
--   (gameStatus=FE). Forrás: a K League hivatalos menetrend API-ja
--   (https://www.kleague.com/schedule.do?leagueId=2, 2026.02-11),
--   a tabellaeredményeket a Wikipedia 2026 K League 2 results-mátrixa is
--   megerősíti. A kickoff a hivatalos koreai idő (KST, UTC+9) UTC-re váltva.
--
-- HATÓKÖR
--   * 79 új core.match (status='finished', kickoff_precision='exact', round_label 1-19);
--   * 79 core.match_result sor (home_ft/away_ft);
--   * 79 fact.match_link 'source' sor (K League menetrend URL);
--   * 79 ops.audit_event match_create_fill sor.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-21-kleague2-missing-matches-fill.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE fill_match (
  new_match_id uuid PRIMARY KEY, home_team_id uuid, away_team_id uuid,
  kickoff_at timestamptz, round_no int, home_ft int, away_ft int, label text
) ON COMMIT DROP;

INSERT INTO fill_match VALUES
 ('4251fd3d-ed77-4279-b02b-fc7dcd9ebb8c','01a1fdc9-29ec-7218-b43a-25b918d68fb2','01a1fdc9-2abd-701d-9563-47b616e1fe35','2026-02-28 07:30:00+00',1,2,1,'K League 2 2026 round 1: Suwon Samsung Bluewings vs Seoul E-Land FC (2026.02.28 KST)'),
 ('eac127d5-e418-4920-ba9f-4260d52a91ee','01a1fa06-868e-7234-9790-303774808351','01a1fc04-8b97-74b7-aaea-b830d80774cf','2026-03-01 05:00:00+00',1,2,2,'K League 2 2026 round 1: Yongin FC vs Cheonan City (2026.03.01 KST)'),
 ('ea857bed-2d53-4485-95b2-029b7ceae874','01a1fa06-864d-7107-bb52-20e5624165d0','01a1fa06-872f-75c9-a20a-946eb1c45d7b','2026-03-01 05:00:00+00',1,1,4,'K League 2 2026 round 1: Cheongju FC vs Suwon FC (2026.03.01 KST)'),
 ('b24554e0-9198-4eaa-82c4-6672b379cbad','01a1fc04-8c21-70b1-b526-33f8fd5e6aa0','01a1fc04-8d23-7235-8458-80d325e9fafc','2026-03-02 05:00:00+00',1,3,2,'K League 2 2026 round 1: Chungnam Asan FC vs Paju Frontier (2026.03.02 KST)'),
 ('bffd5f5f-2ecb-4b37-95ca-8760e81e2eff','01a1fdc9-2abd-701d-9563-47b616e1fe35','01a1fa06-86cf-70c7-9fcc-4b4265bf4c60','2026-03-07 05:00:00+00',2,1,0,'K League 2 2026 round 2: Seoul E-Land FC vs Gyeongnam FC (2026.03.07 KST)'),
 ('a544804c-7472-4dc0-9f13-e48c222878ee','01a1fa06-872f-75c9-a20a-946eb1c45d7b','01a1fa06-868e-7234-9790-303774808351','2026-03-07 07:30:00+00',2,3,1,'K League 2 2026 round 2: Suwon FC vs Yongin FC (2026.03.07 KST)'),
 ('d45fb122-6d5d-4772-8a6b-53f2a8d506cf','01a1fa06-870f-70d0-86c8-c59e30f79246','01a1fa06-864d-7107-bb52-20e5624165d0','2026-03-08 05:00:00+00',2,2,2,'K League 2 2026 round 2: Seongnam FC vs Cheongju FC (2026.03.08 KST)'),
 ('0e9be02a-6711-4e22-9662-4268aa7442e5','01a1fc04-8b97-74b7-aaea-b830d80774cf','01a1fa06-866e-7000-978e-91833ff97f8d','2026-03-08 07:30:00+00',2,0,1,'K League 2 2026 round 2: Cheonan City vs Gimpo FC (2026.03.08 KST)'),
 ('35bbc654-8ca8-4ec1-be50-a9b3627094e8','01a1fdc9-2abd-701d-9563-47b616e1fe35','01a1fa06-86ef-71aa-9496-ac56cc0e4ab0','2026-03-14 05:00:00+00',3,2,3,'K League 2 2026 round 3: Seoul E-Land FC vs Busan I''Park (2026.03.14 KST)'),
 ('14f5c322-5961-4d89-8238-ebea16b753e7','01a1fa06-868e-7234-9790-303774808351','01a1fa06-866e-7000-978e-91833ff97f8d','2026-03-14 07:30:00+00',3,1,3,'K League 2 2026 round 3: Yongin FC vs Gimpo FC (2026.03.14 KST)'),
 ('57b9956a-9461-4d54-b3d5-6e8b176cc30a','01a1fa06-86cf-70c7-9fcc-4b4265bf4c60','01a1fa06-864d-7107-bb52-20e5624165d0','2026-03-14 07:30:00+00',3,2,2,'K League 2 2026 round 3: Gyeongnam FC vs Cheongju FC (2026.03.14 KST)'),
 ('d6c78d85-27c3-4968-bd9c-4f03fbe0623a','01a1fc04-8c21-70b1-b526-33f8fd5e6aa0','01a1fc04-8a89-7499-95f2-e75cd30bad25','2026-03-15 05:00:00+00',3,2,3,'K League 2 2026 round 3: Chungnam Asan FC vs Daegu FC (2026.03.15 KST)'),
 ('2e8e5e54-d130-4990-94c6-5ef89e26c390','01a1fa06-870f-70d0-86c8-c59e30f79246','01a1fc04-8c21-70b1-b526-33f8fd5e6aa0','2026-03-21 05:00:00+00',4,2,1,'K League 2 2026 round 4: Seongnam FC vs Chungnam Asan FC (2026.03.21 KST)'),
 ('354623b9-077b-4064-bd2a-a270c1dcc78e','01a1fc04-8b97-74b7-aaea-b830d80774cf','01a1fdc9-2abd-701d-9563-47b616e1fe35','2026-03-21 07:30:00+00',4,0,0,'K League 2 2026 round 4: Cheonan City vs Seoul E-Land FC (2026.03.21 KST)'),
 ('b2b37650-3731-447c-a5a0-34137dae2233','01a1fa06-864d-7107-bb52-20e5624165d0','01a1fc04-8da7-7504-9219-fe21bdca2954','2026-03-21 07:30:00+00',4,1,1,'K League 2 2026 round 4: Cheongju FC vs Ansan Greeners (2026.03.21 KST)'),
 ('d886ca5e-33b4-4d7c-aa52-a71b19b832b1','01a20c90-2d13-72c6-9d2f-2a6782b747ea','01a1fa06-868e-7234-9790-303774808351','2026-03-22 05:00:00+00',4,0,0,'K League 2 2026 round 4: Hwaseong FC vs Yongin FC (2026.03.22 KST)'),
 ('b6dc959d-719c-4369-8aad-d1332b99525b','01a1fa06-86cf-70c7-9fcc-4b4265bf4c60','01a1fa06-866e-7000-978e-91833ff97f8d','2026-03-22 07:30:00+00',4,1,0,'K League 2 2026 round 4: Gyeongnam FC vs Gimpo FC (2026.03.22 KST)'),
 ('3aa49ce1-5577-46b6-a9d1-e1b195abe0ef','01a1fa06-868e-7234-9790-303774808351','01a1fdc9-29ec-7218-b43a-25b918d68fb2','2026-03-28 05:00:00+00',5,0,1,'K League 2 2026 round 5: Yongin FC vs Suwon Samsung Bluewings (2026.03.28 KST)'),
 ('ece1527e-dee4-41f7-9cc5-bc9cb363b78e','01a1fc04-8c21-70b1-b526-33f8fd5e6aa0','01a20c90-2d13-72c6-9d2f-2a6782b747ea','2026-03-28 05:00:00+00',5,1,0,'K League 2 2026 round 5: Chungnam Asan FC vs Hwaseong FC (2026.03.28 KST)'),
 ('ab651638-19cf-4f8a-aceb-ed4010dad7bc','01a1fa06-870f-70d0-86c8-c59e30f79246','01a1fa06-866e-7000-978e-91833ff97f8d','2026-03-28 07:30:00+00',5,0,0,'K League 2 2026 round 5: Seongnam FC vs Gimpo FC (2026.03.28 KST)'),
 ('1cf9b520-66c9-49be-a6c3-7b1f7bf90e45','01a1fa06-864d-7107-bb52-20e5624165d0','01a1fa06-86ef-71aa-9496-ac56cc0e4ab0','2026-03-29 05:00:00+00',5,1,2,'K League 2 2026 round 5: Cheongju FC vs Busan I''Park (2026.03.29 KST)'),
 ('9314f387-6912-4aa5-bff3-71fb5669c217','01a1fc04-8a89-7499-95f2-e75cd30bad25','01a1fdc9-2abd-701d-9563-47b616e1fe35','2026-03-29 07:30:00+00',5,1,3,'K League 2 2026 round 5: Daegu FC vs Seoul E-Land FC (2026.03.29 KST)'),
 ('d96bdc45-3b2b-4966-9a07-8261059a0081','01a1fa06-868e-7234-9790-303774808351','01a1fc04-8a11-778a-a53e-2b4806225242','2026-04-04 05:00:00+00',6,2,2,'K League 2 2026 round 6: Yongin FC vs Jeonnam Dragons (2026.04.04 KST)'),
 ('78096fc4-d3d1-424a-ad64-f6a20d10df72','01a1fdc9-2abd-701d-9563-47b616e1fe35','01a1fa06-872f-75c9-a20a-946eb1c45d7b','2026-04-04 05:00:00+00',6,3,0,'K League 2 2026 round 6: Seoul E-Land FC vs Suwon FC (2026.04.04 KST)'),
 ('0b069b76-6bcc-4162-b15e-fcef5704e7a6','01a1fc04-8a89-7499-95f2-e75cd30bad25','01a1fa06-866e-7000-978e-91833ff97f8d','2026-04-05 05:00:00+00',6,3,3,'K League 2 2026 round 6: Daegu FC vs Gimpo FC (2026.04.05 KST)'),
 ('99478dca-ea1e-453a-88b4-c667f723d949','01a1fdc9-29ec-7218-b43a-25b918d68fb2','01a1fa06-864d-7107-bb52-20e5624165d0','2026-04-05 05:00:00+00',6,0,0,'K League 2 2026 round 6: Suwon Samsung Bluewings vs Cheongju FC (2026.04.05 KST)'),
 ('120910cb-cf90-4d68-a0f0-1a2b73838ab9','01a1fc04-8da7-7504-9219-fe21bdca2954','01a1fc04-8c21-70b1-b526-33f8fd5e6aa0','2026-04-05 07:30:00+00',6,1,3,'K League 2 2026 round 6: Ansan Greeners vs Chungnam Asan FC (2026.04.05 KST)'),
 ('cfa88251-4b56-41e9-875d-ea73fe8f5adf','01a1fa06-86ef-71aa-9496-ac56cc0e4ab0','01a1fa06-868e-7234-9790-303774808351','2026-04-11 05:00:00+00',7,2,0,'K League 2 2026 round 7: Busan I''Park vs Yongin FC (2026.04.11 KST)'),
 ('4ad455b6-1f47-4910-b2cf-4cfa59b1a255','01a1fc04-8d23-7235-8458-80d325e9fafc','01a1fdc9-2abd-701d-9563-47b616e1fe35','2026-04-11 07:30:00+00',7,1,3,'K League 2 2026 round 7: Paju Frontier vs Seoul E-Land FC (2026.04.11 KST)'),
 ('8ac3f407-73e8-4745-a337-8439a4e49871','01a1fdc9-29ec-7218-b43a-25b918d68fb2','01a1fa06-866e-7000-978e-91833ff97f8d','2026-04-12 05:00:00+00',7,0,1,'K League 2 2026 round 7: Suwon Samsung Bluewings vs Gimpo FC (2026.04.12 KST)'),
 ('61f89761-f9ab-431a-aba8-8369c23c68cd','01a1fc04-8b97-74b7-aaea-b830d80774cf','01a1fa06-864d-7107-bb52-20e5624165d0','2026-04-12 05:00:00+00',7,2,2,'K League 2 2026 round 7: Cheonan City vs Cheongju FC (2026.04.12 KST)'),
 ('59c5de86-8575-4f60-8e68-daf9479b65f6','01a1fc04-8c21-70b1-b526-33f8fd5e6aa0','01a1fc04-8b0a-772f-bb0b-200925efe575','2026-04-12 07:30:00+00',7,1,1,'K League 2 2026 round 7: Chungnam Asan FC vs Gimhae FC 2008 (2026.04.12 KST)'),
 ('05eeadbe-3bcc-4912-a185-44f4f39cd607','01a1fa06-864d-7107-bb52-20e5624165d0','01a1fc04-8b0a-772f-bb0b-200925efe575','2026-04-18 07:30:00+00',8,1,1,'K League 2 2026 round 8: Cheongju FC vs Gimhae FC 2008 (2026.04.18 KST)'),
 ('1e43459c-15ce-40d4-a961-08da38b16e54','01a1fc04-8da7-7504-9219-fe21bdca2954','01a1fdc9-2abd-701d-9563-47b616e1fe35','2026-04-19 05:00:00+00',8,0,2,'K League 2 2026 round 8: Ansan Greeners vs Seoul E-Land FC (2026.04.19 KST)'),
 ('72ea025e-2857-4381-8a4d-bb94a4b7c62b','01a20c90-2d13-72c6-9d2f-2a6782b747ea','01a1fa06-866e-7000-978e-91833ff97f8d','2026-04-19 07:30:00+00',8,2,2,'K League 2 2026 round 8: Hwaseong FC vs Gimpo FC (2026.04.19 KST)'),
 ('1451e156-396a-4eec-b658-4ff34bc9b9af','01a1fc04-8c21-70b1-b526-33f8fd5e6aa0','01a1fc04-8a11-778a-a53e-2b4806225242','2026-04-19 07:30:00+00',8,2,2,'K League 2 2026 round 8: Chungnam Asan FC vs Jeonnam Dragons (2026.04.19 KST)'),
 ('8f140f14-538b-4a20-b00b-da2fcd5828f4','01a1fa06-872f-75c9-a20a-946eb1c45d7b','01a1fa06-866e-7000-978e-91833ff97f8d','2026-04-26 05:00:00+00',9,1,1,'K League 2 2026 round 9: Suwon FC vs Gimpo FC (2026.04.26 KST)'),
 ('da001747-351d-4486-924e-37880038d257','01a1fdc9-2abd-701d-9563-47b616e1fe35','01a20c90-2d13-72c6-9d2f-2a6782b747ea','2026-04-26 05:00:00+00',9,1,2,'K League 2 2026 round 9: Seoul E-Land FC vs Hwaseong FC (2026.04.26 KST)'),
 ('a35bad45-51a8-45ec-a351-d9b75f593f03','01a1fa06-864d-7107-bb52-20e5624165d0','01a1fc04-8c21-70b1-b526-33f8fd5e6aa0','2026-04-26 07:30:00+00',9,0,0,'K League 2 2026 round 9: Cheongju FC vs Chungnam Asan FC (2026.04.26 KST)'),
 ('e5ace30c-4d06-4aca-a6aa-df3492ce40bd','01a1fa06-868e-7234-9790-303774808351','01a1fc04-8b0a-772f-bb0b-200925efe575','2026-04-26 07:30:00+00',9,4,1,'K League 2 2026 round 9: Yongin FC vs Gimhae FC 2008 (2026.04.26 KST)'),
 ('01b5b8a2-5e51-4a88-868e-6c6bbc0bb10d','01a1fdc9-2abd-701d-9563-47b616e1fe35','01a1fa06-866e-7000-978e-91833ff97f8d','2026-05-03 05:00:00+00',10,2,1,'K League 2 2026 round 10: Seoul E-Land FC vs Gimpo FC (2026.05.03 KST)'),
 ('76d7d526-7889-4893-b56b-5a4d1953b93f','01a1fc04-8b97-74b7-aaea-b830d80774cf','01a1fc04-8c21-70b1-b526-33f8fd5e6aa0','2026-05-03 07:30:00+00',10,1,0,'K League 2 2026 round 10: Cheonan City vs Chungnam Asan FC (2026.05.03 KST)'),
 ('0ba26aaf-4e8c-47f1-bef7-cb2e43b8e858','01a1fc04-8d23-7235-8458-80d325e9fafc','01a1fa06-864d-7107-bb52-20e5624165d0','2026-05-03 07:30:00+00',10,0,0,'K League 2 2026 round 10: Paju Frontier vs Cheongju FC (2026.05.03 KST)'),
 ('5851bae2-b58c-4234-8dbd-152d373a8c70','01a1fa06-868e-7234-9790-303774808351','01a1fa06-870f-70d0-86c8-c59e30f79246','2026-05-03 07:30:00+00',10,1,2,'K League 2 2026 round 10: Yongin FC vs Seongnam FC (2026.05.03 KST)'),
 ('048202a7-af34-4b98-8bab-3870afc54e9b','01a1fc04-8c21-70b1-b526-33f8fd5e6aa0','01a1fdc9-2abd-701d-9563-47b616e1fe35','2026-05-09 05:00:00+00',11,3,0,'K League 2 2026 round 11: Chungnam Asan FC vs Seoul E-Land FC (2026.05.09 KST)'),
 ('c4ae9297-22ac-4f07-bc57-28dc155aac83','01a1fa06-864d-7107-bb52-20e5624165d0','01a1fa06-866e-7000-978e-91833ff97f8d','2026-05-09 07:30:00+00',11,1,1,'K League 2 2026 round 11: Cheongju FC vs Gimpo FC (2026.05.09 KST)'),
 ('2da222a9-7de4-45e0-aa7c-f51da1a6b6ba','01a1fc04-8da7-7504-9219-fe21bdca2954','01a1fa06-868e-7234-9790-303774808351','2026-05-10 07:30:00+00',11,1,2,'K League 2 2026 round 11: Ansan Greeners vs Yongin FC (2026.05.10 KST)'),
 ('67c865db-df59-4ced-a54e-bced053a78a2','01a1fdc9-2abd-701d-9563-47b616e1fe35','01a1fa06-868e-7234-9790-303774808351','2026-05-16 07:30:00+00',12,2,2,'K League 2 2026 round 12: Seoul E-Land FC vs Yongin FC (2026.05.16 KST)'),
 ('743aa72e-a7b4-4de0-984d-92e50da395d6','01a1fc04-8a11-778a-a53e-2b4806225242','01a1fa06-864d-7107-bb52-20e5624165d0','2026-05-16 07:30:00+00',12,2,2,'K League 2 2026 round 12: Jeonnam Dragons vs Cheongju FC (2026.05.16 KST)'),
 ('5a525b98-e28e-4775-b1fd-a0b9aeca4953','01a1fc04-8da7-7504-9219-fe21bdca2954','01a1fa06-866e-7000-978e-91833ff97f8d','2026-05-16 10:00:00+00',12,0,1,'K League 2 2026 round 12: Ansan Greeners vs Gimpo FC (2026.05.16 KST)'),
 ('ca741d84-11c9-4c00-bbba-7cbef78958a1','01a1fc04-8c21-70b1-b526-33f8fd5e6aa0','01a1fa06-872f-75c9-a20a-946eb1c45d7b','2026-05-17 10:00:00+00',12,1,3,'K League 2 2026 round 12: Chungnam Asan FC vs Suwon FC (2026.05.17 KST)'),
 ('2e13837f-b420-4932-919d-f9916306e770','01a1fa06-864d-7107-bb52-20e5624165d0','01a20c90-2d13-72c6-9d2f-2a6782b747ea','2026-05-23 10:00:00+00',13,2,3,'K League 2 2026 round 13: Cheongju FC vs Hwaseong FC (2026.05.23 KST)'),
 ('9bbd2cbc-e578-4005-98a1-4506ecc5829b','01a1fa06-868e-7234-9790-303774808351','01a1fc04-8c21-70b1-b526-33f8fd5e6aa0','2026-05-24 07:30:00+00',13,0,0,'K League 2 2026 round 13: Yongin FC vs Chungnam Asan FC (2026.05.24 KST)'),
 ('1d358468-86ab-4bc3-8d74-5aa5029960f2','01a1fdc9-2abd-701d-9563-47b616e1fe35','01a1fa06-870f-70d0-86c8-c59e30f79246','2026-05-24 10:00:00+00',13,3,1,'K League 2 2026 round 13: Seoul E-Land FC vs Seongnam FC (2026.05.24 KST)'),
 ('60f1aa3b-19a9-4b9e-a440-e05acd2c04d8','01a1fc04-8d23-7235-8458-80d325e9fafc','01a1fa06-866e-7000-978e-91833ff97f8d','2026-05-25 07:30:00+00',13,0,1,'K League 2 2026 round 13: Paju Frontier vs Gimpo FC (2026.05.25 KST)'),
 ('9acad1c6-e2c8-4bcf-b26e-b58e29022c0d','01a1fc04-8c21-70b1-b526-33f8fd5e6aa0','01a1fdc9-29ec-7218-b43a-25b918d68fb2','2026-05-30 07:30:00+00',14,2,1,'K League 2 2026 round 14: Chungnam Asan FC vs Suwon Samsung Bluewings (2026.05.30 KST)'),
 ('39f04416-4a45-4118-b23e-151ae779a15b','01a1fa06-868e-7234-9790-303774808351','01a1fc04-8a89-7499-95f2-e75cd30bad25','2026-05-30 07:30:00+00',14,1,1,'K League 2 2026 round 14: Yongin FC vs Daegu FC (2026.05.30 KST)'),
 ('31faf789-1581-4179-8480-f0c27433560b','01a1fc04-8b0a-772f-bb0b-200925efe575','01a1fa06-866e-7000-978e-91833ff97f8d','2026-05-30 10:00:00+00',14,1,2,'K League 2 2026 round 14: Gimhae FC 2008 vs Gimpo FC (2026.05.30 KST)'),
 ('48d30379-535f-464c-bd62-0f560f2b5a33','01a1fc04-8a11-778a-a53e-2b4806225242','01a1fdc9-2abd-701d-9563-47b616e1fe35','2026-05-31 07:30:00+00',14,0,1,'K League 2 2026 round 14: Jeonnam Dragons vs Seoul E-Land FC (2026.05.31 KST)'),
 ('abd94570-d81e-4efb-84d2-6516a36d46e3','01a1fa06-86ef-71aa-9496-ac56cc0e4ab0','01a1fc04-8c21-70b1-b526-33f8fd5e6aa0','2026-06-05 10:30:00+00',15,2,2,'K League 2 2026 round 15: Busan I''Park vs Chungnam Asan FC (2026.06.05 KST)'),
 ('4e39f49b-1f51-465b-b397-b6319ad5cf6b','01a1fa06-86cf-70c7-9fcc-4b4265bf4c60','01a1fa06-868e-7234-9790-303774808351','2026-06-06 10:30:00+00',15,2,2,'K League 2 2026 round 15: Gyeongnam FC vs Yongin FC (2026.06.06 KST)'),
 ('35596073-09a1-4b9b-bfa9-80ce9d72ce9d','01a1fdc9-2abd-701d-9563-47b616e1fe35','01a1fa06-864d-7107-bb52-20e5624165d0','2026-06-07 10:30:00+00',15,1,2,'K League 2 2026 round 15: Seoul E-Land FC vs Cheongju FC (2026.06.07 KST)'),
 ('81f94491-4ec3-4707-804d-2f20973505d6','01a1fa06-866e-7000-978e-91833ff97f8d','01a1fc04-8a11-778a-a53e-2b4806225242','2026-06-07 10:30:00+00',15,2,2,'K League 2 2026 round 15: Gimpo FC vs Jeonnam Dragons (2026.06.07 KST)'),
 ('269dc153-199e-4cc7-9e5b-354463809c4b','01a1fa06-864d-7107-bb52-20e5624165d0','01a1fc04-8a89-7499-95f2-e75cd30bad25','2026-07-04 10:30:00+00',16,1,5,'K League 2 2026 round 16: Cheongju FC vs Daegu FC (2026.07.04 KST)'),
 ('54c62875-016c-440d-ac0a-4556c5045b1d','01a1fc04-8d23-7235-8458-80d325e9fafc','01a1fa06-868e-7234-9790-303774808351','2026-07-04 10:30:00+00',16,0,1,'K League 2 2026 round 16: Paju Frontier vs Yongin FC (2026.07.04 KST)'),
 ('a8ad99f5-2d10-4956-9145-32f9648760ba','01a1fc04-8b0a-772f-bb0b-200925efe575','01a1fdc9-2abd-701d-9563-47b616e1fe35','2026-07-05 10:30:00+00',16,1,3,'K League 2 2026 round 16: Gimhae FC 2008 vs Seoul E-Land FC (2026.07.05 KST)'),
 ('6a4500d2-ab6a-4fda-beb5-a0512e917715','01a1fa06-866e-7000-978e-91833ff97f8d','01a1fc04-8c21-70b1-b526-33f8fd5e6aa0','2026-07-05 10:30:00+00',16,0,2,'K League 2 2026 round 16: Gimpo FC vs Chungnam Asan FC (2026.07.05 KST)'),
 ('f4fe83e2-4efd-4fbc-896f-aadaa39d9045','01a1fa06-868e-7234-9790-303774808351','01a1fa06-864d-7107-bb52-20e5624165d0','2026-07-11 10:30:00+00',17,1,1,'K League 2 2026 round 17: Yongin FC vs Cheongju FC (2026.07.11 KST)'),
 ('b9b76a88-4bdb-4c70-a80f-bf94ae416b4b','01a1fc04-8c21-70b1-b526-33f8fd5e6aa0','01a1fa06-86cf-70c7-9fcc-4b4265bf4c60','2026-07-12 10:30:00+00',17,1,1,'K League 2 2026 round 17: Chungnam Asan FC vs Gyeongnam FC (2026.07.12 KST)'),
 ('9ab1731c-d415-4db1-b58a-193eae87ed48','01a1fa06-86ef-71aa-9496-ac56cc0e4ab0','01a1fa06-866e-7000-978e-91833ff97f8d','2026-07-12 10:30:00+00',17,2,0,'K League 2 2026 round 17: Busan I''Park vs Gimpo FC (2026.07.12 KST)'),
 ('f22af4e7-b391-4010-a830-4a99b7a0d1aa','01a1fc04-8a11-778a-a53e-2b4806225242','01a1fc04-8c21-70b1-b526-33f8fd5e6aa0','2026-07-18 10:30:00+00',18,1,0,'K League 2 2026 round 18: Jeonnam Dragons vs Chungnam Asan FC (2026.07.18 KST)'),
 ('b08ea556-f09f-46ec-be2a-522a2e20c1d6','01a1fa06-866e-7000-978e-91833ff97f8d','01a1fc04-8a89-7499-95f2-e75cd30bad25','2026-07-18 10:30:00+00',18,1,1,'K League 2 2026 round 18: Gimpo FC vs Daegu FC (2026.07.18 KST)'),
 ('e02a2bd8-c5b7-4548-85bd-cbe06e8a7047','01a1fa06-872f-75c9-a20a-946eb1c45d7b','01a1fdc9-2abd-701d-9563-47b616e1fe35','2026-07-18 10:30:00+00',18,2,2,'K League 2 2026 round 18: Suwon FC vs Seoul E-Land FC (2026.07.18 KST)'),
 ('807e0347-1815-4ec9-8d17-bdeaadbf1f16','01a1fa06-864d-7107-bb52-20e5624165d0','01a1fc04-8b97-74b7-aaea-b830d80774cf','2026-07-19 10:30:00+00',18,1,0,'K League 2 2026 round 18: Cheongju FC vs Cheonan City (2026.07.19 KST)'),
 ('97cd83a6-971a-4fb7-a4f8-c8e49d3b65c0','01a1fa06-868e-7234-9790-303774808351','01a20c90-2d13-72c6-9d2f-2a6782b747ea','2026-07-19 10:30:00+00',18,0,3,'K League 2 2026 round 18: Yongin FC vs Hwaseong FC (2026.07.19 KST)'),
 ('093ba09e-5569-4ad1-85f9-9fafdbf53c2a','01a1fdc9-2abd-701d-9563-47b616e1fe35','01a1fc04-8b97-74b7-aaea-b830d80774cf','2026-07-24 10:30:00+00',19,4,3,'K League 2 2026 round 19: Seoul E-Land FC vs Cheonan City (2026.07.24 KST)'),
 ('102da12c-e331-43ab-a60a-bd85e553d13e','01a1fc04-8b0a-772f-bb0b-200925efe575','01a1fa06-864d-7107-bb52-20e5624165d0','2026-07-24 10:30:00+00',19,1,1,'K League 2 2026 round 19: Gimhae FC 2008 vs Cheongju FC (2026.07.24 KST)'),
 ('4622da16-96bd-4480-bbd6-d5d460264358','01a20c90-2d13-72c6-9d2f-2a6782b747ea','01a1fc04-8c21-70b1-b526-33f8fd5e6aa0','2026-07-25 10:30:00+00',19,3,2,'K League 2 2026 round 19: Hwaseong FC vs Chungnam Asan FC (2026.07.25 KST)'),
 ('6ad4d58a-e55a-42c6-8d9f-0edf43cb9f66','01a1fa06-866e-7000-978e-91833ff97f8d','01a1fa06-868e-7234-9790-303774808351','2026-07-26 10:30:00+00',19,1,1,'K League 2 2026 round 19: Gimpo FC vs Yongin FC (2026.07.26 KST)');

DO $$
DECLARE n integer;
BEGIN
  IF EXISTS (SELECT 1 FROM core.match WHERE id IN (SELECT new_match_id FROM fill_match)) THEN
    RAISE EXCEPTION 'elofeltetel: uj match id mar letezik';
  END IF;
  SELECT count(*) INTO n FROM fill_match f
   WHERE EXISTS (SELECT 1 FROM core.match m
      WHERE m.competition_id='01a1fa06-862d-7191-8bef-7f8f208dafd9'
        AND m.season_id='01a25a1c-fe71-7239-b0f5-b6bff42f11e7'
        AND m.home_team_id=f.home_team_id AND m.away_team_id=f.away_team_id);
  IF n <> 0 THEN RAISE EXCEPTION 'elofeltetel: % par mar szerepel a szezonban', n; END IF;
  IF (SELECT count(*) FROM fill_match) <> 79 THEN RAISE EXCEPTION 'elofeltetel: vart 79 sor'; END IF;
END $$;

\if :apply
INSERT INTO core.match (id, competition_id, season_id, round_label, home_team_id, away_team_id,
                        kickoff_at, competition_timezone, status, created_at, updated_at,
                        kickoff_precision, duplicate_placeholder)
SELECT f.new_match_id, '01a1fa06-862d-7191-8bef-7f8f208dafd9', '01a25a1c-fe71-7239-b0f5-b6bff42f11e7',
       f.round_no::text, f.home_team_id, f.away_team_id, f.kickoff_at, 'UTC', 'finished', now(), now(),
       'exact', false
  FROM fill_match f;

INSERT INTO core.match_result (match_id, home_ft, away_ft, validity, decided_by)
SELECT f.new_match_id, f.home_ft, f.away_ft, 'valid', 'ft'
  FROM fill_match f;

INSERT INTO fact.match_link (id, match_id, kind, label, url, source_id, captured_at)
SELECT gen_random_uuid(), f.new_match_id, 'source', 'Meccs forrása',
       'https://www.kleague.com/schedule.do?leagueId=2',
       (SELECT id FROM ops.source WHERE code='research'), now()
  FROM fill_match f
ON CONFLICT (match_id, kind, url, source_id) DO NOTHING;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_create_fill', 'match', f.new_match_id,
       jsonb_build_object('policy','kleague2-missing-matches-fill-2026-12-21',
                          'label', f.label, 'evidence', f.label,
                          'source_url', 'https://www.kleague.com/schedule.do?leagueId=2',
                          'match', to_jsonb(m)), now()
  FROM fill_match f
  JOIN core.match m ON m.id=f.new_match_id;
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
