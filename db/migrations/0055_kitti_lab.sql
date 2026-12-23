-- Kitti Labor — napi mérés külön `kitti_lab` sémában (2026-12-23).
-- A core Kitti Bot portfóliójától (`kitti_bot.*`) független: nincs portfólió,
-- nincs Kelly-tét, csak lapos tét (1 egység/láb) és a karok napi eredménye.
CREATE SCHEMA IF NOT EXISTS kitti_lab;

CREATE TABLE IF NOT EXISTS kitti_lab.run (
    id UUID PRIMARY KEY,
    -- A helyi (Europe/Budapest) nap, amelyre a napi futtatás történt.
    run_date DATE NOT NULL UNIQUE,
    model_version TEXT NOT NULL,
    date_from DATE NOT NULL,
    date_to DATE NOT NULL,
    markets TEXT[] NOT NULL,
    samples INTEGER NOT NULL,
    matches INTEGER NOT NULL,
    -- Lapos tét: 1.0000 egység minden lábra (nincs Kelly, nincs portfólió).
    stake_unit NUMERIC(14,4) NOT NULL DEFAULT 1 CHECK (stake_unit = 1),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS kitti_lab.arm_result (
    run_id UUID NOT NULL REFERENCES kitti_lab.run(id) ON DELETE CASCADE,
    arm TEXT NOT NULL,
    description TEXT NOT NULL,
    bets INTEGER NOT NULL,
    matches INTEGER NOT NULL,
    excluded INTEGER NOT NULL,
    staked DOUBLE PRECISION NOT NULL,
    payout DOUBLE PRECISION NOT NULL,
    profit DOUBLE PRECISION NOT NULL,
    roi DOUBLE PRECISION NOT NULL,
    -- 2 fogadás alatt nincs értelmes CI: NULL, nem hamis nulla.
    roi_ci_low DOUBLE PRECISION,
    roi_ci_high DOUBLE PRECISION,
    hit_rate DOUBLE PRECISION NOT NULL,
    avg_odds DOUBLE PRECISION NOT NULL,
    avg_edge DOUBLE PRECISION NOT NULL,
    PRIMARY KEY (run_id, arm)
);

CREATE INDEX IF NOT EXISTS ix_kitti_lab_arm_result_arm ON kitti_lab.arm_result(arm);
