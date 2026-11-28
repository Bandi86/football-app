-- Kitti Bot: törölt/elhalasztott meccs = 1.00 odds (nem vesztes).
ALTER TABLE kitti_bot.settlement_leg
    ADD COLUMN IF NOT EXISTS result_kind TEXT NOT NULL DEFAULT 'graded'
        CHECK (result_kind IN ('graded', 'void'));

ALTER TABLE kitti_bot.pick_slip
    ADD COLUMN IF NOT EXISTS effective_odds DOUBLE PRECISION;
