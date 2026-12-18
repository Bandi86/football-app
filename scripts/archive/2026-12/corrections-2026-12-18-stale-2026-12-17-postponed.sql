-- 2026-12-18 — 2026-12-17-i 5 lejárt, eredmény nélküli meccs halasztottá nyilvánítása.
-- Policy: stale-2026-12-17-postponed-2026-12-18
--
-- TÉNY (külső források, 2026-12-17/18)
--   A 2026-12-17-re ütemezett, de eredmény nélkül maradt 5 meccset későbbre
--   halasztották/mozgatták:
--   * Al-Zulfi–Al Okhdood (SA First Division, R16): postponed, új időpont
--     2026-12-22 15:15 UTC (saudimatches.com/first-division/rounds/16,
--     oddspedia.com, exa, StatsHub).
--   * Jeddah–Al Anwar (SA First Division, R16): postponed, új időpont
--     2026-12-22 18:25 UTC (oddspedia.com Postponed + rescheduled,
--     saudimatches.com/first-division/rounds/16).
--   * Aigle Moungo–Dynamo de Douala (Elite 1): 2026-12-21 hétfőre mozgatva
--     (camfoot.com 2026-12-15-i programcikk; oddspedia, forebet,
--     sporticos, sportytrader: postponed).
--   * Panthere FC–APEJES FC (Elite 1): 2026-12-20 vasárnapra mozgatva
--     (camfoot.com 2026-12-15-i programcikk; oddspedia naptár 2026-12-20
--     15:30).
--   * Victoria United–Stade Renard (Elite 1): 2026-12-20 vasárnapra mozgatva
--     (camfoot.com 2026-12-15-i programcikk; oddspedia naptár 2026-12-20
--     15:30).
--
-- PROBLÉMA
--   A research napi 2026-12-17 fájl (livescore) ezeket a sorokat még
--   'scheduled' státusszal hozta, ezért a DB-ben lejárt, eredmény nélküli
--   scheduled sorként maradtak (stale_no_result).
--
-- HATÓKÖR
--   core.match.status ('scheduled' -> 'postponed') az 5 sorra; az eredeti
--   kickoff_at érintetlen marad; az old_rows az auditba kerül.
--
-- IDEMPOTENCIA
--   A target csak a 'scheduled' státuszú, eredmény nélküli sorokat tartalmazza;
--   ismételt futás 0 sort ír.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/corrections-2026-12-18-stale-2026-12-17-postponed.sql
-- Íráshoz: ugyanez -v apply=true

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT v.id, v.label, v.reason
  FROM (VALUES
    ('01a26453-b789-7123-90f4-83059692d0e4'::uuid, 'Al-Zulfi–Al Okhdood',
     'SA First Division R16, 2026-12-17: postponed, új időpont 2026-12-22 15:15 UTC. Források: saudimatches.com/first-division/rounds/16, oddspedia.com, exa, StatsHub.'),
    ('01a26453-b7c8-7469-bde3-b3a1f846ada2'::uuid, 'Jeddah–Al Anwar',
     'SA First Division R16, 2026-12-17: postponed, új időpont 2026-12-22 18:25 UTC. Források: oddspedia.com (Postponed, rescheduled), saudimatches.com/first-division/rounds/16.'),
    ('01a282b4-ef52-77b0-a15b-a6761e4c04d1'::uuid, 'Aigle Moungo–Dynamo de Douala',
     'Elite 1, 2026-12-17: 2026-12-21 hétfőre mozgatva. Források: camfoot.com 2026-12-15-i programcikk, oddspedia.com, forebet.com, sporticos.com, sportytrader.com (postponed).'),
    ('01a282b4-f1aa-72c6-98b3-e12b1d8a7b05'::uuid, 'Panthere FC–APEJES FC',
     'Elite 1, 2026-12-17: 2026-12-20 vasárnapra mozgatva. Források: camfoot.com 2026-12-15-i programcikk, oddspedia.com naptár (2026-12-20 15:30).'),
    ('01a282b4-f478-75bf-b7f9-f7e1041b4f1f'::uuid, 'Victoria United–Stade Renard',
     'Elite 1, 2026-12-17: 2026-12-20 vasárnapra mozgatva. Források: camfoot.com 2026-12-15-i programcikk, oddspedia.com naptár (2026-12-20 15:30).')
  ) AS v(id, label, reason)
 WHERE EXISTS (
   SELECT 1 FROM core.match m
    WHERE m.id = v.id
      AND m.status = 'scheduled'
      AND NOT EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = m.id)
 );

SELECT count(*) AS cel FROM target;

CREATE TEMP TABLE old_match ON COMMIT DROP AS
SELECT m.id, to_jsonb(m) AS old_row
  FROM core.match m
 WHERE m.id IN (SELECT id FROM target);

UPDATE core.match m
   SET status = 'postponed', updated_at = now()
  FROM target t
 WHERE m.id = t.id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_status_fix', 'match', t.id,
       jsonb_build_object(
         'policy', 'stale-2026-12-17-postponed-2026-12-18',
         'old_status', 'scheduled',
         'new_status', 'postponed',
         'reason', t.reason,
         'old_row', o.old_row
       ),
       now()
  FROM target t
  JOIN old_match o ON o.id = t.id;

SELECT m.id, m.status, (SELECT count(*) FROM core.match_result r WHERE r.match_id = m.id) AS result_rows
  FROM core.match m
 WHERE m.id IN (SELECT id FROM target);

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
