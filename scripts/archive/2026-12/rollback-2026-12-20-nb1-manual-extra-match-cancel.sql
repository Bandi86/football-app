-- 2026-12-20 — Rollback: az NB I kézi extra meccs leállításának visszavonása.
-- Policy: nb1-manual-extra-match-cancel-2026-12-20
-- Alapból dry-run; élesítés: -v apply=true. Idempotens.
--
-- Visszaállítja a core.match.status = 'finished' értéket és a core.match_result
-- sort az audit esemény old_result másolatából. Csak akkor ír, ha a meccs
-- jelenleg canceled és nincs eredmény-sora.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT a.subject_id AS match_id,
       a.detail->'old_result' AS old_result
  FROM ops.audit_event a
  JOIN core.match m ON m.id = a.subject_id
 WHERE a.action = 'match_cancel_manual_duplicate'
   AND a.subject_kind = 'match'
   AND a.detail->>'policy' = 'nb1-manual-extra-match-cancel-2026-12-20'
   AND a.subject_id = '01a1ed5a-eb50-77b9-8f29-3f212eef7179'::uuid
   AND m.status = 'canceled'
   AND NOT EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = m.id)
 ORDER BY a.created_at DESC
 LIMIT 1;

\echo '== ÖSSZESÍTŐ =='
SELECT count(*) AS visszaallitando_sor FROM target;

\if :apply
UPDATE core.match m
   SET status = 'finished',
       updated_at = now()
  FROM target t
 WHERE m.id = t.match_id;

INSERT INTO core.match_result
SELECT * FROM jsonb_populate_record(null::core.match_result, (SELECT old_result FROM target))
ON CONFLICT (match_id) DO NOTHING;

COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
