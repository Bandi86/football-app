-- Kitti Labor — a scope formátuma: 'all' vagy 'market:<piac>'.
-- Visszaállítás: ALTER TABLE kitti_lab.run DROP CONSTRAINT run_scope_format_check;
ALTER TABLE kitti_lab.run
    ADD CONSTRAINT run_scope_format_check
        CHECK (scope = 'all' OR scope LIKE 'market:%');
