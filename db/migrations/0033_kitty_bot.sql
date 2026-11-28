-- Kitti Bot — teszt fogadórendszer (virtuális egységek, nincs valódi pénz).
CREATE SCHEMA IF NOT EXISTS kitti_bot;

CREATE TABLE IF NOT EXISTS kitti_bot.pick_day (
    date DATE PRIMARY KEY,
    status TEXT NOT NULL CHECK (status IN ('ready', 'no_bet', 'settled')),
    generated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    portfolio_before NUMERIC(14,2) NOT NULL,
    notes TEXT NOT NULL DEFAULT ''
);

CREATE TABLE IF NOT EXISTS kitti_bot.pick_slip (
    id UUID PRIMARY KEY,
    day_date DATE NOT NULL REFERENCES kitti_bot.pick_day(date) ON DELETE CASCADE,
    combined_odds DOUBLE PRECISION NOT NULL,
    combined_probability DOUBLE PRECISION NOT NULL,
    kelly_raw DOUBLE PRECISION NOT NULL,
    kelly_fraction DOUBLE PRECISION NOT NULL,
    stake NUMERIC(14,2) NOT NULL,
    rule_version TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'settled', 'void')),
    payout NUMERIC(14,2),
    settled_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS ix_kitty_slip_day ON kitti_bot.pick_slip(day_date);

CREATE TABLE IF NOT EXISTS kitti_bot.pick_leg (
    id UUID PRIMARY KEY,
    slip_id UUID NOT NULL REFERENCES kitti_bot.pick_slip(id) ON DELETE CASCADE,
    match_id UUID NOT NULL,
    home TEXT NOT NULL,
    away TEXT NOT NULL,
    market TEXT NOT NULL,
    outcome TEXT NOT NULL,
    line DOUBLE PRECISION NOT NULL DEFAULT 0,
    odds DOUBLE PRECISION NOT NULL,
    model_probability DOUBLE PRECISION NOT NULL,
    edge DOUBLE PRECISION NOT NULL,
    source_url TEXT NOT NULL,
    observed_at TIMESTAMPTZ NOT NULL,
    reason TEXT NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS ix_kitty_leg_slip ON kitti_bot.pick_leg(slip_id);

CREATE TABLE IF NOT EXISTS kitti_bot.settlement_leg (
    leg_id UUID PRIMARY KEY REFERENCES kitti_bot.pick_leg(id) ON DELETE CASCADE,
    correct BOOLEAN NOT NULL,
    explanation TEXT NOT NULL,
    settled_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS kitti_bot.ledger (
    id UUID PRIMARY KEY,
    date DATE NOT NULL UNIQUE,
    opening NUMERIC(14,2) NOT NULL,
    stake_total NUMERIC(14,2) NOT NULL,
    payout_total NUMERIC(14,2) NOT NULL,
    closing NUMERIC(14,2) NOT NULL,
    drawdown NUMERIC(8,5) NOT NULL,
    rule_version TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS kitti_bot.lesson (
    id UUID PRIMARY KEY,
    date DATE NOT NULL,
    scope TEXT NOT NULL,
    finding TEXT NOT NULL,
    evidence_url TEXT NOT NULL,
    next_action TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_kitty_lesson_date ON kitti_bot.lesson(date);
