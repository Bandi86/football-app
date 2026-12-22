-- 2026-12-22: az entitás-név lookup indexe minden entitásfajtára.
--
-- Miért: a `entities_by_normalized_name` a nem-csapat fajtáknál (pl. referee)
-- a kanonikus név fold_name egyezésére nem tudott indexet használni, mert az
-- eddigi idx_entity_team_fold_name csak a `kind = 'team'` sorokra épült. Az új
-- index a kind + fold_name kulcsra szűkít, és eleve kihagyja az összevont
-- (merged_into_id nem NULL) entitásokat.
--
-- Visszaállítási út: DROP INDEX core.idx_entity_kind_fold_name_active;
-- (Csak olvasási teljesítményt ad, adatot nem módosít.)

BEGIN;

CREATE INDEX IF NOT EXISTS idx_entity_kind_fold_name_active
    ON core.entity (kind, identity.fold_name(canonical_name))
    WHERE merged_into_id IS NULL;

COMMIT;
