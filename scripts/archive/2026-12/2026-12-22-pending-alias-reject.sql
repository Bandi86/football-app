-- 2026-12-22 — 4 téves S86 híd-pending alias elutasítása
-- Policy: pending-alias-reject-2026-12-22
--
-- HÁTTÉR
--   A cross-source híd (S86, apply_cross_source_bridge / write_bridge_team_alias)
--   pending aliasokat ír a túlélő csapat-entitásra a híd másik oldalának
--   forrásnévvel. A linker csak `reviewed` aliasokat használ, így ezek a
--   pending sorok nem befolyásolják az élő feloldást, de hamis név-jelölést
--   hagynak hátra. Mind a 4 párosítás külön, önálló aktív entitás két
--   különböző klubja (saját source_entity_ref és meccs-előzménnyel):
--     Brito (Brito SC, Campeonato de Portugal Prio, 160 meccs) ← Farense
--       (SC Farense, Liga Portugal 2, 907 meccs)
--     Lokeren (KSC Lokeren, 643 meccs) ← KV Oostende (806 meccs)
--     Lokeren (KSC Lokeren, 643 meccs) ← Verbroedering Geel (229 meccs)
--     Lokeren Oost-Vlaanderen (1017 meccs) ← KSV Temse (0 meccs)
--   A locsolás dátuma 2026-12-06 (v1-import híd) ill. 2026-12-21 (forebet híd).
--
-- HATÓKÖR
--   identity.alias: 4 sor status 'pending' -> 'rejected',
--     reviewed_by='cli:manual-review', reviewed_at=now()
--   ops.audit_event: 4 db alias_reject sor (old_row másolattal).
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-22-pending-alias-reject.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE alias_reject_target ON COMMIT DROP AS
SELECT a.id AS alias_id,
       a.entity_id,
       e.canonical_name AS entity_name,
       a.alias,
       a.status,
       to_jsonb(a) AS old_row,
       CASE a.alias
         WHEN 'Farense' THEN 'Brito (Brito SC, Campeonato de Portugal Prio) és Farense (SC Farense, Liga Portugal 2) külön klub, külön entitás és source-ref'
         WHEN 'KV Oostende' THEN 'Lokeren (KSC Lokeren) és KV Oostende külön belga klub, külön entitás és source-ref'
         WHEN 'Verbroedering Geel' THEN 'Lokeren (KSC Lokeren) és Verbroedering Geel külön belga klub, külön entitás és source-ref'
         WHEN 'KSV Temse' THEN 'Lokeren Oost-Vlaanderen és KSV Temse külön belga klub, külön entitás és source-ref'
       END AS reason
  FROM identity.alias a
  JOIN core.entity e ON e.id = a.entity_id
 WHERE a.status = 'pending'
   AND a.id IN (
     '01a24c22-8c52-76de-8ca2-33fe1a07b278',
     '01a24be5-6bcb-7349-95b3-cd4f39d6d234',
     '01a24be5-2d26-7788-be9a-37d35c356b10',
     '01a298f2-6d8c-70bd-b55f-cf3c8fdb08ae'
   )
   AND NOT EXISTS (
     SELECT 1 FROM ops.audit_event ev
      WHERE ev.action = 'alias_reject'
        AND ev.subject_kind = 'alias'
        AND ev.subject_id = a.id
        AND ev.detail->>'policy' = 'pending-alias-reject-2026-12-22'
   );

\echo '== CÉL =='
SELECT alias_id, entity_name, alias, status, reason FROM alias_reject_target ORDER BY alias;

DO $$
DECLARE
  n integer;
BEGIN
  SELECT count(*) INTO n FROM alias_reject_target;
  IF n <> 4 AND NOT EXISTS (
       SELECT 1 FROM ops.audit_event
        WHERE detail->>'policy' = 'pending-alias-reject-2026-12-22'
          AND action = 'alias_reject') THEN
    RAISE EXCEPTION 'előfeltétel: 4 cél alias helyett % található', n;
  END IF;
END $$;

\if :apply
WITH upd AS (
    UPDATE identity.alias a
       SET status = 'rejected',
           reviewed_by = 'cli:manual-review',
           reviewed_at = now()
      FROM alias_reject_target t
     WHERE a.id = t.alias_id
    RETURNING a.id, t.entity_name, t.alias, t.old_row, t.reason
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT uuidv7(), 'cli', 'alias_reject', 'alias', upd.id,
       jsonb_build_object(
         'policy', 'pending-alias-reject-2026-12-22',
         'alias', upd.alias,
         'entity', upd.entity_name,
         'reason', upd.reason,
         'old_row', upd.old_row
       )
  FROM upd;
\else
SELECT 'dry-run: nem tortent iras (add -v apply=true)' AS info;
\endif
COMMIT;
