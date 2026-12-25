-- Forebet audit utáni Postgres karbantartási csomag (2026-12-25)
-- 1. pont (ANALYZE, autovacuum, LZ4) és 2. pont (archiválás, DELETE, VACUUM FULL,
--    használatlan indexek) külön futott; itt a 3. pont strukturális elemei vannak.

-- BRIN indexek idősoros oszlopokra (nagyon kicsik, gyorsítják a tartománylekérdezéseket)
CREATE INDEX IF NOT EXISTS brin_match_kickoff ON core.match USING brin (kickoff_at) WITH (pages_per_range=32);
CREATE INDEX IF NOT EXISTS brin_observation_observed ON stage.observation USING brin (observed_at) WITH (pages_per_range=32);
CREATE INDEX IF NOT EXISTS brin_provenance_valid_from ON fact.provenance USING brin (valid_from) WITH (pages_per_range=32);

-- Napi gyors lekérdezési nézet a v2 API / uf-mcp számára (a 8 táblás join helyett)
CREATE MATERIALIZED VIEW IF NOT EXISTS analytics.mv_match_day AS
SELECT m.id AS match_id,
       date_trunc('day', m.kickoff_at AT TIME ZONE 'UTC')::date AS date_utc,
       m.kickoff_at, m.kickoff_precision, m.status,
       ht.name AS home, at.name AS away,
       c.name AS competition, co.name AS country,
       r.home_ft, r.away_ft, r.home_ht, r.away_ht
  FROM core.match m
  JOIN core.team ht ON ht.id=m.home_team_id
  JOIN core.team at ON at.id=m.away_team_id
  JOIN core.competition c ON c.id=m.competition_id
  LEFT JOIN core.country co ON co.id=c.country_id
  LEFT JOIN core.match_result r ON r.match_id=m.id
WITH DATA;

CREATE UNIQUE INDEX IF NOT EXISTS uq_mv_match_day ON analytics.mv_match_day(match_id);
CREATE INDEX IF NOT EXISTS idx_mv_match_day_date ON analytics.mv_match_day(date_utc);
-- Frissítés napi zárás után: REFRESH MATERIALIZED VIEW CONCURRENTLY analytics.mv_match_day;

-- Havi particionált karbantartási napló (minta a nagy táblák jövőbeli particionálásához)
CREATE TABLE IF NOT EXISTS ops.maintenance_audit_log (
  id bigserial, day date NOT NULL, action text NOT NULL, detail jsonb, created_at timestamptz DEFAULT now()
) PARTITION BY RANGE (day);

DO $$
DECLARE y int; m int;
BEGIN
  FOR y IN 2026..2027 LOOP
    FOR m IN 1..12 LOOP
      EXECUTE format(
        'CREATE TABLE IF NOT EXISTS ops.maintenance_audit_log_%s PARTITION OF ops.maintenance_audit_log FOR VALUES FROM (%L) TO (%L)',
        to_char(make_date(y,m,1),'YYYYMM'), make_date(y,m,1), make_date(y,m,1) + interval '1 month');
    END LOOP;
  END LOOP;
END $$;

-- Nagy táblák particionálásának terve (karbantartási ablakban, külső kulcsok miatt
-- fokozatosan: 1) új particionált tábla, 2) adatátköltöztetés, 3) FK átirányítás):
--   stage.observation      -> PARTITION BY RANGE (created_at), havi
--   fact.provenance        -> PARTITION BY RANGE (valid_from), éves
--   fact.odds_quote        -> PARTITION BY RANGE (captured_at), havi
--   core.match             -> PARTITION BY RANGE (kickoff_at), éves
