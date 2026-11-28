-- Kitti Bot: szelvény-témák (mixed / draw / btts_over / home_over) és
-- a kombinált piacok valószínűségi becslési módja.
ALTER TABLE kitti_bot.pick_slip
    ADD COLUMN IF NOT EXISTS theme TEXT NOT NULL DEFAULT 'mixed'
        CHECK (theme IN ('mixed', 'draw', 'btts_over', 'home_over'));
