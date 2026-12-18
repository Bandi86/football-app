-- 2026-12-18: "opponent_anchor" linkelési mód a statsinfo (és jövőbeli)
-- forrás-refekhez.
--
-- Miért: a statsinfo feed csapatnevet másképp írja, mint a v2 kanonikus név
-- (pl. „Sporting" vs „Sporting CP", „M'gladbach" vs „Borussia Mönchengladbach"),
-- ezért a szigorú (nem- és ország-kontextusú, pontos fold) névfeloldás
-- fail-closed módon kihagyja őket — mérve 1064 ilyen meccs egy 15 napos
-- ablakban. A feed viszont hozza a KICKOFF IDŐPONTOT (ms) és a két csapatnevet:
-- ha a kickoff másodpercre egyezik ÉS a hazai név fold-egyezős (vagy a
-- vendégé), a pár egyértelmű; a másik nevet csak "plausible" (token-prefix /
-- részhalmaz) szinten kell ellenőrizni, hogy az anchor ne kössön rossz párra.
--
-- Ez a method megkülönbözteti az ilyen, név-alapú bizonytalanságot hordozó
-- refeket a szigorú `exact_external_id`-tól: lekérdezéssel visszakereshető,
-- és a későbbi alias-felvétel után átminősíthető.
--
-- Visszaállítási út: a CHECK visszaállítása az eredeti 3 elemre (a
-- 'opponent_anchor' sorok törlése/átminősítése előtt).

ALTER TABLE identity.source_entity_ref
    DROP CONSTRAINT IF EXISTS source_entity_ref_method_check;

ALTER TABLE identity.source_entity_ref
    ADD CONSTRAINT source_entity_ref_method_check
    CHECK (method IN ('exact_external_id', 'manual_review', 'fixture_seed', 'opponent_anchor'));
