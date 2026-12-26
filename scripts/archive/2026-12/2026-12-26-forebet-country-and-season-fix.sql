-- 2026-12-26 — a 09:00-i külső forebet bulk import által létrehozott párhuzamos
-- ország-sorok (GB-EN, GB-NI) összevonása a kanonikus GB-ENG / GB-NIR sorokba,
-- majd a 18 érintett angol/észak-ír verseny forebet-es calendar-year szezonjainak
-- (2024/2025/2026) átcímkézése brit szezoncímkékre (2023/24 ... 2026/27), hogy a
-- verseny-merge után a szezonok és a meccsek a kanonikus szezonokba kerüljenek.
--
-- Idempotens: csak akkor fut, ha a GB-EN / GB-NI ország-sor még létezik.
-- Visszaállás: scripts/archive/2026-12/rollback-2026-12-26-forebet-bulk-dup-repair.sql

BEGIN;

CREATE TABLE IF NOT EXISTS ops.backup_20261226_country_merge AS
SELECT id, code, name FROM core.country WHERE false;

CREATE TABLE IF NOT EXISTS ops.backup_20261226_entity_country AS
SELECT id, country_id FROM core.entity WHERE false;
CREATE TABLE IF NOT EXISTS ops.backup_20261226_competition_country AS
SELECT id, country_id FROM core.competition WHERE false;
CREATE TABLE IF NOT EXISTS ops.backup_20261226_team_country AS
SELECT id, country_id FROM core.team WHERE false;
CREATE TABLE IF NOT EXISTS ops.backup_20261226_match_season AS
SELECT id AS match_id, season_id FROM core.match WHERE false;
CREATE TABLE IF NOT EXISTS ops.backup_20261226_created_season AS
SELECT id FROM core.season WHERE false;

DO $$
DECLARE
    gben uuid;
    gbni uuid;
    gbeng uuid;
    gbnir uuid;
    n_ent int;
    n_comp int;
    n_team int;
    n_match int;
BEGIN
    SELECT id INTO gben FROM core.country WHERE code = 'GB-EN';
    SELECT id INTO gbni FROM core.country WHERE code = 'GB-NI';
    SELECT id INTO gbeng FROM core.country WHERE code = 'GB-ENG';
    SELECT id INTO gbnir FROM core.country WHERE code = 'GB-NIR';
    IF gben IS NULL AND gbni IS NULL THEN
        RAISE NOTICE 'GB-EN/GB-NI ország-sor már nincs; nincs teendő';
        RETURN;
    END IF;

    INSERT INTO ops.backup_20261226_country_merge (id, code, name)
    SELECT id, code, name FROM core.country WHERE id IN (gben, gbni);

    INSERT INTO ops.backup_20261226_entity_country (id, country_id)
    SELECT id, country_id FROM core.entity WHERE country_id IN (gben, gbni);
    UPDATE core.entity SET country_id = gbeng WHERE country_id = gben;
    UPDATE core.entity SET country_id = gbnir WHERE country_id = gbni;
    GET DIAGNOSTICS n_ent = ROW_COUNT;

    INSERT INTO ops.backup_20261226_competition_country (id, country_id)
    SELECT id, country_id FROM core.competition WHERE country_id IN (gben, gbni);
    UPDATE core.competition SET country_id = gbeng WHERE country_id = gben;
    UPDATE core.competition SET country_id = gbnir WHERE country_id = gbni;
    GET DIAGNOSTICS n_comp = ROW_COUNT;

    INSERT INTO ops.backup_20261226_team_country (id, country_id)
    SELECT id, country_id FROM core.team WHERE country_id IN (gben, gbni);
    UPDATE core.team SET country_id = gbeng WHERE country_id = gben;
    UPDATE core.team SET country_id = gbnir WHERE country_id = gbni;
    GET DIAGNOSTICS n_team = ROW_COUNT;

    DELETE FROM core.country WHERE id IN (gben, gbni);

    INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
    VALUES (gen_random_uuid(), 'cli', 'country_merge', 'country', gbeng,
            jsonb_build_object(
                'survivor_code', 'GB-ENG', 'duplicate_code', 'GB-EN',
                'survivor_id', gbeng, 'duplicate_id', gben,
                'entities_updated', n_ent, 'competitions_updated', n_comp,
                'teams_updated', n_team,
                'note', '2026-12-26 forebet bulk import párhuzamos ország-sora; GB-EN -> GB-ENG',
                'backup_table', 'ops.backup_20261226_*'));
    IF gbnir IS NOT NULL THEN
        INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
        VALUES (gen_random_uuid(), 'cli', 'country_merge', 'country', gbnir,
                jsonb_build_object(
                    'survivor_code', 'GB-NIR', 'duplicate_code', 'GB-NI',
                    'survivor_id', gbnir, 'duplicate_id', gbni,
                    'note', '2026-12-26 forebet bulk import párhuzamos ország-sora; GB-NI -> GB-NIR',
                    'backup_table', 'ops.backup_20261226_*'));
    END IF;

    -- A 18 érintett (GB-ENG / GB-NIR) forebet bulk verseny szezonjainak
    -- átcímkézése brit szezoncímkékre a meccsek kickoff-dátuma alapján.
    -- (Csak azokra a versenyekre, amelyeket a 09:00-i bulk import hozott létre.)
    CREATE TEMP TABLE tmp_relabel AS
    SELECT m.id AS match_id,
           m.season_id AS old_season_id,
           m.competition_id,
           CASE
               WHEN extract(month FROM (m.kickoff_at AT TIME ZONE 'UTC')) >= 7
               THEN to_char(extract(year FROM (m.kickoff_at AT TIME ZONE 'UTC'))::int, 'FM9999') || '/' ||
                    right('0' || ((extract(year FROM (m.kickoff_at AT TIME ZONE 'UTC'))::int + 1) % 100)::text, 2)
               ELSE to_char(extract(year FROM (m.kickoff_at AT TIME ZONE 'UTC'))::int - 1, 'FM9999') || '/' ||
                    right('0' || (extract(year FROM (m.kickoff_at AT TIME ZONE 'UTC'))::int % 100)::text, 2)
           END AS target_label
    FROM core.match m
    JOIN core.competition c ON c.id = m.competition_id
    JOIN core.entity e ON e.id = c.entity_id
    WHERE e.created_at >= '2026-12-26 09:00' AND e.created_at < '2026-12-26 09:10'
      AND c.country_id IN (gbeng, gbnir);

    INSERT INTO ops.backup_20261226_match_season (match_id, season_id)
    SELECT match_id, old_season_id FROM tmp_relabel;

    -- Hiányzó cél-szezonok létrehozása a bulk versenyeken.
    INSERT INTO core.season (id, competition_id, label)
    SELECT gen_random_uuid(), t.competition_id, t.target_label
    FROM (SELECT DISTINCT competition_id, target_label FROM tmp_relabel) t
    WHERE NOT EXISTS (
        SELECT 1 FROM core.season s
        WHERE s.competition_id = t.competition_id AND s.label = t.target_label
    );
    INSERT INTO ops.backup_20261226_created_season (id)
    SELECT s.id FROM core.season s
    JOIN core.competition c ON c.id = s.competition_id
    JOIN core.entity e ON e.id = c.entity_id
    WHERE e.created_at >= '2026-12-26 09:00' AND e.created_at < '2026-12-26 09:10'
      AND c.country_id IN (gbeng, gbnir)
      AND s.id NOT IN (SELECT s2.id FROM core.season s2
                       JOIN core.competition c2 ON c2.id = s2.competition_id
                       JOIN core.entity e2 ON e2.id = c2.entity_id
                       WHERE e2.created_at >= '2026-12-26 09:00' AND e2.created_at < '2026-12-26 09:10'
                         AND c2.country_id IN (gbeng, gbnir)
                         AND s2.label IN ('2024', '2025', '2026'));

    UPDATE core.match m
    SET season_id = s.id
    FROM tmp_relabel t
    JOIN core.season s ON s.competition_id = t.competition_id AND s.label = t.target_label
    WHERE m.id = t.match_id AND m.season_id <> s.id;
    GET DIAGNOSTICS n_match = ROW_COUNT;

    -- Az üressé vált calendar-year szezonok törlése (a bulk versenyeken).
    DELETE FROM core.season s
    WHERE s.competition_id IN (SELECT DISTINCT competition_id FROM tmp_relabel)
      AND s.label IN ('2024', '2025', '2026')
      AND NOT EXISTS (SELECT 1 FROM core.match m WHERE m.season_id = s.id)
      AND NOT EXISTS (SELECT 1 FROM core.standing st WHERE st.season_id = s.id)
      AND NOT EXISTS (SELECT 1 FROM fact.season_team_stats x WHERE x.season_id = s.id)
      AND NOT EXISTS (SELECT 1 FROM fact.season_player_stats x WHERE x.season_id = s.id);

    INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
    VALUES (gen_random_uuid(), 'cli', 'forebet_bulk_season_relabel', 'competition', gbeng,
            jsonb_build_object(
                'matches_relabeled', n_match,
                'script', '2026-12-26-forebet-country-and-season-fix.sql',
                'note', 'calendar-year bulk szezonok -> brit szezoncímkék a kanonikus verseny-merge előtt'));

    RAISE NOTICE 'country merge: entity %, competition %, team %; season relabel matches %',
        n_ent, n_comp, n_team, n_match;
END $$;

COMMIT;
