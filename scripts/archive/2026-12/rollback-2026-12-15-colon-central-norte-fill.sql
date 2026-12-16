-- 2026-12-15 — Visszaállítás: a 2026-12-15-én pótolt
-- Colón – Central Norte (2026-07-12, 20. forduló, 4:0) sor eltávolítása.
--
-- Előfeltétel: létezzen a 'match_create_fill' audit-esemény
-- (policy: primera-nacional-colon-central-norte-fill-2026-12-15).
-- A törlés után a 2026-12-13-i artefaktum NEM áll vissza.
--
-- Futtatás:
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/rollback-2026-12-15-colon-central-norte-fill.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/rollback-2026-12-15-colon-central-norte-fill.sql
--
-- Idempotens: ha a sor már nincs meg, nem ír.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE tgt ON COMMIT DROP AS
SELECT a.subject_id AS match_id
  FROM ops.audit_event a
 WHERE a.action = 'match_create_fill'
   AND a.detail->>'policy' = 'primera-nacional-colon-central-norte-fill-2026-12-15'
   AND a.subject_kind = 'match';

\echo '--- 1. cél (1 kell) ---'
SELECT count(*) AS cel FROM tgt;

\echo '--- 2. a sor megvan? (apply előtt 1, rollback után 0) ---'
SELECT count(*) AS sor FROM core.match m JOIN tgt t ON t.match_id = m.id;

\if :apply
DELETE FROM fact.match_link l USING tgt t WHERE l.match_id = t.match_id;
DELETE FROM core.match_result r USING tgt t WHERE r.match_id = t.match_id;
DELETE FROM ops.publish_gate g USING tgt t WHERE g.match_id = t.match_id;
DELETE FROM fact.provenance p USING tgt t WHERE p.subject_kind = 'match' AND p.subject_id = t.match_id;
DELETE FROM core.match m USING tgt t WHERE m.id = t.match_id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_create_fill_rollback', 'match', t.match_id,
       jsonb_build_object(
           'policy', 'primera-nacional-colon-central-norte-fill-2026-12-15',
           'reason', 'rollback: a pótolt Colón – Central Norte (2026-07-12) sor eltávolítva'),
       now()
  FROM tgt t
  WHERE NOT EXISTS (
      SELECT 1 FROM ops.audit_event a
       WHERE a.action = 'match_create_fill_rollback' AND a.subject_id = t.match_id
  );
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

\echo '--- 3. utóellenőrzés (dry-run: 1 / apply: 0) ---'
SELECT count(*) AS sor FROM core.match m JOIN tgt t ON t.match_id = m.id;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
