-- Rollback: 2026-12-21-copa-do-brasil-early-rounds-fill.sql
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
\if :apply
DELETE FROM core.match
 WHERE id IN (
  'f9bc6ce4-cf24-434d-bbee-029f3f85fb99',
  '7e26d370-f4d6-4641-bebc-eb504c974cbb',
  '75c0acbc-0646-455a-8564-65effcf75116',
  'e8a0a2d3-ab8e-4c92-9978-cf7e48c11b0c',
  'ce72dc2b-f714-4506-854c-e8342695e97a',
  '853d3e60-dc5d-46bb-af2c-36557a0bc4d4',
  'e0a52717-5a32-4a83-81e6-a35bc62aaf12',
  'ebc0bff7-4464-4367-9006-c3b75342e1cb',
  'f3beafed-c5b3-4e08-a2b7-6a6ad2b47d89',
  'b55f5e51-db42-4a2f-a678-f19411c938e4',
  '2e8d1994-835e-47a2-b2bf-ee6a56f76e10',
  '3d3ceb4a-5af9-4562-b6ad-3f29e7138e2d',
  '7d6b8f4d-28ec-415e-a3a9-04c0f8941184',
  'd3ac6ae0-0a8a-4514-b102-086fd7963f2b',
  '09a572ab-379c-49cd-ab8f-e005c1f06f9f',
  '812e9f52-7906-44de-9a6e-78d4fa393d5c',
  'cc39cc58-f491-46a5-adcb-791f44b297c9',
  '1fa282d5-7418-40cd-a0cf-0b7a27583597',
  '66f49c66-2caa-4636-8f4d-1d95ea0b41a1',
  '42f5d7de-cefb-4997-9932-4864e42f06ef',
  '6c194ca6-b0fb-44f3-9842-d2fe17ee1c97',
  '1bbd7135-b613-4bcf-a162-1a277dd9a167',
  'b0e1e4d2-2f7c-4a2a-9549-4cc22d68d4b7',
  '1f1666fb-41d9-4bfc-8bbb-95b767e57f6f',
  '04842e04-bad6-4801-908b-1949cafa72f1',
  'e72638ab-b128-4855-a67b-9ecfaa67fd15',
  'd6a6e113-3fff-421f-aa3d-78901558c337',
  '53386549-f2a9-4fc6-bd7c-3af5de26de2b',
  '9a5b9941-767a-499a-ae56-fd73e495e3d4',
  'd2b515dc-21b5-4587-b73e-4fa7bb66163d',
  'f4934aac-6c74-4c0a-bb56-f8852c0976d7',
  '3cafa095-2b96-4c14-92ff-354098267329',
  '1de2cbfa-f609-407a-a9c7-b89cef3894b3',
  '1e79968f-b3d6-4a11-ada9-710a290ea8ce',
  '3786cb8a-460c-4f7b-ad73-6c2aa8c68fa8',
  '5aca0497-8261-407a-a4b1-e33ab62d66f2',
  '71363e22-c41b-4539-bdb7-ac4b44e12854',
  'e82e9288-9b0f-4b00-add9-2bfab2357dda',
  '2b78e3b6-701e-40f5-b4db-5bfd70e3e00b',
  '988d35f0-5b4b-4306-82fd-0247f23dda41',
  '5ad68836-c2f4-4a62-b387-cd9a0cfe756c',
  'a348fc44-b08f-42e1-8aa7-ce24ca436784',
  '5b335180-9b8d-49ca-af58-1d6a9530af5e',
  '57852340-038e-4900-801b-83bf54c8aef6',
  'adbe940e-e8c4-48f8-907f-901ebc6f2f3e',
  'b76b1535-3f99-49c9-a300-66b6e57a76f6',
  '848ed325-4ecc-43a3-9a92-13b5e482652f',
  '30c9c929-7009-4a74-ac40-87149746345d',
  'a7ae4148-0b3c-47a6-bf54-79cf4c7bf7d4',
  'fe316ddf-5ffb-434d-aaff-417886b6e89b');
-- A két, téves csapatkapcsolata miatt merge-elt v1 sor visszaállítása
-- (az ops.dedupe_archive payloadjából; az új sorokat fent töröltük).
INSERT INTO core.match SELECT * FROM jsonb_populate_record(null::core.match,
  (SELECT payload->'match' FROM ops.dedupe_archive
    WHERE id='01a29805-3809-732c-8cff-4ff4c5c4f764'));
INSERT INTO core.match_result SELECT * FROM jsonb_populate_record(null::core.match_result,
  (SELECT payload->'result' FROM ops.dedupe_archive
    WHERE id='01a29805-3809-732c-8cff-4ff4c5c4f764'));
INSERT INTO core.match SELECT * FROM jsonb_populate_record(null::core.match,
  (SELECT payload->'match' FROM ops.dedupe_archive
    WHERE id='01a29806-4dab-72fe-926c-38d45f877e13'));
INSERT INTO core.match_result SELECT * FROM jsonb_populate_record(null::core.match_result,
  (SELECT payload->'result' FROM ops.dedupe_archive
    WHERE id='01a29806-4dab-72fe-926c-38d45f877e13'));

DELETE FROM ops.audit_event WHERE detail->>'policy'='copa-do-brasil-early-rounds-fill-2026-12-21';
DELETE FROM identity.alias WHERE id='6c78a0c8-2c0c-4eb0-9c26-f335373bb62b';
DELETE FROM core.team WHERE id='e7634735-196e-4d65-b1a7-294c305d5d5b';
DELETE FROM core.entity WHERE id='4be3bddf-ae8e-4a3f-b6c6-8c69ad8fe6cf';
DELETE FROM identity.alias WHERE id='c510cb2d-290f-4ae4-ba2c-e3f45d789fec';
DELETE FROM core.team WHERE id='0247b6c7-f560-4da7-a716-68220108e92a';
DELETE FROM core.entity WHERE id='47a70be4-a99f-4cf0-9b41-acd0d9c5810b';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
