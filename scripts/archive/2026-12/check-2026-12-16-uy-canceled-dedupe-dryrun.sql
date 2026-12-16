-- 2026-12-16 — Uruguay (Segunda División [UY]) canceled-duplikátum dedupe DRY-RUN
--
-- Cél: a canceled duplikátumok, amelyek MÉG a core.match-ben élnek.
-- Párosítás: azonos csapatpár (irányítatlan) + kickoff-eltérés <= 1 nap
--            (86400 s), NEM azonos napra szűkítve (a naphatáros párok is bejönnek).
-- Survivor: a finished sor (a legközelebbi kickoff; ha több van, a korábbi).
-- Duplikátum: a canceled sor.
--
-- CSAK OLVAS: minden írás a végén ROLLBACK; a script csak mér és számol.
-- Futtatás:  psql "$DATABASE_URL" -X -P pager=off -v ON_ERROR_STOP=1 \
--              -f scripts/archive/2026-12/check-2026-12-16-uy-canceled-dedupe-dryrun.sql

BEGIN;

CREATE TEMP TABLE uy_cand ON COMMIT DROP AS
WITH m AS (
    SELECT m.id, m.kickoff_at, m.status, m.season_id, m.home_team_id, m.away_team_id,
           least(m.home_team_id, m.away_team_id) AS t1,
           greatest(m.home_team_id, m.away_team_id) AS t2
      FROM core.match m
      JOIN core.competition c ON c.id = m.competition_id
      JOIN core.country cc ON cc.id = c.country_id AND cc.code = 'UY'
     WHERE c.name = 'Segunda División'
),
pairs AS (
    SELECT a.id AS dup_id,
           (SELECT b.id
              FROM m b
             WHERE b.id <> a.id
               AND b.t1 = a.t1 AND b.t2 = a.t2
               AND b.status = 'finished'
               AND abs(extract(epoch FROM (b.kickoff_at - a.kickoff_at))) <= 86400
             ORDER BY abs(extract(epoch FROM (b.kickoff_at - a.kickoff_at))),
                      b.kickoff_at, b.id
             LIMIT 1) AS surv_id,
           (SELECT count(*)
              FROM m b
             WHERE b.id <> a.id
               AND b.t1 = a.t1 AND b.t2 = a.t2
               AND b.status = 'finished'
               AND abs(extract(epoch FROM (b.kickoff_at - a.kickoff_at))) <= 86400) AS partners
      FROM m a
     WHERE a.status = 'canceled'
)
SELECT p.dup_id,
       d.kickoff_at AS dup_ko,
       d.status AS dup_status,
       sm.season_id AS dup_season_id,
       sd.label AS dup_season,
       p.surv_id,
       s.kickoff_at AS surv_ko,
       s.status AS surv_status,
       ss.label AS surv_season,
       h.name AS home,
       aw.name AS away,
       p.partners,
       round(abs(extract(epoch FROM (s.kickoff_at - d.kickoff_at))) / 3600.0, 1) AS elteres_ora,
       (s.kickoff_at::date - d.kickoff_at::date) AS utc_nap_elteres,
       ((s.kickoff_at AT TIME ZONE 'Europe/Budapest')::date
        - (d.kickoff_at AT TIME ZONE 'Europe/Budapest')::date) AS bpt_nap_elteres,
       (SELECT count(*) FROM ops.dedupe_archive x WHERE x.duplicate_id = p.dup_id) AS arch_dup,
       (SELECT count(*) FROM ops.dedupe_archive x WHERE x.survivor_id = p.dup_id) AS arch_dup_as_surv,
       (SELECT count(*) FROM ops.dedupe_archive x WHERE x.duplicate_id = p.surv_id) AS arch_surv_as_dup,
       EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = p.dup_id) AS dup_van_eredmeny,
       EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = p.surv_id) AS surv_van_eredmeny,
       (SELECT count(*) FROM fact.provenance x
         WHERE x.subject_kind = 'match' AND x.subject_id = p.dup_id) AS dup_provenance,
       (SELECT count(*) FROM ops.publish_gate x WHERE x.match_id = p.dup_id) AS dup_gate,
       (SELECT count(*) FROM fact.odds_snapshot x WHERE x.match_id = p.dup_id) AS dup_odds,
       (SELECT count(*) FROM fact.match_insight x WHERE x.match_id = p.dup_id) AS dup_insight,
       (SELECT count(*) FROM fact.match_stats x WHERE x.match_id = p.dup_id) AS dup_stats,
       (SELECT count(*) FROM core.match_result x WHERE x.match_id = p.dup_id) AS dup_result
  FROM pairs p
  JOIN m d ON d.id = p.dup_id
  LEFT JOIN m s ON s.id = p.surv_id
  LEFT JOIN core.match sm ON sm.id = p.dup_id
  LEFT JOIN core.team h ON h.id = sm.home_team_id
  LEFT JOIN core.team aw ON aw.id = sm.away_team_id
  LEFT JOIN core.season sd ON sd.id = sm.season_id
  LEFT JOIN core.season ss ON ss.id = s.season_id;

-- 0) Kiinduló állapot (írás előtt)
SELECT '0_kiindulo' AS szakasz,
       (SELECT count(*) FROM core.match) AS meccsszam,
       (SELECT count(*) FROM ops.dedupe_archive) AS archívum,
       (SELECT count(*) FROM core.match m
          JOIN core.competition c ON c.id = m.competition_id
         WHERE c.name = 'Segunda División'
           AND c.country_id = (SELECT id FROM core.country WHERE code = 'UY')) AS uy_meccs,
       (SELECT count(*) FROM uy_cand) AS uy_canceled_parral;

-- 1) Páronkénti verdikt
SELECT dup_id, to_char(dup_ko AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI') AS dup_ko_utc,
       dup_status, home, away, dup_season,
       surv_id, to_char(surv_ko AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI') AS surv_ko_utc,
       surv_status, surv_season,
       partners, elteres_ora, utc_nap_elteres, bpt_nap_elteres,
       arch_dup, dup_van_eredmeny, surv_van_eredmeny,
       dup_provenance, dup_gate, dup_odds, dup_insight, dup_stats, dup_result,
       CASE
         WHEN arch_dup > 0 THEN 'MAR_ARCHIVALT (nem javasolt: már van archív sora)'
         WHEN surv_id IS NULL THEN 'SKIP (nincs finished pár)'
         WHEN partners > 1 THEN 'AMBIGU (több finished pár <=1 napon belül)'
         WHEN arch_surv_as_dup > 0 THEN 'SKIP (a survivor maga archív duplikátum)'
         ELSE 'MERGE (dry-run: archív + a canceled sor törlése)'
       END AS verdikt
  FROM uy_cand
 ORDER BY dup_ko;

-- 2) Várható változás (írás nélkül számolva)
WITH v AS (
    SELECT count(*) FILTER (
               WHERE arch_dup = 0 AND surv_id IS NOT NULL AND partners = 1
                 AND arch_surv_as_dup = 0
           ) AS merge_db,
           count(*) FILTER (WHERE arch_dup > 0) AS mar_archivalt,
           count(*) FILTER (
               WHERE arch_dup = 0 AND surv_id IS NOT NULL AND partners = 1
                 AND arch_surv_as_dup = 0
                 AND (utc_nap_elteres <> 0 OR bpt_nap_elteres <> 0)
           ) AS merge_naphataros
      FROM uy_cand
),
b AS (SELECT count(*) AS meccs, (SELECT count(*) FROM ops.dedupe_archive) AS arch FROM core.match)
SELECT v.merge_db AS merge_par,
       v.merge_naphataros AS merge_naphataros_par,
       v.mar_archivalt AS mar_archivalt_par,
       b.meccs AS meccsszam_most,
       b.meccs - v.merge_db AS meccsszam_utana,
       b.arch AS archivum_most,
       b.arch + v.merge_db AS archivum_utana
  FROM v, b;

-- 3) Összevetés a 41 uruguayi páros örökséggel (írott történet)
WITH d AS (
    SELECT x.merged_at, x.note, x.duplicate_id, x.survivor_id,
           ((x.payload->'match'->>'kickoff_at')::timestamptz AT TIME ZONE 'Europe/Budapest')::date AS dup_nap,
           (s.kickoff_at AT TIME ZONE 'Europe/Budapest')::date AS surv_nap,
           EXISTS (SELECT 1 FROM core.match m WHERE m.id = x.duplicate_id) AS dup_el
      FROM ops.dedupe_archive x
      LEFT JOIN core.match s ON s.id = x.survivor_id
)
SELECT '3_41_par_örökség' AS szakasz,
       count(*) FILTER (WHERE note LIKE 'LaLiga 2 [ES] alatti uruguayi fixture%') AS arch_1212_41,
       count(*) FILTER (WHERE merged_at::date = DATE '2026-12-14'
                          AND note LIKE 'azonos fixture a Segunda Divisiónban%') AS merge_1214_20,
       count(*) FILTER (WHERE merged_at::date = DATE '2026-12-14'
                          AND note LIKE 'azonos fixture a Segunda Divisiónban%'
                          AND dup_nap <> surv_nap) AS merge_1214_naphataros,
       count(*) FILTER (WHERE merged_at::date = DATE '2026-12-14'
                          AND note LIKE 'azonos fixture a Segunda Divisiónban%'
                          AND dup_el) AS merge_1214_meg_elo_dup
  FROM d;

-- 4) Séma-ellenőrzés: a 6 MERGE párnál a canceled sor eredménye/más adatai
--    nem vesznek el: a merge archív payload-ba kerül (a survivor már finished).
SELECT '4_merge_reszletek' AS szakasz, dup_id, surv_id,
       dup_van_eredmeny, surv_van_eredmeny, dup_result, dup_provenance, dup_gate
  FROM uy_cand
 WHERE arch_dup = 0 AND surv_id IS NOT NULL AND partners = 1
 ORDER BY dup_ko;

ROLLBACK;
