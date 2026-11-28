-- Kitti Bot: kísérleti szelvények és rugalmas exponálás.
ALTER TABLE kitti_bot.pick_slip
    ADD COLUMN IF NOT EXISTS kind TEXT NOT NULL DEFAULT 'core'
        CHECK (kind IN ('core', 'experiment')),
    ADD COLUMN IF NOT EXISTS experiment_reason TEXT NOT NULL DEFAULT '';
