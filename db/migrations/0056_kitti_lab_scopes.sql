-- Kitti Labor — több modellverzió és piac-szűrt futások (2026-12-23).
-- Egy napon több futás lehet: modellverziónként egy 'all' (7 piac együtt) és
-- piaconként egy-egy 'market:<név>' futás, hogy a piacok ne keveredjenek.
ALTER TABLE kitti_lab.run
    ADD COLUMN IF NOT EXISTS scope TEXT NOT NULL DEFAULT 'all'
        CHECK (scope <> '');

ALTER TABLE kitti_lab.run
    DROP CONSTRAINT IF EXISTS run_run_date_key;

ALTER TABLE kitti_lab.run
    ADD CONSTRAINT run_run_date_model_version_scope_key
        UNIQUE (run_date, model_version, scope);
