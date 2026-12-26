-- 2026-12-26 — ország-kód kanonikus őr: a forebet bulk import 2026-12-26-i
-- futása `GB-EN` (England) és `GB-NI` (Northern Ireland) néven párhuzamos
-- `core.country` sorokat hozott létre a kanonikus `GB-ENG` / `GB-NIR` mellé,
-- ami 18 duplikált angol/észak-ír versenyt és 46 duplikált csapatot okozott.
-- Az adatjavítás a `GB-EN` -> `GB-ENG`, `GB-NI` -> `GB-NIR` sorokat
-- összevonta; ez a migráció DB-szinten tiltja a nem kanonikus kódok újbóli
-- létrehozását (a domain `canonical_country_code` már leképezi őket).
--
-- Visszaállítás: ALTER TABLE core.country DROP CONSTRAINT country_code_canonical_check;

ALTER TABLE core.country
    ADD CONSTRAINT country_code_canonical_check
    CHECK (code NOT IN ('GB-EN', 'GB-NI'));
