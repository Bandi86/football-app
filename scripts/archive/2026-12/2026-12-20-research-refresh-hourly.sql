-- 2026-12-20 — A research forrás belső refresh-sávjai 6 óránkéntiről
-- óránkéntire állítása (user kérés: „legyen a belső is 1 óra”).
-- Policy: research-refresh-hourly-2026-12-20
--
-- HÁTTÉR
--   Az `ops.source_policy` research sora eddig napi discovery (1440 perc) +
--   4 órás refresh sávokat (360 perc: 01/07/13/19 Budapest) futtatott.
--   A Hermes cron napközben 8–18 között óránként :12-kor ad discovery jobot,
--   de a `footballd` belső sávjai 6 óránként voltak; most a belső sáv is
--   óránkénti (60 perc → 24 slot UTC-éjféltől, Budapesten :00-kor).
--
-- HATÓKÖR
--   ops.source_policy.events (research: refresh interval 360 -> 60);
--   a mai nap hiányzó slot-04..slot-23 jobjai (a már elmúlt sávok 'done',
--   a jövőbeliek 'pending'; a meglévő slot-00..slot-03 sorok érintetlenek),
--   ops.audit_event (old_events másolattal).
--   A scheduler a következő ciklusban minden slotot megtalál és nem generál
--   duplikátumot; holnaptól a 60 perces policy 24 sávot generál.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-research-refresh-hourly.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT p.source_slug,
       p.events AS old_events,
       (
         SELECT jsonb_agg(
                  CASE WHEN e->>'event_type' = 'refresh'
                       THEN jsonb_set(e, '{interval_minutes}', '60'::jsonb)
                       ELSE e END
                  ORDER BY ord)
           FROM jsonb_array_elements(p.events) WITH ORDINALITY AS x(e, ord)
       ) AS new_events,
       (now() AT TIME ZONE 'UTC')::date AS slot_date,
       now() AS changed_at
  FROM ops.source_policy p
 WHERE p.source_slug = 'research'
   AND EXISTS (
        SELECT 1 FROM jsonb_array_elements(p.events) e
         WHERE e->>'event_type' = 'refresh'
           AND e->>'interval_minutes' = '360'
       )
   AND NOT EXISTS (
        SELECT 1 FROM ops.audit_event a
         WHERE a.action = 'source_policy_update'
           AND a.subject_kind = 'source_policy'
           AND a.detail->>'policy' = 'research-refresh-hourly-2026-12-20'
       );

\echo '== CÉL (régi -> új events) =='
SELECT source_slug, old_events, new_events, slot_date FROM target;

DO $$
DECLARE
  n integer;
  applied integer;
BEGIN
  SELECT count(*) INTO n FROM target;
  SELECT count(*) INTO applied
    FROM ops.audit_event
   WHERE action = 'source_policy_update'
     AND subject_kind = 'source_policy'
     AND detail->>'policy' = 'research-refresh-hourly-2026-12-20';
  IF n <> 1 AND applied = 0 THEN
    RAISE EXCEPTION 'előfeltétel: 1 research policy sor helyett % található (eltérő állapot)', n;
  END IF;
END $$;

\if :apply
WITH upd AS (
    UPDATE ops.source_policy p
       SET events = target.new_events,
           updated_at = now()
      FROM target
     WHERE p.source_slug = target.source_slug
    RETURNING p.source_slug
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'source_policy_update', 'source_policy', NULL,
       jsonb_build_object(
         'policy', 'research-refresh-hourly-2026-12-20',
         'source_slug', 'research',
         'old_events', target.old_events,
         'new_events', target.new_events,
         'slot_date', target.slot_date
       ),
       now()
  FROM target JOIN upd u ON u.source_slug = target.source_slug;

-- A mai nap hiányzó slotjai: a már elmúltakat 'done'-ként jelöljük, hogy a
-- policy-váltás ne indítson azonnal 7 egymás utáni teljes napi feldolgozást.
WITH t AS (
  SELECT (now() AT TIME ZONE 'UTC')::date AS d
)
INSERT INTO ops.job
  (id, source_slug, domain, entity_key, event_type, time_window, due_at,
   priority, status, last_error)
SELECT gen_random_uuid(), 'research', 'day', format('slot-%s', lpad(slot::text, 2, '0')),
       'refresh', t.d::text,
       (t.d::timestamp AT TIME ZONE 'UTC') + make_interval(hours => slot),
       10 + slot,
       CASE WHEN (t.d::timestamp AT TIME ZONE 'UTC') + make_interval(hours => slot) <= now()
            THEN 'done' ELSE 'pending' END,
       CASE WHEN (t.d::timestamp AT TIME ZONE 'UTC') + make_interval(hours => slot) <= now()
            THEN 'óránkénti policy-váltás: korábbi sáv kihagyva' ELSE NULL END
  FROM t
  CROSS JOIN generate_series(0, 23) AS slot
ON CONFLICT (source_slug, domain, entity_key, event_type, time_window) DO NOTHING;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT source_slug, events
  FROM ops.source_policy
 WHERE source_slug = 'research';

SELECT status, count(*)
  FROM ops.job
 WHERE source_slug = 'research' AND event_type = 'refresh'
   AND time_window = (now() AT TIME ZONE 'UTC')::date::text
 GROUP BY status ORDER BY status;

SELECT entity_key, to_char(due_at AT TIME ZONE 'Europe/Budapest', 'MM-DD HH24:MI') AS due_local,
       status, priority
  FROM ops.job
 WHERE source_slug = 'research' AND event_type = 'refresh'
   AND time_window = (now() AT TIME ZONE 'UTC')::date::text
 ORDER BY entity_key;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
