-- 2026-12-24 — Az elmúlt hét (12-18..12-21) 3 lejárt `scheduled` sorának
-- státuszjavítása: 2 dokumentáltan elhalasztott meccs `postponed`, 1 cross-day
-- duplikátum `canceled` + `duplicate_placeholder`.
-- Policy: stale-week-2026-12-24-status-fix
--
-- BIZONYÍTÉK
--   * União de Leiria–Felgueiras 1932 (2026-12-20, Liga Portugal 2):
--     a klub hivatalos közleménye szerint elhalasztva (2027-02-10-re):
--     https://www.uniaodeleiria.pt/adiado-jogo-uniao-de-leiria-vs-fc-felgueiras/
--     + https://www.fotmob.com/en-GB/matches/uniao-de-leiria-vs-felgueiras-1932/1htv3agc
--   * East Bengal FC–Northeast United FC (2026-12-21, Indian Super League):
--     Postponed: https://www.sofascore.com/football/match/northeast-united-fc-east-bengal-fc/fnqscRub
--     + https://www.lvscore.com/football/match/east-bengal-fc-northeast-united-fc-06mjy1q7
--     + https://oddspedia.com/football/east-bengal-northeast-united-fc-148133
--   * Kasetsart–Muang Thong United (2026-12-21, Thai League 2): a kanonikus
--     meccs 2026-12-20-án exact finished 3:2 (Muang Thong United–Kasetsart,
--     01a298c1-d8e4-7260-8603-e1aec85cfb22), a 12-21-i tükrözött exact
--     `scheduled` sor ugyanannak a meccsnek a hibás napú placeholder-e.
--
-- HATÓKÖR
--   core.match.status: 2 sor scheduled -> postponed, 1 sor scheduled -> canceled
--     (+ duplicate_placeholder=true); minden sorhoz ops.audit_event `old_row`.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/corrections-2026-12-24-stale-week-status-fix.sql
--   Íráshoz: ugyanez -v apply=true
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-24-stale-week-status-fix.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
SET LOCAL search_path = public, core, ops;

CREATE TEMP TABLE status_fix ON COMMIT DROP AS
SELECT m.id,
       'postponed'::text AS new_status,
       false AS new_placeholder,
       'Hivatalosan elhalasztva: https://www.uniaodeleiria.pt/adiado-jogo-uniao-de-leiria-vs-fc-felgueiras/ + https://www.fotmob.com/en-GB/matches/uniao-de-leiria-vs-felgueiras-1932/1htv3agc'::text AS evidence
  FROM core.match m
 WHERE m.id = '01a24c21-9c94-77c0-b23d-6628b585f5cf'::uuid
   AND m.status = 'scheduled'
UNION ALL
SELECT m.id, 'postponed'::text, false,
       'Elhalasztva: https://www.sofascore.com/football/match/northeast-united-fc-east-bengal-fc/fnqscRub + https://www.lvscore.com/football/match/east-bengal-fc-northeast-united-fc-06mjy1q7'
  FROM core.match m
 WHERE m.id = '01a2557f-2ba0-71b0-809e-32048a7f3af3'::uuid
   AND m.status = 'scheduled'
UNION ALL
SELECT m.id, 'canceled'::text, true,
       'Cross-day duplikátum: a valódi meccs 2026-12-20-án exact finished 3:2 (Muang Thong United–Kasetsart, 01a298c1-d8e4-7260-8603-e1aec85cfb22, Thai League 2)'
  FROM core.match m
 WHERE m.id = '01a24b7f-a6d6-7169-8ada-b6d88c41766d'::uuid
   AND m.status = 'scheduled';

\echo '== CÉL =='
SELECT f.id, f.new_status, f.new_placeholder, he.canonical_name home, ae.canonical_name away
  FROM status_fix f
  JOIN core.match m ON m.id = f.id
  JOIN core.team ht ON ht.id = m.home_team_id JOIN core.entity he ON he.id = ht.entity_id
  JOIN core.team at ON at.id = m.away_team_id JOIN core.entity ae ON ae.id = at.entity_id
 ORDER BY 1;

DO $$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM status_fix;
  IF n <> 3 AND NOT EXISTS (
    SELECT 1 FROM ops.audit_event WHERE detail->>'policy' = 'stale-week-2026-12-24-status-fix'
  ) THEN
    RAISE EXCEPTION 'előfeltétel: 3 cél sor helyett % található', n;
  END IF;
END $$;

\if :apply
WITH upd AS (
  UPDATE core.match m
     SET status = f.new_status,
         duplicate_placeholder = f.new_placeholder,
         updated_at = now()
    FROM status_fix f
   WHERE m.id = f.id
  RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli',
       CASE WHEN f.new_status = 'canceled' THEN 'duplicate_fixture_cancel' ELSE 'match_status_fix' END,
       'match', u.id,
       jsonb_build_object(
         'policy', 'stale-week-2026-12-24-status-fix',
         'reason', f.evidence,
         'old_status', 'scheduled',
         'new_status', f.new_status,
         'winner_id', CASE WHEN f.new_status = 'canceled' THEN '01a298c1-d8e4-7260-8603-e1aec85cfb22'::text ELSE NULL END,
         'old_row', to_jsonb(m)),
       now()
  FROM status_fix f
  JOIN upd u ON u.id = f.id
  JOIN core.match m ON m.id = f.id;
\else
\echo 'DRY-RUN: nincs írás, ROLLBACK';
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT m.id, m.status, m.duplicate_placeholder FROM core.match m JOIN status_fix f ON f.id=m.id ORDER BY 1;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
