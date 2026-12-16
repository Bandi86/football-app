-- 2026-12-16: segédindex a játékos- és meccs-refek entitás szerinti
-- lekérdezéséhez (player detail, integrity, research link ellenőrzés).
-- Visszaállítási út: DROP INDEX identity.idx_source_entity_ref_entity;

CREATE INDEX IF NOT EXISTS idx_source_entity_ref_entity
    ON identity.source_entity_ref (entity_kind, entity_id)
    WHERE status = 'active';
