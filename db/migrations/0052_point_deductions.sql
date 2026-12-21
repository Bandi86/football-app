-- 2026-12-21: pontlevonások modellje (szezononkénti, csapatonkénti levonás).
--
-- Miért: a tabella a lejátszott meccsekből számolt pontszámot mutatja, de
-- egyes versenyekben a liga/szövetség pontlevonást alkalmaz (pl. Championship
-- Southampton -4, Serie B Juve Stabia -4, Ligue 1 Marseille -1, Super League
-- Görögország Volos -3, Liga I CFR Cluj -11 és Petrolul -8). Ezeket eddig
-- sehol nem tároltuk, így a tabella pontszámai eltértek a hivatalostól.
--
-- Modell: a core.point_deduction sorai szezon + csapat páronként egy vagy több
-- indokot tartalmaznak, a levont pontok pozitív egészek. A tabella-lekérdezés
-- a levonásokat összegzi és a bruttó pontszámból kivonja; a sorrend a nettó
-- pontszám alapján történik. A tábla nem írja felül a meccseredményeket, és
-- nem módosítja a mérkőzések számát (played/wins/draws/losses változatlan).
--
-- Visszaállítási út: DROP TABLE core.point_deduction; (a migráció visszafelé
-- nem módosít más táblát; a 0052 előtti séma a DROP után visszaáll).

CREATE TABLE core.point_deduction (
    id uuid PRIMARY KEY,
    season_id uuid NOT NULL REFERENCES core.season(id) ON DELETE CASCADE,
    team_id uuid NOT NULL REFERENCES core.team(id) ON DELETE CASCADE,
    points integer NOT NULL CHECK (points > 0),
    reason text NOT NULL CHECK (length(btrim(reason)) > 0),
    source_url text,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (season_id, team_id, reason)
);

CREATE INDEX point_deduction_season_team_idx
    ON core.point_deduction (season_id, team_id);
