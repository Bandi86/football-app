-- Kitti Labor — „5 Best of” stratégia (2026-12-24).
-- Napi szelvény: minden nap a 7 árazott piac jelöltjei közül az 1,50–2,00
-- közötti oddsú, kalibrált valószínűség szerint legjobb 5 külön meccs.
-- Lapos tét: 1 egység/szelvény; a core kitti_bot.* portfóliót nem érinti.
--
-- Visszaállítás: DROP TABLE IF EXISTS kitti_lab.best_of_leg,
--   kitti_lab.best_of_ticket, kitti_lab.best_of_run; (majd a migrációs sor).
CREATE TABLE IF NOT EXISTS kitti_lab.best_of_run (
    run_date DATE NOT NULL,
    model_version TEXT NOT NULL,
    date_from DATE NOT NULL,
    date_to DATE NOT NULL,
    markets TEXT[] NOT NULL,
    days INTEGER NOT NULL,
    no_ticket_days INTEGER NOT NULL,
    tickets INTEGER NOT NULL,
    won_tickets INTEGER NOT NULL,
    lost_tickets INTEGER NOT NULL,
    open_tickets INTEGER NOT NULL,
    tips INTEGER NOT NULL,
    tips_won INTEGER NOT NULL,
    tips_lost INTEGER NOT NULL,
    tips_void INTEGER NOT NULL,
    staked DOUBLE PRECISION NOT NULL,
    payout DOUBLE PRECISION NOT NULL,
    profit DOUBLE PRECISION NOT NULL,
    roi DOUBLE PRECISION NOT NULL,
    hit_rate DOUBLE PRECISION NOT NULL,
    ticket_hit_rate DOUBLE PRECISION NOT NULL,
    avg_odds DOUBLE PRECISION NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (run_date, model_version)
);

CREATE TABLE IF NOT EXISTS kitti_lab.best_of_ticket (
    id UUID PRIMARY KEY,
    model_version TEXT NOT NULL,
    match_date DATE NOT NULL,
    status TEXT NOT NULL CHECK (status IN ('no_ticket', 'open', 'won', 'lost')),
    candidates INTEGER NOT NULL,
    eligible_matches INTEGER NOT NULL,
    legs INTEGER NOT NULL CHECK (
        (status = 'no_ticket' AND legs = 0)
        OR (status <> 'no_ticket' AND legs = 5)
    ),
    combined_odds DOUBLE PRECISION,
    combined_probability DOUBLE PRECISION,
    won_legs INTEGER NOT NULL,
    lost_legs INTEGER NOT NULL,
    void_legs INTEGER NOT NULL,
    open_legs INTEGER NOT NULL,
    stake NUMERIC(14,4) NOT NULL DEFAULT 1 CHECK (stake = 1),
    payout DOUBLE PRECISION,
    profit DOUBLE PRECISION,
    computed_on DATE NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (model_version, match_date)
);

CREATE INDEX IF NOT EXISTS ix_kitti_lab_best_of_ticket_date
    ON kitti_lab.best_of_ticket (match_date DESC, model_version);

CREATE TABLE IF NOT EXISTS kitti_lab.best_of_leg (
    ticket_id UUID NOT NULL REFERENCES kitti_lab.best_of_ticket(id) ON DELETE CASCADE,
    rank SMALLINT NOT NULL CHECK (rank BETWEEN 1 AND 5),
    match_id UUID NOT NULL REFERENCES core.match(id) ON DELETE CASCADE,
    home TEXT NOT NULL,
    away TEXT NOT NULL,
    market TEXT NOT NULL,
    outcome TEXT NOT NULL,
    line DOUBLE PRECISION NOT NULL,
    odds DOUBLE PRECISION NOT NULL,
    model_probability DOUBLE PRECISION NOT NULL,
    probability DOUBLE PRECISION NOT NULL,
    edge DOUBLE PRECISION NOT NULL,
    result TEXT NOT NULL CHECK (result IN ('open', 'won', 'lost', 'void')),
    explanation TEXT NOT NULL,
    PRIMARY KEY (ticket_id, rank),
    UNIQUE (ticket_id, match_id)
);
