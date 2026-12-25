-- 2026-12-24 — A 2026-12-22/23-i research discovery jobok újraütemezése a
-- `competition.round` numerikus séma-driftjéből adódó failed állapot után.
-- Policy: research-schema-drift-requeue-2026-12-24
--
-- HÁTTÉR ÉS BIZONYÍTÉK
--   A 2026-12-23 12:27/12:28-i research napi envelope-okban a
--   `competition.round` számként érkezett (`11`, `16`), míg a
--   `ResearchAdapter` `Competition.round` mezője csak `Option<String>`-et
--   fogadott. Emiatt a két discovery job `ParseError::SchemaDrift`-tel elhalt:
--     * research-sync-2026-12-23-1227 (time_window 2026-12-23)
--     * research-sync-2026-12-22-1228 (time_window 2026-12-22)
--   A javítás (`rust/crates/ingest/src/research.rs`: `de_string_or_number_opt`)
--   mind a szöveges, mind a numerikus fordulócímkét elfogadja; új regressziós
--   teszt: `numeric_competition_round_is_accepted_as_label`. A forrás JSON-ok
--   időközben maguk is `"11"` / `"16"` stringre javultak, így az újraütemezett
--   jobok feldolgozhatók.
--
-- HATÓKÖR
--   ops.job: 2 sor failed -> pending, last_error NULL.
--   ops.audit_event: 2 db `job_requeue` sor `old_row`-ral.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/corrections-2026-12-24-research-schema-drift-requeue.sql
--   Íráshoz: ugyanez -v apply=true
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-24-research-schema-drift-requeue.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
SET LOCAL search_path = public, ops;

CREATE TEMP TABLE requeue_target ON COMMIT DROP AS
SELECT j.id, j.status, j.last_error, j.entity_key, j.time_window, to_jsonb(j) AS old_row
  FROM ops.job j
 WHERE j.status = 'failed'
   AND j.last_error LIKE 'séma-drift: research napi envelope%'
   AND NOT EXISTS (
     SELECT 1 FROM ops.audit_event e
      WHERE e.detail->>'policy' = 'research-schema-drift-requeue-2026-12-24'
        AND e.subject_id = j.id
   );

\echo '== Cél jobok =='
SELECT id, entity_key, time_window, status, left(last_error, 90) AS error FROM requeue_target ORDER BY time_window;

DO $$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM requeue_target;
  IF n <> 2 AND NOT EXISTS (
    SELECT 1 FROM ops.audit_event WHERE detail->>'policy'='research-schema-drift-requeue-2026-12-24'
  ) THEN
    RAISE EXCEPTION 'előfeltétel: 2 failed research job helyett % található', n;
  END IF;
END $$;

\if :apply
WITH upd AS (
  UPDATE ops.job j
     SET status = 'pending', last_error = NULL
    FROM requeue_target t
   WHERE j.id = t.id
  RETURNING j.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'job_requeue', 'job', u.id,
       jsonb_build_object(
         'policy', 'research-schema-drift-requeue-2026-12-24',
         'reason', 'A competition.round numerikus séma-driftjét a ResearchAdapter de_string_or_number_opt már tolerálja; a forrás JSON is stringre javult, a két failed discovery job újra futtatható',
         'old_row', t.old_row),
       now()
  FROM requeue_target t JOIN upd u ON u.id = t.id;
\else
\echo 'DRY-RUN: nincs írás, ROLLBACK';
\endif

\echo '== Utóellenőrzés =='
SELECT status, count(*) FROM ops.job GROUP BY 1 ORDER BY 1;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
