-- 2026-12-16: tartós integritás-pillanatkép cache az ops-státuszhoz.
-- Az ops.status integritás-blokkja teljes táblás ellenőrzéseket tartalmaz
-- (16 M provenance sor, duplikátum-csoportok); hideg lemezzel ez 10-30 s.
-- A riportot JSON-ként tároljuk, az API a cache-ból azonnal válaszol, lejárat
-- után a háttérben frissül.
-- Visszaállítási út: DROP TABLE ops.integrity_cache;

CREATE TABLE IF NOT EXISTS ops.integrity_cache (
    id smallint PRIMARY KEY DEFAULT 1 CHECK (id = 1),
    report jsonb NOT NULL,
    computed_at timestamp with time zone NOT NULL
);
