-- 2026-12-20 — LNZ Cherkasy–Kharkiv (2026-11-01, UPL 2026/27) halasztott
-- mérkőzés: a dedupe után a v1-import 0-1 eredménye átkerült a postponed
-- sorra. A wiki (2026-12-14-i frissítés) és a research fm:5909198 is
-- postponed; az eredményt töröljük, a státusz postponed marad.
-- Policy: upl-lnz-kha-result-fix-2026-12-20
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM core.match WHERE id='01a20cd5-16d3-7385-8650-3da0a0c547f9' AND status='postponed') THEN
    RAISE EXCEPTION 'elofeltetel: a meccs nem postponed';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM core.match_result WHERE match_id='01a20cd5-16d3-7385-8650-3da0a0c547f9' AND home_ft=0 AND away_ft=1) THEN
    RAISE EXCEPTION 'elofeltetel: nem a vart 0-1 eredmeny van a soron';
  END IF;
END $$;
\if :apply
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
VALUES (gen_random_uuid(), 'cli', 'match_result_delete', 'match', '01a20cd5-16d3-7385-8650-3da0a0c547f9',
        jsonb_build_object('policy','upl-lnz-kha-result-fix-2026-12-20',
          'reason','halasztott meccs (LNZ-Kharkiv 2026-11-01) postponed; v1 0-1 eredmeny torlese',
          'old_result',(SELECT to_jsonb(r) FROM core.match_result r WHERE r.match_id='01a20cd5-16d3-7385-8650-3da0a0c547f9')), now());
DELETE FROM core.match_result WHERE match_id='01a20cd5-16d3-7385-8650-3da0a0c547f9';
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
