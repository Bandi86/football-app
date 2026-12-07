BEGIN;

-- S262: az ESPN adapter `scoreboard` és `summary` forráslinkjei eddig
-- kiestek: az adapter kiírta őket, de a fact.match_link check és a
-- repository upsert szűrője csak az öt eredeti kindet engedte. Ezért nem
-- volt URL a hiányzó eredményű meccsekhez. A két új kind csak link,
-- nem eredményforrás — az eredményt továbbra is auditált úton kell írni.

ALTER TABLE fact.match_link DROP CONSTRAINT IF EXISTS match_link_kind_check;
ALTER TABLE fact.match_link
    ADD CONSTRAINT match_link_kind_check
    CHECK (kind IN ('source', 'reference', 'standing', 'weather', 'other',
                    'summary', 'scoreboard'));

COMMIT;

-- Visszaállítás (külön, egyeztetett lépés):
--   ALTER TABLE fact.match_link DROP CONSTRAINT IF EXISTS match_link_kind_check;
--   ALTER TABLE fact.match_link ADD CONSTRAINT match_link_kind_check
--     CHECK (kind IN ('source','reference','standing','weather','other'));
--   majd a _sqlx_migrations 0044-es sorának törlése.
