-- 2026-12-26 — árva match provenance és aktív source-ref auditált rendezése.
--
-- A diagnosztika 187 olyan meccsazonosítót talált, amelyhez maradt
-- fact.provenance, de a core.match sor már nem létezik. Kilenc aktív
-- identity.source_entity_ref is ilyen célra mutatott. A forrásmegfigyelések
-- megmaradnak; nem állítunk elő hiányzó core.meccset vagy eredményt.
--
-- A teljes törlés előtti provenance és az aktív refek az audit JSON-ba
-- kerülnek, ezért a változás a pár-scriptből visszajátszható.
--
-- Dry-run: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--   -f scripts/archive/2026-12/2026-12-26-orphan-match-provenance-reconciliation.sql
-- Apply:   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--   -f scripts/archive/2026-12/2026-12-26-orphan-match-provenance-reconciliation.sql
-- Visszaállítás: rollback-2026-12-26-orphan-match-provenance-reconciliation.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

CREATE TEMP TABLE orphan_match_snapshot ON COMMIT DROP AS
SELECT p.subject_id AS match_id,
       jsonb_agg(to_jsonb(p) ORDER BY p.field_key, p.observation_id) AS provenance_rows,
       COALESCE((
         SELECT jsonb_agg(to_jsonb(r) ORDER BY r.id)
           FROM identity.source_entity_ref r
          WHERE r.entity_kind = 'match'
            AND r.entity_id = p.subject_id
            AND r.status = 'active'
       ), '[]'::jsonb) AS active_refs
  FROM fact.provenance p
  LEFT JOIN core.match m ON m.id = p.subject_id
 WHERE p.subject_kind = 'match'
   AND m.id IS NULL
 GROUP BY p.subject_id;

SELECT count(*) AS orphan_match_ids,
       COALESCE(sum(jsonb_array_length(provenance_rows)), 0) AS provenance_rows,
       COALESCE(sum(jsonb_array_length(active_refs)), 0) AS active_refs
  FROM orphan_match_snapshot;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM orphan_match_snapshot s
     WHERE jsonb_array_length(s.provenance_rows) = 0
  ) THEN
    RAISE EXCEPTION 'üres provenance snapshot — nincs biztonságos folytatás';
  END IF;
END $$;

\if :apply
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'orphan_match_reference_reconciled', 'match', s.match_id,
       jsonb_build_object(
         'policy', 'orphan-match-provenance-reconciliation-2026-12-26',
         'reason', 'A core.match sor nem létezik; a provenance és az aktív source-ref nem mutathat törölt meccsre. A forrásmegfigyelés megmarad.',
         'old_provenance', s.provenance_rows,
         'old_active_refs', s.active_refs
       )
  FROM orphan_match_snapshot s;

UPDATE identity.source_entity_ref r
   SET status = 'rejected', reviewed_by = 'cli'
  FROM orphan_match_snapshot s
 WHERE r.entity_kind = 'match'
   AND r.entity_id = s.match_id
   AND r.status = 'active';

DELETE FROM fact.provenance p
 USING orphan_match_snapshot s
 WHERE p.subject_kind = 'match'
   AND p.subject_id = s.match_id;

SELECT (SELECT count(*)
          FROM fact.provenance p
          LEFT JOIN core.match m ON m.id = p.subject_id
         WHERE p.subject_kind = 'match' AND m.id IS NULL) AS remaining_orphan_provenance,
       (SELECT count(*)
          FROM identity.source_entity_ref r
          LEFT JOIN core.match m ON m.id = r.entity_id
         WHERE r.entity_kind = 'match' AND r.status = 'active' AND m.id IS NULL) AS remaining_active_dangling_refs;
\else
SELECT 'dry-run: csak a fenti darabszámok készültek; nincs adatváltozás' AS status;
\endif

COMMIT;
