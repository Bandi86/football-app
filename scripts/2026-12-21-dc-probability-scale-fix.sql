-- 2026-12-21 — a dc (kétesély) valószínűségek visszaállítása 2-es összegre.
--
-- Ok: a `prediction_fit.rs` kalibrálás utáni normalizálása a dc-t is 1-re
-- normálta, ezért a tárolt dc sorok fele akkorák, mint a modell kimenete
-- (a kiválasztások nem kizáróak, összegük 2). Az író javítva; ez a script a
-- MÁR TÁROLT sorokat állítja vissza, mert a `prediction-fit` csak jövőbeli
-- meccsre ír.
--
-- Futtatás (dev DB):
--   set -a && . ./.env && set +a
--   psql "$DATABASE_URL" -f scripts/2026-12-21-dc-probability-scale-fix.sql
--   psql "$DATABASE_URL" -v apply=1 -f scripts/2026-12-21-dc-probability-scale-fix.sql
--
-- Visszaállítás: ugyanez a script `-v apply=1 -v scale=0.5` kapcsolóval.
-- Őr: csak olyan meccs dc sorait érinti, amelyek összege jelenleg 1 (nem 2).

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
\if :{?scale}
\else
  \set scale 2.0
\endif

BEGIN;

CREATE TEMP TABLE dc_touched ON COMMIT DROP AS
SELECT p.id,
       p.probability AS old_probability,
       p.probability * :scale AS new_probability,
       p.fair_odds AS old_fair_odds,
       p.fair_odds / :scale AS new_fair_odds
  FROM analytics.prediction p
  JOIN core.match m ON m.id = p.match_id
 WHERE p.model_version = 'dixon-coles-eb-v2-temp-opp-rho'
   AND p.market = 'dc'
   AND (m.kickoff_at AT TIME ZONE 'UTC')::date BETWEEN '2026-12-18' AND '2026-12-21'
   AND p.as_of <= m.kickoff_at
   AND EXISTS (
        SELECT 1
          FROM analytics.prediction q
         WHERE q.match_id = p.match_id
           AND q.model_version = p.model_version
           AND q.market = 'dc'
         GROUP BY q.match_id
        HAVING abs(sum(q.probability) - 1.0) < 1e-6
   );

SELECT count(*) AS erintett_dc_sor FROM dc_touched;

\if :apply
  UPDATE analytics.prediction p
     SET probability = t.new_probability,
         fair_odds = t.new_fair_odds
    FROM dc_touched t
   WHERE p.id = t.id;
  COMMIT;
  SELECT 'dc sorok frissítve' AS eredmeny;
\else
  ROLLBACK;
  SELECT 'száraz futás — nincs írás (apply=1 a végrehajtáshoz)' AS eredmeny;
\endif
