-- 2026-12-15: teljes latin betű-ékezet hajtás a fold_name kulcsban.
--
-- A korábbi translate-tábla hiányolta többek között a román ș/ț/ţ/ă és a
-- vietnámi/lett stb. ékezetes betűket. Emiatt a "CSM Reșița" / "CSM Reșita" /
-- "CSM Resita" nevek külön kulcsot kaptak, és a napi duplikátum-szűrő /
-- linker nem látta őket. Ez a migráció a Rust FOLD_MAP táblájával egyező
-- leképezést adja, majd újraépíti a fold_name kifejezés-indexeket.
CREATE OR REPLACE FUNCTION identity.fold_name(input text)
RETURNS text
LANGUAGE sql
IMMUTABLE
STRICT
PARALLEL SAFE
AS $$
    SELECT translate(
        translate(
            replace(
                lower(btrim(regexp_replace(input, '\s+', ' ', 'g'))),
                chr(775),
                ''
            ),
            'ßàáâãäåæçèéêëìíîïðñòóôõöøùúûüýþÿāăąćĉċčďđēĕėęěĝğġģĥħĩīĭįıĵķĸĺļľłńņňŋōŏőœŕŗřśŝşšţťŧũūŭůűųŵŷźżžſơưǎǐǒǔǖǘǚǜǟǡǧǩǫǭǰǵǹǻȁȃȅȇȉȋȍȏȑȓȕȗșțȟȧȩȫȭȯȱȳəḁḃḅḇḉḋḍḏḑḓḕḗḙḛḝḟḡḣḥḧḩḫḭḯḱḳḵḷḹḻḽḿṁṃṅṇṉṋṍṏṑṓṕṗṙṛṝṟṡṣṥṧṩṫṭṯṱṳṵṷṹṻṽṿẁẃẅẇẉẋẍẏẑẓẕẖẗẘẙạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ',
            'saaaaaaaceeeeiiiidnoooooouuuuytyaaaccccddeeeeegggghhiiiiijkkllllnnnnoooorrrsssstttuuuuuuwyzzzsouaiouuuuuaagkoojgnaaaeeiioorruusthaeooooyeabbbcdddddeeeeefghhhhhiikkkllllmmmnnnnoooopprrrrsssssttttuuuuuvvwwwwwxxyzzzhtwyaaaaaaaaaaaaeeeeeeeeiioooooooooooouuuuuuuyyyy'
        ),
        ' .''’-_&/(),:;',
        ''
    );
$$;

COMMENT ON FUNCTION identity.fold_name(text) IS
    '2026-12-15 (0046): teljes latin ékezet-hajtás, kisbetűs, whitespace és írásjel nélküli névkulcs — a Rust football_domain::identity::fold_name tükre.';

DROP INDEX IF EXISTS core.idx_entity_team_fold_name;
DROP INDEX IF EXISTS core.idx_team_fold_name;
DROP INDEX IF EXISTS identity.idx_alias_fold_name;

CREATE INDEX idx_entity_team_fold_name
    ON core.entity (identity.fold_name(canonical_name))
    WHERE kind = 'team';

CREATE INDEX idx_team_fold_name
    ON core.team (identity.fold_name(name));

CREATE INDEX idx_alias_fold_name
    ON identity.alias (identity.fold_name(alias));

-- Visszaállítás: a 0020_fold_punctuation.sql-ben definiált függvény és a fenti
-- három index újraépítése (a karaktertábla visszaállításával).
