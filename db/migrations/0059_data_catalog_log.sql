-- Teljes adatrendszer-naplózás (2026-12-24): ország / verseny / szezon
-- szintű napi katalógus- és hiány/tény-számlálók, hogy bármely liga vagy
-- ország adatállapota és változása utólag nyomon követhető legyen.
--
-- Visszaállítás: DROP TABLE IF EXISTS ops.data_catalog_log; (majd a 0059-es
-- migrációs sor törlése). Más tábla nem függ tőle.
CREATE TABLE IF NOT EXISTS ops.data_catalog_log (
    captured_day DATE NOT NULL DEFAULT ((now() AT TIME ZONE 'UTC')::date),
    captured_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    scope_kind TEXT NOT NULL CHECK (scope_kind IN ('country', 'competition', 'season')),
    scope_id UUID NOT NULL,
    country_code TEXT,
    country_name TEXT,
    competition_name TEXT,
    season_label TEXT,
    competitions BIGINT NOT NULL DEFAULT 0,
    seasons BIGINT NOT NULL DEFAULT 0,
    matches BIGINT NOT NULL DEFAULT 0,
    finished BIGINT NOT NULL DEFAULT 0,
    missing_result BIGINT NOT NULL DEFAULT 0,
    missing_kickoff BIGINT NOT NULL DEFAULT 0,
    date_only BIGINT NOT NULL DEFAULT 0,
    stale_scheduled BIGINT NOT NULL DEFAULT 0,
    withheld BIGINT NOT NULL DEFAULT 0,
    missing_odds BIGINT NOT NULL DEFAULT 0,
    missing_stats BIGINT NOT NULL DEFAULT 0,
    missing_team_stats BIGINT NOT NULL DEFAULT 0,
    missing_incidents BIGINT NOT NULL DEFAULT 0,
    duplicate_suspect BIGINT NOT NULL DEFAULT 0,
    sources TEXT[] NOT NULL DEFAULT '{}',
    policy_version TEXT NOT NULL DEFAULT 'data-catalog-1.0',
    PRIMARY KEY (captured_day, scope_kind, scope_id)
);

CREATE INDEX IF NOT EXISTS ix_data_catalog_log_scope_day
    ON ops.data_catalog_log (scope_kind, scope_id, captured_day DESC);
