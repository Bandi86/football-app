-- 2026-12-24 — A `v1t-163` (`Chaves`) portugál Campeonato de Portugal Prio
-- 2026/27-es mérkőzéseinek átkötése a `Chaves II` (GD Chaves B) entitásra.
-- Policy: chaves-ii-cdp-relink-2026-12-24
--
-- HÁTTÉR ÉS BIZONYÍTÉK
--   A v1-import `v1t-163` azonosító a `Chaves` főcsapatra van kötve
--   (`footballdata:chaves`, Liga Portugal 2, 31 meccs 2026-ban), de a
--   `Campeonato de Portugal Prio` 2026/27-es kiírásában a Chaves tartalékcsapata
--   (GD Chaves B / Chaves II) szerepel. Külső források egyezően igazolják:
--     * 2026-08-16 Os Limianos 3:1 GD Chaves B / Chaves II
--       (https://www.sportytrader.com/en/results-live/limianos-g-d-chaves-b-8683734,
--        https://diadejogo.pt/equipa/chaves-b, https://footystats.org/portugal/ad-os-limianos-vs-gd-chaves-ii-h2h-stats)
--     * 2026-08-23 Chaves II 1:0 Rebordosa, 2026-09-06 Vinhais 1:2 Chaves II,
--       2026-09-13 Chaves II 1:0 Celoricense (BadB Stats / DiadeJogo)
--     * 2026-12-20 Ponte da Barca 0:2 Chaves II (research:forebet:2511893)
--   A `Chaves II` entitáson már van reviewed `GD Chaves B` alias és
--   `research:forebet:8345` ref; az érintett 24 `v1t-163` sor mind a
--   `Campeonato de Portugal Prio` versenyben van, 2026-08-16…2027-04-17 között.
--   A főcsapat Liga Portugal 2 és Portugal Cup meccsei változatlanok maradnak.
--
-- HATÓKÖR
--   core.match.home_team_id / away_team_id: 24 sor `Chaves` -> `Chaves II`.
--   ops.audit_event: 24 db `match_team_relink` sor `old_row`-ral.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/corrections-2026-12-24-chaves-ii-cdp-relink.sql
--   Íráshoz: ugyanez -v apply=true
--   Utána: dedupe fixtures --from 2026-08-01 --to 2027-05-01 (dry-run -> --apply)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-24-chaves-ii-cdp-relink.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
SET LOCAL search_path = public, core, ops, fact, stage;

CREATE TEMP TABLE relink_target ON COMMIT DROP AS
SELECT m.id AS match_id,
       m.home_team_id AS old_home_team_id,
       m.away_team_id AS old_away_team_id,
       CASE WHEN m.home_team_id = '01a1e9e6-e814-70b7-86b6-88d1beb77078'::uuid
            THEN '01a24a32-1334-7222-afe4-2bbae07c76f1'::uuid ELSE m.home_team_id END AS new_home_team_id,
       CASE WHEN m.away_team_id = '01a1e9e6-e814-70b7-86b6-88d1beb77078'::uuid
            THEN '01a24a32-1334-7222-afe4-2bbae07c76f1'::uuid ELSE m.away_team_id END AS new_away_team_id,
       to_jsonb(m) AS old_row
  FROM core.match m
 WHERE m.competition_id = '01a24625-89a3-74ff-9c7b-07d7c2d4ba33'::uuid -- Campeonato de Portugal Prio
   AND m.season_id = '01a24ab9-739a-777a-8903-0be4eb231e39'::uuid       -- 2026/27 (a 2007–2013-as főcsapat-szezonok nem érintettek)
   AND (m.home_team_id = '01a1e9e6-e814-70b7-86b6-88d1beb77078'::uuid
     OR m.away_team_id = '01a1e9e6-e814-70b7-86b6-88d1beb77078'::uuid)
   AND EXISTS (
     SELECT 1 FROM fact.provenance p JOIN stage.observation o ON o.id = p.observation_id
      WHERE p.subject_kind = 'match' AND p.subject_id = m.id
        AND (o.normalized_payload->>'source_home_id' = 'v1t-163'
          OR o.normalized_payload->>'source_away_id' = 'v1t-163')
   )
   AND NOT EXISTS (
     SELECT 1 FROM ops.audit_event e
      WHERE e.action = 'match_team_relink' AND e.subject_kind = 'match'
        AND e.subject_id = m.id
        AND e.detail->>'policy' = 'chaves-ii-cdp-relink-2026-12-24'
   );

\echo '== CÉL =='
SELECT count(*) AS cel_sor,
       min((m.kickoff_at AT TIME ZONE 'UTC'))::date AS elso,
       max((m.kickoff_at AT TIME ZONE 'UTC'))::date AS utolso
  FROM core.match m JOIN relink_target t ON t.match_id = m.id;

DO $$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM relink_target;
  IF n <> 24 AND NOT EXISTS (
    SELECT 1 FROM ops.audit_event WHERE detail->>'policy' = 'chaves-ii-cdp-relink-2026-12-24'
  ) THEN
    RAISE EXCEPTION 'előfeltétel: 24 cél sor helyett % található', n;
  END IF;
END $$;

\if :apply
WITH upd AS (
  UPDATE core.match m
     SET home_team_id = t.new_home_team_id,
         away_team_id = t.new_away_team_id,
         updated_at = now()
    FROM relink_target t
   WHERE m.id = t.match_id
  RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', u.id,
       jsonb_build_object(
         'policy', 'chaves-ii-cdp-relink-2026-12-24',
         'reason', 'A v1t-163 a Campeonato de Portugal Prio 2026/27-ben a Chaves II (GD Chaves B) tartalékcsapatra utal, nem a Liga Portugal 2-es főcsapatra',
         'evidence', 'SportyTrader/DiadeJogo/FootyStats/BadB Stats: 2026-08-16 Os Limianos 3:1 GD Chaves B; 2026-12-20 Ponte da Barca 0:2 Chaves II (research:forebet:2511893); Chaves II reviewed GD Chaves B alias + research:forebet:8345 ref',
         'old_home_team_id', t.old_home_team_id,
         'new_home_team_id', t.new_home_team_id,
         'old_away_team_id', t.old_away_team_id,
         'new_away_team_id', t.new_away_team_id,
         'old_row', t.old_row),
       now()
  FROM relink_target t JOIN upd u ON u.id = t.match_id;
\else
\echo 'DRY-RUN: nincs írás, ROLLBACK';
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT c.name comp, hc.canonical_name home, count(*) n
  FROM core.match m JOIN core.competition c ON c.id=m.competition_id
  JOIN core.team ht ON ht.id=m.home_team_id JOIN core.entity hc ON hc.id=ht.entity_id
 WHERE c.name = 'Campeonato de Portugal Prio'
   AND (m.home_team_id IN ('01a1e9e6-e814-70b7-86b6-88d1beb77078','01a24a32-1334-7222-afe4-2bbae07c76f1')
     OR m.away_team_id IN ('01a1e9e6-e814-70b7-86b6-88d1beb77078','01a24a32-1334-7222-afe4-2bbae07c76f1'))
 GROUP BY 1,2 ORDER BY 1,2;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
