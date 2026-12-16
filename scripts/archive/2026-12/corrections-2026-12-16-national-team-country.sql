-- 2026-12-16 — XX országú válogatottak (és korosztályos/női válogatottjaik) ország-pótlása.
-- Policy: national-team-country-2026-12-16
--
-- A 725 XX országú csapatból 273 olyan csapat (15579 meccs) nemzeti válogatott
-- vagy annak korosztályos/női változata: nevük (korosztály-/női jelölő levágása
-- után) egyértelműen egy angol nyelvű országnév, amely a core.country táblában
-- létező ISO kódra képezhető (pl. France -> FR, Turkiye -> TR, UAE -> AE,
-- Czechia -> CZ, Congo DR -> CD, Chinese Taipei -> TW, Republic of Ireland -> IE,
-- North Macedonia -> MK, Curacao -> CW, St. Kitts and Nevis -> KN). Anglia ->
-- GB-ENG, Skócia -> GB-SCT, Wales -> GB-WLS, Észak-Írország -> GB-NIR.
-- A lista zárt, kézzel ellenőrzött: klubok (Universitario, Zamalek, Newcastle
-- Jets, Seuzach, skót amatőr csapatok stb.) és a hiányzó ST kódú Sao Tome E
-- Principe kimaradnak.
--
-- HATÓKÖR
--   core.team.country_id + core.entity.country_id a felsorolt 273 csapatra
--   + ops.audit_event (team_country_correction, entity_country_correction).
--
-- IDEMPOTENCIA
--   A target csak az XX országú sorokat tartalmazza; ismételt futás 0 sort ír.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/corrections-2026-12-16-national-team-country.sql
--   Íráshoz: ugyanez -v apply=true

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target (team_id uuid NOT NULL PRIMARY KEY, entity_id uuid NOT NULL, to_cc text NOT NULL, team_name text NOT NULL) ON COMMIT DROP;
INSERT INTO target VALUES
 ('01a1fb4c-e881-7499-bcd2-555db7eea116'::uuid,'01a1fb4c-e881-7499-bcd2-555db7eea116'::uuid,'FR','France'),
 ('01a1fb4c-e8a8-714c-9cb9-a4c139bc0164'::uuid,'01a1fb4c-e8a8-714c-9cb9-a4c139bc0164'::uuid,'ES','Spain'),
 ('01a1fb4c-e746-704a-90f2-99c45f7de98c'::uuid,'01a1fb4c-e746-704a-90f2-99c45f7de98c'::uuid,'IT','Italy'),
 ('01a1fb4c-e920-7620-96f6-701f40a856d8'::uuid,'01a1fb4c-e920-7620-96f6-701f40a856d8'::uuid,'GB-ENG','England'),
 ('01a1fa03-1d94-7410-83e5-160aadbb59fe'::uuid,'01a1fa03-1d94-7410-83e5-160aadbb59fe'::uuid,'JM','Jamaica'),
 ('01a1fb4c-e798-714c-881f-2da67d128601'::uuid,'01a1fb4c-e798-714c-881f-2da67d128601'::uuid,'BE','Belgium'),
 ('01a1fb4c-e7e6-75df-9e37-5f3ea07340c6'::uuid,'01a1fb4c-e7e6-75df-9e37-5f3ea07340c6'::uuid,'TR','Turkiye'),
 ('01a1fa13-e350-74d1-8af8-9150fbd7edfe'::uuid,'01a1fa13-e350-74d1-8af8-9150fbd7edfe'::uuid,'AE','UAE'),
 ('01a1fb4c-e8d1-753f-95d4-e07d74fe4c85'::uuid,'01a1fb4c-e8d1-753f-95d4-e07d74fe4c85'::uuid,'FI','Finland'),
 ('01a1fb4c-8392-75c5-af6e-1dfbbcc9ce4a'::uuid,'01a1fb4c-8392-75c5-af6e-1dfbbcc9ce4a'::uuid,'PE','Peru'),
 ('01a1fb4c-e80c-7727-9b96-00405f0b33ee'::uuid,'01a1fb4c-e80c-7727-9b96-00405f0b33ee'::uuid,'HR','Croatia'),
 ('01a1fa13-ff8f-7596-ab73-ae7c4633fbb9'::uuid,'01a1fa13-ff8f-7596-ab73-ae7c4633fbb9'::uuid,'BF','Burkina Faso'),
 ('01a1fa13-f1e9-7578-84e6-82b3149c5ae7'::uuid,'01a1fa13-f1e9-7578-84e6-82b3149c5ae7'::uuid,'CD','Congo DR'),
 ('01a1fb4c-e8f9-7600-82aa-623ab48d2702'::uuid,'01a1fb4c-e8f9-7600-82aa-623ab48d2702'::uuid,'CZ','Czechia'),
 ('01a1fb4c-e7c0-72c1-a3a8-e1695e8d415d'::uuid,'01a1fb4c-e7c0-72c1-a3a8-e1695e8d415d'::uuid,'CY','Cyprus'),
 ('01a1fb4c-a19d-71ca-9b85-d6aebc96eb93'::uuid,'01a1fb4c-a19d-71ca-9b85-d6aebc96eb93'::uuid,'CW','Curacao'),
 ('01a1fb4c-e85a-75f5-9831-7b5f4ce32301'::uuid,'01a1fb4c-e85a-75f5-9831-7b5f4ce32301'::uuid,'AL','Albania'),
 ('01a1fb4c-e96f-777e-91ea-b4f56d858bbc'::uuid,'01a1fb4c-e96f-777e-91ea-b4f56d858bbc'::uuid,'SR','Suriname'),
 ('01a1fb4c-8c4b-7401-acd7-0ebfc9a1d2d1'::uuid,'01a1fb4c-8c4b-7401-acd7-0ebfc9a1d2d1'::uuid,'ID','Indonesia'),
 ('01a1fb4c-e6d0-70c8-8eb9-0f50ea1b69c3'::uuid,'01a1fb4c-e6d0-70c8-8eb9-0f50ea1b69c3'::uuid,'BY','Belarus'),
 ('01a1fb4c-e833-7570-abec-206f9af0ffe6'::uuid,'01a1fb4c-e833-7570-abec-206f9af0ffe6'::uuid,'LV','Latvia'),
 ('01a20df8-a170-70d1-97a7-07fa2af70cca'::uuid,'01a20df8-a170-70d1-97a7-07fa2af70cca'::uuid,'PH','Philippines'),
 ('01a1fb4c-e771-74fc-b3ce-a2656f998118'::uuid,'01a1fb4c-e771-74fc-b3ce-a2656f998118'::uuid,'AM','Armenia'),
 ('01a211f7-c88e-7331-8aea-0fc7df98e506'::uuid,'01a211f7-c88e-7331-8aea-0fc7df98e506'::uuid,'MM','Myanmar'),
 ('01a1fb4c-e997-73ea-917b-c0323a155202'::uuid,'01a1fb4c-e997-73ea-917b-c0323a155202'::uuid,'NZ','New Zealand'),
 ('01a1fa14-0f31-7149-9470-ad4815698572'::uuid,'01a1fa14-0f31-7149-9470-ad4815698572'::uuid,'KN','St. Kitts and Nevis'),
 ('01a20df3-07e8-776f-ada1-6f868a4edd6f'::uuid,'01a20df3-07e8-776f-ada1-6f868a4edd6f'::uuid,'KH','Cambodia'),
 ('01a1fb4c-a08f-729d-9f4c-4f4e14d5d517'::uuid,'01a1fb4c-a08f-729d-9f4c-4f4e14d5d517'::uuid,'BD','Bangladesh'),
 ('01a1fb4c-986c-713a-9773-4199f20029dd'::uuid,'01a1fb4c-986c-713a-9773-4199f20029dd'::uuid,'CZ','Czechia U19'),
 ('01a1fb4c-83b7-72a2-98b2-22bc9f750412'::uuid,'01a1fb4c-83b7-72a2-98b2-22bc9f750412'::uuid,'TW','Chinese Taipei'),
 ('01a208e9-6d85-707b-b01f-07d2590005bb'::uuid,'01a208e9-6d85-707b-b01f-07d2590005bb'::uuid,'MV','Maldives'),
 ('01a1fb4c-9a89-7378-93f4-d093b325deff'::uuid,'01a1fb4c-9a89-7378-93f4-d093b325deff'::uuid,'TR','Turkiye U19'),
 ('01a1fb4c-aa71-7663-bad6-8eaebaf719b2'::uuid,'01a1fb4c-aa71-7663-bad6-8eaebaf719b2'::uuid,'TR','Turkiye U17'),
 ('01a211f1-c56e-7689-9ade-ec836a2fa3ff'::uuid,'01a211f1-c56e-7689-9ade-ec836a2fa3ff'::uuid,'TM','Turkmenistan'),
 ('01a208e9-7568-74e3-beec-a79a84183244'::uuid,'01a208e9-7568-74e3-beec-a79a84183244'::uuid,'LK','Sri Lanka'),
 ('01a21322-98b5-7144-ac56-03a7c07d3a81'::uuid,'01a21322-98b5-7144-ac56-03a7c07d3a81'::uuid,'HN','Honduras U20'),
 ('01a23ba1-0423-77be-8e4d-feeea2c1e3c8'::uuid,'01a23ba1-0423-77be-8e4d-feeea2c1e3c8'::uuid,'IE','Republic of Ireland U17'),
 ('01a21317-90ca-74f1-9137-960c405cc335'::uuid,'01a21317-90ca-74f1-9137-960c405cc335'::uuid,'CR','Costa Rica U20'),
 ('01a1fb4c-e6f8-7135-967d-7e57d0e0a15b'::uuid,'01a1fb4c-e6f8-7135-967d-7e57d0e0a15b'::uuid,'SM','San Marino'),
 ('01a20de0-ea28-7707-8d4a-ec61108e7a20'::uuid,'01a20de0-ea28-7707-8d4a-ec61108e7a20'::uuid,'MU','Mauritius'),
 ('01a2131a-e8c4-71c6-b4f2-5e4b553c2251'::uuid,'01a2131a-e8c4-71c6-b4f2-5e4b553c2251'::uuid,'GT','Guatemala U20'),
 ('01a1fb4c-ac4f-726e-a77e-8bb923842e14'::uuid,'01a1fb4c-ac4f-726e-a77e-8bb923842e14'::uuid,'AT','Austria U17'),
 ('01a211eb-61b9-72a5-85df-50535562dc6e'::uuid,'01a211eb-61b9-72a5-85df-50535562dc6e'::uuid,'SC','Seychelles'),
 ('01a1fb4d-8103-77bc-b8df-743bed6e162e'::uuid,'01a1fb4d-8103-77bc-b8df-743bed6e162e'::uuid,'CF','Central African Republic'),
 ('01a1fb4c-e71f-725a-8076-d2b6513200be'::uuid,'01a1fb4c-e71f-725a-8076-d2b6513200be'::uuid,'ME','Montenegro'),
 ('01a1fa13-f4f3-7406-8dfc-27b0dcdccdcd'::uuid,'01a1fa13-f4f3-7406-8dfc-27b0dcdccdcd'::uuid,'GW','Guinea-Bissau'),
 ('01a21312-361e-718a-9d2c-35c0133830e2'::uuid,'01a21312-361e-718a-9d2c-35c0133830e2'::uuid,'CA','Canada U20'),
 ('01a21319-179d-768a-942e-81b1f949eb45'::uuid,'01a21319-179d-768a-942e-81b1f949eb45'::uuid,'PA','Panama U20'),
 ('01a20df2-c5c3-74c3-8f87-c355d446140e'::uuid,'01a20df2-c5c3-74c3-8f87-c355d446140e'::uuid,'JP','Japan U23'),
 ('01a1fb4c-a06a-72eb-9c3c-789177879cce'::uuid,'01a1fb4c-a06a-72eb-9c3c-789177879cce'::uuid,'BT','Bhutan'),
 ('01a21bb4-6d54-7566-9c00-f2c15cf07d13'::uuid,'01a21bb4-6d54-7566-9c00-f2c15cf07d13'::uuid,'DK','Denmark U17 W'),
 ('01a211eb-6fed-70a6-a28b-930626079f9a'::uuid,'01a211eb-6fed-70a6-a28b-930626079f9a'::uuid,'SB','Solomon Islands'),
 ('01a20df2-c977-747e-bff4-a16fc069d948'::uuid,'01a20df2-c977-747e-bff4-a16fc069d948'::uuid,'UZ','Uzbekistan U23'),
 ('01a21319-18a8-778a-ae98-01c8c3af04e9'::uuid,'01a21319-18a8-778a-ae98-01c8c3af04e9'::uuid,'JM','Jamaica U20'),
 ('01a1fc04-fed4-7713-bfd9-fdb924f40b84'::uuid,'01a1fc04-fed4-7713-bfd9-fdb924f40b84'::uuid,'HN','Honduras U17'),
 ('01a20df2-b242-755a-9513-ed2883c954af'::uuid,'01a20df2-b242-755a-9513-ed2883c954af'::uuid,'DJ','Djibouti'),
 ('01a2122e-67b8-71ea-b64f-5b63155646cd'::uuid,'01a2122e-67b8-71ea-b64f-5b63155646cd'::uuid,'QA','Qatar U23'),
 ('01a21327-1d25-778b-a9e0-bbe85d58ffd9'::uuid,'01a21327-1d25-778b-a9e0-bbe85d58ffd9'::uuid,'CU','Cuba U20'),
 ('01a20df2-b36e-7447-84f2-e24dd22e2a5e'::uuid,'01a20df2-b36e-7447-84f2-e24dd22e2a5e'::uuid,'FJ','Fiji'),
 ('01a1fa03-1e1c-70c4-a042-f2d1e09b7f55'::uuid,'01a1fa03-1e1c-70c4-a042-f2d1e09b7f55'::uuid,'GF','French Guiana'),
 ('01a21bb4-71c4-71a0-a333-b44db0f4cbdf'::uuid,'01a21bb4-71c4-71a0-a333-b44db0f4cbdf'::uuid,'GB-ENG','England U17 W'),
 ('01a211eb-74ee-74b5-8356-dcc001cfcca3'::uuid,'01a211eb-74ee-74b5-8356-dcc001cfcca3'::uuid,'TL','Timor-Leste'),
 ('01a208eb-3a66-77fe-9668-ce0ad0dc9d2a'::uuid,'01a208eb-3a66-77fe-9668-ce0ad0dc9d2a'::uuid,'AI','Anguilla'),
 ('01a2168d-e02a-7587-83ae-f223b3e22897'::uuid,'01a2168d-e02a-7587-83ae-f223b3e22897'::uuid,'MK','North Macedonia U19 W'),
 ('01a20df2-b497-7639-bcf9-ddae4020c211'::uuid,'01a20df2-b497-7639-bcf9-ddae4020c211'::uuid,'VU','Vanuatu'),
 ('01a20ddf-2f41-7004-a64a-dde6e1e15ad0'::uuid,'01a20ddf-2f41-7004-a64a-dde6e1e15ad0'::uuid,'LV','Latvia U21'),
 ('01a1fb4c-9c11-7798-a825-9393b8564303'::uuid,'01a1fb4c-9c11-7798-a825-9393b8564303'::uuid,'AL','Albania U19'),
 ('01a20de6-f0d7-754b-955a-515772fea6ef'::uuid,'01a20de6-f0d7-754b-955a-515772fea6ef'::uuid,'VG','British Virgin Islands'),
 ('01a211eb-6007-7545-986f-1ce156b3cdd6'::uuid,'01a211eb-6007-7545-986f-1ce156b3cdd6'::uuid,'NC','New Caledonia'),
 ('01a212f2-ef1f-70b5-8d65-9fddddd80861'::uuid,'01a212f2-ef1f-70b5-8d65-9fddddd80861'::uuid,'DZ','Algeria (W)'),
 ('01a20cb8-d951-7550-b9d2-3bd922325291'::uuid,'01a20cb8-d951-7550-b9d2-3bd922325291'::uuid,'MK','North Macedonia U21'),
 ('01a1fa14-0586-74dc-a7fd-5cb0ca2df916'::uuid,'01a1fa14-0586-74dc-a7fd-5cb0ca2df916'::uuid,'CZ','Czechia U21'),
 ('01a20ddf-3254-72a9-bf08-e767d00828c0'::uuid,'01a20ddf-3254-72a9-bf08-e767d00828c0'::uuid,'AT','Austria U21'),
 ('01a20ddf-38af-7393-bd71-8cfb8c019b5e'::uuid,'01a20ddf-38af-7393-bd71-8cfb8c019b5e'::uuid,'EE','Estonia U21'),
 ('01a20ddf-2c88-72b2-8139-1075d3b24990'::uuid,'01a20ddf-2c88-72b2-8139-1075d3b24990'::uuid,'SK','Slovakia U21'),
 ('01a20ddf-2b94-7399-abea-c17fe400d45e'::uuid,'01a20ddf-2b94-7399-abea-c17fe400d45e'::uuid,'MD','Moldova U21'),
 ('01a20ddf-50d5-772c-9347-5056a6a470b8'::uuid,'01a20ddf-50d5-772c-9347-5056a6a470b8'::uuid,'BS','Bahamas'),
 ('01a20df8-a693-757c-8b9a-c780131adb6a'::uuid,'01a20df8-a693-757c-8b9a-c780131adb6a'::uuid,'SI','Slovenia U21'),
 ('01a20ddf-2828-7467-9616-a80755154e15'::uuid,'01a20ddf-2828-7467-9616-a80755154e15'::uuid,'BG','Bulgaria U21'),
 ('01a20de0-f21d-77e9-adb7-8e78eaa47ea9'::uuid,'01a20de0-f21d-77e9-adb7-8e78eaa47ea9'::uuid,'SE','Sweden U21'),
 ('01a2168d-dc7a-77c7-ab0d-187e332dca5e'::uuid,'01a2168d-dc7a-77c7-ab0d-187e332dca5e'::uuid,'ME','Montenegro U19 W'),
 ('01a21202-9d30-76d2-bfdb-fce553da0351'::uuid,'01a21202-9d30-76d2-bfdb-fce553da0351'::uuid,'VN','Vietnam U23'),
 ('01a2131c-be21-7280-a621-da72965fb73c'::uuid,'01a2131c-be21-7280-a621-da72965fb73c'::uuid,'HT','Haiti U20'),
 ('01a21207-20a0-7204-b868-28f036e3dd07'::uuid,'01a21207-20a0-7204-b868-28f036e3dd07'::uuid,'AE','UAE U23'),
 ('01a20ddf-2e60-7558-b5d9-36703f316209'::uuid,'01a20ddf-2e60-7558-b5d9-36703f316209'::uuid,'MT','Malta U21'),
 ('01a20ddf-3013-773f-a276-33f73e3ffb77'::uuid,'01a20ddf-3013-773f-a276-33f73e3ffb77'::uuid,'GE','Georgia U21'),
 ('01a1fa14-05f7-778e-bd0c-829cd021fc4c'::uuid,'01a1fa14-05f7-778e-bd0c-829cd021fc4c'::uuid,'TR','Turkiye U21'),
 ('01a211ff-20ec-75d3-bade-68eb32bdd18e'::uuid,'01a211ff-20ec-75d3-bade-68eb32bdd18e'::uuid,'TH','Thailand U23'),
 ('01a20ddf-3a74-748b-9f05-0f5cc08f31b1'::uuid,'01a20ddf-3a74-748b-9f05-0f5cc08f31b1'::uuid,'LT','Lithuania U21'),
 ('01a1fb4c-f70b-7158-8a24-fa22c1ea5755'::uuid,'01a1fb4c-f70b-7158-8a24-fa22c1ea5755'::uuid,'GB-SCT','Scotland U21'),
 ('01a20ddf-345b-7049-87d1-6fed0aefaa07'::uuid,'01a20ddf-345b-7049-87d1-6fed0aefaa07'::uuid,'IL','Israel U21'),
 ('01a1fb4c-9c3b-7564-84b3-95aecdf4d37f'::uuid,'01a1fb4c-9c3b-7564-84b3-95aecdf4d37f'::uuid,'AD','Andorra U19'),
 ('01a1f9ee-23a3-7613-a496-4561b5b92e6e'::uuid,'01a1f9ee-23a3-7613-a496-4561b5b92e6e'::uuid,'CU','Cuba U17'),
 ('01a20ddf-36d2-70fd-a0f6-5f5c59900cbc'::uuid,'01a20ddf-36d2-70fd-a0f6-5f5c59900cbc'::uuid,'RO','Romania U21'),
 ('01a20ddf-4f63-75ab-9009-a42067c29d3a'::uuid,'01a20ddf-4f63-75ab-9009-a42067c29d3a'::uuid,'TC','Turks and Caicos Islands'),
 ('01a20ddf-397d-71e9-ac54-3ff0f54a825c'::uuid,'01a20ddf-397d-71e9-ac54-3ff0f54a825c'::uuid,'CH','Switzerland U21'),
 ('01a21bb4-87ff-72b7-ab8d-8eba4b171dc6'::uuid,'01a21bb4-87ff-72b7-ab8d-8eba4b171dc6'::uuid,'XK','Kosovo U19 W'),
 ('01a22b2c-5073-7269-b2e6-d172c934903f'::uuid,'01a22b2c-5073-7269-b2e6-d172c934903f'::uuid,'TN','Tunisia W'),
 ('01a20de0-f12e-75cc-859b-3f2d6868a6e0'::uuid,'01a20de0-f12e-75cc-859b-3f2d6868a6e0'::uuid,'AM','Armenia U21'),
 ('01a211eb-71a2-7086-9cff-241675c47603'::uuid,'01a211eb-71a2-7086-9cff-241675c47603'::uuid,'PG','Papua New Guinea'),
 ('01a20db2-57d6-777a-bcc0-53bfa963e8eb'::uuid,'01a20db2-57d6-777a-bcc0-53bfa963e8eb'::uuid,'JO','Jordan'),
 ('01a2131e-abe2-7086-b03c-e772fc7847d2'::uuid,'01a2131e-abe2-7086-b03c-e772fc7847d2'::uuid,'SN','Senegal'),
 ('01a2131a-f9c5-7654-8780-13f13276b2fa'::uuid,'01a2131a-f9c5-7654-8780-13f13276b2fa'::uuid,'EG','Egypt'),
 ('01a20ddf-35d9-779c-91f7-319ae7c11fbd'::uuid,'01a20ddf-35d9-779c-91f7-319ae7c11fbd'::uuid,'SM','San Marino U21'),
 ('01a20ddf-334f-7328-8216-13d7388aeff8'::uuid,'01a20ddf-334f-7328-8216-13d7388aeff8'::uuid,'GB-WLS','Wales U21'),
 ('01a2131e-adad-7666-99d6-d29ab6fbf06f'::uuid,'01a2131e-adad-7666-99d6-d29ab6fbf06f'::uuid,'KE','Kenya'),
 ('01a1fc04-fd35-701a-996b-aba5c2ccd285'::uuid,'01a1fc04-fd35-701a-996b-aba5c2ccd285'::uuid,'TZ','Tanzania U17'),
 ('01a21319-35f6-748f-8952-2e62e23a5e0a'::uuid,'01a21319-35f6-748f-8952-2e62e23a5e0a'::uuid,'ML','Mali'),
 ('01a20dc5-5e09-761d-8982-b1a037d422cc'::uuid,'01a20dc5-5e09-761d-8982-b1a037d422cc'::uuid,'IN','India'),
 ('01a211ef-faf9-739c-9f44-e2f2661efba6'::uuid,'01a211ef-faf9-739c-9f44-e2f2661efba6'::uuid,'BW','Botswana'),
 ('01a20ddf-2a52-7686-ae41-6b723278513d'::uuid,'01a20ddf-2a52-7686-ae41-6b723278513d'::uuid,'AD','Andorra U21'),
 ('01a2304d-849c-77ad-8d47-4ae90be03f9d'::uuid,'01a2304d-849c-77ad-8d47-4ae90be03f9d'::uuid,'SG','Singapore W'),
 ('01a20ddf-37d3-7004-9448-471d3a2153da'::uuid,'01a20ddf-37d3-7004-9448-471d3a2153da'::uuid,'FO','Faroe Islands U21'),
 ('01a20ddf-290e-7404-9ae5-6adf1a4b72c9'::uuid,'01a20ddf-290e-7404-9ae5-6adf1a4b72c9'::uuid,'GI','Gibraltar U21'),
 ('01a2131c-c1ce-71a8-bcbf-97bbe1ae1a82'::uuid,'01a2131c-c1ce-71a8-bcbf-97bbe1ae1a82'::uuid,'TZ','Tanzania'),
 ('01a1fc05-8307-75d1-a9d9-b85c2e6503cf'::uuid,'01a1fc05-8307-75d1-a9d9-b85c2e6503cf'::uuid,'UZ','Uzbekistan (W)'),
 ('01a22601-d807-7119-9040-717e6c2d7677'::uuid,'01a22601-d807-7119-9040-717e6c2d7677'::uuid,'LI','Liechtenstein U19 W'),
 ('01a20db2-6191-7795-b2f3-686c4a4973d1'::uuid,'01a20db2-6191-7795-b2f3-686c4a4973d1'::uuid,'LB','Lebanon'),
 ('01a20df2-ba32-711e-b661-860bb0b13648'::uuid,'01a20df2-ba32-711e-b661-860bb0b13648'::uuid,'ET','Ethiopia'),
 ('01a2131c-c00e-7016-93ce-4050ebae75e3'::uuid,'01a2131c-c00e-7016-93ce-4050ebae75e3'::uuid,'BF','Burkina Faso'),
 ('01a211ef-f99a-7283-b294-0370548636d2'::uuid,'01a211ef-f99a-7283-b294-0370548636d2'::uuid,'NA','Namibia'),
 ('01a20db2-55de-7220-a934-022dc2bb8487'::uuid,'01a20db2-55de-7220-a934-022dc2bb8487'::uuid,'PS','Palestine'),
 ('01a21208-f932-760d-ac8d-1108f5ed06ee'::uuid,'01a21208-f932-760d-ac8d-1108f5ed06ee'::uuid,'PH','Philippines U23'),
 ('01a20db2-5fde-77ec-b781-e4ebff1e6acd'::uuid,'01a20db2-5fde-77ec-b781-e4ebff1e6acd'::uuid,'SA','Saudi Arabia'),
 ('01a208eb-439c-7624-a0c0-fb62fa15f96f'::uuid,'01a208eb-439c-7624-a0c0-fb62fa15f96f'::uuid,'CG','Congo'),
 ('01a2305b-4930-7355-9896-e0055744cd6d'::uuid,'01a2305b-4930-7355-9896-e0055744cd6d'::uuid,'BD','Bangladesh Women'),
 ('01a20db2-6438-7271-a1f8-5962d3f60d66'::uuid,'01a20db2-6438-7271-a1f8-5962d3f60d66'::uuid,'ID','Indonesia'),
 ('01a1fc05-839b-7542-9bcc-e0d98bc40e76'::uuid,'01a1fc05-839b-7542-9bcc-e0d98bc40e76'::uuid,'PG','Papua New Guinea (W)'),
 ('01a2305b-1e37-703e-aebe-7442886c0aea'::uuid,'01a2305b-1e37-703e-aebe-7442886c0aea'::uuid,'MM','Myanmar'),
 ('01a20d4f-4b84-74ba-befb-161c203ec793'::uuid,'01a20d4f-4b84-74ba-befb-161c203ec793'::uuid,'PR','Puerto Rico U17'),
 ('01a211ef-f53a-75e9-bda8-2942aae80068'::uuid,'01a211ef-f53a-75e9-bda8-2942aae80068'::uuid,'FJ','Fiji'),
 ('01a21bc1-fc09-717d-9f5c-2ee405f25229'::uuid,'01a21bc1-fc09-717d-9f5c-2ee405f25229'::uuid,'GM','Gambia W'),
 ('01a20df2-b8c2-70ab-8e9f-d8dd44888ee9'::uuid,'01a20df2-b8c2-70ab-8e9f-d8dd44888ee9'::uuid,'VU','Vanuatu'),
 ('01a1fd2a-f754-7a42-9f00-16cc3885b102'::uuid,'01a1fd2a-f754-7a42-9f00-16cc3885b102'::uuid,'TW','Chinese Taipei U17'),
 ('01a211ef-f81f-73fc-ab5e-2cedfe86507c'::uuid,'01a211ef-f81f-73fc-ab5e-2cedfe86507c'::uuid,'SB','Solomon Islands'),
 ('01a1fc05-5e50-718f-adcd-aa14042a0d9b'::uuid,'01a1fc05-5e50-718f-adcd-aa14042a0d9b'::uuid,'SV','El Salvador (W)'),
 ('01a20df2-bc3b-7138-9add-74e92bbcc353'::uuid,'01a20df2-bc3b-7138-9add-74e92bbcc353'::uuid,'SC','Seychelles'),
 ('01a208eb-4199-759a-81f7-d900c16a407e'::uuid,'01a208eb-4199-759a-81f7-d900c16a407e'::uuid,'CF','Central African Republic'),
 ('01a21253-1728-71d1-ad1f-64fd346228ea'::uuid,'01a21253-1728-71d1-ad1f-64fd346228ea'::uuid,'TZ','Tanzania U20 (W)'),
 ('01a20dcf-81b7-7352-bd20-b5e5f1368aec'::uuid,'01a20dcf-81b7-7352-bd20-b5e5f1368aec'::uuid,'GI','Gibraltar'),
 ('01a20dbc-7179-7636-817b-8e40f01f4bf6'::uuid,'01a20dbc-7179-7636-817b-8e40f01f4bf6'::uuid,'MA','Morocco'),
 ('01a1fb4c-a14b-736a-b1a1-ffcefff668be'::uuid,'01a1fb4c-a14b-736a-b1a1-ffcefff668be'::uuid,'PA','Panama'),
 ('01a211ef-f6c4-740d-8ea1-f19dd4a48c90'::uuid,'01a211ef-f6c4-740d-8ea1-f19dd4a48c90'::uuid,'NC','New Caledonia'),
 ('01a20c90-d034-7759-b957-d84f9903a99a'::uuid,'01a20c90-d034-7759-b957-d84f9903a99a'::uuid,'KP','North Korea U17'),
 ('01a20c90-cd36-76ec-8608-7ca9f4473b3f'::uuid,'01a20c90-cd36-76ec-8608-7ca9f4473b3f'::uuid,'BR','Brazil U17'),
 ('01a20c90-cf31-720b-a73c-c47a9f4f5df8'::uuid,'01a20c90-cf31-720b-a73c-c47a9f4f5df8'::uuid,'JP','Japan U17'),
 ('01a20c90-ce32-749d-afaf-b07ee59529a8'::uuid,'01a20c90-ce32-749d-afaf-b07ee59529a8'::uuid,'NG','Nigeria U17'),
 ('01a1fa03-1dde-73e0-abfb-dd0d3c839d14'::uuid,'01a1fa03-1dde-73e0-abfb-dd0d3c839d14'::uuid,'US','USA'),
 ('01a1fa03-1e03-70f1-8b14-aef0575cfe27'::uuid,'01a1fa03-1e03-70f1-8b14-aef0575cfe27'::uuid,'VC','Saint Vincent and The Grenadines'),
 ('01a212fa-e91c-7674-8f68-9c7fbda5febf'::uuid,'01a212fa-e91c-7674-8f68-9c7fbda5febf'::uuid,'CI','Ivory Coast (W)'),
 ('01a21253-293b-70f6-8cc6-1f8d3a63f6cf'::uuid,'01a21253-293b-70f6-8cc6-1f8d3a63f6cf'::uuid,'BJ','Benin U20 (W)'),
 ('01a1fc05-8338-71c3-a772-e8f89b1791b0'::uuid,'01a1fc05-8338-71c3-a772-e8f89b1791b0'::uuid,'ZA','South Africa (W)'),
 ('01a20c41-ab5e-7038-a08c-9cfd6c180077'::uuid,'01a20c41-ab5e-7038-a08c-9cfd6c180077'::uuid,'AD','Andorra Women'),
 ('01a20cd5-339d-7506-9bb0-d4e45df2b34d'::uuid,'01a20cd5-339d-7506-9bb0-d4e45df2b34d'::uuid,'VE','Venezuela U17'),
 ('01a21bc2-05e5-70af-9d51-a36ffeeabbc2'::uuid,'01a21bc2-05e5-70af-9d51-a36ffeeabbc2'::uuid,'ES','Spain U19 W'),
 ('01a1fc05-5f27-70d1-bb43-ee2deb8c7d23'::uuid,'01a1fc05-5f27-70d1-bb43-ee2deb8c7d23'::uuid,'CA','Canada (W)'),
 ('01a1fc05-5ef2-742c-9bcd-e7122990df83'::uuid,'01a1fc05-5ef2-742c-9bcd-e7122990df83'::uuid,'US','USA (W)'),
 ('01a1fc05-5ebd-71c6-9f11-339bc0641990'::uuid,'01a1fc05-5ebd-71c6-9f11-339bc0641990'::uuid,'MX','Mexico (W)'),
 ('01a1fc05-5659-70f6-b695-7389589f1ee1'::uuid,'01a1fc05-5659-70f6-b695-7389589f1ee1'::uuid,'JM','Jamaica (W)'),
 ('01a20cd5-3607-71a5-91f9-ce7348ff1bfb'::uuid,'01a20cd5-3607-71a5-91f9-ce7348ff1bfb'::uuid,'US','United States U17'),
 ('01a20db2-75a4-776f-887b-ccf91228ecfd'::uuid,'01a20db2-75a4-776f-887b-ccf91228ecfd'::uuid,'UA','Ukraine (W)'),
 ('01a20db2-7b2d-7195-958b-ec9e0e69810d'::uuid,'01a20db2-7b2d-7195-958b-ec9e0e69810d'::uuid,'IS','Iceland (W)'),
 ('01a20db2-7c78-7245-bc31-02d54bf0c03a'::uuid,'01a20db2-7c78-7245-bc31-02d54bf0c03a'::uuid,'NL','Netherlands (W)'),
 ('01a20db2-8189-7204-a755-df20f92b3196'::uuid,'01a20db2-8189-7204-a755-df20f92b3196'::uuid,'SI','Slovenia (W)'),
 ('01a20db2-82cd-772b-94d0-d67597896909'::uuid,'01a20db2-82cd-772b-94d0-d67597896909'::uuid,'CH','Switzerland (W)'),
 ('01a20db2-8446-743d-ada6-6e43eb2fd883'::uuid,'01a20db2-8446-743d-ada6-6e43eb2fd883'::uuid,'AT','Austria (W)'),
 ('01a1fb4c-9132-71df-890c-f343f12ba549'::uuid,'01a1fb4c-9132-71df-890c-f343f12ba549'::uuid,'BA','Bosnia and Herzegovina U21'),
 ('01a20db2-8c66-7200-b080-f57a699b2f62'::uuid,'01a20db2-8c66-7200-b080-f57a699b2f62'::uuid,'IL','Israel (W)'),
 ('01a20db2-8da4-7543-a9cc-6d47542c0bf2'::uuid,'01a20db2-8da4-7543-a9cc-6d47542c0bf2'::uuid,'LT','Lithuania (W)'),
 ('01a20db2-8f8d-70e7-9d30-5f9021ac5af1'::uuid,'01a20db2-8f8d-70e7-9d30-5f9021ac5af1'::uuid,'PL','Poland (W)'),
 ('01a1f9ee-24f8-75b5-bcc0-1a5e164c66de'::uuid,'01a1f9ee-24f8-75b5-bcc0-1a5e164c66de'::uuid,'FJ','Fiji U17'),
 ('01a20db2-922a-73b7-ac4e-9780ecd7a4c7'::uuid,'01a20db2-922a-73b7-ac4e-9780ecd7a4c7'::uuid,'TR','Turkiye (W)'),
 ('01a20db2-95bd-7016-8dc8-6178c84c4d93'::uuid,'01a20db2-95bd-7016-8dc8-6178c84c4d93'::uuid,'FI','Finland (W)'),
 ('01a20db2-9893-765e-be54-406559630311'::uuid,'01a20db2-9893-765e-be54-406559630311'::uuid,'NO','Norway (W)'),
 ('01a20db2-9a17-71e0-a68c-c8010efc220e'::uuid,'01a20db2-9a17-71e0-a68c-c8010efc220e'::uuid,'SE','Sweden (W)'),
 ('01a20db2-9c3c-7651-a4d8-b2140fd9449a'::uuid,'01a20db2-9c3c-7651-a4d8-b2140fd9449a'::uuid,'IT','Italy (W)'),
 ('01a20db2-9d8b-7315-994e-57d96d6b36d0'::uuid,'01a20db2-9d8b-7315-994e-57d96d6b36d0'::uuid,'XK','Kosovo (W)'),
 ('01a20dbc-7386-718c-b662-250911083090'::uuid,'01a20dbc-7386-718c-b662-250911083090'::uuid,'FO','Faroe Islands'),
 ('01a1fa03-eb1d-74a7-b914-1581328d856c'::uuid,'01a1fa03-eb1d-74a7-b914-1581328d856c'::uuid,'MZ','Mozambique U17'),
 ('01a20dae-9d5d-729c-8e85-ff3857a34069'::uuid,'01a20dae-9d5d-729c-8e85-ff3857a34069'::uuid,'BR','Brazil'),
 ('01a20db2-5b40-70b2-b4d1-15896c0765d6'::uuid,'01a20db2-5b40-70b2-b4d1-15896c0765d6'::uuid,'LU','Luxembourg'),
 ('01a20db2-5d34-7738-a9d6-243570f40e1c'::uuid,'01a20db2-5d34-7738-a9d6-243570f40e1c'::uuid,'ME','Montenegro'),
 ('01a1fc05-9597-7208-bb68-1f98b67d1b7a'::uuid,'01a1fc05-9597-7208-bb68-1f98b67d1b7a'::uuid,'ES','Spain (W)'),
 ('01a20db2-76f4-72cd-9167-49ec3fc6196e'::uuid,'01a20db2-76f4-72cd-9167-49ec3fc6196e'::uuid,'GB-SCT','Scotland W'),
 ('01a208eb-407f-758f-a8ca-26f7381f3821'::uuid,'01a208eb-407f-758f-a8ca-26f7381f3821'::uuid,'TD','Chad'),
 ('01a20dc5-5f5a-7162-8f73-34fec0ca76c6'::uuid,'01a20dc5-5f5a-7162-8f73-34fec0ca76c6'::uuid,'RU','Russia '),
 ('01a2131a-fb63-744e-b082-693845a13319'::uuid,'01a2131a-fb63-744e-b082-693845a13319'::uuid,'NG','Nigeria'),
 ('01a20dd7-10a3-720c-9fe9-c87b1731c1c4'::uuid,'01a20dd7-10a3-720c-9fe9-c87b1731c1c4'::uuid,'JP','Japan'),
 ('01a211ff-227f-70c7-9302-5d7f83389d0c'::uuid,'01a211ff-227f-70c7-9302-5d7f83389d0c'::uuid,'KP','North Korea U23'),
 ('01a20db2-9f7c-73d5-8498-9ffbfb6a3fda'::uuid,'01a20db2-9f7c-73d5-8498-9ffbfb6a3fda'::uuid,'DE','Germany (W)'),
 ('01a20d2a-bd44-75d1-af43-5165a3cf1231'::uuid,'01a20d2a-bd44-75d1-af43-5165a3cf1231'::uuid,'DE','Germany U17'),
 ('01a20d2a-bbde-71a0-8780-521842bc6a9a'::uuid,'01a20d2a-bbde-71a0-8780-521842bc6a9a'::uuid,'MA','Morocco U17'),
 ('01a20d2a-ba8e-75df-8e25-b46d52ac2363'::uuid,'01a20d2a-ba8e-75df-8e25-b46d52ac2363'::uuid,'AR','Argentina U17'),
 ('01a2304d-99cb-72e9-83c9-5504229253ca'::uuid,'01a2304d-99cb-72e9-83c9-5504229253ca'::uuid,'IE','Republic of Ireland (W)'),
 ('01a20d25-f9b6-75b6-b9c4-3a8c77fb1d8f'::uuid,'01a20d25-f9b6-75b6-b9c4-3a8c77fb1d8f'::uuid,'ES','Spain U17'),
 ('01a20d25-f87e-76eb-a955-214108676854'::uuid,'01a20d25-f87e-76eb-a955-214108676854'::uuid,'MX','Mexico U17'),
 ('01a20d25-f747-7022-a1d9-eebe7450842b'::uuid,'01a20d25-f747-7022-a1d9-eebe7450842b'::uuid,'FR','France U17'),
 ('01a20dbc-8882-76fe-a9ce-e86218f8e6dc'::uuid,'01a20dbc-8882-76fe-a9ce-e86218f8e6dc'::uuid,'DK','Denmark (W)'),
 ('01a20dcf-73ac-7589-b327-c8ab0ac715fa'::uuid,'01a20dcf-73ac-7589-b327-c8ab0ac715fa'::uuid,'LV','Latvia (W)'),
 ('01a20d3f-dd5e-7783-865c-d63d40c1481c'::uuid,'01a20d3f-dd5e-7783-865c-d63d40c1481c'::uuid,'WS','Samoa U17'),
 ('01a20d3f-debe-77c5-b4d2-ebc8e1fd36a4'::uuid,'01a20d3f-debe-77c5-b4d2-ebc8e1fd36a4'::uuid,'AU','Australia U17'),
 ('01a20d3f-e02d-7499-9582-7f12406be901'::uuid,'01a20d3f-e02d-7499-9582-7f12406be901'::uuid,'CL','Chile U17'),
 ('01a20d49-c908-75f0-a67e-6242c28acc06'::uuid,'01a20d49-c908-75f0-a67e-6242c28acc06'::uuid,'NO','Norway U17'),
 ('01a20d49-ca53-7507-8ec4-19aa0daa9cf8'::uuid,'01a20d49-ca53-7507-8ec4-19aa0daa9cf8'::uuid,'CA','Canada U17'),
 ('01a20d49-cb94-75f9-85fc-7b60940d7069'::uuid,'01a20d49-cb94-75f9-85fc-7b60940d7069'::uuid,'ZM','Zambia U17'),
 ('01a20d4f-4ccb-76a5-90ce-230d1965191c'::uuid,'01a20d4f-4ccb-76a5-90ce-230d1965191c'::uuid,'NZ','New Zealand U17'),
 ('01a21207-2222-70ac-9ac0-99c9313196c9'::uuid,'01a21207-2222-70ac-9ac0-99c9313196c9'::uuid,'IR','Iran U23'),
 ('01a21207-2cae-70b8-bcef-217985662a62'::uuid,'01a21207-2cae-70b8-bcef-217985662a62'::uuid,'KG','Kyrgyzstan U23'),
 ('01a21207-2e31-77a6-af9b-5c616f58c0a4'::uuid,'01a21207-2e31-77a6-af9b-5c616f58c0a4'::uuid,'HK','Hong Kong U23'),
 ('01a20c41-a719-713d-9a43-5df6d420d79a'::uuid,'01a20c41-a719-713d-9a43-5df6d420d79a'::uuid,'UA','Ukraine U19 W'),
 ('01a20c41-a869-7436-bb2c-7132cda723b4'::uuid,'01a20c41-a869-7436-bb2c-7132cda723b4'::uuid,'LT','Lithuania U19 W'),
 ('01a20c41-a9e7-75fe-aca7-2b81c464762a'::uuid,'01a20c41-a9e7-75fe-aca7-2b81c464762a'::uuid,'FO','Faroe Islands U19 W'),
 ('01a220db-383d-75ed-92da-e7bf662ce32e'::uuid,'01a220db-383d-75ed-92da-e7bf662ce32e'::uuid,'GB-NIR','Northern Ireland U19 W'),
 ('01a220db-39d4-7298-b99c-1bc7c4b75b42'::uuid,'01a220db-39d4-7298-b99c-1bc7c4b75b42'::uuid,'FR','France Women U19'),
 ('01a220db-3b60-7615-8695-b0bd3339d81d'::uuid,'01a220db-3b60-7615-8695-b0bd3339d81d'::uuid,'DE','Germany U19 W'),
 ('01a220db-3e8f-772e-9f4a-09ab3282cf8b'::uuid,'01a220db-3e8f-772e-9f4a-09ab3282cf8b'::uuid,'BE','Belgium Women U19'),
 ('01a220db-4c7c-7466-bc12-2b03aa7e9485'::uuid,'01a220db-4c7c-7466-bc12-2b03aa7e9485'::uuid,'NO','Norway U19 W'),
 ('01a220db-4eaf-76ff-a2ef-14d89656959f'::uuid,'01a220db-4eaf-76ff-a2ef-14d89656959f'::uuid,'AT','Austria Women U19'),
 ('01a220db-50f8-716e-8192-ee2d5f4180f5'::uuid,'01a220db-50f8-716e-8192-ee2d5f4180f5'::uuid,'IS','Iceland Women U19'),
 ('01a220db-5317-70b5-b4e2-f9f0a04c877d'::uuid,'01a220db-5317-70b5-b4e2-f9f0a04c877d'::uuid,'GB-SCT','Scotland U19 W'),
 ('01a220db-5541-7692-b204-7ea82c7bc3d0'::uuid,'01a220db-5541-7692-b204-7ea82c7bc3d0'::uuid,'BY','Belarus Women U19'),
 ('01a21bb4-6f5c-74f8-8a9c-182b18826c42'::uuid,'01a21bb4-6f5c-74f8-8a9c-182b18826c42'::uuid,'BY','Belarus Women U17'),
 ('01a21bb4-742d-7700-9e6f-b34c57f59434'::uuid,'01a21bb4-742d-7700-9e6f-b34c57f59434'::uuid,'HU','Hungary Women U17'),
 ('01a2168d-da06-75e9-b5f6-d66bb55fe8b0'::uuid,'01a2168d-da06-75e9-b5f6-d66bb55fe8b0'::uuid,'RS','Serbia Women U19'),
 ('01a2168d-de56-7243-9105-36993ba89861'::uuid,'01a2168d-de56-7243-9105-36993ba89861'::uuid,'AZ','Azerbaijan Women U19'),
 ('01a22601-cfd6-740d-bdf5-04bf46780a7c'::uuid,'01a22601-cfd6-740d-bdf5-04bf46780a7c'::uuid,'SE','Sweden U19 W'),
 ('01a22601-d1e5-70df-a518-852cb37dd968'::uuid,'01a22601-d1e5-70df-a518-852cb37dd968'::uuid,'TR','Turkiye Women U19'),
 ('01a22601-d5f8-7464-808e-15b72b1c0063'::uuid,'01a22601-d5f8-7464-808e-15b72b1c0063'::uuid,'EE','Estonia U19 W'),
 ('01a21bb4-81c0-7320-b06b-c07653581611'::uuid,'01a21bb4-81c0-7320-b06b-c07653581611'::uuid,'SK','Slovakia Women U19'),
 ('01a21bb4-83df-7411-9ae3-6b4648c22cc0'::uuid,'01a21bb4-83df-7411-9ae3-6b4648c22cc0'::uuid,'PL','Poland U19 W'),
 ('01a21bb4-85d8-7028-814f-90ca5012facf'::uuid,'01a21bb4-85d8-7028-814f-90ca5012facf'::uuid,'GR','Greece U19 W'),
 ('01a21bc2-019a-7023-8abc-25c46dfaa9e9'::uuid,'01a21bc2-019a-7023-8abc-25c46dfaa9e9'::uuid,'IT','Italy U19 W'),
 ('01a21bc2-03c9-7738-ab4a-0565e180a2e5'::uuid,'01a21bc2-03c9-7738-ab4a-0565e180a2e5'::uuid,'IL','Israel U19 W'),
 ('01a21bb4-8a21-7178-80b1-9e0af4008761'::uuid,'01a21bb4-8a21-7178-80b1-9e0af4008761'::uuid,'AL','Albania Women U19'),
 ('01a21bb4-8c5e-7130-9905-f95478c5fc17'::uuid,'01a21bb4-8c5e-7130-9905-f95478c5fc17'::uuid,'CY','Cyprus Women U19'),
 ('01a21bb4-9015-7253-a2d8-e134d6bdbc0d'::uuid,'01a21bb4-9015-7253-a2d8-e134d6bdbc0d'::uuid,'LV','Latvia Women U19'),
 ('01a20db2-7efc-7218-a502-c554f1ff34fb'::uuid,'01a20db2-7efc-7218-a502-c554f1ff34fb'::uuid,'RS','Serbia (W)'),
 ('01a20db2-8969-7615-815c-ace1c4b4607a'::uuid,'01a20db2-8969-7615-815c-ace1c4b4607a'::uuid,'HU','Hungary (W)'),
 ('01a20dd7-0d36-75bd-98cd-cc1951c479fc'::uuid,'01a20dd7-0d36-75bd-98cd-cc1951c479fc'::uuid,'MT','Malta'),
 ('01a1fc05-549e-73f6-a4de-9318166517c5'::uuid,'01a1fc05-549e-73f6-a4de-9318166517c5'::uuid,'FR','France (W)'),
 ('01a244e8-92e8-765d-9cc2-469c22f34ea8'::uuid,'01a244e8-92e8-765d-9cc2-469c22f34ea8'::uuid,'SR','Suriname'),
 ('01a244e8-94f1-74c9-9613-0ad5e94ca376'::uuid,'01a244e8-94f1-74c9-9613-0ad5e94ca376'::uuid,'AW','Aruba'),
 ('01a1fc05-82d2-7343-a2a8-223ba6d22592'::uuid,'01a1fc05-82d2-7343-a2a8-223ba6d22592'::uuid,'TW','Chinese Taipei (W)'),
 ('01a1fc05-8369-7244-afb8-9382d450cb01'::uuid,'01a1fc05-8369-7244-afb8-9382d450cb01'::uuid,'EC','Ecuador (W)'),
 ('01a220da-f5b2-724e-bd9a-05605e5f7497'::uuid,'01a220da-f5b2-724e-bd9a-05605e5f7497'::uuid,'EE','Estonia W'),
 ('01a1fc05-5626-710a-97f4-0d76b8a0944a'::uuid,'01a1fc05-5626-710a-97f4-0d76b8a0944a'::uuid,'CR','Costa Rica (W)'),
 ('01a20dcf-8060-7441-bdfb-e4368d774029'::uuid,'01a20dcf-8060-7441-bdfb-e4368d774029'::uuid,'AM','Armenia'),
 ('01a20db2-90db-75ec-a3a0-90bacae60fe2'::uuid,'01a20db2-90db-75ec-a3a0-90bacae60fe2'::uuid,'RO','Romania (W)'),
 ('01a20db2-8820-70cb-846e-216c30d1b5f2'::uuid,'01a20db2-8820-70cb-846e-216c30d1b5f2'::uuid,'HR','Croatia (W)'),
 ('01a20db2-858f-73b6-a61c-a92349cb9316'::uuid,'01a20db2-858f-73b6-a61c-a92349cb9316'::uuid,'BY','Belarus (W)'),
 ('01a20db2-8039-70e7-b4ce-3addac03869d'::uuid,'01a20db2-8039-70e7-b4ce-3addac03869d'::uuid,'CZ','Czechia (W)'),
 ('01a20db2-7dbd-77ac-8e00-238fffd9e720'::uuid,'01a20db2-7dbd-77ac-8e00-238fffd9e720'::uuid,'KZ','Kazakhstan (W)'),
 ('01a20db2-79c2-70c8-9e81-ce4fd9268f71'::uuid,'01a20db2-79c2-70c8-9e81-ce4fd9268f71'::uuid,'SK','Slovakia (W)'),
 ('01a21bc1-c903-70e1-b1fd-8877246439fe'::uuid,'01a21bc1-c903-70e1-b1fd-8877246439fe'::uuid,'CY','Cyprus'),
 ('01a2305b-25d8-72b3-972a-232e9d09b4b9'::uuid,'01a2305b-25d8-72b3-972a-232e9d09b4b9'::uuid,'HK','Hong Kong'),
 ('01a22601-d3ea-71c2-ac65-85ebe34ad502'::uuid,'01a22601-d3ea-71c2-ac65-85ebe34ad502'::uuid,'HU','Hungary Women U19'),
 ('01a220db-5751-711b-9ffc-c26064f33d12'::uuid,'01a220db-5751-711b-9ffc-c26064f33d12'::uuid,'SI','Slovenia Women U19'),
 ('01a220db-4a0a-7792-92f4-d692bbf66394'::uuid,'01a220db-4a0a-7792-92f4-d692bbf66394'::uuid,'NL','Netherlands U19 W'),
 ('01a201f5-0efe-7078-be93-84c0cabc485f'::uuid,'01a201f5-0efe-7078-be93-84c0cabc485f'::uuid,'EC','Ecuador U17'),
 ('01a21319-37b1-70bc-bd72-04f27fd6bbd5'::uuid,'01a21319-37b1-70bc-bd72-04f27fd6bbd5'::uuid,'CV','Cape Verde'),
 ('01a23575-006e-71a4-a755-484f136fae90'::uuid,'01a23575-006e-71a4-a755-484f136fae90'::uuid,'AZ','Azerbaijan Women'),
 ('01a1fc05-5f5d-7431-850b-bab0ab7fe524'::uuid,'01a1fc05-5f5d-7431-850b-bab0ab7fe524'::uuid,'PA','Panama (W)'),
 ('01a1fa13-e257-724f-9522-eae312f68b18'::uuid,'01a1fa13-e257-724f-9522-eae312f68b18'::uuid,'KG','Kyrgyz Republic'),
 ('01a1fb4c-f6bc-70c2-856b-9b3cebf61242'::uuid,'01a1fb4c-f6bc-70c2-856b-9b3cebf61242'::uuid,'US','USA U21'),
 ('01a20dd7-0f38-759a-938d-f03e487260b4'::uuid,'01a20dd7-0f38-759a-938d-f03e487260b4'::uuid,'BA','Bosnia-Herzegovina'),
 ('01a21243-69ef-7064-b511-db19e4feda1e'::uuid,'01a21243-69ef-7064-b511-db19e4feda1e'::uuid,'NC','New Caledonia U20 (W)'),
 ('01a211f7-fe86-75e3-a3ca-023d9c7213c0'::uuid,'01a211f7-fe86-75e3-a3ca-023d9c7213c0'::uuid,'KP','North Korea U20 (W)'),
 ('01a21213-52c2-775a-8432-22ce87aaf2db'::uuid,'01a21213-52c2-775a-8432-22ce87aaf2db'::uuid,'NG','Nigeria U20 (W)'),
 ('01a22601-d9f6-7525-ae73-8b63ed387cdc'::uuid,'01a22601-d9f6-7525-ae73-8b63ed387cdc'::uuid,'LU','Luxembourg U19'),
 ('01a2121e-72fa-73e6-ab38-2b835bda2870'::uuid,'01a2121e-72fa-73e6-ab38-2b835bda2870'::uuid,'BR','Brazil U20 (W)'),
 ('01a21231-34db-77ba-9595-64a5927be170'::uuid,'01a21231-34db-77ba-9595-64a5927be170'::uuid,'JP','Japan U20 (W)'),
 ('01a21234-f35e-71fb-afbf-511fbfffc1cf'::uuid,'01a21234-f35e-71fb-afbf-511fbfffc1cf'::uuid,'AR','Argentina U20 (W)'),
 ('01a25ff5-4bf9-752d-aa5c-d33987593656'::uuid,'01a25ff5-4bf9-752d-aa5c-d33987593656'::uuid,'NZ','New Zealand');

-- csak a még XX országú sorok
CREATE TEMP TABLE live ON COMMIT DROP AS
SELECT t.team_id, t.entity_id, t.to_cc, t.team_name, c.id AS to_country_id
  FROM target t
  JOIN core.team tm ON tm.id = t.team_id
  JOIN core.country cur ON cur.id = tm.country_id AND cur.code = 'XX'
  JOIN core.country c ON c.code = t.to_cc;

SELECT count(*) AS cel_csapat FROM live;

WITH old AS (
  SELECT x.id, to_jsonb(x) AS old_row FROM core.team x WHERE x.id IN (SELECT team_id FROM live)
), upd AS (
  UPDATE core.team x SET country_id = l.to_country_id
    FROM old o JOIN live l ON l.team_id = o.id
   WHERE x.id = o.id
   RETURNING x.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction', 'team', u.id,
       jsonb_build_object('policy', 'national-team-country-2026-12-16',
         'to_cc', l.to_cc, 'evidence', 'nemzeti válogatott / korosztályos vagy női válogatott: a név országkódja (' || l.to_cc || ')',
         'old_row', o.old_row), now()
  FROM upd u JOIN old o ON o.id = u.id JOIN live l ON l.team_id = u.id;

WITH old AS (
  SELECT e.id, to_jsonb(e) AS old_row FROM core.entity e WHERE e.id IN (SELECT DISTINCT entity_id FROM live)
), upd AS (
  UPDATE core.entity e SET country_id = l.to_country_id
    FROM old o JOIN (SELECT DISTINCT ON (entity_id) entity_id, to_country_id, to_cc FROM live ORDER BY entity_id) l ON l.entity_id = o.id
   WHERE e.id = o.id
   RETURNING e.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'entity_country_correction', 'entity', u.id,
       jsonb_build_object('policy', 'national-team-country-2026-12-16',
         'to_cc', l.to_cc, 'evidence', 'válogatott csapat-sor ország-pótlása (national-team-country-2026-12-16)',
         'old_row', o.old_row), now()
  FROM upd u JOIN old o ON o.id = u.id
  JOIN (SELECT DISTINCT ON (entity_id) entity_id, to_country_id, to_cc FROM live ORDER BY entity_id) l ON l.entity_id = u.id;

SELECT count(*) AS audit_team FROM ops.audit_event WHERE action='team_country_correction' AND detail->>'policy'='national-team-country-2026-12-16';
SELECT count(*) AS audit_entity FROM ops.audit_event WHERE action='entity_country_correction' AND detail->>'policy'='national-team-country-2026-12-16';

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
